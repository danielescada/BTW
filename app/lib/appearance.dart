import 'language.dart';
export 'language.dart';
import 'dart:io';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';

class InkColors {
  const InkColors(
    this.paper,
    this.mist,
    this.ink,
    this.muted,
    this.line,
    this.fern,
    this.tint,
  );
  final Color paper, mist, ink, muted, line, fern, tint;
  static const light = InkColors(
    Color(0xfffffefa),
    Color(0xfff4f5ed),
    Color(0xff252d28),
    Color(0xff566258),
    Color(0xffe0e4da),
    Color(0xff1b604c),
    Color(0xffdfede2),
  );
  static const dark = InkColors(
    Color(0xff1c201e),
    Color(0xff252b27),
    Color(0xffeff2eb),
    Color(0xffb6c1b7),
    Color(0xff3b443e),
    Color(0xff99d3b6),
    Color(0xff314d40),
  );
  static const oled = InkColors(
    Color(0xff000000),
    Color(0xff0b0c0c),
    Color(0xfff7f8f8),
    Color(0xffbac2c2),
    Color(0xff262a29),
    Color(0xff8be7bd),
    Color(0xff0d2d22),
  );
  static InkColors of(BuildContext context) {
    final theme = Theme.of(context);
    if (theme.scaffoldBackgroundColor == oled.paper) return oled;
    return theme.brightness == Brightness.dark ? dark : light;
  }
}

const mono = TextStyle(
  fontFamily: 'Liberation Mono',
  fontFamilyFallback: ['monospace'],
  fontSize: 12,
  height: 1.35,
);
const title = TextStyle(
  fontFamily: 'Source Serif 4',
  fontFamilyFallback: ['serif'],
  fontSize: 24,
  fontWeight: FontWeight.bold,
  letterSpacing: -0.6,
);
String quantity(int n) => n.toString().replaceAllMapped(
  RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
  (m) => '${m[1]},',
);

String counted(int count, String singular) =>
    '${quantity(count)} $singular${count == 1 ? "" : "s"}';

class AppIcon extends StatelessWidget {
  const AppIcon(this.path, {super.key, this.size = 60});
  final String path;
  final double size;
  // An icon grid has a small working set even when the catalog contains
  // thousands of applications. Bound both the count and decoded pixel cost.
  static void configureCache() {
    PaintingBinding.instance.imageCache
      ..maximumSize = 320
      ..maximumSizeBytes = 24 * 1024 * 1024;
  }

  static ImageProvider thumbnail(
    ImageProvider source,
    double logicalSize,
    double scale,
  ) {
    final pixels = (logicalSize * scale).ceil().clamp(64, 256);
    return ResizeImage(
      source,
      width: pixels,
      height: pixels,
      policy: ResizeImagePolicy.fit,
    );
  }

  // Arch ships JPEG XL icons, which Flutter cannot decode directly. Keep a
  // small in-memory LRU and bound parallel decoders during fast scrolling.
  static final _cache = <String, Future<Uint8List?>>{};
  static final _workers = List<Future<void>>.generate(3, (_) => Future.value());
  static int _next = 0;
  static Future<Uint8List?> _decode(String path) {
    final prior = _cache.remove(path);
    if (prior != null) return _cache[path] = prior;
    if (_cache.length >= 100) _cache.remove(_cache.keys.first);
    final slot = (_next++) % _workers.length;
    late final Future<Uint8List?> task;
    task = _workers[slot].then((_) async {
      if (!identical(_cache[path], task)) return null;
      try {
        final proc = await Process.run('/usr/bin/djxl', [
          path,
          '-',
          '--output_format',
          'png',
          '--num_threads',
          '1',
          '--quiet',
        ], stdoutEncoding: null);
        if (proc.exitCode == 0) return proc.stdout as Uint8List;
      } on ProcessException {
        return null;
      }
      return null;
    });
    _workers[slot] = task.then<void>((_) {});
    return _cache[path] = task;
  }

  @override
  Widget build(BuildContext context) {
    final fallback = Icon(
      Icons.widgets_outlined,
      size: size * .76,
      color: InkColors.of(context).muted,
    );
    final scale = MediaQuery.devicePixelRatioOf(context);
    Widget image(ImageProvider provider) => Image(
      image: thumbnail(provider, size, scale),
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => fallback,
    );
    return SizedBox.square(
      dimension: size,
      child: path.isEmpty
          ? fallback
          : path.endsWith('.jxl')
          ? FutureBuilder<Uint8List?>(
              key: ValueKey(path),
              future: _decode(path),
              builder: (context, snap) =>
                  snap.data == null ? fallback : image(MemoryImage(snap.data!)),
            )
          : image(FileImage(File(path))),
    );
  }
}

class Choice extends StatelessWidget {
  const Choice(
    this.text,
    this.selected,
    this.action, {
    super.key,
    this.icon,
    this.underline = false,
  });
  final String text;
  final bool selected, underline;
  final VoidCallback action;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final c = InkColors.of(context);
    final color = selected ? c.fern : c.muted;
    return Semantics(
      selected: selected,
      child: TextButton(
        style: TextButton.styleFrom(
          minimumSize: const Size(12, 34),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: color,
          backgroundColor: selected && !underline ? c.tint : Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        ),
        onPressed: action,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 17),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                context.t(text),
                style: TextStyle(
                  fontSize: 15,
                  height: 1.25,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  decoration: selected && underline
                      ? TextDecoration.underline
                      : null,
                  decorationColor: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String bytes(int value) {
  if (value < 1024) return '$value B';
  var amount = value.toDouble();
  for (final unit in ['KiB', 'MiB', 'GiB', 'TiB']) {
    amount /= 1024;
    if (amount < 1024 || unit == 'TiB') {
      return '${amount.toStringAsFixed(amount >= 100 ? 0 : 1)} $unit';
    }
  }
  return '$value B';
}

String stamp(DateTime time) {
  final date = time.toLocal();
  String pair(int value) => value.toString().padLeft(2, '0');
  return '${date.year}-${pair(date.month)}-${pair(date.day)}   ${pair(date.hour)}:${pair(date.minute)}';
}

class Brand extends StatelessWidget {
  const Brand({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      CustomPaint(
        size: const Size.square(31),
        painter: _Mark(InkColors.of(context).fern),
      ),
      if (!compact) ...[
        const SizedBox(width: 8),
        Text('BTW', style: title.copyWith(fontSize: 30, letterSpacing: -1.5)),
      ],
    ],
  );
}

class _Mark extends CustomPainter {
  const _Mark(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 32, size.height / 32);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 2.05;
    final path = Path()
      ..moveTo(3, 9)
      ..lineTo(16, 2)
      ..lineTo(29, 9)
      ..lineTo(29, 23)
      ..lineTo(16, 30)
      ..lineTo(3, 23)
      ..close()
      ..moveTo(3, 9)
      ..lineTo(16, 16)
      ..lineTo(29, 9)
      ..moveTo(16, 16)
      ..lineTo(16, 30)
      ..moveTo(9.5, 5.5)
      ..lineTo(22.5, 12.5)
      ..lineTo(22.5, 18);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_Mark old) => old.color != color;
}

class Section extends StatelessWidget {
  const Section(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 9),
    child: Text(
      context.t(text).toUpperCase(),
      style: TextStyle(
        color: InkColors.of(context).muted,
        letterSpacing: 1.35,
        fontWeight: FontWeight.w700,
        fontSize: 12,
      ),
    ),
  );
}

class PageBody extends StatelessWidget {
  const PageBody(this.heading, this.children, {super.key, this.trailing});
  final String heading;
  final Widget? trailing;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 940),
      child: ListView(
        padding: EdgeInsets.symmetric(
          horizontal: MediaQuery.sizeOf(context).width < 620 ? 16 : 38,
          vertical: 24,
        ),
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(context.t(heading), style: title.copyWith(fontSize: 30)),
              ?trailing,
            ],
          ),
          const SizedBox(height: 12),
          ...children,
          const SizedBox(height: 32),
        ],
      ),
    ),
  );
}

class Note extends StatelessWidget {
  const Note(this.text, {super.key, this.danger = false});
  final String text;
  final bool danger;
  @override
  Widget build(BuildContext context) {
    final c = InkColors.of(context);
    final color = danger ? Theme.of(context).colorScheme.error : c.fern;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: danger ? color.withValues(alpha: .09) : c.mist,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            danger ? Icons.error_outline : Icons.info_outline,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SelectableText(
              context.t(text),
              style: TextStyle(
                color: danger ? color : c.ink,
                height: 1.36,
                fontSize: 15,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class Picker<T> extends StatelessWidget {
  const Picker({
    super.key,
    required this.values,
    required this.selected,
    required this.label,
    required this.onPick,
    this.icon = Icons.swap_vert,
  });
  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onPick;
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    final c = InkColors.of(context);
    return PopupMenuButton<T>(
      tooltip: context.t(label(selected)),
      initialValue: selected,
      onSelected: onPick,
      position: PopupMenuPosition.under,
      itemBuilder: (_) => [
        for (final v in values)
          PopupMenuItem(
            value: v,
            child: Text(
              context.t(label(v)),
              style: TextStyle(
                color: v == selected ? c.fern : c.ink,
                fontWeight: v == selected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: c.muted, size: 17),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                context.t(label(selected)),
                style: TextStyle(fontSize: 15, color: c.muted),
              ),
            ),
            Icon(Icons.keyboard_arrow_down, size: 17, color: c.muted),
          ],
        ),
      ),
    );
  }
}

void message(BuildContext context, String text) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.clearSnackBars();
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 3),
      content: Text(context.t(text)),
    ),
  );
}

Future<bool> confirm(
  BuildContext context,
  String heading,
  String text,
  String action, {
  bool danger = false,
}) async {
  return await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text(context.t(heading), style: title),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Text(context.t(text)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(context.t('Cancel')),
            ),
            FilledButton(
              style: danger
                  ? FilledButton.styleFrom(
                      backgroundColor: Theme.of(ctx).colorScheme.error,
                      foregroundColor: Theme.of(ctx).colorScheme.onError,
                    )
                  : null,
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(context.t(action)),
            ),
          ],
        ),
      ) ??
      false;
}
