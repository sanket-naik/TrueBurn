/// The store's Undo and entry editing — the two things this release added that can
/// lose a user's data if they are wrong.
///
/// Undo restores a snapshot, so the property worth proving is exactness: after a
/// revert the state is the state before, byte for byte as it would be persisted —
/// including the side effects (water ticking a due reminder) that a hand-written
/// inverse would have had to know about. And it must refuse once anything else has
/// happened, or a stale Undo would silently take a later edit with it.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:trueburn/domain/clock.dart';
import 'package:trueburn/domain/foods.dart';
import 'package:trueburn/domain/routine.dart';
import 'package:trueburn/store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  String today() => isoOf(DateTime.now());

  group('undo', () {
    test('reverting water puts the day back exactly', () {
      final s = Store()..logWeight(80);
      final before = s.waterMl;
      final u = s.undoable(() => s.addWater(250));
      expect(s.waterMl, before + 250);
      expect(u.live, isTrue);
      expect(u.revert(), isTrue);
      expect(s.waterMl, before);
    });

    test('reverting water also takes back the reminder it ticked', () {
      final s = Store()..logWeight(80);
      s.upsertRoutine(s.newRoutine(RoutineType.water));
      final ticksBefore = s.routines.first.done.length;
      final manualBefore = s.manualWaterMl;
      final u = s.undoable(() => s.addWater(2000));
      u.revert();
      expect(s.routines.first.done.length, ticksBefore);
      expect(s.manualWaterMl, manualBefore);
    });

    test('a food add reverts, and the report follows', () {
      final s = Store()..logWeight(80);
      final kcal = s.consumedKcal(today());
      final u = s.undoable(() => s.addEntry(const Food('Dal tadka', 'katori', 180), 1));
      expect(s.consumedKcal(today()), kcal + 180);
      expect(s.report().energy.consumed, kcal + 180);
      u.revert();
      expect(s.consumedKcal(today()), kcal);
      // The memoised report must not serve the pre-revert figure.
      expect(s.report().energy.consumed, kcal);
    });

    test('a stale undo does nothing — it never takes a later edit with it', () {
      final s = Store()..logWeight(80);
      final u = s.undoable(() => s.addWater(250));
      s.addWater(100);
      expect(u.live, isFalse);
      expect(u.revert(), isFalse);
      expect(s.waterMl, 350);
    });

    test('reading the report between action and undo does not stale it', () {
      // Today rebuilds — and asks for the report — on every change, so a report call
      // that bumped the version would make every Undo dead on arrival.
      final s = Store()..logWeight(80);
      final u = s.undoable(() => s.addWater(250));
      s.report();
      s.drift();
      expect(u.live, isTrue);
    });

    test('a weigh-in reverts to the one it replaced', () {
      final s = Store()..logWeight(80);
      final u = s.undoable(() => s.logWeight(81.2));
      expect(s.weighIns.last.kg, 81.2);
      u.revert();
      expect(s.weighIns.length, 1);
      expect(s.weighIns.last.kg, 80);
    });
  });

  group('entries', () {
    test('remove takes out exactly the one entry', () {
      final s = Store()..logWeight(80);
      s.addEntry(const Food('Chapati', 'piece', 104), 2);
      s.addEntry(const Food('Rice', 'katori', 205), 1);
      final id = s.entries.first.id;
      s.removeEntry(id);
      expect(s.entries.map((e) => e.name), ['Rice']);
    });

    test('removal is undoable', () {
      final s = Store()..logWeight(80);
      s.addEntry(const Food('Chapati', 'piece', 104), 2);
      final e = s.entries.single;
      final u = s.undoable(() => s.removeEntry(e.id));
      expect(s.entries, isEmpty);
      u.revert();
      expect(s.entries.single.name, 'Chapati');
      expect(s.entries.single.kcal, 208);
    });

    test('a quantity edit rescales kcal at the entry\'s own rate', () {
      final s = Store()..logWeight(80);
      s.addEntry(const Food('Chapati', 'piece', 104), 2);
      final e = s.entries.single;
      s.updateEntryQty(e.id, 3);
      expect(s.entries.single.qty, 3);
      expect(s.entries.single.kcal, 312);
      s.updateEntryQty(e.id, 0.5);
      expect(s.entries.single.kcal, 52);
    });
  });

  group('reminder permission', () {
    test('a fresh install has not been asked', () {
      expect(Store().notifAsked, isFalse);
    });

    test('asking once marks it, so it is never asked again', () async {
      final s = Store();
      await s.askForRemindersOnce();
      expect(s.notifAsked, isTrue);
    });
  });
}
