//! A small, explicit registry. No remote can redirect a project to a different
//! repository or provide command-line options. Network access is user-initiated.
use crate::{
    Catalog, Offer, Path, PathBuf, cache_dir, fs,
    grouping::Apps,
    images,
    transactions::{Action, Job},
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{
    fs::File,
    io::Write,
    process::{Command, Stdio},
};

struct Project {
    id: &'static str,
    name: &'static str,
    repo: &'static str,
}
const PROJECTS: &[Project] = &[
    Project {
        id: "com.heroicgameslauncher.hgl",
        name: "Heroic",
        repo: "Heroic-Games-Launcher/HeroicGamesLauncher",
    },
    Project {
        id: "org.localsend.localsend_app",
        name: "LocalSend",
        repo: "localsend/localsend",
    },
    Project {
        id: "md.obsidian.Obsidian",
        name: "Obsidian",
        repo: "obsidianmd/obsidian-releases",
    },
    Project {
        id: "org.freecad.FreeCAD",
        name: "FreeCAD",
        repo: "FreeCAD/FreeCAD",
    },
];

#[derive(Serialize, Deserialize, Clone)]
struct Release {
    url: String,
    version: String,
    digest: String,
    size: u64,
}
impl Project {
    fn package(&self) -> String {
        format!("{}.AppImage", self.name)
    }
    fn cache(&self) -> PathBuf {
        cache_dir().join("btw/releases").join(self.id)
    }
    fn receipt(&self, data: &Path) -> PathBuf {
        data.join("btw/receipts").join(self.id)
    }
    fn origin(&self) -> String {
        format!("GitHub · {}", self.repo)
    }
    fn valid(&self, r: &Release) -> bool {
        let prefix = format!("https://github.com/{}/releases/download/", self.repo);
        let Some(tail) = r.url.strip_prefix(&prefix) else {
            return false;
        };
        let Some((tag, name)) = tail.split_once('/') else {
            return false;
        };
        tag == r.version
            && crate::transactions::atom(tag)
            && crate::transactions::atom(name)
            && name.ends_with(".AppImage")
            && r.digest.len() == 64
            && r.digest.bytes().all(|b| b.is_ascii_hexdigit())
            && (1024..=2_147_483_648).contains(&r.size)
    }
    fn read(&self, path: &Path) -> Option<Release> {
        let r = serde_json::from_slice(&fs::read(path).ok()?).ok()?;
        self.valid(&r).then_some(r)
    }
    fn parse_api(&self, api: &Value) -> Result<Release, String> {
        let arch = std::env::consts::ARCH;
        let version = api["tag_name"].as_str().ok_or("No published release.")?;
        let list = api["assets"].as_array().ok_or("Missing assets.")?;
        let mut options = list.iter().filter_map(|a| {
            let name = a["name"].as_str()?;
            if !name.ends_with(".AppImage") {
                return None;
            }
            let native = match arch {
                "x86_64" => {
                    name.contains("x86_64")
                        || name.contains("x86-64")
                        || (self.name == "Obsidian"
                            && name
                                == format!("Obsidian-{}.AppImage", version.trim_start_matches('v')))
                }
                "aarch64" => name.contains("arm64") || name.contains("aarch64"),
                _ => false,
            };
            if !native {
                return None;
            }
            let r = Release {
                url: a["browser_download_url"].as_str()?.into(),
                version: version.into(),
                size: a["size"].as_u64()?,
                digest: a["digest"].as_str()?.strip_prefix("sha256:")?.into(),
            };
            (self.valid(&r) && r.url.ends_with(&format!("/{name}"))).then_some(r)
        });
        let r = options
            .next()
            .ok_or("No matching AppImage with a SHA-256 checksum.")?;
        if options.next().is_some() {
            return Err("More than one eligible asset.".into());
        }
        Ok(r)
    }
    fn refresh(&self) -> Result<(), String> {
        let body = crate::timed_query(
            20,
            "/usr/bin/curl",
            &[
                "-q",
                "-fsS",
                "--max-filesize",
                "3000000",
                "--max-time",
                "18",
                &format!("https://api.github.com/repos/{}/releases/latest", self.repo),
            ],
            &[0],
        )?;
        let api: Value = serde_json::from_str(&body).map_err(|e| e.to_string())?;
        let release = self.parse_api(&api)?;
        store(&self.cache(), &release)
    }
}

fn store(dest: &Path, r: &Release) -> Result<(), String> {
    fs::create_dir_all(dest.parent().unwrap()).map_err(|e| e.to_string())?;
    let tmp = dest.with_extension(format!("{}.part", std::process::id()));
    let mut f = File::create_new(&tmp).map_err(|e| e.to_string())?;
    serde_json::to_writer(&mut f, r).map_err(|e| e.to_string())?;
    f.flush().map_err(|e| e.to_string())?;
    fs::rename(&tmp, dest).map_err(|e| e.to_string())?;
    Ok(())
}

pub fn refresh() -> Result<Value, String> {
    let failures: Vec<String> = PROJECTS
        .iter()
        .filter_map(|p| p.refresh().err().map(|e| format!("{} · {e}", p.name)))
        .collect();
    if failures.len() == PROJECTS.len() {
        return Err(failures.join("\n"));
    }
    Ok(json!({"count":PROJECTS.len()-failures.len(),"errors":failures}))
}

pub fn merge(c: &mut Catalog, apps: &mut Apps, data: &Path) {
    let mut count = 0;
    for p in PROJECTS {
        let file = images::directory(data).join(p.package());
        let installed = p.read(&p.receipt(data)).filter(|_| file.is_file());
        if file.exists() && installed.is_none() {
            continue;
        } // a manual import with the same filename
        let Some(release) = p.read(&p.cache()).or_else(|| installed.clone()) else {
            continue;
        };
        let id = format!("appimage:{}", file.display());
        apps.remove(&id);
        let a = apps.entry(p.id.into()).or_default();
        if a.name.is_empty() {
            a.id = p.id.into();
            a.name = p.name.into();
            a.summary = "AppImage from an upstream release".into();
        }
        a.add(Offer {
            kind: "AppImage".into(),
            origin: p.origin(),
            package: p.package(),
            version: release.version,
            installed: installed.map(|v| v.version).unwrap_or_default(),
            digest: release.digest.clone(),
            evidence: format!("{}\nSHA-256  {}", release.url, release.digest),
            ..Default::default()
        });
        count += 1;
    }
    if count > 0 {
        c.inputs
            .push(format!("{count} cached upstream AppImage releases"))
    }
}

fn selected(job: &Job, data: &Path) -> Result<(&'static Project, Release), String> {
    let p = PROJECTS
        .iter()
        .find(|p| p.package() == job.package && p.origin() == job.origin)
        .ok_or("Unknown AppImage project.")?;
    let r = p
        .read(&p.cache())
        .ok_or("Refresh the AppImage index in Settings first.")?;
    if r.version != job.version || r.digest != job.digest || !job.path.is_empty() {
        return Err("Release changed. Refresh the catalog and select the AppImage again.".into());
    }
    if job.action == Action::Replace
        && p.read(&p.receipt(data))
            .is_none_or(|old| old.version != job.installed)
    {
        return Err("The installed AppImage changed. Reload before replacing it.".into());
    }
    Ok((p, r))
}

pub fn review(job: &Job, data: &Path) -> Result<String, String> {
    let (_, r) = selected(job, data)?;
    Ok(format!(
        "Download {} · {:.1} MiB\n{}\nSHA-256  {}\nBTW verifies the published checksum before enabling the launcher. This executable runs with your user permissions.",
        r.version,
        r.size as f64 / 1048576.0,
        r.url,
        r.digest
    ))
}

pub fn download(job: &Job, data: &Path, out: &mut File) -> Result<String, String> {
    let (_, r) = selected(job, data)?;
    let mut child = Command::new("/usr/bin/curl")
        .args([
            "-q",
            "--proto",
            "=https",
            "--proto-redir",
            "=https",
            "--fail",
            "--location",
            "--progress-bar",
            "--max-filesize",
            &r.size.to_string(),
            "--max-time",
            "1200",
            &r.url,
        ])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .spawn()
        .map_err(|e| e.to_string())?;
    let result = images::digest(child.stdout.take().unwrap(), &mut *out);
    let status = child.wait().map_err(|e| e.to_string())?;
    if !status.success() || out.metadata().map_err(|e| e.to_string())?.len() != r.size {
        return Err("Incomplete AppImage download.".into());
    }
    result
}

pub fn track(job: &Job, data: &Path) -> Result<(), String> {
    if let Some(p) = PROJECTS.iter().find(|p| p.package() == job.package) {
        if job.origin == p.origin() && job.action != Action::Trash {
            let (_, r) = selected(job, data)?;
            store(&p.receipt(data), &r)?;
        } else if p.receipt(data).is_file() {
            fs::remove_file(p.receipt(data)).map_err(|e| e.to_string())?;
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn remote_cannot_change_repo_or_hide_options() {
        let p = &PROJECTS[0];
        let mut r = Release {
            url: format!(
                "https://github.com/{}/releases/download/v1.0/Heroic.AppImage",
                p.repo
            ),
            version: "v1.0".into(),
            digest: "1".repeat(64),
            size: 9456,
        };
        assert!(p.valid(&r));
        r.url = r.url.replace("github.com/", "evil.example/");
        assert!(!p.valid(&r));
        r.url = format!(
            "https://github.com/{}/releases/download/v1.0/../../app.AppImage",
            p.repo
        );
        assert!(!p.valid(&r));
    }
}
