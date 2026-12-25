//! Explicit online lookups and local inspection. Nothing here starts a transaction.
use super::{
    Catalog, Offer, Path, cache_dir, fs, grouping::Apps, query, timed_query, transactions::atom,
};
use serde_json::{Value, json};
use std::{
    io::{Read, Write},
    process::Command,
};

pub(crate) fn snap_id(name: &str) -> String {
    match name {
        "firefox" => "org.mozilla.firefox".into(),
        "thunderbird" => "org.mozilla.thunderbird".into(),
        "vlc" => "org.videolan.VLC".into(),
        "blender" => "org.blender.Blender".into(),
        "krita" => "org.kde.krita".into(),
        "obs-studio" => "com.obsproject.Studio".into(),
        "discord" => "com.discordapp.Discord".into(),
        "spotify" => "com.spotify.Client".into(),
        "code" => "com.visualstudio.code".into(),
        "telegram-desktop" => "org.telegram.desktop".into(),
        "slack" => "com.slack.Slack".into(),
        _ => format!("snap:{name}"),
    }
}

pub fn installed_snaps(c: &mut Catalog, apps: &mut Apps) {
    if !Path::new("/usr/bin/snap").is_file() {
        return;
    }
    let rows = match timed_query(5, "/usr/bin/snap", &["list"], &[0]) {
        Ok(s) => s,
        Err(e) => {
            c.inventory_error("snap", format!("Snap inventory unavailable. {e}"));
            return;
        }
    };
    merge_snaps(c, apps, &rows);
}

fn merge_snaps(c: &mut Catalog, apps: &mut Apps, rows: &str) {
    // A successfully read snapd inventory supersedes exported launchers,
    // which can remain after uninstall or refer to several apps in a snap.
    let mut lines = rows.lines().filter(|line| !line.trim().is_empty());
    if let Some(header) = lines.next()
        && !header.trim_start().starts_with("Name ")
        && !header.trim_start().starts_with("Name\t")
        && !header.trim_start().starts_with("No snaps are installed")
    {
        c.inventory_error("snap", "Unexpected snapd inventory format.".into());
        return;
    }
    for app in apps.values_mut() {
        app.offers.retain(|o| o.kind != "Snap");
    }
    let mut count = 0;
    for line in lines {
        let cols: Vec<_> = line.split_whitespace().collect();
        if cols.len() < 5 || !atom(cols[0]) {
            c.inventory_error("snap", "Incomplete snapd inventory.".into());
            continue;
        }
        let name = cols[0];
        let id = snap_id(name);
        let app = apps.entry(id.clone()).or_default();
        if app.name.is_empty() {
            app.name = name.into();
            app.id = id;
            app.summary = "Installed Snap".into();
        }
        app.add(Offer {
            kind: "Snap".into(),
            origin: "snapd".into(),
            package: name.into(),
            installed: cols[1].into(),
            channel: cols[3].rsplit('/').next().unwrap_or("stable").into(),
            evidence: format!(
                "Installed snap · revision {} · tracking {}",
                cols[2], cols[3]
            ),
            ..Default::default()
        });
        count += 1;
    }
    apps.retain(|_, a| !a.offers.is_empty());
    c.inputs.push(format!("snapd · {count} installed snaps"));
}

fn search_snap(term: &str) -> Result<Value, String> {
    if term.len() < 2
        || term.len() > 90
        || term.starts_with('-')
        || term.chars().any(char::is_control)
    {
        return Err("Enter a Snap search term.".into());
    }
    let rows = timed_query(25, "/usr/bin/snap", &["find", term], &[0])?;
    Ok(parse_snap_results(&rows))
}

fn parse_snap_results(rows: &str) -> Value {
    let mut found = vec![];
    for row in rows.lines().skip(1).take(80) {
        let cols: Vec<_> = row.split_whitespace().collect();
        if cols.len() < 5 || !atom(cols[0]) {
            continue;
        }
        let name = cols[0];
        found.push(json!({"id":snap_id(name),"name":name,"version":cols[1],"publisher":cols[2],"notes":cols[3],"summary":cols[4..].join(" ")}));
    }
    json!(found)
}

fn clean_lines(result: String) -> Vec<String> {
    result
        .lines()
        .filter(|s| !s.trim().is_empty())
        .map(|s| s.replace('\t', "   "))
        .collect()
}

fn updates(kind: &str, scope: &str) -> Result<Value, String> {
    let changes = match kind {
        "Arch" => timed_query(95, "/usr/bin/checkupdates", &["--nocolor"], &[0, 2])?,
        "AUR" => timed_query(55, "/usr/bin/paru", &["-Qua", "--color", "never"], &[0, 1])?,
        "Flatpak" if matches!(scope, "user" | "system") => timed_query(
            70,
            "/usr/bin/flatpak",
            &[
                "remote-ls",
                &format!("--{scope}"),
                "--updates",
                "--columns=application,version,branch,origin",
            ],
            &[0],
        )?,
        "Snap" => timed_query(35, "/usr/bin/snap", &["refresh", "--list"], &[0])?
            .lines()
            .skip(1)
            .collect::<Vec<_>>()
            .join("\n"),
        _ => return Err("Unknown update source.".into()),
    };
    Ok(json!(clean_lines(changes)))
}

fn aur_info(name: &str) -> Result<Value, String> {
    if !atom(name) {
        return Err("Invalid AUR target.".into());
    }
    let url = format!(
        "https://aur.archlinux.org/rpc/v5/info?arg%5B%5D={}",
        name.replace('+', "%2B")
    );
    let response = timed_query(
        22,
        "/usr/bin/curl",
        &[
            "-q",
            "-fsS",
            "--max-time",
            "20",
            "--max-filesize",
            "2000000",
            &url,
        ],
        &[0],
    )?;
    let object: Value =
        serde_json::from_str(&response).map_err(|_| "The AUR did not return package data.")?;
    let entry = &object["results"][0];
    if entry["Name"].as_str() != Some(name) {
        return Err("Package absent from the current AUR index.".into());
    }
    Ok(entry.clone())
}

fn aur_index() -> Result<Value, String> {
    let result = Command::new("/usr/bin/curl")
        .args([
            "-q",
            "-fsS",
            "--max-time",
            "55",
            "--max-filesize",
            "12000000",
            "https://aur.archlinux.org/packages.gz",
        ])
        .output()
        .map_err(|e| e.to_string())?;
    if !result.status.success() {
        return Err(String::from_utf8_lossy(&result.stderr).trim().to_owned());
    }
    let mut text = String::new();
    if result.stdout.starts_with(&[0x1f, 0x8b]) {
        flate2::read::GzDecoder::new(&result.stdout[..])
            .take(32_000_000)
            .read_to_string(&mut text)
            .map_err(|e| e.to_string())?;
    } else {
        text = String::from_utf8(result.stdout).map_err(|_| "Unreadable AUR index.")?;
    }
    let names: Vec<_> = text.lines().filter(|s| atom(s)).collect();
    if names.len() < 1000 || names.len() + 5 < text.lines().count() {
        return Err("The response was not a complete AUR name index.".into());
    }
    let base = cache_dir().join("btw");
    fs::create_dir_all(&base).map_err(|e| e.to_string())?;
    let tmp = base.join(format!(".names-{}", std::process::id()));
    let mut file = fs::File::create_new(&tmp).map_err(|e| e.to_string())?;
    file.write_all(names.join("\n").as_bytes())
        .map_err(|e| e.to_string())?;
    fs::rename(tmp, base.join("packages.aur")).map_err(|e| e.to_string())?;
    Ok(json!(names.len()))
}

// Clone a short bare history with hooks disabled. Read blobs directly; no
// checkout, no shell evaluation, and no trust in filenames from the tree.
fn recipes(name: &str, baseline: &str) -> Result<Value, String> {
    if !atom(name) {
        return Err("Invalid AUR target.".into());
    }
    let base = aur_info(name)
        .ok()
        .and_then(|v| {
            v["PackageBase"]
                .as_str()
                .filter(|s| atom(s))
                .map(str::to_owned)
        })
        .unwrap_or_else(|| name.into());
    let parent = cache_dir().join("btw");
    fs::create_dir_all(&parent).map_err(|e| e.to_string())?;
    let dir = parent.join(format!(
        "review-{}-{}",
        std::process::id(),
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap_or_default()
            .as_nanos()
    ));
    fs::create_dir(&dir).map_err(|e| e.to_string())?;
    let result = (|| {
        let path = dir.to_str().ok_or("Unsupported cache path.")?;
        timed_query(
            35,
            "/usr/bin/git",
            &[
                "-c",
                "core.hooksPath=/dev/null",
                "-c",
                "protocol.allow=never",
                "-c",
                "protocol.https.allow=always",
                "clone",
                "--bare",
                if baseline.is_empty() {
                    "--depth=2"
                } else {
                    "--depth=64"
                },
                "--quiet",
                "--",
                &format!("https://aur.archlinux.org/{base}.git"),
                path,
            ],
            &[0],
        )?;
        let git = |args: &[&str]| {
            let mut argv = vec!["--no-pager", "-C", path, "-c", "core.hooksPath=/dev/null"];
            argv.extend_from_slice(args);
            timed_query(8, "/usr/bin/git", &argv, &[0])
        };
        let commit = git(&["rev-parse", "HEAD"])?;
        let mut files = vec![];
        let mut remaining = 800_000;
        for row in git(&["ls-tree", "-rl", "HEAD"])?.lines().take(100) {
            let Some((spec, name)) = row.split_once('\t') else {
                continue;
            };
            let fields: Vec<_> = spec.split_whitespace().collect();
            if fields.len() != 4 || fields[1] != "blob" {
                continue;
            }
            let size = fields[3].parse::<usize>().unwrap_or(usize::MAX);
            let body = if size > remaining || size > 300_000 {
                "File exceeds preview limit.".into()
            } else {
                remaining -= size;
                let data = git(&["cat-file", "blob", fields[2]])?;
                if data.contains('\0') {
                    "Binary file.".into()
                } else {
                    data
                }
            };
            files.push(json!({"name":name,"body":body}));
        }
        files.sort_by_key(|v| v["name"] != "PKGBUILD");
        let prior = !baseline.is_empty()
            && baseline.len() == 40
            && baseline.bytes().all(|b| b.is_ascii_hexdigit())
            && git(&["merge-base", "--is-ancestor", baseline, "HEAD"]).is_ok();
        let diff = git(&[
            "diff",
            "--no-ext-diff",
            "--no-textconv",
            if prior { baseline } else { "HEAD^" },
            "HEAD",
            "--",
        ])
        .unwrap_or_default();
        Ok(
            json!({"base":base,"commit":commit,"baseline":prior,"files":files,"diff":diff.chars().take(240000).collect::<String>()}),
        )
    })();
    let _ = fs::remove_dir_all(&dir);
    result
}

fn package(name: &str, repo: &str) -> Result<Value, String> {
    if !atom(name) || !atom(repo) {
        return Err("Invalid repository or package name.".into());
    }
    let dbpath = query("/usr/bin/pacman-conf", &["DBPath"])?;
    let alpm = alpm::Alpm::new("/", dbpath.as_str()).map_err(|e| e.to_string())?;
    let local = alpm.localdb().pkg(name).ok();
    let candidate = if repo == "Local" {
        None
    } else {
        let repos = query("/usr/bin/pacman-conf", &["--repo-list"])?;
        if !repos.lines().any(|s| s == repo) {
            return Err("Repository is not configured.".into());
        }
        alpm.register_syncdb(repo, alpm::SigLevel::USE_DEFAULT)
            .map_err(|e| e.to_string())?
            .pkg(name)
            .ok()
    };
    let p = candidate
        .or(local)
        .ok_or("Package unavailable in the local database.")?;
    let versions = |items: alpm::AlpmList<&alpm::Dep>| {
        items.into_iter().map(|v| v.to_string()).collect::<Vec<_>>()
    };
    let required = local
        .map(|v| v.required_by().into_iter().collect::<Vec<_>>())
        .unwrap_or_default();
    let reason = local.map(|v| {
        if v.reason() == alpm::PackageReason::Explicit {
            "Explicitly installed"
        } else {
            "Installed as a dependency"
        }
    });
    let files = local
        .map(|v| {
            v.files()
                .files()
                .iter()
                .take(1500)
                .map(|f| format!("/{}", String::from_utf8_lossy(f.name())))
                .collect::<Vec<_>>()
        })
        .unwrap_or_default();
    Ok(
        json!({"name":p.name(),"version":p.version().as_str(),"summary":p.desc(),"url":p.url(),"maintainer":p.packager(),
        "size":p.isize(),"download":candidate.map(|p|p.size()),"installed":local.map(|p|p.version().as_str()),"reason":reason,
        "licenses":p.licenses().into_iter().collect::<Vec<_>>(),"depends":versions(p.depends()),"optional":versions(p.optdepends()),
        "provides":versions(p.provides()),"conflicts":versions(p.conflicts()),"required":required,"files":files,"fileCount":local.map(|p|p.files().files().len())}),
    )
}

pub fn request(op: &str, obj: Value) -> Result<Value, String> {
    let field = |s: &str| obj[s].as_str().unwrap_or_default();
    let pkg = field("package");
    match op {
        "updates" => updates(field("kind"), field("origin")),
        "archive" => crate::transactions::archive(field("path")),
        "owns" => {
            let path = field("path");
            if !Path::new(path).is_absolute()
                || path.len() > 4096
                || path.chars().any(char::is_control)
            {
                return Err("Enter an absolute path after owns:".into());
            }
            Ok(json!(clean_lines(timed_query(
                10,
                "/usr/bin/pacman",
                &["-Qoq", "--", path],
                &[0, 1]
            )?)))
        }
        "package" => package(pkg, field("origin")),
        "aur-info" => aur_info(pkg),
        "recipes" => recipes(pkg, field("baseline")),
        "dependency-paths" => crate::maintenance::paths(pkg),
        "arch-changes" => crate::maintenance::changes(pkg),
        "news" => crate::maintenance::news(),
        "aur-index" => aur_index(),
        "image-index" => crate::releases::refresh(),
        "snap-find" => search_snap(field("query").trim()),
        "orphans" => Ok(json!(clean_lines(timed_query(
            15,
            "/usr/bin/pacman",
            &["-Qdtq"],
            &[0, 1]
        )?))),
        "flatpak-info" => {
            let (remote, scope) = field("origin").split_once(" · ").ok_or("Missing remote")?;
            let branch = field("channel");
            if !matches!(scope, "user" | "system") || !atom(remote) || !atom(pkg) || !atom(branch) {
                return Err("Invalid Flatpak target.".into());
            }
            let target = format!("app/{pkg}/{}/{branch}", std::env::consts::ARCH);
            let opt = format!("--{scope}");
            let args = if field("installed").is_empty() {
                vec![
                    "remote-info",
                    opt.as_str(),
                    "--show-metadata",
                    remote,
                    &target,
                ]
            } else {
                vec!["info", opt.as_str(), "--show-permissions", &target]
            };
            Ok(json!(timed_query(30, "/usr/bin/flatpak", &args, &[0])?))
        }
        "flatpak-index" if matches!(field("origin"), "user" | "system") => {
            let scope = field("origin");
            Ok(json!(timed_query(
                100,
                "/usr/bin/flatpak",
                &["update", "--appstream", &format!("--{scope}")],
                &[0]
            )?))
        }
        _ => Err("Unknown query.".into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn snap_list_reconciles_exported_launchers_and_store_identity() {
        let mut apps = Apps::default();
        let mut cat = Catalog::default();
        for name in ["firefox", "old-launcher"] {
            apps.entry(snap_id(name)).or_default().add(Offer {
                kind: "Snap".into(),
                package: name.into(),
                installed: "Launcher present".into(),
                ..Default::default()
            });
        }
        merge_snaps(
            &mut cat,
            &mut apps,
            "Name Version Rev Tracking Publisher Notes\nfirefox 123.0 30 latest/stable mozilla -\neditor 3.2 12 v3/candidate project -",
        );
        assert!(cat.inventory_errors.is_empty());
        assert!(!apps.contains_key("snap:old-launcher"));
        assert_eq!(apps["org.mozilla.firefox"].offers.len(), 1);
        assert_eq!(apps["org.mozilla.firefox"].offers[0].installed, "123.0");
        assert_eq!(apps["snap:editor"].offers[0].channel, "candidate");
        let results = parse_snap_results(
            "Name Version Publisher Notes Summary\nfirefox 124 mozilla - Web browser",
        );
        assert_eq!(results[0]["id"], "org.mozilla.firefox");
        assert_eq!(results[0]["summary"], "Web browser");
        merge_snaps(&mut cat, &mut apps, "The daemon did not respond");
        assert!(cat.inventory_errors.contains_key("snap"));
        assert!(apps.contains_key("org.mozilla.firefox"));
    }
}
