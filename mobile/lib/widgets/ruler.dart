/// A ruler you drag under a fixed needle — the way a scale's dial moves, not a form's.
///
/// The weigh-in was a number with − and + either side: thirty taps to go from 75 to 82,
/// or a keyboard. A ruler gets anywhere in one flick and lands exactly with a nudge,
/// and every 0.1 it passes is a haptic detent, so a reading can be set without looking
/// at the digits at all. Typing still works — the number above it is a text field —
/// because a ruler is the fast way for most people and the slow way for some.
///
/// Built on its own drag and physics rather than a scroll view. The range is wide
/// (25–350 kg is 3,250 steps), and a scroll view would lay out the whole of it; this
/// paints only the forty-odd ticks on screen, and the value is a single double that
/// the gesture, the fling and the snap all move.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../theme.dart';
import 'motion.dart';

class Ruler extends StatefulWidget {
  final double value, min, max;

  /// The size of one detent in the value's own units — 0.1 kg, 1 cm.
  final double step;

  /// A tall tick with a label every [majorEvery] steps, a middle one every [midEvery].
  final int majorEvery, midEvery;
  final ValueChanged<double> onChanged;
  final String Function(double v) label;
  final double spacing;

  const Ruler({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.step = 0.1,
    this.majorEvery = 10,
    this.midEvery = 5,
    this.spacing = 10,
    String Function(double v)? label,
  }) : label = label ?? _plain;

  static String _plain(double v) => v.round().toString();

  @override
  State<Ruler> createState() => _RulerState();
}

class _RulerState extends State<Ruler> with SingleTickerProviderStateMixin {
  /// Position in steps from [Ruler.min]. Continuous while moving; whole once settled.
  late double _pos = _toPos(widget.value);
  late final AnimationController _sim = AnimationController.unbounded(vsync: this)
    ..addListener(() => _moveTo(_sim.value, fromSim: true));

  /// The whole step last reported — the detent the haptics and [Ruler.onChanged] fire on.
  late int _reported = _pos.round();

  double get _maxPos => ((widget.max - widget.min) / widget.step).roundToDouble();
  double _toPos(double v) => ((v - widget.min) / widget.step).clamp(0, _maxPosOf(widget));
  static double _maxPosOf(Ruler w) => ((w.max - w.min) / w.step).roundToDouble();

  /// True while gliding to a value set from OUTSIDE (typed into the field). That glide
  /// must not report the steps it passes: each report would write an intermediate
  /// value back into the field the user is typing in.
  bool _quiet = false;

  void _moveTo(double p, {bool fromSim = false}) {
    final clamped = p.clamp(0.0, _maxPos);
    if (fromSim && clamped != p) _sim.stop();
    setState(() => _pos = clamped);
    final whole = clamped.round();
    if (_quiet) return;
    if (whole != _reported) {
      _reported = whole;
      Haptics.tick();
      widget.onChanged(_valueAt(whole));
    }
  }

  /// In whole steps and divided once at the end, so step 824 of 0.1 kg from 25 is 82.4
  /// and not 82.40000000000001 — a value that would be stored, not just shown.
  double _valueAt(int whole) {
    final k = (1 / widget.step).round();
    return ((widget.min * k).round() + whole) / k;
  }

  /// Settle on the nearest whole step with a spring, from wherever the motion left it.
  void _snap([double velocity = 0]) {
    final target = _pos.roundToDouble().clamp(0.0, _maxPos);
    if ((target - _pos).abs() < 0.001 && velocity.abs() < 0.01) return;
    _sim.value = _pos;
    _sim.animateWith(SpringSimulation(
      const SpringDescription(mass: 1, stiffness: 300, damping: 30),
      _pos,
      target,
      velocity,
    ));
  }

  void _fling(double velocity) {
    if (velocity.abs() < 4) return _snap(velocity);
    final f = FrictionSimulation(0.12, _pos, velocity);
    // Land on a whole step: aim the friction at where it would have stopped, rounded,
    // so there is one continuous glide rather than a slide followed by a correction.
    final end = f.finalX.roundToDouble().clamp(0.0, _maxPos);
    final glide = (end - _pos).sign == velocity.sign && (end - _pos).abs() > 1
        ? FrictionSimulation.through(_pos, end, velocity, velocity.sign * 0.6)
        : f;
    _sim.value = _pos;
    _sim.animateWith(glide).whenCompleteOrCancel(() {
      if (mounted && !_dragging) _snap();
    });
  }

  bool _dragging = false;

  @override
  void didUpdateWidget(Ruler old) {
    super.didUpdateWidget(old);
    // Typed or stepped from outside: glide there rather than jump, unless the change
    // is the one this ruler just reported.
    final want = _toPos(widget.value);
    if ((want - _pos).abs() > 0.5 && !_dragging) {
      _reported = want.round();
      _quiet = true;
      _sim.value = _pos;
      _sim
          .animateWith(SpringSimulation(
            const SpringDescription(mass: 1, stiffness: 220, damping: 28),
            _pos,
            want,
            0,
          ))
          .whenCompleteOrCancel(() => _quiet = false);
    }
  }

  @override
  void dispose() {
    _sim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Semantics(
      slider: true,
      value: widget.label(widget.value),
      increasedValue: widget.label(_valueAt(math.min(_reported + 1, _maxPos.round()))),
      decreasedValue: widget.label(_valueAt(math.max(_reported - 1, 0))),
      onIncrease: () => _moveTo(_reported + 1.0),
      onDecrease: () => _moveTo(_reported - 1.0),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) {
          _dragging = true;
          _quiet = false;
          _sim.stop();
          _reported = _pos.round();
        },
        onHorizontalDragUpdate: (d) => _moveTo(_pos - d.delta.dx / widget.spacing),
        onHorizontalDragEnd: (d) {
          _dragging = false;
          _fling(-d.velocity.pixelsPerSecond.dx / widget.spacing);
        },
        onHorizontalDragCancel: () {
          _dragging = false;
          _snap();
        },
        child: SizedBox(
          height: 78,
          width: double.infinity,
          child: CustomPaint(
            painter: _RulerPainter(
              pos: _pos,
              spacing: widget.spacing,
              maxPos: _maxPos,
              majorEvery: widget.majorEvery,
              midEvery: widget.midEvery,
              base: (widget.min / widget.step).round(),
              labelOf: (i) => widget.label(_valueAt(i)),
              tick: c.ink3,
              text: mono(c, size: 11, color: c.ink3),
            ),
            foregroundPainter: _NeedlePainter(c.accent),
          ),
        ),
      ),
    );
  }
}

class _RulerPainter extends CustomPainter {
  final double pos, spacing, maxPos;
  final int majorEvery, midEvery;

  /// The minimum, in whole steps — what turns a position into a value for choosing
  /// which ticks are major.
  final int base;
  final String Function(int i) labelOf;
  final Color tick;
  final TextStyle text;
  _RulerPainter({
    required this.pos,
    required this.spacing,
    required this.maxPos,
    required this.majorEvery,
    required this.midEvery,
    required this.base,
    required this.labelOf,
    required this.tick,
    required this.text,
  });

  /// Labels are laid out once per value and fade step, and reused — a fling repaints
  /// every frame, and re-shaping the same handful of strings sixty times a second is
  /// wasted work.
  static final Map<String, TextPainter> _labels = {};

  /// Ticks fade out toward both edges, so the ruler reads as continuing past what is
  /// shown rather than as a strip that stops.
  ///
  /// Computed per tick here rather than with a ShaderMask over the whole ruler. The
  /// mask was the obvious way and it rendered in tests (Skia) but did nothing at all
  /// on the device (Impeller) — every edge tick fully opaque — so the fade lives in
  /// the arithmetic, which every renderer agrees on.
  static double _edge(double x, double w) {
    double ramp(double t) {
      final k = (t / 0.24).clamp(0.0, 1.0);
      return k * k * (3 - 2 * k);
    }

    return ramp(x / w) * ramp(1 - x / w);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final half = (cx / spacing).ceil() + 1;
    final first = math.max(0, pos.floor() - half);
    final last = math.min(maxPos.toInt(), pos.ceil() + half);
    final p = Paint()..strokeCap = StrokeCap.round;
    for (var i = first; i <= last; i++) {
      final x = cx + (i - pos) * spacing;
      final fade = _edge(x, size.width);
      if (fade <= 0.01) continue;
      // By VALUE, not by position on the ruler: counted from the minimum, a ruler of
      // birth years starting at 1926 put its labels on 1986, 1996, 2006.
      final v = base + i;
      final major = v % majorEvery == 0;
      final mid = !major && v % midEvery == 0;
      final h = major ? 30.0 : (mid ? 21.0 : 13.0);
      p.color = tick.withValues(alpha: (major ? 0.9 : (mid ? 0.55 : 0.32)) * fade);
      p.strokeWidth = major ? 2 : 1.5;
      canvas.drawLine(Offset(x, 6), Offset(x, 6 + h), p);
      if (major) {
        final s = labelOf(i);
        final step = (fade * 8).round();
        if (step == 0) continue;
        final tp = _labels.putIfAbsent(
            '$s|$step|${text.color}',
            () => TextPainter(
                  text: TextSpan(
                      text: s,
                      style: text.copyWith(
                          color: text.color!.withValues(alpha: text.color!.a * step / 8))),
                  textDirection: TextDirection.ltr,
                )..layout());
        tp.paint(canvas, Offset(x - tp.width / 2, 44));
      }
    }
  }

  @override
  bool shouldRepaint(_RulerPainter old) => old.pos != pos || old.tick != tick;
}

/// The fixed reading line, over the moving ticks.
class _NeedlePainter extends CustomPainter {
  final Color color;
  const _NeedlePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(cx - 1.75, 0, 3.5, 42), const Radius.circular(2)),
        Paint()..color = color);
    canvas.drawCircle(Offset(cx, 0), 4.5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_NeedlePainter old) => old.color != color;
}
