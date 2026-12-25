import 'catalog.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xterm/xterm.dart'
    show TerminalStyle, TerminalThemes, TerminalView;
import 'actions.dart';
import 'appearance.dart';
import 'manager.dart';
import 'maintenance.dart';

class QueuePage extends StatelessWidget {
  const QueuePage({
    super.key,
    required this.manager,
    required this.back,
    required this.browse,
    required this.reload,
  });
  final Manager manager;
  final VoidCallback back;
  final VoidCallback browse;
  final Future<void> Function() reload;

  Future<void> apply(BuildContext context) async {
    final destructive = manager.steps.any(
      (s) => s.jobs.any((j) => j.removal || j.action == 'replace'),
    );
    final count = manager.steps.length;
    final changes = manager.pending.length;
    final text = [
      if (context.pt)
        'Aplicar $changes ${changes == 1 ? 'alteração' : 'alterações'} em $count ${count == 1 ? 'etapa' : 'etapas'}?'
      else
        'Start $changes queued ${changes == 1 ? "change" : "changes"} in $count ${count == 1 ? "step" : "steps"}?',
      if (destructive)
        context.t('This queue includes removals or replacements.'),
      context.t(
        'Some changes can take effect immediately. Answer provider prompts in the terminal. If a step fails, earlier changes stay in place.',
      ),
    ].join('\n\n');
    if (!await confirm(
      context,
      'Apply changes?',
      text,
      'Apply changes',
      danger: destructive,
    )) {
      return;
    }
    await manager.apply();
    await reload();
  }

  Widget jobs(BuildContext context) {
    final c = InkColors.of(context);
    final editing = manager.stage == Stage.editing;
    return PageBody(
      'Queue',
      [
        if (manager.restored)
          Note(
            manager.interrupted
                ? context.t(
                    'A previous operation was interrupted. Check what is installed and review the remaining queue again.',
                  )
                : context.t(
                    'Restored your queue. Review it against the current catalog before applying.',
                  ),
            danger: manager.interrupted,
          ),
        if (manager.historyError != null)
          Note(manager.historyError!, danger: true),
        if (manager.problem != null) Note(manager.problem!, danger: true),
        if (manager.pending.isEmpty) ...[
          const SizedBox(height: 54),
          Center(child: Icon(Icons.layers_outlined, size: 46, color: c.muted)),
          const SizedBox(height: 16),
          Center(child: Text(context.t('Your queue is empty.'), style: title)),
          const SizedBox(height: 12),
          Text(
            context.t(
              'Open an app or package to choose what to install or remove.',
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 18),
          Center(
            child: FilledButton(
              onPressed: browse,
              child: Text(context.t('Browse apps')),
            ),
          ),
        ] else ...[
          Text(
            context.t('Nothing changes until you review and apply this queue.'),
            style: TextStyle(color: c.muted),
          ),
          const SizedBox(height: 14),
          for (final job in manager.pending.values) ...[
            Divider(color: c.line, height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 13),
              child: Row(
                children: [
                  Icon(
                    job.removal
                        ? Icons.remove_circle_outline
                        : job.action == 'upgrade'
                        ? Icons.upgrade
                        : Icons.add_circle_outline,
                    color: job.removal
                        ? Theme.of(context).colorScheme.error
                        : c.fern,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.t(job.title),
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          job.switching == null
                              ? '${context.t(job.verb)}  ·  ${context.originLabel(job.hint)}'
                              : context.pt
                              ? 'Trocar · ${context.originLabel(job.switching!.description)}'
                              : 'Switch · ${job.switching!.description}',
                          style: TextStyle(color: c.muted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: context.t('Remove from queue'),
                    onPressed: editing ? () => manager.toggle(job) : null,
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ],
              ),
            ),
          ],
          Divider(color: c.line, height: 1),
          if (manager.stage == Stage.planning) ...[
            const SizedBox(height: 22),
            const LinearProgressIndicator(),
            const SizedBox(height: 12),
            Text(
              context.t(
                'Checking the selected packages and resolving dependencies…',
              ),
            ),
          ] else ...[
            const SizedBox(height: 22),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 12,
              runSpacing: 8,
              children: [
                TextButton(
                  onPressed: () {
                    manager.clearQueue();
                  },
                  child: Text(context.t('Clear queue')),
                ),
                FilledButton.icon(
                  onPressed: manager.checking.isEmpty ? manager.review : null,
                  icon: const Icon(Icons.arrow_forward, size: 18),
                  label: Text(context.t('Review changes')),
                ),
              ],
            ),
            if (manager.checking.isNotEmpty)
              const Note(
                'Wait for update checks to finish before reviewing the queue.',
              ),
          ],
        ],
      ],
      trailing: TextButton.icon(
        onPressed: back,
        icon: const Icon(Icons.arrow_back, size: 18),
        label: Text(context.t('Back')),
      ),
    );
  }

  Widget review(BuildContext context) {
    final c = InkColors.of(context);
    final plans = manager.steps;
    final download = plans.fold(0, (total, p) => total + p.bytes);
    return PageBody(
      'Review changes',
      [
        Text(
          context.pt
              ? '${manager.pending.length} na fila · ${plans.length} ${plans.length == 1 ? 'etapa' : 'etapas'}${download > 0 ? '  ·  Pacotes Arch ${bytes(download)}' : ''}'
              : '${manager.pending.length} requested  ·  ${plans.length} ${plans.length == 1 ? "step" : "steps"}${download > 0 ? "  ·  Arch packages ${bytes(download)}" : ""}',
          style: TextStyle(color: c.muted, fontSize: 16),
        ),
        const Note(
          'Check the exact targets and package sources. Providers may find additional changes, prompt for authorization or ask you to resolve conflicts.',
        ),
        for (final job in manager.pending.values)
          if (job.switching != null)
            Note(
              context.pt
                  ? '${context.originLabel(job.switching!.description)}\nEsta etapa inclui apenas a instalação.'
                  : '${job.switching!.description}\nOnly the installation is included in this switch.',
            ),
        for (final (i, step) in plans.indexed) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Text(
                '${i + 1}.  ',
                style: title.copyWith(fontSize: 20, color: c.fern),
              ),
              Expanded(
                child: Text(
                  context.pt
                      ? '${context.t(step.jobs.first.verb)} · ${step.jobs.length == 1 ? context.t(step.jobs.first.title) : '${step.jobs.length} pacotes'}'
                      : step.label,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (step.jobs.length > 1)
            SelectableText(step.jobs.map((j) => j.title).join(' · ')),
          if (step.command.isNotEmpty)
            Container(
              margin: const EdgeInsets.symmetric(vertical: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: c.mist,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SelectableText(
                      step.command,
                      style: mono.copyWith(fontSize: 13),
                    ),
                  ),
                  IconButton(
                    tooltip: context.t('Copy command'),
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: step.command),
                      );
                      if (context.mounted) message(context, 'Command copied.');
                    },
                    icon: const Icon(Icons.copy, size: 17),
                  ),
                ],
              ),
            ),
          SelectableText(
            step.notice.split('\n').map(context.t).join('\n'),
            style: TextStyle(color: c.muted, fontSize: 15),
          ),
          for (final warning in step.changes.where(
            (s) => s.startsWith('Conflict ·'),
          ))
            Note(warning, danger: true),
          if (step.changes.isNotEmpty)
            ExpansionTile(
              initiallyExpanded: step.changes.length < 9,
              tilePadding: EdgeInsets.zero,
              shape: const Border(),
              title: Text(
                context.pt
                    ? 'Prévia · ${step.changes.length}'
                    : 'Provider preview · ${step.changes.length}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: SelectableText(
                    step.changes.join('\n'),
                    style: mono.copyWith(fontSize: 13, height: 1.65),
                  ),
                ),
              ],
            ),
          if (step.jobs.first.action == 'upgrade' &&
              manager.updates[step.jobs.first.id]?.isNotEmpty == true)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(context.t('Last update check')),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: SelectableText(
                    manager.updates[step.jobs.first.id]!.join('\n'),
                    style: mono,
                  ),
                ),
              ],
            ),
          Divider(height: 26, color: c.line),
        ],
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 10,
          runSpacing: 8,
          children: [
            TextButton(
              onPressed: manager.resetReview,
              child: Text(context.t('Edit queue')),
            ),
            FilledButton.icon(
              onPressed: () => apply(context),
              icon: const Icon(Icons.play_arrow, size: 19),
              label: Text(context.t('Apply…')),
            ),
          ],
        ),
      ],
      trailing: TextButton.icon(
        onPressed: manager.resetReview,
        icon: const Icon(Icons.arrow_back, size: 18),
        label: Text(context.t('Back to queue')),
      ),
    );
  }

  Widget live(BuildContext context) {
    final c = InkColors.of(context);
    final running = manager.running;
    final current = manager.steps[manager.index];
    final remaining = manager.steps.length - manager.index - 1;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            running
                ? 'Step ${manager.index + 1} of ${manager.steps.length}  ·  ${current.label}'
                : manager.problem == null
                ? context.t('Queue completed')
                : context.t('Queue stopped'),
            style: title.copyWith(fontSize: 22),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          if (manager.problem != null)
            Text(
              manager.problem!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            )
          else
            Text(
              running
                  ? context.t(
                      'Answer questions below. Never paste secrets into a build script.',
                    )
                  : context.t(
                      'Review the output for warnings and any manual steps.',
                    ),
              style: TextStyle(color: c.muted),
            ),
          const SizedBox(height: 12),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: TerminalView(
                manager.terminal!,
                autofocus: true,
                readOnly: !running,
                padding: const EdgeInsets.all(14),
                theme: TerminalThemes.whiteOnBlack,
                textStyle: const TerminalStyle(
                  fontFamily: 'Liberation Mono',
                  fontSize: 14,
                  height: 1.36,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          if (!running && manager.previousCopies.isNotEmpty)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                icon: const Icon(Icons.swap_horiz),
                label: Text(context.t('Review previous copies')),
                onPressed: () async {
                  final choices = <Job>[];
                  for (final entry in manager.previousCopies.entries.toList()) {
                    if (!context.mounted) return;
                    final remove = await confirm(
                      context,
                      'New copy verified',
                      context.pt
                          ? '${context.originLabel(entry.key.description)}\n\nConfira a nova instalação e seus dados. Agendar a remoção de ${entry.key.old.package} (${entry.key.old.source})? Você também pode manter as duas cópias.'
                          : '${entry.key.description}\n\nCheck the new installation and your files first. Queue a separate removal of ${entry.key.old.package} from ${entry.key.old.source}? You can also keep both.',
                      'Queue removal',
                      danger: true,
                    );
                    if (remove) choices.add(entry.value);
                  }
                  if (!context.mounted) return;
                  manager.previousCopies.clear();
                  for (final job in choices) {
                    manager.toggle(job);
                  }
                  manager.changed();
                },
              ),
            ),
          if (running)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              runSpacing: 6,
              children: [
                Text(
                  manager.stopAfterCurrent
                      ? context.t('Stopping after this step')
                      : context.t(
                          'Keep this window open while packages are changing.',
                        ),
                ),
                if (remaining > 0)
                  OutlinedButton(
                    onPressed: manager.stopAfterCurrent
                        ? null
                        : () {
                            manager.stopAfterCurrent = true;
                            manager.changed();
                          },
                    child: Text(context.t('Stop after this step')),
                  ),
              ],
            )
          else
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: () {
                  manager.resetReview();
                  if (manager.pending.isEmpty) back();
                },
                child: Text(
                  manager.pending.isEmpty
                      ? context.t('Done')
                      : context.t('Return to queue'),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => switch (manager.stage) {
    Stage.review => review(context),
    Stage.running || Stage.finished => live(context),
    _ => jobs(context),
  };
}

class ActivityPage extends StatelessWidget {
  const ActivityPage(this.manager, {super.key});
  final Manager manager;
  @override
  Widget build(BuildContext context) {
    final c = InkColors.of(context);
    return PageBody(
      'History',
      [
        Text(
          'This account’s last 100 steps in BTW. Terminal input and output are never saved.',
          style: TextStyle(color: c.muted),
        ),
        const SizedBox(height: 22),
        if (manager.historyError != null)
          Note(manager.historyError!, danger: true),
        if (manager.history.isEmpty)
          Text(
            context.t('Completed and interrupted changes will appear here.'),
          ),
        for (final row in manager.history)
          ExpansionTile(
            leading: Icon(
              row['result'] == 'Completed' ? Icons.done : Icons.info_outline,
              color: c.fern,
            ),
            tilePadding: EdgeInsets.zero,
            title: Text(
              row['label'],
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              '${DateTime.tryParse(row["time"]) == null ? "" : stamp(DateTime.parse(row["time"]))}  ·  ${row["result"]}',
            ),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: SelectableText(
                    (row['items'] as List? ?? []).join('\n'),
                    style: mono,
                  ),
                ),
              ),
            ],
          ),
      ],
      trailing: manager.history.isEmpty
          ? null
          : TextButton(
              onPressed: () async {
                if (await confirm(
                  context,
                  'Clear history?',
                  'This removes the local activity record. Installed software will be unchanged.',
                  'Clear history',
                  danger: true,
                )) {
                  manager.history.clear();
                  manager.save(activity: true);
                }
              },
              child: Text(context.t('Clear history')),
            ),
    );
  }
}

class UpdatesPage extends StatelessWidget {
  const UpdatesPage(this.manager, this.catalog, this.reload, {super.key});
  final Future<void> Function() reload;
  final Manager manager;
  final Catalog catalog;
  @override
  Widget build(BuildContext context) {
    final c = InkColors.of(context);
    final checking = manager.checking.isNotEmpty;
    final jobs = manager.sources(catalog);
    final available = jobs.where(
      (j) => manager.updates[j.id]?.isNotEmpty == true && !manager.has(j),
    );
    return PageBody(
      'Updates',
      [
        Text(
          manager.checkedAt == null
              ? context.t('Check configured sources when you’re ready.')
              : context.pt
              ? 'Última verificação ${stamp(manager.checkedAt!)}'
              : 'Last checked ${stamp(manager.checkedAt!)}',
          style: TextStyle(color: c.muted),
        ),
        const Note(
          'Arch upgrades run as a full system transaction. Check Arch news first, then upgrade AUR packages. Checks use a separate pacman database.',
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            icon: const Icon(Icons.article_outlined, size: 17),
            onPressed: () => archNews(context, manager),
            label: Text(context.t('Read Arch news')),
          ),
        ),
        if (!checking && manager.updates.values.any((v) => v.isNotEmpty))
          Text(
            updateSummary(catalog, manager.updates, context.t).join('   ·   '),
            style: TextStyle(color: c.fern),
          ),
        if (checking) const LinearProgressIndicator(),
        for (final job in jobs) _UpdateLine(job, manager, catalog),
        if (!checking && available.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              icon: const Icon(Icons.add, size: 18),
              onPressed: () {
                for (final job in available.toList()) {
                  manager.toggle(job);
                }
              },
              label: Text(context.t('Queue available updates')),
            ),
          ),
        const Section('AppImages'),
        _ImageUpdates(manager, catalog, reload),
      ],
      trailing: FilledButton.icon(
        onPressed: checking || manager.busy
            ? null
            : () => manager.check(catalog),
        icon: const Icon(Icons.refresh, size: 19),
        label: Text(
          checking ? context.t('Checking…') : context.t('Check for updates'),
        ),
      ),
    );
  }
}

class _UpdateLine extends StatelessWidget {
  const _UpdateLine(this.job, this.manager, this.catalog);
  final Catalog catalog;
  final Job job;
  final Manager manager;
  @override
  Widget build(BuildContext context) {
    final c = InkColors.of(context);
    final id = job.id;
    final updates = manager.updates[id];
    final problem = manager.checkErrors[id];
    final checking = manager.checking.contains(id);
    final staged = manager.has(job);
    final note = checking
        ? context.t('Checking…')
        : problem != null
        ? context.t('Check failed')
        : updates == null
        ? context.t('Not checked')
        : updates.isEmpty
        ? context.t('Up to date')
        : context.pt
        ? 'Disponíveis · ${updates.length}'
        : '${updates.length} available';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 6,
            spacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(symbol(job.kind), color: c.fern),
                  const SizedBox(width: 14),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.t(job.title),
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 17,
                          ),
                        ),
                        Text(
                          context.t(note),
                          style: TextStyle(
                            color: problem == null
                                ? c.muted
                                : Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              OutlinedButton(
                onPressed: checking || manager.busy
                    ? null
                    : () => stageJob(context, manager, job),
                child: Text(
                  staged ? context.t('Undo update') : context.t('Queue update'),
                ),
              ),
            ],
          ),
        ),
        if (problem != null) Note(problem, danger: true),
        if (updates != null && updates.isNotEmpty)
          ExpansionTile(
            title: Text(context.t('View packages')),
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            children: [
              SizedBox(
                height: (updates.length * 29.0).clamp(35, 240),
                child: ListView.builder(
                  primary: false,
                  itemExtent: MediaQuery.textScalerOf(context).scale(16) + 18,
                  itemCount: updates.length,
                  itemBuilder: (_, i) => Tooltip(
                    message: updates[i],
                    child: InkWell(
                      onTap: () => updateDetails(
                        context,
                        manager,
                        catalog,
                        job,
                        updates[i],
                      ),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          updates[i],
                          maxLines: 1,
                          style: mono,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        Divider(height: 14, color: c.line),
      ],
    );
  }
}

class _ImageUpdates extends StatefulWidget {
  const _ImageUpdates(this.manager, this.catalog, this.reload);
  final Catalog catalog;
  final Manager manager;
  final Future<void> Function() reload;
  @override
  State<_ImageUpdates> createState() => _ImageUpdatesState();
}

class _ImageUpdatesState extends State<_ImageUpdates> {
  String? message;
  bool busy = false;
  Future<void> check() async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final data = await widget.manager.backend.read('image-index');
      await widget.reload();
      message =
          'Checked ${counted(data["count"], "GitHub release")}. ${(data["errors"] as List).join(" ")}';
    } catch (e) {
      message = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final images = widget.catalog.apps
        .expand((a) => a.offers)
        .where((o) => o.upstream && o.managed);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Check GitHub releases for Heroic, LocalSend, Obsidian and FreeCAD. For other imports use Replace on the app to select a new file.',
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: busy ? null : check,
          icon: const Icon(Icons.refresh, size: 18),
          label: Text(
            busy ? context.t('Checking…') : context.t('Check AppImages'),
          ),
        ),
        if (message != null) Note(message!),
        for (final o in images)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(o.package),
            subtitle: Text(
              o.imageUpdate
                  ? '${o.installed} → ${o.version}'
                  : '${o.version} · Current',
            ),
            trailing: o.imageUpdate
                ? TextButton(
                    onPressed: () => stageJob(
                      context,
                      widget.manager,
                      Job.forOffer(o, 'replace'),
                    ),
                    child: Text(
                      widget.manager.has(Job.forOffer(o, 'replace'))
                          ? context.t('Undo update')
                          : context.t('Queue update'),
                    ),
                  )
                : null,
          ),
      ],
    );
  }
}
