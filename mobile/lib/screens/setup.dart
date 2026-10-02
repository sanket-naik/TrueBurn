/// Guided setup: the five answers the starting estimate is made of, one at a time.
///
/// They used to be a long Settings sheet — height and year of birth in text fields,
/// then goal, then a sex toggle named after an equation, then theme — opened straight
/// after the first weigh-in. Every question was there and none of them was asked: a
/// form that long reads as admin, and the one that matters most (sex, ~200 kcal a day
/// of difference) sat third from the bottom.
///
/// Now each answer gets the screen to itself, with the reason it is asked, a control
/// made for it (rulers for the two numbers, cards for the choices), and a target that
/// moves as the goal is chosen. It ends by revealing the number all of it produced —
/// the point of the exercise, which the form never showed.
///
/// Nothing is committed until the end. Leaving half way leaves the profile exactly as
/// it was, still marked as placeholder, so Today keeps asking honestly instead of
/// treating a half-answered profile as the user's own.
library;

import 'package:flutter/material.dart';

import '../core/types.dart';
import '../domain/clock.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/motion.dart';
import '../widgets/primitives.dart';
import '../widgets/ruler.dart';

Future<void> showSetupFlow(BuildContext context, Store s) {
  return Navigator.of(context).push(PageRouteBuilder<void>(
    fullscreenDialog: true,
    transitionDuration: motion(context, const Duration(milliseconds: 420)),
    reverseTransitionDuration: motion(context, const Duration(milliseconds: 260)),
    // Its own messenger, so a bar raised on Today — "Weight saved · Undo", which is
    // shown the moment this opens on day one — stays on Today. Without it the root
    // messenger presented the bar on this page too, over the Continue button.
    // The palette comes from above the Navigator (main.dart), live.
    pageBuilder: (ctx, _, _) => ScaffoldMessenger(child: _Setup(s)),
    transitionsBuilder: (ctx, a, _, child) {
      final t = CurvedAnimation(parent: a, curve: Ease.enter, reverseCurve: Ease.exit);
      return FadeTransition(
        opacity: t,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.06), end: Offset.zero).animate(t),
          child: child,
        ),
      );
    },
  ));
}

class _Setup extends StatefulWidget {
  final Store s;
  const _Setup(this.s);
  @override
  State<_Setup> createState() => _SetupState();
}

enum _Step { height, born, body, activity, goal, reveal }

class _SetupState extends State<_Setup> {
  late Profile _p = widget.s.profile;

  /// The morning weigh-in reminder, offered at the end — on by default and plainly
  /// switchable. The weigh-in is the input everything here is built on, and the
  /// end of setup is when the reason for it has just been shown.
  bool _remind = true;
  late String _weighAt = widget.s.weighAt ?? '07:30';
  _Step _step = _Step.height;
  bool _forward = true;

  static final _thisYear = DateTime.now().year;

  void _go(int delta) {
    final i = _step.index + delta;
    if (i < 0) return Navigator.pop(context);
    if (i >= _Step.values.length) return _finish();
    Haptics.tick();
    setState(() {
      _forward = delta > 0;
      _step = _Step.values[i];
    });
  }

  void _finish() {
    // setProfile is what marks the profile as the user's own (Store.profileSet), so
    // it happens once, here, with every answer in it.
    widget.s.setProfile(_p);
    if (_remind) {
      widget.s.setWeighReminder(_weighAt);
    } else if (widget.s.weighAt != null) {
      widget.s.setWeighReminder(null);
    }
    Haptics.success();
    Navigator.pop(context);
    // After the flow has gone, so the OS prompt lands on Today rather than over a
    // screen that is leaving.
    if (_remind) widget.s.askForRemindersOnce();
  }

  Future<void> _pickTime() async {
    final m = minsOf(_weighAt);
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60),
    );
    if (t != null) setState(() => _weighAt = clockOf(t.hour * 60 + t.minute));
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final n = _Step.values.length - 1; // the reveal is not a question
    final reveal = _step == _Step.reveal;
    return PopScope(
      canPop: _step == _Step.height,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _go(-1);
      },
      child: Scaffold(
        backgroundColor: c.ground,
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 18, 0),
              child: Row(children: [
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(Icons.close_rounded, color: c.ink2),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: AnimatedOpacity(
                    opacity: reveal ? 0 : 1,
                    duration: motion(context, Dur.base),
                    child: _Progress(value: (_step.index + 1) / n),
                  ),
                ),
                const SizedBox(width: 12),
                AnimatedOpacity(
                  opacity: reveal ? 0 : 1,
                  duration: motion(context, Dur.base),
                  child: Text('${_step.index + 1} of $n',
                      style: mono(c, size: 12, color: c.ink3)),
                ),
              ]),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: motion(context, const Duration(milliseconds: 340)),
                switchInCurve: Ease.enter,
                switchOutCurve: Ease.exit,
                // Pinned to the top, so the question sits in the same place on every
                // page. Centred, each page's height moved its title up or down a notch
                // as the steps changed.
                layoutBuilder: (cur, prev) => Stack(
                  alignment: Alignment.topCenter,
                  children: [...prev, ?cur],
                ),
                // Fade THROUGH, not across: the page leaving is gone by 60% and the
                // one arriving only starts at 40%, so two questions are never legible
                // on top of each other — which a plain crossfade managed for most of
                // its length.
                transitionBuilder: (child, a) {
                  final incoming = child.key == ValueKey(_step);
                  final dx = (incoming == _forward) ? 0.06 : -0.06;
                  return FadeTransition(
                    opacity: CurvedAnimation(parent: a, curve: const Interval(0.4, 1)),
                    child: SlideTransition(
                      position: Tween(begin: Offset(dx, 0), end: Offset.zero).animate(a),
                      child: child,
                    ),
                  );
                },
                child: KeyedSubtree(key: ValueKey(_step), child: _page(c)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Row(children: [
                if (_step != _Step.height && !reveal) ...[
                  Expanded(child: SecondaryButton('Back', onTap: () => _go(-1))),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  flex: 2,
                  child: PrimaryButton(
                    reveal
                        ? 'Start tracking'
                        : (_step == _Step.goal ? 'See my target' : 'Continue'),
                    icon: reveal ? Icons.check_rounded : Icons.arrow_forward_rounded,
                    onTap: () => _go(1),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _page(Palette c) => switch (_step) {
        _Step.height => _Question(
            eyebrow: 'ABOUT YOU',
            title: 'How tall are you?',
            body: 'Height, age and sex are what the starting formula is made of — so for '
                'the first few weeks they are your target.',
            child: _Reading(
              value: _p.heightCm.roundToDouble(),
              unit: 'cm',
              format: (v) => v.round().toString(),
              ruler: Ruler(
                value: _p.heightCm.roundToDouble(),
                min: 120,
                max: 230,
                step: 1,
                majorEvery: 10,
                midEvery: 5,
                spacing: 11,
                onChanged: (v) => setState(() => _p = _p.copyWith(heightCm: v)),
              ),
            ),
          ),
        _Step.born => _Question(
            eyebrow: 'ABOUT YOU',
            title: 'What year were you born?',
            body: 'Age lowers the starting estimate a little each decade, and shapes the '
                'safety floor TrueBurn will never set your target below.',
            child: _Reading(
              value: _p.birthYear.toDouble(),
              unit: '',
              format: (v) => v.round().toString(),
              caption: '${_thisYear - _p.birthYear} years old',
              ruler: Ruler(
                value: _p.birthYear.toDouble(),
                min: (_thisYear - 100).toDouble(),
                max: (_thisYear - 13).toDouble(),
                step: 1,
                majorEvery: 10,
                midEvery: 5,
                spacing: 13,
                onChanged: (v) => setState(() => _p = _p.copyWith(birthYear: v.round())),
              ),
            ),
          ),
        _Step.body => _Question(
            eyebrow: 'STARTING ESTIMATE',
            title: 'Which body should the formula assume?',
            body: 'Mifflin–St Jeor uses different constants for male and female bodies — '
                'about 200 kcal a day apart, which is why it is asked rather than assumed.',
            child: Column(children: [
              _Choice(
                title: 'Male',
                selected: _p.formulaVariant == FormulaVariant.mifflinMale,
                onTap: () => setState(
                    () => _p = _p.copyWith(formulaVariant: FormulaVariant.mifflinMale)),
              ),
              const SizedBox(height: 10),
              _Choice(
                title: 'Female',
                selected: _p.formulaVariant == FormulaVariant.mifflinFemale,
                onTap: () => setState(
                    () => _p = _p.copyWith(formulaVariant: FormulaVariant.mifflinFemale)),
              ),
            ]),
          ),
        _Step.activity => _Question(
            eyebrow: 'STARTING ESTIMATE',
            title: 'How active is a normal day?',
            body: 'Only used until TrueBurn can measure you — about three weeks. Rough is '
                'fine; the measurement replaces it.',
            child: Column(children: [
              for (final (lvl, t, d) in const [
                (ActivityLevel.sedentary, 'Desk', 'Mostly sitting'),
                (ActivityLevel.light, 'Light', 'On your feet for part of the day'),
                (
                  ActivityLevel.moderate,
                  'Active',
                  'Moving most of the day, or training a few times a week'
                ),
                (ActivityLevel.active, 'Hard', 'A physical job, or hard training most days'),
              ]) ...[
                _Choice(
                  title: t,
                  detail: d,
                  selected: _p.activityLevel == lvl,
                  onTap: () => setState(() => _p = _p.copyWith(activityLevel: lvl)),
                ),
                const SizedBox(height: 10),
              ],
            ]),
          ),
        _Step.goal => _goalPage(c),
        _Step.reveal => _revealPage(c),
      };

  Widget _goalPage(Palette c) {
    final kind = switch (_p.goal) {
      LoseGoal() => 'lose',
      GainGoal() => 'gain',
      MaintainGoal() => 'maintain',
    };
    final rate = switch (_p.goal) {
      LoseGoal(kgPerWeek: final r) => r,
      GainGoal(kgPerWeek: final r) => r,
      MaintainGoal() => 0.5,
    };
    final target = widget.s.previewWith(_p).energy.target.kcal;
    return _Question(
      eyebrow: 'YOUR GOAL',
      title: 'What are you aiming for?',
      body: 'The rate sets the daily deficit. Faster is not better — past about 1% of '
          'body weight a week, more of the loss is muscle.',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final (k, t) in const [
          ('lose', 'Lose weight'),
          ('maintain', 'Stay where I am'),
          ('gain', 'Gain weight'),
        ]) ...[
          _Choice(
            title: t,
            selected: kind == k,
            onTap: () => setState(() => _p = _p.copyWith(
                goal: k == 'maintain'
                    ? const MaintainGoal()
                    : k == 'gain'
                        ? GainGoal(rate)
                        : LoseGoal(rate))),
          ),
          const SizedBox(height: 10),
        ],
        SmoothReveal(
          visible: kind != 'maintain',
          child: Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Label('Per week'),
              const SizedBox(height: 8),
              SegControl<double>(
                value: rate,
                onChanged: (v) => setState(() =>
                    _p = _p.copyWith(goal: kind == 'gain' ? GainGoal(v) : LoseGoal(v))),
                options: const [
                  (0.25, '0.25 kg'),
                  (0.5, '0.5 kg'),
                  (0.75, '0.75 kg'),
                  (1.0, '1 kg'),
                ],
              ),
            ]),
          ),
        ),
        Panel(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text('Daily target', style: sans(c, size: 13.5, color: c.ink2)),
                ),
                AnimatedNumber(target ?? 0,
                    format: (v) => target == null ? '—' : v.round().toString(),
                    style: display(c, size: 26, color: c.accent)),
                Text(' kcal', style: sans(c, size: 13, color: c.ink3)),
              ]),
        ),
      ]),
    );
  }

  Widget _revealPage(Palette c) {
    final r = widget.s.previewWith(_p);
    final target = r.energy.target.kcal;
    return LayoutBuilder(
      builder: (ctx, box) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight - 24),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Label('Your starting target', color: c.accent),
            const SizedBox(height: 14),
            AnimatedNumber(target ?? 0,
                from: 0,
                duration: const Duration(milliseconds: 1400),
                format: (v) => target == null ? '—' : v.round().toString(),
                style: display(c, size: 76, color: c.ink)),
            const SizedBox(height: 4),
            Text('kcal a day', style: sans(c, size: 15, color: c.ink2)),
            const SizedBox(height: 26),
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const StateChip('Estimated', measured: false),
                  const Spacer(),
                  Text('for now', style: sans(c, size: 12, color: c.ink3)),
                ]),
                const SizedBox(height: 12),
                Text(
                  'Worked out from ${r.energy.tdee.kcal.round()} kcal of estimated burn. '
                  'As your weigh-ins build up, TrueBurn measures what you really burn and '
                  'the target moves to match — by week three it is yours, not a '
                  "formula's.",
                  style: sans(c, size: 13.5, color: c.ink2).copyWith(height: 1.5),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            Panel(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
              child: Row(children: [
                Icon(Icons.notifications_active_outlined, color: c.accent, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Remind me to weigh in', style: cardTitle(c)),
                    InkWell(
                      onTap: _remind ? _pickTime : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text(
                          _remind
                              ? 'Each morning at ${ampm(_weighAt)} · change'
                              : 'No reminder — you can turn it on later',
                          style: sans(c, size: 12.5, color: _remind ? c.accent : c.ink3),
                        ),
                      ),
                    ),
                  ]),
                ),
                Switch(value: _remind, onChanged: (v) => setState(() => _remind = v)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// A question page: eyebrow, the question, why it is asked, and the control.
class _Question extends StatelessWidget {
  final String eyebrow, title, body;
  final Widget child;
  const _Question(
      {required this.eyebrow, required this.title, required this.body, required this.child});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 40, 24, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(eyebrow, style: labelStyle(c).copyWith(color: c.accent)),
        const SizedBox(height: 10),
        Text(title,
            style: TextStyle(
                fontSize: 27,
                height: 1.18,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.6,
                color: c.ink)),
        const SizedBox(height: 10),
        Text(body, style: sans(c, size: 14, color: c.ink2).copyWith(height: 1.5)),
        const SizedBox(height: 28),
        child,
      ]),
    );
  }
}

/// A big reading over a ruler.
class _Reading extends StatelessWidget {
  final double value;
  final String unit;
  final String Function(double) format;
  final String? caption;
  final Widget ruler;
  const _Reading(
      {required this.value,
      required this.unit,
      required this.format,
      required this.ruler,
      this.caption});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Column(children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(format(value), style: display(c, size: 60)),
          if (unit.isNotEmpty) ...[
            const SizedBox(width: 6),
            Text(unit, style: display(c, size: 22, color: c.ink3)),
          ],
        ],
      ),
      if (caption != null) ...[
        const SizedBox(height: 4),
        Text(caption!, style: sans(c, size: 13.5, color: c.ink2)),
      ],
      const SizedBox(height: 18),
      ruler,
    ]);
  }
}

/// One answer, as a card: a ring that fills when chosen, the title, an optional line.
class _Choice extends StatelessWidget {
  final String title;
  final String? detail;
  final bool selected;
  final VoidCallback onTap;
  const _Choice(
      {required this.title, this.detail, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      child: Pressable(
        onTap: () {
          if (!selected) Haptics.tick();
          onTap();
        },
        scale: 0.98,
        child: AnimatedContainer(
          duration: motion(context, Dur.base),
          curve: Ease.standard,
          padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
          decoration: BoxDecoration(
            color: selected
                ? Color.alphaBlend(c.accent.withValues(alpha: 0.07), c.surface)
                : c.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: selected ? c.accent : c.line, width: selected ? 1.8 : 1.2),
            boxShadow: selected ? null : cardShadow(c, lift: 0.5),
          ),
          child: Row(children: [
            AnimatedContainer(
              duration: motion(context, Dur.base),
              curve: Ease.standard,
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? c.accent : Colors.transparent,
                border: Border.all(color: selected ? c.accent : c.ink3, width: 1.6),
              ),
              child: AnimatedScale(
                scale: selected ? 1 : 0,
                duration: motion(context, Dur.base),
                curve: Ease.settle,
                child: Icon(Icons.check_rounded, size: 15, color: c.onAccent),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title,
                    style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: selected ? c.accent : c.ink)),
                if (detail != null) ...[
                  const SizedBox(height: 2),
                  Text(detail!, style: sans(c, size: 12.5, color: c.ink2)),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The setup's progress: one bar that grows, rather than a row of dots that blink.
class _Progress extends StatelessWidget {
  final double value;
  const _Progress({required this.value});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        height: 6,
        child: Stack(children: [
          Container(color: c.dark ? c.line : c.sunken),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: value.clamp(0, 1)),
            duration: motion(context, Dur.slow),
            curve: Ease.enter,
            builder: (_, v, _) => FractionallySizedBox(
              widthFactor: v,
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                      colors: [c.accent, Color.lerp(c.accent, c.accentHi, 0.5)!]),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
