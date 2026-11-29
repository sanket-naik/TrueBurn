/// 1.3.0: help, feedback and the tour from Settings. The hand-offs end in another app,
/// so what is proven here is everything up to the edge: what is asked for, what the
/// draft contains, and what the user is told when nothing opens.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:trueburn/core/dates.dart';
import 'package:trueburn/core/tdee.dart';
import 'package:trueburn/core/types.dart';
import 'package:trueburn/domain/clock.dart';
import 'package:trueburn/domain/help.dart';
import 'package:trueburn/screens/today.dart';
import 'package:trueburn/screens/tour.dart';
import 'package:trueburn/sheets/help.dart';
import 'package:trueburn/sheets/sheets.dart';
import 'package:trueburn/store.dart';
import 'package:trueburn/theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // The real faces: the test default draws every glyph as a full square, which overflows
  // rows that fit on any phone.
  setUpAll(() async {
    for (final (family, files) in [
      ('Inter', ['Inter-Regular', 'Inter-SemiBold']),
      ('RobotoMono', ['RobotoMono-Regular', 'RobotoMono-Bold']),
    ]) {
      final loader = FontLoader(family);
      for (final f in files) {
        loader.addFont(rootBundle.load('assets/fonts/$f.ttf'));
      }
      await loader.load();
    }
  });

  group('feedback draft', () {
    test('carries the version and device where the sender can see and delete them', () {
      final d = feedbackDraft(version: '1.3.0', device: 'Google Pixel 7', os: 'Android 15');
      expect(d.subject, 'TrueBurn 1.3.0 feedback');
      expect(d.body, contains('TrueBurn 1.3.0 · Google Pixel 7 · Android 15'));
      expect(d.body, contains('delete it if you like'));
    });

    test('with nothing known there is no empty footer', () {
      final d = feedbackDraft();
      expect(d.subject, 'TrueBurn feedback');
      expect(d.body, isNot(contains('—')));
    });
  });

  group('help', () {
    test('the answer about Estimated quotes the engine, not a copy of it', () {
      final a = helpTopics.first.answer;
      expect(a, contains('$minSpanDays days'));
      expect(a, contains('${(minCoverage * 100).round()}%'));
    });

    test('every question has an answer', () {
      expect(helpTopics.map((t) => t.question).toSet().length, helpTopics.length);
      for (final t in helpTopics) {
        expect(t.answer.length, greaterThan(40), reason: t.question);
      }
    });
  });

  group('on screen', () {
    /// A small phone at large text: the combination the layout is most likely to break on.
    Future<BuildContext> host(WidgetTester t) async {
      t.view.physicalSize = const Size(360, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(lightPalette, Brightness.light),
        builder: (ctx, child) => MediaQuery(
          data: MediaQuery.of(ctx).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: AppTheme(c: lightPalette, child: child!),
        ),
        home: const Scaffold(body: SizedBox()),
      ));
      return t.element(find.byType(Scaffold));
    }

    testWidgets('one answer open at a time, and it fits', (t) async {
      showHelpSheet(await host(t));
      await t.pumpAndSettle();
      expect(find.text(helpTopics[0].answer), findsNothing);
      await t.tap(find.text(helpTopics[0].question));
      await t.pumpAndSettle();
      expect(find.text(helpTopics[0].answer), findsOneWidget);
      await t.ensureVisible(find.text(helpTopics[1].question));
      await t.tap(find.text(helpTopics[1].question));
      await t.pumpAndSettle();
      expect(find.text(helpTopics[0].answer), findsNothing);
      expect(find.text(helpTopics[1].answer), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('the replayed tour closes back to where it was opened', (t) async {
      replayTour(await host(t));
      await t.pump();
      await t.pump(const Duration(seconds: 3));
      expect(find.byType(TourScreen), findsOneWidget);
      expect(find.text('Skip'), findsNothing);
      for (var i = 1; i < tourPages.length; i++) {
        await t.tap(find.text('Next'));
        await t.pump();
        await t.pump(const Duration(seconds: 3));
      }
      expect(find.text('Finish'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.tap(find.text('Close'));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.byType(TourScreen), findsNothing);
    });

    testWidgets('a break of more than a week asks for a weigh-in instead of showing zeros',
        (t) async {
      final s = Store()..tourSeen = true;
      String ago(int n) => fromDayNumber(dayNumber(isoOf(DateTime.now())) - n);
      s.weighIns = [WeighIn(ago(52), 80), WeighIn(ago(50), 80.4)];
      s.profileSet = true;
      final ctx = await host(t);
      Navigator.of(ctx).push(MaterialPageRoute<void>(
          builder: (_) => Scaffold(body: TodayScreen(s))));
      await t.pump();
      await t.pump(const Duration(seconds: 3));
      expect(find.textContaining('50 days ago'), findsOneWidget);
      expect(find.text('Log your weight'), findsOneWidget);
      expect(find.text('0.0'), findsNothing);
      expect(find.text('BURN'), findsNothing);
      expect(t.takeException(), isNull);

      // Six days is inside the engine's week: the ordinary screen.
      final recent = Store()
        ..tourSeen = true
        ..profileSet = true
        ..weighIns = [WeighIn(ago(8), 80), WeighIn(ago(6), 80.4)];
      Navigator.of(ctx).pushReplacement(MaterialPageRoute<void>(
          builder: (_) => Scaffold(body: TodayScreen(recent))));
      await t.pump();
      await t.pump(const Duration(seconds: 3));
      expect(find.text('Log your weight'), findsNothing);
      expect(find.text('BURN'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('Help is last but for Your data, and one tap away from the top', (t) async {
      showSettingsSheet(await host(t), Store());
      await t.pumpAndSettle();
      expect(find.text('HELP AND FEEDBACK').hitTestable(), findsNothing);
      expect(
        t.getTopLeft(find.text('HELP AND FEEDBACK')).dy,
        inExclusiveRange(
          t.getTopLeft(find.text('QUIET HOURS')).dy,
          t.getTopLeft(find.text('YOUR DATA')).dy,
        ),
      );
      await t.tap(find.text('Help'));
      await t.pumpAndSettle();
      expect(find.text('HELP AND FEEDBACK').hitTestable(), findsOneWidget);
      expect(find.text('Common questions').hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });
}
