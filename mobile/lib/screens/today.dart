import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../core/dates.dart';
import '../core/report.dart';
import '../core/targets.dart';
import '../core/tdee.dart';
import '../core/weight_trend.dart';
import '../domain/clock.dart';
import '../domain/foods.dart';
import '../domain/insights.dart';
import '../sheets/history.dart';
import '../sheets/meals.dart';
import '../sheets/sheets.dart';
import '../splash.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/charts.dart';
import '../widgets/energy_ring.dart';
import '../widgets/entry_row.dart';
import '../widgets/motion.dart';
import '../widgets/primitives.dart';
import 'setup.dart';
part 'today_paint.dart';

const measureFrom = 12;
const measureFull = 28;

enum Range { month, quarter, year }

const rangeDays = {Range.month: 30, Range.quarter: 90, Range.year: 365};

class TodayScreen extends StatefulWidget {
  final Store store;
  const TodayScreen(this.store, {super.key});

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec', //
];

String _dateLine(DateTime d) =>
    '${dowShort[d.weekday % 7]} ${d.day} ${_months[d.month - 1]}';

String _litres(num ml) => (ml / 1000).toStringAsFixed(2);

class _TodayScreenState extends State<TodayScreen> {
  Range _range = Range.month;

  /// Whether the "how is this worked out" explanation under the ring is open.
  ///
  /// It used to be always open — a grey paragraph inside the hero card, every visit,
  /// restating something the chip already says in one word. The first read is worth
  /// having; the fiftieth is clutter. Closed by default, one tap away.
  bool _why = false;

  Store get s => widget.store;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final report = s.report();
    final cards = !s.hasWeight ? _firstRun(c) : _normal(c, report);

    return StaggerScope(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 36),
        children: [
          Entrance(index: 0, child: _header(c)),
          const SizedBox(height: 10),
          for (var i = 0; i < cards.length; i++) ...[
            if (i > 0) const SizedBox(height: 14),
            Entrance(index: i + 1, child: cards[i]),
          ],
        ],
      ),
    );
  }

  Widget _header(Palette c) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Today', style: screenTitle(c)),
            const SizedBox(height: 1),
            // The date is the control that opens history (§5.4). It already answers
            // "which day am I looking at", so making it pressable adds the feature
            // without adding a third tab. The chart icon beside Settings is the
            // discoverable door to the same place.
            Semantics(
              button: true,
              label: 'Open history',
              child: InkWell(
                onTap: () => showHistorySheet(context, s),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(_dateLine(DateTime.now()).toUpperCase(), style: labelStyle(c)),
                    const SizedBox(width: 3),
                    Icon(Icons.expand_more_rounded, size: 15, color: c.ink3),
                  ]),
                ),
              ),
            ),
          ]),
        ),
        _roundIcon(c, Icons.insights_rounded, 'History', () => showHistorySheet(context, s)),
        const SizedBox(width: 8),
        _roundIcon(c, Icons.tune_rounded, 'Settings',
            () => showSettingsSheet(context, s).then((_) => setState(() {}))),
      ]);

  Widget _roundIcon(Palette c, IconData icon, String tip, VoidCallback onTap) => Semantics(
        button: true,
        label: tip,
        child: Pressable(
          onTap: onTap,
          scale: 0.9,
          child: Container(
            width: 42,
            height: 42,
            margin: const EdgeInsets.only(top: 4),
            decoration: BoxDecoration(
              color: c.surface,
              shape: BoxShape.circle,
              border: c.dark ? Border.all(color: c.line) : null,
              boxShadow: cardShadow(c, lift: 0.6),
            ),
            child: Icon(icon, size: 20, color: c.ink2),
          ),
        ),
      );

  // ------------------------------------------------------------- first run
  //
  // A dashboard of zeros is the obvious design and the wrong one: it shows nothing,
  // promises nothing, and leaves the user to invent their own reason to return. So the
  // first screen is a promise with one action under it.
  List<Widget> _firstRun(Palette c) => [
        Panel(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const _Ember(size: 46),
              const SizedBox(width: 10),
              Expanded(child: Label('Welcome', color: c.accent)),
            ]),
            const SizedBox(height: 14),
            Text('Weigh yourself.\nThat is the whole of today.',
                style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w600,
                    color: c.ink,
                    height: 1.22,
                    letterSpacing: -0.5)),
            const SizedBox(height: 18),
            for (final (i, step) in const [
              ('Today', 'One weigh-in. Five seconds, and the app has what it needs to start.'),
              ('This week', 'Log roughly what you eat. Rough is fine — it only has to be consistent.'),
              ('Week three', 'TrueBurn stops estimating and tells you what you actually burn.'),
            ].indexed)
              _TimelineStep(index: i, title: step.$1, body: step.$2, last: i == 2),
            const SizedBox(height: 6),
            PrimaryButton('Log your first weight',
                icon: Icons.monitor_weight_outlined,
                onTap: () => showWeighSheet(context, s).then((_) async {
                      // The weigh-in is what makes a target appear, so it is also the
                      // first moment the placeholder height and age start doing damage.
                      // Asking here costs one short flow on day one and saves a target
                      // that was wrong from the beginning.
                      if (mounted && s.hasWeight && !s.profileSet) {
                        await showSetupFlow(context, s);
                      }
                      if (mounted) setState(() {});
                    })),
            const SizedBox(height: 12),
            Row(children: [
              Icon(Icons.lock_outline_rounded, size: 14, color: c.ink3),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'No account, and nothing is sent to us. Food and water need no setup.',
                  style: sans(c, size: 12, color: c.ink3),
                ),
              ),
            ]),
          ]),
        ),
        _foodCard(c, 0, null),
        _waterCard(c, 2500),
      ];

  // ------------------------------------------------------------- normal
  List<Widget> _normal(Palette c, DailyReport report) {
    final drift = s.drift();
    final tdee = report.energy.tdee;
    final target = report.energy.target.kcal;
    final consumed = s.consumedKcal(report.date);
    final trend = weightTrend(s.weighIns);
    final spanDays = trend.length >= 2 ? trend.last.day - trend.first.day : 0;

    // A week without a weigh-in and the engine declines to say anything about today,
    // rightly (see `trendAt`). The cards below would then draw that silence as figures
    // — burn 0, weight 0.0 kg, "That 0 kcal" — so whoever came back after a break met
    // an app that looked broken, with nothing on it saying what it needed.
    if (report.weight.trend == null) {
      return [
        _returnCard(c, trend.last, report.date),
        _weightCard(c, trend, report),
        _foodCard(c, consumed, null),
        _waterCard(c, report.water.targetMl ?? 2500),
      ];
    }

    return [
      _energyCard(c, tdee, target, consumed, spanDays),
      // Everything in the ring is computed from a height and an age the user has never
      // seen. 175 cm and born 1994 are placeholders that exist so the app can show a
      // number on day one — but Mifflin–St Jeor is *made* of height, age and sex, so
      // for anyone else the expenditure, and the target under it, describes a
      // stranger. Estimating is fine and is labelled; estimating from invented inputs
      // without saying so is not.
      if (!s.profileSet) _profileCard(c, tdee),
      if (spanDays < measureFull) _learningCard(c, tdee, spanDays),
      if (drift.kind != DriftKind.none) _driftCard(c, drift),
      _weightCard(c, trend, report),
      _foodCard(c, consumed, target),
      _waterCard(c, report.water.targetMl ?? 2500),
    ];
  }

  /// Back after a gap. States what is missing and what brings it back, and says nothing
  /// about the gap itself (§6 rule 4) beyond the date it needs to make sense.
  Widget _returnCard(Palette c, TrendPoint last, String today) {
    final ago = dayNumber(today) - last.day;
    return Panel(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Label('Welcome back', color: c.accent),
        const SizedBox(height: 10),
        Text('One weigh-in picks\nthis up again.',
            style: TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.w600,
                color: c.ink,
                height: 1.22,
                letterSpacing: -0.5)),
        const SizedBox(height: 12),
        Text(
          'Your last weigh-in was $ago days ago, which is too old to set today\u2019s '
          'target from. Log one and your target returns straight away. Everything you '
          'logged before is still here.',
          style: sans(c, size: 13.5, color: c.ink2).copyWith(height: 1.45),
        ),
        const SizedBox(height: 16),
        PrimaryButton('Log your weight',
            icon: Icons.monitor_weight_outlined, onTap: _logWeight),
      ]),
    );
  }

  Widget _energyCard(Palette c, TdeeResult tdee, double? target, int consumed, int spanDays) {
    final chipLabel = switch (tdee.mode) {
      TdeeMode.measured => 'Measured',
      TdeeMode.blended => 'Part measured',
      TdeeMode.formula => 'Estimated',
    };

    // `.abs()` on the headline used to hide the sign, so 720 kcal *over* read exactly
    // like 720 kcal *left*. The ring now says it twice over: the label flips to
    // "over by" and the arc laps in amber.
    final over = target != null && consumed > target;

    // Under-eating is the other way to get today wrong: 400 kcal and 1700 kcal both
    // read as an encouraging amount "left to eat". The line is the safety floor the
    // target itself is clamped to, so the warning and the rule agree by construction.
    //
    // Only late in the day, and only once something is logged. Before evening everyone
    // is under the floor, and an empty log is a logging gap — which the food card
    // already asks about — not evidence that anyone skipped meals.
    final floor = intakeFloor(s.profile.formulaVariant);
    final under =
        target != null && consumed > 0 && consumed < floor && DateTime.now().hour >= 20;

    return Panel(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
      borderColor: (over || under) ? c.warn.withValues(alpha: 0.5) : null,
      child: Column(children: [
        // Centred over the ring it qualifies: the chip says what KIND of number the
        // ring holds, so it belongs with the ring rather than in a corner.
        StateChip(chipLabel, measured: tdee.mode != TdeeMode.formula),
        const SizedBox(height: 6),
        if (target != null)
          EnergyRing(eaten: consumed, target: target)
        else
          const SizedBox(height: 120, child: Center(child: Num('—', size: 44))),
        const SizedBox(height: 14),
        IntrinsicHeight(
          child: Row(children: [
            _stat(c, 'Eaten', consumed.toDouble(), c.accent),
            VerticalDivider(color: c.line, width: 1, thickness: 1),
            _stat(c, 'Burn', tdee.kcal,
                tdee.mode == TdeeMode.formula ? c.warn : c.accentHi),
            VerticalDivider(color: c.line, width: 1, thickness: 1),
            _stat(c, 'Target', target ?? 0, c.ink3),
          ]),
        ),
        if (target != null) ...[
          const SizedBox(height: 16),
          // Full width, under the figures it changes, filled: the one thing the screen
          // is asking you to do should look like the answer rather than a footnote.
          PrimaryButton(
            'Add food',
            icon: Icons.add_rounded,
            onTap: () =>
                showFoodSheet(context, s, consumed, target).then((_) => setState(() {})),
          ),
        ],
        SmoothReveal(
          visible: under,
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Notice(
              'Only $consumed kcal logged today — under the ${floor.round()} kcal floor '
              'TrueBurn will not set a target below. If you ate more than this, the log '
              'is missing it, and the measurement drifts with it.',
              tone: 'warn',
            ),
          ),
        ),
        const SizedBox(height: 4),
        InkWell(
          onTap: () => setState(() => _why = !_why),
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.info_outline_rounded, size: 15, color: c.ink3),
              const SizedBox(width: 6),
              Text('How this is worked out', style: sans(c, size: 12.5, color: c.ink2)),
              const SizedBox(width: 2),
              AnimatedRotation(
                turns: _why ? 0.5 : 0,
                duration: motion(context, Dur.base),
                curve: Ease.standard,
                child: Icon(Icons.expand_more_rounded, size: 17, color: c.ink3),
              ),
            ]),
          ),
        ),
        SmoothReveal(
          visible: _why,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Notice(switch (tdee.mode) {
              TdeeMode.measured =>
                'Your expenditure is ${tdee.kcal.round()} kcal, measured from your last '
                    '$measureFull days rather than estimated from your height and weight. '
                    'Your target is that, minus the deficit your goal asks for.',
              TdeeMode.blended =>
                'Your expenditure is ${tdee.kcal.round()} kcal — part measured from your '
                    '$spanDays days of data, part still the starting estimate. It leans '
                    'further on your own numbers each day.',
              TdeeMode.formula =>
                'Your expenditure is ${tdee.kcal.round()} kcal, estimated from your height '
                    'and weight. TrueBurn needs about $measureFrom days between weigh-ins '
                    'before it can start measuring.',
            }),
          ),
        ),
      ]),
    );
  }

  Widget _stat(Palette c, String label, double v, Color dot) => Expanded(
        child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
            const SizedBox(width: 5),
            Text(label.toUpperCase(), style: labelStyle(c)),
          ]),
          const SizedBox(height: 5),
          AnimatedNumber(
            v,
            from: 0,
            duration: Dur.hero,
            format: (x) => v <= 0 && label == 'Target' ? '—' : x.round().toString(),
            style: display(c, size: 20),
          ),
        ]),
      );

  Widget _profileCard(Palette c, TdeeResult tdee) => Panel(
        borderColor: c.warn.withValues(alpha: 0.45),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CardHeader(
            icon: Icons.person_outline_rounded,
            tone: c.warn,
            title: 'This is not your body yet',
            subtitle:
                Text('About 30 seconds to fix', style: sans(c, size: 12, color: c.warn)),
          ),
          const SizedBox(height: 12),
          Text(
            'That ${tdee.kcal.round()} kcal is worked out from a placeholder '
            '${s.profile.heightCm.round()} cm, born ${s.profile.birthYear} — not from you. '
            'Height, age and sex are the whole starting formula, so until they are '
            'yours the target describes someone else.',
            style: sans(c, size: 13, color: c.ink2).copyWith(height: 1.45),
          ),
          const SizedBox(height: 14),
          PrimaryButton(
            'Make it mine',
            icon: Icons.auto_awesome_rounded,
            onTap: () => showSetupFlow(context, s).then((_) => setState(() {})),
          ),
        ]),
      );

  Widget _learningCard(Palette c, TdeeResult tdee, int spanDays) => Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Expanded(child: Label('Measuring your burn')),
            const SizedBox(width: 8),
            Text.rich(TextSpan(children: [
              TextSpan(text: 'day ', style: sans(c, size: 12, color: c.ink3)),
              TextSpan(text: '$spanDays', style: mono(c, size: 12.5, color: c.ink)),
              TextSpan(text: ' of $measureFull', style: sans(c, size: 12, color: c.ink3)),
            ])),
          ]),
          const SizedBox(height: 14),
          _Journey(span: spanDays, from: measureFrom, full: measureFull),
          const SizedBox(height: 12),
          // Keyed off the engine's own mode, not a threshold compare: at a 12-day span
          // confidence is exactly zero, so `spanDays >= 12` would claim measuring had
          // started while the chip above still correctly reads "Estimated".
          Text(
            tdee.mode == TdeeMode.formula
                ? 'Until day $measureFrom your target comes from a population formula, '
                    'which is ±10–15% off for any given person.'
                : 'Measuring has started. Your target leans further on your own data '
                    'each day until day $measureFull.',
            style: sans(c, size: 12.5, color: c.ink2).copyWith(height: 1.45),
          ),
        ]),
      );

  /// The one thing TrueBurn can say that a calorie counter cannot.
  ///
  /// It is the only app holding both numbers — what the food log predicted, and what the
  /// scale actually did — so it is the only one that can notice they disagree. §10.5
  /// documents the failure this catches: intake that is systematically under-recorded
  /// biases the measurement downward and makes the app over-restrict, quietly, for as
  /// long as nobody notices.
  ///
  /// Worded as an observation about the *log*, never about the person. §6 rule 4 rules
  /// out the guilt framing, and it would be wrong anyway — under-recording is the normal
  /// human default, not a character flaw, and the fix is mechanical.
  Widget _driftCard(Palette c, LogDrift drift) {
    final under = drift.kind == DriftKind.underLogging;
    final pct = (drift.share * 100).round();
    final kcal = drift.kcalPerDay.round();

    return Panel(
      borderColor: c.warn.withValues(alpha: 0.45),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CardHeader(
          icon: Icons.compare_arrows_rounded,
          tone: c.warn,
          title: under ? 'Burn is lower than expected' : 'Burn is higher than expected',
          subtitle: Text('$pct% ${under ? 'below' : 'above'} the formula',
              style: sans(c, size: 12, color: c.warn)),
        ),
        const SizedBox(height: 12),
        Text(
          under
              ? 'Your measured burn is about $kcal kcal a day below what your height, '
                  'weight and age predict — $pct% lower.'
              : 'Your measured burn is about $kcal kcal a day above what your height, '
                  'weight and age predict — $pct% higher.',
          style: sans(c, size: 13.5, color: c.ink).copyWith(height: 1.45),
        ),
        const SizedBox(height: 10),
        Text(
          under
              ? 'A gap that size almost always means food is going unrecorded — oils, '
                  'drinks and the bites that never feel like a meal. That is the normal '
                  'human default, not a failing. It matters because TrueBurn measures '
                  'your burn from what you log, so the gap makes your target stricter '
                  'than it needs to be.'
              : 'That can simply be a fast metabolism or an active job, in which case '
                  'nothing is wrong. It can also mean portions were logged larger than '
                  'they were.',
          style: sans(c, size: 12.5, color: c.ink3).copyWith(height: 1.45),
        ),
      ]),
    );
  }

  Future<void> _logWeight() => showWeighSheet(context, s).then((_) {
        if (mounted) setState(() {});
      });

  /// The weigh-in is the input the whole measurement is built on, so the way to be
  /// reminded of it lives on its own card — one tap, at a sensible morning time, with
  /// the time changeable in Settings.
  Widget _reminderRow(Palette c) {
    if (s.weighMuted) {
      // §7.1: a reminder that switches itself off says that it did.
      return Container(
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.fromLTRB(13, 11, 6, 6),
        decoration: BoxDecoration(color: c.sunken, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            'The weigh-in reminder went quiet: a week passed without a weigh-in, so it '
            'stopped asking rather than keep on.',
            style: sans(c, size: 12.5, color: c.ink2),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(
              onPressed: () => setState(s.dismissWeighMuted),
              child: Text('OK', style: sans(c, size: 13, color: c.ink3)),
            ),
            TextButton(
              onPressed: _remindMe,
              child: Text('Turn it back on',
                  style: sans(c, size: 13, color: c.accent, weight: FontWeight.w600)),
            ),
          ]),
        ]),
      );
    }
    final at = s.weighAt;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: at == null
            ? _remindMe
            : () => showSettingsSheet(context, s, focusWeighIn: true)
                .then((_) => setState(() {})),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Icon(
              at == null ? Icons.notifications_none_rounded : Icons.notifications_active_rounded,
              size: 17,
              color: c.accent,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                at == null
                    ? 'Remind me to weigh in each morning'
                    : 'Reminder at ${ampm(at)} · skipped once you have weighed in',
                style: sans(c,
                    size: 12.5,
                    color: at == null ? c.accent : c.ink3,
                    weight: at == null ? FontWeight.w600 : null),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  void _remindMe() {
    final u = s.undoable(() => s.setWeighReminder('07:30'));
    Haptics.success();
    setState(() {});
    showUndo(context, 'Weigh-in reminder on · 7:30 am', u.revert,
        icon: Icons.notifications_active_rounded);
    s.askForRemindersOnce();
  }

  Widget _weightCard(Palette c, List<TrendPoint> trend, DailyReport report) {
    // With no figure for today, the last one there was — dated below, never passed off
    // as current. It used to fall back to 0.0 kg.
    final stale = report.weight.trend == null;
    final kg = report.weight.trend ?? trend.lastOrNull?.trend;
    final logButton = Pill('Log', tone: c.accent, onTap: _logWeight);

    // One weigh-in cannot produce a trend, and an empty chart slot reads as a component
    // that failed rather than as "not yet". Say what is missing and why.
    if (trend.length < 2) {
      return Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CardHeader(
            icon: Icons.monitor_weight_outlined,
            title: 'Weight',
            subtitle: Text(
                stale && trend.isNotEmpty
                    ? 'As of ${dayLabel(trend.last.date)}'
                    : 'Trend from the second weigh-in',
                style: sans(c, size: 12, color: c.ink3)),
            trailing: logButton,
          ),
          const SizedBox(height: 16),
          Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                AnimatedNumber(kg ?? 0,
                    from: 0,
                    duration: Dur.hero,
                    format: (v) => kg == null ? '—' : v.toStringAsFixed(1),
                    style: display(c, size: 36)),
                const SizedBox(width: 6),
                Text('kg', style: sans(c, size: 14, color: c.ink3)),
              ]),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: Container(height: 2, color: c.line)),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 8),
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle),
            ),
            Expanded(
              child: CustomPaint(
                size: const Size(double.infinity, 2),
                painter: _DashPainter(c.line),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          Text(
            'One more weigh-in and the trend line starts. Daily weight swings a kilo or '
            'two on water alone, so TrueBurn reads the trend rather than the number — and '
            'it needs at least two points to draw one.',
            style: sans(c, size: 12.5, color: c.ink3),
          ),
          _reminderRow(c),
        ]),
      );
    }

    final days = math.min(rangeDays[_range]!, trend.length);
    final slice = trend.sublist(math.max(0, trend.length - days));
    final delta = slice.last.trend - slice.first.trend;
    final spanDays = slice.last.day - slice.first.day;
    final weeks = math.max(1, spanDays / 7);
    // Zero is not a gain. Only colour it once there is a direction worth naming.
    final flat = delta.abs() < 0.05;
    final tone = flat ? c.ink2 : (delta < 0 ? c.accent : c.warn);

    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CardHeader(
          icon: Icons.monitor_weight_outlined,
          title: 'Weight',
          subtitle: Text(
              stale ? 'As of ${dayLabel(trend.last.date)}' : 'The trend, not the scale',
              style: sans(c, size: 12, color: c.ink3)),
          trailing: logButton,
        ),
        const SizedBox(height: 16),
        // Side by side, or stacked when they do not fit: at large text on a narrow phone
        // the change ran off the edge of the card.
        SizedBox(
          width: double.infinity,
          child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
          Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                AnimatedNumber(kg ?? 0,
                    from: (kg ?? 0) - 1.5,
                    duration: Dur.hero,
                    format: (v) => v.toStringAsFixed(1),
                    style: display(c, size: 36)),
                const SizedBox(width: 5),
                Text('kg', style: sans(c, size: 14, color: c.ink3)),
              ]),
          AnimatedSwitcher(
            duration: motion(context, Dur.base),
            child: Container(
              key: ValueKey('$_range${delta.toStringAsFixed(1)}'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Color.alphaBlend(tone.withValues(alpha: 0.11), c.surface),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (!flat) ...[
                  Icon(delta < 0 ? Icons.south_east_rounded : Icons.north_east_rounded,
                      size: 14, color: tone),
                  const SizedBox(width: 3),
                ],
                Text(
                  '${flat ? '' : (delta < 0 ? '−' : '+')}${delta.abs().toStringAsFixed(1)} kg'
                  '${flat ? '' : ' · ${(delta.abs() / weeks).toStringAsFixed(2)}/wk'}',
                  style: mono(c, size: 12, color: tone, weight: FontWeight.w700),
                ),
              ]),
            ),
          ),
        ]),
        ),
        const SizedBox(height: 2),
        Text('over ${spanDays == 1 ? '1 day' : '$spanDays days'}',
            style: sans(c, size: 12, color: c.ink3)),
        const SizedBox(height: 14),
        TrendChart(points: trend, days: rangeDays[_range]!),
        const SizedBox(height: 12),
        SegControl<Range>(
          compact: true,
          value: _range,
          onChanged: (v) => setState(() => _range = v),
          options: const [
            (Range.month, 'Month'),
            (Range.quarter, 'Quarter'),
            (Range.year, 'Year'),
          ],
        ),
        _reminderRow(c),
      ]),
    );
  }

  Widget _foodCard(Palette c, int consumed, double? target) {
    final today = s.report().date;
    final todays = s.entries.where((e) => e.date == today).toList();
    final byMeal = {
      for (final m in Meal.values)
        m: todays.where((e) => e.meal == m).fold(0, (a, e) => a + e.kcal)
    };

    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CardHeader(
          icon: Icons.restaurant_rounded,
          title: 'Food',
          subtitle: Text(
            todays.isEmpty
                // "Nothing logged yet" reads as a state of the app. "today" makes it
                // a state of *your day*, which is the thing that needs acting on —
                // the log resets every morning and the card never said so.
                ? 'Nothing logged today'
                : '$consumed kcal · ${todays.length} item${todays.length == 1 ? '' : 's'}',
            style: sans(c, size: 12, color: todays.isEmpty ? c.warn : c.ink3),
          ),
          trailing: Pill(todays.isEmpty ? 'Add today' : 'Add',
              tone: c.accent,
              onTap: () =>
                  showFoodSheet(context, s, consumed, target).then((_) => setState(() {}))),
        ),
        if (target != null && todays.isNotEmpty) ...[
          const SizedBox(height: 14),
          IntakeBar(byMeal: byMeal, total: consumed, target: target.round()),
        ],
        // Every entry, by meal, each one removable. There used to be no list here at
        // all — the card showed a total, and a wrong entry could never be found again,
        // let alone taken out.
        AnimatedSize(
          duration: motion(context, Dur.base),
          curve: Ease.standard,
          alignment: Alignment.topCenter,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final m in Meal.values)
              if (byMeal[m]! > 0) ...[
                const SizedBox(height: 10),
                Builder(builder: (context) {
                  final mine = todays.where((e) => e.meal == m).toList();
                  return MealSection(
                    meal: m,
                    entries: mine,
                    // The breakfast you always have, kept in one tap from where you can
                    // see it is the one you always have.
                    onSave: () => showSaveMealSheet(context, s, mealItemsOf(mine),
                        suggested: 'My ${m.label.toLowerCase()}'),
                    onTapEntry: (e) =>
                        showEntrySheet(context, s, e).then((_) => setState(() {})),
                    onDeleteEntry: (e) {
                      final u = s.undoable(() => s.removeEntry(e.id));
                      showUndo(context, 'Removed ${e.name}', u.revert,
                          icon: Icons.delete_outline_rounded);
                    },
                  );
                }),
              ],
            if (todays.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Swipe an item away to remove it, tap it to change how much, or keep a '
                  'meal you have often with the bookmark.',
                  style: sans(c, size: 11.5, color: c.ink3)),
            ],
          ]),
        ),
      ]),
    );
  }

  Widget _waterCard(Palette c, int targetMl) {
    final ml = s.waterMl;
    final fromRoutines = ml - s.manualWaterMl;

    // Same rule as the energy card: only late in the day, because a half-full glass at
    // nine in the morning is not a shortfall. Half the target with the evening gone is.
    final behind = s.hasWeight && DateTime.now().hour >= 20 && ml < targetMl * 0.5;

    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(20),
        boxShadow: cardShadow(c),
      ),
      // The border is a *foreground* decoration, painted after the child. As a normal
      // decoration it is drawn first and then the antialiased clip trims the child
      // right over it, which nibbled the stroke away at the top two corners where the
      // wave reaches the edge.
      foregroundDecoration: c.dark
          ? BoxDecoration(
              border: Border.all(color: c.line),
              borderRadius: BorderRadius.circular(20),
            )
          : null,
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        Stack(children: [
          WaterWave(pct: math.min(100, ml / targetMl * 100), height: 92),
          Positioned(
            left: 16,
            top: 14,
            child: Row(children: [
              Icon(Icons.water_drop_rounded, size: 18, color: c.accent),
              const SizedBox(width: 6),
              Text('Water', style: cardTitle(c)),
            ]),
          ),
          if (s.hasWeight)
            Positioned(
              right: 16,
              top: 16,
              child: Text(
                '${(ml / targetMl * 100).clamp(0, 999).round()}%',
                style: mono(c, size: 12, color: c.ink2, weight: FontWeight.w700),
              ),
            ),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 9, crossAxisAlignment: WrapCrossAlignment.end, children: [
              Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    AnimatedNumber(ml.toDouble(),
                        format: _litres, style: display(c, size: 30), duration: Dur.slow),
                    Text(' L', style: display(c, size: 20, color: c.ink2)),
                  ]),
              Text(
                  s.hasWeight
                      ? 'of ${_litres(targetMl)} L'
                      : 'no target until you weigh in',
                  style: sans(c, size: 12.5)),
              // A warning border fought the wave, which bleeds to all four edges — so
              // the shortfall lives on the number line, beside the figures it is about.
              if (behind)
                Text('behind for this hour', style: sans(c, size: 12.5, color: c.warn)),
              if (fromRoutines > 0)
                // Appears the instant a reminder is ticked, often while the card is
                // being looked at.
                TweenAnimationBuilder<double>(
                  key: ValueKey(fromRoutines),
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOut,
                  builder: (ctx, t, child) => Opacity(opacity: t, child: child),
                  child: Num('$fromRoutines ml from reminders', size: 12, color: c.accent),
                ),
            ]),
            const SizedBox(height: 14),
            // One tap adds; Undo takes it back. It used to be two taps — arm, then
            // confirm — so that a stray tap on a card scrolled past several times a day
            // could not silently rewrite the log. Undo guards the same accident and makes
            // the common case, a deliberate glass, half the work.
            Row(children: [
              for (final v in const [100, 250, 500, 1000]) ...[
                Expanded(
                  child: Pill('+${v >= 1000 ? '${v ~/ 1000} L' : v}',
                      monoFont: true,
                      semanticLabel: 'Add ${v >= 1000 ? '1 litre' : '$v millilitres'}',
                      onTap: () {
                        Haptics.light();
                        final u = s.undoable(() => s.addWater(v));
                        showUndo(
                          context,
                          'Added ${v >= 1000 ? '1 L' : '$v ml'} of water',
                          u.revert,
                          icon: Icons.water_drop_rounded,
                        );
                      }),
                ),
                if (v != 1000) const SizedBox(width: 6),
              ],
            ]),
          ]),
        ),
      ]),
    );
  }
}

/// A numbered step on the first-run card, joined to the next by a line — three things
/// that happen in order read as a path, not a list.
class _TimelineStep extends StatelessWidget {
  final int index;
  final String title, body;
  final bool last;
  const _TimelineStep(
      {required this.index, required this.title, required this.body, required this.last});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final first = index == 0;
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 28,
          child: Column(children: [
            Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: first ? c.accent : c.surface,
                shape: BoxShape.circle,
                border: Border.all(color: first ? c.accent : c.line, width: 1.5),
              ),
              child: Text('${index + 1}',
                  style: mono(c,
                      size: 12, color: first ? c.onAccent : c.ink2, weight: FontWeight.w700)),
            ),
            if (!last) Expanded(child: Container(width: 1.5, color: c.line)),
          ]),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(bottom: last ? 14 : 16, top: 3),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: first ? c.accent : c.ink)),
              const SizedBox(height: 2),
              Text(body, style: sans(c, size: 13, color: c.ink2)),
            ]),
          ),
        ),
      ]),
    );
  }
}
