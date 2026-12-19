# <img src="packaging/dev.btw.Catalog.svg" width="38" alt=""> BTW

[Português](#português) · [English](#english) · [MIT](LICENSE)

**Um gerenciador de pacotes para Arch Linux.** Escolha o aplicativo e depois a fonte.<br>
**A package manager for Arch Linux.** Pick the app first, then choose where to get it.

![Heroic no BTW com opções de fonte, canal e compilação · Heroic in BTW with source, channel and build options](docs/screenshots/heroic.png)

| Firefox · Flatpak | Revisão · Review | Aparência · Appearance |
| :---: | :---: | :---: |
| [![Firefox no Flathub · Firefox on Flathub](docs/screenshots/flatpak.png)](docs/screenshots/flatpak.png) | [![Prévia da instalação · Installation preview](docs/screenshots/review.png)](docs/screenshots/review.png) | [![Preferências no modo OLED · Settings in OLED mode](docs/screenshots/appearance.png)](docs/screenshots/appearance.png) |

## Português

O BTW reúne os repositórios do Arch, o AUR via Paru, Flatpak, AppImage e Snap. Quando identifica o mesmo aplicativo em várias fontes, ele mostra um único ícone. Clique no Heroic, por exemplo, para comparar o Flatpak com as versões do AUR e escolher entre um pacote pré-compilado e uma compilação local.

### Primeiros passos

1. Em **Apps**, pesquise `firefox` ou refine a busca com `firefox flatpak`. Use **Packages** para localizar um pacote pelo nome exato.
2. Clique no ícone para ver as opções. **Why grouped?** explica o agrupamento. O marcador salva sua escolha.
3. Clique em **Queue install**. Abra **Queue → Review changes** para conferir os pacotes e comandos. Para prosseguir, clique em **Apply…** e confirme.
4. Em **Settings**, ajuste a ordem das fontes e escolha **System**, **Light**, **Dark** ou **OLED**.

A interface está em inglês. O catálogo inicial depende dos dados disponíveis no computador. Para o AUR, confira o `PKGBUILD` e as dependências antes de aprovar a compilação no Paru.

### Compilar e executar

No Arch Linux x86_64, com [os pré-requisitos](docs/guia.md#compilação) instalados, execute como usuário comum.

```sh
git clone --branch 0.0.1 https://github.com/danielescada/BTW.git
cd BTW
(cd app && fvm flutter build linux --release)
./btw
```

[Guia em português](docs/guia.md) · [Licença MIT](LICENSE)

## English

BTW brings together Arch repositories, the AUR through Paru, Flatpak, AppImage and Snap. When it recognizes the same app across sources, it shows a single icon. Click Heroic, for example, to compare the Flatpak with AUR variants and choose a prebuilt package or a local build.

### Getting started

1. In **Apps**, search for `firefox` or narrow the search with `firefox flatpak`. Use **Packages** to look up an exact package name.
2. Click the icon to see your options. **Why grouped?** explains the match. Use the bookmark to save your choice.
3. Click **Queue install**. Open **Queue → Review changes** to check the packages and commands. To proceed, click **Apply…** and confirm.
4. In **Settings**, reorder sources and choose **System**, **Light**, **Dark** or **OLED**.

The interface is in English. The initial catalog depends on the data available on your computer. For AUR packages, inspect the `PKGBUILD` and dependencies before approving the build in Paru.

### Build and run

On Arch Linux x86_64, install the [prerequisites](docs/guide.md#building) and run these commands as a regular user.

```sh
git clone --branch 0.0.1 https://github.com/danielescada/BTW.git
cd BTW
(cd app && fvm flutter build linux --release)
./btw
```

[English guide](docs/guide.md) · [MIT license](LICENSE)
