/// 1.2.0's three additions: the weigh-in reminder's rules, logging for a past day, and
/// saved meals and recipes. The rules are proven here rather than on a phone because
/// the cases that matter — a reminder that must not fire, a week of silence, a recipe
/// renamed — take days or careful set-up to meet by hand.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:trueburn/core/dates.dart';
import 'package:trueburn/domain/clock.dart';
import 'package:trueburn/domain/foods.dart';
import 'package:trueburn/domain/meals.dart';
import 'package:trueburn/domain/reminders.dart';
import 'package:trueburn/domain/routine.dart';
import 'package:trueburn/store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  String today() => isoOf(DateTime.now());
  String daysAgo(int n) => fromDayNumber(dayNumber(today()) - n);

  group('weigh-in reminder plan', () {
    final sixAm = DateTime(2026, 10, 2, 6, 0);
    final nineAm = DateTime(2026, 10, 2, 9, 0);

    test('a week of mornings, starting today when the time is still ahead', () {
      final p = weighInPlan(sixAm, '07:30', loggedToday: false);
      expect(p.length, weighInDaysAhead);
      expect(p.first, DateTime(2026, 10, 2, 7, 30));
      expect(p.last, DateTime(2026, 10, 8, 7, 30));
    });

    test('today is skipped once today has a weigh-in — "suppressed if logged"', () {
      final p = weighInPlan(sixAm, '07:30', loggedToday: true);
      expect(p.first, DateTime(2026, 10, 3, 7, 30));
      expect(p.length, weighInDaysAhead);
    });

    test('today is skipped once its time has passed', () {
      final p = weighInPlan(nineAm, '07:30', loggedToday: false);
      expect(p.first, DateTime(2026, 10, 3, 7, 30));
    });

    test('a month boundary does not skip or double a day', () {
      final p = weighInPlan(DateTime(2026, 10, 30, 6), '07:30', loggedToday: false);
      expect(p.map((d) => d.day), [30, 31, 1, 2, 3, 4, 5]);
    });
  });

  group('weigh-in reminder auto-mute', () {
    test('not before it has had a week', () {
      expect(
          shouldMuteWeighIn(lastWeighIn: null, onSince: '2026-10-01', today: '2026-10-06'),
          isFalse);
    });

    test('a week on with no weigh-in mutes it', () {
      expect(
          shouldMuteWeighIn(lastWeighIn: '2026-09-20', onSince: '2026-10-01', today: '2026-10-08'),
          isTrue);
    });

    test('a recent weigh-in keeps it, however long it has been on', () {
      expect(
          shouldMuteWeighIn(lastWeighIn: '2026-10-06', onSince: '2026-09-01', today: '2026-10-08'),
          isFalse);
    });

    test('an old weigh-in does not mute a reminder switched on yesterday', () {
      expect(
          shouldMuteWeighIn(lastWeighIn: '2026-08-01', onSince: '2026-10-07', today: '2026-10-08'),
          isFalse);
    });

    test('the store switches itself off and says so', () {
      final s = Store()
        ..weighIns = []
        ..weighAt = '07:30'
        ..weighOnSince = daysAgo(8);
      s.rolloverDay();
      expect(s.weighAt, isNull);
      expect(s.weighMuted, isTrue);
    });

    test('turning it on starts its week afresh', () {
      final s = Store()..setWeighReminder('07:30');
      expect(s.weighOnSince, today());
      expect(s.weighMuted, isFalse);
    });
  });

  group('logging for a past day', () {
    test('food lands on the day and meal asked for', () {
      final s = Store()..logWeight(80);
      s.addEntry(const Food('Dal tadka', '1 katori', 180), 1,
          date: daysAgo(2), meal: Meal.dinner);
      final e = s.entries.single;
      expect(e.date, daysAgo(2));
      expect(e.meal, Meal.dinner);
      expect(s.consumedKcal(daysAgo(2)), 180);
      expect(s.consumedKcal(today()), 0);
    });

    test("a past meal does not tick today's meal reminder", () {
      final s = Store()..logWeight(80);
      s.upsertRoutine(s.newRoutine(RoutineType.food));
      final before = s.routines.first.done.length;
      s.addEntry(const Food('Rice, cooked', '1 katori', 205), 1, date: daysAgo(1));
      expect(s.routines.first.done.length, before);
    });

    test("a weigh-in for a past day slots in by date, and replaces that day's", () {
      final s = Store()..logWeight(80);
      s.logWeight(81, date: daysAgo(3));
      s.logWeight(81.4, date: daysAgo(3));
      expect(s.weighIns.map((w) => w.date), [daysAgo(3), today()]);
      expect(s.weighIns.first.kg, 81.4);
    });

    test('a weigh-in can be taken out', () {
      final s = Store()..logWeight(80);
      s.logWeight(81, date: daysAgo(3));
      s.removeWeighIn(daysAgo(3));
      expect(s.weighIns.single.date, today());
    });

    test('a day summary sees what was filled in', () {
      final s = Store()..logWeight(80);
      s.addEntry(const Food('Poha', '1 plate', 250), 1, date: daysAgo(4), meal: Meal.breakfast);
      final d = s.daySummary(daysAgo(4));
      expect(d.kcal, 250);
      expect(d.date, daysAgo(4));
    });
  });

  group('saved meals', () {
    const items = [
      MealItem('Masala dosa', '1 dosa', 2, 580),
      MealItem('Filter coffee', '1 cup', 1, 90),
    ];

    test('a meal totals its items', () {
      expect(const SavedMeal('1', 'Breakfast', items).kcal, 670);
    });

    test('saving under an existing name replaces it, whatever the case', () {
      final s = Store()
        ..saveMeal('My breakfast', items)
        ..saveMeal('my BREAKFAST', items.take(1).toList());
      expect(s.savedMeals.length, 1);
      expect(s.savedMeals.single.items.length, 1);
    });

    test('logging a meal adds each item, on the day and meal asked for', () {
      final s = Store()..logWeight(80)..saveMeal('My breakfast', items);
      s.logSavedMeal(s.savedMeals.single, date: daysAgo(1), meal: Meal.breakfast);
      expect(s.entries.length, 2);
      expect(s.entries.every((e) => e.date == daysAgo(1) && e.meal == Meal.breakfast), isTrue);
      expect(s.consumedKcal(daysAgo(1)), 670);
    });

    test('one undo takes the whole meal back out', () {
      final s = Store()..logWeight(80)..saveMeal('My breakfast', items);
      final u = s.undoable(() => s.logSavedMeal(s.savedMeals.single));
      u.revert();
      expect(s.entries, isEmpty);
    });

    test('a name search finds it', () {
      const m = [SavedMeal('1', 'Sunday brunch', items), SavedMeal('2', 'Lunch box', items)];
      expect(matchMeals('brun', m).map((e) => e.id), ['1']);
      expect(matchMeals('', m).length, 2);
    });
  });

  group('recipes', () {
    const pot = [
      MealItem('Toor dal', '1 katori', 2, 360),
      MealItem('Oil', '1 tbsp', 2, 240),
      MealItem('Onion', '1 medium', 1, 44),
    ];

    test('per serving is the pot over the portions, rounded once', () {
      const r = Recipe('r', 'Home sambar', pot, 4, '1 katori');
      expect(r.totalKcal, 644);
      expect(r.perServing, 161);
      expect(r.food.n, 'Home sambar');
      expect(r.food.u, '1 katori');
      expect(r.food.k, 161);
    });

    test('a recipe becomes a food in the list', () {
      final s = Store()..saveRecipe(const Recipe('r', 'Home sambar', pot, 4, '1 katori'));
      expect(s.customFoods.single.n, 'Home sambar');
      expect(s.recipeFor('Home sambar')?.id, 'r');
    });

    test('a rename replaces the old food instead of leaving it behind', () {
      final s = Store()
        ..saveRecipe(const Recipe('r', 'Sambar v1', pot, 4, '1 katori'))
        ..saveRecipe(const Recipe('r', 'Home sambar', pot, 2, '1 bowl'));
      expect(s.customFoods.map((f) => f.n), ['Home sambar']);
      expect(s.customFoods.single.k, 322);
      expect(s.recipes.length, 1);
    });

    test('a changed recipe leaves past entries at the kcal they were logged at', () {
      final s = Store()..logWeight(80);
      s.saveRecipe(const Recipe('r', 'Home sambar', pot, 4, '1 katori'));
      s.addEntry(s.customFoods.single, 1);
      s.saveRecipe(const Recipe('r', 'Home sambar', pot, 2, '1 katori'));
      expect(s.entries.single.kcal, 161);
      expect(s.customFoods.single.k, 322);
    });

    test('deleting a recipe removes its food too', () {
      final s = Store()..saveRecipe(const Recipe('r', 'Home sambar', pot, 4, '1 katori'));
      s.deleteRecipe('r');
      expect(s.recipes, isEmpty);
      expect(s.customFoods, isEmpty);
    });

    test('an ingredient changed in quantity keeps its own rate', () {
      const it = MealItem('Oil', '1 tbsp', 2, 240);
      expect(it.withQty(3).kcal, 360);
      expect(it.withQty(0.5).kcal, 60);
    });
  });

  group('persistence', () {
    test('meals, recipes and the reminder survive a save and reload', () async {
      final s = Store()..hydrated = true;
      s.saveMeal('My breakfast', const [MealItem('Idli', '1 idli', 3, 174)]);
      s.saveRecipe(const Recipe('r', 'Home sambar', [MealItem('Toor dal', '1 katori', 1, 180)], 2, '1 katori'));
      s.setWeighReminder('06:45');
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final t = Store();
      await t.hydrate();
      expect(t.savedMeals.single.name, 'My breakfast');
      expect(t.recipes.single.perServing, 90);
      expect(t.weighAt, '06:45');
    });

    test('a state from before 1.2 reads as no meals, no recipes, reminder off', () async {
      final s = Store()..hydrated = true;
      s.logWeight(80);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('trueburn.state.v1')!;
      final old = raw
          .replaceAll(RegExp(r',"savedMeals":\[[^\]]*\]'), '')
          .replaceAll(RegExp(r',"recipes":\[[^\]]*\]'), '')
          .replaceAll(RegExp(r',"weighAt":null'), '');
      await prefs.setString('trueburn.state.v1', old);
      final t = Store();
      await t.hydrate();
      expect(t.savedMeals, isEmpty);
      expect(t.recipes, isEmpty);
      expect(t.weighAt, isNull);
      expect(t.weighIns.single.kg, 80);
    });
  });
}
