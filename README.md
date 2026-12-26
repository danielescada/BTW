# <img src="packaging/dev.btw.Catalog.svg" width="38" alt=""> BTW

[Português](#português) · [English](#english) · [0.1.0](https://github.com/danielescada/BTW/releases/tag/0.1.0) · [MIT](LICENSE)

**Um gerenciador de pacotes para Arch Linux.** Escolha o aplicativo e depois a fonte.<br>
**A package manager for Arch Linux.** Pick the app first, then choose where to get it.

![Heroic com opções do AUR e do Flatpak · Heroic with AUR and Flatpak options](docs/screenshots/heroic.png)

| Firefox · Flatpak | Revisão · Review | Aparência · Appearance |
| :---: | :---: | :---: |
| [![Firefox no Flathub · Firefox on Flathub](docs/screenshots/flatpak.png)](docs/screenshots/flatpak.png) | [![Prévia da instalação · Installation preview](docs/screenshots/review.png)](docs/screenshots/review.png) | [![Preferências no modo OLED · Settings in OLED mode](docs/screenshots/appearance.png)](docs/screenshots/appearance.png) |

## Português

O BTW reúne os repositórios do Arch, o AUR via Paru, Flatpak, AppImage e Snap. Quando reconhece o mesmo aplicativo em várias fontes, mostra um único ícone. Clique no Heroic, por exemplo, para comparar o Flatpak com as variantes do AUR, escolher o canal e decidir se quer compilar localmente.

### Instalar a versão 0.1.0

Para Arch Linux x86_64, baixe o [pacote do Arch](https://github.com/danielescada/BTW/releases/download/0.1.0/btw-0.1.0-1-x86_64.pkg.tar.zst) e o arquivo [SHA256SUMS](https://github.com/danielescada/BTW/releases/download/0.1.0/SHA256SUMS) na mesma pasta. Abra um terminal nela e execute a instalação se a verificação passar.

```sh
sha256sum --check --ignore-missing SHA256SUMS &&
  sudo pacman -U ./btw-0.1.0-1-x86_64.pkg.tar.zst
```

Abra **BTW** pelo menu ou execute `btw` como usuário comum. Para testar sem instalar, extraia a [versão portátil](https://github.com/danielescada/BTW/releases/download/0.1.0/btw-0.1.0-linux-x86_64.tar.gz) e execute `./btw/btw` na pasta de extração. Ela também requer as bibliotecas do Arch.

[Atualizar a partir da 0.0.1](docs/guia.md#atualizar-o-btw) · [Código-fonte](https://github.com/danielescada/BTW/releases/download/0.1.0/btw-0.1.0-source.tar.gz) · [Guia em português](docs/guia.md)

### Primeiros passos

1. Pressione **Ctrl+F** e busque `firefox` ou `heroic source:aur`. Para localizar bibliotecas e utilitários, abra **Pacotes** com **Ctrl+2**.
2. Clique no ícone para escolher a fonte. Use o marcador para salvar a preferência. Em **Por que agrupar?**, confira ou corrija a associação entre pacotes.
3. Clique em **Agendar instalação** e abra a **Fila** com **Ctrl+K**. Em **Revisar alterações**, confira os comandos e as dependências antes de clicar em **Aplicar…**. Para o AUR, revise o `PKGBUILD` também no Paru.
4. Em **Configurações**, escolha o idioma, a ordem das fontes e o tema entre **Sistema**, **Claro**, **Escuro** e **OLED**.

### Novidades da 0.1.0

- **Busca e comparação.** Use `duplicates` para encontrar cópias instaladas e `owns:/usr/bin/git` para identificar o pacote responsável por um arquivo.
- **Troca de fonte.** Quando as cópias podem coexistir, instale a nova e confira seus dados antes de remover a anterior. A migração de dados é manual.
- **Manutenção.** Veja por que uma dependência está instalada, consulte as notícias do Arch e revise a limpeza de caches e pacotes órfãos.
- **Fila e lista de programas.** Retome uma fila pendente ou exporte sua seleção em JSON para outro computador. A restauração pede uma nova revisão.
- **Integração com o desktop.** Abra apps instalados com um clique duplo ou arraste um arquivo `.AppImage` ou `.pkg.tar.zst` para conferir os detalhes.

O catálogo começa com os dados locais. Se uma fonte estiver faltando, veja [como configurá-la](docs/guia.md#fontes-de-aplicativos).

## English

BTW brings together Arch repositories, the AUR through Paru, Flatpak, AppImage and Snap. When it recognizes the same app across sources, it shows one icon. Click Heroic, for example, to compare Flatpak and AUR packages, choose a channel and decide whether to build locally.

### Install 0.1.0

On Arch Linux x86_64, download the [Arch package](https://github.com/danielescada/BTW/releases/download/0.1.0/btw-0.1.0-1-x86_64.pkg.tar.zst) and [SHA256SUMS](https://github.com/danielescada/BTW/releases/download/0.1.0/SHA256SUMS) into the same directory. Open a terminal there and install the package if verification succeeds.

```sh
sha256sum --check --ignore-missing SHA256SUMS &&
  sudo pacman -U ./btw-0.1.0-1-x86_64.pkg.tar.zst
```

Launch **BTW** from the desktop menu or run `btw` as a regular user. To try it without installing, extract the [portable archive](https://github.com/danielescada/BTW/releases/download/0.1.0/btw-0.1.0-linux-x86_64.tar.gz) and run `./btw/btw` from the extraction directory. The portable build also requires Arch system libraries.

[Upgrade from 0.0.1](docs/guide.md#updating-btw) · [Source code](https://github.com/danielescada/BTW/releases/download/0.1.0/btw-0.1.0-source.tar.gz) · [English guide](docs/guide.md)

### Getting started

1. Press **Ctrl+F** and search for `firefox` or `heroic source:aur`. Open **Packages** with **Ctrl+2** to look up libraries and command-line tools.
2. Click an icon to choose a source. Bookmark your preference. Under **Why grouped?**, check or correct the match.
3. Click **Queue install** and open **Queue** with **Ctrl+K**. Select **Review changes** and check the commands and dependencies before clicking **Apply…**. For AUR packages, review the `PKGBUILD` again in Paru.
4. In **Settings**, set your language, reorder sources and choose **System**, **Light**, **Dark** or **OLED**.

### What’s new in 0.1.0

- **Search and comparison.** Try `duplicates` to find installed copies or `owns:/usr/bin/git` to identify the package that owns a file.
- **Source switching.** When two copies can coexist, install the new one and check your files before removing the previous copy. You’ll need to migrate data yourself.
- **Maintenance.** Trace an installed dependency, check Arch news and review cache and orphan cleanup.
- **Queue and software list.** Resume a pending queue or export your selection as JSON for another computer. Restoring requires a fresh review.
- **Desktop integration.** Double-click an installed app to open it or drop an `.AppImage` or `.pkg.tar.zst` file to inspect it.

BTW starts with local catalog data. If a source is missing, see [how to configure it](docs/guide.md#app-sources).
