import 'package:material_ui/material_ui.dart';

/// English is the fallback. Lookup only interface strings, leaving package
/// identifiers, provider output and commands untouched.
extension InterfaceLanguage on BuildContext {
  bool get pt => Localizations.localeOf(this).languageCode == 'pt';
  String t(String text) {
    if (!pt) return text;
    final translated = _portuguese[text];
    if (translated != null) return translated;
    if (text.startsWith('Unused Flatpak refs · ')) {
      return 'Componentes Flatpak sem uso · ${t(text.split(' · ').last)}';
    }
    final cache = RegExp(
      r'^(Arch|AUR) cache · Keep ([1235]) versions$',
    ).firstMatch(text);
    if (cache != null) {
      return 'Cache ${cache[1]} · Manter ${cache[2]} ${cache[2] == '1' ? 'versão' : 'versões'}';
    }
    for (final entry in const {
      'Installed ': 'Instalado ',
      'Repository ': 'Repositório ',
      'Catalog release ': 'Versão no catálogo ',
      'Version ': 'Versão ',
      'Queue · ': 'Fila · ',
      'Dependency preview unavailable. Paru will resolve the final plan. ':
          'Prévia de dependências indisponível. O Paru vai resolver as dependências. ',
    }.entries) {
      if (text.startsWith(entry.key))
        return '${entry.value}${text.substring(entry.key.length)}';
    }
    return text;
  }

  String evidenceLabel(String evidence) {
    if (!pt || evidence.startsWith('https://')) return evidence;
    return evidence
        .replaceAll(
          'Name only. A matching suffix suggests a variant, but the project identity is unverified.',
          'O sufixo sugere uma variante. Só o nome coincide e a identidade do projeto não foi confirmada.',
        )
        .replaceAll('BTW package mapping to ', 'Pacote associado pelo BTW a ')
        .replaceAll(
          'Found in the local AUR index.',
          'Encontrado no índice local do AUR.',
        )
        .replaceAll(
          'Installed name matches. Original source unknown.',
          'O nome instalado coincide. A fonte original é desconhecida.',
        )
        .replaceAll(
          'Matched by desktop ID ',
          'Correspondência por ID de aplicativo ',
        )
        .replaceAll(
          'Matched by project URL ',
          'Correspondência por site do projeto ',
        )
        .replaceAll(' and name · ', ' e nome · ')
        .replaceAll('BTW alias · ', 'Nome alternativo no BTW · ')
        .replaceAll('AppStream ID · ', 'ID do AppStream · ')
        .replaceAll('Release from AppStream.', 'Versão do AppStream.')
        .replaceAll(
          'Installed locally, origin unknown.',
          'Instalado localmente, origem desconhecida.',
        )
        .replaceAll('Local Flatpak deployment', 'Instalação local do Flatpak')
        .replaceAll('pacman owns ', 'Arquivo registrado no pacman · ')
        .replaceAll(
          'Installation origin is not recorded.',
          'A origem da instalação não foi registrada.',
        )
        .replaceAll('Local file · ', 'Arquivo local · ')
        .replaceAll('Local snapd launcher · ', 'Lançador local do snapd · ')
        .replaceAll('Installed snap · revision ', 'Snap instalado · revisão ')
        .replaceAll(' · tracking ', ' · canal ');
  }

  String originLabel(String value) => pt
      ? value
            .replaceAll('Name index', 'Índice de nomes')
            .replaceAll(' · user', ' · usuário')
            .replaceAll(' · system', ' · sistema')
            .replaceAll('Possible AUR', 'Possível AUR')
      : value;
}

const _portuguese = <String, String>{
  'No dependency preview returned. Check the final plan in Paru.':
      'Sem prévia das dependências. Confira as alterações no Paru.',
  'Uses your current sync databases. If a mirror has moved on, perform a full system upgrade first.':
      'Usa as bases locais dos repositórios. Se o servidor já tiver versões mais recentes, atualize o sistema inteiro antes de instalar.',
  'pacman checks reverse dependencies. Configuration backups follow pacman’s normal rules.':
      'O pacman verifica as dependências reversas e segue as regras habituais de backup das configurações.',
  'Refresh repositories and upgrade the entire Arch system. Review Arch news and the final transaction in pacman. If interrupted after sync, finish the full upgrade before installing other packages.':
      'Sincronize os repositórios e atualize todo o sistema Arch. Confira as notícias e a operação final no pacman. Se houver uma interrupção após a sincronização, conclua a atualização antes de instalar outros pacotes.',
  'Update Arch first. Community build files run as your user. Review the files and dependencies in Paru before approving. Paru may install the result without another pacman prompt. Press q to leave the review pager.':
      'Atualize o Arch primeiro. Os arquivos de compilação da comunidade são executados com sua conta. Confira os arquivos e as dependências no Paru antes de aprovar. O Paru pode instalar o resultado sem nova confirmação do pacman. Use q para sair da leitura.',
  'Update apps and shared runtimes in this installation. Flatpak shows the final permissions and sizes.':
      'Atualize os aplicativos e componentes compartilhados desta instalação. O Flatpak mostra as permissões e os tamanhos finais.',
  'Flatpak will show the final refs and runtime changes. Removing an app keeps its user data.':
      'O Flatpak mostrará os aplicativos e componentes afetados. A remoção preserva os dados do usuário.',
  'snapd manages this system-wide operation. It may start immediately after approval.':
      'O snapd gerencia esta operação para todo o sistema. Ela pode começar logo após a aprovação.',
  'Flatpak will list unused refs and ask for confirmation in the terminal. Check the list before answering.':
      'O Flatpak pedirá confirmação no terminal. Confira a lista de componentes sem uso antes de responder.',
  'Remove all listed orphan packages. Review the list and confirm in pacman.':
      'Remover todos os pacotes órfãos listados. Confira a lista e confirme no pacman.',
  'Permanently remove older package archives and signatures. Installed software and build recipes stay in place.':
      'Excluir permanentemente os arquivos de pacotes antigos e as assinaturas. Os programas instalados e as receitas de compilação serão preservados.',
  'Local archive. Only install packages from a trusted publisher. Installation scripts can run as root.':
      'Pacote local. Instale apenas pacotes de fontes confiáveis. Os scripts de instalação podem ser executados como root.',
  'Move the managed copy and its launcher to Trash. Original downloads stay in place.':
      'Mover a cópia gerenciada e o lançador para a lixeira. Os downloads originais serão preservados.',
  'Replace the managed file and retain a backup.':
      'Substituir o arquivo gerenciado e manter um backup.',
  'Copy into BTW and create an application launcher.':
      'Copiar para o BTW e criar um lançador para o aplicativo.',
  'Only use executables from a publisher you trust.':
      'Use apenas executáveis de fontes confiáveis.',
  'Launcher present': 'Lançador presente',
  'File present': 'Arquivo presente',
  'Catalog release': 'Versão no catálogo',
  'user': 'usuário',
  'system': 'sistema',
  "Apps": "Aplicativos",
  "Packages": "Pacotes",
  "Updates": "Atualizações",
  "History": "Histórico",
  "Queue": "Fila",
  "Settings": "Configurações",
  "Language": "Idioma",
  "System": "Sistema",
  "Light": "Claro",
  "Dark": "Escuro",
  "Appearance": "Aparência",
  "Show package names": "Mostrar nomes dos pacotes",
  "Show app summaries": "Mostrar descrições dos aplicativos",
  "Source preferences": "Preferências de fontes",
  "Bookmark a source and build in an app to remember your choice. Otherwise, BTW prefers installed copies, then follows this order.":
      "Salve a fonte e a variante no marcador do aplicativo. Sem uma escolha salva, o BTW dá preferência às cópias instaladas e depois segue esta ordem.",
  "Unavailable": "Indisponível",
  "Catalog data": "Dados do catálogo",
  "Refresh AUR names": "Atualizar nomes do AUR",
  "Refresh AppImages": "Atualizar catálogo de AppImages",
  "Browsing starts from this computer’s local catalogs. These controls fetch fresh metadata without upgrading your software.":
      "A navegação começa pelos catálogos locais. Use estes controles para atualizar os metadados sem alterar os programas instalados.",
  "AppImage refresh checks GitHub releases for Heroic, LocalSend, Obsidian and FreeCAD. Files are downloaded only when you apply an install or update.":
      "O catálogo de AppImages consulta os lançamentos de Heroic, LocalSend, Obsidian e FreeCAD no GitHub. O download só começa ao aplicar uma instalação ou atualização.",
  "Keyboard shortcuts": "Atalhos do teclado",
  "Find an app or package": "Buscar aplicativo ou pacote",
  "Inspect the first search result": "Ver o primeiro resultado da busca",
  "Apps, Packages, Updates or History":
      "Aplicativos, Pacotes, Atualizações ou Histórico",
  "Open the queue": "Abrir a fila",
  "Open settings": "Abrir as configurações",
  "Reload local catalogs": "Recarregar catálogos locais",
  "Back or clear search": "Voltar ou limpar a busca",
  "Actions for the focused app": "Ações do aplicativo em foco",
  "Open the focused app": "Abrir o aplicativo em foco",
  "Try “heroic git” or “firefox flatpak” to search for a particular build or source. Press Enter to inspect it.":
      "Tente “heroic git” ou “firefox flatpak” para buscar uma variante ou fonte específica. Pressione Enter para ver os detalhes.",
  "Software list": "Lista de programas",
  "Export software list": "Exportar lista de programas",
  "Restore software list": "Restaurar lista de programas",
  "Export explicit packages, app sources and preferences. Restore adds available software to the queue for review.":
      "Exporte pacotes instalados explicitamente, fontes e preferências. A restauração coloca os programas disponíveis na fila para revisão.",
  "On this computer": "Neste computador",
  "Back": "Voltar",
  "Close": "Fechar",
  "Cancel": "Cancelar",
  "Replace": "Substituir",
  "Replace…": "Substituir…",
  "Inspect": "Conferir",
  "Open": "Abrir",
  "Follow": "Acompanhar",
  "Unfollow": "Deixar de acompanhar",
  "Following": "Acompanhados",
  "Project website": "Site do projeto",
  "Copy package name": "Copiar nome do pacote",
  "Copy command": "Copiar comando",
  "Command copied.": "Comando copiado.",
  "Load screenshot": "Carregar captura de tela",
  "Next screenshot": "Próxima captura de tela",
  "Screenshot": "Captura de tela",
  "Screenshot unavailable.": "Captura de tela indisponível.",
  "Drop an AppImage or .pkg.tar.zst file.":
      "Solte um AppImage ou arquivo .pkg.tar.zst.",
  "No installed launcher found.": "Nenhum lançador instalado encontrado.",
  "Local archive": "Pacote local",
  "Only install trusted packages. Installation scripts can run as root.":
      "Instale apenas pacotes confiáveis. Os scripts podem ser executados como administrador.",
  "Local catalog": "Catálogo local",
  "Clear search": "Limpar busca",
  "Search package names": "Buscar por nome do pacote",
  "Search apps or packages": "Buscar aplicativos ou pacotes",
  "Import AppImage": "Importar AppImage",
  "Reload local catalog": "Recarregar catálogo local",
  "BTW home": "Início do BTW",
  "Cleanup": "Limpeza",
  "Checking…": "Verificando…",
  "Search Snap Store": "Buscar na Snap Store",
  "Local · AUR name match": "Local · Mesmo nome no AUR",
  "Package details": "Detalhes do pacote",
  "Reading the local catalog…": "Lendo o catálogo local…",
  "Could not load the catalog. Try reloading.":
      "Não foi possível ler o catálogo. Tente recarregar.",
  "Use the bookmark in an app to save a source and build.":
      "Use o marcador do aplicativo para salvar a fonte e a variante.",
  "Show all apps": "Mostrar todos",
  "Search packages": "Buscar pacotes",
  "Installed": "Instalado",
  "These AUR names resemble an Arch package. Choose an app to check the match.":
      "Estes nomes do AUR se parecem com pacotes do Arch. Selecione um app para conferir.",
  "Apps with the same display name stay separate unless their identities match.":
      "Aplicativos com o mesmo nome ficam separados até que sua identidade seja confirmada.",
  "Queued": "Na fila",
  "Possible AUR match": "Possível correspondência no AUR",
  "Reload rescans local metadata. Use Settings for online catalogs and Updates to check for new versions.":
      "Recarregar lê os dados locais. Use Configurações para catálogos online e Atualizações para verificar novas versões.",
  "Grouping uses AppStream IDs, explicit aliases, or a unique name paired with a matching project URL or desktop ID. A name alone is only a possible match. Installed package names do not establish their original source.":
      "O agrupamento usa IDs do AppStream, nomes alternativos ou um nome único junto com o site ou ID do aplicativo. Apenas o nome não confirma a identidade nem a origem de um pacote instalado.",
  "All apps": "Todos os apps",
  "Saved choices": "Escolhas salvas",
  "Multiple sources": "Várias fontes",
  "Multiple installs": "Várias instalações",
  "Possible matches": "Possíveis correspondências",
  "Same name": "Mesmo nome",
  "Most options": "Mais opções",
  "Name": "Nome",
  "Installed first": "Instalados primeiro",
  "All packages": "Todos os pacotes",
  "Explicit": "Explícitos",
  "Dependencies": "Dependências",
  "Foreign": "Externos",
  "Orphans": "Órfãos",
  "Possible AUR": "Possível AUR",
  "Name index": "Índice de nomes",
  "AUR · name only": "AUR · apenas nome",
  "Prebuilt": "Pré-compilado",
  "Build locally": "Compilar localmente",
  "Stable": "Estável",
  "Development": "Desenvolvimento",
  "Developer Edition": "Edição de desenvolvimento",
  "Community recipe · Prebuilt binary":
      "Receita da comunidade · Binário pré-compilado",
  "Community recipe · Local build": "Receita da comunidade · Compilação local",
  "Native package": "Pacote nativo",
  "Standalone executable": "Executável independente",
  "Find another app": "Buscar outro aplicativo",
  "Selected": "Selecionado",
  "Edit grouping": "Editar agrupamento",
  "Separate this package": "Separar este pacote",
  "Link to another app": "Vincular a outro aplicativo",
  "Restore original grouping": "Restaurar agrupamento original",
  "Grouped manually on this device": "Agrupado manualmente neste dispositivo",
  "Default": "Padrão",
  "Source": "Fonte",
  "Origin": "Origem",
  "Channel": "Canal",
  "Build": "Variante",
  "Package": "Pacote",
  "Forget this choice": "Esquecer esta escolha",
  "Save this choice": "Salvar esta escolha",
  "Use this as the saved choice": "Salvar como preferida",
  "Your saved source is unavailable. Check this selection before queuing it.":
      "A fonte salva está indisponível. Confira a seleção antes de colocá-la na fila.",
  "Unverified name match": "Correspondência de nome não verificada",
  "Original install source unknown": "Fonte original desconhecida",
  "Currently installed": "Instalado atualmente",
  "Also installed": "Também instalado",
  "Removal queued": "Remoção na fila",
  "Manage copies": "Gerenciar cópias",
  "Details": "Detalhes",
  "Why grouped?": "Por que agrupar?",
  "Grouping": "Agrupamento",
  "Close details": "Fechar detalhes",
  "Install the new copy first. Once both copies are verified, BTW will save the new choice and offer a separate removal for the old one.":
      "Instale a nova cópia primeiro. Após verificar as duas cópias, o BTW salvará a nova escolha e oferecerá a remoção da antiga em outra operação.",
  "Preferences and personal files are not migrated. Open the new copy and check your data before removing the previous one.":
      "As preferências e os arquivos pessoais não são migrados. Abra a nova cópia e confira seus dados antes de remover a anterior.",
  "Choose a preferred copy. The others will stay installed unless you queue their removal.":
      "Escolha a cópia preferida. As demais continuarão instaladas até que você decida removê-las.",
  "Queue installation": "Adicionar instalação à fila",
  "Review your current queue before adding more changes.":
      "Revise a fila atual antes de adicionar mais alterações.",
  "Replace this selection?": "Substituir esta seleção?",
  "Unverified AUR match": "Correspondência não verificada no AUR",
  "Queue exact package": "Adicionar este pacote à fila",
  "Replace AppImage": "Substituir AppImage",
  "Managed copy": "Cópia gerenciada",
  "Add to queue": "Adicionar à fila",
  "This file is already queued.": "Este arquivo já está na fila.",
  "Import a copy": "Importar cópia",
  "Queue removal": "Adicionar remoção à fila",
  "Queue uninstall": "Agendar remoção",
  "Undo update": "Desfazer atualização na fila",
  "Queue update": "Agendar atualização",
  "Install alongside": "Instalar em paralelo",
  "Queue install": "Agendar instalação",
  "Flagged out of date on the AUR.": "Marcado como desatualizado no AUR.",
  "Version": "Versão",
  "Reason": "Motivo",
  "Why is this installed?": "Por que está instalado?",
  "Maintainer": "Mantenedor",
  "Packager": "Empacotador",
  "Project": "Projeto",
  "License": "Licença",
  "Package size": "Tamanho do pacote",
  "Installed size": "Espaço em disco",
  "Votes": "Votos",
  "Required by": "Exigido por",
  "Depends on": "Depende de",
  "Optional": "Opcionais",
  "Build dependencies": "Dependências de compilação",
  "Provides": "Fornece",
  "Conflicts": "Conflitos",
  "Showing the first 1,500 paths.": "Exibindo os primeiros 1.500 caminhos.",
  "Fetch AUR details": "Consultar detalhes do AUR",
  "Build files & diff": "Arquivos e alterações",
  "Fetch sandbox permissions": "Consultar permissões",
  "Local installation": "Instalação local",
  "Current AUR entry": "Registro atual no AUR",
  "Since last review": "Desde a última revisão",
  "Latest commit diff": "Alterações do último commit",
  "No files to display.": "Nenhum arquivo para exibir.",
  "This revision was already reviewed.": "Esta versão já foi revisada.",
  "Diff since your last marked review.":
      "Alterações desde a última revisão marcada.",
  "Diff against the previous commit.":
      "Alterações em relação ao commit anterior.",
  "Previous review unavailable. Showing only the latest commit diff.":
      "A revisão anterior está indisponível. Exibindo apenas as alterações do último commit.",
  "Mark revision as reviewed": "Marcar como revisada",
  "Previews may be truncated. Verify the final files in Paru.":
      "A prévia pode estar incompleta. Confira os arquivos finais no Paru.",
  "BTW will create a separate executable copy and an app menu entry. Keep the original or move it later. Only import files you trust.":
      "O BTW vai criar uma cópia executável e uma entrada no menu. O original ficará intacto. Importe apenas arquivos confiáveis.",
  "The current copy will be saved as a backup. Verify this replacement comes from the same publisher.":
      "A cópia atual será preservada como backup. Verifique se o novo arquivo tem o mesmo fornecedor.",
  "No exact package name found locally. This may be a virtual dependency supplied by another package.":
      "O nome não está no catálogo local. Pode ser uma dependência virtual fornecida por outro pacote.",
  "Possible match based only on the package name. Check the project and publisher.":
      "Sugestão baseada apenas no nome. Verifique o projeto e o fornecedor.",
  "An AUR entry shares this installed package name. The original installation source is unknown.":
      "O AUR tem um pacote com o mesmo nome. A origem da instalação é desconhecida.",
  "AUR build files can run commands with your account. Check the complete recipe and dependencies again in Paru.":
      "Arquivos de compilação do AUR podem executar comandos com sua conta. Confira a receita e as dependências novamente no Paru.",
  "Available in the local AUR index": "Disponível no índice local do AUR",
  "Explicitly installed": "Instalado explicitamente",
  "Installed as a dependency": "Instalado como dependência",
  "Choose a task to add to the queue. Review the list before applying changes.":
      "Escolha uma tarefa para a fila. Confira a lista antes de aplicar.",
  "Package archives": "Arquivos de pacotes",
  "Versions to keep": "Versões a manter",
  "Pacman cache": "Cache do pacman",
  "Paru build archives": "Pacotes compilados pelo Paru",
  "Install pacman-contrib to clean package archives.":
      "Instale pacman-contrib para limpar o cache de pacotes.",
  "Unused packages": "Pacotes sem uso",
  "All orphan packages": "Todos os pacotes órfãos",
  "Use the Orphans filter to review packages individually. Flatpak lists unused refs in its terminal prompt.":
      "Revise pacotes individualmente pelo filtro Órfãos. O Flatpak mostra os componentes sem uso na confirmação do terminal.",
  "No explicit root found in the paths checked. This alone does not mean the package is unused.":
      "Nenhuma origem explícita foi encontrada nos caminhos verificados. Ainda pode haver programas que usam este pacote.",
  "Showing a limited set of paths.": "Exibindo uma seleção de caminhos.",
  "Arch Linux news": "Notícias do Arch Linux",
  "Applications": "Aplicativos",
  "Other packages": "Outros pacotes",
  "Kernel update · Plan a restart": "Atualização do kernel · Planeje reiniciar",
  "New dependency declarations": "Novas dependências declaradas",
  "Removed dependency declarations": "Dependências removidas",
  "Installed changelog": "Histórico da versão instalada",
  "Permissions · current vs remote": "Permissões atuais e do repositório",
  "Includes local overrides. Check the full metadata for other changes.":
      "Inclui ajustes locais. Confira outras alterações nos metadados completos.",
  "Current": "Atual",
  "Remote": "Repositório",
  "Replace file?": "Substituir arquivo?",
  "Names alone cannot confirm their origin. Check every recipe before installing.":
      "O nome não comprova a origem. Revise cada receita antes de instalar.",
  "The queue holds 256 changes. Restore the list again after applying this batch.":
      "A fila comporta 256 alterações. Restaure a lista novamente após aplicar este lote.",
  "Import appearance and source preferences":
      "Importar aparência e preferências de fontes",
  "Software": "Programas",
  "Unavailable · skipped": "Indisponível · ignorado",
  "Restore selection": "Restaurar seleção",
  "This queue includes removals or replacements.":
      "A fila inclui remoções ou substituições.",
  "Some changes can take effect immediately. Answer provider prompts in the terminal. If a step fails, earlier changes stay in place.":
      "Algumas alterações têm efeito imediato. Responda às perguntas no terminal. Se uma etapa falhar, as anteriores continuam valendo.",
  "Apply changes?": "Aplicar alterações?",
  "Apply changes": "Aplicar alterações",
  "A previous operation was interrupted. Check what is installed and review the remaining queue again.":
      "Uma operação anterior foi interrompida. Confira o que está instalado e revise a fila restante.",
  "Restored your queue. Review it against the current catalog before applying.":
      "Fila restaurada. Confira os pacotes no catálogo atual antes de aplicar.",
  "Your queue is empty.": "Sua fila está vazia.",
  "Open an app or package to choose what to install or remove.":
      "Abra um aplicativo ou pacote para escolher o que instalar ou remover.",
  "Browse apps": "Explorar aplicativos",
  "Nothing changes until you review and apply this queue.":
      "As alterações só terão efeito depois que você revisar e aplicar a fila.",
  "Remove from queue": "Retirar da fila",
  "Checking the selected packages and resolving dependencies…":
      "Verificando pacotes e resolvendo dependências…",
  "Clear queue": "Limpar fila",
  "Review changes": "Revisar alterações",
  "Wait for update checks to finish before reviewing the queue.":
      "Espere a busca por atualizações terminar antes de revisar a fila.",
  "Check the exact targets and package sources. Providers may find additional changes, prompt for authorization or ask you to resolve conflicts.":
      "Confira os pacotes e suas fontes. As ferramentas podem indicar outras alterações, solicitar autorização ou pedir que você resolva conflitos.",
  "Last update check": "Última verificação",
  "Edit queue": "Editar fila",
  "Apply…": "Aplicar…",
  "Back to queue": "Voltar à fila",
  "Queue completed": "Fila concluída",
  "Queue stopped": "Fila interrompida",
  "Answer questions below. Never paste secrets into a build script.":
      "Responda às perguntas abaixo. Nunca cole credenciais em um script de compilação.",
  "Review the output for warnings and any manual steps.":
      "Confira os avisos e as etapas manuais no terminal.",
  "Review previous copies": "Revisar cópias anteriores",
  "New copy verified": "Nova cópia verificada",
  "Stopping after this step": "Parando após esta etapa",
  "Keep this window open while packages are changing.":
      "Mantenha esta janela aberta durante as alterações.",
  "Stop after this step": "Parar após esta etapa",
  "Done": "Concluir",
  "Return to queue": "Voltar à fila",
  "Completed and interrupted changes will appear here.":
      "Alterações concluídas e interrompidas aparecerão aqui.",
  "Clear history?": "Limpar histórico?",
  "This removes the local activity record. Installed software will be unchanged.":
      "O registro local de atividades será apagado. Os programas instalados serão mantidos.",
  "Clear history": "Limpar histórico",
  "Check configured sources when you’re ready.":
      "Verifique se há atualizações nas fontes configuradas.",
  "Arch upgrades run as a full system transaction. Check Arch news first, then upgrade AUR packages. Checks use a separate pacman database.":
      "O Arch atualiza o sistema inteiro. Confira as notícias do Arch antes de atualizar, deixando o AUR por último. A verificação usa um banco de dados separado do pacman.",
  "Read Arch news": "Ler notícias do Arch",
  "Queue available updates": "Agendar atualizações disponíveis",
  "Check for updates": "Buscar atualizações",
  "Check failed": "Falha na consulta",
  "Not checked": "Sem verificação",
  "Up to date": "Em dia",
  "View packages": "Ver pacotes",
  "Check AppImages": "Verificar AppImages",
  "Full system upgrade": "Atualização completa do sistema",
  "All AUR upgrades": "Atualizações do AUR",
  "Refresh all Snaps": "Atualizar todos os Snaps",
  "Install": "Instalar",
  "Clean": "Limpar",
  "Update": "Atualizar",
  "Remove": "Remover",
  "Move to Trash": "Mover para a lixeira",
  "Import": "Importar",
  "Unknown": "Desconhecido",
  "Completed": "Concluído",
  "Interrupted": "Interrompido",
  "Sandbox permissions": "Permissões do ambiente isolado",
  "Network": "Rede",
  "Can connect to the network": "Pode se conectar à rede",
  "Devices": "Dispositivos",
  "Requests all devices": "Solicita acesso a todos os dispositivos",
  "Shares the host IPC namespace":
      "Compartilha a comunicação entre processos do sistema",
  "Graphics acceleration": "Aceleração gráfica",
  "Printing": "Impressão",
  "Audio playback and input": "Reprodução e entrada de áudio",
  "Home folder": "Pasta pessoal",
  "Read only": "Somente leitura",
  "Read and write": "Leitura e gravação",
  "Services": "Serviços",
  "Host files": "Arquivos do computador",
  "Session": "Sessão",
  "No common permissions recognized. Check the full metadata.":
      "Nenhuma permissão comum identificada. Confira os metadados completos.",
  "These are declared permissions. Overrides and portal grants may change actual access.":
      "Estas são as permissões declaradas. Ajustes locais e permissões concedidas pelo portal podem alterar o acesso.",
  "Full Flatpak metadata": "Metadados completos do Flatpak",
};
