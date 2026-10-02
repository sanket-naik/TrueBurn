/// Shared UI primitives. Deliberately few — this app is scanned and operated, not read,
/// so the craft goes into information density and into how things respond to a touch,
/// rather than into chrome.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme.dart';
import 'motion.dart';

class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color? borderColor;

  /// Makes the whole card a control, pressing in under the finger.
  final VoidCallback? onTap;
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.borderColor,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    // Light mode lifts on a shadow and drops the hairline box; dark mode has no
    // readable shadow, so the line stays. A border passed in is a *state* — amber for
    // a warning — and always draws.
    final border = borderColor ?? (c.dark ? c.line : null);
    final card = AnimatedContainer(
      duration: Dur.base,
      curve: Ease.standard,
      padding: padding,
      decoration: BoxDecoration(
        color: c.surface,
        border: border == null
            ? null
            : Border.all(color: border, width: borderColor == null ? 1 : 1.3),
        borderRadius: BorderRadius.circular(20),
        boxShadow: cardShadow(c),
      ),
      child: child,
    );
    return onTap == null
        ? card
        : Pressable(onTap: onTap, scale: 0.985, child: card);
  }
}

/// A card's heading: an icon tile, a title, an optional line under it, and whatever
/// belongs at the right — usually the card's one action.
///
/// The icon is what makes a page of cards scannable. With text-only titles every card
/// had to be read to be found; with a glyph in a tinted tile the eye lands on "food" or
/// "water" before reading anything.
class CardHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final Widget? subtitle;
  final Widget? trailing;
  final Color? tone;
  const CardHeader({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.tone,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final t = tone ?? c.accent;
    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: Color.alphaBlend(
              t.withValues(alpha: c.dark ? 0.16 : 0.10),
              c.surface,
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, size: 20, color: t),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: cardTitle(c)),
              if (subtitle != null) ...[const SizedBox(height: 1), subtitle!],
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}

class Label extends StatelessWidget {
  final String text;
  final Color? color;
  const Label(this.text, {super.key, this.color});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Text(
      text.toUpperCase(),
      style: labelStyle(c).copyWith(color: color ?? c.ink3),
    );
  }
}

class Num extends StatelessWidget {
  final String text;
  final double size;
  final Color? color;
  final FontWeight weight;
  const Num(
    this.text, {
    super.key,
    this.size = 13,
    this.color,
    this.weight = FontWeight.w500,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    // Small figures read as instrument output and stay mono; large ones switch to the
    // sans face, where Android's monospace would look clumsy rather than precise.
    return Text(
      text,
      style: size >= 18
          ? display(c, size: size, color: color)
          : mono(c, size: size, color: color, weight: weight),
    );
  }
}

class Pill extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final Color? tone;
  final bool monoFont;

  /// Spoken label. Required in spirit for symbol-only buttons — "−", "+", "×" announce
  /// as punctuation or as nothing at all otherwise.
  final String? semanticLabel;
  const Pill(
    this.label, {
    super.key,
    this.onTap,
    this.tone,
    this.monoFont = false,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final col = tone ?? c.ink;
    // One spoken label: without excludeSemantics the text inside was read as well,
    // so "+250" announced as "Add 250 millilitres, plus 250".
    return Semantics(
      button: true,
      label: semanticLabel ?? label,
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable.scaleOnly(
        enabled: onTap != null,
        scale: 0.94,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(999),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                border: Border.all(color: tone ?? c.line, width: 1.2),
                borderRadius: BorderRadius.circular(999),
              ),
              alignment: Alignment.center,
              child: Text(
                label,
                style: monoFont
                    ? mono(c, size: 12.5, color: col)
                    : TextStyle(
                        fontSize: 13.5,
                        color: col,
                        fontWeight: FontWeight.w600,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool ghost;
  final IconData? icon;
  const PrimaryButton(
    this.label, {
    super.key,
    this.onTap,
    this.ghost = false,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final enabled = onTap != null;
    final fg = ghost ? c.ink : (enabled ? c.onAccent : c.ink3);
    // A faint top-lit gradient rather than a flat fill: the one control on a card
    // that is asking to be pressed should look like it can be.
    final fill = ghost
        ? null
        : enabled
        ? LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color.lerp(c.accent, c.accentHi, 0.22)!, c.accent],
          )
        : null;
    return Pressable.scaleOnly(
      enabled: enabled,
      child: AnimatedContainer(
        duration: Dur.base,
        decoration: BoxDecoration(
          color: ghost ? c.surface : (enabled ? null : c.line),
          gradient: fill,
          borderRadius: BorderRadius.circular(14),
          border: ghost ? Border.all(color: c.line, width: 1.2) : null,
          boxShadow: !ghost && enabled && !c.dark
              ? [
                  BoxShadow(
                    color: c.accent.withValues(alpha: 0.28),
                    blurRadius: 14,
                    spreadRadius: -6,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 14),
              alignment: Alignment.center,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 19, color: fg),
                    const SizedBox(width: 7),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: fg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Same geometry as [PrimaryButton] so a Cancel/Save pair matches in height and
/// corner radius. Pairing a pill with a rounded rectangle looked like an accident.
class SecondaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  const SecondaryButton(this.label, {super.key, this.onTap, this.icon});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Pressable.scaleOnly(
      enabled: onTap != null,
      child: Material(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 14),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border.all(color: c.line, width: 1.2),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 18, color: c.ink2),
                  const SizedBox(width: 7),
                ],
                Flexible(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class StateChip extends StatelessWidget {
  final String label;
  final bool measured;
  const StateChip(this.label, {super.key, required this.measured});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final fg = measured ? c.accent : c.warn;
    return AnimatedContainer(
      duration: Dur.slow,
      curve: Ease.standard,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: measured ? c.accentSoft : c.warnSoft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _BreathingDot(color: fg, breathing: !measured),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              color: fg,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// The chip's dot. While the number is still an estimate it breathes — slowly, a
/// "working on it" rather than an alert — and once it is measured it holds still,
/// because a finished measurement has nothing left to say.
class _BreathingDot extends StatefulWidget {
  final Color color;
  final bool breathing;
  const _BreathingDot({required this.color, required this.breathing});
  @override
  State<_BreathingDot> createState() => _BreathingDotState();
}

class _BreathingDotState extends State<_BreathingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_BreathingDot old) {
    super.didUpdateWidget(old);
    _sync();
  }

  bool _breathed = false;

  /// Breathes once and then rests — a continuous loop is a 60fps repaint for as long
  /// as Today is open, which is battery spent on a chip. A counted repeat on the
  /// ticker rather than a loop stopped by a timer: an even count ends exactly at rest,
  /// and nothing is left pending if the chip goes away.
  ///
  /// `count` is HALF-cycles when reversing — each direction is one repeat. Read as
  /// whole breaths, an earlier count of 6 kept the screen redrawing at 60fps for 10.8s
  /// after every arrival on Today — measured on the emulator, not guessed. One breath
  /// (3s) says "still working on it"; more was battery.
  void _sync() {
    if (widget.breathing && !reduceMotion(context)) {
      if (!_breathed) {
        _breathed = true;
        _c.repeat(reverse: true, count: 2);
      }
    } else {
      _breathed = false;
      _c.value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// Its own layer: the dot changes every frame while it breathes, and without a
  /// boundary each of those frames re-recorded the whole hero card around it.
  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: AnimatedBuilder(
      animation: _c,
      builder: (_, _) {
        final t = Curves.easeInOut.transform(_c.value);
        return SizedBox(
          width: 9,
          height: 9,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 5 + 4 * t,
                height: 5 + 4 * t,
                decoration: BoxDecoration(
                  color: widget.color.withValues(alpha: 0.35 * (1 - t)),
                  shape: BoxShape.circle,
                ),
              ),
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  color: widget.color,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class Meter extends StatelessWidget {
  final double pct;
  final bool over;
  final bool thin;
  final double? markAt;
  const Meter(
    this.pct, {
    super.key,
    this.over = false,
    this.thin = false,
    this.markAt,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final h = thin ? 5.0 : 7.0;
    return LayoutBuilder(
      builder: (_, box) {
        return SizedBox(
          height: h,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                decoration: BoxDecoration(
                  color: c.sunken,
                  borderRadius: BorderRadius.circular(h),
                ),
              ),
              // Eased rather than snapped: a bar that jumps on every tap reads as a
              // redraw, one that moves reads as a change.
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: (pct.clamp(0, 100)) / 100),
                duration: motion(context, const Duration(milliseconds: 700)),
                curve: Ease.enter,
                builder: (_, v, _) => FractionallySizedBox(
                  widthFactor: v,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: over
                            ? [c.warn.withValues(alpha: 0.8), c.warn]
                            : [
                                c.accent,
                                Color.lerp(c.accent, c.accentHi, 0.45)!,
                              ],
                      ),
                      borderRadius: BorderRadius.circular(h),
                    ),
                  ),
                ),
              ),
              if (markAt != null)
                Positioned(
                  left: box.maxWidth * (markAt!.clamp(0, 100) / 100),
                  top: -2,
                  bottom: -2,
                  child: Container(
                    width: 2,
                    color: c.ink.withValues(alpha: 0.45),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class Notice extends StatelessWidget {
  final String text;
  final String tone; // plain | warn | accent
  const Notice(this.text, {super.key, this.tone = 'plain'});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final bg = tone == 'warn'
        ? c.warnSoft
        : (tone == 'accent' ? c.accentSoft : c.sunken);
    final fg = tone == 'warn' ? c.warn : (tone == 'accent' ? c.accent : c.ink2);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 12.5, color: fg, height: 1.45),
      ),
    );
  }
}

/// A segmented control with one sliding thumb.
///
/// It used to be a row of separately bordered boxes with the selected one tinted, which
/// is a form's idiom — and switching jumped, so the eye had to find the new selection
/// rather than follow it. Now the selection is a single lifted thumb that travels.
class SegControl<T> extends StatelessWidget {
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;
  final bool compact;
  const SegControl({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final n = options.length;
    final i = options.indexWhere((o) => o.$1 == value);
    final h = compact ? 34.0 : 42.0;
    final r = compact ? 10.0 : 12.0;
    return Container(
      height: h,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.sunken,
        borderRadius: BorderRadius.circular(r + 3),
        border: c.dark ? Border.all(color: c.line) : null,
      ),
      child: Stack(
        children: [
          if (i >= 0)
            AnimatedAlign(
              duration: motion(context, Dur.base),
              curve: Ease.enter,
              alignment: Alignment(n == 1 ? 0 : -1 + 2 * i / (n - 1), 0),
              child: FractionallySizedBox(
                widthFactor: 1 / n,
                heightFactor: 1,
                child: Container(
                  decoration: BoxDecoration(
                    color: c.dark ? c.accentSoft : c.surface,
                    borderRadius: BorderRadius.circular(r),
                    boxShadow: c.dark
                        ? null
                        : [
                            BoxShadow(
                              color: c.shadow.withValues(alpha: 0.10),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                  ),
                ),
              ),
            ),
          Row(
            children: [
              for (final o in options)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: o.$1 == value,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (o.$1 == value) return;
                        Haptics.tick();
                        onChanged(o.$1);
                      },
                      child: Center(
                        child: AnimatedDefaultTextStyle(
                          duration: motion(context, Dur.quick),
                          style: TextStyle(
                            fontFamily: sansFamily,
                            fontSize: compact ? 12.5 : 13.5,
                            color: o.$1 == value
                                ? (c.dark ? c.accentHi : c.accent)
                                : c.ink2,
                            fontWeight: o.$1 == value
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                          child: Text(
                            o.$2,
                            maxLines: 1,
                            overflow: TextOverflow.fade,
                            softWrap: false,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Bottom sheet with the app's own chrome rather than Material's default.
/// Swap one piece of UI for another with a short slide-and-fade rather than a hard cut.
///
/// The direction is derived from the key, so the outgoing and incoming halves travel
/// the same way and it reads as a push rather than a crossfade in place: pass
/// `forward: true` for the child that represents going deeper (a confirmation, a next
/// step) and it enters from the right while the one it replaces leaves to the left.
///
/// Heights should match between the two children — this stacks them during the
/// transition, so a large height difference will jump. Use [SmoothReveal] for that.
class SmoothSwap extends StatelessWidget {
  final Widget child;

  /// Identifies the child, and decides which way it travels.
  final bool forward;

  final Duration duration;

  const SmoothSwap({
    super.key,
    required this.child,
    required this.forward,
    this.duration = const Duration(milliseconds: 260),
  });

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: duration,
    switchInCurve: Curves.easeOutCubic,
    switchOutCurve: Curves.easeInCubic,
    transitionBuilder: (child, anim) {
      final dir = (child.key == ValueKey(forward)) == forward ? 0.07 : -0.07;
      return FadeTransition(
        opacity: anim,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: Offset(dir, 0),
            end: Offset.zero,
          ).animate(anim),
          child: child,
        ),
      );
    },
    child: KeyedSubtree(key: ValueKey(forward), child: child),
  );
}

/// Show or hide something with its height animating rather than snapping.
///
/// For the cases [SmoothSwap] cannot cover: a warning that appears, a control that
/// becomes irrelevant. The card grows into it instead of the rest of the page jumping.
class SmoothReveal extends StatelessWidget {
  final bool visible;
  final Widget child;
  final Duration duration;

  const SmoothReveal({
    super.key,
    required this.visible,
    required this.child,
    this.duration = const Duration(milliseconds: 240),
  });

  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration: duration,
    curve: Curves.easeOutCubic,
    alignment: Alignment.topCenter,
    child: AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: duration,
      child: visible ? child : const SizedBox(width: double.infinity),
    ),
  );
}

/// [scrollable] false hands the child a **bounded** box instead of wrapping it in a
/// scroll view, so a sheet with a long list can own a lazy `ListView.builder` rather
/// than having every row built eagerly inside someone else's `SingleChildScrollView`.
/// Nesting the two is also the bug that once made settings completely unscrollable.
///
/// [footerVisible], when given, shows and hides the pinned footer — for a sheet whose
/// footer only belongs to one of its states (the food picker's "Add your own food" is
/// meaningless once a food has been picked).
Future<T?> showAppSheet<T>(
  BuildContext context,
  WidgetBuilder builder, {
  WidgetBuilder? footer,
  bool scrollable = true,
  ValueListenable<bool>? footerVisible,
}) {
  // The scrim is the one thing fixed at open; it is behind the sheet, plain black, and
  // only its strength differs by theme. Everything ON the sheet reads the palette live
  // (see the builder below and `bottomSheetTheme`), so a theme switched while the sheet
  // is open repaints the sheet too.
  final barrier = Colors.black.withValues(alpha: AppTheme.of(context).dark ? 0.5 : 0.38);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    barrierColor: barrier,
    // Slower in than the default and quicker out: arriving content is read, leaving
    // content is not.
    sheetAnimationStyle: AnimationStyle(
      duration: motion(context, const Duration(milliseconds: 380)),
      reverseDuration: motion(context, const Duration(milliseconds: 240)),
    ),
    // No backgroundColor or shape here: passed as arguments they are frozen at open.
    // Left to `bottomSheetTheme`, the sheet takes them from the live theme.
    builder: (ctx) {
      final c = AppTheme.of(ctx);
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.88,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 38,
                  height: 4.5,
                  decoration: BoxDecoration(
                    color: c.ink3.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                Flexible(
                  child: scrollable
                      ? SingleChildScrollView(child: builder(ctx))
                      : builder(ctx),
                ),
                // Pinned: "Add your own food" sat below seventy list items, so reaching it
                // meant scrolling the entire catalogue.
                if (footer != null)
                  ValueListenableBuilder<bool>(
                    valueListenable: footerVisible ?? const _Always(),
                    builder: (ctx, show, _) => SmoothReveal(
                      visible: show,
                      child: Container(
                        decoration: BoxDecoration(
                          color: c.surface,
                          border: Border(top: BorderSide(color: c.line)),
                        ),
                        padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                        child: footer(ctx),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Confirm an action and offer to take it back.
///
/// The messenger is looked up before anything else happens, so this is safe to call
/// straight after `Navigator.pop` from inside a sheet that is closing — the bar lands
/// on Today, where the change it describes is visible. A new one always replaces the
/// last: only the most recent action is still exactly undoable (see `Store.undoable`),
/// and two stacked Undo bars would let the older one quietly do nothing.
void showUndo(
  BuildContext context,
  String message,
  bool Function() undo, {
  IconData icon = Icons.check_circle_rounded,
}) {
  final c = AppTheme.of(context);
  final m = ScaffoldMessenger.of(context);
  m.hideCurrentSnackBar();
  m.showSnackBar(
    SnackBar(
      // Five seconds, not the default four: long enough to notice the mistake after
      // the action, which is when an Undo is wanted.
      duration: const Duration(seconds: 5),
      persist: false,
      content: Row(
        children: [
          Icon(icon, size: 18, color: c.dark ? c.accent : c.accentHi),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message, maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () {
          if (undo()) Haptics.tick();
        },
      ),
    ),
  );
}

/// A listenable that is always true, for a footer nobody hides.
class _Always implements ValueListenable<bool> {
  const _Always();
  @override
  bool get value => true;
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
}
