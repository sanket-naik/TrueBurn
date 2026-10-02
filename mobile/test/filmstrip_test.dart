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

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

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
