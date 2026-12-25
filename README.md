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

1. Em **Aplicativos**, pesquise `firefox` ou refine a busca com `firefox flatpak`. Use **Pacotes** para localizar um pacote pelo nome exato.
2. Clique no ícone para ver as opções. Em **Por que agrupar?**, confira ou corrija a associação entre pacotes. Use o marcador para salvar sua escolha.
3. Clique em **Agendar instalação**. Abra **Fila → Revisar alterações** para conferir pacotes e comandos. Para prosseguir, clique em **Aplicar…** e confirme.
4. Em **Configurações**, ajuste o idioma, a ordem das fontes e o tema. Escolha entre **Sistema**, **Claro**, **Escuro** e **OLED**.

Experimente buscar `duplicates` para encontrar aplicativos instalados mais de uma vez. Você pode escolher qual cópia abrir e manter as demais. Para levar sua seleção a outro computador, use **Configurações → Lista de programas**.

O catálogo começa com os dados disponíveis no computador. Para o AUR, confira o `PKGBUILD` e as dependências antes de aprovar a compilação no Paru.

### Compilar e executar

No Arch Linux x86_64, instale os [pré-requisitos](docs/guia.md#compilação). Na raiz do código-fonte da versão 0.1.0, execute como usuário comum.

```sh
fvm install
(cd app && fvm flutter build linux --release)
./btw
```

[Guia em português](docs/guia.md) · [Licença MIT](LICENSE)

## English

BTW brings together Arch repositories, the AUR through Paru, Flatpak, AppImage and Snap. When it recognizes the same app across sources, it shows a single icon. Click Heroic, for example, to compare the Flatpak with AUR variants and choose a prebuilt package or a local build.

### Getting started

1. In **Apps**, search for `firefox` or narrow the search with `firefox flatpak`. Use **Packages** to look up an exact package name.
2. Click the icon to see your options. Use **Why grouped?** to inspect or correct a match. Bookmark your choice to remember it.
3. Click **Queue install**. Open **Queue → Review changes** to check the packages and commands. To proceed, click **Apply…** and confirm.
4. In **Settings**, set your language, reorder sources and choose **System**, **Light**, **Dark** or **OLED**.

Try searching for `duplicates` to find apps installed more than once. You can pick a copy to open and keep the others. To bring your selection to another computer, use **Settings → Software list**.

BTW starts with the catalog data on your computer. For AUR packages, inspect the `PKGBUILD` and dependencies before approving the build in Paru.

### Build and run

On Arch Linux x86_64, install the [prerequisites](docs/guide.md#building) and run these commands as a regular user from the root of the 0.1.0 source tree.

```sh
fvm install
(cd app && fvm flutter build linux --release)
./btw
```

[English guide](docs/guide.md) · [MIT license](LICENSE)
