part of 'today.dart';

/// A dashed rule standing in for the trend that does not exist yet — the visual says
/// "this continues" without pretending to plot data we have not got.
class _DashPainter extends CustomPainter {
  final Color color;
  const _DashPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 2;
    for (double x = 0; x < size.width; x += 8) {
      canvas.drawLine(
        Offset(x, size.height / 2),
        Offset(x + 4, size.height / 2),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}

/// The road from "estimated" to "measured", one segment per day.
///
/// It was a 5px bar with a tick at day 12 — accurate, and silent about what the tick
/// meant. Now the days before measuring can start are amber (the estimate's colour
/// everywhere else in the app), the days after are accent, and the three stages are
/// named under the road with the current one in bold. The segments fill in order on
/// arrival, so the count reads as days accumulated rather than a percentage.
class _Journey extends StatelessWidget {
  final int span, from, full;
  const _Journey({required this.span, required this.from, required this.full});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final stage = span < from ? 0 : (span < full ? 1 : 2);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: span.clamp(0, full).toDouble()),
      duration: motion(context, Dur.hero),
      curve: Ease.enter,
      builder: (context, v, _) => LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth;
          Widget stageLabel(String t, int i) => Text(
            t,
            style: sans(
              c,
              size: 11,
              color: i == stage ? (i == 0 ? c.warn : c.accent) : c.ink3,
              weight: i == stage ? FontWeight.w600 : FontWeight.w400,
            ),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 12,
                width: w,
                child: CustomPaint(
                  painter: _JourneyPainter(
                    v: v,
                    from: from,
                    full: full,
                    empty: c.dark ? c.line : c.sunken,
                    early: c.warn,
                    late: c.accent,
                    lateHi: c.accentHi,
                  ),
                ),
              ),
              const SizedBox(height: 7),
              SizedBox(
                height: 16,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(left: 0, child: stageLabel('Estimated', 0)),
                    Positioned(
                      left: w * from / full - 2,
                      child: stageLabel('Part measured', 1),
                    ),
                    Positioned(right: 0, child: stageLabel('Measured', 2)),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _JourneyPainter extends CustomPainter {
  final double v;
  final int from, full;
  final Color empty, early, late, lateHi;
  const _JourneyPainter({
    required this.v,
    required this.from,
    required this.full,
    required this.empty,
    required this.early,
    required this.late,
    required this.lateHi,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const gap = 2.5;
    final seg = (size.width - gap * (full - 1)) / full;
    for (var i = 0; i < full; i++) {
      final x = i * (seg + gap);
      final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, 0, seg, size.height),
        const Radius.circular(3),
      );
      canvas.drawRRect(r, Paint()..color = empty);
      final fill = (v - i).clamp(0.0, 1.0);
      if (fill <= 0) continue;
      final col = i < from
          ? early.withValues(alpha: 0.78)
          : Color.lerp(
              late,
              lateHi,
              (i - from) / math.max(1, full - from) * 0.6,
            )!;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, 0, seg * fill, size.height),
          const Radius.circular(3),
        ),
        Paint()..color = col,
      );
    }
  }

  @override
  bool shouldRepaint(_JourneyPainter old) =>
      old.v != v || old.empty != empty || old.late != late;
}

/// The flame, alive: a soft glow behind it breathes a few times and then rests.
///
/// The first-run card is the app's first impression after the tour, and a still logo
/// on a white card reads as a placeholder. Three breaths, not a loop — a loop is a
/// repaint for as long as the screen is open, for an effect that has made its point.
class _Ember extends StatefulWidget {
  final double size;
  const _Ember({required this.size});
  @override
  State<_Ember> createState() => _EmberState();
}

class _EmberState extends State<_Ember> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Two breaths: `count` is half-cycles when reversing (see _BreathingDot).
    if (!reduceMotion(context) && !_c.isAnimating && _c.value == 0) {
      _c.repeat(reverse: true, count: 4);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, child) {
            final t = Curves.easeInOut.transform(_c.value);
            return Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: widget.size * (0.78 + 0.22 * t),
                  height: widget.size * (0.78 + 0.22 * t),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        c.accentHi.withValues(alpha: 0.30 + 0.15 * t),
                        c.accentHi.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
                child!,
              ],
            );
          },
          child: Container(
            width: widget.size * 0.82,
            height: widget.size * 0.82,
            decoration: BoxDecoration(
              color: c.accentSoft,
              shape: BoxShape.circle,
            ),
            child: LogoMark(size: widget.size * 0.82, color: c.accent),
          ),
        ),
      ),
    );
  }
}
