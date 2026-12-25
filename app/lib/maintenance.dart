import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'actions.dart';
import 'appearance.dart';
import 'catalog.dart';
import 'manager.dart';
import 'permissions.dart';

Future<void> showCleanup(
  BuildContext context,
  Manager manager,
  Catalog catalog,
) async {
  int keep = 3;
  final selected = await showDialog<Job>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, change) {
        Widget option(String kind, String value, String label) {
          final job = Job.cleanup(kind, value);
          return ListTile(
            title: Text(context.t(label)),
            trailing: Icon(manager.has(job) ? Icons.undo : Icons.add),
            onTap: () => Navigator.pop(ctx, job),
          );
        }

        return AlertDialog(
          title: Text(context.t('Cleanup')),
          scrollable: true,
          content: SizedBox(
            width: 460,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.t(
                    'Choose a task to add to the queue. Review the list before applying changes.',
                  ),
                ),
                if (catalog.tools.contains('paccache')) ...[
                  const Section('Package archives'),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    children: [
                      Text(context.t('Versions to keep')),
                      DropdownButton<int>(
                        value: keep,
                        items: [
                          for (final n in [1, 2, 3, 5])
                            DropdownMenuItem(value: n, child: Text('$n')),
                        ],
                        onChanged: (v) => change(() => keep = v!),
                      ),
                    ],
                  ),
                  option('Arch', '$keep', 'Pacman cache'),
                  option('AUR', '$keep', 'Paru build archives'),
                ] else
                  const Note(
                    'Install pacman-contrib to clean package archives.',
                  ),
                const Section('Unused packages'),
                option('Local', 'orphans', 'All orphan packages'),
                if (catalog.tools.contains('flatpak'))
                  for (final scope in ['user', 'system'])
                    option(
                      'Flatpak',
                      scope,
                      context.pt
                          ? 'Flatpaks sem uso · ${context.t(scope)}'
                          : 'Unused Flatpak refs · $scope',
                    ),
                const Note(
                  'Use the Orphans filter to review packages individually. Flatpak lists unused refs in its terminal prompt.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(context.t('Close')),
            ),
          ],
        );
      },
    ),
  );
  if (context.mounted && selected != null)
    await stageJob(context, manager, selected);
}

Future<void> _info(
  BuildContext context,
  String heading,
  Future<Widget> content,
) => showDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    title: Text(context.t(heading)),
    scrollable: true,
    content: SizedBox(
      width: 560,
      child: FutureBuilder<Widget>(
        future: content,
        builder: (_, s) => s.hasError
            ? Note(s.error.toString(), danger: true)
            : s.data ?? const Center(child: CircularProgressIndicator()),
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

Future<void> showPaths(
  BuildContext context,
  Manager m,
  Catalog c,
  String pkg,
) => _info(context, 'Why is this installed?', () async {
  final data =
      await m.backend.read('dependency-paths', {'package': pkg}) as Json;
  final paths = (data['paths'] as List).cast<List>();
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        context.pt
            ? '$pkg · Caminhos mais curtos desde pacotes explícitos'
            : '$pkg · Shortest paths from explicitly installed packages',
      ),
      if (paths.isEmpty)
        const Note(
          'No explicit root found in the paths checked. This alone does not mean the package is unused.',
        ),
      if (data['limited'] == true)
        const Note('Showing a limited set of paths.'),
      for (final route in paths) ...[
        const Divider(),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final name in route.cast<String>()) ...[
              if (name != route.first)
                const Icon(Icons.arrow_forward, size: 14),
              TextButton(
                onPressed:
                    name == pkg || c.native[name] == null || !context.mounted
                    ? null
                    : () => inspectOffer(context, m, c, c.native[name]!.offer),
                child: Text(name),
              ),
            ],
          ],
        ),
      ],
    ],
  );
}());

Future<void> archNews(BuildContext context, Manager m) =>
    _info(context, 'Arch Linux news', () async {
      final news = await m.backend.read('news') as List;
      return Column(
        children: [
          for (final row in news)
            ListTile(
              title: Text(row['title']),
              subtitle: Text(row['date']),
              trailing: const Icon(Icons.open_in_new, size: 17),
              onTap: () async {
                try {
                  final result = await Process.run('/usr/bin/gio', [
                    'open',
                    row['link'],
                  ]);
                  if (result.exitCode != 0) throw Exception(result.stderr);
                } catch (e) {
                  if (context.mounted) message(context, '$e');
                }
              },
            ),
        ],
      );
    }());

List<String> updateSummary(
  Catalog c,
  Map<String, List<String>> batches, [
  String Function(String)? translate,
]) {
  String label(String text) => translate?.call(text) ?? text;
  final counts = <String, int>{};
  bool kernel = false;
  for (final batch in batches.entries) {
    final native =
        batch.key.startsWith('update:Arch:') ||
        batch.key.startsWith('update:AUR:');
    for (final line in batch.value) {
      final name = line.trim().split(RegExp(r'\s+')).first;
      final p = native ? c.native[name] : null;
      final category = !native
          ? batch.key.split(':')[1]
          : p?.explicit == false
          ? label('Dependencies')
          : c.byPackage.containsKey(name)
          ? label('Applications')
          : label('Other packages');
      counts.update(category, (n) => n + 1, ifAbsent: () => 1);
      if (native && RegExp(r'^linux(-lts|-zen|-hardened)?$').hasMatch(name))
        kernel = true;
    }
  }
  return [
    for (final e in counts.entries) '${e.value} ${e.key}',
    if (kernel) label('Kernel update · Plan a restart'),
  ];
}

Future<void> updateDetails(
  BuildContext context,
  Manager m,
  Catalog c,
  Job job,
  String line,
) async {
  final name = line.trim().split(RegExp(r'\s+')).first;
  if (job.kind == 'AUR') {
    await showRecipes(context, m, name);
    return;
  }
  if (job.kind == 'Arch') {
    await _info(context, name, () async {
      final change =
          await m.backend.read('arch-changes', {'package': name}) as Json;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(line, style: mono),
          if (change['description'] != null) Text(change['description']),
          Text('Package archive · ${bytes(change['download'])}'),
          for (final key in ['added', 'removed'])
            if ((change[key] as List).isNotEmpty) ...[
              Section(
                key == 'added'
                    ? context.t('New dependency declarations')
                    : context.t('Removed dependency declarations'),
              ),
              SelectableText(change[key].join(' · ')),
            ],
          if (change['url'] != null) SelectableText(change['url']),
          if (change['changelog'] != '') ...[
            const Section('Installed changelog'),
            SelectableText(change['changelog'], style: mono),
          ],
        ],
      );
    }());
    return;
  }
  if (job.kind == 'Flatpak') {
    final offers =
        c.byPackage[name]
            ?.expand((a) => a.installations)
            .where(
              (o) =>
                  o.kind == 'Flatpak' &&
                  o.package == name &&
                  o.origin.endsWith(' · ${job.origin}') &&
                  line.split(RegExp(r'\s+')).contains(o.channel),
            )
            .toList() ??
        [];
    if (offers.length == 1) {
      final o = offers.single;
      await _info(context, name, () async {
        final current =
            await m.backend.read('flatpak-info', o.target) as String;
        final next =
            await m.backend.read('flatpak-info', {...o.target, 'installed': ''})
                as String;
        final old = describeAccess(
          current,
        ).map((e) => '${e.label} · ${e.text}').toSet();
        final requested = describeAccess(
          next,
        ).map((e) => '${e.label} · ${e.text}').toSet();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText(line),
            const Section('Permissions · current vs remote'),
            const Note(
              'Includes local overrides. Check the full metadata for other changes.',
            ),
            for (final s in requested.difference(old)) Text('+ $s'),
            for (final s in old.difference(requested)) Text('− $s'),
            for (final entry in {'Current': current, 'Remote': next}.entries)
              ExpansionTile(
                title: Text(entry.key),
                children: [SelectableText(entry.value, style: mono)],
              ),
          ],
        );
      }());
      return;
    }
  }
  await _info(context, name, Future.value(SelectableText(line)));
}
