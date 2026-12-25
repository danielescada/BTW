use super::{BTreeMap, Catalog};
use serde::Serialize;
use std::{
    collections::{BTreeSet, HashMap},
    path::Path,
};

#[derive(Default, Serialize, Debug, Clone)]
pub(crate) struct Offer {
    pub kind: String,
    pub origin: String,
    pub package: String,
    pub version: String,
    #[serde(skip_serializing_if = "String::is_empty")]
    pub digest: String,
    pub installed: String,
    pub channel: String,
    pub build: String,
    pub evidence: String,
    pub possible: bool,
}

#[derive(Default, Serialize, Debug)]
pub(crate) struct App {
    pub id: String,
    pub name: String,
    pub summary: String,
    pub summary_pt: String,
    pub icon: String,
    pub homepage: String,
    pub categories: Vec<String>,
    pub screenshots: Vec<String>,
    pub offers: Vec<Offer>,
}
pub(crate) type Apps = BTreeMap<String, App>;

impl App {
    pub fn add(&mut self, offer: Offer) {
        if !self.offers.iter().any(|o| {
            o.kind == offer.kind
                && o.origin == offer.origin
                && o.package == offer.package
                && o.channel == offer.channel
        }) {
            self.offers.push(offer);
        }
    }
    pub fn consider_icon(&mut self, path: &Path) {
        if (self.icon.is_empty()
            || (self.icon.ends_with(".jxl") && path.extension().is_some_and(|x| x == "png")))
            && path.is_file()
        {
            self.icon = path.to_string_lossy().into_owned();
        }
    }
    pub fn finish(&mut self) {
        self.offers.sort_by_key(|o| {
            (
                o.possible,
                o.installed.is_empty(),
                match o.kind.as_str() {
                    "Arch" => 0,
                    "Flatpak" => 1,
                    "AUR" => 2,
                    _ => 3,
                },
                !matches!(o.channel.as_str(), "" | "Stable" | "stable"),
            )
        });
    }
}

// Only explicit, product-specific aliases. Case-folding every ID merges unrelated apps.
pub fn canonical(id: &str) -> &str {
    match id {
        "net.thunderbird.Thunderbird" => "org.mozilla.thunderbird",
        "discord.desktop" => "com.discordapp.Discord",
        "code-oss.desktop" => "com.visualstudio.code-oss",
        "org.videolan.vlc" => "org.videolan.VLC",
        "org.mozilla.firefox-developer-edition" => "org.mozilla.firefox",
        "signal.desktop" => "org.signal.Signal",
        "bitwarden.desktop" => "com.bitwarden.desktop",
        "obsidian.desktop" => "md.obsidian.Obsidian",
        "libreoffice-startcenter.desktop" => "org.libreoffice.LibreOffice",
        "modrinth-app.desktop" => "com.modrinth.ModrinthApp",
        "mattermost-desktop.desktop" => "com.mattermost.Desktop",
        "neovide.desktop" => "dev.neovide.neovide",
        "boinc.desktop" => "edu.berkeley.BOINC",
        "qflipper.desktop" => "one.flipperzero.qFlipper",
        "org.qgis.qgis.desktop" => "org.qgis.qgis",
        "org.kde.kwalletmanager5" => "org.kde.kwalletmanager",
        "shattered-pixel-dungeon.desktop" => "com.shatteredpixel.shatteredpixeldungeon",
        "proton.vpn.app.gtk.desktop" => "com.protonvpn.www",
        "proton-bridge.desktop" => "ch.protonmail.protonmail-bridge",
        // The Element audio host has a different ID, element.desktop.
        "io.element.Element" => "im.riot.Riot",
        _ => id,
    }
}

// These identifiers describe relationships, never availability. Each package must exist
// in the user's cache and each app must have local metadata or an installed launcher.
const RULES: &[(&str, &[&str])] = &[
    (
        "org.mozilla.firefox",
        &[
            "firefox-bin",
            "firefox-beta-bin",
            "firefox-nightly",
            "firefox-esr",
        ],
    ),
    (
        "com.heroicgameslauncher.hgl",
        &[
            "heroic-games-launcher-bin",
            "heroic-games-launcher",
            "heroic-games-launcher-git",
        ],
    ),
    (
        "org.mozilla.thunderbird",
        &["thunderbird-bin", "thunderbird-beta-bin"],
    ),
    ("org.kde.krita", &["krita-git"]),
    ("org.blender.Blender", &["blender-bin", "blender-git"]),
    ("org.inkscape.Inkscape", &["inkscape-bin", "inkscape-git"]),
    ("org.videolan.VLC", &["vlc-git"]),
    ("org.kde.kdenlive.desktop", &["kdenlive-git"]),
    ("com.obsproject.Studio", &["obs-studio-git"]),
    ("com.visualstudio.code", &["visual-studio-code-bin"]),
    (
        "com.vscodium.codium",
        &["vscodium", "vscodium-bin", "vscodium-git"],
    ),
    (
        "com.brave.Browser",
        &["brave-bin", "brave-beta-bin", "brave-nightly-bin"],
    ),
    ("org.freecad.FreeCAD", &["freecad-git"]),
    ("md.obsidian.Obsidian", &["obsidian-bin"]),
    ("com.bitwarden.desktop", &["bitwarden-bin"]),
    (
        "org.signal.Signal",
        &["signal-desktop-git", "signal-desktop-beta-bin"],
    ),
    ("us.zoom.Zoom", &["zoom"]),
    (
        "com.modrinth.ModrinthApp",
        &["modrinth-app-bin", "modrinth-app-git"],
    ),
    (
        "app.zen_browser.zen",
        &["zen-browser", "zen-browser-bin", "zen-browser-git"],
    ),
    (
        "dev.neovide.neovide",
        &["neovide-bin", "neovide-git", "neovide-nightly-bin"],
    ),
    (
        "im.riot.Riot",
        &["element-desktop-git", "element-desktop-nightly-bin"],
    ),
    (
        "org.localsend.localsend_app",
        &["localsend", "localsend-bin", "localsend-git"],
    ),
    ("com.spotify.Client", &["spotify"]),
    ("com.slack.Slack", &["slack-desktop"]),
    ("com.dropbox.Client.desktop", &["dropbox"]),
    (
        "com.google.Chrome",
        &[
            "google-chrome",
            "google-chrome-beta",
            "google-chrome-dev",
            "google-chrome-canary",
        ],
    ),
    (
        "org.telegram.desktop",
        &["telegram-desktop-bin", "telegram-desktop-git"],
    ),
    ("org.gimp.GIMP", &["gimp-git"]),
];

pub fn rule_for(name: &str) -> Option<&'static str> {
    RULES
        .iter()
        .find(|(_, names)| names.contains(&name))
        .map(|(id, _)| *id)
}

fn variant(name: &str) -> (&'static str, &'static str) {
    match name {
        "firefox-nightly" => ("Nightly", "Prebuilt"),
        "firefox-esr" => ("ESR", ""),
        "google-chrome" => ("Stable", "Prebuilt"),
        "google-chrome-beta" => ("Beta", "Prebuilt"),
        "google-chrome-dev" => ("Development", "Prebuilt"),
        "google-chrome-canary" => ("Canary", "Prebuilt"),
        "zen-browser" => ("Stable", "Build locally"),
        _ if name.ends_with("-nightly-bin") => ("Nightly", "Prebuilt"),
        _ if name.ends_with("-beta-bin") => ("Beta", "Prebuilt"),
        _ if name.ends_with("-git") => ("Development", "Build locally"),
        _ if name.ends_with("-bin") => ("Stable", "Prebuilt"),
        "heroic-games-launcher" | "vscodium" | "localsend" => ("Stable", "Build locally"),
        _ => ("", ""),
    }
}

pub fn add_aur(c: &Catalog, apps: &mut Apps) {
    let mut owners: HashMap<String, BTreeSet<String>> = HashMap::new();
    for (id, a) in apps.iter() {
        for o in a.offers.iter().filter(|o| o.kind == "Arch") {
            owners
                .entry(o.package.clone())
                .or_default()
                .insert(id.clone());
        }
    }
    let locals: HashMap<_, _> = c
        .packages
        .iter()
        .filter(|p| p.repo == "Local")
        .map(|p| (p.name.as_str(), p.installed.as_str()))
        .collect();
    let mut attach = |id: &str, name: &str, possible: bool| {
        let Some(app) = apps.get_mut(id) else { return };
        if !c.aur.contains(name) {
            return;
        }
        let (channel, build) = variant(name);
        let installed = locals.get(name).copied().unwrap_or_default();
        let mut evidence = if possible {
            "Name only. A matching suffix suggests a variant, but the project identity is unverified.".into()
        } else {
            format!("BTW package mapping to {id}. Found in the local AUR index.")
        };
        if !installed.is_empty() {
            evidence.push_str(" Installed name matches. Original source unknown.")
        }
        if !possible && !installed.is_empty() {
            app.offers
                .retain(|o| o.kind != "Local" || o.package != name);
        }
        app.add(Offer {
            kind: "AUR".into(),
            origin: "Name index".into(),
            package: name.into(),
            installed: installed.into(),
            channel: channel.into(),
            build: build.into(),
            possible,
            evidence,
            ..Offer::default()
        });
    };
    for (id, names) in RULES {
        for name in *names {
            attach(id, name, false)
        }
    }
    // Name-only candidates remain separate from confirmed matches.
    for (package, ids) in owners {
        if ids.len() != 1 {
            continue;
        }
        for suffix in ["-git", "-bin"] {
            let name = format!("{package}{suffix}");
            if rule_for(&name).is_none() {
                attach(ids.first().unwrap(), &name, true)
            }
        }
    }
}

// Create a cross-catalog pair only when the display name is unambiguous,
// the origins are disjoint and there's independent evidence for the match.
pub fn match_projects(apps: &mut Apps) {
    fn project(url: &str) -> Option<&str> {
        let s = url
            .strip_prefix("https://")
            .or_else(|| url.strip_prefix("http://"))?;
        let s = s.strip_prefix("www.").unwrap_or(s).trim_end_matches('/');
        (!s.is_empty()).then_some(s)
    }
    let mut names = BTreeMap::<String, Vec<String>>::new();
    for (id, app) in apps.iter() {
        names
            .entry(app.name.to_lowercase())
            .or_default()
            .push(id.clone());
    }
    for ids in names.values() {
        let [a, b] = ids.as_slice() else { continue };
        // Optional sources must not break an existing native/Flatpak match.
        let flat = |id: &String| {
            let offers = &apps[id].offers;
            offers.iter().any(|o| o.kind == "Flatpak")
                && offers
                    .iter()
                    .all(|o| matches!(o.kind.as_str(), "Flatpak" | "Snap" | "AppImage"))
        };
        let (keep, other) = match (flat(a), flat(b)) {
            (true, false) => (a, b),
            (false, true) => (b, a),
            _ => continue,
        };
        if apps[other]
            .offers
            .iter()
            .any(|o| o.kind != "Arch" && o.kind != "Local")
        {
            continue;
        }
        let normalized = |id: &String| {
            id.trim_start_matches("desktop:")
                .trim_end_matches(".desktop")
                .to_owned()
        };
        let why = if normalized(keep) == normalized(other) {
            format!("desktop ID {} and name", normalized(keep))
        } else if project(&apps[keep].homepage).is_some()
            && project(&apps[keep].homepage) == project(&apps[other].homepage)
        {
            format!("project URL {} and name", apps[keep].homepage)
        } else {
            continue;
        };
        let source = apps.remove(other).unwrap();
        let target = apps.get_mut(keep).unwrap();
        target.categories.extend(source.categories);
        if target.summary_pt.is_empty() {
            target.summary_pt = source.summary_pt;
        }
        if target.screenshots.is_empty() {
            target.screenshots = source.screenshots;
        }
        for mut offer in source.offers {
            offer.evidence = format!("Matched by {why} · {}", offer.evidence);
            target.add(offer);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn arch(name: &str) -> App {
        App {
            offers: vec![Offer {
                kind: "Arch".into(),
                package: name.into(),
                ..Default::default()
            }],
            ..Default::default()
        }
    }
    #[test]
    fn cautious_suffix() {
        let mut apps = Apps::from([
            ("x".into(), arch("x")),
            ("a".into(), arch("suite")),
            ("b".into(), arch("suite")),
        ]);
        let c = Catalog {
            aur: ["x-git", "suite-bin", "x-other-bin"]
                .map(str::to_owned)
                .into(),
            ..Default::default()
        };
        add_aur(&c, &mut apps);
        assert!(apps["x"].offers[1].possible);
        assert_eq!(apps["x"].offers.len(), 2);
        assert_eq!(apps["a"].offers.len(), 1);
        assert_eq!(apps["b"].offers.len(), 1);
    }
    #[test]
    fn explicit_variants_require_local_evidence() {
        let mut apps = Apps::from([("com.heroicgameslauncher.hgl".into(), App::default())]);
        let mut c = Catalog::default();
        c.aur.insert("heroic-games-launcher-git".into());
        add_aur(&c, &mut apps);
        let list = &apps["com.heroicgameslauncher.hgl"].offers;
        assert_eq!(list.len(), 1);
        assert_eq!(list[0].channel, "Development");
        assert!(!list[0].possible);
    }

    #[test]
    fn shared_names_need_additional_evidence() {
        let native = App {
            name: "Calculator".into(),
            homepage: "https://a.example/".into(),
            ..arch("calc")
        };
        let flat = App {
            name: "Calculator".into(),
            homepage: "https://b.example/".into(),
            offers: vec![Offer {
                kind: "Flatpak".into(),
                ..Default::default()
            }],
            ..Default::default()
        };
        let mut apps = Apps::from([("a".into(), native), ("b".into(), flat)]);
        match_projects(&mut apps);
        assert_eq!(apps.len(), 2);
        apps.get_mut("b").unwrap().add(Offer {
            kind: "AppImage".into(),
            package: "Calculator.AppImage".into(),
            ..Default::default()
        });
        apps.get_mut("a").unwrap().homepage = "https://www.b.example".into();
        match_projects(&mut apps);
        assert_eq!(apps["b"].offers.len(), 3);
    }

    #[test]
    fn mapped_variants_have_one_owner_and_distinct_products_stay_separate() {
        let mut names = BTreeSet::new();
        for &(id, variants) in RULES {
            assert_eq!(canonical(id), id);
            for &pkg in variants {
                assert!(names.insert(pkg), "repeated AUR name {pkg}");
            }
        }
        assert_eq!(canonical("io.element.Element"), canonical("im.riot.Riot"));
        assert_ne!(canonical("element.desktop"), canonical("im.riot.Riot"));
    }
}
