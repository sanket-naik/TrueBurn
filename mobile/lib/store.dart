/// App state, persisted locally.
///
/// Every mutation goes through `_set`, which notifies and saves. That single choke point
/// is what keeps Today and Routines from disagreeing — they are two views of one object,
/// never two copies (§7.4).
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/dates.dart';
import 'core/report.dart';
import 'core/tdee.dart';
import 'core/types.dart';
import 'domain/history.dart';
import 'domain/insights.dart';
import 'domain/clock.dart';
import 'domain/foods.dart';
import 'domain/meals.dart';
import 'domain/reminders.dart';
import 'domain/routine.dart';
import 'domain/sync.dart';
import 'notifications.dart';

enum ThemeChoice { light, dark, auto }

class Entry {
  final String id;
  final String date;
  final String name;
  final String unit;
  final double qty;
  final int kcal;
  final Meal meal;
  const Entry(this.id, this.date, this.name, this.unit, this.qty, this.kcal, this.meal);

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'name': name,
        'unit': unit,
        'qty': qty,
        'kcal': kcal,
        'meal': meal.name,
      };

  static Entry fromJson(Map<String, dynamic> j) => Entry(
        j['id'] as String,
        j['date'] as String,
        j['name'] as String,
        j['unit'] as String,
        (j['qty'] as num).toDouble(),
        j['kcal'] as int,
        Meal.values.firstWhere((m) => m.name == j['meal']),
      );
}

const _key = 'trueburn.state.v1';

class Store extends ChangeNotifier {
  Profile profile = const Profile(
    heightCm: 175,
    birthYear: 1994,
    formulaVariant: FormulaVariant.mifflinMale,
    activityLevel: ActivityLevel.light,
    goal: LoseGoal(0.5),
  );

  /// Whether the height, year of birth and sex behind the formula are the user's own.
  ///
  /// They start as placeholders — 175 cm, born 1994, male — because the app has to put
  /// *something* in to show a number at all. That is a defensible default and an
  /// indefensible silence: expenditure, and therefore the target, is computed from them,
  /// so until this is true the headline figure belongs to an invented person.
  bool profileSet = false;

  List<WeighIn> weighIns = [];
  List<Entry> entries = [];
  List<Routine> routines = [];
  List<String> recents = [];
  List<Food> customFoods = [];

  /// Most recently saved first. See domain/meals.dart for why meals and recipes are two
  /// things rather than one.
  List<SavedMeal> savedMeals = [];

  /// Each recipe also lives in [customFoods] as its per-serving [Food], which is what
  /// gets logged; this keeps the ingredients so the recipe can be opened and changed.
  List<Recipe> recipes = [];

  /// The daily weigh-in reminder's time ('HH:MM'), or null when it is off.
  String? weighAt;

  /// The day the reminder was last switched on — the start of the week it gets before
  /// [shouldMuteWeighIn] can decide it is being ignored.
  String weighOnSince = '';

  /// Set when the reminder switched itself off, so Today can say so once. §7.1: a
  /// channel that mutes itself must tell the user it did.
  bool weighMuted = false;

  String waterDate = '';
  int manualWaterMl = 0;

  /// Total millilitres per past day, `YYYY-MM-DD` -> ml. Banked at rollover.
  ///
  /// Water was only ever stored for today, so history could show food and weight for a
  /// past day but had nothing to say about water. Keeping the daily total — not the
  /// individual taps — is enough for every screen that asks, and costs a few bytes a
  /// day. Days before this existed are absent, and read as "not recorded" rather than
  /// as zero.
  Map<String, int> waterLog = {};

  /// Whether the first-launch tour has been finished or skipped.
  ///
  /// Skipping counts as seen. A tour that reappears because you dismissed it is a
  /// nag, and it would be the first thing the app did wrong.
  bool tourSeen = false;

  ThemeChoice theme = ThemeChoice.auto;

  /// Whether the OS notification prompt has been shown.
  ///
  /// It used to be asked on the first frame of the app — then, straight after, the user
  /// was thrown into Android's "Alarms & reminders" settings page, all before the app
  /// had done anything for them. Now it is asked when it is *needed*: the first time a
  /// routine is created. Until then a refusal is not a refusal, just a question nobody
  /// has asked, and the Routines screen must not shout "reminders are switched off" at
  /// someone who was never given the choice.
  bool notifAsked = false;

  String quietFrom = '22:00';
  String quietTo = '07:00';

  /// Session-only. A pause is a deliberate, short-lived act; persisting it risks the
  /// app coming back silent days later with no explanation.
  int? pausedUntilMin;

  bool hydrated = false;

  bool get paused => pausedUntilMin != null;
  bool get hasWeight => weighIns.isNotEmpty;

  int get waterMl => manualWaterMl + waterFromRoutines(routines);

  int consumedKcal(String date) =>
      entries.where((e) => e.date == date).fold(0, (a, e) => a + e.kcal);

  /// Bumped by every mutation, so the memo below knows when it is stale.
  int _version = 0;
  DailyReport? _cachedReport;
  String? _cachedFor;
  int _cachedVersion = -1;

  /// The daily report, memoised.
  ///
  /// The engine itself is cheap — ~350us with a year of data, about 2% of a frame — but
  /// it was being recomputed several times per build by different cards. Caching on
  /// (state version, date) makes repeat calls within a frame free, which is what lets
  /// widgets ask for it wherever they need it without threading it through.
  DailyReport report([DateTime? now]) {
    final d = now ?? DateTime.now();
    final today = isoOf(d);
    if (_cachedReport != null && _cachedFor == today && _cachedVersion == _version) {
      return _cachedReport!;
    }
    final r = _compute(today, d.year);
    _cachedReport = r;
    _cachedFor = today;
    _cachedVersion = _version;
    return r;
  }

  /// Past days plus their range summary.
  ///
  /// Runs the engine once per day in the window — about 350us each with a year of data,
  /// so ~10ms for a month, paid once when the sheet opens rather than per build. It is
  /// the same `dailyReport` the Today screen uses, asked about a different date, which
  /// is the whole reason the engine takes `asOfDate` instead of reading a clock.
  /// One day's summary, fresh — for the day sheet, which changes the day it shows.
  DaySummary daySummary(String date, [DateTime? now]) {
    final d = now ?? DateTime.now();
    final back = dayNumber(isoOf(d)) - dayNumber(date);
    return history(back + 1, d).rows.firstWhere((r) => r.date == date);
  }

  ({List<DaySummary> rows, RangeSummary summary}) history(int days, [DateTime? now]) {
    final d = now ?? DateTime.now();
    final today = isoOf(d);
    final todayNum = dayNumber(today);

    final log = LogBook(
      weighIns: weighIns,
      food: entries.map((e) => FoodEntry(e.date, e.kcal.toDouble(), e.name)).toList(),
      water: const [],
    );

    final ticks = <String, ({int done, int due})>{};
    for (var i = 0; i < days; i++) {
      final date = fromDayNumber(todayNum - i);
      final dow = DateTime.parse(date).weekday % 7;
      var done = 0, due = 0;
      for (final r in routines) {
        if (!dueOn(r, dow)) continue;
        if (i == 0) {
          done += r.done.length;
          due += trackedCount(r, dow, today);
        } else {
          final h = r.history[date];
          if (h == null) continue;
          done += h;
          due += r.times.length;
        }
      }
      if (due > 0 || done > 0) ticks[date] = (done: done, due: due);
    }

    final water = {...waterLog};
    if (waterDate.isNotEmpty && waterMl > 0) water[waterDate] = waterMl;

    final rows = daySummaries(
      weighIns: weighIns,
      intakeByDay: dailyIntake(log.food),
      waterByDate: water,
      ticksByDate: ticks,
      today: today,
      days: days,
      burnedFor: (dayNum) {
        final r = dailyReport(profile, log, fromDayNumber(dayNum), d.year);
        return r.energy.tdee.mode == TdeeMode.formula ? null : r.energy.tdee.kcal;
      },
    );

    return (rows: rows, summary: summarise(rows, weighIns, todayNum));
  }

  /// The food log in the shape `domain/insights.dart` works on.
  ///
  /// That layer deliberately does not import this file — it stays Flutter-free so it can
  /// be proven in plain Dart tests — so the adapting happens here.
  List<LoggedItem> get loggedItems => [
        for (final e in entries)
          (
            date: e.date,
            name: e.name,
            unit: e.unit,
            qty: e.qty,
            kcal: e.kcal,
            meal: e.meal,
          ),
      ];

  /// Whether the measured burn has drifted away from the formula's estimate.
  ///
  /// Reads straight off the memoised daily report, so it costs nothing — the earlier
  /// version swept 30 days of engine runs to compare predicted against actual, which
  /// turned out to be both expensive and structurally incapable of detecting anything.
  LogDrift drift([DateTime? now]) => detectDrift(report(now).energy.tdee);

  /// Today's report as it would read under [p] — for a setup screen to show the
  /// target a choice produces before the choice is committed. Not cached: it is asked
  /// once per change of a draft, and the engine costs well under a millisecond.
  DailyReport previewWith(Profile p) {
    final now = DateTime.now();
    return _computeFor(p, isoOf(now), now.year);
  }

  DailyReport _compute(String today, int year) => _computeFor(profile, today, year);

  DailyReport _computeFor(Profile profile, String today, int year) {
    return dailyReport(
      profile,
      LogBook(
        weighIns: weighIns,
        food: entries.map((e) => FoodEntry(e.date, e.kcal.toDouble(), e.name)).toList(),
        water: [WaterEntry(today, waterMl)],
      ),
      today,
      year,
    );
  }

  // ------------------------------------------------------------- lifecycle

  Future<void> hydrate() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw != null) _decode(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      // A stored shape from an older build should degrade to a fresh start rather
      // than crash on launch.
    }
    hydrated = true;
    rolloverDay();
    await applyPendingTicks();
    notifyListeners();
    await syncNotifications();
  }

  /// Apply completions banked by the lock screen while the app was not running.
  ///
  /// The background isolate can only queue; this is where the queue becomes state. Runs
  /// on launch and on resume, so a Done tapped at 3pm is reflected the moment you open
  /// the app — not lost, and not requiring the app to have been alive.
  Future<void> applyPendingTicks() async {
    final pending = await Notifications.drainPending();
    if (pending.isEmpty) return;
    _set(() {
      routines = routines.map((r) {
        final mine = pending.where((p) => p.routineId == r.id).map((p) => p.time);
        final add = mine.where((t) => r.times.contains(t) && !r.done.contains(t)).toList();
        return add.isEmpty ? r : r.copyWith(done: [...r.done, ...add]..sort());
      }).toList();
    });
  }

  /// The OS schedule is a projection of the routines — rebuilt, never patched.
  Future<void> syncNotifications() {
    final now = DateTime.now();
    final at = weighAt;
    return Notifications.syncAll(
      routines,
      quietFrom: quietFrom,
      quietTo: quietTo,
      paused: paused,
      weighIn: at == null
          ? const []
          : weighInPlan(now, at, loggedToday: weighIns.any((w) => w.date == isoOf(now))),
    );
  }

  void _set(void Function() mutate) {
    mutate();
    _version++;
    notifyListeners();
    if (hydrated) _save();
  }

  /// Mutations that change *what should fire* also rebuild the OS schedule.
  void _setAndReschedule(void Function() mutate) {
    _set(mutate);
    if (hydrated) unawaited(syncNotifications());
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(_encode()));
    } catch (_) {
      /* nothing to recover from; state stays correct in memory */
    }
  }

  Map<String, dynamic> _encode() => {
        'profile': {
          'heightCm': profile.heightCm,
          'birthYear': profile.birthYear,
          'profileSet': profileSet,
          'variant': profile.formulaVariant.name,
          'activity': profile.activityLevel.name,
          'goal': switch (profile.goal) {
            LoseGoal(kgPerWeek: final r) => {'kind': 'lose', 'rate': r},
            GainGoal(kgPerWeek: final r) => {'kind': 'gain', 'rate': r},
            MaintainGoal() => {'kind': 'maintain'},
          },
        },
        'weighIns': weighIns.map((w) => {'date': w.date, 'kg': w.kg}).toList(),
        'entries': entries.map((e) => e.toJson()).toList(),
        'routines': routines.map((r) => r.toJson()).toList(),
        'recents': recents,
        'customFoods': customFoods.map((f) => f.toJson()).toList(),
        'savedMeals': savedMeals.map((m) => m.toJson()).toList(),
        'recipes': recipes.map((r) => r.toJson()).toList(),
        'weighAt': weighAt,
        'weighOnSince': weighOnSince,
        'weighMuted': weighMuted,
        'waterDate': waterDate,
        'manualWaterMl': manualWaterMl,
        'waterLog': waterLog,
        'tourSeen': tourSeen,
        'theme': theme.name,
        'notifAsked': notifAsked,
        'quietFrom': quietFrom,
        'quietTo': quietTo,
      };

  void _decode(Map<String, dynamic> j) {
    final p = j['profile'] as Map<String, dynamic>;
    final g = p['goal'] as Map<String, dynamic>;
    // Absent in states written before this flag existed. Those users already answered
    // the question or chose not to, and re-prompting them would be noise — so an old
    // state counts as set.
    profileSet = p['profileSet'] as bool? ?? true;
    profile = Profile(
      heightCm: (p['heightCm'] as num).toDouble(),
      birthYear: p['birthYear'] as int,
      formulaVariant:
          FormulaVariant.values.firstWhere((v) => v.name == p['variant']),
      activityLevel: ActivityLevel.values.firstWhere((v) => v.name == p['activity']),
      goal: switch (g['kind']) {
        'lose' => LoseGoal((g['rate'] as num).toDouble()),
        'gain' => GainGoal((g['rate'] as num).toDouble()),
        _ => const MaintainGoal(),
      },
    );
    weighIns = (j['weighIns'] as List)
        .map((w) => WeighIn(w['date'] as String, (w['kg'] as num).toDouble()))
        .toList();
    entries = (j['entries'] as List)
        .map((e) => Entry.fromJson(e as Map<String, dynamic>))
        .toList();
    routines = (j['routines'] as List)
        .map((r) => Routine.fromJson(r as Map<String, dynamic>))
        .toList();
    recents = (j['recents'] as List).cast<String>();
    customFoods = (j['customFoods'] as List)
        .map((f) => Food.fromJson(f as Map<String, dynamic>))
        .toList();
    // All absent in states written before 1.2.0: no meals, no recipes, reminder off.
    savedMeals = ((j['savedMeals'] as List?) ?? const [])
        .map((m) => SavedMeal.fromJson(m as Map<String, dynamic>))
        .toList();
    recipes = ((j['recipes'] as List?) ?? const [])
        .map((r) => Recipe.fromJson(r as Map<String, dynamic>))
        .toList();
    weighAt = j['weighAt'] as String?;
    weighOnSince = j['weighOnSince'] as String? ?? '';
    weighMuted = j['weighMuted'] as bool? ?? false;
    waterDate = j['waterDate'] as String? ?? '';
    manualWaterMl = j['manualWaterMl'] as int? ?? 0;
    waterLog = (j['waterLog'] as Map?)?.map((k, v) => MapEntry(k as String, v as int)) ??
        {};
    // Anyone upgrading has already been using the app; the tour is for new installs.
    tourSeen = j['tourSeen'] as bool? ?? true;
    theme = ThemeChoice.values.firstWhere((t) => t.name == j['theme'],
        orElse: () => ThemeChoice.auto);
    quietFrom = j['quietFrom'] as String? ?? '22:00';
    quietTo = j['quietTo'] as String? ?? '07:00';
    // Absent in states written by 1.0.x, which asked on the first frame of every new
    // install — so anyone upgrading has been asked already.
    notifAsked = j['notifAsked'] as bool? ?? true;
  }

  /// Roll `done` into `doneYesterday` and reset the day's water when the date changes.
  void rolloverDay() {
    final today = isoOf(DateTime.now());
    _checkWeighMute(today);
    if (waterDate == today && routines.every((r) => r.lastRollover == today)) return;
    // A new day moves the weigh-in reminder's week-ahead window along with it.
    if (hydrated) unawaited(syncNotifications());
    final yesterday = fromDayNumber(dayNumber(today) - 1);
    _set(() {
      routines = routines.map((r) => rollover(r, today, yesterday)).toList();
      if (waterDate != today) {
        // Bank the day that just ended, including whatever routine ticks contributed —
        // the same total the Today card was showing a moment ago.
        if (waterDate.isNotEmpty && waterMl > 0) waterLog[waterDate] = waterMl;
        waterDate = today;
        manualWaterMl = 0;
      }
    });
  }

  // ------------------------------------------------------------- undo

  /// Run [action] and return a way to take it back exactly.
  ///
  /// By snapshot, not by inverse: adding water can tick due water reminders as a side
  /// effect, logging food can satisfy a meal routine, and a hand-written inverse of each
  /// would have to know all of that and would drift the day someone changed a rule. A
  /// snapshot of the state before is right by construction.
  ///
  /// It is only honoured while nothing else has changed since. Restoring a snapshot
  /// after a later edit would silently undo that edit too, so a stale Undo does nothing
  /// — and the UI replaces the Undo bar on every new action, so the one on screen is
  /// always the live one.
  Undo undoable(void Function() action) {
    final before = jsonDecode(jsonEncode(_encode())) as Map<String, dynamic>;
    action();
    return Undo._(this, before, _version);
  }

  bool _restore(Map<String, dynamic> before, int version) {
    if (_version != version) return false;
    final routinesBefore = jsonEncode(routines.map((r) => r.toJson()).toList());
    _set(() => _decode(before));
    // Ticks feed the OS schedule (a reminder already done is not re-fired), so a
    // restore that changed them has to rebuild it — but only then.
    if (hydrated && jsonEncode(routines.map((r) => r.toJson()).toList()) != routinesBefore) {
      unawaited(syncNotifications());
    }
    return true;
  }

  // ------------------------------------------------------------- entries

  /// Take a logged food back out. There was no way to do this at all: a mis-tap in the
  /// food list was permanent, and every wrong entry fed straight into the burn
  /// measurement for as long as the data existed.
  void removeEntry(String id) =>
      _set(() => entries = entries.where((e) => e.id != id).toList());

  /// Change how much of something was eaten. The kcal scales with the quantity at the
  /// entry's own per-unit rate, so an edited entry can never disagree with how it was
  /// first logged.
  void updateEntryQty(String id, double qty) => _set(() {
        entries = [
          for (final e in entries)
            if (e.id == id && e.qty > 0)
              Entry(e.id, e.date, e.name, e.unit, qty, (e.kcal / e.qty * qty).round(), e.meal)
            else
              e,
        ];
      });

  // ------------------------------------------------------------- water

  void addWater(int ml) {
    final now = DateTime.now();
    _set(() {
      final s = convertWater(
          routines, manualWaterMl + ml, minutesOfDay(now), dowOf(now), paused);
      routines = s.routines;
      manualWaterMl = s.manualMl;
    });
  }

  // ------------------------------------------------------------- food

  /// Log [qty] of [f] — today by default, or on [date] to fill in a day that was
  /// missed. A forgotten dinner used to be a permanent hole in the log, and holes are
  /// the one thing the measurement cannot absorb (§8 risk 1).
  ///
  /// [meal] defaults to the meal of the current hour. A past day has no "current hour",
  /// so the caller names the meal; and only TODAY's food can satisfy a meal reminder —
  /// a routine's ticks are about now, not about what was eaten last Tuesday.
  void addEntry(Food f, double qty, {String? date, Meal? meal}) {
    final now = DateTime.now();
    final nowMin = minutesOfDay(now);
    final today = isoOf(now);
    final day = date ?? today;
    _set(() {
      entries = [
        ...entries,
        Entry(
          '${now.microsecondsSinceEpoch}',
          day,
          f.n,
          f.u,
          qty,
          (f.k * qty).round(),
          meal ?? mealFor(nowMin),
        ),
      ];
      recents = [f.n, ...recents.where((n) => n != f.n)].take(6).toList();
      if (day == today) routines = satisfyFood(routines, nowMin, dowOf(now), paused);
    });
  }

  // ------------------------------------------------------------- saved meals

  /// Save [items] as a meal called [name]. Saving again under the same name (any case)
  /// replaces it — that is how a saved meal is changed: log it, adjust, save again.
  void saveMeal(String name, List<MealItem> items) {
    final n = name.trim();
    if (n.isEmpty || items.isEmpty) return;
    _set(() {
      savedMeals = [
        SavedMeal('${DateTime.now().microsecondsSinceEpoch}', n, items),
        ...savedMeals.where((m) => m.name.toLowerCase() != n.toLowerCase()),
      ];
    });
  }

  void deleteSavedMeal(String id) =>
      _set(() => savedMeals = savedMeals.where((m) => m.id != id).toList());

  /// Every item of [m] as its own entry, in one mutation — one Undo takes the whole
  /// meal back out.
  void logSavedMeal(SavedMeal m, {String? date, Meal? meal}) {
    final now = DateTime.now();
    final nowMin = minutesOfDay(now);
    final today = isoOf(now);
    final day = date ?? today;
    final stamp = now.microsecondsSinceEpoch;
    _set(() {
      entries = [
        ...entries,
        for (var i = 0; i < m.items.length; i++)
          Entry('${stamp + i}', day, m.items[i].name, m.items[i].unit, m.items[i].qty,
              m.items[i].kcal, meal ?? mealFor(nowMin)),
      ];
      for (final it in m.items) {
        recents = [it.name, ...recents.where((n) => n != it.name)].take(6).toList();
      }
      if (day == today) routines = satisfyFood(routines, nowMin, dowOf(now), paused);
    });
  }

  // ------------------------------------------------------------- recipes

  /// The recipe behind a food in the list, if it is one.
  Recipe? recipeFor(String foodName) {
    for (final r in recipes) {
      if (r.name == foodName) return r;
    }
    return null;
  }

  /// Create or update a recipe, and the food that logs it. A rename replaces the old
  /// food rather than leaving it behind. Entries already logged keep the kcal they
  /// were logged at — changing a recipe today does not rewrite last week.
  void saveRecipe(Recipe r) {
    final old = recipes.where((x) => x.id == r.id).map((x) => x.name).toSet();
    _set(() {
      recipes = [r, ...recipes.where((x) => x.id != r.id)];
      customFoods = [
        r.food,
        ...customFoods.where((f) => f.n != r.name && !old.contains(f.n)),
      ];
    });
  }

  void deleteRecipe(String id) {
    final names = recipes.where((r) => r.id == id).map((r) => r.name).toSet();
    _set(() {
      recipes = recipes.where((r) => r.id != id).toList();
      customFoods = customFoods.where((f) => !names.contains(f.n)).toList();
    });
  }

  /// Take a custom food out of the list. Logged entries of it stay as they were.
  void deleteCustomFood(String name) => _set(() {
        customFoods = customFoods.where((f) => f.n != name).toList();
        recipes = recipes.where((r) => r.name != name).toList();
      });

  /// Log every item of a past meal again, in one go.
  ///
  /// Dated today and re-tagged to the meal that is current *now*, not the one the items
  /// were originally eaten in — repeating yesterday's breakfast at 8 am is breakfast.
  /// It writes through one mutation so the whole meal is a single undoable act rather
  /// than four separate ones.
  void repeatMeal(RepeatableMeal m) {
    final now = DateTime.now();
    final nowMin = minutesOfDay(now);
    final today = isoOf(now);
    final stamp = now.microsecondsSinceEpoch;
    _set(() {
      entries = [
        ...entries,
        for (var i = 0; i < m.items.length; i++)
          Entry(
            '${stamp + i}',
            today,
            m.items[i].name,
            m.items[i].unit,
            m.items[i].qty,
            m.items[i].kcal,
            mealFor(nowMin),
          ),
      ];
      for (final it in m.items) {
        recents = [it.name, ...recents.where((n) => n != it.name)].take(6).toList();
      }
      routines = satisfyFood(routines, nowMin, dowOf(now), paused);
    });
  }

  /// Save a food of the user's own and log one serving of it. Saving a name that
  /// already exists replaces it rather than adding a second, identical-looking row
  /// that would split its history in two.
  void addCustomFood(String name, int kcal, {String? date, Meal? meal}) {
    final f = Food(name.trim(), '1 serving', kcal);
    _set(() => customFoods = [f, ...customFoods.where((x) => x.n != f.n)]);
    addEntry(f, 1, date: date, meal: meal);
  }

  void copyYesterday() {
    final now = DateTime.now();
    final today = isoOf(now);
    final yesterday = fromDayNumber(dayNumber(today) - 1);
    final prior = entries.where((e) => e.date == yesterday).toList();
    if (prior.isEmpty) return;
    _set(() {
      entries = [
        ...entries,
        ...prior.map((e) => Entry('${now.microsecondsSinceEpoch}${e.name.hashCode}',
            today, e.name, e.unit, e.qty, e.kcal, e.meal)),
      ];
      routines = satisfyFood(routines, minutesOfDay(now), dowOf(now), paused);
    });
  }

  // ------------------------------------------------------------- weight

  /// One raw weigh-in per day; logging again replaces it rather than double-counting.
  /// [date] fills in a past day; the trend is recomputed from the whole series, so a
  /// late entry lands where it belongs rather than at the end.
  void logWeight(double kg, {String? date}) {
    final today = isoOf(DateTime.now());
    final day = date ?? today;
    _set(() {
      weighIns = [...weighIns.where((w) => w.date != day), WeighIn(day, kg)]
        ..sort((a, b) => a.date.compareTo(b.date));
    });
    // Today's weigh-in is what stands today's reminder down.
    if (day == today && weighAt != null && hydrated) unawaited(syncNotifications());
  }

  void removeWeighIn(String date) {
    _set(() => weighIns = weighIns.where((w) => w.date != date).toList());
    if (weighAt != null && hydrated) unawaited(syncNotifications());
  }

  // ------------------------------------------------------------- weigh-in reminder

  /// Switch the daily weigh-in reminder on at [at] ('HH:MM'), or off with null.
  void setWeighReminder(String? at) {
    _set(() {
      if (at != null && weighAt == null) weighOnSince = isoOf(DateTime.now());
      weighAt = at;
      weighMuted = false;
    });
    if (hydrated) unawaited(syncNotifications());
  }

  /// The user has read the "it switched itself off" note.
  void dismissWeighMuted() => _set(() => weighMuted = false);

  void _checkWeighMute(String today) {
    if (weighAt == null) return;
    final last = weighIns.isEmpty ? null : weighIns.last.date;
    if (!shouldMuteWeighIn(lastWeighIn: last, onSince: weighOnSince, today: today)) return;
    _set(() {
      weighAt = null;
      weighMuted = true;
    });
    if (hydrated) unawaited(syncNotifications());
  }

  // ------------------------------------------------------------- routines

  void tick(String id, String time) => _set(() {
        routines = routines
            .map((r) => r.id == id && !r.done.contains(time)
                ? r.copyWith(done: [...r.done, time]..sort())
                : r)
            .toList();
      });

  void upsertRoutine(Routine r) => _setAndReschedule(() {
        routines = routines.any((x) => x.id == r.id)
            ? routines.map((x) => x.id == r.id ? r : x).toList()
            : [...routines, r];
      });

  void deleteRoutine(String id) =>
      _setAndReschedule(() => routines = routines.where((r) => r.id != id).toList());

  void toggleRoutine(String id) => _setAndReschedule(() {
        final now = DateTime.now();
        routines = routines.map((r) {
          if (r.id != id) return r;
          final resuming = !r.active;
          // Resuming mid-afternoon must not retroactively mark the morning as missed.
          return r.copyWith(
            active: resuming,
            startedDate: resuming ? isoOf(now) : r.startedDate,
            startedMin: resuming ? minutesOfDay(now) : r.startedMin,
          );
        }).toList();
      });

  Routine newRoutine(RoutineType type) {
    final t = templates[type]!;
    final now = DateTime.now();
    return Routine(
      id: '${now.microsecondsSinceEpoch}',
      type: type,
      name: t.name,
      message: t.message,
      times: [...t.times],
      days: [...t.days],
      amountMl: t.amountMl,
      totalDays: 30,
      elapsed: 0,
      active: true,
      done: const [],
      doneYesterday: const [],
      lastRollover: isoOf(now),
      // Tracked from the moment it is created — never retroactively.
      startedDate: isoOf(now),
      startedMin: minutesOfDay(now),
    );
  }

  void pauseFor(int? untilMin) => _setAndReschedule(() => pausedUntilMin = untilMin);

  // ------------------------------------------------------------- settings

  void setQuietHours({String? from, String? to}) => _setAndReschedule(() {
        if (from != null) quietFrom = from;
        if (to != null) quietTo = to;
      });

  /// Wipe everything. There is no account and no backup, so this is the only delete
  /// there can be — and the confirmation lives in the UI, not here.
  Future<void> eraseAll() async {
    _set(() {
      weighIns = [];
      entries = [];
      routines = [];
      recents = [];
      customFoods = [];
      savedMeals = [];
      recipes = [];
      weighAt = null;
      weighMuted = false;
      waterLog = {};
      waterDate = isoOf(DateTime.now());
      manualWaterMl = 0;
      pausedUntilMin = null;
    });
    // Every scheduled alarm belonged to a routine that no longer exists; leaving them
    // armed would have the app pinging about data it has forgotten.
    await syncNotifications();
  }

  /// Ask the OS for notifications — once, the first time a routine exists to need
  /// them. See [notifAsked] for why it is not asked at launch any more.
  ///
  /// Marked AFTER the answer, not before. While the OS prompt is up nothing has been
  /// refused yet, and the Routines screen keys "reminders are switched off" on this
  /// flag — set early, that warning flashed behind the very prompt asking the question.
  Future<void> askForRemindersOnce() async {
    if (notifAsked || _asking) return;
    _asking = true;
    try {
      await Notifications.requestNotifications();
    } finally {
      _asking = false;
      _set(() => notifAsked = true);
    }
  }

  /// A prompt is on screen. Session-only: it guards a double tap, nothing more.
  bool _asking = false;

  void setTheme(ThemeChoice t) => _set(() => theme = t);
  void markTourSeen() => _set(() => tourSeen = true);
  void setProfile(Profile p) => _set(() {
        profile = p;
        // Touching any of it is the confirmation. Nothing else can mark it, because
        // nothing else proves a human looked at the numbers.
        profileSet = true;
      });
  void setQuiet(String from, String to) => _setAndReschedule(() {
        quietFrom = from;
        quietTo = to;
      });
}

/// A taken-back-able action. See [Store.undoable].
class Undo {
  final Store _s;
  final Map<String, dynamic> _before;
  final int _version;
  Undo._(this._s, this._before, this._version);

  /// Whether nothing has happened since, so reverting is still exact.
  bool get live => _s._version == _version;

  /// Put the state back. False — and nothing changed — if something else has been
  /// done since.
  bool revert() => _s._restore(_before, _version);
}
