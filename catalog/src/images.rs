//! Manage only copies inside BTW's own XDG directory. Never execute the
//! selected file while reading it, installing it or creating its launcher.
use super::{Path, PathBuf, fs};
use crate::transactions::{Action, Job};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::{
    fs::{File, OpenOptions},
    io::{self, Read, Write},
    os::unix::fs::{FileExt, MetadataExt, OpenOptionsExt, PermissionsExt},
    process::Command,
};

fn source(path: &Path) -> Result<File, String> {
    if !path.is_absolute()
        || !path
            .extension()
            .is_some_and(|x| x.eq_ignore_ascii_case("appimage"))
    {
        return Err("Select a local .AppImage file.".into());
    }
    let file = OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK)
        .open(path)
        .map_err(|e| e.to_string())?;
    if !file.metadata().map_err(|e| e.to_string())?.is_file() {
        return Err("Choose a regular file, not a link or device.".into());
    }
    Ok(file)
}

// An ELF header identifies a target CPU and file type. It does not establish
// the publisher's identity or the safety of the executable.
fn architecture(header: &[u8; 64]) -> Result<&'static str, String> {
    if header[..4] != *b"\x7fELF" || header[8..10] != *b"AI" || !matches!(header[10], 1 | 2) {
        return Err("This file has no supported AppImage header.".into());
    }
    if header[5] != 1
        || header[6] != 1
        || !matches!(u16::from_le_bytes([header[16], header[17]]), 2 | 3)
    {
        return Err("Expected a little-endian ELF executable.".into());
    }
    let machine = u16::from_le_bytes([header[18], header[19]]);
    let arch = match (header[4], machine) {
        (2, 62) => "x86_64",
        (1, 3) => "x86",
        (2, 183) => "aarch64",
        (1, 40) => "arm",
        _ => return Err("Unsupported AppImage architecture.".into()),
    };
    let system = std::env::consts::ARCH;
    if arch != system && !(system == "x86_64" && arch == "x86") {
        return Err(format!(
            "This AppImage targets {arch}. Choose a build for {system}."
        ));
    }
    Ok(arch)
}

pub(crate) fn digest(mut input: impl Read, mut out: impl Write) -> Result<String, String> {
    let mut header = [0u8; 64];
    input
        .read_exact(&mut header)
        .map_err(|_| "Incomplete AppImage header.")?;
    architecture(&header)?;
    let mut hash = Sha256::new();
    hash.update(header);
    out.write_all(&header).map_err(|e| e.to_string())?;
    let mut buffer = vec![0; 128 * 1024];
    loop {
        let read = input.read(&mut buffer).map_err(|e| e.to_string())?;
        if read == 0 {
            break;
        }
        hash.update(&buffer[..read]);
        out.write_all(&buffer[..read]).map_err(|e| e.to_string())?;
    }
    Ok(format!("{:x}", hash.finalize()))
}

pub fn inspect(path: &Path) -> Result<Value, String> {
    let file = source(path)?;
    let mut header = [0u8; 64];
    file.read_exact_at(&mut header, 0)
        .map_err(|_| "Incomplete AppImage header.")?;
    let arch = architecture(&header)?;
    let size = file.metadata().map_err(|e| e.to_string())?.len();
    let stem = path
        .file_stem()
        .and_then(|s| s.to_str())
        .ok_or("Invalid name")?;
    let stem: String = stem
        .chars()
        .map(|ch| {
            if ch.is_alphanumeric() || " ._+-".contains(ch) {
                ch
            } else {
                '-'
            }
        })
        .collect();
    let stem = stem.trim_matches([' ', '.', '-']);
    if stem.is_empty() || stem.len() > 160 {
        return Err("Choose a shorter, descriptive filename.".into());
    }
    Ok(
        json!({"package":format!("{stem}.AppImage"),"arch":arch,"bytes":size,"digest":digest(file,io::sink())?}),
    )
}

pub fn directory(data: &Path) -> PathBuf {
    data.join("btw/images")
}

fn paths(data: &Path, name: &str) -> Result<(PathBuf, PathBuf), String> {
    if !name.ends_with(".AppImage")
        || name.len() > 180
        || name.starts_with('.')
        || !name
            .chars()
            .all(|ch| ch.is_alphanumeric() || " ._+-".contains(ch))
    {
        return Err("Invalid managed file name.".into());
    }
    let id = format!("{:x}", Sha256::digest(name.as_bytes()));
    Ok((
        directory(data).join(name),
        data.join("applications")
            .join(format!("btw-{}.desktop", &id[..24])),
    ))
}

fn desktop(image: &Path, name: &str) -> Result<String, String> {
    let path = image.to_str().ok_or("Unsupported launcher path.")?;
    if path.chars().any(char::is_control) {
        return Err("Invalid characters in application path.".into());
    }
    let escaped = path
        .replace('\\', "\\\\")
        .replace('"', "\\\"")
        .replace('`', "\\`")
        .replace('$', "\\$")
        .replace('%', "%%")
        .replace('\\', "\\\\");
    Ok(format!(
        "[Desktop Entry]\nType=Application\nName={}\nExec=\"{}\"\nIcon=application-x-executable\nTerminal=false\nCategories=Utility;\nX-BTW-Managed=true\n",
        name.trim_end_matches(".AppImage"),
        escaped
    ))
}

pub fn identity(job: &Job, data: &Path) -> Result<[i128; 5], String> {
    let (image, _) = paths(data, &job.package)?;
    let m = source(&image)?.metadata().map_err(|e| e.to_string())?;
    Ok([
        m.dev().into(),
        m.ino().into(),
        m.len().into(),
        m.ctime().into(),
        m.ctime_nsec().into(),
    ])
}

pub fn verify(job: &Job, data: &Path) -> Result<String, String> {
    let (image, launcher) = paths(data, &job.package)?;
    if job.action == Action::Import {
        if image.symlink_metadata().is_ok() || launcher.symlink_metadata().is_ok() {
            return Err(
                "A managed copy already exists. Choose Replace on that application.".into(),
            );
        }
    } else {
        if fs::read_to_string(&launcher).unwrap_or_default() != desktop(&image, &job.package)? {
            return Err("The launcher has changed or is not managed by BTW.".into());
        }
        source(&image)?;
    }
    if job.action == Action::Trash {
        return Ok(format!(
            "Move the managed copy and its launcher to Trash. Original downloads stay in place.\n{}",
            image.display()
        ));
    }
    if !matches!(job.action, Action::Import | Action::Replace) {
        return Err("Unsupported AppImage operation.".into());
    }
    if job.digest.len() != 64 || !job.digest.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err("Missing AppImage checksum.".into());
    }
    if job.origin.starts_with("GitHub · ") {
        return crate::releases::review(job, data);
    }
    source(Path::new(&job.path))?;
    let operation = if job.action == Action::Replace {
        "Replace the managed file and retain a backup."
    } else {
        "Copy into BTW and create an application launcher."
    };
    Ok(format!(
        "{operation}\n{}\nSHA-256  {}\nOnly use executables from a publisher you trust.",
        image.display(),
        job.digest
    ))
}

pub fn apply(job: &Job, data: &Path) -> Result<(), String> {
    verify(job, data)?;
    let (image, launcher) = paths(data, &job.package)?;
    if job.action == Action::Trash {
        let result = Command::new("/usr/bin/gio")
            .args(["trash", "--"])
            .arg(&image)
            .arg(&launcher)
            .output()
            .map_err(|e| e.to_string())?;
        return if result.status.success() {
            crate::releases::track(job, data)
        } else {
            Err(String::from_utf8_lossy(&result.stderr).into_owned())
        };
    }
    fs::create_dir_all(directory(data)).map_err(|e| e.to_string())?;
    fs::create_dir_all(launcher.parent().unwrap()).map_err(|e| e.to_string())?;
    let entry = desktop(&image, &job.package)?;
    let tmp = directory(data).join(format!(".partial-{}", std::process::id()));
    let mut output = OpenOptions::new()
        .create_new(true)
        .write(true)
        .mode(0o600)
        .open(&tmp)
        .map_err(|e| e.to_string())?;
    let result = (|| -> Result<(), String> {
        let hash = if job.origin.starts_with("GitHub · ") {
            crate::releases::download(job, data, &mut output)?
        } else {
            digest(source(Path::new(&job.path))?, &mut output)?
        };
        if hash != job.digest {
            return Err("File changed after review. Select the file again.".into());
        }
        output
            .set_permissions(fs::Permissions::from_mode(0o700))
            .map_err(|e| e.to_string())?;
        output.sync_all().map_err(|e| e.to_string())?;
        if job.action == Action::Replace {
            let backup = image.with_extension(format!(
                "{}.backup",
                std::time::SystemTime::now()
                    .duration_since(std::time::UNIX_EPOCH)
                    .unwrap_or_default()
                    .as_secs()
            ));
            fs::hard_link(&image, &backup).map_err(|e| e.to_string())?;
            fs::rename(&tmp, &image).map_err(|e| e.to_string())?;
            println!("Previous copy saved at {}", backup.display());
        } else {
            fs::hard_link(&tmp, &image).map_err(|e| e.to_string())?;
            let create = File::create_new(&launcher).and_then(|mut file| {
                file.write_all(entry.as_bytes()).inspect_err(|_| {
                    let _ = fs::remove_file(&launcher);
                })
            });
            if let Err(e) = create {
                let _ = fs::remove_file(&image);
                return Err(e.to_string());
            }
        }
        crate::releases::track(job, data)
    })();
    let _ = fs::remove_file(tmp);
    result
}

#[cfg(test)]
mod tests {
    use super::*;
    fn fixture() -> [u8; 64] {
        let mut header = [0u8; 64];
        header[..11].copy_from_slice(b"\x7fELF\x02\x01\x01\x00AI\x02");
        header[16] = 3;
        header[18] = if cfg!(target_arch = "aarch64") {
            183
        } else {
            62
        };
        header
    }
    #[test]
    fn reject_foreign_or_malformed_headers() {
        let mut header = fixture();
        assert_eq!(architecture(&header).unwrap(), std::env::consts::ARCH);
        header[18] = if header[18] == 62 { 183 } else { 62 };
        assert!(architecture(&header).unwrap_err().contains("targets"));
        let mut header = fixture();
        header[16] = 1;
        assert!(architecture(&header).is_err());
    }
    #[test]
    fn import_does_not_execute_or_overwrite() {
        let root = std::env::temp_dir().join(format!("btw-image-test-{}", std::process::id()));
        fs::create_dir(&root).unwrap();
        let path = root.join("A game.AppImage");
        fs::write(&path, b"bad").unwrap();
        assert!(inspect(&path).is_err());
        fs::write(&path, fixture()).unwrap();
        let meta = inspect(&path).unwrap();
        let mut job:Job=serde_json::from_value(json!({"action":"import","kind":"AppImage","package":meta["package"],"path":path,"digest":meta["digest"]})).unwrap();
        apply(&job, &root).unwrap();
        assert!(apply(&job, &root).is_err());
        let (copy, launcher) = paths(&root, &job.package).unwrap();
        assert_eq!(fs::read(&path).unwrap(), fs::read(&copy).unwrap());
        assert!(
            fs::read_to_string(launcher)
                .unwrap()
                .contains("X-BTW-Managed=true")
        );
        job.action = Action::Replace;
        fs::write(&path, [&fixture()[..], b"changed"].concat()).unwrap();
        assert!(apply(&job, &root).is_err());
        job.digest = inspect(&path).unwrap()["digest"].as_str().unwrap().into();
        apply(&job, &root).unwrap();
        assert_eq!(fs::read(&copy).unwrap(), fs::read(&path).unwrap());
        assert!(paths(&root, "../../victim.AppImage").is_err());
        fs::remove_dir_all(root).unwrap();
    }
}
