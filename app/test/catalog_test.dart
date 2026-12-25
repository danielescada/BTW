import 'package:btw/catalog.dart';
import 'package:flutter_test/flutter_test.dart';

Catalog sample() => Catalog.fromJson({
  'inputs': [],
  'warnings': [],
  'aur': ['game-bin', 'game-git'],
  'apps': [
    {
      'id': 'org.game',
      'name': 'Game',
      'categories': ['game'],
      'offers': [
        {
          'kind': 'Arch',
          'origin': 'extra',
          'package': 'game',
          'installed': '1',
        },
        {
          'kind': 'AUR',
          'origin': 'Name index',
          'package': 'game-git',
          'possible': true,
        },
        {
          'kind': 'Flatpak',
          'origin': 'flathub · user',
          'package': 'org.game',
          'installed': '1',
        },
      ],
    },
    {
      'id': 'org.other',
      'name': 'Other',
      'offers': [
        {'kind': 'Arch', 'origin': 'extra', 'package': 'other'},
      ],
    },
  ],
  'packages': [
    {
      'name': 'game',
      'version': '1',
      'installed': '1',
      'repo': 'extra',
      'description': 'Main game',
      'size': 1200000000,
      'provides': ['engine'],
      'explicit': true,
    },
    {
      'name': 'other',
      'version': '2',
      'installed': '',
      'repo': 'extra',
      'description': 'Other',
      'size': 256,
    },
  ],
});
void main() {
  test('a refreshed destination cannot swallow the link that points to it', () {
    final c = sample();
    final first = c.original.first;
    final second = c.original.last;
    final variant = first.offers[1];
    final key = c.linkKey(variant);
    second.offers.add(
      Offer(
        kind: variant.kind,
        origin: variant.origin,
        package: variant.package,
      ),
    );
    c.regroup({key: second.id});
    expect(c.byPackage[variant.package], hasLength(2));
    expect(
      c.apps.firstWhere((app) => app.id == first.id).offers,
      contains(variant),
    );
  });
  test('multiple filters must match the same variant', () {
    final catalog = sample();
    List<Application> hits(String q) => catalog.results(CatalogView.all, q);
    expect(
      hits('source:aur').single.initial('source:aur', CatalogView.all).kind,
      'AUR',
    );
    expect(hits('installed:games source:aur'), isEmpty);
    expect(hits('installed:games source:flatpak'), hasLength(1));
    expect(hits('game git flatpak'), isEmpty);
    expect(hits('duplicates').single.name, 'Game');
    expect(hits('size:>1gb').single.name, 'Game');
    expect(hits('size:<500mb').single.name, 'Other');
    expect(catalog.raw('provides:engine').single.name, 'game');
    expect(catalog.raw('source:aur'), hasLength(2));
  });
  test('manual grouping survives a fresh catalog and preserves evidence', () {
    final c = sample();
    final offer = c.apps.first.offers[1];
    final key = c.linkKey(offer);
    c.regroup({key: ''});
    expect(c.apps, hasLength(3));
    expect(c.byPackage[offer.package]!.single.name, 'game-git');
    final d = sample()..regroup({key: 'org.other'});
    expect(d.byPackage[offer.package]!.single.id, 'org.other');
    expect(d.byPackage[offer.package]!.single.possible, isTrue);
    d.regroup({key: 'unavailable'});
    expect(d.byPackage[offer.package]!.single.id, 'org.game');
    c.regroup({});
    expect(c.apps, hasLength(2));
  });
}
