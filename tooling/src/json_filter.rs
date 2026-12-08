use jaq_core::{
    data::JustLut,
    load::{Arena, File, Loader},
    Compiler, Ctx, Vars,
};
use jaq_json::{read, write, Val};
use std::{
    ffi::{OsStr, OsString},
    fs,
    io::{self, Read, Write},
};

#[derive(Default)]
struct Options {
    raw_input: bool,
    slurp: bool,
    raw_output: bool,
    null_input: bool,
    sort_keys: bool,
    exit_status: bool,
    variables: Vec<(String, Val)>,
}

fn utf8(arg: Option<&OsString>) -> crate::Result<&str> {
    arg.and_then(|s| s.to_str())
        .ok_or_else(|| "missing or non-UTF-8 JSON filter argument".into())
}

pub fn run(args: &[OsString]) -> crate::Result<()> {
    // Internal interface for the inline filters shipped by the harness. No
    // external module loader, environment functions, CLI configs or plugins.
    let mut args = args.iter();
    let mut opts = Options::default();
    let code = loop {
        let arg = utf8(args.next())?;
        match arg {
            "--" => break utf8(args.next())?,
            "--arg" | "--argjson" => {
                let key = format!("${}", utf8(args.next())?);
                let value = utf8(args.next())?;
                let value = if arg == "--arg" {
                    Val::utf8_str(value.to_owned())
                } else {
                    serde_json::from_str::<&serde_json::value::RawValue>(value)
                        .map_err(|_| "invalid JSON argument")?;
                    read::parse_single(value.as_bytes()).map_err(|_| "invalid JSON argument")?
                };
                opts.variables.push((key, value));
            }
            flags if flags.starts_with('-') => {
                for flag in flags[1..].chars() {
                    match flag {
                        'e' => opts.exit_status = true,
                        'n' => opts.null_input = true,
                        'r' => opts.raw_output = true,
                        'R' => opts.raw_input = true,
                        's' => opts.slurp = true,
                        'S' => opts.sort_keys = true,
                        _ => return Err("unsupported JSON filter option".into()),
                    }
                }
            }
            _ => break arg,
        }
    };
    let paths: Vec<&OsStr> = args.map(OsString::as_os_str).collect();

    let arena = Arena::default();
    let defs = jaq_core::defs()
        .chain(jaq_std::defs())
        .chain(jaq_json::defs());
    let modules = Loader::new(defs)
        .load(&arena, File { path: (), code })
        .map_err(|_| "could not load harness JSON filter")?;
    let funs = jaq_core::funs()
        .chain(jaq_std::funs())
        .chain(jaq_json::funs());
    let filter = Compiler::default()
        .with_funs(funs)
        .with_global_vars(opts.variables.iter().map(|(key, _)| key.as_str()))
        .compile(modules)
        .map_err(|_| "could not compile harness JSON filter")?;
    let vars = Vars::new(opts.variables.iter().map(|(_, val)| val.clone()));
    let ctx = Ctx::<JustLut<Val>>::new(&filter.lut, vars);

    let mut values = Vec::new();
    if opts.null_input {
        values.push(Val::Null);
    } else {
        let mut read_values = |bytes: &[u8]| -> crate::Result<()> {
            if opts.raw_input {
                let input = std::str::from_utf8(bytes).map_err(|_| "invalid UTF-8 input")?;
                if opts.slurp {
                    values.push(Val::utf8_str(input.to_owned()));
                } else {
                    values.extend(
                        input
                            .split_terminator('\n')
                            .map(|line| Val::utf8_str(line.to_owned())),
                    );
                }
            } else {
                // jaq also accepts JSON extensions. Config and hook inputs
                // use strict JSON, so validate before passing a value through.
                for raw in serde_json::Deserializer::from_slice(bytes)
                    .into_iter::<&serde_json::value::RawValue>()
                {
                    let raw = raw.map_err(|_| "invalid JSON input")?;
                    values.push(
                        read::parse_single(raw.get().as_bytes())
                            .map_err(|_| "invalid JSON input")?,
                    );
                }
            }
            Ok(())
        };
        if paths.is_empty() {
            let mut input = Vec::new();
            io::stdin().read_to_end(&mut input)?;
            read_values(&input)?;
        } else {
            for path in paths {
                read_values(&fs::read(path)?)?;
            }
        }
        if opts.slurp && !opts.raw_input {
            values = vec![Val::from_iter(values)];
        }
    }

    let mut out = io::stdout().lock();
    let pretty = write::Pp {
        indent: Some("  ".into()),
        sort_keys: opts.sort_keys,
        ..Default::default()
    };
    let mut success = false;
    for value in values {
        for value in filter.id.run((ctx.clone(), value)) {
            let value = value.map_err(|_| "harness JSON filter failed")?;
            success = !matches!(value, Val::Null | Val::Bool(false));
            match value {
                Val::TStr(ref bytes) if opts.raw_output => out.write_all(bytes)?,
                _ => write::write(&mut out, &pretty, 0, &value)?,
            }
            writeln!(out)?;
        }
    }
    out.flush()?;
    if opts.exit_status && !success {
        // The shell only needs success/failure, including when there was no output.
        std::process::exit(1);
    }
    Ok(())
}
