import 'package:material_ui/material_ui.dart';
import 'appearance.dart';

/// Summarize common declarations. Preserve raw metadata for overrides,
/// individual bus rules, escaped keys and future Flatpak features.
class Access {
  const Access(this.label, this.text, {this.broad = false});
  final String label;
  final String text;
  final bool broad;
}

List<Access> describeAccess(String source) {
  final sections = <String, Map<String, String>>{};
  String section = '';
  for (final raw in source.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    if (line.startsWith('[') && line.endsWith(']')) {
      section = line.substring(1, line.length - 1);
      continue;
    }
    final at = line.indexOf('=');
    if (at <= 0) continue;
    (sections[section] ??= {})[line.substring(0, at).trim()] = line
        .substring(at + 1)
        .trim();
  }
  final context = sections['Context'] ?? {};
  List<String> values(String key) {
    final raw = context[key] ?? '';
    // Do not split escaped path separators into invented permission entries.
    if (raw.contains('\\')) return [];
    return raw.split(';').where((v) => v.isNotEmpty).toList();
  }

  final accesses = <Access>[];
  final shared = values('shared');
  if (shared.contains('network')) {
    accesses.add(const Access('Network', 'Can connect to the network'));
  }
  if (shared.contains('ipc')) {
    accesses.add(const Access('IPC', 'Shares the host IPC namespace'));
  }
  final devices = values('devices');
  if (devices.contains('all')) {
    accesses.add(const Access('Devices', 'Requests all devices', broad: true));
  } else if (devices.isNotEmpty) {
    accesses.add(
      Access(
        'Devices',
        devices
            .map((d) => d == 'dri' ? 'Graphics acceleration' : d)
            .join(' · '),
      ),
    );
  }
  final sockets = values('sockets');
  const common = {
    'x11': 'X11',
    'fallback-x11': 'X11 fallback',
    'wayland': 'Wayland',
    'cups': 'Printing',
    'pcsc': 'Smart cards',
    'ssh-auth': 'SSH agent',
    'gpg-agent': 'GPG agent',
    'pulseaudio': 'Audio playback and input',
  };
  final services = <String>[];
  for (final socket in sockets) {
    if (socket == 'system-bus' || socket == 'session-bus') {
      accesses.add(
        Access(
          'D-Bus',
          'Unfiltered access to the ${socket.split('-').first} bus',
          broad: true,
        ),
      );
    } else if (socket != 'x11' || !sockets.contains('fallback-x11')) {
      services.add(common[socket] ?? socket);
    }
  }
  if (services.isNotEmpty) {
    accesses.add(Access('Services', services.join(' · ')));
  }
  const places = {
    'home': 'Home folder',
    'host': 'Host files',
    'host-os': 'Operating system files',
    'host-etc': 'System configuration',
    'xdg-download': 'Downloads',
    'xdg-documents': 'Documents',
    'xdg-desktop': 'Desktop',
    'xdg-music': 'Music',
    'xdg-pictures': 'Pictures',
    'xdg-videos': 'Videos',
  };
  for (final value in values('filesystems')) {
    if (value.startsWith('!') || value.endsWith(':reset')) {
      accesses.add(Access('File rule', value));
      continue;
    }
    final parts = value.split(':');
    if (parts.length > 2 || parts.first.isEmpty) {
      accesses.add(Access('File rule', value));
      continue;
    }
    final path = parts.first;
    final mode = parts.length == 1 ? 'rw' : parts.last;
    final description = switch (mode) {
      'ro' => 'Read only',
      'rw' => 'Read and write',
      'create' => 'Read, write and create',
      _ => mode,
    };
    accesses.add(
      Access(
        places[path] ?? path,
        description,
        broad: const ['host', 'home'].contains(path),
      ),
    );
  }
  for (final scope in ['Session', 'System']) {
    final policies = sections['$scope Bus Policy'];
    if (policies == null) continue;
    final names = policies.entries
        .where((e) => e.value == 'talk')
        .map((e) => e.key);
    if (names.isNotEmpty) accesses.add(Access('$scope bus', names.join(', ')));
  }
  return accesses;
}

class PermissionSummary extends StatelessWidget {
  const PermissionSummary(this.metadata, {super.key});
  final String metadata;

  @override
  Widget build(BuildContext context) {
    final c = InkColors.of(context);
    final access = describeAccess(metadata);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Section('Sandbox permissions'),
        if (access.isEmpty)
          Text(
            context.t(
              'No common permissions recognized. Check the full metadata.',
            ),
          )
        else ...[
          for (final item in access.take(16))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 2,
                    child: Text(
                      context.t(item.label),
                      style: TextStyle(color: c.muted),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 3,
                    child: Text(
                      context.t(item.text),
                      style: TextStyle(
                        fontWeight: item.broad
                            ? FontWeight.w700
                            : FontWeight.normal,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (access.length > 16)
            Text('See full metadata for ${access.length - 16} more entries.'),
          const SizedBox(height: 6),
          Text(
            context.t(
              'These are declared permissions. Overrides and portal grants may change actual access.',
            ),
            style: TextStyle(fontSize: 14, color: c.muted),
          ),
        ],
        if (metadata.isNotEmpty)
          ExpansionTile(
            title: Text(context.t('Full Flatpak metadata')),
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: SelectableText(metadata, style: mono),
              ),
            ],
          ),
      ],
    );
  }
}
