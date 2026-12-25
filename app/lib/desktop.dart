import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'actions.dart';
import 'appearance.dart';
import 'catalog.dart';
import 'manager.dart';

Future<void> inspectDrop(
  BuildContext context,
  Manager manager,
  String path,
) async {
  if (manager.busy) return;
  if (path.toLowerCase().endsWith('.appimage')) {
    await pickImage(context, manager, existing: path);
    return;
  }
  if (!path.endsWith('.pkg.tar.zst')) {
    message(context, 'Drop an AppImage or .pkg.tar.zst file.');
    return;
  }
  try {
    final info = await manager.backend.read('archive', {'path': path}) as Json;
    if (!context.mounted) return;
    final job = Job({
      ...info,
      'kind': 'Local',
      'action': 'install',
      'path': path,
      'origin': 'Local archive',
    });
    final approved = await confirm(
      context,
      'Local archive',
      '${job.package}  ${info['version']}\n$path\n\nSHA-256  ${info['digest']}\n\n${context.t("Only install trusted packages. Installation scripts can run as root.")}',
      'Add to queue',
      danger: true,
    );
    if (approved && context.mounted && !manager.has(job))
      await stageJob(context, manager, job);
  } catch (e) {
    if (context.mounted) message(context, e.toString());
  }
}

Uri? website(String s) {
  final uri = Uri.tryParse(s);
  return uri != null &&
          ['https', 'http'].contains(uri.scheme) &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty
      ? uri
      : null;
}

Future<void> openPage(BuildContext context, String s) async {
  final uri = website(s);
  if (uri == null) return;
  try {
    final result = await Process.run('/usr/bin/gio', ['open', uri.toString()]);
    if (result.exitCode != 0) throw Exception(result.stderr);
  } catch (e) {
    if (context.mounted) message(context, e.toString());
  }
}

// Resolve installed metadata, never a free-form command from the catalog.
List<List<String>> launchOptions(Catalog catalog, Offer o) {
  if (o.installed.isEmpty || o.possible) return [];
  final valid = RegExp(r'^[a-zA-Z0-9_][a-zA-Z0-9._+-]*$');
  if (o.kind == 'Flatpak') {
    final scope = o.origin.split(' · ').last;
    if (!['user', 'system'].contains(scope) ||
        !valid.hasMatch(o.package) ||
        !valid.hasMatch(o.channel))
      return [];
    return [
      [
        '/usr/bin/flatpak',
        'run',
        '--$scope',
        '--branch=${o.channel}',
        o.package,
      ],
    ];
  }
  if (o.kind == 'Snap' && valid.hasMatch(o.package))
    return [
      ['/usr/bin/snap', 'run', o.package],
    ];
  if (o.kind == 'AppImage') {
    if (!o.managed ||
        o.package.contains('/') ||
        !o.package.toLowerCase().endsWith('.appimage'))
      return [];
    final data = Platform.environment['XDG_DATA_HOME'];
    final root = data != null && data.startsWith('/')
        ? data
        : '${Platform.environment["HOME"]}/.local/share';
    return [
      ['$root/btw/images/${o.package}'],
    ];
  }
  return [
    for (final f in catalog.native[o.package]?.desktop ?? const <String>[])
      if (!f.contains('/') && f.endsWith('.desktop'))
        ['/usr/bin/gio', 'launch', '/usr/share/applications/$f'],
  ];
}

Future<void> launchApp(
  BuildContext context,
  Catalog c,
  Application a,
  Offer selected,
) async {
  final options = <List<String>>[];
  final labels = <String>[];
  final sources = a.installations.contains(selected)
      ? [selected]
      : a.installations;
  for (final o in sources) {
    final entries = launchOptions(c, o);
    for (final args in entries) {
      options.add(args);
      labels.add(
        '${context.originLabel(o.source)} · ${entries.length > 1 ? args.last.split('/').last : o.package}',
      );
    }
  }
  if (options.isEmpty) {
    message(context, 'No installed launcher found.');
    return;
  }
  final i = options.length == 1
      ? 0
      : await showDialog<int>(
          context: context,
          builder: (ctx) => SimpleDialog(
            title: Text(a.name),
            children: [
              for (final (i, label) in labels.indexed)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, i),
                  child: Text(label),
                ),
            ],
          ),
        );
  if (i == null) return;
  final args = options[i];
  try {
    if (args.first == '/usr/bin/gio') {
      final r = await Process.run(args.first, args.skip(1).toList());
      if (r.exitCode != 0) throw Exception(r.stderr);
    } else {
      await Process.start(
        args.first,
        args.skip(1).toList(),
        mode: ProcessStartMode.detached,
      );
    }
  } catch (e) {
    if (context.mounted) message(context, e.toString());
  }
}

Future<void> appMenu(
  BuildContext context,
  Offset point,
  Manager m,
  Catalog c,
  Application a,
  Offer o,
  VoidCallback refresh,
) async {
  final screen = Overlay.of(context).context.findRenderObject() as RenderBox;
  final pos = screen.globalToLocal(point);
  final picked = await showMenu<String>(
    context: context,
    position: RelativeRect.fromRect(pos & Size.zero, Offset.zero & screen.size),
    items: [
      for (final item in [
        if (a.installed) 'Open',
        'Details',
        if (website(a.homepage) != null) 'Project website',
        'Copy package name',
        m.following.contains(a.id) ? 'Unfollow' : 'Follow',
      ])
        PopupMenuItem(value: item, child: Text(context.t(item))),
    ],
  );
  if (!context.mounted || picked == null) return;
  switch (picked) {
    case 'Open':
      await launchApp(context, c, a, o);
    case 'Details':
      await inspectOffer(
        context,
        m,
        c,
        o,
        name: a.name,
        summary: a.summary,
        icon: a.icon,
      );
    case 'Project website':
      await openPage(context, a.homepage);
    case 'Copy package name':
      await Clipboard.setData(ClipboardData(text: o.package));
    default:
      if (!m.following.remove(a.id)) m.following.add(a.id);
      m.save();
      refresh();
  }
}

class Screenshot extends StatefulWidget {
  const Screenshot(this.links, {super.key});
  final List<String> links;
  @override
  State<Screenshot> createState() => _ScreenshotState();
}

class _ScreenshotState extends State<Screenshot> {
  final HttpClient client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10);
  @override
  void dispose() {
    client.close(force: true);
    super.dispose();
  }

  Future<Uint8List>? pending;
  Future<Uint8List> load(Uri url) async {
    final req = await client.getUrl(url);
    req.followRedirects = false;
    final response = await req.close();
    if (response.statusCode != 200 ||
        response.headers.contentType?.primaryType != 'image')
      throw const FormatException();
    final buffer = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(const Duration(seconds: 12))) {
      if (buffer.length + chunk.length > 8 * 1024 * 1024)
        throw const FormatException();
      buffer.add(chunk);
    }
    return buffer.takeBytes();
  }

  int index = 0;
  @override
  Widget build(BuildContext context) {
    final link = website(widget.links[index]);
    if (link == null || link.scheme != 'https') return const SizedBox.shrink();
    Widget unavailable() => Text(context.t('Screenshot unavailable.'));
    return Column(
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton.icon(
              onPressed: () => setState(() => pending = load(link)),
              icon: const Icon(Icons.image_outlined),
              label: Text('${context.t("Load screenshot")} · ${link.host}'),
            ),
            if (widget.links.length > 1)
              IconButton(
                tooltip: context.t('Next screenshot'),
                onPressed: () => setState(() {
                  index = (index + 1) % widget.links.length;
                  pending = null;
                }),
                icon: const Icon(Icons.navigate_next),
              ),
          ],
        ),
        if (pending != null)
          FutureBuilder<Uint8List>(
            future: pending,
            builder: (_, s) {
              if (s.hasError) return unavailable();
              if (!s.hasData) return const LinearProgressIndicator();
              return Image.memory(
                s.data!,
                cacheWidth: 980,
                fit: BoxFit.contain,
                height: 260,
                semanticLabel: context.t('Screenshot'),
                errorBuilder: (_, _, _) => unavailable(),
              );
            },
          ),
      ],
    );
  }
}
