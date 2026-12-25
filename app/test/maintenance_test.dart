import 'package:btw/manager.dart';
import 'package:btw/maintenance.dart';
import 'package:flutter_test/flutter_test.dart';
import 'catalog_test.dart' show sample;

void main() {
  test('cleanup is destructive, optional and independent of upgrades', () {
    final manager = Manager();
    final keep = Job.cleanup('Arch', '3');
    expect(keep.removal, isTrue);
    manager.toggle(keep);
    manager.toggle(Job.upgrade('Arch'));
    expect(manager.pending.length, 2);
    manager.toggle(Job.cleanup('Arch', '5'));
    expect(manager.has(keep), isFalse);
    expect(manager.pending.length, 2);
    manager.toggle(Job.cleanup('Flatpak', 'user'));
    manager.toggle(Job.cleanup('Flatpak', 'system'));
    expect(manager.pending.length, 4);
  });
  test('update context distinguishes applications and kernel changes', () {
    final summary = updateSummary(sample(), {
      'update:Arch:': ['game 1 -> 2', 'linux-lts 1 -> 2'],
      'update:Flatpak:user': ['org.game 2 stable flathub'],
    });
    expect(summary, contains('1 Applications'));
    expect(summary, contains('1 Flatpak'));
    expect(summary.last, contains('Kernel'));
  });
}
