import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:xterm/xterm.dart' show Terminal;
import 'catalog.dart';

enum Look {
  system('System'),
  light('Light'),
  dark('Dark'),
  oled('OLED');

  const Look(this.label);
  final String label;
}

class ProviderFailure implements Exception {
  ProviderFailure(this.reason);
  final String reason;
  @override
  String toString() => reason;
}

class Backend {
  const Backend();
  String get executable => helperPath;
  @protected
  Future<Process> start(String action) => Process.start(executable, [action]);

  Future<dynamic> read(String method, [Object body = const {}]) async {
    final p = await start(method);
    final out = p.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    final err = p.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    p.stdin.writeln(jsonEncode(body));
    await p.stdin.close();
    final code = await p.exitCode;
    final error = (await err).trim();
    final text = await out;
    if (code != 0) {
      throw ProviderFailure(error.isEmpty ? '$method returned $code.' : error);
    }
    return jsonDecode(text);
  }

  Future<int> run(Plan step, Terminal console) async {
    final proc = await start('apply');
    bool active = true;
    void send(Json value) {
      if (active) proc.stdin.writeln(jsonEncode(value));
    }

    unawaited(proc.stdin.done.catchError((Object _) {}));
    send({
      'jobs': step.jobs.map((j) => j.data).toList(),
      'token': step.token,
      'size': [console.viewWidth, console.viewHeight],
    });
    console.onResize = (w, h, _, _) => send({
      'resize': [w, h],
    });
    console.onOutput = (text) => send({'input': text});
    final out = proc.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .forEach(console.write);
    final err = proc.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .forEach((s) => console.write(s.replaceAll('\n', '\r\n')));
    try {
      final code = await proc.exitCode;
      await Future.wait([out, err]);
      return code;
    } finally {
      active = false;
      console.onResize = null;
      console.onOutput = null;
      try {
        await proc.stdin.close();
      } on IOException {
        /* provider exited */
      }
    }
  }
}

/// UI state only. The provider receives a normal install without a removal.
class SourceChange {
  SourceChange(this.appId, this.old, this.target);
  final String appId;
  final Offer old, target;
  static String family(Offer o) => switch (o.kind) {
    'Arch' || 'AUR' || 'Local' => 'native',
    'Flatpak' => 'flatpak:${o.origin.split(' · ').last}',
    _ => o.kind,
  };
  static bool canSwitch(Offer old, Offer target) =>
      old.installed.isNotEmpty &&
      target.installed.isEmpty &&
      !old.possible &&
      !target.possible &&
      (old.kind != 'AppImage' || old.managed) &&
      (target.kind != 'AppImage' || target.upstream) &&
      target.kind != 'Local' &&
      family(old) != family(target);
  String get description =>
      '${old.source} (${old.package}) → ${target.source} (${target.package})';
  Job get install => Job(Job.forOffer(target).data, switching: this);
  Job? verifiedRemoval(Catalog catalog) {
    if (!canSwitch(old, target)) return null;
    final app = catalog.apps.where((a) => a.id == appId).firstOrNull;
    if (app == null || !app.installations.any((o) => o.key == target.key))
      return null;
    final previous = app.installations
        .where((o) => o.key == old.key && o.installed == old.installed)
        .firstOrNull;
    return previous == null ? null : Job.forOffer(previous);
  }
}

class Job {
  Job(this.data, {this.switching});
  final SourceChange? switching;
  Json get draft => {
    'job': data,
    if (switching case final SourceChange s)
      'switch': {
        'app': s.appId,
        'old': s.old.target,
        'target': s.target.target,
      },
  };
  static Job? restore(dynamic raw) {
    if (raw is! Json || raw['job'] is! Json) return null;
    final data = raw['job'] as Json;
    if (!data.values.every((v) => v is String && v.length <= 8192) ||
        ![...Manager.providers, 'Local'].contains(data['kind']) ||
        !const [
          'install',
          'remove',
          'upgrade',
          'import',
          'trash',
          'replace',
          'clean',
        ].contains(data['action']))
      return null;
    if (raw['switch'] == null) return Job(data);
    try {
      final s = raw['switch'] as Json;
      final change = SourceChange(
        s['app'],
        Offer.read(s['old']),
        Offer.read(s['target']),
      );
      if (!SourceChange.canSwitch(change.old, change.target) ||
          !mapEquals(change.install.data, data))
        return null;
      return change.install;
    } catch (_) {
      return null;
    }
  }

  factory Job.forOffer(Offer o, [String? op]) => Job({
    ...o.target,
    'action':
        op ??
        (o.managed
            ? 'trash'
            : o.upstream
            ? 'import'
            : o.installed.isEmpty
            ? 'install'
            : 'remove'),
  });
  factory Job.cleanup(String kind, String origin) =>
      Job({'kind': kind, 'action': 'clean', 'origin': origin});
  factory Job.upgrade(String kind, [String origin = '']) =>
      Job({'kind': kind, 'action': 'upgrade', 'origin': origin});
  final Json data;
  String get action => data['action'];
  String get package => data['package'] ?? '';
  String get kind => data['kind'];
  String get origin => data['origin'] ?? '';
  String get channel => data['channel'] ?? '';
  String get title => action == 'clean'
      ? switch (kind) {
          'Local' => 'All orphan packages',
          'Flatpak' => 'Unused Flatpak refs · $origin',
          _ => '$kind cache · Keep $origin versions',
        }
      : action == 'upgrade'
      ? switch (kind) {
          'Arch' => 'Full system upgrade',
          'AUR' => 'All AUR upgrades',
          'Flatpak' => 'Flatpak · $origin',
          'Snap' => 'Refresh all Snaps',
          _ => kind,
        }
      : package;
  String get verb => switch (action) {
    'clean' => 'Clean',
    'install' => 'Install',
    'upgrade' => 'Update',
    'remove' => 'Remove',
    'trash' => 'Move to Trash',
    'replace' => 'Replace',
    'import' => 'Import',
    _ => 'Unknown',
  };
  String get hint => [
    kind,
    if (origin.isNotEmpty && origin != kind) origin,
    if (channel.isNotEmpty) channel,
    if ((data['installed'] ?? '') != '')
      data['installed']
    else if ((data['version'] ?? '') != '')
      data['version'],
  ].join('  ·  ');
  String get id {
    if (action == 'clean')
      return kind == 'Flatpak' ? 'clean:$kind:$origin' : 'clean:$kind';
    if (action == 'upgrade') return 'update:$kind:$origin';
    if (['Arch', 'AUR', 'Local'].contains(kind)) return 'native:$package';
    if (kind == 'Flatpak') {
      return 'flat:${origin.split(" · ").last}:$package:$channel';
    }
    return '$kind:$package';
  }

  bool get removal =>
      action == 'clean' || action == 'remove' || action == 'trash';
  bool same(Job other) {
    if (id != other.id || action != other.action) return false;
    if (action == 'remove' && id.startsWith('native:')) {
      return data['installed'] == other.data['installed'];
    }
    return origin == other.origin &&
        channel == other.channel &&
        (data["digest"] ?? "") == (other.data["digest"] ?? "") &&
        kind == other.kind;
  }
}

String shellArgument(String s) => RegExp(r'^[a-zA-Z0-9_./@=:+-]+$').hasMatch(s)
    ? s
    : "'${s.replaceAll("'", "'\\''")}'";

class Plan {
  Plan(Json json)
    : jobs = (json['jobs'] as List).cast<Json>().map(Job.new).toList(),
      command = json['program'] == ''
          ? ''
          : [
              json['program'],
              ...json['args'],
            ].cast<String>().map(shellArgument).join(' '),
      changes = (json['changes'] as List).cast<String>(),
      notice = json['notice'],
      bytes = json['bytes'],
      token = json['token'];
  final List<Job> jobs;
  final String command, notice, token;
  final List<String> changes;
  final int bytes;
  String get label => jobs.length == 1
      ? '${jobs.first.verb} · ${jobs.first.title}'
      : '${jobs.first.verb} ${jobs.length} packages';
}

class Storage {
  Storage({required this.config, required this.state});
  factory Storage.user() {
    String dir(String variable, String fallback) {
      final path = Platform.environment[variable] ?? '';
      return path.startsWith('/')
          ? path
          : '${Platform.environment["HOME"]}/$fallback';
    }

    return Storage(
      config: File('${dir("XDG_CONFIG_HOME", ".config")}/btw/settings.json'),
      state: File('${dir("XDG_STATE_HOME", ".local/state")}/btw/activity.json'),
    );
  }
  final File config, state;
  static const _limit = 4 * 1024 * 1024;
  final _damaged = <String>{};
  Json read(File file) {
    if (!file.existsSync()) return {};
    if (file.lengthSync() > _limit) {
      throw const FileSystemException('Saved data exceeds the size limit.');
    }
    try {
      final value = jsonDecode(file.readAsStringSync());
      if (value is! Json) {
        throw const FormatException('Expected a JSON object.');
      }
      return value;
    } on FormatException {
      _damaged.add(file.path);
      rethrow;
    }
  }

  void write(File target, Json data) {
    target.parent.createSync(recursive: true);
    final name = '${target.path}.$pid.${DateTime.now().microsecondsSinceEpoch}';
    if (target.existsSync() && target.lengthSync() > _limit) {
      throw const FileSystemException(
        'Existing file exceeds the size limit. Kept the original.',
      );
    }
    final bytes = utf8.encode(jsonEncode(data));
    if (bytes.length > _limit) {
      throw const FileSystemException('Too much data to save.');
    }
    final pending = File('$name.new');
    pending.createSync(exclusive: true);
    try {
      pending.writeAsBytesSync(bytes, flush: true);
      if (_damaged.contains(target.path) && target.existsSync()) {
        target.copySync('$name.invalid');
      }
      pending.renameSync(target.path);
      _damaged.remove(target.path);
    } finally {
      if (pending.existsSync()) pending.deleteSync();
    }
  }
}

enum Stage { editing, planning, review, running, finished }

class Manager extends ChangeNotifier {
  Manager({this.backend = const Backend(), this.storage}) {
    if (storage != null) load();
  }
  final Backend backend;
  final Storage? storage;
  static const providers = ['Arch', 'Flatpak', 'AUR', 'AppImage', 'Snap'];
  Look look = Look.system;
  String language = 'system';
  final following = <String>{};
  bool packagesShown = true, summariesShown = true;
  SortBy sort = SortBy.choices;
  List<String> order = List.of(providers);
  final reviewedRecipes = <String, String>{};
  final links = <String, String>{};
  final saved = <String, String>{};
  List<Json> history = [];
  final pending = <String, Job>{};
  bool restored = false, interrupted = false;
  List<Plan> steps = [];
  final installedChanges = <SourceChange>[];
  final previousCopies = <SourceChange, Job>{};

  void verifySwitches(Catalog fresh) {
    if (installedChanges.isEmpty) return;
    previousCopies.clear();
    for (final change in installedChanges) {
      final old = change.verifiedRemoval(fresh);
      if (old != null && !pending.containsKey(old.id)) {
        saved[change.appId] = change.target.key;
        previousCopies[change] = old;
      }
    }
    installedChanges.clear();
    save();
  }

  Stage stage = Stage.editing;
  bool get busy => stage == Stage.running || stage == Stage.planning;
  bool get running => stage == Stage.running;
  String? problem, settingsError, historyError;
  String? get storageError => settingsError ?? historyError;
  int index = 0;
  bool stopAfterCurrent = false;
  Terminal? terminal;
  final updates = <String, List<String>>{};
  final checkErrors = <String, String>{};
  final checking = <String>{};
  DateTime? checkedAt;
  bool _alive = true;

  @override
  void dispose() {
    _alive = false;
    super.dispose();
  }

  void changed() {
    if (_alive) notifyListeners();
  }

  void load() {
    try {
      final c = storage!.read(storage!.config);
      if (['en', 'pt'].contains(c['language'])) language = c['language'];
      if (c['following'] case final List ids)
        following.addAll(ids.whereType<String>());
      look =
          Look.values.where((v) => v.name == c['look']).firstOrNull ??
          Look.system;
      sort =
          SortBy.values.where((v) => v.name == c['sort']).firstOrNull ??
          SortBy.choices;
      packagesShown = c['packages'] != false;
      summariesShown = c['summaries'] != false;
      final prefs = (c['order'] is List ? c['order'] as List : const [])
          .whereType<String>()
          .where(providers.contains);
      order = {...prefs, ...providers}.toList();
      if (c['reviewed'] case final Json items) {
        for (final e in items.entries) {
          if (e.value is String) reviewedRecipes[e.key] = e.value;
        }
      }
      if (c['links'] case final Json items) {
        for (final e in items.entries) {
          if (e.value is String) links[e.key] = e.value;
        }
      }
      if (c['saved'] case final Map<String, dynamic> items) {
        for (final entry in items.entries) {
          final key = entry.value;
          if (key is String && key.split('\u001f').length == 4) {
            saved[entry.key] = key;
          }
        }
      }
    } catch (e) {
      settingsError = 'Could not read saved settings. $e';
    }
    try {
      final activity = storage!.read(storage!.state);
      if (activity['queue'] case final List jobs) {
        for (final raw in jobs.take(256)) {
          final job = Job.restore(raw);
          if (job != null) pending[job.id] = job;
        }
        restored = pending.isNotEmpty;
        interrupted = restored && activity['processing'] == true;
      }
      history = (activity['history'] as List? ?? [])
          .whereType<Json>()
          .where(
            (v) =>
                v['label'] is String &&
                v['time'] is String &&
                (v['items'] == null || v['items'] is List) &&
                v['result'] is String,
          )
          .take(100)
          .toList();
    } catch (e) {
      historyError = 'Could not read saved activity. $e';
    }
  }

  void save({bool activity = false}) {
    final files = storage;
    if (files != null) {
      try {
        if (activity) {
          files.write(files.state, {
            'history': history,
            'queue': pending.values.map((j) => j.draft).toList(),
            'processing': running || interrupted,
          });
        } else {
          files.write(files.config, {
            'look': look.name,
            'language': language,
            'following': following.toList(),
            'sort': sort.name,
            'order': order,
            'saved': saved,
            'links': links,
            'reviewed': reviewedRecipes,
            'packages': packagesShown,
            'summaries': summariesShown,
          });
        }
        if (activity) {
          historyError = null;
        } else {
          settingsError = null;
        }
      } catch (e) {
        if (activity) {
          historyError = 'Could not save the queue and history. $e';
        } else {
          settingsError = 'Settings apply for this session only. $e';
        }
      }
    }
    changed();
  }

  bool remember(String app, Offer offer) {
    if (offer.possible) return false;
    final add = saved[app] != offer.key;
    if (add) {
      saved[app] = offer.key;
    } else {
      saved.remove(app);
    }
    save();
    return add;
  }

  void record(Plan step, String outcome) {
    history.insert(0, {
      'time': DateTime.now().toUtc().toIso8601String(),
      'label': step.label,
      'result': outcome,
      'items': [for (final j in step.jobs) '${j.title} · ${j.hint}'],
    });
    if (history.length > 100) history.removeLast();
    save(activity: true);
  }

  void resetReview() {
    if (busy) return;
    stage = Stage.editing;
    installedChanges.clear();
    previousCopies.clear();
    problem = null;
    steps = [];
    terminal = null;
    index = 0;
    changed();
  }

  void clearQueue() {
    if (busy) return;
    pending.clear();
    restored = false;
    interrupted = false;
    resetReview();
    save(activity: true);
  }

  int enqueueInstalls(Iterable<Job> jobs) {
    if (busy) return 0;
    int count = 0;
    for (final j in jobs) {
      if (pending.length >= 256) break;
      if (!['install', 'import'].contains(j.action) ||
          pending.containsKey(j.id))
        continue;
      pending[j.id] = j;
      count++;
    }
    if (count > 0) {
      resetReview();
      save(activity: true);
    }
    return count;
  }

  bool has(Job job) => pending[job.id]?.same(job) ?? false;
  bool toggle(Job job) {
    if (busy) return false;
    if (has(job)) {
      pending.remove(job.id);
    } else {
      if (pending.length >= 256 && !pending.containsKey(job.id)) return false;
      pending[job.id] = job;
    }
    resetReview();
    if (pending.isEmpty) {
      restored = false;
      interrupted = false;
    }
    save(activity: true);
    return has(job);
  }

  Future<void> review() async {
    if (busy || pending.isEmpty) return;
    stage = Stage.planning;
    problem = null;
    steps = [];
    changed();
    try {
      for (final job in pending.values) {
        final change = job.switching;
        if (change != null &&
            (pending.containsKey(Job.forOffer(change.old).id) ||
                pending.values.any(
                  (j) => j.action == 'clean' && j.kind == 'Local',
                ))) {
          throw ProviderFailure(
            'Keep ${change.old.package} installed while switching sources. Remove conflicting changes from the queue.',
          );
        }
      }
      final data = await backend.read(
        'review',
        pending.values.map((j) => j.data).toList(),
      );
      steps = (data as List).cast<Json>().map(Plan.new).toList();
      if (steps.isEmpty) {
        throw ProviderFailure('The provider returned no steps.');
      }
      restored = false;
      interrupted = false;
      stage = Stage.review;
    } catch (e) {
      problem = e.toString();
      stage = Stage.editing;
    }
    changed();
  }

  Future<void> apply() async {
    if (stage != Stage.review || steps.isEmpty) return;
    stage = Stage.running;
    save(activity: true);
    stopAfterCurrent = false;
    problem = null;
    final console = Terminal(maxLines: 3500);
    terminal = console;
    index = 0;
    changed();
    try {
      for (final (i, step) in steps.indexed) {
        index = i;
        changed();
        console.write(
          '\r\n\x1b[1;36m${step.label.replaceAll(RegExp(r"[\x00-\x1f]"), " ")}\x1b[0m\r\n',
        );
        if (step.command.isNotEmpty) console.write('${step.command}\r\n');
        final code = await backend.run(step, console);
        if (code != 0) {
          problem =
              'Stopped at ${step.label}. The provider exited with code $code. Check the output before retrying.';
          record(step, 'Stopped · $code');
          break;
        }
        for (final job in step.jobs) {
          final change = pending.remove(job.id)?.switching;
          if (change != null) installedChanges.add(change);
          updates.remove(job.id);
        }
        record(step, 'Completed');
        if (stopAfterCurrent && i + 1 < steps.length) {
          problem =
              'Stopped after the current step. Remaining changes are still queued.';
          break;
        }
      }
    } catch (e) {
      problem = e.toString();
      record(steps[index], 'Interrupted');
    } finally {
      console.write(problem == null ? '\r\nDone.\r\n' : '\r\nStopped.\r\n');
      stage = Stage.finished;
      save(activity: true);
    }
  }

  List<Job> sources(Catalog cat) => [
    if (cat.tools.contains('pacman')) Job.upgrade('Arch'),
    if (cat.tools.contains('paru')) Job.upgrade('AUR'),
    if (cat.tools.contains('flatpak')) ...[
      Job.upgrade('Flatpak', 'system'),
      Job.upgrade('Flatpak', 'user'),
    ],
    if (cat.tools.contains('snap')) Job.upgrade('Snap'),
  ];

  Future<void> check(Catalog catalog) async {
    if (checking.isNotEmpty || busy) return;
    final jobs = sources(catalog);
    checking.addAll(jobs.map((j) => j.id));
    checkErrors.clear();
    changed();
    await Future.wait(
      jobs.map((job) async {
        try {
          final data = await backend.read('updates', job.data);
          updates[job.id] = (data as List).cast<String>();
        } catch (e) {
          checkErrors[job.id] = e.toString();
          updates.remove(job.id);
        } finally {
          checking.remove(job.id);
          changed();
        }
      }),
    );
    checkedAt = DateTime.now();
    changed();
  }
}
