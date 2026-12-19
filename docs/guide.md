# BTW guide

[README](../README.md#english) · [Português](guia.md)

## Building

Use Arch Linux x86_64 with `pacman` and `libalpm`, Rust with Cargo, Git, Clang, CMake, Ninja, `pkgconf` and GTK 3. Install FVM and run `fvm install` in the project root to get the Flutter version pinned in [`.fvmrc`](../.fvmrc). The first build needs an internet connection to download dependencies.

```sh
(cd app && fvm flutter build linux --release)
./btw
```

Flutter builds the interface and CMake calls Cargo to compile the Rust helper. The `./btw` launcher opens the bundle in `app/build/linux/x64/release/bundle/`. Run BTW as a regular user. Your desktop session needs a polkit agent to authorize pacman operations.

## App sources

BTW starts with local catalogs. Press **F5** to rescan them. Use **Settings → Catalog data** to fetch new metadata. To upgrade installed software, go to **Updates**.

| Source | How to use it |
| --- | --- |
| Arch | Pacman provides the package inventory. Install `archlinux-appstream-data` for descriptions and icons in the grid and `pacman-contrib` to check for updates with `checkupdates`. |
| AUR | Use **Refresh AUR names** if the local index is empty. Building packages requires `paru`, `git` and `base-devel`. |
| Flatpak | Configure a remote such as Flathub with `flatpak`. Check whether you selected the user or system installation. |
| AppImage | **Import AppImage** creates a copy and a menu entry when you apply the queue. **Refresh AppImages** checks GitHub releases for Heroic, LocalSend, Obsidian and FreeCAD. |
| Snap | With `snapd` running, type an app name and click **Search Snap Store** to search online. |

## When to use Packages

In **Apps**, BTW groups entries using AppStream IDs, known names and project information. **Possible AUR** indicates a suggestion based on the name. Verify the source before installing. To find a library, a command-line tool or a specific variant, open **Packages** with **Ctrl+2**.

![Arch and AUR entries in the Packages view in dark mode](screenshots/packages.png)

## Before applying changes

- Open the queue with **Ctrl+K**. Under **Review changes**, check the command, source and any dependencies the tool could preview.
- For AUR packages, open **Details → Build files & diff**. Read the `PKGBUILD` and related files. They can run commands under your account. Review them again in Paru in case the recipe has changed.
- Steps run in sequence. If a step fails, earlier changes remain in place. Check **History** and the terminal output before retrying.

## Development

From the project root, run `cargo test --locked --manifest-path catalog/Cargo.toml` and `(cd app && fvm flutter analyze)`. To create the Arch package, portable archive, source archive and SHA-256 checksums in `dist/`, run `python3 packaging/package.py` with Python 3.11 or later, `base-devel` and `desktop-file-utils`. This command does not install the package.

BTW’s original code uses the [MIT license](../LICENSE). Dependencies retain their own licenses. The package includes Rust dependency notices in `RUST-NOTICES.txt`, including the GPLv3 notices for `alpm` and `alpm-sys`.
