import 'package:flutter/foundation.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../domain/clock.dart';
import '../domain/routine.dart';
import '../notifications.dart';
import '../sheets/sheets.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/motion.dart';
import '../widgets/primitives.dart';
import '../widgets/week_grid.dart';

class RoutinesScreen extends StatefulWidget {
  final Store store;
  const RoutinesScreen(this.store, {super.key});

  @override
  State<RoutinesScreen> createState() => _RoutinesScreenState();
}

class _RoutinesScreenState extends State<RoutinesScreen> {
  Store get s => widget.store;

  /// Says what Android is currently withholding — and only while it is withholding it.
  ///
  /// Deliberately **not** a blocker. The two refusals have very different costs and a
  /// modal that treats them alike would be lying about one of them: without the
  /// notification permission a reminder never appears at all, whereas without exact
  /// alarms it appears, just up to an hour late. Blocking the tab would also strand the
  /// user, since neither permission can be granted from inside the app — and a screen
  /// that demands something it cannot offer is worse than one that explains.
  ///
  /// It lives above the routine list rather than in Settings because this is the screen
  /// whose promise is broken, and it disappears by itself the moment the grant lands.
  Widget _permissionNotice() =>
      ValueListenableBuilder<({bool notifications, bool exact})>(
        valueListenable: Notifications.permissions,
        builder: (context, p, _) {
          if (p.notifications && p.exact) return const SizedBox.shrink();

          // No notifications: every routine below this line is inert, so this is the one
          // place in the app that gets to shout. A soft Notice was tried first and read
          // as a tip — the wrong register for "nothing on this screen works".
          // Never asked is not refused. Until the prompt has been answered there is
          // no refusal to report — and while it is on screen this would be shouting
          // "switched off" behind the question that is about to switch it on.
          if (!p.notifications && !s.notifAsked) return const SizedBox.shrink();
          if (!p.notifications) {
            final c = AppTheme.of(context);
            return Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
                decoration: BoxDecoration(
                  color: c.warnSoft,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: c.warn, width: 1.5),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.notifications_off_rounded, size: 18, color: c.warn),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Reminders are switched off',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: c.warn,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Android is blocking notifications for TrueBurn, so nothing below '
                      'will reach you. The schedule still runs and completions still '
                      'count — you just have to open the app to see them.',
                      style: TextStyle(fontSize: 12.5, color: c.ink2, height: 1.45),
                    ),
                    const SizedBox(height: 12),
                    Material(
                      color: c.warn,
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        onTap: Notifications.openNotificationSettings,
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          alignment: Alignment.center,
                          child: Text(
                            'Turn on notifications',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: c.onAccent,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          // Exact alarms only: quieter, because the reminders do arrive. This one the
          // app can fix, so it comes with the button rather than an instruction.
          return const Padding(
            padding: EdgeInsets.only(bottom: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Notice(
                  'Reminders may arrive up to an hour late. Android holds them back '
                  'unless exact timing is allowed.',
                ),
                SizedBox(height: 9),
                SecondaryButton(
                  'Allow exact timing',
                  onTap: Notifications.openExactAlarmSettings,
                ),
              ],
            ),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final now = DateTime.now();
    final nowMin = minutesOfDay(now);
    final dow = dowOf(now);
    final today = isoOf(now);

    final active = s.routines.where((r) => r.active).toList();
    final idle = s.routines.where((r) => !r.active).toList();
    final perDayTotal = active.fold(0, (a, r) => a + r.times.length);

    final yesterday = isoOf(now.subtract(const Duration(days: 1)));

    ({int done, int due}) tally(bool isYest) {
      final d = isYest ? (dow + 6) % 7 : dow;
      var done = 0, due = 0;
      for (final r in active) {
        if (!dueOn(r, d)) continue;
        // `doneYesterday` only carries when the app rolled over *from* yesterday. After
        // a gap of a few days it is empty, which would report a truthful-looking "0
        // done" for a day that was never measured — so the banked count wins when it
        // exists. Both are written by the same rollover, so they cannot disagree.
        done += isYest ? (r.history[yesterday] ?? r.doneYesterday.length) : r.done.length;
        due += r.times.length;
      }
      return (done: done, due: due);
    }

    final y = tally(true);
    final t = tally(false);
    final missed = active.fold(
      0,
      (a, r) => a + missedTimes(r, dow, nowMin, s.paused, today).length,
    );

    return StaggerScope(
      child: ListView(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 40),
      children: _staggered([
        Row(
          children: [
            Expanded(child: Text('Routines', style: screenTitle(c))),
            // Debug-only: long-press the count to fire a reminder in 10s, so the
            // lock-screen Done action can be checked without waiting for 9 am.
            GestureDetector(
              onLongPress: !kDebugMode || active.isEmpty
                  ? null
                  : () {
                      Notifications.fireTestIn(
                        const Duration(seconds: 10),
                        active.first,
                        active.first.times.first,
                      );
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(const SnackBar(content: Text('Test reminder in 10s')));
                    },
              child: Num('$perDayTotal/DAY', size: 11, color: c.ink3),
            ),
          ],
        ),
        const SizedBox(height: 12),

        if (s.paused) ...[
          Notice(
            'Paused until ${ampm(clockOf(s.pausedUntilMin!))}. Day counts keep running, '
            'so a pause costs no progress.',
            tone: 'warn',
          ),
          const SizedBox(height: 8),
          Pill('Resume now', tone: c.warn, onTap: () => setState(() => s.pauseFor(null))),
          const SizedBox(height: 18),
        ],

        if (active.isNotEmpty) ...[
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Label('Reminders'),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: 'yest ', style: sans(c, size: 11.5)),
                          TextSpan(text: '${y.done}/${y.due}', style: mono(c, size: 11.5)),
                          TextSpan(text: ' · today ', style: sans(c, size: 11.5)),
                          TextSpan(text: '${t.done}/${t.due}', style: mono(c, size: 11.5)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                WeekGrid(
                  routines: s.routines,
                  today: today,
                  todayDow: dow,
                  trailing: missed > 0
                      ? Num('$missed missed today', size: 10.5, color: c.warn)
                      : null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
        ],

        // Only once there is something for the OS to withhold. This used to show on a
        // fresh install with no routines at all — "reminders may arrive late" about
        // reminders that did not exist, and, before the ask moved to the first
        // routine, "reminders are switched off" at someone who had never been asked.
        if (active.isNotEmpty || s.weighAt != null) _permissionNotice(),

        Row(
          children: [
            Expanded(
              child: PrimaryButton(
                'New routine',
                onTap: () {
                  showRoutineSheet(
                    context,
                    s,
                    s.newRoutine(RoutineType.water),
                    true,
                  ).then((_) => setState(() {}));
                },
              ),
            ),
            if (!s.paused) ...[
              const SizedBox(width: 9),
              Expanded(child: PrimaryButton('Pause all', ghost: true, onTap: _pauseAll)),
            ],
          ],
        ),
        const SizedBox(height: 18),

        Label('Active · ${active.length}'),
        const SizedBox(height: 11),
        if (active.isEmpty)
          _starters(c)
        else
          for (final r in active) ...[
            _card(c, r, nowMin, dow, today),
            const SizedBox(height: 11),
          ],

        if (idle.isNotEmpty) ...[
          const SizedBox(height: 8),
          Label('Paused · ${idle.length}'),
          const SizedBox(height: 11),
          for (final r in idle) ...[
            _card(c, r, nowMin, dow, today),
            const SizedBox(height: 11),
          ],
        ],
      ]),
    ));
  }

  /// Everything on the screen arrives in reading order, as it does on Today — the
  /// two tabs should feel like one app.
  List<Widget> _staggered(List<Widget> kids) => [
    for (final (i, w) in kids.indexed) Entrance(index: math.min(i, 10), child: w),
  ];

  void _pauseAll() {
    final c = AppTheme.of(context);
    final nowMin = minutesOfDay(DateTime.now());
    showAppSheet(context, (ctx) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Pause everything',
              style: TextStyle(fontSize: 23, fontWeight: FontWeight.w600, color: c.ink),
            ),
            const SizedBox(height: 8),
            Text(
              'Nothing fires until then. Day counts keep running, so a pause costs no progress.',
              style: sans(c),
            ),
            const SizedBox(height: 16),
            for (final o in [
              (60, '1 hour'),
              (240, '4 hours'),
              (-2, 'Rest of today'),
              (-1, 'Until tomorrow'),
            ]) ...[
              Pill(
                '${o.$2} · until ${o.$1 == -1
                    ? 'tomorrow morning'
                    : o.$1 == -2
                    ? 'midnight'
                    : ampm(clockOf(nowMin + o.$1))}',
                onTap: () {
                  setState(
                    () => s.pauseFor(
                      o.$1 == -1
                          ? -1
                          : o.$1 == -2
                          ? 1440
                          : nowMin + o.$1,
                    ),
                  );
                  Navigator.pop(ctx);
                },
              ),
              const SizedBox(height: 8),
            ],
          ],
        ),
      );
    });
  }

  /// First run: the two reminders that pay for themselves, with the reason each earns it.
  Widget _starters(Palette c) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'No routines yet. These two pay for themselves — one tap starts either, and '
        'you can change the times after.',
        style: sans(c, size: 13, color: c.ink2),
      ),
      const SizedBox(height: 12),
      for (final (type, icon, title, why) in const [
        (
          RoutineType.water,
          Icons.water_drop_rounded,
          'Water reminders',
          'Every two hours through the day. Ticking one logs the water for you.',
        ),
        (
          RoutineType.food,
          Icons.restaurant_rounded,
          'Meal reminders',
          'Keeps the food log complete enough for TrueBurn to measure anything.',
        ),
      ]) ...[
        Panel(
          onTap: () {
            final r = s.newRoutine(type);
            final u = s.undoable(() => s.upsertRoutine(r));
            Haptics.success();
            setState(() {});
            showUndo(context, '$title started', u.revert, icon: icon);
            s.askForRemindersOnce();
          },
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: Color.alphaBlend(c.accent.withValues(alpha: 0.10), c.surface),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: c.accent, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: cardTitle(c)),
                const SizedBox(height: 2),
                Text(why, style: sans(c, size: 12.5, color: c.ink2)),
              ]),
            ),
            const SizedBox(width: 8),
            Icon(Icons.add_circle_rounded, color: c.accent, size: 26),
          ]),
        ),
        const SizedBox(height: 10),
      ],
    ],
  );

  Widget _card(Palette c, Routine r, int nowMin, int dow, String today) {
    final miss = missedTimes(r, dow, nowMin, s.paused, today);
    final due = dueOn(r, dow);
    final next = nextTime(r, nowMin, today);
    final trackedFrom = trackedFromMin(r, today);
    final tracked = trackedCount(r, dow, today);
    // Floored at what has actually been done — see the note on the label below.
    final denom = math.max(tracked, r.done.length);
    final pct = r.elapsed / (r.totalDays == 0 ? 1 : r.totalDays) * 100;

    // Times this card promises but the schedule will never send. Quiet hours drop them
    // in syncAll without a word, so the card has to say it or the routine simply looks
    // broken — which is exactly how it was found.
    final muted = r.times
        .where((t) => Notifications.isQuiet(t, s.quietFrom, s.quietTo))
        .toList();

    return Panel(
      borderColor: miss.isNotEmpty ? c.warn : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (muted.isNotEmpty) ...[
            // Tappable, because naming the cause is only half an answer: quiet hours are
            // on by default and live in Settings, so a user who never set them has no
            // reason to look there. The warning is the only place they will meet this
            // rule, which makes it the right place to change it from.
            InkWell(
              onTap: () => showSettingsSheet(context, s, focusQuietHours: true)
                  .then((_) => setState(() {})),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.bedtime_outlined, size: 15, color: c.warn),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        muted.length == r.times.length
                            ? 'Quiet hours (${ampm(s.quietFrom)}–${ampm(s.quietTo)}) '
                                'silence this routine — it will not notify. '
                                'Tap to change them.'
                            : '${muted.map(ampm).join(', ')} falls inside quiet hours '
                                '(${ampm(s.quietFrom)}–${ampm(s.quietTo)}) and will not '
                                'notify. Tap to change them.',
                        style: TextStyle(fontSize: 12, color: c.warn, height: 1.4),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.chevron_right, size: 16, color: c.warn),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 11),
          ],
          InkWell(
            onTap: () =>
                showRoutineSheet(context, s, r, false).then((_) => setState(() {})),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(r.name, style: cardTitle(c)),
                      Num(whenText(r), size: 11.5, color: c.ink2),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, size: 18, color: c.ink3),
              ],
            ),
          ),
          const SizedBox(height: 11),

          // Pips say *which* of today's reminders landed. "3 of 6" cannot: it is the
          // difference between knowing you missed two and knowing you missed the afternoon.
          if (due)
            Row(
              children: [
                for (final t in r.times) ...[
                  Builder(
                    builder: (_) {
                      final st = slotState(r, t, nowMin, trackedFrom, s.paused);
                      // An untracked slot — one whose time had passed before the routine
                      // existed — is drawn hollow and grey. Marking it amber would accuse the
                      // user of missing something that was never scheduled.
                      final (Color? fill, Color? border) = switch (st) {
                        SlotState.done => (c.accent, null),
                        SlotState.missed => (null, c.warn),
                        SlotState.upcoming => (c.ink3.withValues(alpha: 0.28), null),
                        SlotState.untracked => (null, c.line),
                      };
                      // A slot turning done pops — up past size and back — so a tick
                      // lands on the pip it filled, not just in the count beside it.
                      return TweenAnimationBuilder<double>(
                        key: ValueKey('$t${st == SlotState.done}'),
                        tween: Tween(begin: st == SlotState.done ? 0.4 : 1, end: 1),
                        duration: motion(context, const Duration(milliseconds: 420)),
                        curve: Ease.settle,
                        builder: (_, k, child) => Transform.scale(scale: k, child: child),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOut,
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: fill,
                            border: border != null
                                ? Border.all(color: border, width: 1.5)
                                : null,
                            shape: BoxShape.circle,
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 4),
                ],
                const SizedBox(width: 6),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '${r.done.length}',
                          style: mono(c, size: 12, color: miss.isNotEmpty ? c.warn : c.ink),
                        ),
                        TextSpan(
                          // Denominator counts only the slots that were ever going to
                          // fire today, so a routine added at 11 pm does not read
                          // "0 of 4" — but it is floored at what has actually been
                          // done. Water logged on Today satisfies reminder slots (§7.2)
                          // including ones whose time had already passed when the
                          // routine was created, so completions can outrun the tracked
                          // count and this once read "6 of 0".
                          text: denom == 0
                              ? ' nothing due today'
                              : ' of $denom ${denom == r.times.length ? 'done today' : 'due since you added it'}',
                          style: sans(
                            c,
                            size: 12,
                            color: miss.isNotEmpty ? c.warn : c.ink2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            )
          else
            const SizedBox.shrink(),

          SizedBox(height: due ? 11 : 0),
          Row(
            children: [
              Expanded(child: Meter(pct, thin: true)),
              const SizedBox(width: 10),
              Num('Day ${r.elapsed} of ${r.totalDays}', size: 10.5, color: c.ink3),
            ],
          ),
          const SizedBox(height: 11),

          Row(
            children: [
              Expanded(
                // Ticking the last slot flips this from a button to a status chip. That is
                // the moment of completion, and it used to be a hard cut in the middle of
                // the card the user was looking at.
                child: SmoothSwap(
                  forward: r.active && !s.paused && due && next != null,
                  child: r.active && !s.paused && due && next != null
                      ? Pill(
                          miss.isNotEmpty
                              ? 'Missed ${ampm(miss.first)} — tick'
                              : 'Tick ${ampm(next)}',
                          tone: miss.isNotEmpty ? c.warn : c.accent,
                          onTap: () {
                            Haptics.success();
                            setState(() => s.tick(r.id, next));
                          },
                        )
                      // A lone Pause button floating beside an empty gap reads as a layout
                      // bug. When there is nothing left to tick, say so in that space.
                      : Container(
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 13),
                          decoration: BoxDecoration(
                            color: due && r.active ? c.accentSoft : c.sunken,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            !r.active
                                ? 'Paused'
                                : s.paused
                                ? 'All paused'
                                : due
                                ? 'All done today'
                                : 'Not due today',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: due && r.active ? c.accent : c.ink3,
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 7),
              Pill(
                r.active ? 'Pause' : 'Resume',
                onTap: () => setState(() => s.toggleRoutine(r.id)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
