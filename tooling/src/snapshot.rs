//! Copy only staged objects into an isolated repository for the test driver.
use crate::Result;
use flate2::{write::ZlibEncoder, Compression};
use std::{
    ffi::OsStr,
    fs::{self, File, Permissions},
    io::{BufRead, BufReader, Read, Write},
    os::unix::{
        ffi::OsStrExt,
        fs::{symlink, PermissionsExt},
    },
    path::{Component, Path},
    process::{Command, Stdio},
};

fn git(repo: &Path) -> Command {
    let mut cmd = Command::new("git");
    cmd.arg("-C").arg(repo);
    cmd
}

fn output(cmd: &mut Command) -> Result<Vec<u8>> {
    let result = cmd.output()?;
    if !result.status.success() {
        return Err(format!(
            "Git failed: {}",
            String::from_utf8_lossy(&result.stderr).trim()
        )
        .into());
    }
    Ok(result.stdout)
}

fn one_line(bytes: &[u8]) -> &[u8] {
    bytes.strip_suffix(b"\n").unwrap_or(bytes)
}

pub fn export(repo: &Path, target: &Path) -> Result<()> {
    let work = target.join("worktree");
    let metadata = work.join(".git");
    fs::create_dir_all(target)?;
    fs::create_dir(&work)?;
    fs::create_dir(&metadata)?;
    fs::create_dir(metadata.join("objects"))?;
    fs::create_dir(metadata.join("refs"))?;
    fs::write(metadata.join("HEAD"), b"ref: refs/heads/snapshot\n")?;
    let format = output(git(repo).args(["rev-parse", "--show-object-format"]))?;
    let (config, hash_len) = match one_line(&format) {
        b"sha1" => ("[core]\n\trepositoryformatversion = 0\n\tbare = false\n", 40),
        b"sha256" => ("[core]\n\trepositoryformatversion = 1\n\tbare = false\n[extensions]\n\tobjectFormat = sha256\n", 64),
        _ => return Err("unsupported Git object format".into()),
    };
    fs::write(metadata.join("config"), config)?;
    let index =
        output(git(repo).args(["rev-parse", "--path-format=absolute", "--git-path", "index"]))?;
    let index_copy = metadata.join("index");
    fs::copy(OsStr::from_bytes(one_line(&index)), &index_copy)?;
    let gitdir = output(git(repo).args(["rev-parse", "--absolute-git-dir"]))?;
    for entry in fs::read_dir(OsStr::from_bytes(one_line(&gitdir)))? {
        let entry = entry?;
        if entry.file_name().as_bytes().starts_with(b"sharedindex.") {
            fs::copy(entry.path(), metadata.join(entry.file_name()))?;
        }
    }
    let entries = output(
        git(repo)
            .env("GIT_INDEX_FILE", &index_copy)
            .args(["ls-files", "--stage", "-z"]),
    )?;
    for (filename, filter) in [
        ("lint-paths", Some("--diff-filter=ACM")),
        ("changed-paths", None),
    ] {
        let mut cmd = git(repo);
        cmd.env("GIT_INDEX_FILE", &index_copy).args([
            "diff",
            "--cached",
            "--name-only",
            "--no-renames",
            "-z",
        ]);
        if let Some(filter) = filter {
            cmd.arg(filter);
        }
        fs::write(target.join(filename), output(&mut cmd)?)?;
    }
    let mut child = git(repo)
        .env("GIT_INDEX_FILE", &index_copy)
        .args(["cat-file", "--batch"])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()?;
    let mut input = child.stdin.take().expect("piped stdin");
    let mut blobs = BufReader::new(child.stdout.take().expect("piped stdout"));
    let result: Result<()> = (|| {
        for entry in entries
            .split(|&byte| byte == 0)
            .filter(|entry| !entry.is_empty())
        {
            copy_entry(entry, hash_len, &work, &metadata, &mut input, &mut blobs)?;
        }
        Ok(())
    })();
    drop(input);
    drop(blobs);
    if result.is_err() {
        let _ = child.kill();
    }
    let status = child.wait()?;
    result?;
    if !status.success() {
        return Err("Git failed while exporting staged files".into());
    }
    Ok(())
}

fn copy_entry(
    entry: &[u8],
    hash_len: usize,
    work: &Path,
    metadata: &Path,
    input: &mut impl Write,
    blobs: &mut impl BufRead,
) -> Result<()> {
    let mut record = entry.splitn(2, |&b| b == b'\t');
    let fields = record.next().ok_or("invalid staged entry")?;
    let path = Path::new(OsStr::from_bytes(
        record.next().ok_or("missing staged path")?,
    ));
    let fields: Vec<_> = fields.split(|&b| b == b' ').collect();
    let [mode, oid, stage] = fields.as_slice() else {
        return Err("invalid staged entry".into());
    };
    if *stage != b"0" {
        return Err("resolve staged conflicts before running checks".into());
    }
    let permissions = match *mode {
        b"100644" => 0o644,
        b"100755" => 0o755,
        b"120000" => 0,
        _ => return Err("unsupported staged file mode".into()),
    };
    if oid.len() != hash_len || !oid.iter().all(u8::is_ascii_hexdigit) {
        return Err("invalid staged object ID".into());
    }
    if path.as_os_str().is_empty()
        || path.components().any(|part| {
            !matches!(part, Component::Normal(name) if !name.as_bytes().eq_ignore_ascii_case(b".git"))
        })
    {
        return Err("unsafe staged path".into());
    }
    let destination = work.join(path);
    for parent in destination
        .ancestors()
        .skip(1)
        .take_while(|parent| *parent != work)
    {
        if fs::symlink_metadata(parent).is_ok_and(|entry| entry.is_symlink()) {
            return Err("staged file has a symlink parent".into());
        }
    }
    fs::create_dir_all(destination.parent().ok_or("missing staged parent")?)?;
    input.write_all(oid)?;
    input.write_all(b"\n")?;
    input.flush()?;

    let mut header = Vec::new();
    blobs.read_until(b'\n', &mut header)?;
    let fields: Vec<_> = one_line(&header).split(|&b| b == b' ').collect();
    let [object, b"blob", size] = fields.as_slice() else {
        return Err("cannot read staged blob".into());
    };
    if object != oid {
        return Err("unexpected staged blob".into());
    }
    let size: usize = std::str::from_utf8(size)?.parse()?;
    let mut bytes = Vec::new();
    bytes.try_reserve_exact(size)?;
    (&mut *blobs).take(size as u64).read_to_end(&mut bytes)?;
    let mut newline = [0];
    blobs.read_exact(&mut newline)?;
    if bytes.len() != size || newline != *b"\n" {
        return Err("incomplete staged blob".into());
    }
    if permissions == 0 {
        symlink(OsStr::from_bytes(&bytes), destination)?;
    } else {
        let file = File::create_new(destination)?;
        (&file).write_all(&bytes)?;
        file.set_permissions(Permissions::from_mode(permissions))?;
    }

    // One compressed object per unique blob, for git show :path in the tests.
    let oid = std::str::from_utf8(oid)?;
    let directory = metadata.join("objects").join(&oid[..2]);
    fs::create_dir_all(&directory)?;
    let object = directory.join(&oid[2..]);
    match File::create_new(object) {
        Ok(file) => {
            let mut writer = ZlibEncoder::new(file, Compression::fast());
            write!(writer, "blob {size}\0")?;
            writer.write_all(&bytes)?;
            writer.finish()?;
        }
        Err(err) if err.kind() == std::io::ErrorKind::AlreadyExists => {}
        Err(err) => return Err(err.into()),
    }
    Ok(())
}
