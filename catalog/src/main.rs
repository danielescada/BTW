//! Unprivileged catalog and transaction helper. The default invocation is read-only.
mod grouping;
mod images;
mod inspect;
mod local;
mod maintenance;
mod metadata;
mod releases;
mod terminal;
mod transactions;

use grouping::{App, Offer};
use serde::Serialize;
use std::{
    collections::{BTreeMap, BTreeSet},
    env, fs,
    io::{self, Write},
    path::{Path, PathBuf},
    process::Command,
};

#[derive(Default, Serialize)]
struct Catalog {
    apps: Vec<App>,
    packages: Vec<Package>,
    aur: BTreeSet<String>,
    warnings: Vec<String>,
    inputs: Vec<String>,
    tools: Vec<String>,
    #[serde(skip)]
    inventory_errors: BTreeMap<&'static str, String>,
}

impl Catalog {
    fn inventory_error(&mut self, source: &'static str, message: String) {
        if self
            .inventory_errors
            .insert(source, message.clone())
            .is_none()
        {
            self.warnings.push(message);
        }
    }
}

#[derive(Serialize)]
struct Package {
    name: String,
    repo: String,
    version: String,
    installed: String,
    description: String,
    size: i64,
    download: i64,
    provides: Vec<String>,
    explicit: bool,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    desktop: Vec<String>,
    #[serde(skip)]
    homepage: String,
}

fn entries(dir: &Path) -> Vec<PathBuf> {
    let mut paths: Vec<_> = fs::read_dir(dir)
        .into_iter()
        .flatten()
        .flatten()
        .map(|e| e.path())
        .collect();
    paths.sort();
    paths
}

fn query(binary: &str, args: &[&str]) -> Result<String, String> {
    let output = Command::new(binary)
        .args(args)
        .env("LC_ALL", "C")
        .output()
        .map_err(|e| e.to_string())?;
    if !output.status.success() {
        return Err(String::from_utf8_lossy(&output.stderr).trim().to_owned());
    }
    Ok(String::from_utf8_lossy(&output.stdout)
        .trim_end_matches(['\r', '\n'])
        .to_owned())
}

fn pacman(c: &mut Catalog) -> Result<(), String> {
    let dbpath = query("/usr/bin/pacman-conf", &["DBPath"])?;
    let repos = query("/usr/bin/pacman-conf", &["--repo-list"])?;
    let handle = alpm::Alpm::new("/", dbpath.as_str()).map_err(|e| e.to_string())?;
    let mut installed = BTreeMap::new();
    for pkg in handle.localdb().pkgs() {
        let desktop = pkg
            .files()
            .files()
            .iter()
            .filter_map(|f| {
                let name = std::str::from_utf8(f.name())
                    .ok()?
                    .strip_prefix("usr/share/applications/")?;
                (name.ends_with(".desktop") && !name.contains('/') && local::visible(name))
                    .then(|| name.to_owned())
            })
            .collect();
        installed.insert(
            pkg.name().to_owned(),
            Package {
                repo: "Local".into(),
                name: pkg.name().into(),
                version: String::new(),
                installed: pkg.version().as_str().into(),
                homepage: pkg.url().unwrap_or_default().into(),
                description: pkg.desc().unwrap_or_default().into(),
                size: pkg.isize(),
                download: 0,
                provides: pkg
                    .provides()
                    .into_iter()
                    .map(|v| v.name().to_owned())
                    .collect(),
                explicit: pkg.reason() == alpm::PackageReason::Explicit,
                desktop,
            },
        );
    }
    c.inputs
        .push(format!("{} installed pacman packages", installed.len()));
    for repo in repos.lines() {
        if !Path::new(&dbpath).join(format!("sync/{repo}.db")).is_file() {
            c.warnings
                .push(format!("{repo} has no local sync database."));
            continue;
        }
        let db = match handle.register_syncdb(repo, alpm::SigLevel::USE_DEFAULT) {
            Ok(db) => db,
            Err(e) => {
                c.warnings.push(format!("{repo}: {e}"));
                continue;
            }
        };
        let start = c.packages.len();
        for pkg in db.pkgs() {
            let local = installed.remove(pkg.name());
            c.packages.push(Package {
                name: pkg.name().into(),
                repo: repo.into(),
                version: pkg.version().as_str().into(),
                installed: local
                    .as_ref()
                    .map(|p| p.installed.clone())
                    .unwrap_or_default(),
                homepage: pkg.url().unwrap_or_default().into(),
                description: pkg.desc().unwrap_or_default().into(),
                size: local.as_ref().map_or(pkg.isize(), |p| p.size),
                download: pkg.size(),
                provides: pkg
                    .provides()
                    .into_iter()
                    .map(|v| v.name().to_owned())
                    .collect(),
                explicit: local.as_ref().is_some_and(|p| p.explicit),
                desktop: local.map(|p| p.desktop).unwrap_or_default(),
            });
        }
        c.inputs
            .push(format!("{repo} · {} packages", c.packages.len() - start));
    }
    c.packages.extend(installed.into_values());
    c.packages.sort_by(|a, b| a.name.cmp(&b.name));
    Ok(())
}

fn read_aur(c: &mut Catalog, path: &Path) {
    match fs::read_to_string(path) {
        Ok(s) => {
            c.aur = s
                .lines()
                .map(str::trim)
                .filter(|x| {
                    !x.is_empty()
                        && x.bytes()
                            .all(|b| b.is_ascii_alphanumeric() || b"@+._-".contains(&b))
                })
                .map(str::to_owned)
                .collect();
            c.inputs
                .push(format!("AUR · {} cached package names", c.aur.len()));
        }
        Err(e) => c
            .warnings
            .push(format!("Paru name cache unavailable ({e}).")),
    }
}

fn snapshot() -> Catalog {
    let mut c = Catalog::default();
    let home = env::var_os("HOME").map(PathBuf::from).unwrap_or_default();
    let cache = cache_dir();
    let data = data_dir();
    c.tools = [
        "pacman",
        "paru",
        "checkupdates",
        "paccache",
        "flatpak",
        "snap",
        "pkexec",
        "gio",
        "git",
        "curl",
    ]
    .into_iter()
    .filter(|name| Path::new("/usr/bin").join(name).is_file())
    .map(str::to_string)
    .collect();
    if let Err(e) = pacman(&mut c) {
        c.inventory_error("pacman", format!("pacman inventory unavailable. {e}"));
    }
    let a = cache.join("paru/packages.aur");
    let b = cache.join("btw/packages.aur");
    let modified = |p: &Path| p.metadata().and_then(|m| m.modified()).ok();
    read_aur(&mut c, if modified(&b) > modified(&a) { &b } else { &a });
    let mut apps = BTreeMap::new();
    metadata::load(&mut c, &mut apps, &data);
    local::add_local(&mut c, &mut apps, &home, &data);
    inspect::installed_snaps(&mut c, &mut apps);
    releases::merge(&mut c, &mut apps, &data);
    grouping::match_projects(&mut apps);
    grouping::add_aur(&c, &mut apps);
    c.apps = apps.into_values().collect();
    for a in &mut c.apps {
        a.finish();
    }
    c.apps.sort_by_cached_key(|a| a.name.to_lowercase());
    c
}

fn xdg(name: &str, sub: &str) -> PathBuf {
    env::var_os(name)
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .unwrap_or_else(|| PathBuf::from(env::var_os("HOME").unwrap_or_default()).join(sub))
}
fn data_dir() -> PathBuf {
    xdg("XDG_DATA_HOME", ".local/share")
}
fn cache_dir() -> PathBuf {
    xdg("XDG_CACHE_HOME", ".cache")
}

fn timed_query(
    seconds: u16,
    program: &str,
    args: &[&str],
    allowed: &[i32],
) -> Result<String, String> {
    let mut command = Command::new("/usr/bin/timeout");
    command
        .args(["-k", "3", &seconds.to_string(), program])
        .args(args)
        .env("LC_ALL", "C.UTF-8")
        .env("GIT_TERMINAL_PROMPT", "0")
        .env("NO_COLOR", "1");
    if program == "/usr/bin/checkupdates" {
        command
            .env_remove("CHECKUPDATES_DB")
            .env("CHECKUPDATES_DB", cache_dir().join("btw/checkupdates"));
    }
    let output = command.output().map_err(|e| e.to_string())?;
    // Paru can return 1 both for an empty result and for a failed query.
    let paru_error = program == "/usr/bin/paru"
        && args.first() == Some(&"-Qua")
        && output.status.code() == Some(1)
        && !output.stderr.iter().all(u8::is_ascii_whitespace);
    if paru_error || !allowed.contains(&output.status.code().unwrap_or(-1)) {
        let msg = String::from_utf8_lossy(&output.stderr);
        if output.status.code() == Some(124) {
            return Err(format!("{program} timed out."));
        }
        if msg.trim().is_empty() {
            return Err(format!("{program} returned {}.", output.status));
        }
        return Err(msg.trim().chars().take(1800).collect());
    }
    Ok(String::from_utf8_lossy(&output.stdout).trim_end().into())
}

fn dispatch() -> Result<i32, String> {
    use io::BufRead;
    let mut out = io::BufWriter::new(io::stdout());
    let Some(op) = env::args().nth(1) else {
        serde_json::to_writer(&mut out, &snapshot()).map_err(|e| e.to_string())?;
        out.flush().map_err(|e| e.to_string())?;
        return Ok(0);
    };
    let mut input = io::BufReader::new(io::stdin());
    let mut first = String::new();
    input.read_line(&mut first).map_err(|e| e.to_string())?;
    if first.len() > 1024 * 1024 {
        return Err("Request is too large.".into());
    }
    let parse = |e: serde_json::Error| e.to_string();
    let value = match op.as_str() {
        "review" => serde_json::to_value(transactions::plan(
            serde_json::from_str(&first).map_err(parse)?,
        )?)
        .map_err(parse)?,
        "apply" => {
            return transactions::execute(serde_json::from_str(&first).map_err(parse)?, input);
        }
        "image" => images::inspect(Path::new(
            &serde_json::from_str::<String>(&first).map_err(parse)?,
        ))?,
        _ => inspect::request(&op, serde_json::from_str(&first).map_err(parse)?)?,
    };
    serde_json::to_writer(&mut out, &value).map_err(parse)?;
    out.flush().map_err(|e| e.to_string())?;
    Ok(0)
}

fn main() {
    match dispatch() {
        Ok(code) => std::process::exit(code),
        Err(e) => {
            eprintln!("{e}");
            std::process::exit(1)
        }
    }
}
