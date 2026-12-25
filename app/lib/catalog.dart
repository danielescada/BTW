import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

typedef Json = Map<String, dynamic>;
typedef Loader = Future<Catalog> Function();

String get helperPath => File(
  Platform.resolvedExecutable,
).parent.uri.resolve('lib/btw-catalog').toFilePath();

class Offer {
  const Offer({
    required this.kind,
    required this.package,
    this.origin = '',
    this.version = '',
    this.installed = '',
    this.channel = '',
    this.build = '',
    this.evidence = '',
    this.possible = false,
    this.digest = '',
  });
  factory Offer.read(Json data) => Offer(
    kind: data['kind'],
    package: data['package'],
    origin: data['origin'] ?? '',
    version: data['version'] ?? '',
    installed: data['installed'] ?? '',
    channel: data['channel'] ?? '',
    build: data['build'] ?? '',
    evidence: data['evidence'] ?? '',
    possible: data['possible'] ?? false,
    digest: data['digest'] ?? '',
  );
  final String kind,
      origin,
      package,
      version,
      installed,
      channel,
      build,
      evidence;
  final bool possible;
  final String digest;
  String get label => possible ? 'Possible AUR' : kind;
  String get status => switch (installed) {
    '' => '',
    'Installed' || 'Launcher present' || 'File present' => installed,
    _ => 'Installed $installed',
  };
  String get versionText => version.isNotEmpty
      ? '${kind == 'Flatpak'
            ? 'Catalog release'
            : kind == 'Arch'
            ? 'Repository'
            : 'Version'} $version'
      : kind == 'AUR'
      ? 'Available in the local AUR index'
      : '';
  String get source =>
      [label, if (origin.isNotEmpty && origin != kind) origin].join('  ·  ');
  bool get upstream =>
      kind == 'AppImage' && origin.startsWith('GitHub · ') && digest.isNotEmpty;
  bool get managed =>
      kind == 'AppImage' &&
      (origin == 'BTW' || (upstream && installed.isNotEmpty));
  bool get imageUpdate => managed && upstream && installed != version;
  Json get target => {
    'kind': kind,
    if (digest.isNotEmpty) 'digest': digest,
    'package': package,
    'origin': origin,
    'version': version,
    'installed': installed,
    'channel': channel,
  };
  String get key => [kind, origin, package, channel].join('\u001f');
}

enum CatalogView {
  all('All apps'),
  saved('Saved choices'),
  following('Following'),
  multiple('Multiple sources'),
  installed('Installed'),
  copies('Multiple installs'),
  possible('Possible matches'),
  duplicate('Same name');

  const CatalogView(this.label);
  final String label;
}

enum SortBy {
  choices('Most options'),
  name('Name'),
  installed('Installed first');

  const SortBy(this.label);
  final String label;
}

enum InventoryView {
  all('All packages'),
  installed('Installed'),
  explicit('Explicit'),
  dependencies('Dependencies'),
  foreign('Foreign'),
  orphans('Orphans'),
  arch('Arch'),
  aur('AUR'),
  flatpak('Flatpak'),
  snap('Snap'),
  images('AppImage');

  const InventoryView(this.label);
  final String label;
}

/// In a phrase, a source or build can narrow the initial selection without
/// hiding the other choices. A bare search keeps the exact package logic.
class SearchPhrase {
  SearchPhrase(String query) {
    final input = query
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .toList();
    final keep = <String>[];
    for (final word in input) {
      final size = RegExp(
        r'^size:([<>]=?)(\d+(?:\.\d+)?)([kmgt]?)(i?b)?$',
      ).firstMatch(word);
      if (size != null) {
        final units = ['', 'k', 'm', 'g', 't'];
        limit = double.parse(size[2]!) * (1 << (10 * units.indexOf(size[3]!)));
        comparison = size[1];
      } else if (word.startsWith('source:') &&
          providers.containsKey(word.substring(7))) {
        source = providers[word.substring(7)];
      } else if (word == 'duplicates') {
        duplicates = true;
      } else if (word.startsWith('provides:') && word.length > 9) {
        provides = word.substring(9);
      } else if (word.startsWith('installed:')) {
        installed = true;
        if (word.length > 10) keep.add(word.substring(10));
      } else {
        keep.add(word);
      }
    }
    words = keep;
    if (source == null && words.length > 1) {
      final kinds = words.where(providers.containsKey).toSet();
      if (kinds.length == 1) {
        source = providers[kinds.first];
        words.remove(kinds.first);
      }
    }
  }
  static const providers = {
    'arch': 'Arch',
    'aur': 'AUR',
    'flatpak': 'Flatpak',
    'snap': 'Snap',
    'appimage': 'AppImage',
  };
  static bool structured(String value) =>
      value.contains(' ') || value.contains(':') || value == 'duplicates';
  String? source, provides, comparison;
  bool installed = false, duplicates = false;
  double? limit;
  bool accepts(Package? p) {
    if (provides != null &&
        p?.lower != provides &&
        !(p?.provides.contains(provides) ?? false))
      return false;
    if (limit == null) return true;
    if (p == null || p.size <= 0) return false;
    return switch (comparison) {
      '>' => p.size > limit!,
      '<' => p.size < limit!,
      '>=' => p.size >= limit!,
      _ => p.size <= limit!,
    };
  }

  late final List<String> words;

  List<Offer> choices(Application app) {
    if (duplicates && app.installations.length < 2) return [];
    final needed = words
        .where((t) => !app.descriptionIndex.contains(t) && !app.category(t))
        .toList();
    if (!installed &&
        limit == null &&
        provides == null &&
        source == null &&
        needed.isEmpty)
      return app.offers;
    // All variant-specific words must fit a single offer. An AUR -git
    // package and a stable Flatpak do not imply a Flatpak -git release.
    return [
      for (final o in app.offers)
        if ((source == null || source == o.kind) &&
            (!installed || o.installed.isNotEmpty) &&
            accepts(app.metadata[o]) &&
            (needed.isEmpty || needed.every(app.offerIndex[o]!.contains)))
          o,
    ];
  }

  bool matchesPackage(Package p) {
    if ((installed && p.installed.isEmpty) || !accepts(p)) return false;
    if (source != null &&
        p.kind != source &&
        !(source == 'AUR' && p.aurMatch)) {
      return false;
    }
    for (final word in words) {
      if (!p.lower.contains(word) &&
          !(p.ref?.channel.toLowerCase().contains(word) ?? false)) {
        return false;
      }
    }
    return true;
  }
}

class Application {
  Application({
    required this.id,
    required this.name,
    required this.offers,
    this.summary = '',
    this.summaryPt = '',
    this.icon = '',
    this.homepage = '',
    this.categories = const [],
    this.screenshots = const [],
  });
  factory Application.read(Json data) => Application(
    id: data['id'],
    name: data['name'],
    summary: data['summary'] ?? '',
    summaryPt: data['summary_pt'] ?? '',
    icon: data['icon'] ?? '',
    homepage: data['homepage'] ?? '',
    screenshots: (data['screenshots'] as List? ?? []).cast<String>(),
    categories: (data['categories'] as List? ?? []).cast<String>(),
    offers: (data['offers'] as List).cast<Json>().map(Offer.read).toList(),
  );
  final String id, name, summary, summaryPt, icon, homepage;
  String description(bool pt) =>
      pt && summaryPt.isNotEmpty ? summaryPt : summary;
  final List<Offer> offers;
  final List<String> categories, screenshots;
  final metadata = <Offer, Package>{};
  bool category(String word) => categories.contains(
    const {
          'games': 'game',
          'jogos': 'game',
          'browsers': 'webbrowser',
          'navegador': 'webbrowser',
          'musica': 'music',
          'music': 'audiovideo',
        }[word] ??
        word,
  );
  late final String lower = name.toLowerCase();
  late final String descriptionIndex = '$name $id $summary $summaryPt'
      .toLowerCase();
  late final Map<Offer, String> offerIndex = {
    for (final o in offers)
      o: '${o.package} ${o.origin} ${o.channel} ${o.build}'.toLowerCase(),
  };
  late final String index = [
    name,
    id,
    summary,
    summaryPt,
    for (final o in offers) o.package,
  ].join(' ').toLowerCase();
  late final int count = offers.where((o) => !o.possible).length;
  late final int sources = offers
      .where((o) => !o.possible)
      .map((o) => o.kind)
      .toSet()
      .length;
  late final List<Offer> installations = offers
      .where((o) => o.installed.isNotEmpty && !o.possible)
      .toList(growable: false);
  bool get installed => installations.isNotEmpty;
  late final bool possible = offers.any((o) => o.possible);
  Offer initial(
    String query,
    CatalogView view, [
    List<String> order = const [],
    String? saved,
  ]) {
    if (query.isNotEmpty && query != lower) {
      for (final o in offers) {
        if (o.package.toLowerCase() == query) return o;
      }
    }
    final narrowed = SearchPhrase.structured(query)
        ? SearchPhrase(query).choices(this)
        : offers;
    final eligible = narrowed.isEmpty ? offers : narrowed;
    if (view == CatalogView.possible && possible) {
      final candidate = eligible.where((o) => o.possible).firstOrNull;
      if (candidate != null) return candidate;
    }
    if (saved != null) {
      for (final o in eligible) {
        if (o.key == saved &&
            !o.possible &&
            ((view != CatalogView.installed && view != CatalogView.copies) ||
                o.installed.isNotEmpty)) {
          return o;
        }
      }
    }
    for (final o in eligible) {
      if (o.installed.isNotEmpty && !o.possible) return o;
    }
    for (final kind in order) {
      for (final o in eligible) {
        if (!o.possible && o.kind == kind) return o;
      }
    }
    return eligible.first;
  }

  int rank(String query) {
    if (lower == query || offers.any((o) => o.package.toLowerCase() == query)) {
      return 0;
    }
    if (lower.startsWith(query)) return 1;
    if (lower.contains(query)) return 2;
    return 3;
  }
}

class Package {
  Package(
    this.name,
    this.source, {
    this.version = '',
    this.installed = '',
    this.description = '',
    this.explicit = false,
    this.size = 0,
    this.download = 0,
    this.provides = const [],
    this.desktop = const [],
    this.aurMatch = false,
    this.ref,
  });
  final String name, source, version, installed, description;
  final bool explicit, aurMatch;
  final int size, download;
  final List<String> provides, desktop;
  final Offer? ref;
  late final lower = name.toLowerCase();
  bool matches(Offer o) {
    if (name != o.package) return false;
    return switch (kind) {
      'Arch' => o.kind == kind && o.origin == source,
      'Local' =>
        o.kind == 'Local' ||
            (o.kind == 'AUR' && !o.possible && installed == o.installed),
      'AUR' => o.kind == kind,
      _ => o.key == ref?.key,
    };
  }

  late final String kind =
      ref?.kind ??
      (source.startsWith('AUR ·')
          ? 'AUR'
          : source == 'Local'
          ? 'Local'
          : 'Arch');
  Offer get offer =>
      ref ??
      Offer(
        kind: kind,
        package: name,
        origin: kind == 'AUR' ? 'Name index' : source,
        version: version,
        installed: installed,
      );
}

class Catalog {
  Catalog.fromJson(Json data)
    : warnings = (data['warnings'] as List).cast<String>(),
      inputs = (data['inputs'] as List).cast<String>(),
      tools =
          (data['tools'] as List? ??
                  const [
                    'pacman',
                    'paru',
                    'flatpak',
                    'pkexec',
                    'checkupdates',
                    'gio',
                  ])
              .cast<String>()
              .toSet(),
      apps = (data['apps'] as List)
          .cast<Json>()
          .map(Application.read)
          .where((a) => a.offers.isNotEmpty)
          .toList() {
    final seen = <String>{};
    for (final app in apps) {
      for (final o in app.offers) {
        if (!['Arch', 'AUR', 'Local'].contains(o.kind) && seen.add(o.key)) {
          packages.add(
            Package(
              o.package,
              o.source,
              version: o.version,
              installed: o.installed,
              description: app.summary,
              ref: o,
            ),
          );
        }
      }
    }

    final foreign = <String>{
      for (final Json p in data['packages'])
        if (p['repo'] == 'Local' && p['installed'] != '') p['name'] as String,
    };
    final aurMatches = <String>{
      for (final String name in data['aur'])
        if (foreign.contains(name)) name,
    };
    for (final Json p in data['packages']) {
      final pkg = Package(
        p['name'],
        p['repo'],
        version: p['version'],
        installed: p['installed'],
        description: p['description'],
        size: p['size'] ?? 0,
        download: p['download'] ?? 0,
        desktop: (p['desktop'] as List? ?? const []).cast<String>(),
        provides: (p['provides'] as List? ?? const []).cast<String>(),
        explicit: p['explicit'] ?? false,
        aurMatch: p['repo'] == 'Local' && aurMatches.contains(p['name']),
      );
      packages.add(pkg);
      records["${pkg.source}/${pkg.name}"] = pkg;
      if (pkg.installed.isNotEmpty) native[pkg.name] = pkg;
    }
    for (final String name in data['aur']) {
      // A local installation and a name in an index are one package.
      // Keep real sync repository alternatives separate from AUR builds.
      if (aurMatches.contains(name)) continue;
      packages.add(
        Package(
          name,
          'AUR · name only',
          ref: native[name] == null
              ? null
              : Offer(
                  kind: 'AUR',
                  package: name,
                  origin: 'Name index',
                  installed: native[name]!.installed,
                ),
        ),
      );
    }
    packages.sort((a, b) => a.lower.compareTo(b.lower));
    original = List.unmodifiable(apps);
    for (final a in apps) {
      for (final o in a.offers) {
        owners[o] = a.id;
      }
    }
    regroup({});
  }

  late final List<Application> original;
  final owners = <Offer, String>{};
  final records = <String, Package>{};
  String linkKey(Offer o) => jsonEncode([owners[o], o.key]);

  void regroup(Map<String, String> links) {
    final base = {for (final a in original) a.id: a};
    final groups = <String, List<Offer>>{};
    final names = <String, int>{};
    for (final a in original) {
      for (final o in a.offers) {
        final key = links.isEmpty ? '' : linkKey(o);
        final to = links[key];
        // A catalog refresh can give the destination its own matching
        // offer. Keep the original visible so the link stays reversible.
        final id = to == ''
            ? 'separate:$key'
            : to != null &&
                  base.containsKey(to) &&
                  !base[to]!.offers.any((item) => item.key == o.key) &&
                  !(groups[to]?.any((item) => item.key == o.key) ?? false)
            ? to
            : a.id;
        final group = groups.putIfAbsent(id, () => []);
        if (!group.any((item) => item.key == o.key)) group.add(o);
      }
    }
    apps.clear();
    byPackage.clear();
    for (final e in groups.entries) {
      final b = base[e.key];
      final a = Application(
        id: e.key,
        name: b?.name ?? e.value.first.package,
        icon: b?.icon ?? '',
        summary: b?.summary ?? '',
        summaryPt: b?.summaryPt ?? '',
        homepage: b?.homepage ?? '',
        screenshots: b?.screenshots ?? [],
        categories: b?.categories ?? [],
        offers: e.value,
      );
      apps.add(a);
      names.update(a.lower, (n) => n + 1, ifAbsent: () => 1);
      for (final o in a.offers) {
        final list = byPackage.putIfAbsent(o.package, () => []);
        if (list.lastOrNull != a) list.add(a);
        final p = o.kind == 'Arch'
            ? records['${o.origin}/${o.package}']
            : o.installed.isNotEmpty && ['Local', 'AUR'].contains(o.kind)
            ? native[o.package]
            : null;
        if (p != null) a.metadata[o] = p;
      }
    }
    duplicates = names.keys.where((n) => names[n]! > 1).toSet();
    apps.sort((a, b) {
      final count = b.count.compareTo(a.count);
      if (count != 0) return count;
      if (a.installed != b.installed) return a.installed ? -1 : 1;
      return a.lower.compareTo(b.lower);
    });
  }

  final List<String> warnings, inputs;
  final Set<String> tools;
  final List<Application> apps;
  final packages = <Package>[];
  final byPackage = <String, List<Application>>{};
  final native = <String, Package>{};
  late Set<String> duplicates;

  List<Application> matches(Package p) => [
    for (final app in byPackage[p.name] ?? const <Application>[])
      if (app.offers.any(p.matches)) app,
  ];

  List<Application> results(
    CatalogView view,
    String query, {
    SortBy sort = SortBy.choices,
    Map<String, String> saved = const {},
    Set<String> following = const {},
  }) {
    final phrase = SearchPhrase.structured(query) ? SearchPhrase(query) : null;
    final rankQuery = phrase?.words.join(' ') ?? query;
    final list = apps
        .where(
          (a) => switch (view) {
            CatalogView.all => true,
            CatalogView.following => following.contains(a.id),
            CatalogView.saved => saved.containsKey(a.id),
            CatalogView.multiple => a.sources > 1,
            CatalogView.installed => a.installed,
            CatalogView.copies => a.installations.length > 1,
            CatalogView.possible => a.possible,
            CatalogView.duplicate => duplicates.contains(a.lower),
          },
        )
        .where(
          (a) =>
              query.isEmpty ||
              (phrase == null
                  ? a.index.contains(query) || a.category(query)
                  : phrase.choices(a).isNotEmpty),
        )
        .toList();
    if (query.isNotEmpty ||
        view == CatalogView.duplicate ||
        sort != SortBy.choices) {
      list.sort((a, b) {
        final rank = rankQuery.isEmpty
            ? 0
            : a.rank(rankQuery).compareTo(b.rank(rankQuery));
        if (rank != 0) return rank;
        if (sort == SortBy.installed && a.installed != b.installed) {
          return a.installed ? -1 : 1;
        }
        return a.lower.compareTo(b.lower);
      });
    }
    return list;
  }

  List<Package> raw(
    String query, {
    InventoryView view = InventoryView.all,
    Set<String> orphans = const {},
  }) {
    if (query.isEmpty && view == InventoryView.all) return packages;
    final phrase = SearchPhrase.structured(query) ? SearchPhrase(query) : null;
    final needle = phrase?.words.join(' ') ?? query;
    final exact = <Package>[], prefix = <Package>[], other = <Package>[];
    for (final p in packages) {
      final include = switch (view) {
        InventoryView.all => true,
        InventoryView.installed => p.installed.isNotEmpty,
        InventoryView.explicit => p.explicit,
        InventoryView.dependencies =>
          p.installed.isNotEmpty &&
              !p.explicit &&
              (p.kind == 'Local' || p.kind == 'Arch'),
        InventoryView.foreign => p.kind == 'Local',
        InventoryView.orphans =>
          orphans.contains(p.name) && p.installed.isNotEmpty,
        InventoryView.aur => p.aurMatch || p.kind == 'AUR',
        _ => p.kind == view.label,
      };
      if (!include) continue;
      if (phrase?.duplicates == true &&
          !matches(p).any((a) => a.installations.length > 1))
        continue;
      if (query.isEmpty) {
        other.add(p);
      } else {
        final name = p.lower;
        if (phrase != null && !phrase.matchesPackage(p)) continue;
        final index = name.indexOf(needle);
        if (index < 0 && phrase == null) continue;
        if (index != 0) {
          other.add(p);
        } else if (name.length == needle.length) {
          exact.add(p);
        } else {
          prefix.add(p);
        }
      }
    }
    if (exact.isEmpty && prefix.isEmpty) return other;
    return [...exact, ...prefix, ...other];
  }

  List<Application> includeSnaps(List<Application> local, List<Json> found) {
    final results = List<Application>.of(local);
    final ids = {for (final a in apps) a.id: a};
    for (final row in found) {
      final id = row['id'] as String;
      final matched = ids[id];
      final offer = Offer(
        kind: 'Snap',
        package: row['name'],
        origin: 'Snap Store',
        version: row['version'],
        channel: 'stable',
        evidence: 'Snap Store · ${row["publisher"]} · ${row["notes"]}',
      );
      if (matched?.offers.any(
            (o) => o.kind == 'Snap' && o.package == offer.package,
          ) ??
          false) {
        continue;
      }
      final app = Application(
        id: id,
        name: matched?.name ?? row['name'],
        offers: [...?matched?.offers, offer],
        icon: matched?.icon ?? '',
        summary: matched?.summary ?? row['summary'],
        summaryPt: matched?.summaryPt ?? '',
        screenshots: matched?.screenshots ?? [],
        homepage: matched?.homepage ?? '',
      );
      final i = results.indexWhere((a) => a.id == id);
      if (i < 0) {
        results.add(app);
      } else {
        results[i] = app;
      }
    }
    return results;
  }

  static Future<Catalog> load() => Isolate.run(() {
    final result = Process.runSync(
      helperPath,
      const [],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    if (result.exitCode != 0) {
      throw Exception(
        'Catalog reader exited with ${result.exitCode}. ${result.stderr}',
      );
    }
    return Catalog.fromJson(jsonDecode(result.stdout));
  });
}
