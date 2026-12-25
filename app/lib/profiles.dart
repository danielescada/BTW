import 'dart:convert';
import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'catalog.dart';
import 'manager.dart';
import 'appearance.dart';

/// Portable references only. Paths, shell commands, approval tokens, history
/// and provider-specific installation instructions never cross machines.
Json softwareList(Catalog c, Manager m) {
  final apps = <Json>[];
  for (final p in c.packages) {
    if (p.installed.isEmpty) continue;
    if (p.kind == 'Arch' || p.kind == 'Local') {
      if (!p.explicit) continue;
    } else if (p.kind == 'AUR')
      continue;
    final o = p.offer;
    apps.add({
      'kind': o.kind,
      'package': o.package,
      'origin': o.kind == 'AppImage' && !o.upstream ? 'Local file' : o.origin,
      'channel': o.channel,
      if (p.aurMatch) 'aurMatch': true,
    });
  }
  return {
    'format': 'btw/software-list/1',
    'apps': apps,
    'preferences': {
      'order': m.order,
      'look': m.look.name,
      'sort': m.sort.name,
      'packages': m.packagesShown,
      'summaries': m.summariesShown,
      'saved': {
        for (final a in c.apps)
          if (!a.id.contains('/') &&
              a.offers.any(
                (o) =>
                    o.key == m.saved[a.id] &&
                    !o.possible &&
                    !o.origin.startsWith('/'),
              ))
            a.id: m.saved[a.id],
      },
    },
  };
}

class RestorePlan {
  final jobs = <String, Job>{};
  final missing = <String>[], matches = <String, Job>{};
  int present = 0;
  final Json preferences;
  final saved = <String, String>{};
  RestorePlan(Catalog c, Json source)
    : preferences = source['preferences'] is Json ? source['preferences'] : {} {
    if (source['format'] != 'btw/software-list/1' ||
        source['apps'] is! List ||
        (source['apps'] as List).length > 20000) {
      throw const FormatException('Unsupported software list.');
    }
    final index = {
      for (final p in c.packages)
        if (p.ref != null) p.ref!.key: p.ref!,
    };
    final aur = {
      for (final p in c.packages)
        if (p.kind == 'AUR') p.name: p,
    };
    final preferred = preferences['saved'];
    if (preferred is Json) {
      for (final a in c.apps) {
        if (a.offers.any((o) => o.key == preferred[a.id] && !o.possible))
          saved[a.id] = preferred[a.id];
      }
    }
    for (final entry in source['apps'] as List) {
      if (entry is! Json ||
          !['package', 'kind', 'origin', 'channel'].every(
            (k) =>
                entry[k] is String &&
                (entry[k] as String).length <= 512 &&
                !(entry[k] as String).contains(RegExp(r'[\x00-\x1f]')),
          )) {
        throw const FormatException('Invalid software entry.');
      }
      final name = entry['package'] as String;
      final kind = entry['kind'] as String;
      final origin = entry['origin'] as String;
      final branch = entry['channel'] as String;
      final label = [
        name,
        kind,
        origin,
        branch,
      ].where((v) => v.isNotEmpty).join(' · ');
      Offer? o;
      if (kind == 'Arch') {
        final p = c.records['$origin/$name'];
        if (p?.kind == 'Arch' && p?.source == origin && p?.name == name)
          o = p!.offer;
      } else if (kind == 'Local' || kind == 'AUR') {
        if (c.native[name]?.kind == 'Local') {
          present++;
          continue;
        }
        if ((kind == 'AUR' || entry['aurMatch'] == true) &&
            aur.containsKey(name) &&
            c.native[name] == null &&
            c.tools.contains('paru')) {
          final j = Job.forOffer(aur[name]!.offer);
          if (j.action == 'install') matches[j.id] = j;
          continue;
        }
      } else if (['Flatpak', 'AppImage', 'Snap'].contains(kind)) {
        o = index[[kind, origin, name, branch].join('\u001f')];
      }
      if (o == null || o.possible) {
        missing.add(label);
        continue;
      }
      if (o.installed.isNotEmpty) {
        present++;
        continue;
      }
      final tool = switch (o.kind) {
        'Arch' => 'pkexec',
        'AppImage' => 'curl',
        _ => o.kind.toLowerCase(),
      };
      if (!c.tools.contains(tool) || (o.kind == 'AppImage' && !o.upstream)) {
        missing.add(label);
        continue;
      }
      final j = Job.forOffer(o);
      if (!['install', 'import'].contains(j.action) ||
          c.native.containsKey(name) && o.kind == 'Arch') {
        missing.add(label);
        continue;
      }
      if (jobs.containsKey(j.id) && !jobs[j.id]!.same(j)) {
        missing.add(label);
        continue;
      }
      jobs[j.id] = j;
    }
  }
  void applyPreferences(Manager m) {
    if (preferences['order'] case final List order) {
      m.order = {
        ...order.whereType<String>().where(Manager.providers.contains),
        ...m.order,
      }.toList();
    }
    m.look =
        Look.values.where((v) => v.name == preferences['look']).firstOrNull ??
        m.look;
    m.sort =
        SortBy.values.where((v) => v.name == preferences['sort']).firstOrNull ??
        m.sort;
    if (preferences['packages'] case final bool v) m.packagesShown = v;
    if (preferences['summaries'] case final bool v) m.summariesShown = v;
    m.saved.addAll(saved);
    m.save();
  }
}

const _type = XTypeGroup(label: 'BTW JSON', extensions: ['json']);
Future<void> exportList(BuildContext context, Manager m, Catalog c) async {
  try {
    final file = await getSaveLocation(
      suggestedName: 'btw-software.json',
      acceptedTypeGroups: const [_type],
    );
    if (file == null) return;
    final data = softwareList(c, m);
    final dest = File(file.path);
    if (dest.existsSync() &&
        (!context.mounted ||
            !await confirm(
              context,
              'Replace file?',
              file.path,
              'Replace',
              danger: true,
            )))
      return;
    Storage(config: dest, state: dest).write(dest, data);
    if (context.mounted)
      message(
        context,
        context.pt
            ? '${(data["apps"] as List).length} itens exportados.'
            : 'Exported ${(data["apps"] as List).length} entries.',
      );
  } catch (e) {
    if (context.mounted) message(context, e.toString());
  }
}

Future<void> restoreList(BuildContext context, Manager m, Catalog c) async {
  try {
    final selected = await openFile(acceptedTypeGroups: const [_type]);
    if (selected == null) return;
    if (await selected.length() > 4 * 1024 * 1024)
      throw const FormatException('Software list exceeds 4 MiB.');
    final source = jsonDecode(await selected.readAsString());
    if (source is! Json) throw const FormatException('Invalid software list.');
    final plan = RestorePlan(c, source);
    if (!context.mounted || m.busy) return;
    var prefs = false, aur = false;
    final items = [
      ...plan.jobs.values,
      ...plan.matches.values,
    ].where((j) => !m.pending.containsKey(j.id)).toList();
    final accept = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final count = items.where((j) => aur || j.kind != 'AUR').length;
          final room = 256 - m.pending.length;
          return AlertDialog(
            scrollable: true,
            title: Text(context.t('Restore software list')),
            content: SizedBox(
              width: 540,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.pt
                        ? '${plan.present} instalados · ${plan.missing.length} indisponíveis · ${count.clamp(0, room)} para a fila'
                        : '${plan.present} installed · ${plan.missing.length} unavailable · ${count.clamp(0, room)} to queue',
                  ),
                  if (count > room)
                    const Note(
                      'The queue holds 256 changes. Restore the list again after applying this batch.',
                    ),
                  if (plan.matches.isNotEmpty)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        context.pt
                            ? 'Incluir ${plan.matches.length} possíveis correspondências do AUR'
                            : 'Include ${plan.matches.length} possible AUR matches',
                      ),
                      subtitle: Text(
                        context.t(
                          'Names alone cannot confirm their origin. Check every recipe before installing.',
                        ),
                      ),
                      value: aur,
                      onChanged: (v) => set(() => aur = v!),
                    ),
                  if (plan.preferences.isNotEmpty)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        context.t('Import appearance and source preferences'),
                      ),
                      value: prefs,
                      onChanged: (v) => set(() => prefs = v!),
                    ),
                  const Section('Software'),
                  SizedBox(
                    height: 230,
                    child: ListView.builder(
                      itemCount: items.length + plan.missing.length,
                      itemBuilder: (_, i) {
                        if (i >= items.length)
                          return ListTile(
                            title: Text(plan.missing[i - items.length]),
                            subtitle: Text(context.t('Unavailable · skipped')),
                          );
                        final j = items[i];
                        return ListTile(
                          title: Text(j.package),
                          subtitle: Text(j.hint),
                          enabled: j.kind != 'AUR' || aur,
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(context.t('Cancel')),
              ),
              FilledButton(
                onPressed: prefs || count > 0 && room > 0
                    ? () => Navigator.pop(ctx, true)
                    : null,
                child: Text(context.t('Restore selection')),
              ),
            ],
          );
        },
      ),
    );
    if (accept != true || !context.mounted || m.busy) return;
    if (prefs) plan.applyPreferences(m);
    final added = m.enqueueInstalls(items.where((j) => aur || j.kind != 'AUR'));
    message(
      context,
      context.pt
          ? '$added na fila. Revise antes de aplicar.'
          : 'Added $added to the queue. Review before applying.',
    );
  } catch (e) {
    if (context.mounted) message(context, e.toString());
  }
}
