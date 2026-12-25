import 'package:material_ui/material_ui.dart';
import 'appearance.dart';
import 'catalog.dart';

import 'actions.dart';
import 'manager.dart';

class Details extends StatelessWidget {
  const Details({
    super.key,
    required this.app,
    required this.manager,
    required this.catalog,
    required this.selected,
    required this.choose,
    required this.bookmark,
    required this.regroup,
    required this.close,
    required this.position,
  });
  final Application app;
  final Manager manager;
  final Catalog catalog;
  final Offer selected;
  final ValueChanged<Offer> choose;
  final VoidCallback bookmark, regroup;

  Future<void> switchSource(
    BuildContext context,
    List<Offer> candidates,
  ) async {
    var old = candidates.first;
    final choice = await showDialog<SourceChange>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, change) => AlertDialog(
          title: Text('Switch ${app.name} to ${selected.kind}?'),
          scrollable: true,
          content: SizedBox(
            width: 475,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (candidates.length > 1)
                  DropdownButton<Offer>(
                    value: old,
                    isExpanded: true,
                    items: [
                      for (final o in candidates)
                        DropdownMenuItem(
                          value: o,
                          child: Text('${o.source} · ${o.package}'),
                        ),
                    ],
                    onChanged: (o) => change(() => old = o!),
                  ),
                SelectableText(SourceChange(app.id, old, selected).description),
                const SizedBox(height: 14),
                const Text(
                  'Install the new copy first. Once both copies are verified, BTW will save the new choice and offer a separate removal for the old one.',
                ),
                const SizedBox(height: 10),
                const Text(
                  'Preferences and personal files are not migrated. Open the new copy and check your data before removing the previous one.',
                ),
                for (final o in [old, selected])
                  if (o.kind == 'Flatpak')
                    SelectableText('~/.var/app/${o.package}/', style: mono),
                if (old.kind == 'Snap' || selected.kind == 'Snap')
                  const SelectableText('~/snap/', style: mono),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(ctx, SourceChange(app.id, old, selected)),
              child: const Text('Queue installation'),
            ),
          ],
        ),
      ),
    );
    if (choice != null && context.mounted)
      await stageJob(context, manager, choice.install);
  }

  Future<void> manageCopies(BuildContext context) async {
    final copy = await showDialog<Offer>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Installed copies · ${app.name}'),
        scrollable: true,
        content: SizedBox(
          width: 480,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Choose a preferred copy. The others will stay installed unless you queue their removal.',
              ),
              for (final o in app.installations)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(symbol(o.kind)),
                  title: Text(o.source),
                  subtitle: Text(
                    [
                      o.package,
                      o.channel,
                      o.installed,
                    ].where((v) => v.isNotEmpty).join(' · '),
                  ),
                  trailing: manager.has(Job.forOffer(o))
                      ? const Icon(Icons.remove_circle_outline)
                      : manager.saved[app.id] == o.key
                      ? const Icon(Icons.bookmark)
                      : const Icon(Icons.bookmark_border),
                  onTap: manager.has(Job.forOffer(o))
                      ? null
                      : () => Navigator.pop(ctx, o),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (!context.mounted || copy == null) return;
    if (manager.saved[app.id] != copy.key) manager.remember(app.id, copy);
    choose(copy);
  }

  String facts(Offer o) {
    final p = app.metadata[o];
    return [
      switch (o.kind) {
        'Flatpak' => 'Sandbox · ${o.origin.split(' · ').last} installation',
        'AUR' =>
          o.build == 'Prebuilt'
              ? 'Community recipe · Prebuilt binary'
              : 'Community recipe · Local build',
        'Arch' => 'Native package',
        'AppImage' => 'Standalone executable',
        'Snap' => 'Snap · ${o.channel}',
        _ => 'Local installation',
      },
      if (p != null && p.download > 0 && o.installed.isEmpty)
        '${bytes(p.download)} archive',
      if (p != null && p.size > 0) '${bytes(p.size)} on disk',
    ].join('  ·  ');
  }

  Future<void> edit(BuildContext context, Offer o, String action) async {
    final key = catalog.linkKey(o);
    if (action == 'link') {
      String filter = '';
      final destination = await showDialog<String>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, set) {
            final results = catalog.original
                .where(
                  (a) =>
                      a.id != app.id &&
                      a.id != catalog.owners[o] &&
                      !a.offers.any((x) => x.key == o.key) &&
                      a.index.contains(filter),
                )
                .toList();
            return AlertDialog(
              title: Text('Link ${o.package} to…'),
              content: SizedBox(
                width: 440,
                height: 380,
                child: Column(
                  children: [
                    TextField(
                      autofocus: true,
                      onChanged: (s) =>
                          set(() => filter = s.trim().toLowerCase()),
                      decoration: const InputDecoration(
                        hintText: 'Find another app',
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        itemCount: results.length,
                        itemBuilder: (_, i) => ListTile(
                          title: Text(results[i].name),
                          subtitle: Text(results[i].id),
                          onTap: () => Navigator.pop(ctx, results[i].id),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
              ],
            );
          },
        ),
      );
      if (destination == null || !context.mounted) return;
      manager.links[key] = destination;
    } else if (action == 'reset') {
      manager.links.remove(key);
    } else {
      manager.links[key] = '';
    }
    manager.save();
    if (context.mounted) Navigator.pop(context);
    regroup();
  }

  final VoidCallback close;
  final double position;

  Future<void> explain(BuildContext context) async {
    final c = InkColors.of(context);
    final offer = await showDialog<Offer>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: c.paper,
        title: Text(app.name, style: title),
        insetPadding: const EdgeInsets.all(16),
        scrollable: true,
        content: SizedBox(
          width: 540,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(app.id, style: mono.copyWith(color: c.fern)),
              const SizedBox(height: 10),
              if (app.summary.isNotEmpty) Text(app.summary),
              const SizedBox(height: 15),
              for (final o in app.offers) ...[
                Divider(color: c.line),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${o.label} · ${o.origin}',
                        style: TextStyle(
                          color: c.muted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(context, o),
                      child: Text(o == selected ? 'Selected' : 'Inspect'),
                    ),
                    if (catalog.owners.containsKey(o))
                      PopupMenuButton<String>(
                        tooltip: 'Edit grouping',
                        onSelected: (value) => edit(context, o, value),
                        itemBuilder: (_) => [
                          if (app.offers.length > 1)
                            const PopupMenuItem(
                              value: 'separate',
                              child: Text('Separate this package'),
                            ),
                          const PopupMenuItem(
                            value: 'link',
                            child: Text('Link to another app'),
                          ),
                          if (manager.links.containsKey(catalog.linkKey(o)))
                            const PopupMenuItem(
                              value: 'reset',
                              child: Text('Restore original grouping'),
                            ),
                        ],
                      ),
                  ],
                ),
                SelectableText(o.package, style: mono.copyWith(fontSize: 14)),
                if (o.version.isNotEmpty || o.installed.isNotEmpty)
                  Text(
                    [
                      o.status,
                      o.versionText,
                    ].where((s) => s.isNotEmpty).join('  ·  '),
                  ),
                const SizedBox(height: 5),
                Text(
                  [
                    facts(o),
                    if (manager.links.containsKey(catalog.linkKey(o)))
                      'Grouped manually on this device',
                    o.evidence,
                  ].join('\n'),
                  style: TextStyle(color: c.muted, fontSize: 14),
                ),
                const SizedBox(height: 6),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (offer != null && context.mounted) choose(offer);
  }

  @override
  Widget build(BuildContext context) {
    final c = InkColors.of(context);
    final saved = manager.saved[app.id];
    final otherCopies = app.installations.where((o) => o.key != selected.key);
    final candidates = otherCopies
        .where((o) => SourceChange.canSwitch(o, selected))
        .toList();
    final canSwitch =
        candidates.isNotEmpty &&
        catalog.tools.contains(switch (selected.kind) {
          'Arch' => 'pkexec',
          'AppImage' => 'curl',
          'AUR' => 'paru',
          _ => selected.kind.toLowerCase(),
        });
    final remembered = saved == selected.key;
    final stale =
        saved != null && !app.offers.any((o) => o.key == saved && !o.possible);
    final groups = <Widget>[];
    var options = app.offers;
    void dimension(
      String label,
      String Function(Offer) value, {
      bool source = false,
    }) {
      final candidates = options;
      final labels = candidates.map(value).toSet();
      if (labels.length > 1) {
        groups.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 76,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 7),
                    child: Text(
                      label,
                      style: TextStyle(fontSize: 14, color: c.muted),
                    ),
                  ),
                ),
                Expanded(
                  child: Wrap(
                    spacing: 3,
                    runSpacing: 4,
                    children: [
                      for (final v in labels)
                        Choice(
                          v.isEmpty ? 'Default' : v,
                          v == value(selected),
                          () {
                            if (v == value(selected)) return;
                            final matches = candidates.where(
                              (o) => value(o) == v,
                            );
                            choose(
                              matches
                                      .where((o) => o.key == saved)
                                      .firstOrNull ??
                                  matches.first,
                            );
                          },
                          underline: source,
                          icon: source
                              ? symbol(
                                  candidates
                                      .firstWhere((o) => value(o) == v)
                                      .kind,
                                )
                              : null,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      }
      options = candidates.where((o) => value(o) == value(selected)).toList();
    }

    dimension('Source', (o) => o.label, source: true);
    dimension('Origin', (o) => o.origin);
    dimension('Channel', (o) => o.channel);
    dimension('Build', (o) => o.build);
    dimension('Package', (o) => o.package);
    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (groups.isEmpty) ...[
          Text(app.name, style: title.copyWith(fontSize: 21)),
          const SizedBox(height: 6),
          Text(
            app.summary.isEmpty ? app.id : app.summary,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: c.muted, fontSize: 15),
          ),
        ] else
          ...groups,
      ],
    );
    final right = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                selected.source,
                style: TextStyle(fontSize: 14, color: c.muted),
              ),
            ),
            if (!selected.possible)
              IconButton(
                tooltip: remembered
                    ? 'Forget this choice'
                    : saved == null
                    ? 'Save this choice'
                    : 'Use this as the saved choice',
                onPressed: bookmark,
                icon: Icon(
                  remembered ? Icons.bookmark : Icons.bookmark_border,
                  color: remembered ? c.fern : c.muted,
                  size: 19,
                ),
                constraints: const BoxConstraints.tightFor(
                  width: 32,
                  height: 32,
                ),
                padding: EdgeInsets.zero,
              ),
          ],
        ),
        if (stale)
          const Note(
            'Your saved source is unavailable. Check this selection before queuing it.',
          ),
        SelectableText(
          selected.package,
          style: mono.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 5),
        if (selected.status.isNotEmpty)
          Text(
            selected.status,
            style: TextStyle(
              fontSize: 15,
              color: c.fern,
              fontWeight: FontWeight.w600,
            ),
          ),
        if (selected.versionText.isNotEmpty)
          Text(
            selected.versionText,
            style: TextStyle(fontSize: 14, color: c.muted),
          ),
        Text(facts(selected), style: TextStyle(color: c.muted, fontSize: 14)),
        if (selected.possible)
          const Text(
            'Unverified name match',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
        if (selected.kind == 'AUR' && selected.installed.isNotEmpty)
          Text(
            'Original install source unknown',
            style: TextStyle(color: c.muted, fontSize: 13),
          ),
        if (otherCopies.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            selected.installed.isEmpty
                ? 'Currently installed'
                : 'Also installed',
            style: TextStyle(fontSize: 14, color: c.muted),
          ),
          for (final o in otherCopies)
            TextButton.icon(
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                alignment: Alignment.centerLeft,
                minimumSize: const Size(24, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () => choose(o),
              icon: Icon(symbol(o.kind), size: 16),
              label: Text(
                [
                  if (o.kind == 'Flatpak') ...[
                    o.source,
                    o.channel,
                  ] else ...[
                    o.kind,
                    o.package,
                  ],
                  if (o.installed != o.status) o.installed,
                  if (manager.has(Job.forOffer(o))) 'Removal queued',
                ].where((v) => v.isNotEmpty).join('  ·  '),
              ),
            ),
        ],
        const SizedBox(height: 6),
        Wrap(
          spacing: 12,
          runSpacing: 5,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (app.installations.length > 1)
              TextButton(
                onPressed: () => manageCopies(context),
                child: const Text('Manage copies'),
              ),
            if (canSwitch && !manager.has(Job.forOffer(selected)))
              TextButton.icon(
                icon: const Icon(Icons.swap_horiz, size: 18),
                onPressed: manager.busy
                    ? null
                    : () => switchSource(context, candidates),
                label: Text('Switch to ${selected.kind}'),
              ),
            OfferAction(
              offer: selected,
              manager: manager,
              catalog: catalog,
              alongside: canSwitch,
            ),
            TextButton(
              onPressed: () => inspectOffer(
                context,
                manager,
                catalog,
                selected,
                summary: app.summary,
                name: app.name,
                icon: app.icon,
              ),
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              child: const Text('Details'),
            ),
            if (app.offers.length > 1 || catalog.owners.containsKey(selected))
              TextButton.icon(
                onPressed: () => explain(context),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(20, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.account_tree_outlined, size: 16),
                label: Text(
                  app.offers.length > 1 ? 'Why grouped?' : 'Grouping',
                ),
              ),
          ],
        ),
      ],
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(32, 18, 44, 18),
          decoration: BoxDecoration(
            color: c.mist,
            border: Border.symmetric(horizontal: BorderSide(color: c.line)),
          ),
          child: LayoutBuilder(
            builder: (context, box) => box.maxWidth >= 600
                ? Row(
                    children: [
                      Expanded(flex: 6, child: left),
                      const SizedBox(width: 18),
                      Expanded(
                        flex: 5,
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border(left: BorderSide(color: c.line)),
                          ),
                          padding: const EdgeInsets.only(left: 24),
                          child: right,
                        ),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      left,
                      Divider(color: c.line),
                      right,
                    ],
                  ),
          ),
        ),
        Positioned(
          top: -8,
          left: position - 8,
          child: Transform.rotate(
            angle: 0.785398,
            child: Container(
              width: 16,
              height: 16,
              decoration: BoxDecoration(
                color: c.mist,
                border: Border(
                  top: BorderSide(color: c.line),
                  left: BorderSide(color: c.line),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: 3,
          right: 3,
          child: IconButton(
            onPressed: close,
            tooltip: 'Close details',
            icon: const Icon(Icons.close, size: 18),
          ),
        ),
      ],
    );
  }
}
