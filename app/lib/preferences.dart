import 'package:material_ui/material_ui.dart';
import 'actions.dart';
import 'appearance.dart';
import 'catalog.dart';
import 'manager.dart';
import 'profiles.dart';

class Preferences extends StatefulWidget {
  const Preferences(
    this.manager,
    this.catalog, {
    super.key,
    required this.refresh,
    required this.back,
  });
  final Manager manager;
  final Catalog catalog;
  final Future<void> Function() refresh;
  final VoidCallback back;
  @override
  State<Preferences> createState() => _PreferencesState();
}

class _PreferencesState extends State<Preferences> {
  String? busy, feedback;
  bool failed = false;
  Future<void> fetch(String source) async {
    if (busy != null) return;
    setState(() {
      busy = source;
      feedback = null;
      failed = false;
    });
    try {
      final result = await widget.manager.backend.read(
        source == 'AUR'
            ? 'aur-index'
            : source == 'AppImages'
            ? 'image-index'
            : 'flatpak-index',
        {'origin': source},
      );
      await widget.refresh();
      feedback = source == 'AppImages'
          ? 'Found ${counted(result["count"], "upstream release")}. ${(result["errors"] as List).join(" ")}'
          : source == 'AUR'
          ? 'Indexed ${quantity(result as int)} AUR names.'
          : 'Refreshed the $source Flatpak catalog.';
    } catch (e) {
      failed = true;
      feedback = e.toString();
    } finally {
      if (mounted) setState(() => busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.manager;
    final c = InkColors.of(context);
    void move(int index, int delta) {
      m.order.insert(index + delta, m.order.removeAt(index));
      m.save();
    }

    return PageBody(
      'Settings',
      [
        if (m.storageError != null) Note(m.storageError!, danger: true),
        const Section('Appearance'),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 20,
          children: [
            Text(context.t('Language')),
            DropdownButton<String>(
              value: m.language,
              items: [
                DropdownMenuItem(
                  value: 'system',
                  child: Text(context.t('System')),
                ),
                const DropdownMenuItem(
                  value: 'pt',
                  child: Text('Português (Brasil)'),
                ),
                const DropdownMenuItem(value: 'en', child: Text('English')),
              ],
              onChanged: (v) {
                if (v != null) {
                  m.language = v;
                  m.save();
                }
              },
            ),
          ],
        ),
        LayoutBuilder(
          builder: (context, box) {
            final columns = box.maxWidth >= 570 ? 4 : 2;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final look in Look.values)
                  SizedBox(
                    width: (box.maxWidth - 12 * (columns - 1)) / columns,
                    child: _ThemeChoice(look, m.look == look, () {
                      m.look = look;
                      m.save();
                    }),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(context.t('Show package names')),
          value: m.packagesShown,
          onChanged: (v) {
            m.packagesShown = v;
            m.save();
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(context.t('Show app summaries')),
          value: m.summariesShown,
          onChanged: (v) {
            m.summariesShown = v;
            m.save();
          },
        ),
        Divider(color: c.line),
        const Section('Source preferences'),
        Text(
          context.t(
            'Bookmark a source and build in an app to remember your choice. Otherwise, BTW prefers installed copies, then follows this order.',
          ),
          style: TextStyle(color: c.muted),
        ),
        const SizedBox(height: 10),
        for (final (i, name) in m.order.indexed)
          Row(
            children: [
              SizedBox(
                width: 25,
                child: Text('${i + 1}', style: mono.copyWith(color: c.muted)),
              ),
              Icon(symbol(name), size: 19, color: c.fern),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
              ),
              if (name == 'Snap' && !widget.catalog.tools.contains('snap'))
                Text(
                  context.t('Unavailable'),
                  style: TextStyle(color: c.muted, fontSize: 13),
                ),
              IconButton(
                tooltip: context.pt ? 'Mover $name para cima' : 'Move $name up',
                onPressed: i == 0 ? null : () => move(i, -1),
                icon: const Icon(Icons.keyboard_arrow_up),
              ),
              IconButton(
                tooltip: context.pt
                    ? 'Mover $name para baixo'
                    : 'Move $name down',
                onPressed: i == m.order.length - 1 ? null : () => move(i, 1),
                icon: const Icon(Icons.keyboard_arrow_down),
              ),
            ],
          ),
        if (m.saved.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text('${context.t('Saved choices')} · ${m.saved.length}'),
            children: [
              for (final entry in m.saved.entries)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(entry.value.split('\u001f')[2]),
                  subtitle: Text(
                    entry.value
                        .split('\u001f')
                        .indexed
                        .where((item) => item.$1 != 2 && item.$2.isNotEmpty)
                        .map((item) => item.$2)
                        .join(' · '),
                  ),
                  trailing: IconButton(
                    tooltip: 'Forget ${entry.value.split('\u001f')[2]}',
                    icon: const Icon(Icons.bookmark_remove_outlined),
                    onPressed: () {
                      m.saved.remove(entry.key);
                      m.save();
                    },
                  ),
                ),
            ],
          ),
        const SizedBox(height: 12),
        Divider(color: c.line),
        const Section('Catalog data'),
        Text(
          context.t(
            'Browsing starts from this computer’s local catalogs. These controls fetch fresh metadata without upgrading your software.',
          ),
          style: TextStyle(color: c.muted),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final code in [
              'AUR',
              'AppImages',
              if (widget.catalog.tools.contains('flatpak')) ...[
                'system',
                'user',
              ],
            ])
              OutlinedButton.icon(
                onPressed: busy != null ? null : () => fetch(code),
                icon: const Icon(Icons.download_outlined, size: 17),
                label: Text(
                  code == 'AUR'
                      ? context.t('Refresh AUR names')
                      : code == 'AppImages'
                      ? context.t('Refresh AppImages')
                      : 'Flatpak · $code',
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          context.t(
            'AppImage refresh checks GitHub releases for Heroic, LocalSend, Obsidian and FreeCAD. Files are downloaded only when you apply an install or update.',
          ),
          style: TextStyle(color: c.muted, fontSize: 14),
        ),
        if (busy != null)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: LinearProgressIndicator(),
          ),
        if (feedback != null) Note(feedback!, danger: failed),
        const SizedBox(height: 16),
        ExpansionTile(
          title: Text(context.t('Keyboard shortcuts')),
          tilePadding: EdgeInsets.zero,
          shape: const Border(),
          children: [
            for (final (keys, use) in const [
              ('Ctrl+F', 'Find an app or package'),
              ('Enter', 'Inspect the first search result'),
              ('Ctrl+1–4', 'Apps, Packages, Updates or History'),
              ('Ctrl+K', 'Open the queue'),
              ('Ctrl+,', 'Open settings'),
              ('F5', 'Reload local catalogs'),
              ('Shift+F10', 'Actions for the focused app'),
              ('Ctrl+Enter', 'Open the focused app'),
              ('Esc', 'Back or clear search'),
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: Text(keys, style: mono.copyWith(fontSize: 14)),
                    ),
                    Expanded(flex: 4, child: Text(context.t(use))),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          context.t(
            'Try “heroic git” or “firefox flatpak” to search for a particular build or source. Press Enter to inspect it.',
          ),
          style: TextStyle(color: c.muted),
        ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          shape: const Border(),
          title: Text(context.t('Software list')),
          children: [
            Text(
              context.t(
                'Export explicit packages, app sources and preferences. Restore adds available software to the queue for review.',
              ),
            ),
            Wrap(
              spacing: 14,
              children: [
                TextButton.icon(
                  icon: const Icon(Icons.file_upload_outlined),
                  onPressed: m.busy
                      ? null
                      : () => exportList(context, m, widget.catalog),
                  label: Text(context.t('Export software list')),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.file_download_outlined),
                  onPressed: m.busy
                      ? null
                      : () => restoreList(context, m, widget.catalog),
                  label: Text(context.t('Restore software list')),
                ),
              ],
            ),
          ],
        ),
        const Section('On this computer'),
        for (final row in widget.catalog.inputs)
          Padding(padding: const EdgeInsets.only(bottom: 3), child: Text(row)),
        for (final row in widget.catalog.warnings) Note(row, danger: true),
        const SizedBox(height: 20),
        Text('BTW 0.1.0  ·  Arch Linux', style: TextStyle(color: c.muted)),
      ],
      trailing: TextButton.icon(
        onPressed: widget.back,
        icon: const Icon(Icons.arrow_back, size: 18),
        label: Text(context.t('Back')),
      ),
    );
  }
}

class _ThemeChoice extends StatelessWidget {
  const _ThemeChoice(this.look, this.selected, this.action);
  final Look look;
  final bool selected;
  final VoidCallback action;
  @override
  Widget build(BuildContext context) {
    final c = InkColors.of(context);
    final palette = switch (look) {
      Look.light => InkColors.light,
      Look.dark => InkColors.dark,
      Look.oled => InkColors.oled,
      Look.system =>
        MediaQuery.platformBrightnessOf(context) == Brightness.dark
            ? InkColors.dark
            : InkColors.light,
    };
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: action,
        borderRadius: BorderRadius.circular(12),
        child: Column(
          children: [
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: palette.paper,
                border: Border.all(
                  color: selected ? c.fern : c.line,
                  width: selected ? 2 : 1,
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Column(
                children: [
                  Row(
                    children: [
                      CustomPaint(
                        size: const Size.square(16),
                        painter: _Swatch(palette.fern),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Container(
                          height: 6,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(4),
                            color: palette.line,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Icon(
                        switch (look) {
                          Look.system => Icons.brightness_auto_outlined,
                          Look.light => Icons.light_mode_outlined,
                          Look.dark => Icons.dark_mode_outlined,
                          Look.oled => Icons.brightness_1_outlined,
                        },
                        size: 15,
                        color: palette.ink,
                      ),
                    ],
                  ),
                  const SizedBox(height: 15),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final col in [
                        palette.fern,
                        palette.ink,
                        palette.muted,
                      ])
                        Container(
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: col,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 13),
                  Container(
                    height: 5,
                    decoration: BoxDecoration(
                      color: palette.tint,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (selected) ...[
                  Icon(Icons.done, size: 16, color: c.fern),
                  const SizedBox(width: 5),
                ],
                Flexible(
                  child: Text(
                    context.t(look.label),
                    style: TextStyle(
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? c.fern : c.ink,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Swatch extends CustomPainter {
  const _Swatch(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(4)),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_Swatch old) => color != old.color;
}
