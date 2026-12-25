import 'package:btw/catalog.dart';
import 'package:btw/manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'catalog_test.dart' show sample;

class FakeBackend extends Backend {
  FakeBackend(this.code);
  final int code;
  final calls = <List>[];
  @override
  Future<dynamic> read(String method, [Object body = const {}]) async {
    expect(method, 'review');
    calls.add(body as List);
    return [
      {
        'jobs': body,
        'program': 'preview',
        'args': [],
        'changes': <String>[],
        'notice': '',
        'bytes': 0,
        'token': 'once',
      },
    ];
  }

  @override
  Future<int> run(Plan step, Object console) async => code;
}

void main() {
  final old = sample().apps.first.installations.first;
  const target = Offer(
    kind: 'Flatpak',
    origin: 'flathub · user',
    package: 'org.game',
  );
  final change = SourceChange('org.game', old, target);
  test('switching only installs, then verifies both exact copies', () async {
    final backend = FakeBackend(0);
    final m = Manager(backend: backend)..toggle(change.install);
    await m.review();
    expect(backend.calls.single.single['action'], 'install');
    await m.apply();
    expect(m.pending, isEmpty);
    expect(m.previousCopies, isEmpty);
    m.verifySwitches(sample());
    expect(m.previousCopies.values.single.removal, isTrue);
    expect(m.saved['org.game'], target.key);
    expect(m.pending, isEmpty);
  });
  test(
    'failed installs and manual removals never turn into a switch',
    () async {
      final backend = FakeBackend(1);
      final m = Manager(backend: backend)..toggle(change.install);
      m.toggle(Job.forOffer(old));
      await m.review();
      expect(m.problem, isNotNull);
      expect(backend.calls, isEmpty);
      m.toggle(Job.forOffer(old));
      await m.review();
      await m.apply();
      m.verifySwitches(sample());
      expect(m.previousCopies, isEmpty);
      expect(m.saved, isEmpty);
    },
  );
  test('do not offer to replace different scopes or unknown copies', () {
    expect(
      SourceChange(
        'org.game',
        old,
        const Offer(
          kind: 'Flatpak',
          package: 'org.game',
          origin: 'flathub · system',
        ),
      ).verifiedRemoval(sample()),
      isNull,
    );
    expect(
      SourceChange.canSwitch(
        old,
        const Offer(kind: 'AUR', package: 'game-git'),
      ),
      isFalse,
    );
    expect(
      SourceChange.canSwitch(
        old,
        const Offer(kind: 'AUR', package: 'game-bin', possible: true),
      ),
      isFalse,
    );
    expect(
      SourceChange('org.other', old, target).verifiedRemoval(sample()),
      isNull,
    );
  });
}
