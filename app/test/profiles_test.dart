import 'dart:convert';
import 'dart:io';
import 'package:btw/catalog.dart';
import 'package:btw/manager.dart';
import 'package:btw/profiles.dart';
import 'package:flutter_test/flutter_test.dart';
import 'catalog_test.dart' show sample;
import 'switch_test.dart' show FakeBackend;

void main() {
  test('export excludes history, approval and shell commands', () {
    final c = sample();
    final m = Manager()..look = Look.oled;
    m.history.add({'label': 'private'});
    m.remember('org.game', c.apps.first.offers.first);
    final data = softwareList(c, m);
    expect((data['apps'] as List).length, 2);
    expect(jsonEncode(data), isNot(contains('private')));
    final copy = Manager();
    final plan = RestorePlan(c, data);
    expect(plan.present, 2);
    expect(plan.jobs, isEmpty);
    plan.applyPreferences(copy);
    expect(copy.look, Look.oled);
    expect(copy.saved, m.saved);
  });
  test(
    'resolve only exact available sources, ignore file actions and require AUR opt-in',
    () {
      final c = sample();
      final list = softwareList(c, Manager());
      (list['apps'] as List<Json>).addAll([
        {
          'kind': 'Arch',
          'package': 'other',
          'origin': 'extra',
          'channel': '',
          'action': 'remove',
          'path': '/unexpected',
          'version': '0',
        },
        {
          'kind': 'Flatpak',
          'origin': 'flathub · system',
          'package': 'org.game',
          'channel': '',
        },
        {
          'kind': 'Local',
          'origin': 'Local',
          'package': 'game-git',
          'channel': '',
          'aurMatch': true,
        },
      ]);
      final plan = RestorePlan(c, list);
      expect(plan.jobs.values.single.action, 'install');
      expect(plan.jobs.values.single.data['version'], '2');
      expect(plan.jobs.values.single.data.containsKey('path'), isFalse);
      expect(plan.missing, hasLength(1));
      expect(plan.matches.values.single.package, 'game-git');
      final m = Manager()..toggle(Job.upgrade('Arch'));
      expect(
        m.enqueueInstalls([...plan.jobs.values, Job.cleanup('Arch', '2')]),
        1,
      );
      expect(m.enqueueInstalls(plan.jobs.values), 0);
      expect(m.pending, hasLength(2));
      expect(() => RestorePlan(c, {'apps': []}), throwsFormatException);
    },
  );
  test(
    'interrupted draft persists exact switch intent but no approval, resets when cleared',
    () async {
      final d = Directory.systemTemp.createTempSync();
      addTearDown(() => d.deleteSync(recursive: true));
      final store = Storage(
        config: File('${d.path}/prefs'),
        state: File('${d.path}/activity'),
      );
      final m = Manager(storage: store, backend: FakeBackend(0));
      final change = SourceChange(
        'org.game',
        sample().apps.first.installations.first,
        const Offer(
          kind: 'Flatpak',
          package: 'org.game',
          origin: 'flathub · user',
        ),
      );
      m.toggle(change.install);
      await m.review();
      m.stage = Stage.running;
      m.save(activity: true);
      expect(store.state.readAsStringSync(), isNot(contains('once')));
      final resume = Manager(storage: store, backend: FakeBackend(0));
      expect(
        resume.pending.values.single.switching!.description,
        change.description,
      );
      expect(resume.interrupted, isTrue);
      expect(resume.stage, Stage.editing);
      await resume.apply();
      expect(resume.pending, hasLength(1));
      await resume.review();
      expect(resume.stage, Stage.review);
      await resume.apply();
      expect(Manager(storage: store).pending, isEmpty);
      resume.toggle(Job.upgrade('Arch'));
      resume.clearQueue();
      expect(Manager(storage: store).pending, isEmpty);
    },
  );
  test('draft batch never overrides pending removals or exceeds capacity', () {
    final m = Manager();
    final job = Job.forOffer(sample().apps.first.installations.first);
    m.toggle(job);
    final entries = List.generate(
      300,
      (i) => Job.forOffer(Offer(kind: 'Arch', package: 'app$i')),
    );
    expect(
      m.enqueueInstalls([
        Job.forOffer(const Offer(kind: 'Arch', package: 'game')),
        ...entries,
      ]),
      255,
    );
    expect(m.has(job), isTrue);
    expect(m.pending.length, 256);
  });
}
