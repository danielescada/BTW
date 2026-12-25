import 'dart:ui' show AppExitResponse;
import 'dart:async';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'actions.dart';
import 'appearance.dart';
import 'catalog.dart';
import 'details.dart';
import 'desktop.dart';
import 'manager.dart';
import 'maintenance.dart';
import 'preferences.dart';
import 'queue.dart';

void main() => runApp(Btw(manager: Manager(storage: Storage.user())));

enum PageKind {
  apps('Apps'),
  packages('Packages'),
  updates('Updates'),
  history('History'),
  queue('Queue'),
  settings('Settings');

  const PageKind(this.label);
  final String label;
}

class Btw extends StatefulWidget {
  const Btw({super.key, this.loader = Catalog.load, this.manager});
  final Loader loader;
  final Manager? manager;
  @override
  State<Btw> createState() => _BtwState();
}

class _BtwState extends State<Btw> {
  late final manager = widget.manager ?? Manager();
  late final listener = AppLifecycleListener(
    onExitRequested: () async =>
        manager.running ? AppExitResponse.cancel : AppExitResponse.exit,
  );
  @override
  void initState() {
    super.initState();
    AppIcon.configureCache();
    listener;
    manager.addListener(repaint);
  }

  @override
  void dispose() {
    listener.dispose();
    manager.removeListener(repaint);
    manager.dispose();
    super.dispose();
  }

  void repaint() {
    if (mounted) setState(() {});
  }

  ThemeData theme(InkColors c) {
    final b = c == InkColors.light ? Brightness.light : Brightness.dark;
    final scheme = ColorScheme.fromSeed(seedColor: c.fern, brightness: b)
        .copyWith(
          surface: c.paper,
          onSurface: c.ink,
          primary: c.fern,
          onSurfaceVariant: c.muted,
          onPrimary: c.paper,
          surfaceContainer: c.mist,
          surfaceContainerLow: c.mist,
          surfaceContainerHigh: c.mist,
          surfaceContainerHighest: c.tint,
          outline: c.muted,
          outlineVariant: c.line,
          primaryContainer: c.tint,
          onPrimaryContainer: c.fern,
          secondaryContainer: c.tint,
          onSecondaryContainer: c.fern,
          surfaceTint: Colors.transparent,
        );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(9),
    );
    return ThemeData(
      colorScheme: scheme,
      brightness: b,
      scaffoldBackgroundColor: c.paper,
      fontFamily: 'Source Sans 3',
      fontFamilyFallback: const ['Noto Sans', 'sans-serif'],
      splashFactory: NoSplash.splashFactory,
      dividerColor: c.line,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      iconTheme: IconThemeData(color: c.muted),
      dividerTheme: DividerThemeData(color: c.line, thickness: 1),
      dialogTheme: DialogThemeData(
        backgroundColor: c.paper,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: c.line),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: c.paper,
        shape: shape.copyWith(side: BorderSide(color: c.line)),
        elevation: 3,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.fern,
          foregroundColor: c.paper,
          shape: shape,
          minimumSize: const Size(24, 40),
          textStyle: const TextStyle(
            fontFamily: 'Source Sans 3',
            fontWeight: FontWeight.w600,
            fontSize: 15,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: shape,
          minimumSize: const Size(24, 38),
          side: BorderSide(color: c.line),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(shape: shape, foregroundColor: c.fern),
      ),
    );
  }

  late final light = theme(InkColors.light);
  late final dark = theme(InkColors.dark);
  late final oled = theme(InkColors.oled);
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'BTW',
    locale: manager.language == 'system' ? null : Locale(manager.language),
    supportedLocales: const [Locale('en'), Locale('pt', 'BR')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    debugShowCheckedModeBanner: false,
    theme: light,
    darkTheme: manager.look == Look.oled ? oled : dark,
    themeMode: switch (manager.look) {
      Look.system => ThemeMode.system,
      Look.light => ThemeMode.light,
      _ => ThemeMode.dark,
    },
    themeAnimationDuration: Duration.zero,
    home: Browser(loader: widget.loader, manager: manager),
  );
}

class Browser extends StatefulWidget {
  const Browser({super.key, required this.loader, required this.manager});
  final Loader loader;
  final Manager manager;
  @override
  State<Browser> createState() => _BrowserState();
}

class _BrowserState extends State<Browser> {
  Manager get manager => widget.manager;
  final search = TextEditingController();
  final focus = FocusNode();
  final paneFocus = FocusNode(debugLabel: 'BTW navigation');
  final appScroll = ScrollController(keepScrollOffset: false);
  final packageScroll = ScrollController(keepScrollOffset: false);
  final detailsKey = GlobalKey();
  Timer? delay;
  Catalog? catalog;
  String? error;
  bool loading = false, looking = false;
  PageKind page = PageKind.apps, previous = PageKind.apps;
  PageKind? suspended;
  double suspendedOffset = 0;
  bool get packages => page == PageKind.packages;
  bool get browsing => page == PageKind.apps || packages;
  CatalogView view = CatalogView.all;
  InventoryView inventoryView = InventoryView.all;
  Set<String> orphans = {};
  String query = '';
  List<Application> shown = [];
  List<Package> raw = [];
  Application? open;
  final choices = <String, Offer>{};
  static const channel = MethodChannel("dev.btw.Catalog/files");
  bool acceptingDrop = false;

  @override
  void initState() {
    super.initState();
    channel.setMethodCallHandler((call) async {
      if (!mounted ||
          acceptingDrop ||
          manager.busy ||
          catalog == null ||
          ModalRoute.of(context)?.isCurrent != true ||
          call.method != 'drop' ||
          call.arguments is! String)
        return;
      acceptingDrop = true;
      try {
        await inspectDrop(context, manager, call.arguments);
      } finally {
        acceptingDrop = false;
      }
    });
    reload();
  }

  @override
  void dispose() {
    channel.setMethodCallHandler(null);
    delay?.cancel();
    search.dispose();
    focus.dispose();
    paneFocus.dispose();
    appScroll.dispose();
    packageScroll.dispose();
    super.dispose();
  }

  Future<void> reload() async {
    if (loading || manager.busy) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final data = await widget.loader();
      if (!mounted) return;
      if (manager.links.isNotEmpty) data.regroup(manager.links);
      catalog = data;
      manager.verifySwitches(data);
      choices.clear();
      if (inventoryView == InventoryView.orphans) {
        inventoryView = InventoryView.all;
        orphans = {};
      }
      if (manager.stage == Stage.review) manager.resetReview();
      update();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  int request = 0;
  Future<void> lookup(String path, int ticket) async {
    try {
      final hits = (await manager.backend.read('owns', {'path': path}) as List)
          .cast<String>();
      if (!mounted || ticket != request || search.text.trim() != 'owns:$path')
        return;
      setState(() {
        raw = [
          for (final h in hits)
            if (catalog!.native[h] case final Package p) p,
        ];
        looking = false;
      });
    } catch (e) {
      if (mounted && ticket == request) {
        setState(() => looking = false);
        message(context, e.toString());
      }
    }
  }

  bool packageQuery(String text) =>
      text.startsWith('owns:/') || text.startsWith('provides:');

  void update() {
    delay?.cancel();
    suspended = null;
    if (!mounted || catalog == null) return;
    final ticket = ++request;
    final text = search.text.trim();
    if (page == PageKind.apps && packageQuery(text)) {
      page = PageKind.packages;
      inventoryView = InventoryView.all;
    }
    final scroll = packages ? packageScroll : appScroll;
    if (scroll.hasClients && scroll.offset != 0) scroll.jumpTo(0);
    setState(() {
      final next = search.text.trim().toLowerCase();
      if (query != next) choices.clear();
      query = next;
      open = null;
      looking = false;
      if (packages && text.startsWith('owns:/')) {
        raw = [];
        looking = true;
        delay = Timer(
          const Duration(milliseconds: 250),
          () => lookup(text.substring(5), ticket),
        );
      } else if (packages) {
        raw = catalog!.raw(query, view: inventoryView, orphans: orphans);
      } else {
        shown = catalog!.results(
          view,
          query,
          sort: manager.sort,
          saved: manager.saved,
          following: manager.following,
        );
        raw = [];
      }
    });
  }

  void navigate(PageKind destination) {
    if (manager.busy || catalog == null) return;
    if (page == destination) return;
    if (destination == PageKind.settings || destination == PageKind.queue) {
      if (page != PageKind.settings && page != PageKind.queue) previous = page;
    }
    if (page == PageKind.queue && manager.stage == Stage.review) {
      manager.resetReview();
    }
    if (destination == PageKind.apps && packageQuery(search.text.trim())) {
      search.clear();
    }
    final returning =
        destination == suspended &&
        !search.text.trim().startsWith('owns:/') &&
        search.text.trim().toLowerCase() == query;
    if (browsing) {
      final controller = packages ? packageScroll : appScroll;
      suspendedOffset = controller.hasClients ? controller.offset : 0;
      suspended = page;
    }
    paneFocus.requestFocus();
    delay?.cancel();
    setState(() {
      looking = false;
      page = destination;
    });
    if (!browsing) return;
    if (!returning) {
      update();
      return;
    }
    // A trip to the queue, settings or history should leave a deep browse
    // intact. A changed search, reload or different catalog tab starts fresh.
    suspended = null;
    if (page == PageKind.apps && view == CatalogView.saved) {
      shown = catalog!.results(
        view,
        query,
        sort: manager.sort,
        saved: manager.saved,
        following: manager.following,
      );
      if (!shown.contains(open)) open = null;
    }
    final controller = packages ? packageScroll : appScroll;
    final offset = suspendedOffset;
    if (offset <= 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || page != destination || !controller.hasClients) return;
      controller.jumpTo(offset.clamp(0, controller.position.maxScrollExtent));
    });
  }

  void close() {
    if (manager.busy) return;
    if (!browsing) {
      navigate(
        page == PageKind.settings || page == PageKind.queue
            ? previous
            : PageKind.apps,
      );
    } else if (open != null) {
      setState(() => open = null);
    } else if (search.text.isNotEmpty) {
      search.clear();
      update();
    } else {
      paneFocus.requestFocus();
    }
  }

  Offer chosen(Application a) =>
      choices[a.id] ??
      a.initial(query, view, manager.order, manager.saved[a.id]);

  void bookmark() {
    final app = open;
    if (app == null) return;
    final selected = chosen(app);
    final added = manager.remember(app.id, selected);
    if (!added && view == CatalogView.saved) {
      setState(() {
        shown.remove(app);
        open = null;
      });
    }
    message(
      context,
      added
          ? context.pt
                ? '${selected.package} salvo para ${app.name}.'
                : 'Saved ${selected.package} as your choice for ${app.name}.'
          : context.pt
          ? 'Escolha de ${app.name} removida.'
          : 'Removed the saved choice for ${app.name}.',
    );
  }

  void show(Application a) {
    final selecting = a != open;
    setState(() {
      open = selecting ? a : null;
    });
    if (!selecting) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = detailsKey.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 175),
          curve: Curves.easeOut,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  Future<void> selectInventory(InventoryView value) async {
    if (value == InventoryView.orphans) {
      try {
        final rows = await manager.backend.read('orphans');
        if (!mounted || !packages) return;
        orphans = (rows as List).cast<String>().toSet();
      } catch (e) {
        if (mounted) message(context, e.toString());
        return;
      }
    }
    inventoryView = value;
    update();
  }

  String get snapSearch {
    final phrase = SearchPhrase(query);
    if (phrase.source != null && phrase.source != 'Snap') return '';
    return phrase.words.join(' ');
  }

  Future<void> findSnaps() async {
    final term = query;
    setState(() => looking = true);
    try {
      final result = await manager.backend.read('snap-find', {
        'query': snapSearch,
      });
      if (!mounted || !looking || query != term || page != PageKind.apps) {
        return;
      }
      setState(() {
        shown = catalog!.includeSnaps(shown, (result as List).cast<Json>());
        open = null;
      });
      message(
        context,
        context.pt
            ? 'Snap Store · ${result.length} resultados verificados.'
            : '${counted(result.length, "Snap Store result")} checked.',
      );
    } catch (e) {
      if (mounted) message(context, e.toString());
    } finally {
      if (mounted) setState(() => looking = false);
    }
  }

  void report() {
    final data = catalog!;
    final c = InkColors.of(context);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(context.t('Local catalog'), style: title),
        content: SizedBox(
          width: 470,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.pt
                    ? '${quantity(data.apps.length)} aplicativos · ${quantity(data.results(CatalogView.multiple, '').length)} com várias fontes'
                    : '${counted(data.apps.length, "app")} · ${quantity(data.results(CatalogView.multiple, '').length)} with multiple sources',
                style: TextStyle(color: c.fern, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              Text(
                context.t(
                  'Reload rescans local metadata. Use Settings for online catalogs and Updates to check for new versions.',
                ),
              ),
              const SizedBox(height: 14),
              for (final row in data.inputs)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(row),
                ),
              const SizedBox(height: 14),
              Text(
                context.t(
                  'Grouping uses AppStream IDs, explicit aliases, or a unique name paired with a matching project URL or desktop ID. A name alone is only a possible match. Installed package names do not establish their original source.',
                ),
              ),
              for (final warning in data.warnings) Note(warning, danger: true),
              if (manager.storageError != null)
                Note(manager.storageError!, danger: true),
            ],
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

  Widget field(InkColors c) => TextField(
    controller: search,
    focusNode: focus,
    enabled: catalog != null && !manager.busy,
    onChanged: (_) {
      delay?.cancel();
      delay = Timer(Duration(milliseconds: packages ? 55 : 35), update);
    },
    onSubmitted: (_) {
      paneFocus.requestFocus();
      update();
      if (packages && raw.isNotEmpty && query.isNotEmpty) {
        packagePressed(raw.first, catalog!.matches(raw.first));
      } else if (!packages && shown.isNotEmpty) {
        show(shown.first);
      }
    },
    style: const TextStyle(fontSize: 16),
    decoration: InputDecoration(
      prefixIcon: const Tooltip(
        message:
            'source:aur  ·  installed:games  ·  duplicates\nsize:>1GB  ·  owns:/usr/bin/git  ·  provides:java-runtime',
        child: Icon(Icons.search, size: 20),
      ),
      suffixIcon: ValueListenableBuilder(
        valueListenable: search,
        builder: (_, value, _) => value.text.isEmpty
            ? const SizedBox.shrink()
            : IconButton(
                tooltip: context.t('Clear search'),
                onPressed: () {
                  search.clear();
                  update();
                  focus.requestFocus();
                },
                icon: const Icon(Icons.close, size: 17),
              ),
      ),
      hintText: packages
          ? context.t('Search package names')
          : context.t('Search apps or packages'),
      hintStyle: TextStyle(color: c.muted, fontSize: 15),
      fillColor: c.mist,
      filled: true,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(vertical: 11),
      constraints: const BoxConstraints(maxWidth: 480, maxHeight: 42),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: c.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: c.fern),
      ),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
    ),
  );
  Widget header(InkColors c, double w) {
    final compact = w < 795;
    final items = manager.pending.length;
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (catalog != null && w > 540)
          IconButton(
            tooltip: context.t('Import AppImage'),
            onPressed: manager.busy ? null : () => pickImage(context, manager),
            icon: const Icon(Icons.add_box_outlined, size: 20),
          ),
        IconButton(
          tooltip: context.t('Reload local catalog'),
          onPressed: loading || manager.busy ? null : reload,
          icon: const Icon(Icons.refresh, size: 21),
        ),
        if (catalog != null) ...[
          IconButton(
            tooltip: context.t('Settings'),
            onPressed: manager.busy
                ? null
                : () => page == PageKind.settings
                      ? close()
                      : navigate(PageKind.settings),
            icon: Icon(
              Icons.tune,
              size: 21,
              color: page == PageKind.settings ? c.fern : null,
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Choice(
              items == 0 ? 'Queue' : 'Queue · $items',
              page == PageKind.queue || items > 0,
              () => page == PageKind.queue ? close() : navigate(PageKind.queue),
              icon: Icons.layers_outlined,
            ),
          ),
        ],
      ],
    );
    final logo = Semantics(
      label: 'BTW home',
      button: true,
      child: InkWell(
        onTap: manager.busy
            ? null
            : () {
                search.clear();
                view = CatalogView.all;
                inventoryView = InventoryView.all;
                suspended = null;
                choices.clear();
                if (page != PageKind.apps) {
                  navigate(PageKind.apps);
                } else {
                  update();
                }
              },
        borderRadius: BorderRadius.circular(8),
        child: Brand(compact: w < 435),
      ),
    );
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 14 : 26,
        vertical: compact ? 9 : 14,
      ),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              if (compact)
                logo
              else
                Expanded(
                  flex: 3,
                  child: Align(alignment: Alignment.centerLeft, child: logo),
                ),
              if (!compact && browsing) Expanded(flex: 4, child: field(c)),
              Expanded(
                flex: 3,
                child: Align(alignment: Alignment.centerRight, child: actions),
              ),
            ],
          ),
          if (compact && browsing) ...[const SizedBox(height: 9), field(c)],
        ],
      ),
    );
  }

  Widget navigation(InkColors c, double width) {
    final tabs = Wrap(
      spacing: width < 600 ? 0 : 3,
      runSpacing: 4,
      children: [
        for (final item in [
          PageKind.apps,
          PageKind.packages,
          PageKind.updates,
          PageKind.history,
        ])
          Choice(
            item.label,
            page == item,
            () => navigate(item),
            icon: width > 985
                ? switch (item) {
                    PageKind.apps => Icons.apps,
                    PageKind.packages => Icons.inventory_2_outlined,
                    PageKind.updates => Icons.system_update_alt,
                    _ => Icons.history,
                  }
                : null,
          ),
      ],
    );
    final filters = Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (packages)
          TextButton.icon(
            icon: const Icon(Icons.cleaning_services_outlined, size: 16),
            label: Text(context.t('Cleanup')),
            onPressed: manager.busy
                ? null
                : () => showCleanup(context, manager, catalog!),
          ),
        if (packages)
          Picker(
            values: InventoryView.values,
            selected: inventoryView,
            label: (v) => v.label,
            onPick: selectInventory,
            icon: Icons.filter_alt_outlined,
          ),
        if (page == PageKind.apps) ...[
          Picker(
            values: CatalogView.values,
            selected: view,
            label: (v) => v.label,
            onPick: (v) {
              view = v;
              choices.clear();
              update();
            },
            icon: Icons.filter_alt_outlined,
          ),
          Picker(
            values: SortBy.values,
            selected: manager.sort,
            label: (v) => v.label,
            onPick: (v) {
              manager.sort = v;
              manager.save();
              update();
            },
          ),
          if (catalog!.tools.contains('snap') &&
              snapSearch.length >= 2 &&
              view == CatalogView.all)
            TextButton(
              onPressed: looking ? null : findSnaps,
              child: Text(
                looking
                    ? context.t('Checking…')
                    : context.t('Search Snap Store'),
              ),
            ),
        ],
      ],
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        width < 640 ? 9 : 18,
        10,
        width < 640 ? 8 : 18,
        6,
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 4,
        children: [tabs, if (browsing) filters],
      ),
    );
  }

  Widget grid(InkColors c, double width) {
    final columns = ((width - 24) / 207).floor().clamp(1, 8);
    final scale = MediaQuery.textScalerOf(context);
    final height =
        (120 +
                scale.scale(23) +
                (manager.packagesShown ? scale.scale(22) : 0) +
                (manager.summariesShown ? scale.scale(43) : 0))
            .ceilToDouble();
    final rows = (shown.length / columns).ceil();
    final selected = open == null ? -1 : shown.indexOf(open!);
    final split = selected < 0 ? rows : selected ~/ columns + 1;
    Widget section(int start, int count) => SliverFixedExtentList.builder(
      itemExtent: height,
      itemCount: count,
      addAutomaticKeepAlives: false,
      itemBuilder: (context, i) {
        final first = (start + i) * columns;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (int j = first; j < first + columns; j++)
                if (j < shown.length)
                  Expanded(
                    child: _AppTile(
                      key: ValueKey(shown[j].id),
                      app: shown[j],
                      offer: chosen(shown[j]),
                      manager: manager,
                      active: shown[j] == open,
                      catalog: catalog!,
                      refresh: () {
                        if (view == CatalogView.following) update();
                      },
                      onTap: () => show(shown[j]),
                    ),
                  )
                else
                  const Spacer(),
            ],
          ),
        );
      },
    );
    // Keep both sides of the one flexible picker fixed-extent. Large scrollbar
    // jumps never construct all of the intervening app rows.
    return CustomScrollView(
      controller: appScroll,
      key: const ValueKey('apps'),
      slivers: [
        section(0, split),
        if (selected >= 0) ...[
          SliverToBoxAdapter(
            child: Details(
              key: detailsKey,
              app: open!,
              manager: manager,
              catalog: catalog!,
              selected: chosen(open!),
              bookmark: bookmark,
              regroup: () {
                choices.clear();
                catalog!.regroup(manager.links);
                update();
              },
              position: 12 + (width - 24) * (selected % columns + .5) / columns,
              choose: (o) => setState(() => choices[open!.id] = o),
              close: close,
            ),
          ),
          if (rows > split) section(split, rows - split),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 18)),
      ],
    );
  }

  void inspect(Package p) =>
      inspectOffer(context, manager, catalog!, p.offer, summary: p.description);
  void packagePressed(Package p, List<Application> matches) {
    if (matches.isEmpty) {
      inspect(p);
      return;
    }
    view = CatalogView.all;
    search.text = p.name;
    navigate(PageKind.apps);
    if (matches.length == 1) {
      final a = matches.first;
      choices[a.id] = a.offers.firstWhere(p.matches);
      show(a);
    }
  }

  Widget inventory(InkColors c) {
    // A variable-height list would build every skipped row on a large jump.
    final line = MediaQuery.textScalerOf(context).scale(14) * 1.35;
    final rowHeight = (line * 3 + 22).ceilToDouble();
    return ListView.builder(
      controller: packageScroll,
      key: const ValueKey('packages'),
      itemExtent: rowHeight,
      addAutomaticKeepAlives: false,
      itemCount: raw.length,
      itemBuilder: (context, i) {
        final p = raw[i];
        final matches = catalog!.matches(p);
        final data = [
          p.aurMatch
              ? context.t('Local · AUR name match')
              : context.originLabel(context.t(p.source)),
          if (p.ref?.channel.isNotEmpty == true) p.ref!.channel,
          if (p.version.isNotEmpty) p.version,
          if (p.offer.status.isNotEmpty) p.offer.status,
          if (p.size > 0) bytes(p.size),
          p.description,
        ].where((s) => s.isNotEmpty).join('   ·   ');
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 3,
          ),
          leading: Icon(
            symbol(p.kind),
            size: 20,
            color: p.installed.isNotEmpty ? c.fern : c.muted,
          ),
          title: Text(
            p.name,
            style: mono.copyWith(fontSize: 14),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            data,
            style: TextStyle(fontSize: 14, height: 1.35, color: c.muted),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: IconButton(
            tooltip: context.t('Package details'),
            onPressed: () => inspect(p),
            icon: Icon(
              manager.has(Job.forOffer(p.offer))
                  ? Icons.layers
                  : Icons.info_outline,
              size: 19,
              color: c.fern,
            ),
          ),
          onTap: () => packagePressed(p, matches),
        );
      },
    );
  }

  Widget body(InkColors c, double width) {
    final data = catalog;
    if (data == null) {
      return Center(
        child: Text(
          loading
              ? context.t('Reading the local catalog…')
              : context.t('Could not load the catalog. Try reloading.'),
        ),
      );
    }
    switch (page) {
      case PageKind.queue:
        return QueuePage(
          manager: manager,
          back: close,
          browse: () => navigate(PageKind.apps),
          reload: reload,
        );
      case PageKind.settings:
        return Preferences(manager, data, refresh: reload, back: close);
      case PageKind.updates:
        return UpdatesPage(manager, data, reload);
      case PageKind.history:
        return ActivityPage(manager);
      case PageKind.apps:
      case PageKind.packages:
        break;
    }
    if (packages && looking)
      return const Center(child: CircularProgressIndicator());
    if (packages ? raw.isEmpty : shown.isEmpty) {
      return Center(
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              !packages && view == CatalogView.saved && query.isEmpty
                  ? context.t(
                      'Use the bookmark in an app to save a source and build.',
                    )
                  : context.pt
                  ? (packages
                        ? 'Nenhum pacote encontrado.'
                        : 'Nenhum app encontrado.')
                  : 'No matching ${packages ? "packages" : "apps"}.',
            ),
            if (!packages && view != CatalogView.all)
              TextButton(
                onPressed: () {
                  view = CatalogView.all;
                  update();
                },
                child: Text(context.t('Show all apps')),
              ),
            if (!packages && view != CatalogView.copies)
              TextButton(
                onPressed: () {
                  inventoryView = InventoryView.all;
                  navigate(PageKind.packages);
                },
                child: Text(context.t('Search packages')),
              ),
          ],
        ),
      );
    }
    return packages ? inventory(c) : grid(c, width);
  }

  Widget footer(InkColors c, double width) {
    final count = packages ? raw.length : shown.length;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 3),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Row(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width * 0.34),
            child: Text(
              context.pt
                  ? '${quantity(count).replaceAll(',', '.')} ${packages ? 'pacote' : 'app'}${count == 1 ? '' : 's'}'
                  : counted(count, packages ? "package" : "app"),
              style: TextStyle(color: c.muted, fontSize: 14),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (width > 590) ...[
            const SizedBox(width: 20),
            Icon(Icons.circle, size: 7, color: c.fern),
            const SizedBox(width: 6),
            Text(
              context.t('Installed'),
              style: TextStyle(color: c.muted, fontSize: 14),
            ),
          ],
          const SizedBox(width: 12),
          if (width < 541)
            IconButton(
              tooltip: context.t('Import AppImage'),
              icon: const Icon(Icons.add_box_outlined, size: 19),
              onPressed: () => pickImage(context, manager),
            ),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: report,
                icon: Icon(
                  catalog!.warnings.isEmpty
                      ? Icons.info_outline
                      : Icons.warning_amber,
                  size: 17,
                ),
                label: Text(
                  context.t('Local catalog'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = InkColors.of(context);
    final width = MediaQuery.sizeOf(context).width;
    if (manager.running) {
      return Scaffold(body: SafeArea(child: body(c, width)));
    }
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
          if (!browsing) navigate(PageKind.apps);
          focus.requestFocus();
          search.selection = TextSelection(
            baseOffset: 0,
            extentOffset: search.text.length,
          );
        },
        const SingleActivator(LogicalKeyboardKey.escape): close,
        const SingleActivator(LogicalKeyboardKey.f5): reload,
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
            navigate(PageKind.queue),
        const SingleActivator(LogicalKeyboardKey.comma, control: true): () =>
            navigate(PageKind.settings),
        const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true): close,
        const SingleActivator(LogicalKeyboardKey.digit1, control: true): () =>
            navigate(PageKind.apps),
        const SingleActivator(LogicalKeyboardKey.digit2, control: true): () =>
            navigate(PageKind.packages),
        const SingleActivator(LogicalKeyboardKey.digit3, control: true): () =>
            navigate(PageKind.updates),
        const SingleActivator(LogicalKeyboardKey.digit4, control: true): () =>
            navigate(PageKind.history),
      },
      child: Focus(
        focusNode: paneFocus,
        autofocus: true,
        child: Scaffold(
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header(c, width),
              if (loading) LinearProgressIndicator(minHeight: 2, color: c.fern),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    error!,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (catalog != null && !manager.busy) navigation(c, width),
              if (page == PageKind.apps &&
                  catalog != null &&
                  (view == CatalogView.possible ||
                      view == CatalogView.duplicate))
                Padding(
                  padding: const EdgeInsets.fromLTRB(29, 4, 20, 5),
                  child: Text(
                    view == CatalogView.possible
                        ? context.t(
                            'These AUR names resemble an Arch package. Choose an app to check the match.',
                          )
                        : context.t(
                            'Apps with the same display name stay separate unless their identities match.',
                          ),
                    style: TextStyle(fontSize: 14, color: c.muted),
                  ),
                ),
              Expanded(child: body(c, width)),
              if (catalog != null && browsing) footer(c, width),
            ],
          ),
        ),
      ),
    );
  }
}

class _AppTile extends StatefulWidget {
  const _AppTile({
    super.key,
    required this.app,
    required this.manager,
    required this.offer,
    required this.active,
    required this.onTap,
    required this.catalog,
    required this.refresh,
  });
  final Application app;
  final Manager manager;
  final Offer offer;
  final bool active;
  final VoidCallback onTap, refresh;
  final Catalog catalog;
  @override
  State<_AppTile> createState() => _AppTileState();
}

class _AppTileState extends State<_AppTile> {
  bool hover = false;
  // Expand on the first click without waiting for the double-click timeout.
  final sinceTap = Stopwatch();
  Offset? previous;
  bool opening = false;
  @override
  Widget build(BuildContext context) {
    final a = widget.app, c = InkColors.of(context), m = widget.manager;
    final selected = widget.active;
    final pkg = widget.offer.package;
    final queued = a.offers.any(
      (o) => m.pending.containsKey(Job.forOffer(o).id),
    );
    void menu(Offset p) =>
        appMenu(context, p, m, widget.catalog, a, widget.offer, widget.refresh);
    void keyboardMenu() {
      final box = context.findRenderObject() as RenderBox;
      menu(box.localToGlobal(box.size.center(Offset.zero)));
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f10, shift: true):
            keyboardMenu,
        const SingleActivator(LogicalKeyboardKey.contextMenu): keyboardMenu,
        if (a.installed)
          const SingleActivator(LogicalKeyboardKey.enter, control: true): () =>
              launchApp(context, widget.catalog, a, widget.offer),
      },
      child: GestureDetector(
        onTertiaryTapUp: (_) => openPage(context, a.homepage),
        child: Semantics(
          selected: selected,
          button: true,
          label: [
            a.name,
            widget.offer.package,
            if (a.installed) context.t('Installed'),
            if (queued) context.t('Queued'),
          ].join(', '),
          onTap: widget.onTap,
          excludeSemantics: true,
          child: InkWell(
            onTapUp: (tap) {
              opening =
                  a.installed &&
                  previous != null &&
                  (previous! - tap.globalPosition).distance < 12 &&
                  sinceTap.elapsedMilliseconds < 300;
              previous = opening ? null : tap.globalPosition;
              sinceTap
                ..reset()
                ..start();
            },
            onTap: () {
              if (opening) {
                opening = false;
                launchApp(context, widget.catalog, a, widget.offer);
              } else {
                widget.onTap();
              }
            },
            onSecondaryTapDown: (e) => menu(e.globalPosition),
            onHover: (v) => setState(() => hover = v),
            hoverColor: Colors.transparent,
            focusColor: c.tint,
            highlightColor: Colors.transparent,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9),
              child: Column(
                children: [
                  const SizedBox(height: 24),
                  AnimatedScale(
                    scale: hover ? 1.07 : 1,
                    duration: const Duration(milliseconds: 140),
                    curve: Curves.easeOut,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        AppIcon(a.icon, size: 62),
                        if (a.installed)
                          Positioned(
                            bottom: 2,
                            right: -8,
                            child: Tooltip(
                              message: a.installations.length > 1
                                  ? '${a.installations.length} installed copies'
                                  : 'Installed',
                              child: Semantics(
                                label: 'Installed',
                                child: Container(
                                  width: 11,
                                  height: 11,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: c.fern,
                                    border: Border.all(
                                      color: c.paper,
                                      width: 2,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (queued)
                          Positioned(
                            top: -1,
                            right: -14,
                            child: Tooltip(
                              message: context.t('Queued'),
                              child: Icon(
                                Icons.layers,
                                size: 17,
                                color: c.fern,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 11),
                  Tooltip(
                    message: a.name,
                    child: Text(
                      a.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        height: 1.25,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: selected || hover ? c.fern : c.ink,
                        decoration: selected ? TextDecoration.underline : null,
                        decorationColor: c.fern,
                      ),
                    ),
                  ),
                  if (m.packagesShown) ...[
                    const SizedBox(height: 4),
                    Tooltip(
                      message: pkg,
                      child: Text(
                        pkg,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: mono.copyWith(
                          color: selected ? c.fern : c.muted,
                        ),
                      ),
                    ),
                  ],
                  if (m.summariesShown) ...[
                    const SizedBox(height: 7),
                    Text(
                      widget.offer.possible
                          ? context.t('Possible AUR match')
                          : a.description(context.pt),
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.24,
                        color: c.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
