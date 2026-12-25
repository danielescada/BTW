"""Build the Linux app and package it for Arch without installing it."""
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import tarfile
import tempfile
import tomllib

root = Path(__file__).resolve().parents[1]
bundle = root / "app/build/linux/x64/release/bundle"
dest = root / "dist"
version = tomllib.loads((root / "catalog/Cargo.toml").read_text())["package"]["version"]
if not re.fullmatch(r"\d+\.\d+\.\d+", version) or f"version: {version}+" not in (root / "app/pubspec.yaml").read_text():
    raise SystemExit("Check the versions in Cargo.toml and pubspec.yaml.")
if platform.machine() != "x86_64":
    raise SystemExit("This package recipe targets x86_64.")


def checksum(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def rust_notices():
    meta = json.loads(subprocess.check_output([
        "cargo", "metadata", "--locked", "--offline", "--format-version=1",
        "--manifest-path", root / "catalog/Cargo.toml"
    ]))
    notices = ["Rust dependencies of btw-catalog\n"]
    for package in meta["packages"]:
        if not package["source"]:
            continue
        notices.append(f'{package["name"]} {package["version"]}   {package["license"]}\n')
        notices.extend(sorted(package["authors"]))
        folder = Path(package["manifest_path"]).parent
        licenses = sorted(folder.glob("LICENSE*"))
        if not licenses and package["license"] == "GPL-3.0":
            licenses = [Path("/usr/share/licenses/spdx/GPL-3.0-only.txt")]
        if not licenses:
            raise RuntimeError("Missing license for " + package["name"])
        notices.extend(f.read_text() for f in licenses)
    return "\n".join(notices)


def sources(archive):
    # Only include project sources and public documentation.
    items = [".gitignore", ".fvmrc", "btw", "packaging", "LICENSE", "README.md", "docs",
             "catalog/src", "catalog/Cargo.toml", "catalog/Cargo.lock",
             "app/lib", "app/test", "app/linux", "app/pubspec.yaml", "app/pubspec.lock"]

    def select(info):
        if set(info.name.split("/")) & {"ephemeral", "__pycache__", ".dart_tool", "build"}:
            return None
        if info.name.startswith("btw/app/linux/flutter/generated_"):
            return None
        if info.issym():
            raise RuntimeError("Unexpected link in sources: " + info.name)
        info.uid = info.gid = 0
        info.uname = info.gname = "root"
        return info

    with tarfile.open(archive, "w:gz") as tar:
        for item in items:
            tar.add(root / item, arcname="btw/" + item, filter=select)


def package(stage):
    app = stage / "btw"
    if checksum(bundle / "lib/btw-catalog") != checksum(root / "catalog/target/release/btw-catalog"):
        raise SystemExit("Rebuild the Flutter Linux bundle before packaging.")
    shutil.copytree(bundle, app)
    shutil.copyfile(root / "LICENSE", app / "LICENSE")
    (app / "RUST-NOTICES.txt").write_text(rust_notices())
    portable = stage / f"btw-{version}-linux-x86_64.tar.gz"
    subprocess.run(["tar", "--owner=0", "--group=0", "-czf", portable, "btw"], cwd=stage, check=True)
    source = stage / f"btw-{version}-source.tar.gz"
    sources(source)
    recipe = stage / "PKGBUILD"
    recipe.write_text((root / "packaging/PKGBUILD.in").read_text()
                      .replace("@VERSION@", version).replace("@SHA256@", checksum(portable)))
    env = dict(os.environ, HOME=str(stage), XDG_CONFIG_HOME=str(stage / "config"),
               PKGDEST=str(stage), SRCDEST=str(stage), LOGDEST=str(stage), BUILDDIR=str(stage),
               LC_ALL="C.UTF-8", PACKAGER="BTW local build <local@btw.invalid>")
    subprocess.run(["makepkg", "--nocolor", "--nosign"], cwd=stage, env=env, check=True)
    pkg = stage / f"btw-{version}-1-x86_64.pkg.tar.zst"
    extracted = stage / "inspect"
    extracted.mkdir()
    subprocess.run(["bsdtar", "-xf", pkg], cwd=extracted, check=True)
    exe = (extracted / "usr/bin/btw").resolve(strict=True)
    if exe != extracted / "usr/lib/btw/btw" or not os.access(exe, os.X_OK):
        raise RuntimeError("Invalid installed launcher")
    subprocess.run(["desktop-file-validate", extracted / "usr/share/applications/dev.btw.Catalog.desktop"], check=True)
    for file in [exe, exe.parent / "lib/btw-catalog"]:
        if "not found" in subprocess.check_output(["ldd", file], text=True):
            raise RuntimeError(f"Unresolved shared library for {file}")
    artifacts = [pkg, portable, source, recipe]
    sums = stage / "SHA256SUMS"
    sums.write_text("".join(f"{checksum(p)}  {p.name}\n" for p in artifacts))
    dest.mkdir(exist_ok=True)
    for artifact in artifacts + [sums]:
        shutil.copyfile(artifact, dest / artifact.name)
    subprocess.run(["sha256sum", "-c", sums.name], cwd=dest, check=True)


if __name__ == "__main__":
    subprocess.run(["fvm", "flutter", "build", "linux", "--release"],
                   cwd=root / "app", check=True)
    with tempfile.TemporaryDirectory(prefix="btw-release-") as directory:
        package(Path(directory))
