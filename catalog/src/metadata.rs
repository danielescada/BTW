use super::{
    Catalog, Offer, Package, Path, PathBuf, entries, fs,
    grouping::{Apps, canonical},
};
use quick_xml::{Reader, events::Event};
use roxmltree::Node;
use std::{collections::HashMap, io::Read};

#[derive(Default)]
struct Component {
    id: String,
    name: String,
    summary: String,
    summary_pt: String,
    categories: Vec<String>,
    screenshots: Vec<String>,
    homepage: String,
    package: String,
    bundle: String,
    release: String,
    icon: String,
    stock: String,
}

fn child<'a>(node: Node<'a, 'a>, tag: &str) -> String {
    node.children()
        .find(|n| n.has_tag_name(tag) && n.attribute((roxmltree::NS_XML_URI, "lang")).is_none())
        .and_then(|n| n.text())
        .unwrap_or_default()
        .trim()
        .to_owned()
}

// Delimit individual components to avoid building a full DOM for a 50+ MB catalog.
fn components(xml: &str, mut visit: impl FnMut(Component)) -> Result<(), String> {
    let mut reader = Reader::from_str(xml);
    loop {
        let start = reader.buffer_position() as usize;
        match reader.read_event().map_err(|e| e.to_string())? {
            Event::Start(e) if e.name().as_ref() == b"component" => {
                reader.read_to_end(e.name()).map_err(|e| e.to_string())?;
                let doc =
                    roxmltree::Document::parse(&xml[start..reader.buffer_position() as usize])
                        .map_err(|e| e.to_string())?;
                let n = doc.root_element();
                if !matches!(n.attribute("type"), Some("desktop" | "desktop-application")) {
                    continue;
                }
                let mut item = Component {
                    id: child(n, "id"),
                    name: child(n, "name"),
                    summary: child(n, "summary"),
                    summary_pt: ["pt_BR", "pt-BR", "pt"]
                        .iter()
                        .find_map(|locale| {
                            n.children()
                                .find(|s| {
                                    s.has_tag_name("summary")
                                        && s.attribute((roxmltree::NS_XML_URI, "lang"))
                                            == Some(*locale)
                                })
                                .and_then(|v| v.text())
                        })
                        .unwrap_or("")
                        .trim()
                        .to_string(),
                    categories: n
                        .descendants()
                        .filter(|c| c.has_tag_name("category"))
                        .filter_map(|c| c.text())
                        .take(32)
                        .map(str::to_lowercase)
                        .collect(),
                    homepage: n
                        .children()
                        .find(|s| s.has_tag_name("url") && s.attribute("type") == Some("homepage"))
                        .and_then(|n| n.text())
                        .unwrap_or_default()
                        .to_owned(),
                    screenshots: n
                        .descendants()
                        .filter(|tag| {
                            tag.has_tag_name("image") && tag.attribute("type") == Some("source")
                        })
                        .filter_map(|v| v.text())
                        .map(str::trim)
                        .filter(|v| v.starts_with("https://") && v.len() < 2048)
                        .take(4)
                        .map(String::from)
                        .collect(),
                    package: child(n, "pkgname"),
                    bundle: child(n, "bundle"),
                    ..Default::default()
                };
                if item.id.is_empty() || item.name.is_empty() {
                    continue;
                }
                for icon in n.children().filter(|s| s.has_tag_name("icon")) {
                    let text = icon.text().unwrap_or_default();
                    match icon.attribute("type") {
                        Some("cached") => item.icon = text.into(),
                        Some("stock") => item.stock = text.into(),
                        _ => {}
                    }
                }
                if let Some(rel) = n
                    .children()
                    .find(|s| s.has_tag_name("releases"))
                    .and_then(|r| r.children().find(|s| s.has_tag_name("release")))
                {
                    item.release = rel.attribute("version").unwrap_or_default().into();
                }
                visit(item);
            }
            Event::Eof => break,
            _ => {}
        }
    }
    Ok(())
}

fn read_xml(path: &Path) -> Result<String, String> {
    let file = fs::File::open(path).map_err(|e| e.to_string())?;
    let input: Box<dyn Read> = if path.extension().is_some_and(|s| s == "gz") {
        Box::new(flate2::read::GzDecoder::new(file))
    } else {
        Box::new(file)
    };
    let mut xml = String::new();
    input
        .take(192 * 1024 * 1024)
        .read_to_string(&mut xml)
        .map_err(|e| e.to_string())?;
    Ok(xml)
}

pub fn safe_name(s: &str) -> bool {
    !s.is_empty() && !s.contains('/') && s != "." && s != ".."
}
pub fn stock_icon(name: &str) -> Option<PathBuf> {
    if !safe_name(name) {
        return None;
    }
    [128, 256, 64, 48]
        .into_iter()
        .map(|size| {
            PathBuf::from(format!(
                "/usr/share/icons/hicolor/{size}x{size}/apps/{name}.png"
            ))
        })
        .chain([PathBuf::from(format!("/usr/share/pixmaps/{name}.png"))])
        .find(|i| i.is_file())
}

fn insert(apps: &mut Apps, component: &Component, mut offer: Offer, icons: &Path) {
    let id = canonical(&component.id);
    let a = apps.entry(id.into()).or_default();
    a.id = id.into();
    if !component.summary_pt.is_empty() && a.summary_pt.is_empty() {
        a.summary_pt = component.summary_pt.clone();
    }
    if a.screenshots.is_empty() {
        a.screenshots = component.screenshots.clone();
    }
    for category in &component.categories {
        if !a.categories.contains(category) {
            a.categories.push(category.clone());
        }
    }
    if a.homepage.is_empty() {
        a.homepage = component.homepage.clone();
    }
    let canonical_name = component.id == id;
    if a.name.is_empty() || (canonical_name && offer.kind == "Flatpak") {
        a.name = component.name.clone();
    }
    if !component.summary.is_empty()
        && (a.summary.is_empty() || (canonical_name && offer.kind == "Flatpak"))
    {
        a.summary = component.summary.clone();
    }
    offer.evidence = if canonical_name {
        format!("AppStream ID · {id}")
    } else {
        format!("BTW alias · {} → {id}", component.id)
    };
    if offer.kind == "Local" {
        offer
            .evidence
            .push_str(" · Installed locally, origin unknown.")
    }
    if offer.kind == "Flatpak" && !offer.version.is_empty() {
        offer.evidence.push_str(" · Release from AppStream.")
    }
    let name = if offer.kind == "Flatpak" {
        format!("{}.png", component.id)
    } else {
        component.icon.clone()
    };
    if safe_name(&name) {
        for size in ["128x128", "64x64", "48x48"] {
            a.consider_icon(&icons.join(size).join(&name));
        }
    }
    if (a.icon.is_empty() || a.icon.ends_with(".jxl"))
        && let Some(icon) = stock_icon(&component.stock)
    {
        a.consider_icon(&icon)
    }
    a.add(offer);
}

fn arch(c: &mut Catalog, apps: &mut Apps, base: &Path) {
    let mut packages: HashMap<&str, Vec<&Package>> = HashMap::new();
    for p in &c.packages {
        packages.entry(&p.name).or_default().push(p)
    }
    for path in entries(&base.join("xml")) {
        if !path
            .to_str()
            .is_some_and(|p| p.ends_with(".xml") || p.ends_with(".xml.gz"))
        {
            continue;
        }
        let repo = path
            .file_name()
            .unwrap()
            .to_string_lossy()
            .trim_end_matches(".gz")
            .trim_end_matches(".xml")
            .to_owned();
        let icons = base.join("icons").join(format!("archlinux-arch-{repo}"));
        let mut count = 0;
        let result = read_xml(&path).and_then(|xml| {
            components(&xml, |mut m| {
                let Some(pkgs) = packages.get(m.package.as_str()) else {
                    return;
                };
                for p in pkgs {
                    if repo != "core" && repo != "extra" && repo != "multilib" || repo == p.repo {
                        let (channel, build) = match p.name.as_str() {
                            "firefox-developer-edition" => ("Developer Edition", "Prebuilt"),
                            "firefox" => ("Stable", "Prebuilt"),
                            _ => ("", "Prebuilt"),
                        };
                        let offer = Offer {
                            kind: if p.repo == "Local" { "Local" } else { "Arch" }.into(),
                            origin: p.repo.clone(),
                            package: p.name.clone(),
                            version: p.version.clone(),
                            installed: p.installed.clone(),
                            channel: channel.into(),
                            build: build.into(),
                            ..Default::default()
                        };
                        if m.homepage.is_empty() {
                            m.homepage = p.homepage.clone();
                        }
                        insert(apps, &m, offer, &icons);
                        count += 1;
                    }
                }
            })
        });
        if let Err(e) = result {
            c.warnings.push(format!("{}: {e}", path.display()))
        }
        if count > 0 {
            c.inputs.push(format!(
                "{repo} · {count} desktop {}",
                if count == 1 { "entry" } else { "entries" }
            ))
        }
    }
}

fn flatpaks(c: &mut Catalog, apps: &mut Apps, data: &Path) {
    for (dir, scope) in [
        (PathBuf::from("/var/lib/flatpak"), "system"),
        (data.join("flatpak"), "user"),
    ] {
        let arch = std::env::consts::ARCH;
        for repo in entries(&dir.join("appstream")) {
            let base = repo.join(arch).join("active");
            let mut path = base.join("appstream.xml");
            if !path.exists() {
                path = base.join("appstream.xml.gz")
            }
            let origin = format!("{} · {scope}", repo.file_name().unwrap().to_string_lossy());
            let mut count = 0;
            let result = read_xml(&path).and_then(|xml| {
                components(&xml, |m| {
                    let parts: Vec<_> = m.bundle.split('/').collect();
                    if parts.len() != 4 || parts[0] != "app" || parts[2] != arch {
                        return;
                    }
                    let offer = Offer {
                        kind: "Flatpak".into(),
                        origin: origin.clone(),
                        package: parts[1].into(),
                        version: m.release.clone(),
                        channel: parts[3].into(),
                        ..Default::default()
                    };
                    insert(apps, &m, offer, &base.join("icons"));
                    count += 1;
                })
            });
            if let Err(e) = result {
                c.warnings.push(format!("{origin}: {e}"))
            } else {
                c.inputs.push(format!("{origin} · {count} Flatpak apps"))
            }
        }
    }
    if !Path::new("/usr/bin/flatpak").exists() {
        return;
    }
    for scope in ["system", "user"] {
        let output = super::query(
            "/usr/bin/flatpak",
            &[
                "list",
                "--app",
                &format!("--{scope}"),
                "--columns=application,origin,branch,version,name",
            ],
        );
        let Ok(output) = output else {
            c.inventory_error(scope, format!("Cannot read installed {scope} Flatpaks."));
            continue;
        };
        for row in output.lines() {
            let columns: Vec<_> = row.splitn(5, '\t').collect();
            let [pkg, remote, branch, version, name] = columns.as_slice() else {
                c.inventory_error(scope, format!("Incomplete {scope} Flatpak inventory."));
                continue;
            };
            let origin = format!("{remote} · {scope}");
            let installed = if version.is_empty() {
                "Installed"
            } else {
                version
            }
            .to_string();
            let found = apps.values_mut().flat_map(|a| &mut a.offers).find(|o| {
                o.kind == "Flatpak"
                    && o.origin == origin
                    && o.package == *pkg
                    && o.channel == *branch
            });
            if let Some(o) = found {
                o.installed = installed
            } else {
                let a = apps.entry(canonical(pkg).into()).or_default();
                if a.name.is_empty() {
                    a.name = name.to_string();
                    a.id = canonical(pkg).into()
                }
                a.add(Offer {
                    kind: "Flatpak".into(),
                    package: pkg.to_string(),
                    origin,
                    installed,
                    channel: branch.to_string(),
                    evidence: "Local Flatpak deployment".into(),
                    ..Default::default()
                });
            }
        }
    }
}
pub fn load(c: &mut Catalog, apps: &mut Apps, data: &Path) {
    arch(c, apps, Path::new("/usr/share/swcatalog"));
    flatpaks(c, apps, data);
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn filters_types_languages_and_unsafe_paths() {
        let xml = r#"<components><component type="desktop"><id>x</id><name xml:lang="fr">Autre</name><name>A &amp; B</name><summary>Tools</summary><releases><release version="4"/></releases></component><component type="addon"><id>y</id><name>Addon</name></component></components>"#;
        let mut list = vec![];
        components(xml, |c| list.push(c)).unwrap();
        assert_eq!(list.len(), 1);
        assert_eq!(list[0].name, "A & B");
        assert_eq!(list[0].release, "4");
        assert!(!safe_name("../private.png"));
    }
    #[test]
    fn only_merge_exact_or_mapped_ids() {
        let mut apps = Apps::new();
        for id in [
            "org.mozilla.thunderbird",
            "net.thunderbird.Thunderbird",
            "unrelated",
        ] {
            let m = Component {
                id: id.into(),
                name: "Thunderbird".into(),
                ..Default::default()
            };
            insert(
                &mut apps,
                &m,
                Offer {
                    package: id.into(),
                    ..Default::default()
                },
                Path::new("/nonexistent"),
            );
        }
        assert_eq!(apps.len(), 2);
        assert_eq!(apps["org.mozilla.thunderbird"].offers.len(), 2);
    }
}
