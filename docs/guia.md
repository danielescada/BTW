# Guia do BTW

[README](../README.md#português) · [English](guide.md)

## Compilação

Use Arch Linux x86_64 com `pacman` e `libalpm`, Rust com Cargo, Git, Clang, CMake, Ninja, `pkgconf` e GTK 3. Instale o FVM e, na raiz do projeto, execute `fvm install` para obter o Flutter indicado em [`.fvmrc`](../.fvmrc). A primeira compilação precisa de internet para baixar as dependências.

```sh
(cd app && fvm flutter build linux --release)
./btw
```

O Flutter compila a interface e o CMake chama o Cargo para criar o executável auxiliar em Rust. O comando `./btw` abre o conjunto gerado em `app/build/linux/x64/release/bundle/`. Execute o BTW com sua conta normal. Para autorizar operações do pacman, a sessão gráfica precisa de um agente do polkit.

## Fontes de aplicativos

O BTW começa pelos catálogos locais. Pressione **F5** para reler os dados. Em **Settings → Catalog data**, você pode baixar metadados novos. Para atualizar o software instalado, use **Updates**.

| Fonte | Como usar |
| --- | --- |
| Arch | O pacman fornece os pacotes. Instale `archlinux-appstream-data` para obter descrições e ícones na grade e `pacman-contrib` para verificar atualizações com `checkupdates`. |
| AUR | Use **Refresh AUR names** se o índice local estiver vazio. Para compilar, tenha `paru`, `git` e `base-devel` instalados. |
| Flatpak | Configure um repositório como o Flathub com `flatpak`. Confira se escolheu a instalação do usuário ou a do sistema. |
| AppImage | **Import AppImage** cria uma cópia e uma entrada no menu ao aplicar a fila. **Refresh AppImages** consulta os lançamentos de Heroic, LocalSend, Obsidian e FreeCAD no GitHub. |
| Snap | Com `snapd` em execução, digite o nome do app e clique em **Search Snap Store** para fazer a busca online. |

## Quando usar Packages

Em **Apps**, o BTW combina identificadores do AppStream, nomes conhecidos e informações dos projetos. **Possible AUR** indica uma sugestão baseada no nome. Confira a origem antes de instalar. Para pesquisar uma biblioteca, um utilitário de terminal ou uma variante específica, abra **Packages** com **Ctrl+2**.

![Lista de pacotes com entradas do Arch e do AUR no tema escuro](screenshots/packages.png)

## Antes de aplicar

- Use **Ctrl+K** para abrir a fila. Em **Review changes**, confira o comando, a origem e as dependências que a ferramenta conseguiu prever.
- Para o AUR, abra **Details → Build files & diff**. Leia o `PKGBUILD` e os demais arquivos. Eles podem executar comandos com sua conta. Revise novamente no Paru, pois a receita pode ter mudado.
- As etapas são executadas em sequência. Se uma falhar, as anteriores continuam valendo. Consulte **History** e a saída do terminal antes de tentar outra vez.

## Desenvolvimento

Na raiz do projeto, rode `cargo test --locked --manifest-path catalog/Cargo.toml` e `(cd app && fvm flutter analyze)`. Para gerar o pacote do Arch, o arquivo portátil, os fontes e as somas SHA-256 em `dist/`, use `python3 packaging/package.py` com Python 3.11 ou posterior, `base-devel` e `desktop-file-utils`. Esse comando não instala o pacote.

O código original do BTW usa a [licença MIT](../LICENSE). As dependências mantêm as próprias licenças. O pacote inclui os avisos do Rust em `RUST-NOTICES.txt`, inclusive para `alpm` e `alpm-sys` sob a GPLv3.
