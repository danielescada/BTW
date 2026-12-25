//! Supplement catalogs with local launchers. Never execute a desktop entry or AppImage.
use super::{
    Catalog, Offer, Path, entries, fs,
    grouping::{Apps, rule_for},
    metadata::stock_icon,
};
use std::collections::HashSet;

fn desktop(path: &Path) -> Option<(String, String, String)> {
    let text = fs::read_to_string(path).ok()?;
    let mut name = "";
    let mut comment = "";
    let mut icon = "";
    let mut main = false;
    for line in text.lines() {
        if line.starts_with('[') {
            main = line == "[Desktop Entry]";
            continue;
        }
        if !main {
            continue;
        }
        let Some((key, value)) = line.split_once('=') else {
            continue;
        };
        match key {
            "Name" => name = value,
            "Comment" => comment = value,
            "Icon" => icon = value,
            "NoDisplay" | "Hidden" if value == "true" => return None,
            _ => {}
        }
    }
    (!name.is_empty()).then(|| (name.into(), comment.into(), icon.into()))
}

pub fn visible(file: &str) -> bool {
    desktop(&Path::new("/usr/share/applications").join(file)).is_some()
}

pub fn add_local(c: &mut Catalog, apps: &mut Apps, home: &Path, data: &Path) {
    let represented: HashSet<_> = apps
        .values()
        .flat_map(|a| &a.offers)
        .filter(|o| !o.installed.is_empty() && !o.possible && o.kind != "Flatpak")
        .map(|o| o.package.clone())
        .collect();
    for p in &c.packages {
        if p.installed.is_empty() || represented.contains(&p.name) {
            continue;
        }
        for file in &p.desktop {
            let Some((name, comment, icon)) =
                desktop(&Path::new("/usr/share/applications").join(file))
            else {
                continue;
            };
            let id = rule_for(&p.name)
                .map(str::to_owned)
                .unwrap_or_else(|| format!("desktop:{file}"));
            let a = apps.entry(id.clone()).or_default();
            if a.name.is_empty() {
                a.id = id;
                a.homepage = p.homepage.clone();
                a.name = name;
                a.summary = if comment.is_empty() {
                    p.description.clone()
                } else {
                    comment
                }
            }
            if let Some(path) = stock_icon(&icon) {
                a.consider_icon(&path)
            }
            a.add(Offer {
                kind: if p.repo == "Local" { "Local" } else { "Arch" }.into(),
                origin: p.repo.clone(),
                package: p.name.clone(),
                version: p.version.clone(),
                installed: p.installed.clone(),
                evidence: format!("pacman owns {file}. Installation origin is not recorded."),
                ..Default::default()
            });
        }
    }

    let mut images = HashSet::new();
    for dir in [
        crate::images::directory(data),
        home.join("Applications"),
        home.join("AppImages"),
        home.join(".local/bin"),
        data.join("applications"),
    ] {
        let managed = dir == crate::images::directory(data);
        for path in entries(&dir) {
            if !path
                .extension()
                .is_some_and(|e| e.eq_ignore_ascii_case("appimage"))
                || !path.is_file()
            {
                continue;
            }
            let Ok(real) = path.canonicalize() else {
                continue;
            };
            if !images.insert(real) {
                continue;
            }
            let file = path.file_name().unwrap().to_string_lossy().into_owned();
            let id = format!("appimage:{}", path.display());
            let a = apps.entry(id.clone()).or_default();
            a.id = id;
            a.name = path.file_stem().unwrap().to_string_lossy().into_owned();
            a.summary = if managed {
                "Managed AppImage"
            } else {
                "Local portable application"
            }
            .into();
            a.add(Offer {
                kind: "AppImage".into(),
                origin: if managed {
                    "BTW".into()
                } else {
                    dir.display().to_string()
                },
                package: file,
                installed: "File present".into(),
                evidence: format!("Local file · {}", path.display()),
                ..Default::default()
            });
        }
    }
    c.inputs
        .push(format!("{} local AppImage files", images.len()));
    let mut snaps = 0;
    for file in entries(Path::new("/var/lib/snapd/desktop/applications")) {
        if !file.extension().is_some_and(|e| e == "desktop") {
            continue;
        }
        let Some((name, comment, icon)) = desktop(&file) else {
            continue;
        };
        let key = file.file_stem().unwrap().to_string_lossy();
        let Some((pkg, _)) = key.split_once('_') else {
            continue;
        };
        let id = crate::inspect::snap_id(pkg);
        let a = apps.entry(id.clone()).or_default();
        if a.name.is_empty() {
            a.id = id;
            a.name = name;
            a.summary = comment
        }
        if let Some(path) = stock_icon(&icon) {
            a.consider_icon(&path)
        }
        a.add(Offer {
            kind: "Snap".into(),
            origin: "snapd".into(),
            package: pkg.into(),
            installed: "Launcher present".into(),
            evidence: format!("Local snapd launcher · {key}.desktop"),
            ..Default::default()
        });
        snaps += 1;
    }
    c.inputs.push(format!("{snaps} Snap launchers"));
}
