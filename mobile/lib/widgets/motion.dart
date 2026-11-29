/// How this app moves — one vocabulary, so every screen moves the same way.
///
/// Motion here is information first. A number that counts to its new value reads as a
/// change rather than a redraw; a card that presses in under the finger confirms the
/// touch before anything else has had time to happen; a list that arrives in order says
/// where to start reading. Decoration that carries nothing is left out — this is an app
/// opened several times a day, and anything that makes it slower to read is a cost paid
/// every time.
///
/// Everything here honours the OS "remove animations" setting: [reduceMotion] collapses
/// durations to zero, so the end state is reached immediately and nothing is skipped.
library;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

/// Durations, named by role rather than by length, so a screen asks for "the time a
/// thing takes to arrive" and every arrival in the app agrees.
abstract final class Dur {
  /// A press going in. Fast: it is confirming a touch that already happened.
  static const press = Duration(milliseconds: 90);
  static const quick = Duration(milliseconds: 180);
  static const base = Duration(milliseconds: 300);
  static const slow = Duration(milliseconds: 520);

  /// The hero readouts filling in on arrival — long enough to be watched once, short
  /// enough not to be waited for.
  static const hero = Duration(milliseconds: 1100);
}

/// Curves, also by role.
abstract final class Ease {
  /// Material 3's emphasized decelerate: things arriving. Most of the distance in the
  /// first third, then a long settle — reads as quick without reading as abrupt.
  static const enter = Cubic(0.05, 0.7, 0.1, 1.0);

  /// Emphasized accelerate: things leaving. The mirror of [enter].
  static const exit = Cubic(0.3, 0.0, 0.8, 0.15);

  static const standard = Curves.easeOutCubic;

  /// A small overshoot, for something that should land with a little weight — a
  /// number, a tick, a dot. Gentler than `easeOutBack`, which wobbles at card size.
  static const settle = Cubic(0.34, 1.36, 0.64, 1.0);
}

/// Whether the user has asked the OS for less motion.
bool reduceMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// [d], or zero when motion is reduced.
Duration motion(BuildContext context, Duration d) =>
    reduceMotion(context) ? Duration.zero : d;

/// Haptics, by meaning.
///
/// All of these go through `View.performHapticFeedback` on Android, which needs no
/// permission and respects the system "touch feedback" switch — so a user who has
/// turned vibration off gets none of it without the app keeping its own setting.
abstract final class Haptics {
  /// A detent: one step of a ruler, a scrubbed chart point, a segment change.
  static void tick() => HapticFeedback.selectionClick();

  /// Something was added — a food, a glass of water.
  static void light() => HapticFeedback.lightImpact();

  /// Something was completed — a weigh-in saved, a reminder done.
  static void success() => HapticFeedback.mediumImpact();
}

// ------------------------------------------------------------------- press

/// Presses in under the finger and springs back on release.
///
/// Scale rather than a colour change because it reads at any size and on any surface,
/// including the coloured ones where an ink ripple barely shows. The release is a
/// real spring rather than a curve, so a fast tap and a long press both come back the
/// same natural way.
///
/// A tap so quick that the press-in never got far still shows: release first finishes
/// the press, then springs. Without that a brisk tap — the commonest kind — produced
/// no visible feedback at all.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// How far it presses in. 0.97 for cards and buttons; smaller targets can go
  /// further, since the same pixels are a bigger share of them.
  final double scale;

  /// Scale without taking the tap. For a child that already handles its own gesture —
  /// an InkWell, whose ripple should survive — Pressable only listens to the pointer,
  /// so it never competes with the child in the gesture arena.
  final bool scaleOnly;

  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = 0.97,
  }) : scaleOnly = false;

  /// Presses in for a child that does its own tapping. [enabled] false (a disabled
  /// button) does not move at all — pressing in promises a response.
  const Pressable.scaleOnly({
    super.key,
    required this.child,
    bool enabled = true,
    this.scale = 0.97,
  })  : scaleOnly = enabled,
        onTap = null,
        onLongPress = null;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> with SingleTickerProviderStateMixin {
  late final AnimationController _s = AnimationController.unbounded(vsync: this, value: 1);

  static const _spring = SpringDescription(mass: 1, stiffness: 520, damping: 19);

  Offset? _downAt;

  bool get _enabled =>
      widget.scaleOnly || widget.onTap != null || widget.onLongPress != null;

  void _down(PointerDownEvent e) {
    if (!_enabled || reduceMotion(context)) return;
    _downAt = e.position;
    _s.animateTo(widget.scale, duration: Dur.press, curve: Curves.easeOut);
  }

  /// A finger that travels is scrolling, not pressing. Without this every card pressed
  /// in at the start of every scroll that happened to begin on it.
  void _move(PointerMoveEvent e) {
    final at = _downAt;
    if (at == null) return;
    if ((e.position - at).distance > 10) {
      _downAt = null;
      _release();
    }
  }

  void _up(PointerEvent _) {
    if (_downAt == null) return;
    _downAt = null;
    if (_s.value > widget.scale + 0.012) {
      // Released before the press-in got anywhere: finish it, then spring.
      _s
          .animateTo(widget.scale, duration: const Duration(milliseconds: 55))
          .whenCompleteOrCancel(() {
        if (mounted) _release();
      });
    } else {
      _release();
    }
  }

  void _release() =>
      _s.animateWith(SpringSimulation(_spring, _s.value, 1, _s.velocity));

  @override
  void dispose() {
    _s.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget child = AnimatedBuilder(
      animation: _s,
      builder: (_, child) => Transform.scale(scale: _s.value, child: child),
      child: widget.child,
    );
    if (!widget.scaleOnly && _enabled) {
      child = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: child,
      );
    }
    return Listener(
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: _up,
      child: child,
    );
  }
}

// ------------------------------------------------------------------- numbers

/// A number that counts to its new value instead of replacing it.
///
/// [from] sets where the very first build starts counting — 0 for a readout that
/// should fill in on arrival, null to start at the value and move only on change.
/// Tabular figures are the caller's job (every numeric style in theme.dart has them):
/// without them the digits change width as they roll and the number shivers.
class AnimatedNumber extends StatelessWidget {
  final double value;
  final String Function(double v) format;
  final TextStyle? style;
  final double? from;
  final Duration duration;
  final Curve curve;
  final TextAlign? textAlign;

  const AnimatedNumber(
    this.value, {
    super.key,
    required this.format,
    this.style,
    this.from,
    this.duration = Dur.slow,
    this.curve = Ease.enter,
    this.textAlign,
  });

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: from ?? value, end: value),
        duration: motion(context, duration),
        curve: curve,
        builder: (_, v, _) => Text(format(v), style: style, textAlign: textAlign),
      );
}

// ------------------------------------------------------------------- arrival

/// The moment a screen appeared, shared by everything on it that staggers in.
///
/// One clock per screen, not one per card: a card scrolled off and back on is rebuilt,
/// and with its own clock it would play its entrance again in the middle of reading.
/// Against the screen's clock it can tell the entrance is long over and just appear.
///
/// Measured in FRAME time, not wall time. Frame time is what every animation runs on —
/// on a device it follows vsync, and in a widget test it follows `pump`, so the
/// headless filmstrip (test/filmstrip_test.dart) sees exactly what the phone shows. A
/// wall clock made the test's real-time image encoding look like elapsed seconds and
/// "skipped" entrances that a phone would have played.
class StaggerScope extends StatefulWidget {
  final Widget child;
  const StaggerScope({super.key, required this.child});

  static Duration? _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_StaggerClock>()?.start;

  @override
  State<StaggerScope> createState() => _StaggerScopeState();
}

Duration _frameNow() => SchedulerBinding.instance.currentFrameTimeStamp;

class _StaggerScopeState extends State<StaggerScope> {
  final Duration _start = _frameNow();
  @override
  Widget build(BuildContext context) => _StaggerClock(_start, child: widget.child);
}

class _StaggerClock extends InheritedWidget {
  final Duration start;
  const _StaggerClock(this.start, {required super.child});
  @override
  bool updateShouldNotify(_StaggerClock old) => old.start != start;
}

/// Fades and rises into place, [index] steps after its screen appeared.
///
/// Rows arriving in reading order say where to start without anyone having to look for
/// it. Short steps (45ms) and a short rise (14px): this plays every time Today is
/// opened, and anything longer turns a glance at the app into a wait.
///
/// The wait is part of the animation — an Interval — not a timer, so it runs on the
/// same ticker as the motion and cannot fire after the widget has gone.
class Entrance extends StatefulWidget {
  final int index;
  final Widget child;
  final double rise;
  final Duration step;
  const Entrance({
    super.key,
    required this.index,
    required this.child,
    this.rise = 14,
    this.step = const Duration(milliseconds: 45),
  });

  @override
  State<Entrance> createState() => _EntranceState();
}

const _entranceLength = Duration(milliseconds: 460);

class _EntranceState extends State<Entrance> with SingleTickerProviderStateMixin {
  AnimationController? _c;
  Animation<double>? _t;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c != null) return;
    final start = StaggerScope._of(context);
    final since = start == null ? Duration.zero : _frameNow() - start;
    final wait = widget.step * widget.index - since;
    // Arriving after the screen's entrance has finished — rebuilt by a scroll, say —
    // means the moment has passed: appear, do not perform.
    final late = wait + _entranceLength <= Duration.zero;
    if (reduceMotion(context) || late) {
      _c = AnimationController(vsync: this, value: 1);
      _t = _c;
      return;
    }
    final lead = wait > Duration.zero ? wait : Duration.zero;
    final total = lead + _entranceLength;
    _c = AnimationController(vsync: this, duration: total)..forward();
    _t = CurvedAnimation(
      parent: _c!,
      curve: Interval(lead.inMicroseconds / total.inMicroseconds, 1, curve: Ease.enter),
    );
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  /// The wrapper keeps ONE shape for its whole life. An earlier version returned the
  /// bare child once the entrance finished — a different tree, so Flutter remounted
  /// everything inside it, and every animation in the card (the ring, the counting
  /// numbers) restarted from zero half a second after the screen opened. Opacity at 1
  /// and a zero translation cost nothing; a changing tree costs the card's state.
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _t!,
        builder: (_, child) {
          final v = _t!.value;
          return Opacity(
            opacity: v.clamp(0.0, 1.0),
            child: Transform.translate(offset: Offset(0, (1 - v) * widget.rise), child: child),
          );
        },
        child: widget.child,
      );
}

/// One brief pulse each time [trigger] changes — the "that just changed" beat.
///
/// For a readout that updated while the eye was elsewhere: the number already counts,
/// but a count is easy to miss at the edge of vision and a 6% swell is not.
class Pulse extends StatefulWidget {
  final Object? trigger;
  final Widget child;
  final double amount;
  const Pulse({super.key, required this.trigger, required this.child, this.amount = 0.06});

  @override
  State<Pulse> createState() => _PulseState();
}

class _PulseState extends State<Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 420));

  @override
  void didUpdateWidget(Pulse old) {
    super.didUpdateWidget(old);
    if (old.trigger != widget.trigger && !reduceMotion(context)) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, child) {
          // Up fast, down slow: a swell, not a wobble.
          final t = _c.value;
          final k = t < 0.3 ? Curves.easeOut.transform(t / 0.3)
              : 1 - Curves.easeInOut.transform((t - 0.3) / 0.7);
          return Transform.scale(scale: 1 + widget.amount * k, child: child);
        },
        child: widget.child,
      );
}
