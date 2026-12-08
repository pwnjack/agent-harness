use std::{env, fs, path::Path, process::ExitCode};

mod json_filter;
mod snapshot;
type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

fn main() -> ExitCode {
    if let Err(err) = run() {
        eprintln!("harness-tool: {err}");
        return ExitCode::FAILURE;
    }
    ExitCode::SUCCESS
}

fn run() -> Result<()> {
    let args: Vec<_> = env::args_os().skip(1).collect();
    match args.as_slice() {
        [cmd] if cmd == "--version" => println!("harness-tool {}", env!("CARGO_PKG_VERSION")),
        [cmd, rest @ ..] if cmd == "json-filter" => return json_filter::run(rest),
        [cmd, config] if cmd == "codex-model" => {
            let config = fs::read_to_string(config)?;
            // Do not put live config contents in a diagnostic.
            let table = config
                .parse::<toml::Table>()
                .map_err(|_| "invalid Codex TOML")?;
            if let Some(model) = configured_model(&table)? {
                println!("{model}");
            }
        }
        [cmd, repo, target] if cmd == "snapshot" => {
            snapshot::export(Path::new(repo), Path::new(target))?;
        }
        _ => return Err("usage: harness-tool codex-model CONFIG | snapshot REPO TARGET".into()),
    }
    Ok(())
}

fn configured_model(config: &toml::Table) -> Result<Option<&str>> {
    let mut model = config.get("model");
    if let Some(profile) = config.get("profile") {
        let profile = profile.as_str().ok_or("invalid Codex profile")?;
        if !profile.is_empty() {
            if let Some(profiles) = config.get("profiles") {
                let profiles = profiles.as_table().ok_or("invalid Codex profiles")?;
                if let Some(profile_config) = profiles.get(profile) {
                    let profile_config =
                        profile_config.as_table().ok_or("invalid Codex profile")?;
                    if let Some(value) = profile_config.get("model") {
                        match value.as_str() {
                            Some("") => {}
                            Some(_) => model = Some(value),
                            None => return Err("invalid Codex profile model".into()),
                        }
                    }
                }
            }
        }
    }
    match model {
        None => Ok(None),
        Some(value) => {
            let model = value.as_str().ok_or("invalid Codex model")?;
            // This value becomes one line in the shell resolver protocol.
            if model.chars().any(|c| c.is_whitespace() || c.is_control()) {
                return Err("invalid whitespace in Codex model".into());
            }
            Ok((!model.is_empty()).then_some(model))
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn model(input: &str) -> Result<Option<String>> {
        Ok(configured_model(&input.parse::<toml::Table>()?)?.map(str::to_owned))
    }

    #[test]
    fn resolves_top_level_and_selected_profile() {
        assert_eq!(model("model = 'sol'").unwrap().as_deref(), Some("sol"));
        assert_eq!(
            model("profile='work'\nmodel='sol'\n[profiles.work]\nmodel='astra'")
                .unwrap()
                .as_deref(),
            Some("astra")
        );
        assert_eq!(
            model("profile='missing'\nmodel='sol'").unwrap().as_deref(),
            Some("sol")
        );
        assert_eq!(
            model("profile='work'\nmodel='sol'\n[profiles.work]\nmodel=''")
                .unwrap()
                .as_deref(),
            Some("sol")
        );
    }

    #[test]
    fn invalid_or_missing_model_never_resolves() {
        assert!(model("model = [").is_err());
        assert!(model("model = 42").is_err());
        assert!(model("model = 'sol astra'").is_err());
        assert!(model("profile='work'\nmodel='sol'\n[profiles.work]\nmodel=42").is_err());
        assert_eq!(model("[other]\nmodel='sol'").unwrap(), None);
    }
}
