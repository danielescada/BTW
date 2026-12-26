# BTW guide

[README](../README.md#english) · [Português](guia.md)

## Updating BTW

Let any running operation finish before closing BTW. Download the files for [release 0.1.0](https://github.com/danielescada/BTW/releases/tag/0.1.0) into a new directory.

| How you run BTW | How to update |
| --- | --- |
| Arch package | Follow the [installation steps](../README.md#install-010). Pacman upgrades the installed copy. Check the version with `pacman -Q btw`. |
| Portable build | Extract `btw-0.1.0-linux-x86_64.tar.gz` into an empty directory and run `./btw/btw`. Keep `lib` and `data` next to the executable. |
| Built from source | Extract `btw-0.1.0-source.tar.gz`, enter the `btw` directory and follow the [build instructions](#building). |

To check downloads, save `SHA256SUMS` in the same directory and run `sha256sum --check --ignore-missing SHA256SUMS`. Look for `OK` next to the file you chose. The checksums cover the release attachments. GitHub packages its automatic ZIP and TAR downloads differently.

The release’s optional `PKGBUILD` uses the matching portable archive in the same directory to build the Arch package with `makepkg`.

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

## Find and compare

In **Apps**, BTW groups entries using AppStream IDs, known names and project information. **Possible AUR** indicates a suggestion based on the name. Verify the source before installing. To find a library, a command-line tool or a specific variant, open **Packages** with **Ctrl+2**.

Press **Ctrl+F** to search. Filters work in either interface language.

| Search | Result |
| --- | --- |
| `heroic source:aur` | Heroic variants on the AUR |
| `installed:games` | Installed apps categorized as games |
| `duplicates` | Apps with multiple installed copies |
| `size:>1GB` | Packages above the threshold when sizes are known |
| `owns:/usr/bin/git` | The installed package that owns the file |
| `provides:java-runtime` | Packages that provide the dependency |

![Packages that provide java-runtime](screenshots/packages.png)

Under **Why grouped?**, use a package’s menu to separate it, link it to another app or restore the original grouping. Corrections stay on this computer. Right-click an app or press **Shift+F10** to see its actions. Choose **Follow** to find it under **Following**. To open an installed app, double-click its icon or focus it and press **Ctrl+Enter**.

When both sources can coexist, **Switch to…** queues the new installation. BTW checks both copies before offering to remove the old one in a separate queue. Open the new copy and check your files and preferences. You’ll need to migrate those yourself.

## Before applying changes

- Open the queue with **Ctrl+K**. Under **Review changes**, check the command, source and any dependencies the tool could preview.
- For AUR packages, open **Details → Build files & diff**. Read the `PKGBUILD` and related files. They can run commands under your account. Review them again in Paru in case the recipe has changed.
- Steps run in sequence. If a step fails, earlier changes remain in place. Check **History** and the terminal output before retrying.
- Drop one `.AppImage` or `.pkg.tar.zst` file at a time to inspect it before adding it to the queue. Check the publisher. Local package scripts can run as root.
- Review any recovered queue when you reopen BTW. An interrupted operation may already have changed the system. Applying a recovered queue always requires a fresh review.

## Maintenance and reinstalls

Under **Details → Why is this installed?**, trace a dependency back to explicitly installed packages. In **Updates**, check Arch news and available changes before upgrading the system. Update the AUR last.

Under **Packages → Cleanup**, choose how many versions to keep in the pacman or Paru package archives. This requires `paccache` from `pacman-contrib`. Review individual orphans with the **Orphans** filter. Flatpak lists unused components in its terminal prompt.

![Cleanup tasks in the Portuguese interface](screenshots/cleanup.png)

Under **Settings → Software list**, export a JSON file with explicit packages, app sources and preferences. Restoring checks the current catalog, lists unavailable items and requires an extra opt-in for possible AUR matches. The queue holds up to 256 changes. Import again after applying a batch. Back up personal data and local AppImages separately.

## Development

From the project root, run `cargo test --locked --manifest-path catalog/Cargo.toml` and `(cd app && fvm flutter analyze && fvm flutter test)`. To create the Arch package, portable archive, source archive and SHA-256 checksums in `dist/`, run `python3 packaging/package.py` with Python 3.11 or later, `base-devel` and `desktop-file-utils`. This command does not install the package.

BTW’s original code uses the [MIT license](../LICENSE). Dependencies retain their own licenses. The package includes Rust dependency notices in `RUST-NOTICES.txt`, including the GPLv3 notices for `alpm` and `alpm-sys`.
