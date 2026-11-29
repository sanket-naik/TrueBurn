/// Frame-by-frame renders of the app's motion — for looking at, not for asserting.
///
///   flutter test --dart-define=FILMSTRIP=true test/filmstrip_test.dart
///   python3 tool/filmstrip.py build/filmstrip            # one sheet per scenario
///   FILMSTRIP_ONLY=today_add flutter test --dart-define=FILMSTRIP=true test/filmstrip_test.dart
///
/// Skipped in a plain `flutter test`, so the suite stays fast and needs no fonts.
///
/// WHY THIS EXISTS: `adb exec-out screencap` takes about a second per frame on the
/// emulator, which is longer than every animation in the app — a screenshot shows where
/// a transition ended, never how it moved. A widget test owns the clock: each `pump` is
/// exactly 1/30 s of animation time however long the frame takes to render and encode,
/// so the frames ARE the animation rather than a sample of it. The same idea as
/// Hairline's capture build, without needing a device.
///
/// Real fonts are loaded first (the bundled Inter and Roboto Mono, plus Material Icons
/// from the Flutter SDK). Without them the test renderer draws every glyph as a box and
/// the frames show layout but not design.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:trueburn/core/dates.dart';
import 'package:trueburn/core/types.dart';
import 'package:trueburn/domain/clock.dart';
import 'package:trueburn/domain/foods.dart';
import 'package:trueburn/domain/routine.dart';
import 'package:trueburn/main.dart';
import 'package:trueburn/screens/setup.dart';
import 'package:trueburn/screens/today.dart';
import 'package:trueburn/screens/tour.dart';
import 'package:trueburn/sheets/history.dart';
import 'package:trueburn/sheets/meals.dart';
import 'package:trueburn/domain/meals.dart';
import 'package:trueburn/sheets/sheets.dart';
import 'package:trueburn/store.dart';
import 'package:trueburn/theme.dart';
import 'package:trueburn/widgets/ruler.dart';

const _enabled = bool.fromEnvironment('FILMSTRIP');
const _step = Duration(microseconds: 33333);
final _only = Platform.environment['FILMSTRIP_ONLY'];

Future<void> _loadFonts() async {
  Future<void> family(String name, List<String> files) async {
    final l = FontLoader(name);
    for (final f in files) {
      l.addFont(File(f).readAsBytes().then((b) => ByteData.sublistView(b)));
    }
    await l.load();
  }

  await family('Inter', ['assets/fonts/Inter-Regular.ttf', 'assets/fonts/Inter-SemiBold.ttf']);
  await family('RobotoMono',
      ['assets/fonts/RobotoMono-Regular.ttf', 'assets/fonts/RobotoMono-Bold.ttf']);
  final root = Platform.environment['FLUTTER_ROOT'] ??
      File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
  final icons = '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  if (File(icons).existsSync()) await family('MaterialIcons', [icons]);
}

/// A person three weeks in: enough weigh-ins for a trend, part measured, some food.
Store seeded({bool profile = true, bool food = true, int days = 22}) {
  final s = Store()
    ..tourSeen = true
    ..profileSet = profile
    ..profile = const Profile(
      heightCm: 172,
      birthYear: 1991,
      formulaVariant: FormulaVariant.mifflinMale,
      activityLevel: ActivityLevel.light,
      goal: LoseGoal(0.5),
    );
  final today = dayNumber(isoOf(DateTime.now()));
  s.weighIns = [
    for (var i = days; i >= 0; i--)
      WeighIn(fromDayNumber(today - i), 82.4 - (days - i) * 0.07 + ((i * 37) % 9 - 4) * 0.09),
  ];
  s.entries = [
    for (var d = days; d >= 1; d--)
      for (final e in const [('Masala dosa', 2.0, 168, Meal.breakfast), ('Dal tadka', 1.0, 260, Meal.lunch), ('Chapati', 3.0, 104, Meal.lunch), ('Paneer tikka', 1.0, 420, Meal.dinner), ('Rice', 1.5, 205, Meal.dinner)])
        Entry('$d${e.$1}', fromDayNumber(today - d), e.$1, 'piece', e.$2, (e.$3 * e.$2).round(), e.$4),
    if (food) ...[
      Entry('t1', isoOf(DateTime.now()), 'Masala dosa', 'piece', 2, 336, Meal.breakfast),
      Entry('t2', isoOf(DateTime.now()), 'Filter coffee', 'cup', 1, 90, Meal.breakfast),
      Entry('t3', isoOf(DateTime.now()), 'Dal tadka', 'bowl', 1, 260, Meal.lunch),
    ],
  ];
  return s;
}

/// The whole app as a user meets it after the splash: theme, AppTheme, Shell — and,
/// like TrueBurnApp, rebuilt whenever the store changes. Without that listener a
/// mutation in a scenario changes the data and nothing on screen.
///
/// Built the way main.dart builds it: the palette provided ABOVE the Navigator, so
/// sheets and routes read it live, and following the store's theme so a scenario can
/// switch it mid-flight. [dark] forces dark regardless.
Widget app(Store s, {bool dark = false, Widget? home}) {
  return ListenableBuilder(
    listenable: s,
    builder: (_, _) {
      final isDark = dark || s.theme == ThemeChoice.dark;
      final c = isDark ? darkPalette : lightPalette;
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(c, isDark ? Brightness.dark : Brightness.light),
        builder: (context, child) => AppTheme(c: c, child: child!),
        home: home ?? Shell(s),
      );
    },
  );
}

class Strip {
  final WidgetTester t;
  final String name;
  final GlobalKey _k = GlobalKey();
  int _n = 0;
  late final Directory _dir;
  Strip(this.t, this.name) {
    _dir = Directory('build/filmstrip/$name');
    if (_dir.existsSync()) _dir.deleteSync(recursive: true);
    _dir.createSync(recursive: true);
  }

  Widget wrap(Widget w) => RepaintBoundary(key: _k, child: w);

  Future<void> frame() async {
    final boundary = _k.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await t.runAsync(() async {
      final img = await boundary.toImage(pixelRatio: 1.5);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      File('${_dir.path}/f${(_n++).toString().padLeft(3, '0')}.png')
          .writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  /// A full-resolution still (1080x2400, the emulator's own size) for the Play Store
  /// screenshots — composed into listing images by tool/store_shots.py.
  Future<void> shot(String file) async {
    final boundary = _k.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await t.runAsync(() async {
      final img = await boundary.toImage(pixelRatio: 3);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      final dir = Directory('build/store/raw')..createSync(recursive: true);
      File('${dir.path}/$file.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  /// Let [seconds] of animation pass without recording it. In 1/30 s steps, not one
  /// big pump: a ticker measures from its FIRST tick, so a single `pump(2s)` only
  /// starts every animation and leaves it at zero.
  Future<void> idle(double seconds) async {
    for (var i = 0; i < (seconds * 30).round(); i++) {
      await t.pump(_step);
    }
  }

  /// [seconds] of animation, one frame every 1/30 s.
  Future<void> run(double seconds) async {
    final n = (seconds * 30).round();
    for (var i = 0; i < n; i++) {
      await t.pump(_step);
      await frame();
    }
  }
}

Future<void> scenario(
  String name,
  Future<void> Function(WidgetTester t, Strip s) body,
) async {
  testWidgets(name, (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.runAsync(_loadFonts);
    await body(t, Strip(t, name));
  }, skip: !_enabled || !(_only?.split(',').contains(name) ?? true));
}

/// A believable person about five weeks in, for the Play Store screenshots: measured
/// (not estimated), a steady loss with real day-to-day noise and a few skipped
/// mornings, varied Indian meals, two routines, saved meals and the weigh-in reminder
/// on. Today's weigh-in IS logged: the engine measures over the 28 days ending at the
/// latest weigh-in, so without today's the window is a day short and reads "Part
/// measured". The weigh-in shot removes it again, so its sheet is a save.
Store storeSeed() {
  Food food(String n) => seedFoods.firstWhere((f) => f.n == n);
  final now = DateTime.now();
  final todayIso = isoOf(now);
  final today = dayNumber(todayIso);
  const days = 38;
  double noise(int i) => (((i * 7919) % 17) - 8) * 0.055;

  final s = Store()
    ..tourSeen = true
    ..profileSet = true
    ..notifAsked = true
    ..weighAt = '07:30'
    ..weighOnSince = fromDayNumber(today - 20)
    ..profile = const Profile(
      heightCm: 178,
      birthYear: 1990,
      formulaVariant: FormulaVariant.mifflinMale,
      activityLevel: ActivityLevel.light,
      goal: LoseGoal(0.5),
    );
  s.weighIns = [
    for (var i = days; i >= 0; i--)
      if (i % 9 != 4)
        WeighIn(fromDayNumber(today - i),
            double.parse((83.8 - (days - i) * 0.064 + noise(i)).toStringAsFixed(1))),
  ];

  const breakfasts = [
    [('Masala dosa', 1.0), ('Filter coffee', 1.0)],
    [('Poha', 1.0), ('Masala chai', 1.0)],
    [('Idli', 3.0), ('Sambar', 1.0), ('Filter coffee', 1.0)],
    [('Upma', 1.0), ('Masala chai', 1.0)],
  ];
  const lunches = [
    [('Roti / chapati', 3.0), ('Dal tadka', 1.0), ('Mixed veg sabzi', 1.0)],
    [('Rice, cooked', 1.5), ('Sambar', 1.0), ('Curd / dahi', 1.0)],
    [('Rice, cooked', 1.0), ('Chicken curry', 1.0), ('Roti / chapati', 2.0)],
  ];
  const snacks = [
    [('Banana', 1.0)],
    [('Masala chai', 1.0)],
    <(String, double)>[],
  ];
  const dinners = [
    [('Roti / chapati', 3.0), ('Paneer butter masala', 1.0)],
    [('Rice, cooked', 1.0), ('Dal tadka', 1.0), ('Egg curry', 1.0)],
    [('Roti / chapati', 2.0), ('Chicken curry', 1.0), ('Curd / dahi', 1.0)],
  ];
  var n = 0;
  Entry entry(int day, String name, double qty, Meal meal) {
    final f = food(name);
    return Entry('e${n++}', fromDayNumber(day), f.n, f.u, qty, (f.k * qty).round(), meal);
  }

  s.entries = [
    for (var d = days; d >= 1; d--) ...[
      for (final (nm, q) in breakfasts[d % 4]) entry(today - d, nm, q, Meal.breakfast),
      for (final (nm, q) in lunches[d % 3]) entry(today - d, nm, q, Meal.lunch),
      for (final (nm, q) in snacks[d % 3]) entry(today - d, nm, q, Meal.snack),
      for (final (nm, q) in dinners[(d + 1) % 3]) entry(today - d, nm, q, Meal.dinner),
    ],
    entry(today, 'Masala dosa', 1, Meal.breakfast),
    entry(today, 'Filter coffee', 1, Meal.breakfast),
    entry(today, 'Roti / chapati', 3, Meal.lunch),
    entry(today, 'Dal tadka', 1, Meal.lunch),
    entry(today, 'Mixed veg sabzi', 1, Meal.lunch),
  ];
  s.recents = ['Mixed veg sabzi', 'Dal tadka', 'Roti / chapati', 'Filter coffee', 'Masala dosa'];

  Routine routine(String id, RoutineType type, List<String> done, List<int> week) {
    final t = templates[type]!;
    return Routine(
      id: id,
      type: type,
      name: t.name,
      message: t.message,
      times: [...t.times],
      days: [...t.days],
      amountMl: t.amountMl,
      totalDays: 30,
      elapsed: 20,
      active: true,
      done: done,
      doneYesterday: const [],
      lastRollover: todayIso,
      startedDate: fromDayNumber(today - 20),
      startedMin: 0,
      history: {for (var i = 1; i <= 6; i++) fromDayNumber(today - i): week[i - 1]},
    );
  }

  s.routines = [
    routine('water', RoutineType.water, ['09:00', '11:00', '13:00', '15:00', '17:00'], [6, 5, 6, 4, 6, 5]),
    routine('meals', RoutineType.food, ['08:30', '13:00', '17:00'], [4, 4, 3, 4, 4, 4]),
  ];
  s.waterDate = todayIso;
  s.manualWaterMl = 250;

  MealItem item(String name, double qty) => MealItem.of(food(name), qty);
  s.saveMeal('Lunch box',
      [item('Roti / chapati', 3), item('Dal tadka', 1), item('Mixed veg sabzi', 1)]);
  s.saveMeal('My breakfast', [item('Masala dosa', 1), item('Filter coffee', 1)]);
  return s;
}

/// The status bar and gesture-bar insets of a real phone, so the screens lay out as
/// they do on one; tool/store_shots.py draws the bars into them.
void storeView(WidgetTester t) {
  t.view.padding = const FakeViewPadding(top: 72, bottom: 60);
  t.view.viewPadding = const FakeViewPadding(top: 72, bottom: 60);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // ------------------------------------------------- Play Store screenshots
  //
  //   FILMSTRIP_ONLY=store_1,store_2,store_3,store_4,store_5,store_6,store_7,store_8 \
  //     flutter test --dart-define=FILMSTRIP=true test/filmstrip_test.dart
  //   python3 tool/store_shots.py
  //
  // Must run before 8 pm: after it, Today adds evening-only notices (§ energy card).

  scenario('store_1', (t, f) async {
    storeView(t);
    final s = storeSeed();
    await t.pumpWidget(f.wrap(app(s)));
    await f.idle(2.5);
    await f.shot('1-today');
  });

  scenario('store_2', (t, f) async {
    storeView(t);
    final s = storeSeed();
    s.weighIns = s.weighIns.where((w) => w.date != isoOf(DateTime.now())).toList();
    await t.pumpWidget(f.wrap(app(s)));
    await f.idle(1.5);
    showWeighSheet(t.element(find.byType(TodayScreen)), s);
    await f.idle(1);
    await t.drag(find.byType(Ruler), const Offset(30, 0));
    await f.idle(1.5);
    await f.shot('2-weigh');
  });

  scenario('store_3', (t, f) async {
    storeView(t);
    final s = storeSeed();
    await t.pumpWidget(f.wrap(app(s)));
    await f.idle(1.5);
    showFoodSheet(t.element(find.byType(TodayScreen)), s,
        s.consumedKcal(isoOf(DateTime.now())), s.report().energy.target.kcal,
        meal: Meal.lunch);
    await f.idle(1.2);
    await f.shot('3-meals');
  });

  scenario('store_4', (t, f) async {
    storeView(t);
    final s = storeSeed();
    final d2 = fromDayNumber(dayNumber(isoOf(DateTime.now())) - 4);
    s.entries = s.entries
        .where((e) => !(e.date == d2 && (e.meal == Meal.snack || e.meal == Meal.dinner)))
        .toList();
    await t.pumpWidget(f.wrap(app(s)));
    await f.idle(1.5);
    showHistorySheet(t.element(find.byType(TodayScreen)), s);
    await f.idle(0.8);
    await t.ensureVisible(find.text(dayLabel(d2)));
    await f.idle(0.3);
    await t.tap(find.text(dayLabel(d2)));
    await f.idle(1.2);
    await t.drag(find.text('WEIGHED'), const Offset(0, -250));
    await f.idle(1);
    await f.shot('4-fill');
  });

  scenario('store_5', (t, f) async {
    storeView(t);
    final s = storeSeed();
    await t.pumpWidget(f.wrap(app(s)));
    await f.idle(1.5);
    showRecipeSheet(t.element(find.byType(TodayScreen)), s, initialName: 'Home sambar');
    await f.idle(1);
    final ingredient = find.widgetWithText(TextField, 'Add an ingredient — toor dal, onion, oil…');
    Future<void> own(String name, String kcal) async {
      await t.enterText(ingredient, name);
      await f.idle(0.2);
      await t.enterText(find.widgetWithText(TextField, 'kcal'), kcal);
      await f.idle(0.1);
      await t.tap(find.byTooltip('Add'));
      await f.idle(0.3);
    }
    Future<void> listed(String q) async {
      await t.enterText(ingredient, q);
      await f.idle(0.3);
      await t.tap(find.byIcon(Icons.add_circle_outline_rounded).first);
      await f.idle(0.3);
    }
    await own('Toor dal, raw', '680');
    await listed('tomato');
    await t.tap(find.bySemanticsLabel('More Tomato'));
    await f.idle(0.2);
    await listed('cooking oil');
    await t.tap(find.bySemanticsLabel('More Cooking oil'));
    await f.idle(0.2);
    await own('Onion', '44');
    await t.ensureVisible(find.text('katori'));
    await f.idle(0.2);
    await t.tap(find.text('katori'));
    await f.idle(0.5);
    // To the top, then down until the ingredients lead: every one of them, the
    // portions and the per-portion total — the point of a recipe — all in view.
    // Label upper-cases its text, so the heading is found as it is drawn.
    await t.drag(find.text('IN THE WHOLE POT'), const Offset(0, 1200));
    await f.idle(0.4);
    await t.drag(find.text('IN THE WHOLE POT'), const Offset(0, -196));
    await f.idle(1);
    await f.shot('5-recipe');
  });

  scenario('store_6', (t, f) async {
    storeView(t);
    final s = storeSeed();
    await t.pumpWidget(f.wrap(app(s)));
    await f.idle(1.5);
    showHistorySheet(t.element(find.byType(TodayScreen)), s);
    await f.idle(1.5);
    await f.shot('6-check');
  });

  scenario('store_7', (t, f) async {
    storeView(t);
    final s = storeSeed();
    await t.pumpWidget(f.wrap(app(s)));
    await f.idle(1);
    await t.tap(find.text('Routines'));
    await f.idle(2);
    await f.shot('7-reminders');
  });

  scenario('store_8', (t, f) async {
    storeView(t);
    final s = storeSeed();
    await t.pumpWidget(f.wrap(app(s, dark: true)));
    await f.idle(1);
    await t.drag(find.byType(ListView), const Offset(0, -470));
    await f.idle(2);
    await f.shot('8-dark');
  });

  scenario('today_arrive', (t, f) async {
    final s = seeded();
    await t.pumpWidget(f.wrap(app(s)));
    await f.frame();
    await f.run(1.6);
  });

  scenario('today_add', (t, f) async {
    final s = seeded();
    await t.pumpWidget(f.wrap(app(s)));
    await f.idle(2);
    await f.frame();
    s.addEntry(const Food('Paneer tikka', 'plate', 420), 1);
    await f.run(1.3);
  });

  scenario('today_first', (t, f) async {
    final s = Store()..tourSeen = true;
    await t.pumpWidget(f.wrap(app(s)));
    await f.frame();
    await f.run(1.2);
  });

  scenario('today_dark', (t, f) async {
    final s = seeded();
    await t.pumpWidget(f.wrap(app(s, dark: true)));
    await f.idle(2);
    await f.frame();
    await t.drag(find.byType(ListView), const Offset(0, -700));
    await f.idle(1.5);
    await f.frame();
  });

  // The weigh-in sheet opening, then a fling along the ruler and its landing.
  scenario('weigh', (t, f) async {
    final s = seeded();
    await t.pumpWidget(f.wrap(app(s)));
    await f.idle(1.5);
    // Opened directly: the weight card's Log button sits below the fold, and a lazy
    // list has not built it.
    showWeighSheet(t.element(find.byType(TodayScreen)), s);
    await f.run(0.6);
    final ruler = find.byType(Ruler);
    await t.fling(ruler, const Offset(-160, 0), 900);
    await f.run(1.4);
  });

  // The guided setup: open, a step forward, a choice, and the reveal at the end.
  scenario('setup', (t, f) async {
    final s = seeded(profile: false, days: 3, food: false);
    await t.pumpWidget(f.wrap(app(s)));
    await f.idle(1.5);
    showSetupFlow(t.element(find.byType(TodayScreen)), s);
    await f.run(0.6);
    for (var i = 0; i < 2; i++) {
      await t.tap(find.text('Continue'));
      await f.run(0.45);
    }
    await t.tap(find.text('Female'));
    await f.run(0.4);
    await t.tap(find.text('Continue'));
    await f.run(0.3);
    await t.tap(find.text('Continue'));
    await f.run(0.4);
    await t.tap(find.text('See my target'));
    await f.run(1.6);
  });

  // Switching tabs: the bar's pill slides, the screen fades through.
  scenario('tabs', (t, f) async {
    final s = seeded();
    await t.pumpWidget(f.wrap(app(s)));
    await f.idle(1.5);
    await t.tap(find.text('Routines'));
    await f.run(0.9);
    await t.tap(find.text('Water reminders'));
    await f.run(0.9);
  });

  // The tour: the first picture plays, then a swipe to each of the others.
  scenario('tour', (t, f) async {
    final s = Store();
    await t.pumpWidget(f.wrap(app(s, home: TourScreen(onDone: () {}))));
    await f.frame();
    await f.run(1.8);
    for (var i = 0; i < 3; i++) {
      await t.tap(find.text('Next'));
      await f.run(1.9);
    }
  });

  // The weight chart drawing itself in, then a change of range.
  scenario('chart', (t, f) async {
    final s = seeded(days: 60);
    await t.pumpWidget(f.wrap(app(s)));
    await f.idle(0.3);
    await t.drag(find.byType(ListView), const Offset(0, -560));
    await f.run(1.2);
    await t.tap(find.text('Quarter'));
    await f.run(0.9);
  });

  // The food sheet: open, search, pick, and the quantity step.
  scenario('food', (t, f) async {
    final s = seeded();
    await t.pumpWidget(f.wrap(app(s)));
    await f.idle(1.5);
    showFoodSheet(t.element(find.byType(TodayScreen)), s, s.consumedKcal(isoOf(DateTime.now())), 1704);
    await f.run(0.6);
    await t.enterText(find.byType(TextField).first, 'dal');
    await f.run(0.3);
    await t.tap(find.textContaining('Dal').first);
    await f.run(0.5);
    await t.tap(find.bySemanticsLabel('More'));
    await f.run(0.4);
  });

  // History and Settings, as they look in the new chrome.
  scenario('sheets', (t, f) async {
    final s = seeded();
    await t.pumpWidget(f.wrap(app(s)));
    await f.idle(1.5);
    final ctx = t.element(find.byType(TodayScreen));
    showHistorySheet(ctx, s);
    await f.run(0.6);
    Navigator.of(ctx).pop();
    await f.idle(0.5);
    showSettingsSheet(ctx, s);
    await f.run(0.6);
  });

  // 1.2: filling in a missed day from History.
  scenario('history_fill', (t, f) async {
    final s = seeded();
    final missed = fromDayNumber(dayNumber(isoOf(DateTime.now())) - 2);
    s.entries = s.entries.where((e) => e.date != missed).toList();
    await t.pumpWidget(f.wrap(app(s)));
    await f.idle(1.5);
    showHistorySheet(t.element(find.byType(TodayScreen)), s);
    await f.run(0.6);
    await t.ensureVisible(find.text(dayLabel(missed)));
    await f.run(0.3);
    await t.tap(find.text(dayLabel(missed)));
    await f.run(0.7);
    await t.tap(find.byTooltip('Add to dinner'));
    await f.run(0.6);
    await t.enterText(find.byType(TextField).first, 'rajma');
    await f.run(0.2);
    await t.tap(find.text('Rajma').first);
    await f.run(0.5);
    await t.tap(find.textContaining('kcal').last);
    await f.run(0.9);
  });

  // 1.2: building a recipe from ingredients, then logging a portion of it.
  scenario('recipe', (t, f) async {
    final s = seeded();
    await t.pumpWidget(f.wrap(app(s)));
    await f.idle(1.5);
    showFoodSheet(t.element(find.byType(TodayScreen)), s, 686, 1704);
    await f.run(0.5);
    await t.tap(find.text('Add your own food'));
    await f.run(0.4);
    await t.tap(find.text('Build a recipe'));
    await f.run(0.6);
    // Found by hint: the sheets underneath have text fields of their own, and an index
    // into "every TextField" types into whichever sheet happens to come first.
    final name = find.widgetWithText(TextField, "Amma's sambar");
    final ingredient = find.widgetWithText(TextField, 'Add an ingredient — toor dal, onion, oil…');
    await t.enterText(name, 'Home sambar');
    for (final q in const ['dal tadka', 'olive', 'onion']) {
      await t.enterText(ingredient, q);
      await f.run(0.25);
      if (q != 'onion') {
        await t.tap(find.byIcon(Icons.add_circle_outline_rounded).first);
        await f.run(0.3);
      }
    }
    await t.enterText(find.widgetWithText(TextField, 'kcal'), '44');
    await f.run(0.1);
    await t.tap(find.byTooltip('Add'));
    await f.run(0.4);
    await t.tap(find.text('Save recipe'));
    await f.run(0.8);
  });

  // 1.2: keeping today's breakfast as a saved meal, and finding it again.
  scenario('saved_meal', (t, f) async {
    final s = seeded();
    await t.pumpWidget(f.wrap(app(s)));
    await f.idle(1.5);
    final ctx = t.element(find.byType(TodayScreen));
    final b = s.entries.where((e) => e.date == isoOf(DateTime.now()) && e.meal == Meal.breakfast).toList();
    showSaveMealSheet(ctx, s, [for (final e in b) MealItem(e.name, e.unit, e.qty, e.kcal)],
        suggested: 'My breakfast');
    await f.run(0.6);
    await t.tap(find.text('Save meal'));
    await f.run(0.6);
    showFoodSheet(ctx, s, 686, 1704);
    await f.run(0.6);
    await t.tap(find.text('My breakfast'));
    await f.run(0.6);
  });

  // 1.2: the weigh-in reminder from the weight card, and its Settings group.
  scenario('reminder', (t, f) async {
    final s = seeded();
    await t.pumpWidget(f.wrap(app(s)));
    await f.idle(0.5);
    await t.drag(find.byType(ListView), const Offset(0, -900));
    await f.idle(1.2);
    await f.frame();
    await t.tap(find.text('Remind me to weigh in each morning'));
    await f.run(0.8);
    showSettingsSheet(t.element(find.byType(TodayScreen)), s, focusWeighIn: true);
    await f.run(1.6);
  });

  // Phone report: switching theme with Settings open left the sheet in the old
  // colours, and its text fields turned light-on-light.
  scenario('theme_switch', (t, f) async {
    final s = seeded();
    await t.pumpWidget(f.wrap(app(s)));
    await f.idle(1.5);
    showSettingsSheet(t.element(find.byType(TodayScreen)), s, focusAbout: true);
    await f.run(0.8);
    s.setTheme(ThemeChoice.dark);
    await f.run(0.5);
    s.setTheme(ThemeChoice.light);
    await f.run(0.5);
  });

  // Phone report: half a swipe on the intro left the old picture at the edge.
  scenario('tour_swipe', (t, f) async {
    final s = Store();
    await t.pumpWidget(f.wrap(app(s, home: TourScreen(onDone: () {}))));
    await f.idle(2);
    final g = await t.startGesture(const Offset(300, 500));
    for (var i = 0; i < 6; i++) {
      await g.moveBy(const Offset(-30, 0));
      await f.run(1 / 30);
    }
    await g.up();
    await f.run(0.9);
  });

  // Phone report: the selected tab's pill sat through its label. Large text made it
  // worse, so this runs at 1.3x.
  scenario('nav_bigtext', (t, f) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final s = seeded();
    await t.pumpWidget(f.wrap(app(s)));
    await f.idle(1.5);
    await f.frame();
    await t.tap(find.text('Routines'));
    await f.run(0.6);
  });

  scenario('today_estimating', (t, f) async {
    final s = seeded(profile: false, days: 3, food: false);
    await t.pumpWidget(f.wrap(app(s)));
    await f.idle(2);
    await f.frame();
  });
}
