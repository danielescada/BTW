import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'appearance.dart';
import 'catalog.dart';
import 'manager.dart';
import 'maintenance.dart';
import 'permissions.dart';
import 'desktop.dart';

IconData symbol(String kind) => switch (kind) {
  'Arch' => Icons.change_history,
  'Flatpak' => Icons.view_in_ar_outlined,
  'AUR' => Icons.construction_outlined,
  'Snap' => Icons.layers_outlined,
  'AppImage' => Icons.file_present_outlined,
  _ => Icons.computer_outlined,
};

Future<void> stageJob(
  BuildContext context,
  Manager manager,
  Job job, {
  bool uncertain = false,
}) async {
  if (manager.busy) return;
  final existing = manager.pending[job.id];
  if (existing == null && manager.pending.length >= 256) {
    message(context, 'Review your current queue before adding more changes.');
    return;
  }
  if (existing != null && !existing.same(job)) {
    if (!await confirm(
      context,
      'Replace this selection?',
      context.pt
          ? 'Substituir ${existing.title} (${existing.hint}) por ${job.title} (${job.hint}) na fila?'
          : 'Replace ${existing.title} (${existing.hint}) with ${job.title} (${job.hint}) in the queue?',
      'Replace',
    )) {
      return;
    }
  }
  if (uncertain && existing == null) {
    if (!context.mounted ||
        !await confirm(
          context,
          'Unverified AUR match',
          context.pt
              ? 'Este nome lembra o do aplicativo. Verifique se ${job.package} pertence ao projeto antes de compilar.'
              : 'The package name resembles this app. Check that ${job.package} really belongs to the project before building it.',
          'Queue exact package',
        )) {
      return;
    }
  }
  if (!context.mounted) return;
  manager.toggle(job);
}

Future<void> pickImage(
  BuildContext context,
  Manager manager, {
  Offer? replace,
  String? existing,
}) async {
  try {
    final file = existing != null
        ? XFile(existing)
        : await openFile(
            acceptedTypeGroups: const [
              XTypeGroup(
                label: 'AppImage',
                extensions: ['AppImage', 'appimage'],
              ),
            ],
            confirmButtonText: 'Inspect',
          );
    if (file == null || !context.mounted) return;
    final details = manager.backend.read('image', file.path);
    final job = await showDialog<Job>(
      context: context,
      builder: (ctx) => FutureBuilder<dynamic>(
        future: details,
        builder: (ctx, snapshot) {
          final Json? data = snapshot.data as Json?;
          return AlertDialog(
            title: Text(
              replace == null
                  ? context.t('Import AppImage')
                  : context.t('Replace AppImage'),
              style: title,
            ),
            scrollable: true,
            content: SizedBox(
              width: 510,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SelectableText(file.path, style: mono),
                  if (snapshot.hasError)
                    Note(snapshot.error.toString(), danger: true)
                  else if (data == null)
                    const Padding(
                      padding: EdgeInsets.only(top: 18),
                      child: LinearProgressIndicator(),
                    )
                  else ...[
                    const Section('Managed copy'),
                    Text(
                      '${replace?.package ?? data["package"]}  ·  ${data["arch"]}  ·  ${bytes(data["bytes"])}',
                    ),
                    const Section('SHA-256'),
                    SelectableText(data['digest'], style: mono),
                    Note(
                      replace == null
                          ? context.t(
                              'BTW will create a separate executable copy and an app menu entry. Keep the original or move it later. Only import files you trust.',
                            )
                          : context.t(
                              'The current copy will be saved as a backup. Verify this replacement comes from the same publisher.',
                            ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(context.t('Cancel')),
              ),
              FilledButton(
                onPressed: data == null
                    ? null
                    : () => Navigator.pop(
                        ctx,
                        Job({
                          'kind': 'AppImage',
                          'action': replace == null ? 'import' : 'replace',
                          'package': replace?.package ?? data['package'],
                          'digest': data['digest'],
                          'path': file.path,
                          'origin': 'BTW',
                        }),
                      ),
                child: Text(context.t('Add to queue')),
              ),
            ],
          );
        },
      ),
    );
    if (job == null || !context.mounted) return;
    if (manager.has(job)) {
      message(context, 'This file is already queued.');
      return;
    }
    await stageJob(context, manager, job);
    if (context.mounted && manager.has(job)) {
      message(context, '${job.title} added to the queue.');
    }
  } catch (e) {
    if (context.mounted) message(context, e.toString());
  }
}

class OfferAction extends StatelessWidget {
  const OfferAction({
    super.key,
    this.alongside = false,
    required this.offer,
    required this.manager,
    required this.catalog,
  });
  final Catalog catalog;
  final Offer offer;
  final bool alongside;
  final Manager manager;
  @override
  Widget build(BuildContext context) {
    final o = offer;
    final job = Job.forOffer(o);
    final staged = manager.has(job);
    final missing = switch (o.kind) {
      'Arch' || 'Local' => 'pkexec',
      'AUR' => o.installed.isEmpty ? 'paru' : 'pkexec',
      'Snap' => 'snap',
      'Flatpak' => 'flatpak',
      'AppImage' => o.upstream && !o.managed ? 'curl' : 'gio',
      _ => '',
    };
    if (o.kind == 'AppImage' && !o.managed && !o.upstream) {
      return TextButton.icon(
        onPressed: manager.busy
            ? null
            : () => pickImage(
                context,
                manager,
                existing: '${o.origin}/${o.package}',
              ),
        icon: const Icon(Icons.file_download_outlined, size: 17),
        label: Text(context.t('Import a copy')),
      );
    }
    if (!staged && !catalog.tools.contains(missing)) {
      return Text(
        context.pt ? 'Requer $missing' : 'Requires $missing',
        style: TextStyle(color: InkColors.of(context).muted),
      );
    }
    void onTap() => stageJob(context, manager, job, uncertain: o.possible);
    if (staged) {
      return OutlinedButton.icon(
        onPressed: manager.busy ? null : onTap,
        icon: const Icon(Icons.undo, size: 17),
        label: Text(
          context.pt ? 'Retirar da fila' : 'Undo ${job.verb.toLowerCase()}',
        ),
      );
    }
    if (job.removal) {
      return Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          OutlinedButton.icon(
            onPressed: manager.busy ? null : onTap,
            icon: const Icon(Icons.remove_circle_outline, size: 17),
            style: OutlinedButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            label: Text(
              o.managed
                  ? context.t('Queue removal')
                  : context.t('Queue uninstall'),
            ),
          ),
          if (o.imageUpdate)
            FilledButton(
              onPressed: manager.busy
                  ? null
                  : () =>
                        stageJob(context, manager, Job.forOffer(o, 'replace')),
              child: Text(
                manager.has(Job.forOffer(o, 'replace'))
                    ? context.t('Undo update')
                    : context.t('Queue update'),
              ),
            ),
          if (o.managed && !o.upstream)
            TextButton(
              onPressed: manager.busy
                  ? null
                  : () => pickImage(context, manager, replace: o),
              child: Text(context.t('Replace…')),
            ),
        ],
      );
    }
    return FilledButton.icon(
      onPressed: manager.busy ? null : onTap,
      icon: const Icon(Icons.add, size: 18),
      label: Text(
        alongside ? context.t('Install alongside') : context.t('Queue install'),
      ),
    );
  }
}

Future<void> inspectOffer(
  BuildContext context,
  Manager manager,
  Catalog catalog,
  Offer offer, {
  String summary = '',
  String name = '',
  String icon = '',
}) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => PackageSheet(
      manager: manager,
      catalog: catalog,
      offer: offer,
      summary: summary,
      name: name,
      icon: icon,
    ),
  );
}

class PackageSheet extends StatefulWidget {
  const PackageSheet({
    super.key,
    required this.manager,
    required this.catalog,
    required this.offer,
    required this.summary,
    required this.name,
    required this.icon,
  });
  final Manager manager;
  final Catalog catalog;
  final Offer offer;
  final String summary, name, icon;
  @override
  State<PackageSheet> createState() => _PackageSheetState();
}

class _PackageSheetState extends State<PackageSheet> {
  String? loading;
  String? problem;
  Json? info, aurInfo;
  Package? get linkedLocal {
    final o = widget.offer;
    if (o.kind != 'Local' && o.kind != 'AUR') return null;
    final local = widget.catalog.native[o.package];
    return local?.aurMatch == true ? local : null;
  }

  String? permissions;
  @override
  void initState() {
    super.initState();
    if (['Arch', 'Local'].contains(widget.offer.kind) || linkedLocal != null) {
      fetch('package');
    }
    if (widget.offer.kind == 'Flatpak' && widget.offer.installed.isNotEmpty) {
      fetch('flatpak-info');
    }
  }

  Future<void> fetch(String method) async {
    setState(() {
      loading = method;
      problem = null;
    });
    try {
      final value = await widget.manager.backend.read(
        method,
        method == 'package' && linkedLocal != null
            ? linkedLocal!.offer.target
            : widget.offer.target,
      );
      if (!mounted) return;
      if (method == 'flatpak-info') {
        permissions = value.toString().trim();
      } else if (method == 'aur-info') {
        aurInfo = value as Json;
      } else {
        info = value as Json;
      }
    } catch (e) {
      problem = e.toString();
    } finally {
      if (mounted) setState(() => loading = null);
    }
  }

  Widget dependency(String name, List values) {
    if (values.isEmpty) return const SizedBox.shrink();
    final c = InkColors.of(context);
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 12),
      shape: const Border(),
      title: Text(
        '${context.t(name)}  ·  ${values.length}',
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final item in values)
                ActionChip(
                  label: Text(
                    item.toString(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: mono.copyWith(color: c.fern),
                  ),
                  onPressed: () {
                    final key = item.toString().split(RegExp(r'[<>=:]')).first;
                    final found =
                        widget.catalog.native[key] ??
                        widget.catalog.packages
                            .where((p) => p.name == key && p.kind != 'Flatpak')
                            .firstOrNull;
                    if (found != null) {
                      inspectOffer(
                        context,
                        widget.manager,
                        widget.catalog,
                        found.offer,
                        summary: found.description,
                      );
                    } else {
                      showDialog<void>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: Text(key),
                          content: Text(
                            context.t(
                              'No exact package name found locally. This may be a virtual dependency supplied by another package.',
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: Text(context.t('Close')),
                            ),
                          ],
                        ),
                      );
                    }
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> packageInfo(Json data, {required bool aur}) {
    Widget field(String label, String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(
              context.t(label),
              style: TextStyle(color: InkColors.of(context).muted),
            ),
          ),
          Expanded(child: SelectableText(text)),
        ],
      ),
    );
    final desc = data[aur ? 'Description' : 'summary'];
    final url = data[aur ? 'URL' : 'url'];
    final who = data[aur ? 'Maintainer' : 'maintainer'];
    final licenses = data[aur ? 'License' : 'licenses'];
    final files = data['files'] as List? ?? [];
    return [
      if (aur && data['OutOfDate'] != null)
        const Note('Flagged out of date on the AUR.', danger: true),
      if (desc != null && desc != widget.summary)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: SelectableText(desc),
        ),
      field(
        'Version',
        data[aur ? 'Version' : 'version'] ?? context.t('Unavailable'),
      ),
      if (data['reason'] != null) ...[
        field('Reason', context.t(data['reason'])),
        TextButton.icon(
          icon: const Icon(Icons.account_tree_outlined, size: 17),
          onPressed: () => showPaths(
            context,
            widget.manager,
            widget.catalog,
            widget.offer.package,
          ),
          label: Text(context.t('Why is this installed?')),
        ),
      ],
      if (who != null) field(aur ? 'Maintainer' : context.t('Packager'), who),
      if (url != null) field('Project', url),
      if (licenses is List && licenses.isNotEmpty)
        field('License', licenses.join(', ')),
      if (data['download'] != null)
        field('Package size', bytes(data['download'])),
      if (data['size'] != null) field('Installed size', bytes(data['size'])),
      if (aur) field('Votes', '${data["NumVotes"] ?? 0}'),
      dependency('Required by', data['required'] ?? []),
      dependency('Depends on', data[aur ? 'Depends' : 'depends'] ?? []),
      dependency('Optional', data[aur ? 'OptDepends' : 'optional'] ?? []),
      dependency('Build dependencies', data['MakeDepends'] ?? []),
      dependency('Provides', data[aur ? 'Provides' : 'provides'] ?? []),
      dependency('Conflicts', data[aur ? 'Conflicts' : 'conflicts'] ?? []),
      if (files.isNotEmpty)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(
            context.pt
                ? 'Arquivos instalados · ${data['fileCount']}'
                : 'Installed files  ·  ${quantity(data["fileCount"])}',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          children: [
            if (files.length < data['fileCount'])
              Text(context.t('Showing the first 1,500 paths.')),
            SizedBox(
              height: 220,
              child: ListView.builder(
                primary: false,
                itemCount: files.length,
                itemExtent: 25,
                itemBuilder: (_, i) => Tooltip(
                  message: files[i],
                  child: Text(
                    files[i],
                    style: mono,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
          ],
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = InkColors.of(context), o = widget.offer;
    final shots =
        widget.catalog.byPackage[o.package]
            ?.where((a) => a.offers.any((v) => v.key == o.key))
            .firstOrNull
            ?.screenshots ??
        const <String>[];
    return AlertDialog(
      insetPadding: const EdgeInsets.all(16),
      scrollable: true,
      title: Row(
        children: [
          if (widget.icon.isNotEmpty) ...[
            AppIcon(widget.icon, size: 42),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Text(
              widget.name.isEmpty ? o.package : widget.name,
              style: title,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 580,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.originLabel(o.source),
              style: TextStyle(color: c.fern, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 5),
            SelectableText(o.package, style: mono.copyWith(fontSize: 14)),
            if (o.installed.isNotEmpty) Text(context.t(o.status)),
            if (o.version.isNotEmpty) Text(context.t(o.versionText)),
            if (widget.summary.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: SelectableText(widget.summary),
              ),
            if (shots.isNotEmpty) Screenshot(shots),
            if (o.possible)
              const Note(
                'Possible match based only on the package name. Check the project and publisher.',
                danger: true,
              ),
            if (linkedLocal != null)
              const Note(
                'An AUR entry shares this installed package name. The original installation source is unknown.',
              ),
            if (o.kind == 'AUR' || linkedLocal != null) ...[
              const Note(
                'AUR build files can run commands with your account. Check the complete recipe and dependencies again in Paru.',
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    onPressed: loading == null ? () => fetch('aur-info') : null,
                    icon: const Icon(Icons.cloud_download_outlined, size: 17),
                    label: Text(context.t('Fetch AUR details')),
                  ),
                  OutlinedButton.icon(
                    onPressed: () =>
                        showRecipes(context, widget.manager, o.package),
                    icon: const Icon(Icons.code, size: 17),
                    label: Text(context.t('Build files & diff')),
                  ),
                ],
              ),
            ],
            if (o.kind == 'Flatpak' &&
                permissions == null &&
                (o.installed.isEmpty || problem != null))
              TextButton.icon(
                onPressed: loading == null ? () => fetch('flatpak-info') : null,
                icon: const Icon(Icons.policy_outlined, size: 17),
                label: Text(context.t('Fetch sandbox permissions')),
              ),
            if (loading != null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: LinearProgressIndicator(),
              ),
            if (problem != null) Note(problem!, danger: true),
            if (info != null) ...[
              if (linkedLocal != null) const Section('Local installation'),
              ...packageInfo(info!, aur: false),
            ],
            if (aurInfo != null) ...[
              const Section('Current AUR entry'),
              ...packageInfo(aurInfo!, aur: true),
            ],
            if (permissions != null) PermissionSummary(permissions!),
            if (o.evidence.isNotEmpty) ...[
              const Section('Source'),
              SelectableText(context.evidenceLabel(o.evidence)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.t('Close')),
        ),
        ListenableBuilder(
          listenable: widget.manager,
          builder: (_, _) => OfferAction(
            offer: o,
            manager: widget.manager,
            catalog: widget.catalog,
          ),
        ),
      ],
    );
  }
}

Future<void> showRecipes(
  BuildContext context,
  Manager manager,
  String package,
) async {
  final baseline = manager.reviewedRecipes[package];
  final files = manager.backend.read('recipes', {
    'package': package,
    'baseline': baseline,
  });
  int index = 0;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, change) => AlertDialog(
        insetPadding: const EdgeInsets.all(16),
        title: Text(
          context.pt
              ? 'Arquivos de compilação · $package'
              : 'Build files · $package',
          style: title,
        ),
        content: SizedBox(
          width: 850,
          height: 550,
          child: FutureBuilder<dynamic>(
            future: files,
            builder: (ctx, s) {
              if (s.hasError) {
                return SingleChildScrollView(
                  child: Note(
                    'Could not fetch this recipe. ${s.error}',
                    danger: true,
                  ),
                );
              }
              if (!s.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final data = s.data as Json;
              final entries = [
                ...(data['files'] as List).cast<Json>(),
                if (data['diff'] != '')
                  {
                    'name': data['baseline'] == true
                        ? context.t('Since last review')
                        : context.t('Latest commit diff'),
                    'body': data['diff'],
                  },
              ];
              if (entries.isEmpty)
                return Text(context.t('No files to display.'));
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'AUR · ${data["base"]} · ${data["commit"].toString().substring(0, 10)}',
                    style: mono,
                  ),
                  const SizedBox(height: 8),
                  DropdownButton<int>(
                    value: index,
                    isExpanded: true,
                    items: [
                      for (final (i, file) in entries.indexed)
                        DropdownMenuItem(
                          value: i,
                          child: Text(
                            file['name'],
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (n) => change(() => index = n!),
                  ),
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      color: InkColors.of(ctx).mist,
                      padding: const EdgeInsets.all(12),
                      child: SingleChildScrollView(
                        key: ValueKey(index),
                        child: SelectableText(
                          entries[index]['body'],
                          style: mono.copyWith(fontSize: 13),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    data['commit'] == baseline
                        ? context.t('This revision was already reviewed.')
                        : data['baseline'] == true
                        ? context.t('Diff since your last marked review.')
                        : baseline == null
                        ? context.t('Diff against the previous commit.')
                        : context.t(
                            'Previous review unavailable. Showing only the latest commit diff.',
                          ),
                  ),
                  TextButton(
                    onPressed: () {
                      manager.reviewedRecipes[package] = data['commit'];
                      manager.save();
                      Navigator.pop(ctx);
                    },
                    child: Text(context.t('Mark revision as reviewed')),
                  ),
                  Text(
                    context.t(
                      'Previews may be truncated. Verify the final files in Paru.',
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(context.t('Close')),
          ),
        ],
      ),
    ),
  );
}
