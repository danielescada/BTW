//! Read-only previews. Only the normal reviewed transaction path runs cleanup.
use crate::{
    cache_dir, entries, timed_query,
    transactions::{Job, Kind, atom},
};
use serde_json::{Value, json};
use std::{
    collections::{HashSet, VecDeque},
    path::Path,
};

pub struct Cleanup {
    pub program: &'static str,
    pub args: Vec<String>,
    pub changes: Vec<String>,
    pub notice: &'static str,
}

pub fn preview(j: &Job) -> Result<Cleanup, String> {
    if !j.package.is_empty()
        || !j.path.is_empty()
        || !j.digest.is_empty()
        || !j.version.is_empty()
        || !j.installed.is_empty()
        || !j.channel.is_empty()
    {
        return Err("Unexpected cleanup arguments.".into());
    }
    match j.kind {
        Kind::Flatpak if matches!(j.origin.as_str(), "user" | "system") => Ok(Cleanup {
            program: "flatpak",
            args: vec![
                "uninstall".into(),
                format!("--{}", j.origin),
                "--unused".into(),
            ],
            changes: vec![],
            notice: "Flatpak will list unused refs and ask for confirmation in the terminal. Check the list before answering.",
        }),
        Kind::Local if j.origin == "orphans" => {
            let list = timed_query(15, "/usr/bin/pacman", &["-Qdtq"], &[0, 1])?;
            let changes: Vec<String> = list.lines().map(String::from).collect();
            if changes.is_empty() || changes.iter().any(|p| !atom(p)) {
                return Err("No removable orphans found.".into());
            }
            let mut args = vec![
                "--disable-internal-agent".into(),
                "/usr/bin/pacman".into(),
                "-R".into(),
                "--".into(),
            ];
            args.extend(changes.iter().cloned());
            Ok(Cleanup {
                program: "pkexec",
                args,
                changes,
                notice: "Remove all listed orphan packages. Review the list and confirm in pacman.",
            })
        }
        Kind::Arch | Kind::Aur if matches!(j.origin.as_str(), "1" | "2" | "3" | "5") => {
            let aur = j.kind == Kind::Aur;
            let mut options = vec!["--nocolor".to_owned(), "-k".into(), j.origin.clone()];
            if aur {
                let root = cache_dir().join("paru/clone");
                if root.symlink_metadata().is_err() || root.is_symlink() {
                    return Err("No local Paru build cache found.".into());
                }
                for dir in entries(&root) {
                    if dir.is_symlink()
                        || !dir.is_dir()
                        || !dir.file_name().and_then(|v| v.to_str()).is_some_and(atom)
                    {
                        continue;
                    }
                    let name = dir
                        .to_str()
                        .filter(|n| n.starts_with('/') && !n.chars().any(char::is_control))
                        .ok_or("Invalid cache path.")?;
                    options.extend(["-c".into(), name.into()]);
                }
                if options.len() == 3 {
                    return Err("No Paru build directories found.".into());
                }
            }
            let mut preview = vec!["-d", "-vv"];
            preview.extend(options.iter().map(String::as_str));
            let list = timed_query(45, "/usr/bin/paccache", &preview, &[0])?;
            let changes: Vec<_> = list
                .lines()
                .filter(|l| l.starts_with('/'))
                .map(String::from)
                .collect();
            if changes.is_empty() {
                return Err("No old package archives found for this retention setting.".into());
            }
            let total: u64 = changes
                .iter()
                .filter_map(|p| Path::new(p).symlink_metadata().ok())
                .map(|m| m.len())
                .sum();
            let mut args = if aur {
                vec![]
            } else {
                vec![
                    "--disable-internal-agent".into(),
                    "/usr/bin/paccache".into(),
                ]
            };
            args.push("-r".into());
            args.extend(options);
            let mut changes = changes;
            changes.insert(
                0,
                format!(
                    "{} files · {:.1} MiB",
                    changes.len(),
                    total as f64 / 1048576.
                ),
            );
            Ok(Cleanup {
                program: if aur { "paccache" } else { "pkexec" },
                args,
                changes,
                notice: "Permanently remove older package archives and signatures. Installed software and build recipes stay in place.",
            })
        }
        _ => Err("Unsupported cleanup request.".into()),
    }
}

pub fn paths(name: &str) -> Result<Value, String> {
    if !atom(name) {
        return Err("Invalid package name.".into());
    }
    let path = crate::query("/usr/bin/pacman-conf", &["DBPath"])?;
    let db = alpm::Alpm::new("/", path.as_str()).map_err(|e| e.to_string())?;
    let local = db.localdb();
    let mut queue = VecDeque::from([vec![name.to_owned()]]);
    let mut seen = HashSet::from([name.to_owned()]);
    let mut paths = Vec::new();
    let mut count = 0;
    // One shortest route per root. Bound the work on core libraries.
    while let Some(mut route) = queue.pop_front() {
        let p = local
            .pkg(route.last().unwrap().as_str())
            .map_err(|_| "Package no longer installed.")?;
        if p.reason() == alpm::PackageReason::Explicit {
            route.reverse();
            paths.push(route);
        } else {
            for parent in p.required_by() {
                if seen.insert(parent.clone()) {
                    let mut next = route.clone();
                    next.push(parent);
                    queue.push_back(next);
                }
            }
        }
        count += 1;
        if count >= 160 || paths.len() >= 24 {
            break;
        }
    }
    Ok(json!({"paths":paths,"limited":!queue.is_empty()}))
}

pub fn changes(name: &str) -> Result<Value, String> {
    if !atom(name) {
        return Err("Invalid package.".into());
    }
    let path = cache_dir().join("btw/checkupdates");
    let db = alpm::Alpm::new("/", path.to_str().ok_or("Invalid update database path.")?)
        .map_err(|e| e.to_string())?;
    let installed = db
        .localdb()
        .pkg(name)
        .map_err(|_| "Installed package unavailable.")?;
    let deps = |p: &alpm::Package| {
        p.depends()
            .into_iter()
            .map(|d| d.name().to_owned())
            .collect::<std::collections::BTreeSet<_>>()
    };
    let old = deps(installed);
    for repo in crate::query("/usr/bin/pacman-conf", &["--repo-list"])?.lines() {
        let Ok(sync) = db.register_syncdb(repo, alpm::SigLevel::USE_DEFAULT) else {
            continue;
        };
        if let Ok(p) = sync.pkg(name) {
            let new = deps(p);
            let log =
                timed_query(5, "/usr/bin/pacman", &["-Qc", "--", name], &[0]).unwrap_or_default();
            return Ok(
                json!({"added":new.difference(&old).collect::<Vec<_>>(),"removed":old.difference(&new).collect::<Vec<_>>(),"description":p.desc(),"download":p.size(),"url":p.url(),"changelog":log.chars().take(8000).collect::<String>()}),
            );
        }
    }
    Err("Check for updates again to refresh package metadata.".into())
}

pub fn news() -> Result<Value, String> {
    let xml = timed_query(
        18,
        "/usr/bin/curl",
        &[
            "-q",
            "-fsS",
            "--max-time",
            "15",
            "--max-filesize",
            "2000000",
            "https://archlinux.org/feeds/news/",
        ],
        &[0],
    )?;
    let doc = roxmltree::Document::parse(&xml).map_err(|_| "Invalid Arch news feed.")?;
    let mut rows = vec![];
    for item in doc.descendants().filter(|n| n.has_tag_name("item")).take(8) {
        let field = |tag: &str| {
            item.children()
                .find(|n| n.has_tag_name(tag))
                .and_then(|n| n.text())
                .unwrap_or("")
        };
        let link = field("link");
        if link.starts_with("https://archlinux.org/news/") {
            rows.push(json!({"title":field("title"),"link":link,"date":field("pubDate")}));
        }
    }
    if rows.is_empty() {
        return Err("No Arch news available.".into());
    }
    Ok(json!(rows))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn cleanup_has_fixed_targets_and_keeps_confirmation() {
        let job = |kind: &str, origin: &str| {
            serde_json::from_value::<Job>(json!({"kind":kind,"origin":origin,"action":"clean"}))
                .unwrap()
        };
        for j in [
            job("Arch", "0"),
            job("Flatpak", "--all"),
            job("AUR", "/tmp"),
            job("Snap", "system"),
        ] {
            assert!(preview(&j).is_err());
        }
        let mut j = job("Flatpak", "user");
        assert_eq!(
            preview(&j).unwrap().args,
            ["uninstall", "--user", "--unused"]
        );
        j.path = "/tmp".into();
        assert!(preview(&j).is_err());
    }
}
