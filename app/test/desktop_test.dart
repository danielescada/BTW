import 'package:btw/catalog.dart';
import 'package:btw/desktop.dart';
import 'package:btw/main.dart';
import 'package:btw/manager.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'catalog_test.dart' show sample;
import 'switch_test.dart' show FakeBackend;

Future<void> shortcut(WidgetTester t, LogicalKeyboardKey key) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await t.sendKeyEvent(key);
  await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await t.pumpAndSettle();
}

class LookupBackend extends Backend {
  @override
  Future<dynamic> read(String method, [Object body = const {}]) async {
    if (method == 'archive')
      return {'package': 'local-test', 'version': '1', 'digest': 'a' * 64};
    expect(method, 'owns');
    expect(body, {'path': '/usr/bin/game'});
    return ['game'];
  }
}

void main() {
  testWidgets('package-only searches allow leaving and resuming the browser', (
    t,
  ) async {
    final m = Manager(backend: LookupBackend())..language = 'en';
    await t.pumpWidget(Btw(manager: m, loader: () async => sample()));
    await t.pumpAndSettle();
    for (final phrase in ['provides:engine', 'owns:/usr/bin/game']) {
      await t.enterText(find.byType(TextField), phrase);
      await t.pump(const Duration(milliseconds: 100));
      expect(find.text('Cleanup'), findsOneWidget);
      await shortcut(t, LogicalKeyboardKey.keyK);
      await t.sendKeyEvent(LogicalKeyboardKey.f5);
      await t.pumpAndSettle();
      expect(find.text('Your queue is empty.'), findsOneWidget);
      await shortcut(t, LogicalKeyboardKey.digit2);
      await t.pump(const Duration(milliseconds: 350));
      await t.pumpAndSettle();
      expect(find.byTooltip('Package details'), findsOneWidget);
      await shortcut(t, LogicalKeyboardKey.digit1);
      expect(find.text('Game'), findsOneWidget);
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
    }
  });
  testWidgets('a dropped package needs confirmation and only adds a draft', (
    t,
  ) async {
    final m = Manager(backend: LookupBackend())..language = 'en';
    await t.pumpWidget(Btw(manager: m, loader: () async => sample()));
    await t.pumpAndSettle();
    for (final button in ['Cancel', 'Add to queue']) {
      final interaction = inspectDrop(
        t.element(find.byType(TextField)),
        m,
        '/tmp/local-test.pkg.tar.zst',
      );
      await t.pumpAndSettle();
      expect(m.pending, isEmpty);
      expect(find.textContaining('SHA-256'), findsOneWidget);
      await t.tap(find.text(button));
      await t.pumpAndSettle();
      await interaction;
    }
    expect(m.pending.values.single.package, 'local-test');
    expect(m.steps, isEmpty);
  });
  test('open only installed copies with fixed executable and arguments', () {
    final c = sample();
    expect(
      launchOptions(
        c,
        const Offer(
          kind: 'Flatpak',
          origin: 'flathub · user',
          package: 'org.game',
          installed: '1',
          channel: 'stable',
        ),
      ).single,
      ['/usr/bin/flatpak', 'run', '--user', '--branch=stable', 'org.game'],
    );
    for (final o in [
      const Offer(
        kind: 'Flatpak',
        origin: 'flathub · user',
        package: '--command=sh',
        installed: '1',
        channel: 'stable',
      ),
      const Offer(
        kind: 'AppImage',
        origin: '/tmp',
        package: 'unmanaged.AppImage',
        installed: 'File present',
      ),
      const Offer(kind: 'Snap', package: 'game'),
    ]) {
      expect(launchOptions(c, o), isEmpty);
    }
    expect(website('file:///tmp/a'), isNull);
    expect(shellArgument("a b'c"), r"'a b'\''c'");
  });
  for (final lang in ['pt', 'en']) {
    for (final look in [Look.light, Look.dark, Look.oled]) {
      testWidgets(
        '$lang ${look.name} browsing and review at desktop and compact sizes',
        (t) async {
          t.view
            ..physicalSize = const Size(1180, 804)
            ..devicePixelRatio = 1;
          addTearDown(t.view.reset);
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          final m = Manager(backend: FakeBackend(0))
            ..look = look
            ..language = lang;
          final c = sample();
          await t.pumpWidget(Btw(manager: m, loader: () async => c));
          await t.pumpAndSettle();
          final pt = lang == 'pt';
          expect(find.text(pt ? 'Aplicativos' : 'Apps'), findsOneWidget);
          await t.tap(find.text('Game').first);
          await t.pumpAndSettle();
          expect(
            find.text(pt ? 'Gerenciar cópias' : 'Manage copies'),
            findsOneWidget,
          );
          await t.tap(find.text(pt ? 'Por que agrupar?' : 'Why grouped?'));
          await t.pumpAndSettle();
          expect(
            find.byTooltip(pt ? 'Editar agrupamento' : 'Edit grouping'),
            findsWidgets,
          );
          await t.tap(find.text(pt ? 'Fechar' : 'Close'));
          await t.pumpAndSettle();
          t.view.physicalSize = const Size(580, 820);
          t.platformDispatcher.textScaleFactorTestValue = 1.35;
          await t.pumpAndSettle();
          await shortcut(t, LogicalKeyboardKey.digit2);
          expect(find.text(pt ? 'Limpeza' : 'Cleanup'), findsOneWidget);
          await shortcut(t, LogicalKeyboardKey.digit3);
          expect(
            find.text(pt ? 'Buscar atualizações' : 'Check for updates'),
            findsOneWidget,
          );
          await shortcut(t, LogicalKeyboardKey.digit4);
          await shortcut(t, LogicalKeyboardKey.comma);
          expect(find.text(pt ? 'Idioma' : 'Language'), findsOneWidget);
          m.toggle(
            Job.forOffer(c.packages.firstWhere((p) => p.name == 'other').offer),
          );
          await shortcut(t, LogicalKeyboardKey.keyK);
          await m.review();
          await t.pumpAndSettle();
          expect(
            find.text(pt ? 'Revisar alterações' : 'Review changes'),
            findsOneWidget,
          );
          expect(
            find.byTooltip(pt ? 'Copiar comando' : 'Copy command'),
            findsOneWidget,
          );
          expect(t.takeException(), isNull);
        },
      );
    }
  }
  testWidgets(
    'jump to the end of 150,000 packages without building the entire list',
    (t) async {
      final c = Catalog.fromJson({
        'apps': [],
        'packages': [],
        'aur': List.generate(
          150000,
          (i) => 'pkg-${i.toString().padLeft(6, '0')}',
        ),
        'inputs': [],
        'warnings': [],
      });
      await t.pumpWidget(
        Btw(manager: Manager()..language = 'en', loader: () async => c),
      );
      await t.pumpAndSettle();
      await shortcut(t, LogicalKeyboardKey.digit2);
      final state = t.state<ScrollableState>(
        find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      state.position.jumpTo(state.position.maxScrollExtent);
      await t.pumpAndSettle();
      expect(find.text('pkg-149999'), findsOneWidget);
      expect(find.byTooltip('Package details').evaluate().length, lessThan(60));
      expect(t.takeException(), isNull);
    },
  );
}
