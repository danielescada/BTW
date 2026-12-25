//! Convert a narrow set of user intents to argument vectors. The client
//! cannot provide a program, shell expression, privilege flag or raw options.
use crate::{Catalog, Path, cache_dir, data_dir, fs, images, terminal};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    collections::HashSet,
    io::{self, BufRead},
    os::unix::fs::OpenOptionsExt,
    process::Command,
};

#[derive(Deserialize, Serialize, Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Kind {
    Arch,
    #[serde(rename = "AUR")]
    Aur,
    Flatpak,
    Snap,
    AppImage,
    Local,
}

#[derive(Deserialize, Serialize, Debug, Clone, Copy, PartialEq, Eq, Hash)]
#[serde(rename_all = "lowercase")]
pub enum Action {
    Install,
    Remove,
    Upgrade,
    Clean,
    Import,
    Replace,
    Trash,
}

#[derive(Deserialize, Serialize, Debug, Clone)]
#[serde(deny_unknown_fields)]
pub struct Job {
    pub kind: Kind,
    pub action: Action,
    #[serde(default)]
    pub package: String,
    #[serde(default)]
    pub origin: String,
    #[serde(default)]
    pub channel: String,
    #[serde(default)]
    pub path: String,
    #[serde(default)]
    pub digest: String,
    #[serde(default)]
    pub installed: String,
    #[serde(default)]
    pub version: String,
}
#[derive(Serialize)]
pub struct Step {
    jobs: Vec<Job>,
    program: String,
    args: Vec<String>,
    changes: Vec<String>,
    notice: String,
    bytes: u64,
    token: String,
}

impl Step {
    fn fresh(jobs: Vec<Job>) -> Self {
        Self {
            jobs,
            program: String::new(),
            args: vec![],
            changes: vec![],
            notice: String::new(),
            bytes: 0,
            token: String::new(),
        }
    }
    fn provider(&mut self, program: &str, args: &[&str]) {
        self.program = format!("/usr/bin/{program}");
        self.args = args.iter().map(|s| s.to_string()).collect();
    }
    fn seal(&mut self, managed_file: Option<[i128; 5]>) {
        // Bind a review to resolved package versions and conflicts too. Paru
        // may return the same dependency set in a different order.
        let mut changes: Vec<_> = self.changes.iter().collect();
        changes.sort_unstable();
        let encoded =
            serde_json::to_vec(&(&self.jobs, &self.program, &self.args, changes, managed_file))
                .unwrap();
        self.token = format!("{:x}", Sha256::digest(encoded));
    }
}

pub fn atom(name: &str) -> bool {
    !name.is_empty()
        && name.len() < 256
        && !name.starts_with(['-', '.'])
        && name
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || b"+@._-".contains(&c))
}
fn flat_origin(job: &Job) -> Result<(&str, &str), String> {
    let (remote, scope) = job
        .origin
        .split_once(" · ")
        .ok_or("Missing Flatpak installation scope.")?;
    if !atom(remote) || !matches!(scope, "user" | "system") {
        return Err("Invalid Flatpak remote or installation.".into());
    }
    Ok((remote, scope))
}
fn inventory_available(j: &Job, cat: &Catalog) -> Result<(), String> {
    let key = match j.kind {
        Kind::Arch | Kind::Aur | Kind::Local => "pacman",
        Kind::Flatpak if matches!(j.action, Action::Upgrade | Action::Clean) => j.origin.as_str(),
        Kind::Flatpak => flat_origin(j)?.1,
        Kind::Snap => "snap",
        Kind::AppImage => return Ok(()),
    };
    if let Some(reason) = cat.inventory_errors.get(key) {
        return Err(format!(
            "{reason} Reload and verify the installed state before continuing."
        ));
    }
    Ok(())
}
// Only accept a local, regular Arch archive. Read metadata without installing it.
pub fn archive(file: &str) -> Result<serde_json::Value, String> {
    let path = Path::new(file);
    if !path.is_absolute()
        || !file.ends_with(".pkg.tar.zst")
        || file.chars().any(char::is_control)
        || !path.symlink_metadata().is_ok_and(|m| m.is_file())
    {
        return Err("Choose a regular .pkg.tar.zst file.".into());
    }
    let identity = crate::timed_query(30, "/usr/bin/pacman", &["-Qp", "--", file], &[0])?;
    let parts = identity.split_whitespace().collect::<Vec<_>>();
    let [name, version] = parts.as_slice() else {
        return Err("Cannot identify the package.".into());
    };
    if !atom(name) {
        return Err("Invalid package name.".into());
    }
    let mut source = fs::OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK)
        .open(path)
        .map_err(|e| e.to_string())?;
    if !source.metadata().is_ok_and(|m| m.is_file()) {
        return Err("Not a file.".into());
    }
    let mut hasher = Sha256::new();
    io::copy(&mut source, &mut hasher).map_err(|e| e.to_string())?;
    Ok(
        serde_json::json!({"package":name,"version":version,"digest":format!("{:x}",hasher.finalize())}),
    )
}

fn validate(j: &Job, cat: &Catalog) -> Result<(), String> {
    use Action::*;
    inventory_available(j, cat)?;
    if j.action == Clean {
        return Ok(());
    }
    if j.kind == Kind::AppImage {
        images::verify(j, &data_dir())?;
        return Ok(());
    }
    if j.kind == Kind::Local && j.action == Install {
        let meta = archive(&j.path)?;
        if j.origin != "Local archive"
            || meta["package"] != j.package
            || meta["version"] != j.version
            || meta["digest"] != j.digest
            || !j.installed.is_empty()
            || !j.channel.is_empty()
        {
            return Err("The archive changed. Select and review it again.".into());
        }
        if cat
            .packages
            .iter()
            .any(|p| p.name == j.package && !p.installed.is_empty())
        {
            return Err("This package is already installed. Use Updates.".into());
        }
        return Ok(());
    }
    if !j.path.is_empty() || !j.digest.is_empty() {
        return Err("Unexpected local path.".into());
    }
    if j.action == Upgrade {
        if !j.package.is_empty()
            || !j.channel.is_empty()
            || !j.installed.is_empty()
            || !j.version.is_empty()
            || (j.kind == Kind::Flatpak && !matches!(j.origin.as_str(), "user" | "system"))
            || (j.kind != Kind::Flatpak && !j.origin.is_empty())
            || j.kind == Kind::Local
        {
            return Err("Invalid upgrade request.".into());
        }
        return Ok(());
    }
    if !atom(&j.package) || !matches!(j.action, Install | Remove) {
        return Err("Invalid package name or action.".into());
    }
    let name = &j.package;
    let changed =
        || format!("{name} changed since the catalog was read. Reload and select it again.");
    match j.kind {
        Kind::Arch | Kind::Aur | Kind::Local => {
            let local = cat
                .packages
                .iter()
                .find(|p| p.name == *name && !p.installed.is_empty());
            if j.action == Remove {
                if j.installed.is_empty() || local.is_none_or(|p| p.installed != j.installed) {
                    return Err(changed());
                }
            } else {
                if local.is_some() {
                    return Err(format!(
                        "{name} is already installed. Use Updates to upgrade it."
                    ));
                }
                if j.kind == Kind::Arch {
                    if !atom(&j.origin)
                        || j.origin == "Local"
                        || !cat.packages.iter().any(|p| {
                            p.repo == j.origin && p.name == *name && p.version == j.version
                        })
                    {
                        return Err(changed());
                    }
                } else if j.kind != Kind::Aur || !cat.aur.contains(name) {
                    return Err(changed());
                }
            }
        }
        Kind::Flatpak => {
            let (_, scope) = flat_origin(j)?;
            if !atom(&j.channel) {
                return Err("Missing or invalid Flatpak branch.".into());
            }
            let offer = cat
                .apps
                .iter()
                .flat_map(|a| &a.offers)
                .find(|o| {
                    o.kind == "Flatpak"
                        && o.package == *name
                        && o.origin == j.origin
                        && o.channel == j.channel
                })
                .ok_or_else(changed)?;
            if offer.installed != j.installed
                || (j.action == Install) != offer.installed.is_empty()
                || (j.action == Install && offer.version != j.version)
            {
                return Err(changed());
            }
            if j.action == Install
                && let Some(other) = cat.apps.iter().flat_map(|a| &a.offers).find(|o| {
                    o.kind == "Flatpak"
                        && o.package == *name
                        && o.channel == j.channel
                        && o.origin.rsplit_once(" · ").is_some_and(|(_, s)| s == scope)
                        && !o.installed.is_empty()
                })
            {
                return Err(format!(
                    "{name} ({}) is already installed from {}. Choose another scope or branch.",
                    j.channel, other.origin
                ));
            }
        }
        Kind::Snap => {
            if !name
                .bytes()
                .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b"-_".contains(&b))
                || (j.action == Install
                    && !matches!(
                        j.channel.as_str(),
                        "" | "stable" | "candidate" | "beta" | "edge"
                    ))
            {
                return Err("Invalid Snap name or channel.".into());
            }
            let installed = cat
                .apps
                .iter()
                .flat_map(|a| &a.offers)
                .find(|o| o.kind == "Snap" && o.package == *name && !o.installed.is_empty());
            if installed.is_some() != (j.action == Remove)
                || installed.is_some_and(|o| o.installed != j.installed || o.channel != j.channel)
            {
                return Err(changed());
            }
        }
        Kind::AppImage => unreachable!(),
    }
    Ok(())
}

fn group(j: &Job) -> (u8, String) {
    use Action::*;
    use Kind::*;
    if j.kind == Local && j.action == Install {
        return (5, j.package.clone());
    }
    if j.action == Clean {
        return (11, format!("{:?} {}", j.kind, j.origin));
    }
    let order = match (j.kind, j.action) {
        (Arch, Upgrade) => 0,
        (Aur, Upgrade) => 1,
        (Flatpak, Upgrade) => 2,
        (Snap, Upgrade) => 3,
        (Arch | Local | Aur, Remove) => 4,
        (Arch, Install) => 5,
        (Aur, Install) => 6,
        (Flatpak, _) => 7,
        (Snap, _) => 8,
        (AppImage, _) => 9,
        _ => 10,
    };
    let key = match j.kind {
        Flatpak => format!("{:?} {}", j.action, j.origin),
        AppImage | Snap => j.package.clone(),
        _ => String::new(),
    };
    (order, key)
}

fn command(jobs: Vec<Job>, cat: &Catalog) -> Result<Step, String> {
    use Action::*;
    use Kind::*;
    if jobs.is_empty() || jobs.iter().any(|j| group(j) != group(&jobs[0])) {
        return Err("Invalid provider group.".into());
    }
    for job in &jobs {
        validate(job, cat)?;
    }
    let first = jobs[0].clone();
    let mut s = Step::fresh(jobs);
    match (first.kind, first.action) {
        (_, Clean) => {
            let clean = crate::maintenance::preview(&first)?;
            s.provider(clean.program, &[]);
            s.args = clean.args;
            s.changes = clean.changes;
            s.notice = clean.notice.into();
        }
        (Local, Install) => {
            s.provider(
                "pkexec",
                &[
                    "--disable-internal-agent",
                    "/usr/bin/pacman",
                    "-U",
                    "--needed",
                    "--",
                    &first.path,
                ],
            );
            s.notice = format!(
                "Local archive. Only install packages from a trusted publisher. Installation scripts can run as root.\nSHA-256  {}",
                first.digest
            );
        }
        (Arch, Install) | (Arch | Local | Aur, Remove) | (Arch, Upgrade) => {
            let action = first.action;
            s.provider("pkexec", &["--disable-internal-agent", "/usr/bin/pacman"]);
            match action {
                Install => {
                    s.args.extend(["-S", "--needed", "--"].map(String::from));
                    s.args
                        .extend(s.jobs.iter().map(|j| format!("{}/{}", j.origin, j.package)));
                    s.notice="Uses your current sync databases. If a mirror has moved on, perform a full system upgrade first.".into();
                }
                Remove => {
                    s.args.extend(["-R", "--"].map(String::from));
                    s.args.extend(s.jobs.iter().map(|j| j.package.clone()));
                    s.notice="pacman checks reverse dependencies. Configuration backups follow pacman’s normal rules.".into();
                }
                Upgrade => {
                    s.args.push("-Syu".into());
                    s.notice="Refresh repositories and upgrade the entire Arch system. Review Arch news and the final transaction in pacman. If interrupted after sync, finish the full upgrade before installing other packages.".into();
                }
                _ => unreachable!(),
            }
        }
        (Aur, Install | Upgrade) => {
            s.provider(
                "paru",
                &[
                    if first.action == Upgrade {
                        "-Sua"
                    } else {
                        "-S"
                    },
                    "--review",
                    "--nouseask",
                    "--nosudoloop",
                    "--pacman",
                    "/usr/bin/pacman",
                    "--sudo",
                    "/usr/bin/pkexec",
                    "--sudoflags=--disable-internal-agent",
                ],
            );
            if first.action == Install {
                s.args.extend(["--needed", "--"].map(String::from));
                s.args
                    .extend(s.jobs.iter().map(|j| format!("aur/{}", j.package)));
            }
            s.notice="Update Arch first. Community build files run as your user. Review the files and dependencies in Paru before approving. Paru may install the result without another pacman prompt. Press q to leave the review pager.".into();
        }
        (Flatpak, Upgrade) => {
            s.provider("flatpak", &["update", &format!("--{}", first.origin)]);
            s.notice="Update apps and shared runtimes in this installation. Flatpak shows the final permissions and sizes.".into();
        }
        (Flatpak, Install | Remove) => {
            let (remote, scope) = flat_origin(&first)?;
            s.provider(
                "flatpak",
                &[
                    if first.action == Install {
                        "install"
                    } else {
                        "uninstall"
                    },
                    &format!("--{scope}"),
                    "--app",
                ],
            );
            if first.action == Install {
                s.args.push(remote.into())
            }
            s.args.extend(
                s.jobs
                    .iter()
                    .map(|j| format!("app/{}/{}/{}", j.package, std::env::consts::ARCH, j.channel)),
            );
            s.notice="Flatpak will show the final refs and runtime changes. Removing an app keeps its user data.".into();
        }
        (Snap, Install | Remove | Upgrade) => {
            let verb = match first.action {
                Install => "install",
                Remove => "remove",
                _ => "refresh",
            };
            s.provider("snap", &[verb]);
            if first.action != Upgrade {
                s.args.push(first.package)
            }
            if first.action == Install && !first.channel.is_empty() {
                s.args.push(format!("--channel={}", first.channel))
            }
            s.notice="snapd manages this system-wide operation. It may start immediately after approval.".into();
        }
        (AppImage, _) => {
            s.notice = images::verify(&first, &data_dir())?;
        }
        _ => return Err("Unsupported operation.".into()),
    }
    Ok(s)
}

fn check_provider(step: &Step) -> Result<(), String> {
    if !step.program.is_empty() && !Path::new(&step.program).is_file() {
        return Err(format!("{} is unavailable on this computer.", step.program));
    }
    if step.program.ends_with("/paru") && !Path::new("/usr/bin/pkexec").is_file() {
        return Err("Paru requires pkexec for authorization.".into());
    }
    if step.program.ends_with("/paru") || step.program.ends_with("/pkexec") {
        let db = crate::query("/usr/bin/pacman-conf", &["DBPath"])?;
        if Path::new(&db).join("db.lck").exists() {
            return Err("pacman’s database is locked. Wait for the other transaction to finish, then review again.".into());
        }
    }
    Ok(())
}

fn preview(s: &mut Step) -> Result<(), String> {
    check_provider(s)?;
    let j = &s.jobs[0];
    if matches!(j.action, Action::Upgrade | Action::Clean) {
        return Ok(());
    }
    if s.program.ends_with("/pkexec") {
        let remove = j.action == Action::Remove;
        let mut args = vec![
            if remove {
                "-Rp"
            } else if j.kind == Kind::Local {
                "-Up"
            } else {
                "-Sp"
            },
            "--print-format",
            "%r|%n|%v|%s",
        ];
        if !remove {
            args.push("--needed")
        }
        args.extend(
            s.args
                .iter()
                .skip_while(|v| v.as_str() != "--")
                .map(String::as_str),
        );
        let report = crate::query("/usr/bin/pacman", &args)
            .map_err(|e| e.chars().take(2400).collect::<String>())?;
        for line in report.lines() {
            if let [repo, name, version, bytes] = line.split('|').collect::<Vec<_>>().as_slice() {
                s.changes.push(format!("{repo}/{name}  {version}"));
                if !remove {
                    s.bytes += bytes.parse::<u64>().unwrap_or(0)
                }
            }
        }
        if s.changes.is_empty() {
            return Err("No pacman changes remain. Reload the catalog.".into());
        }
    } else if s.program.ends_with("/paru") {
        // Paru accepts aur/<name> for -S, but -Po resolves bare names.
        let mut args = vec!["-Po", "--aur", "--"];
        args.extend(s.jobs.iter().map(|job| job.package.as_str()));
        match crate::timed_query(35, "/usr/bin/paru", &args, &[0, 1]) {
            Ok(text) if !text.trim().is_empty() => {
                interpret_order(&text, s)?;
            }
            Ok(_) => s
                .notice
                .push_str("\nNo dependency preview returned. Check the final plan in Paru."),
            Err(e) => s.notice.push_str(&format!(
                "\nDependency preview unavailable. Paru will resolve the final plan. {}",
                e.chars().take(250).collect::<String>()
            )),
        }
    }
    Ok(())
}

fn interpret_order(text: &str, s: &mut Step) -> Result<(), String> {
    for line in text.lines() {
        let fields: Vec<_> = line.split_whitespace().collect();
        let translated = match fields.as_slice() {
            ["MISSING", name, ..] => {
                return Err(format!(
                    "Paru cannot find {name}. Refresh the AUR index and review again."
                ));
            }
            ["CONFLICT", "INNER", a, b, ..] => {
                return Err(format!(
                    "{a} and {b} conflict. Choose one of them in the queue."
                ));
            }
            ["CONFLICT", "LOCAL", a, b, ..] => {
                format!("Conflict · {a} may replace the installed {b}.")
            }
            [
                source @ ("REPO" | "INSTALL" | "AUR"),
                reason,
                repo,
                name,
                ..,
            ] => {
                let role = match *reason {
                    "TARGET" => "Requested",
                    "DEP" => "Dependency",
                    "MAKE" => "Build dependency",
                    _ => *reason,
                };
                let target = if *source == "AUR" {
                    format!("aur/{name}")
                } else {
                    format!("{repo}/{name}")
                };
                format!("{role} · {target}")
            }
            _ => line.to_owned(),
        };
        s.changes.push(translated);
    }
    Ok(())
}

fn unique(jobs: &[Job]) -> Result<(), String> {
    if jobs.is_empty() || jobs.len() > 256 {
        return Err("Choose between 1 and 256 changes.".into());
    }
    let mut seen = HashSet::new();
    for j in jobs {
        let key = if j.action == Action::Clean {
            format!(
                "cleanup:{:?}:{}",
                j.kind,
                if j.kind == Kind::Flatpak {
                    &j.origin
                } else {
                    ""
                }
            )
        } else if j.action == Action::Upgrade {
            format!("update:{:?}:{}", j.kind, j.origin)
        } else {
            match j.kind {
                Kind::Arch | Kind::Aur | Kind::Local => format!("pacman:{}", j.package),
                Kind::Flatpak => format!(
                    "flatpak:{}:{}:{}",
                    j.origin.rsplit_once(" · ").map(|(_, s)| s).unwrap_or(""),
                    j.package,
                    j.channel
                ),
                _ => format!("{:?}:{}", j.kind, j.package),
            }
        };
        if !seen.insert(key) {
            return Err(format!("Conflicting requests for {}.", j.package));
        }
    }
    Ok(())
}

fn reviewed(jobs: Vec<Job>, cat: &Catalog) -> Result<Step, String> {
    let mut step = command(jobs, cat)?;
    preview(&mut step)?;
    let first = &step.jobs[0];
    let file = if first.kind == Kind::AppImage && first.action != Action::Import {
        Some(images::identity(first, &data_dir())?)
    } else {
        None
    };
    step.seal(file);
    Ok(step)
}

pub fn plan(mut jobs: Vec<Job>) -> Result<Vec<Step>, String> {
    unique(&jobs)?;
    let cat = crate::snapshot();
    jobs.sort_by_key(group);
    let mut steps = vec![];
    for batch in jobs.chunk_by(|a, b| group(a) == group(b)) {
        steps.push(reviewed(batch.to_vec(), &cat)?);
    }
    Ok(steps)
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Approved {
    jobs: Vec<Job>,
    token: String,
    size: [u16; 2],
}

pub fn execute(request: Approved, input: impl BufRead + Send + 'static) -> Result<i32, String> {
    if unsafe { libc::geteuid() } == 0 {
        return Err("Run BTW as your regular user.".into());
    }
    unique(&request.jobs)?;
    let base = cache_dir().join("btw");
    fs::create_dir_all(&base).map_err(|e| e.to_string())?;
    let lock = fs::OpenOptions::new()
        .create(true)
        .write(true)
        .truncate(false)
        .mode(0o600)
        .custom_flags(libc::O_NOFOLLOW)
        .open(base.join("transaction.lock"))
        .map_err(|e| e.to_string())?;
    lock.try_lock()
        .map_err(|_| "Another BTW transaction is active.")?;
    let step = reviewed(request.jobs, &crate::snapshot())?;
    if request.token != step.token {
        return Err("The selection, file or dependency plan changed after review. Check the remaining queue and review it again.".into());
    }
    let first = &step.jobs[0];
    if first.kind == Kind::AppImage {
        if first.action != Action::Trash {
            if first.origin.starts_with("GitHub · ") {
                println!("Downloading {} and verifying SHA-256…\r", first.package);
            } else {
                println!("Copying {} and verifying SHA-256…\r", first.package);
            }
        }
        images::apply(first, &data_dir())?;
        println!("AppImage operation complete.");
        return Ok(0);
    }
    let mut provider = Command::new(&step.program);
    provider.args(&step.args);
    let exit =
        terminal::run(provider, request.size, input, io::stdout()).map_err(|e| e.to_string())?;
    if exit == 0 && !matches!(first.action, Action::Upgrade | Action::Clean) {
        let refreshed = crate::snapshot();
        for j in &step.jobs {
            inventory_available(j, &refreshed)?;
            let installed = match j.kind {
                Kind::Aur | Kind::Arch | Kind::Local => refreshed
                    .packages
                    .iter()
                    .any(|p| p.name == j.package && !p.installed.is_empty()),
                Kind::Flatpak | Kind::Snap => {
                    refreshed.apps.iter().flat_map(|a| &a.offers).any(|o| {
                        o.package == j.package
                            && !o.installed.is_empty()
                            && if j.kind == Kind::Flatpak {
                                o.kind == "Flatpak"
                                    && o.origin == j.origin
                                    && o.channel == j.channel
                            } else {
                                o.kind == "Snap"
                            }
                    })
                }
                _ => false,
            };
            if installed != (j.action == Action::Install) {
                return Err(format!(
                    "Could not verify the requested change for {}. Check the refreshed catalog.",
                    j.package
                ));
            }
        }
    }
    Ok(exit)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    pub(super) fn job(kind: &str, action: &str, package: &str) -> Job {
        serde_json::from_value(json!({"kind":kind,"action":action,"package":package})).unwrap()
    }
    #[test]
    fn missing_inventory_is_scoped_and_never_proves_removal() {
        let mut c = Catalog::default();
        let mut flat = job("Flatpak", "upgrade", "");
        flat.origin = "user".into();
        c.inventory_error("user", "Cannot read user Flatpaks.".into());
        assert!(command(vec![flat.clone()], &c).is_err());
        flat.origin = "system".into();
        assert!(command(vec![flat], &c).is_ok());
        c.inventory_error("pacman", "Unavailable".into());
        assert!(inventory_available(&job("Arch", "remove", "editor"), &c).is_err());
        assert!(command(vec![job("AUR", "upgrade", "")], &c).is_err());
        assert!(command(vec![job("Snap", "upgrade", "")], &c).is_ok());
    }
    #[test]
    fn review_catches_changed_dependencies_and_replaced_images() {
        let mut s = Step::fresh(vec![job("Arch", "install", "app")]);
        s.changes = vec!["extra/app  1".into(), "extra/dep  1".into()];
        s.seal(None);
        let first = s.token.clone();
        s.changes.reverse();
        s.seal(None);
        assert_eq!(s.token, first);
        s.changes[0] = "extra/dep  2".into();
        s.seal(None);
        assert_ne!(s.token, first);
        s.seal(Some([0, 1, 2, 3, 4]));
        let before = s.token.clone();
        s.seal(Some([0, 1, 2, 3, 5]));
        assert_ne!(s.token, before);
    }
    #[test]
    fn untrusted_arguments_are_rejected() {
        let mut c = Catalog::default();
        for bad in [
            "--overwrite",
            "../x",
            "firefox;id",
            "group/name",
            "a b",
            "-u",
            "a\nb",
            "x:7",
        ] {
            c.aur.insert(bad.to_owned());
            assert!(command(vec![job("AUR", "install", bad)], &c).is_err());
        }
        let mut flat = job("Flatpak", "upgrade", "");
        flat.origin = "--danger".into();
        assert!(command(vec![flat], &c).is_err());
    }
    #[test]
    fn use_full_upgrades_and_request_paru_review() {
        let c = Catalog::default();
        let upgrade = command(vec![job("Arch", "upgrade", "")], &c).unwrap();
        assert_eq!(
            upgrade.args,
            ["--disable-internal-agent", "/usr/bin/pacman", "-Syu"]
        );
        let mut c = c;
        c.aur.insert("test-bin".into());
        let aur = command(vec![job("AUR", "install", "test-bin")], &c).unwrap();
        assert_eq!(aur.program, "/usr/bin/paru");
        assert!(aur.args.contains(&"--review".to_string()));
        assert!(
            aur.args
                .contains(&"--sudoflags=--disable-internal-agent".to_string())
        );
        assert!(aur.args.ends_with(&["--".into(), "aur/test-bin".into()]));
        assert!(!aur.args.contains(&"--noconfirm".into()));
        assert!(unique(&[job("Arch", "remove", "abc"), job("AUR", "install", "abc")]).is_err());
    }
    #[test]
    fn order_distinguishes_replacement_and_impossible_combination() {
        let mut step = Step::fresh(vec![]);
        interpret_order(
            "REPO MAKE extra pnpm\nINSTALL DEP extra electron\nCONFLICT LOCAL app-git app-bin app",
            &mut step,
        )
        .unwrap();
        assert_eq!(step.changes[0], "Build dependency · extra/pnpm");
        assert_eq!(step.changes[1], "Dependency · extra/electron");
        assert!(step.changes[2].contains("installed app-bin"));
        assert!(interpret_order("CONFLICT INNER a b", &mut step).is_err());
        assert!(interpret_order("MISSING foo", &mut step).is_err());
    }
    #[test]
    fn scopes_branches_and_stale_selections() {
        let mut c = Catalog::default();
        let mut flat = job("Flatpak", "install", "org.example.Editor");
        flat.origin = "my-remote · user".into();
        flat.channel = "beta".into();
        assert!(command(vec![flat.clone()], &c).is_err());
        c.apps.push(crate::App {
            offers: vec![crate::Offer {
                kind: "Flatpak".into(),
                origin: flat.origin.clone(),
                package: flat.package.clone(),
                channel: flat.channel.clone(),
                ..Default::default()
            }],
            ..Default::default()
        });
        let cmd = command(vec![flat.clone()], &c).unwrap();
        c.apps[0].offers.push(crate::Offer {
            kind: "Flatpak".into(),
            package: flat.package.clone(),
            channel: "beta".into(),
            origin: "other · user".into(),
            installed: "1.2".into(),
            ..Default::default()
        });
        assert!(command(vec![flat.clone()], &c).is_err());
        c.apps[0].offers[1].origin = "other · system".into();
        assert!(command(vec![flat.clone()], &c).is_ok());
        c.apps[0].offers[1].origin = "other · user".into();
        c.apps[0].offers[1].channel = "stable".into();
        assert!(command(vec![flat], &c).is_ok());
        assert_eq!(&cmd.args[..4], ["install", "--user", "--app", "my-remote"]);
        assert!(cmd.args[4].ends_with("/beta"));
        let snap = command(vec![job("Snap", "install", "firefox")], &c).unwrap();
        assert_eq!(snap.args, ["install", "firefox"]);
    }
}
