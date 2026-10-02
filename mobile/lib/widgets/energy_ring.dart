/// The day's budget as a ring — eaten against target — with what is left in its centre.
///
/// "Left to eat" is the number people open the app to read, and for a long time it was
/// only a number: 44pt digits over a 5px bar. A ring makes the same reading at a glance
/// from across a table, and gives the moment of logging something a visible
/// consequence — the arc moves, the number counts down to meet it.
///
/// Over target the ring does not just turn amber: it laps. The full ring dims and the
/// overflow runs past the top in solid amber, so "how far over" is as readable as
/// "how much left" was.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';
import 'motion.dart';

class EnergyRing extends StatefulWidget {
  final int eaten;
  final double target;
  final double size;
  const EnergyRing({
    super.key,
    required this.eaten,
    required this.target,
    this.size = 208,
  });

  @override
  State<EnergyRing> createState() => _EnergyRingState();
}

class _EnergyRingState extends State<EnergyRing> with TickerProviderStateMixin {
  /// Drives both the arc and the number, so they can never disagree mid-flight.
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Dur.hero,
  );

  /// The head's flare when something is logged.
  late final AnimationController _flare = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  // Where the current animation started and where it is going.
  double _fromEaten = 0, _toEaten = 0;
  double _fromLeft = 0, _toLeft = 0;
  bool _arrival = true;

  @override
  void initState() {
    super.initState();
    _toEaten = widget.eaten.toDouble();
    _toLeft = widget.target - widget.eaten;
    // Arrival: the arc sweeps up from nothing and the number counts up to what is
    // left. Both "fill in" — the ring is being read for the first time.
    _fromEaten = 0;
    _fromLeft = 0;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.status == AnimationStatus.dismissed && _c.value == 0) {
      _c.duration = motion(context, Dur.hero);
      _c.forward();
    }
  }

  double get _t => _c.value;
  double get _numT => Ease.enter.transform(_t);

  /// The arc lands with a touch of overshoot on a change, but not on arrival — a ring
  /// that overshoots while it is first being read looks like it miscounted.
  double get _arcT =>
      _arrival ? Ease.enter.transform(_t) : Ease.settle.transform(_t);

  double get _shownEaten => _fromEaten + (_toEaten - _fromEaten) * _arcT;
  double get _shownLeft => _fromLeft + (_toLeft - _fromLeft) * _numT;

  @override
  void didUpdateWidget(EnergyRing old) {
    super.didUpdateWidget(old);
    if (old.eaten == widget.eaten && old.target == widget.target) return;
    // From wherever it is right now, so a second add mid-animation continues smoothly
    // instead of snapping back to the first one's start.
    _fromEaten = _shownEaten;
    _fromLeft = _shownLeft;
    _toEaten = widget.eaten.toDouble();
    _toLeft = widget.target - widget.eaten;
    _arrival = false;
    _c.duration = motion(context, const Duration(milliseconds: 820));
    _c.forward(from: 0);
    if (widget.eaten > old.eaten && !reduceMotion(context)) {
      _flare.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    _flare.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final over = widget.eaten > widget.target;
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: Listenable.merge([_c, _flare]),
          builder: (context, _) {
            final frac = widget.target <= 0 ? 0.0 : _shownEaten / widget.target;
            final left = _shownLeft;
            return CustomPaint(
              painter: _RingPainter(
                frac: math.max(0, frac),
                flare: _flare.value,
                track: c.dark ? c.line : c.sunken,
                accent: c.accent,
                accentHi: c.accentHi,
                warn: c.warn,
                surface: c.surface,
                dark: c.dark,
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      over ? 'OVER BY' : 'LEFT TO EAT',
                      style: labelStyle(c)
                          .copyWith(color: over ? c.warn : c.ink3),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      left.abs().round().toString(),
                      style: display(c, size: 50, color: over ? c.warn : c.ink),
                    ),
                    const SizedBox(height: 6),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: 'of ',
                            style: sans(c, size: 12.5, color: c.ink3),
                          ),
                          TextSpan(
                            text: widget.target.round().toString(),
                            style: mono(c, size: 12.5, color: c.ink2),
                          ),
                          TextSpan(
                            text: ' kcal',
                            style: sans(c, size: 12.5, color: c.ink3),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double frac, flare;
  final Color track, accent, accentHi, warn, surface;
  final bool dark;
  const _RingPainter({
    required this.frac,
    required this.flare,
    required this.track,
    required this.accent,
    required this.accentHi,
    required this.warn,
    required this.surface,
    required this.dark,
  });

  static const _stroke = 15.0;
  static const _top = -math.pi / 2;

  @override
  void paint(Canvas canvas, Size size) {
    final o = size.center(Offset.zero);
    final r = size.width / 2 - _stroke / 2 - 6;
    final rect = Rect.fromCircle(center: o, radius: r);

    // The instrument's bezel: fine ticks outside the ring, a longer one every quarter.
    // Texture that says "gauge" without a word, kept faint so it never competes.
    final tick = Paint()
      ..color = (dark ? Colors.white : Colors.black).withValues(
        alpha: dark ? 0.10 : 0.07,
      )
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 60; i++) {
      final a = _top + i / 60 * math.pi * 2;
      final long = i % 15 == 0;
      final r0 = r + _stroke / 2 + 3, r1 = r0 + (long ? 5 : 2.5);
      canvas.drawLine(
        o + Offset(math.cos(a), math.sin(a)) * r0,
        o + Offset(math.cos(a), math.sin(a)) * r1,
        tick,
      );
    }

    canvas.drawCircle(
      o,
      r,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = _stroke,
    );

    if (frac <= 0.0005) return;

    final over = frac > 1;
    final main = math.min(frac, 1.0);
    final sweep = main * math.pi * 2;

    // A soft glow under the arc — the ring reads as lit rather than printed. Two wide,
    // faint strokes rather than a MaskFilter blur: Impeller keeps no raster cache, so
    // whatever is here is re-rendered on every frame that anything on Today animates,
    // and a blur is the costliest thing that could be. Swapping it did NOT measurably
    // change raster time on the emulator (which sits at ~16ms a frame either way — see
    // lib/perf.dart), so this is the cheaper choice, not a fix for a measured cost.
    final glow = (over ? warn : accentHi);
    for (final (w, a) in [
      (_stroke + 12, dark ? 0.10 : 0.06),
      (_stroke + 6, dark ? 0.16 : 0.10),
    ]) {
      canvas.drawArc(
        rect,
        _top,
        sweep,
        false,
        Paint()
          ..color = glow.withValues(alpha: a)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = w,
      );
    }

    // Butt caps on the arc and the round ends drawn by hand: a round-capped arc under a
    // sweep gradient puts the gradient's seam inside the start cap, which then takes the
    // bright END colour and reads as a glitch at twelve o'clock.
    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.butt;
    if (over) {
      arcPaint.color = warn.withValues(alpha: 0.38);
    } else {
      arcPaint.shader = SweepGradient(
        startAngle: 0,
        endAngle: math.max(sweep, 0.001),
        colors: [accent, Color.lerp(accent, accentHi, 0.85)!],
        transform: const GradientRotation(_top),
      ).createShader(rect);
    }
    canvas.drawArc(rect, _top, sweep, false, arcPaint);

    Offset at(double a) => o + Offset(math.cos(a), math.sin(a)) * r;
    final startCap = Paint()
      ..color = over ? warn.withValues(alpha: 0.38) : accent;
    canvas.drawCircle(at(_top), _stroke / 2, startCap);

    double headAngle = _top + sweep;
    Color headColor = over
        ? warn.withValues(alpha: 0.38)
        : Color.lerp(accent, accentHi, 0.85)!;

    if (over) {
      // The second lap: the overflow in solid amber from the top.
      final extra = math.min(frac - 1, 1.0) * math.pi * 2;
      canvas.drawArc(
        rect,
        _top,
        extra,
        false,
        Paint()
          ..color = warn
          ..style = PaintingStyle.stroke
          ..strokeWidth = _stroke
          ..strokeCap = StrokeCap.butt,
      );
      canvas.drawCircle(at(_top), _stroke / 2, Paint()..color = warn);
      headAngle = _top + extra;
      headColor = warn;
    }

    canvas.drawCircle(at(headAngle), _stroke / 2, Paint()..color = headColor);

    // The head: a bright bead where the day has got to, flaring when something lands.
    final f = flare <= 0 ? 0.0 : math.sin(flare * math.pi);
    final head = at(headAngle);
    if (f > 0) {
      canvas.drawCircle(
        head,
        _stroke * (0.9 + 0.9 * f),
        Paint()
          ..color = (over ? warn : accentHi).withValues(alpha: 0.30 * f)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }
    canvas.drawCircle(head, _stroke * 0.24 + 1.5 * f, Paint()..color = surface);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.frac != frac ||
      old.flare != flare ||
      old.accent != accent ||
      old.track != track ||
      old.dark != dark;
}
