/// First-launch tour.
///
/// It exists for one reason: TrueBurn's central idea is not visible from the UI. Every
/// other tracker asks you to declare an activity level and then shows you a number from
/// a population formula. This one *measures* your expenditure from your own weight and
/// intake — and if nobody says so, the app looks like a plainer version of what people
/// already have.
///
/// Four pages, and it earns each one:
///   1. what makes the number different
///   2. what you actually have to do
///   3. why it says "Estimated" for the first three weeks — the single most likely
///      source of "is this broken?" in week one
///   4. reminders, including the part people do not expect (Done from the lock screen)
///
/// Skip is on every page and is a real control, not a greyed-out afterthought. Anyone
/// who wants to get on with it should be one tap from the app. Deliberately not a
/// carousel of feature screenshots: §6 rule 4's spirit is that this app does not sell
/// itself back to the user.
library;

import 'package:flutter/material.dart';

import '../splash.dart';
import '../theme.dart';
import '../widgets/motion.dart';
import '../widgets/primitives.dart';

class TourPage {
  final String eyebrow;
  final String title;
  final String body;

  /// Drawn, never a screenshot — a screenshot goes stale the moment the UI moves, and
  /// these have to explain an idea rather than show a layout.
  ///
  /// [t] runs 0 to 1 each time the page becomes the current one, so every picture
  /// plays out its idea in front of the reader: the equation assembles, the three
  /// inputs tick off, the label climbs from Estimated to Measured, the reminder
  /// arrives and is answered. A still picture of each said the same thing to nobody
  /// in particular.
  final Widget Function(Palette c, Animation<double> t) art;

  const TourPage({
    required this.eyebrow,
    required this.title,
    required this.body,
    required this.art,
  });
}

final tourPages = <TourPage>[
  const TourPage(
    eyebrow: 'WHY THIS ONE',
    title: 'Your burn, measured.\nNot guessed.',
    body:
        'Every other tracker asks how active you are and feeds a population formula '
        'that is 10–15% off for any given person. TrueBurn works backwards from what '
        'actually happened to you: what you ate, and what the scale did.',
    art: _equationArt,
  ),
  const TourPage(
    eyebrow: 'WHAT YOU DO',
    title: 'Three things,\nroughly.',
    body:
        'Weigh yourself most mornings. Log food approximately — a rough number you '
        'record every day beats an exact one you abandon. Tap water as you drink it. '
        'Consistency is what the maths needs, not precision.',
    art: _logArt,
  ),
  const TourPage(
    eyebrow: 'THE FIRST THREE WEEKS',
    title: 'It says Estimated\nuntil it can do better.',
    body:
        'At the start there is nothing to measure, so TrueBurn uses a formula and '
        'says so. As your weigh-ins accumulate it blends in the real measurement and '
        'takes over completely. The label always tells you which you are looking at.',
    art: _confidenceArt,
  ),
  const TourPage(
    eyebrow: 'STAYING WITH IT',
    title: 'Reminders you can\nanswer from the lock screen.',
    body:
        'Set routines for water, meals or the gym. When one arrives you can mark it '
        'done without opening the app — the tick still lands, and water still counts '
        'towards your day.',
    art: _reminderArt,
  ),
];

// ------------------------------------------------------------------------ art

/// The share of [t] that falls inside [a]..[b], eased — for staging parts of a picture.
double _phase(Animation<double> t, double a, double b, [Curve curve = Ease.enter]) =>
    curve.transform(((t.value - a) / (b - a)).clamp(0.0, 1.0));

Widget _rise(double k, Widget child, {double dy = 10}) => Opacity(
      opacity: k.clamp(0.0, 1.0),
      child: Transform.translate(offset: Offset(0, (1 - k) * dy), child: child),
    );

Widget _equationArt(Palette c, Animation<double> t) => AnimatedBuilder(
      animation: t,
      builder: (context, _) {
        final logo = _phase(t, 0, 0.35, Ease.settle);
        final a = _phase(t, 0.2, 0.5);
        final b = _phase(t, 0.32, 0.62);
        final rule = _phase(t, 0.5, 0.75);
        final out = _phase(t, 0.65, 0.95);
        return Column(mainAxisSize: MainAxisSize.min, children: [
          Transform.scale(
            scale: 0.6 + 0.4 * logo,
            child: Opacity(
              opacity: logo.clamp(0.0, 1.0),
              child: LogoMark(size: 64, color: c.accent),
            ),
          ),
          const SizedBox(height: 26),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(16),
              boxShadow: cardShadow(c),
              border: c.dark ? Border.all(color: c.line) : null,
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                Transform.translate(
                  offset: Offset(-14 * (1 - a), 0),
                  child: Opacity(
                    opacity: a,
                    child: Text('what you ate', style: sans(c, size: 13, color: c.ink2)),
                  ),
                ),
                Transform.translate(
                  offset: Offset(14 * (1 - b), 0),
                  child: Opacity(
                    opacity: b,
                    child: Text('  −  what you lost', style: sans(c, size: 13, color: c.ink2)),
                  ),
                ),
              ]),
              const SizedBox(height: 8),
              // The rule draws out from the middle, like the line of a fraction.
              Container(height: 1.5, width: 200 * rule, color: c.accent.withValues(alpha: 0.5)),
              const SizedBox(height: 8),
              _rise(out, Num('your real daily burn', size: 13, color: c.accent), dy: 8),
            ]),
          ),
        ]);
      },
    );

Widget _logArt(Palette c, Animation<double> t) => AnimatedBuilder(
      animation: t,
      builder: (context, _) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (final (i, tile) in const [
          (Icons.monitor_weight_outlined, 'weight'),
          (Icons.restaurant_outlined, 'food'),
          (Icons.water_drop_outlined, 'water'),
        ].indexed) ...[
          Builder(builder: (_) {
            final pop = _phase(t, 0.08 * i, 0.35 + 0.08 * i, Ease.settle);
            final tick = _phase(t, 0.5 + 0.12 * i, 0.72 + 0.12 * i, Ease.settle);
            return Opacity(
              opacity: pop.clamp(0.0, 1.0),
              child: Transform.scale(
                scale: 0.6 + 0.4 * pop,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(
                    width: 70,
                    height: 70,
                    child: Stack(clipBehavior: Clip.none, children: [
                      Container(
                        width: 66,
                        height: 66,
                        decoration: BoxDecoration(
                          color: c.accentSoft,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Icon(tile.$1, size: 28, color: c.accent),
                      ),
                      // Each input gets its tick in turn — the three things, done.
                      Positioned(
                        right: -2,
                        top: -4,
                        child: Transform.scale(
                          scale: tick,
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: c.accent,
                              shape: BoxShape.circle,
                              border: Border.all(color: c.ground, width: 2.5),
                            ),
                            child: Icon(Icons.check_rounded, size: 13, color: c.onAccent),
                          ),
                        ),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 9),
                  Text(tile.$2.toUpperCase(), style: labelStyle(c)),
                ]),
              ),
            );
          }),
          if (i != 2) const SizedBox(width: 16),
        ],
      ]),
    );

/// The three modes as a filling bar — the same idea the Today chip reports, so the tour
/// is teaching the actual UI rather than a metaphor for it. A marker travels along it
/// while the chip above changes its word, which is exactly what will happen to the
/// user over their first three weeks.
Widget _confidenceArt(Palette c, Animation<double> t) => AnimatedBuilder(
      animation: t,
      builder: (context, _) {
        final p = _phase(t, 0.1, 0.9, Curves.easeInOutCubic);
        final label = p < 0.38 ? 'Estimated' : (p < 0.92 ? 'Part measured' : 'Measured');
        return Column(mainAxisSize: MainAxisSize.min, children: [
          AnimatedSwitcher(
            duration: motion(context, Dur.quick),
            child: StateChip(label, key: ValueKey(label), measured: label != 'Estimated'),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(builder: (context, box) {
            final w = box.maxWidth;
            return SizedBox(
              height: 34,
              child: Stack(clipBehavior: Clip.none, children: [
                Row(children: [
                  for (final (i, step) in const [
                    ('Estimated', 0.0),
                    ('Part measured', 0.55),
                    ('Measured', 1.0),
                  ].indexed) ...[
                    Expanded(
                      child: Builder(builder: (_) {
                        final lit = (p * 3 - i).clamp(0.0, 1.0);
                        final on = c.accent.withValues(alpha: 0.22 + 0.78 * step.$2);
                        return Container(
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Color.lerp(c.sunken, step.$2 == 0 ? c.warnSoft : on, lit),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: c.line.withValues(alpha: 1 - lit)),
                          ),
                          child: Text(
                            step.$1,
                            style: sans(
                              c,
                              size: 10.5,
                              color: step.$2 > 0.5 && lit > 0.5
                                  ? c.onAccent
                                  : (step.$2 == 0 && lit > 0.5 ? c.warn : c.ink2),
                              weight: FontWeight.w600,
                            ),
                          ),
                        );
                      }),
                    ),
                    if (i != 2) const SizedBox(width: 6),
                  ],
                ]),
                // Where you are: a bead riding along the bottom edge.
                Positioned(
                  left: (w - 12) * p,
                  bottom: -9,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: c.surface,
                      shape: BoxShape.circle,
                      border: Border.all(color: c.accent, width: 3),
                    ),
                  ),
                ),
              ]),
            );
          }),
          const SizedBox(height: 16),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text('day 1', style: mono(c, size: 10, color: c.ink3)),
            Text('about week 3', style: mono(c, size: 10, color: c.ink3)),
          ]),
        ]);
      },
    );

Widget _reminderArt(Palette c, Animation<double> t) => AnimatedBuilder(
      animation: t,
      builder: (context, _) {
        // Drops in like a real notification, sits, then Done is pressed and answers.
        final drop = _phase(t, 0, 0.3, Ease.settle);
        final press = _phase(t, 0.55, 0.68, Curves.easeOut);
        final release = _phase(t, 0.68, 0.85, Ease.settle);
        final pressScale = 1 - 0.12 * press + 0.12 * release;
        final done = t.value >= 0.68;
        final toast = _phase(t, 0.72, 1.0);
        return Column(mainAxisSize: MainAxisSize.min, children: [
          Transform.translate(
            offset: Offset(0, -40 * (1 - drop)),
            child: Opacity(
              opacity: drop.clamp(0.0, 1.0),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: c.line),
                  boxShadow: cardShadow(c, lift: 1.4),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    LogoMark(size: 17, color: c.accent),
                    const SizedBox(width: 8),
                    Text('TrueBurn', style: sans(c, size: 11.5, color: c.ink3)),
                    const SizedBox(width: 60),
                    Text('now', style: sans(c, size: 11.5, color: c.ink3)),
                  ]),
                  const SizedBox(height: 8),
                  Text('Drink water',
                      style: sans(c, size: 14, color: c.ink, weight: FontWeight.w600)),
                  Text('Time for a glass.', style: sans(c, size: 12.5, color: c.ink2)),
                  const SizedBox(height: 12),
                  Row(children: [
                    for (final a in const ['Done', 'In 30 min', 'Skip']) ...[
                      Transform.scale(
                        scale: a == 'Done' ? pressScale : 1,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                          decoration: BoxDecoration(
                            color: a == 'Done' ? c.accent : c.sunken,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            if (a == 'Done' && done) ...[
                              Icon(Icons.check_rounded, size: 13, color: c.onAccent),
                              const SizedBox(width: 3),
                            ],
                            Text(a,
                                style: sans(c,
                                    size: 11.5,
                                    color: a == 'Done' ? c.onAccent : c.ink2,
                                    weight: FontWeight.w600)),
                          ]),
                        ),
                      ),
                      if (a != 'Skip') const SizedBox(width: 7),
                    ],
                  ]),
                ]),
              ),
            ),
          ),
          // And it counts: the water lands on today without the app being opened. Its
          // space is reserved from the start, so its arrival moves nothing — it had
          // been positioned past the art's box and landed on the page's eyebrow.
          const SizedBox(height: 14),
          Transform.translate(
            offset: Offset(0, 8 * (1 - toast)),
            child: Opacity(
              opacity: toast,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: c.accentSoft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.water_drop_rounded, size: 13, color: c.accent),
                  const SizedBox(width: 5),
                  Text('+250 ml on today',
                      style: mono(c, size: 11.5, color: c.accent, weight: FontWeight.w700)),
                ]),
              ),
            ),
          ),
        ]);
      },
    );

// ----------------------------------------------------------------------- tour

class TourScreen extends StatefulWidget {
  final VoidCallback onDone;

  /// What the two ways out are called. Replayed from Settings there is nothing to start
  /// and nothing to skip, so it says Finish and Close instead.
  final String doneLabel;
  final String skipLabel;
  const TourScreen({
    super.key,
    required this.onDone,
    this.doneLabel = 'Start tracking',
    this.skipLabel = 'Skip',
  });

  @override
  State<TourScreen> createState() => _TourScreenState();
}

class _TourScreenState extends State<TourScreen> with TickerProviderStateMixin {
  final _pager = PageController();
  int _page = 0;

  /// One per page, each played once — the first time its page becomes current. A
  /// single shared clock replayed on every page change made the arriving picture
  /// vanish and restart halfway through the swipe that brought it in; per-page clocks
  /// let a page seen before simply hold its finished picture.
  late final List<AnimationController> _arts = [
    for (final _ in tourPages)
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1700)),
  ];

  void _play(int i) {
    final a = _arts[i];
    if (a.value > 0) return;
    a.duration = motion(context, const Duration(milliseconds: 1700));
    a.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _play(_page);
  }

  @override
  void dispose() {
    _pager.dispose();
    for (final a in _arts) {
      a.dispose();
    }
    super.dispose();
  }

  bool get _isLast => _page == tourPages.length - 1;

  void _next() {
    if (_isLast) return widget.onDone();
    _pager.nextPage(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);

    return Scaffold(
      backgroundColor: c.ground,
      body: SafeArea(
        child: Column(
          children: [
            // Skip sits top-right on every page, full contrast. A tour you cannot leave
            // is a wall, and the people most likely to want out are the ones who already
            // know what they are doing.
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 6, 8, 0),
                child: TextButton(
                  onPressed: widget.onDone,
                  style: TextButton.styleFrom(
                    foregroundColor: c.ink2,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  ),
                  child: Text(
                    widget.skipLabel,
                    style: sans(c, size: 13.5, color: c.ink2, weight: FontWeight.w600),
                  ),
                ),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pager,
                itemCount: tourPages.length,
                onPageChanged: (i) {
                  setState(() => _page = i);
                  _play(i);
                },
                itemBuilder: (ctx, i) =>
                    _Page(tourPages[i], index: i, pager: _pager, t: _arts[i]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 22),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < tourPages.length; i++) ...[
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeOut,
                          width: i == _page ? 22 : 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: i == _page ? c.accent : c.line,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        if (i != tourPages.length - 1) const SizedBox(width: 5),
                      ],
                    ],
                  ),
                  const SizedBox(height: 20),
                  PrimaryButton(_isLast ? widget.doneLabel : 'Next', onTap: _next),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Page extends StatelessWidget {
  final TourPage page;
  final int index;
  final PageController pager;
  final Animation<double> t;
  const _Page(this.page, {required this.index, required this.pager, required this.t});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    // Centred when there is room, scrollable when there is not — a fixed top alignment
    // left a hand's width of dead space under the text on a tall phone, and a plain
    // Center would overflow on a short one at large text sizes.
    return LayoutBuilder(
      builder: (ctx, box) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(28, 8, 28, 8),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight - 16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The art gets a fixed block so the headline lands at the same height on
              // every page — otherwise paging reads as the text jumping around. It
              // also moves a little FASTER than the swipe (parallax), so the picture
              // and the words read as two layers rather than one sliding sheet.
              //
              // Faster, and gone by the time its page is 60% off screen. It was
              // slower — it lagged the page — so a picture leaving to the left trailed
              // a third of a screen behind its own page and sat half-visible at the
              // edge of the next one, at 40% opacity, until the swipe had fully
              // settled. Reported from a phone; the frames showed it plainly.
              SizedBox(
                height: 210,
                child: AnimatedBuilder(
                  animation: pager,
                  builder: (context, child) {
                    final at = pager.hasClients && pager.position.haveDimensions
                        ? (pager.page ?? 0) - index
                        : 0.0;
                    return Transform.translate(
                      offset: Offset(-at * box.maxWidth * 0.3, 0),
                      child: Opacity(
                        opacity: (1 - at.abs() / 0.6).clamp(0.0, 1.0),
                        child: child,
                      ),
                    );
                  },
                  // The picture keeps its size when the phone's text is enlarged. Its
                  // words repeat what the body says — and the body does grow — while the
                  // block it sits in cannot, so enlarged it spilled out of the bottom.
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1,
                    child: Center(child: page.art(c, t)),
                  ),
                ),
              ),
              const SizedBox(height: 30),
              Text(page.eyebrow, style: labelStyle(c).copyWith(color: c.accent)),
              const SizedBox(height: 10),
              Text(
                page.title,
                style: TextStyle(
                  fontSize: 28,
                  height: 1.18,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.7,
                  color: c.ink,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                page.body,
                style: sans(c, size: 14.5, color: c.ink2).copyWith(height: 1.55),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
