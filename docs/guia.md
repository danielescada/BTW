# Guia do BTW

[README](../README.md#português) · [English](guide.md)

## Atualizar o BTW

Antes de fechar o BTW, aguarde a conclusão de qualquer operação em andamento. Baixe os arquivos da [versão 0.1.0](https://github.com/danielescada/BTW/releases/tag/0.1.0) para uma pasta nova.

| Como você usa o BTW | Como atualizar |
| --- | --- |
| Pacote do Arch | Siga os [passos de instalação](../README.md#instalar-a-versão-010). O pacman atualiza a cópia instalada. Confira a versão com `pacman -Q btw`. |
| Versão portátil | Extraia `btw-0.1.0-linux-x86_64.tar.gz` em uma pasta vazia e abra `./btw/btw`. Mantenha as pastas `lib` e `data` ao lado do executável. |
| Compilação própria | Extraia `btw-0.1.0-source.tar.gz`, entre na pasta `btw` e siga as [instruções de compilação](#compilação). |

Para verificar os downloads, salve `SHA256SUMS` na mesma pasta e execute `sha256sum --check --ignore-missing SHA256SUMS`. Confira se o arquivo escolhido aparece com `OK`. As somas são dos anexos da release. Os arquivos ZIP e TAR gerados automaticamente pelo GitHub têm conteúdo empacotado de outra forma.

O `PKGBUILD` da release é opcional. Ele usa o arquivo portátil da mesma versão, colocado na mesma pasta, para gerar o pacote do Arch com `makepkg`.

## Compilação

Use Arch Linux x86_64 com `pacman` e `libalpm`, Rust com Cargo, Git, Clang, CMake, Ninja, `pkgconf` e GTK 3. Instale o FVM e, na raiz do projeto, execute `fvm install` para obter o Flutter indicado em [`.fvmrc`](../.fvmrc). A primeira compilação precisa de internet para baixar as dependências.

```sh
(cd app && fvm flutter build linux --release)
./btw
```

O Flutter compila a interface e o CMake chama o Cargo para criar o executável auxiliar em Rust. O comando `./btw` abre o conjunto gerado em `app/build/linux/x64/release/bundle/`. Execute o BTW com sua conta normal. Para autorizar operações do pacman, a sessão gráfica precisa de um agente do polkit.

## Fontes de aplicativos

O BTW começa pelos catálogos locais. Pressione **F5** para reler os dados. Em **Configurações → Dados do catálogo**, você pode baixar metadados novos. Para atualizar o software instalado, use **Atualizações**.

| Fonte | Como usar |
| --- | --- |
| Arch | O pacman fornece os pacotes. Instale `archlinux-appstream-data` para obter descrições e ícones na grade e `pacman-contrib` para verificar atualizações com `checkupdates`. |
| AUR | Use **Atualizar nomes do AUR** se o índice local estiver vazio. Para compilar, tenha `paru`, `git` e `base-devel` instalados. |
| Flatpak | Configure um repositório como o Flathub com `flatpak`. Confira se escolheu a instalação do usuário ou a do sistema. |
| AppImage | **Importar AppImage** cria uma cópia e uma entrada no menu ao aplicar a fila. **Atualizar catálogo de AppImages** consulta os lançamentos de Heroic, LocalSend, Obsidian e FreeCAD no GitHub. |
| Snap | Com `snapd` em execução, digite o nome do app e clique em **Buscar na Snap Store** para fazer a busca online. |

## Encontrar e comparar

Em **Aplicativos**, o BTW combina identificadores do AppStream, nomes conhecidos e informações dos projetos. **Possível AUR** indica uma sugestão baseada no nome. Confira a origem antes de instalar. Para pesquisar uma biblioteca, um utilitário de terminal ou uma variante específica, abra **Pacotes** com **Ctrl+2**.

Use **Ctrl+F** para pesquisar. Os filtros funcionam nos dois idiomas.

| Busca | Resultado |
| --- | --- |
| `heroic source:aur` | Variantes do Heroic no AUR |
| `installed:games` | Jogos instalados com categoria identificada |
| `duplicates` | Aplicativos com várias cópias instaladas |
| `size:>1GB` | Pacotes acima do limite, quando o tamanho é conhecido |
| `owns:/usr/bin/git` | Pacote instalado que contém o arquivo |
| `provides:java-runtime` | Pacotes que fornecem a dependência |

![Pacotes que fornecem java-runtime](screenshots/packages.png)

Em **Por que agrupar?**, abra o menu de um pacote para separá-lo, vinculá-lo a outro app ou restaurar o agrupamento original. A correção fica neste computador. O botão direito ou **Shift+F10** abre as ações do aplicativo. **Acompanhar** facilita encontrá-lo no filtro **Acompanhados**. Para abrir um app instalado, use um clique duplo ou **Ctrl+Enter** com o ícone em foco.

Quando as duas fontes podem coexistir, **Trocar para…** agenda a instalação da nova cópia. O BTW confere as duas instalações antes de oferecer a remoção da antiga em uma fila separada. Abra a nova cópia e verifique seus arquivos e preferências. Esses dados não são migrados automaticamente.

## Antes de aplicar

- Use **Ctrl+K** para abrir a fila. Em **Revisar alterações**, confira o comando, a origem e as dependências que a ferramenta conseguiu prever.
- Para o AUR, abra **Detalhes → Arquivos e alterações**. Leia o `PKGBUILD` e os demais arquivos. Eles podem executar comandos com sua conta. Revise novamente no Paru, pois a receita pode ter mudado.
- As etapas são executadas em sequência. Se uma falhar, as anteriores continuam valendo. Consulte **Histórico** e a saída do terminal antes de tentar outra vez.
- Arraste um arquivo `.AppImage` ou `.pkg.tar.zst` por vez para conferir os dados antes de adicioná-lo à fila. Verifique a procedência. Um pacote local pode executar scripts como administrador.
- Ao reabrir o BTW, confira a fila recuperada. Uma operação interrompida pode ter alterado o sistema. A aplicação sempre exige uma nova revisão.

## Manutenção e reinstalação

Em **Detalhes → Por que está instalado?**, veja quais pacotes instalados explicitamente precisam de uma dependência. Em **Atualizações**, confira as notícias do Arch e as mudanças disponíveis antes de atualizar o sistema. Deixe o AUR por último.

Em **Pacotes → Limpeza**, escolha quantas versões de cada pacote manter nos arquivos do pacman ou do Paru. Essa opção exige `paccache` do `pacman-contrib`. Revise pacotes órfãos individualmente com o filtro **Órfãos**. O Flatpak lista os componentes sem uso na confirmação do terminal.

![Escolha de tarefas de limpeza no BTW](screenshots/cleanup.png)

Em **Configurações → Lista de programas**, exporte um JSON com pacotes explícitos, fontes dos aplicativos e preferências. A restauração usa o catálogo atual, mostra entradas indisponíveis e pede autorização adicional para possíveis correspondências do AUR. A fila aceita até 256 mudanças. Repita a importação para o próximo lote. Guarde seus dados pessoais e AppImages locais separadamente.

## Desenvolvimento

Na raiz do projeto, rode `cargo test --locked --manifest-path catalog/Cargo.toml` e `(cd app && fvm flutter analyze && fvm flutter test)`. Para gerar o pacote do Arch, o arquivo portátil, os fontes e as somas SHA-256 em `dist/`, use `python3 packaging/package.py` com Python 3.11 ou posterior, `base-devel` e `desktop-file-utils`. Esse comando não instala o pacote.

O código original do BTW usa a [licença MIT](../LICENSE). As dependências mantêm as próprias licenças. O pacote inclui os avisos do Rust em `RUST-NOTICES.txt`, inclusive para `alpm` e `alpm-sys` sob a GPLv3.
