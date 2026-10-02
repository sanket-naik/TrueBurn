import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/routines.dart';
import 'screens/today.dart';
import 'screens/tour.dart';
import 'sheets/sheets.dart';
import 'notifications.dart';
import 'perf.dart' as perf;
import 'splash.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets/motion.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (perf.enabled) perf.startPerfLog();
  // The bundled fonts' licences, on the same page as every package's. OFL 1.1 asks
  // for the notice to travel with the font, and this is where an app's go.
  LicenseRegistry.addLicense(() async* {
    for (final (pkg, file) in const [
      ('Inter', 'Inter-LICENSE.txt'),
      ('Roboto Mono', 'RobotoMono-LICENSE.txt'),
    ]) {
      yield LicenseEntryWithLineBreaks([
        pkg,
      ], await rootBundle.loadString('assets/fonts/$file'));
    }
  });
  // Paint the splash immediately and do the slow work behind it, rather than awaiting
  // before runApp — that ordering leaves a blank frame on cold start.
  runApp(const TrueBurnApp());
}

class TrueBurnApp extends StatefulWidget {
  const TrueBurnApp({super.key});

  @override
  State<TrueBurnApp> createState() => _TrueBurnAppState();
}

class _TrueBurnAppState extends State<TrueBurnApp> {
  final Store store = Store();
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    final started = DateTime.now();
    await Notifications.init();
    await store.hydrate();
    // Long enough to actually read the tagline. At 1100ms the text faded in and was
    // gone again inside a blink, which is worse than not showing it — but this still
    // never pads a slow boot, only a fast one.
    final elapsed = DateTime.now().difference(started);
    const minimum = Duration(milliseconds: 1900);
    if (elapsed < minimum) await Future.delayed(minimum - elapsed);
    if (mounted) setState(() => _ready = true);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        // `auto` must keep *following* the device rather than reading it once — the OS
        // flips at dusk and the app has to flip with it.
        final device = MediaQuery.platformBrightnessOf(context);
        final isDark = switch (store.theme) {
          ThemeChoice.auto => device == Brightness.dark,
          ThemeChoice.dark => true,
          ThemeChoice.light => false,
        };
        final palette = isDark ? darkPalette : lightPalette;

        return MaterialApp(
          title: 'TrueBurn',
          debugShowCheckedModeBanner: false,
          // Android's default stretch overscroll warps the whole page at the ends,
          // which on a card layout reads as the UI breaking rather than as feedback.
          scrollBehavior: const _NoStretchScrollBehavior(),
          theme: buildTheme(
            palette,
            isDark ? Brightness.dark : Brightness.light,
          ),
          // The palette sits ABOVE the Navigator, so every route — sheets, the setup
          // flow, dialogs — reads it live. It used to be provided inside `home`, which
          // routes never see, so each sheet captured the palette as it opened and kept
          // it: switch the theme with Settings open and the sheet stayed light while
          // the text fields in it (which read the live Material theme) turned light-
          // on-light and vanished. Reported from a phone.
          builder: (context, child) => AppTheme(c: palette, child: child!),
          home: AnimatedSwitcher(
            duration: const Duration(milliseconds: 420),
            switchInCurve: Ease.enter,
            switchOutCurve: Ease.exit,
            transitionBuilder: (child, a) => FadeTransition(
              opacity: CurvedAnimation(
                parent: a,
                curve: const Interval(0.3, 1),
              ),
              child: ScaleTransition(
                scale: Tween(begin: 0.985, end: 1.0).animate(a),
                child: child,
              ),
            ),
            child: !_ready
                ? const SplashScreen()
                // The tour sits between the splash and the app rather than over it:
                // a modal on top of a screen the user cannot read yet explains
                // nothing, and dismissing it would drop them somewhere unexplained.
                : store.tourSeen
                ? Shell(store)
                : TourScreen(onDone: store.markTourSeen),
          ),
        );
      },
    );
  }
}

class _NoStretchScrollBehavior extends MaterialScrollBehavior {
  const _NoStretchScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const ClampingScrollPhysics();
}

class Shell extends StatefulWidget {
  final Store store;
  const Shell(this.store, {super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int _tab = 0;

  /// Weigh-in reminder taps already acted on. Static, because the count it compares
  /// against is static too: a Shell rebuilt later must not replay an old tap.
  static int _weighTapsSeen = 0;

  /// A tapped weigh-in reminder lands on the weigh-in itself — Today, sheet open.
  void _onWeighTap() {
    if (Notifications.openWeighIn.value <= _weighTapsSeen) return;
    _weighTapsSeen = Notifications.openWeighIn.value;
    if (_tab != 0) setState(() => _tab = 0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showWeighSheet(context, widget.store);
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Notifications.openWeighIn.addListener(_onWeighTap);
    // A cold start FROM the reminder was recorded before this screen existed.
    _onWeighTap();
    // No permission ask here any more. This used to request notifications on the
    // first frame of the app and then open Android's "Alarms & reminders" settings
    // page straight after — two interruptions before the app had done anything, for a
    // feature the user had not asked for. The ask now happens when a routine is first
    // created (see `askForReminders` in screens/routines.dart): the moment the answer
    // obviously matters, and the moment a yes is most likely.
  }

  @override
  void dispose() {
    Notifications.openWeighIn.removeListener(_onWeighTap);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back after midnight has to roll yesterday's ticks over before anything is
    // drawn, or Today shows yesterday's completions as if they were today's.
    if (state == AppLifecycleState.resumed) {
      widget.store.rolloverDay();
      // A Done tapped on the lock screen was banked by a background isolate; this is
      // where it lands in state.
      widget.store.applyPendingTicks();
      // The exact-alarm grant is given on a system settings page while this app is
      // backgrounded, so resuming is the only moment we can notice it. Every already
      // scheduled reminder was set inexact under the old answer, so they have to be
      // rewritten — the grant is worthless if it only applies to routines created after
      // it. Only on a genuine change, so the common resume stays free.
      Notifications.refreshExactAllowed().then((changed) {
        if (changed) widget.store.syncNotifications();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Scaffold(
      backgroundColor: c.ground,
      body: SafeArea(
        bottom: false,
        // Fade THROUGH with a slight rise, the destination pattern for a bottom bar:
        // the old screen is gone before the new one is legible, so two layouts never
        // show at once — which a plain crossfade did for most of its length.
        child: AnimatedSwitcher(
          duration: motion(context, const Duration(milliseconds: 300)),
          switchInCurve: Ease.enter,
          switchOutCurve: Ease.exit,
          transitionBuilder: (child, a) => FadeTransition(
            opacity: CurvedAnimation(parent: a, curve: const Interval(0.35, 1)),
            child: ScaleTransition(
              scale: Tween(begin: 0.985, end: 1.0).animate(a),
              child: child,
            ),
          ),
          child: _tab == 0
              ? TodayScreen(widget.store, key: const ValueKey('today'))
              : RoutinesScreen(widget.store, key: const ValueKey('routines')),
        ),
      ),
      bottomNavigationBar: _NavBar(
        index: _tab,
        onChanged: (i) {
          if (i == _tab) return;
          Haptics.tick();
          setState(() => _tab = i);
        },
        items: const [
          (Icons.today_outlined, Icons.today_rounded, 'Today'),
          (
            Icons.notifications_none_rounded,
            Icons.notifications_rounded,
            'Routines',
          ),
        ],
      ),
    );
  }
}

/// The tab bar: a pill that slides to the chosen tab, and an icon that fills in.
///
/// Two plain icon-and-label buttons that only changed colour made the current tab a
/// matter of reading the tint. A lifted pill behind the active icon is legible at a
/// glance, and sliding it between tabs says which way you went.
///
/// THE PILL IS PINNED TO THE ICON SLOT, not centred in the bar. It used to be centred
/// vertically in the whole item while the icon sat in the upper part of a centred
/// column, so the pill landed half on the icon and half through the label — worse
/// still with the phone's text size turned up, which made the label taller and moved
/// the icon again. Now every item lays out from the top (a fixed gap, then the 32px
/// icon slot) and the pill is positioned at exactly that slot, so the two cannot part
/// at any text size; the bar grows to fit the label instead of clipping it.
class _NavBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onChanged;
  final List<(IconData, IconData, String)> items;
  const _NavBar({
    required this.index,
    required this.onChanged,
    required this.items,
  });

  static const _top = 8.0, _slotW = 64.0, _slotH = 32.0;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final n = items.length;
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(
          top: BorderSide(
            color: c.dark ? c.line : c.line.withValues(alpha: 0.6),
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth / n;
            return Stack(
              children: [
                AnimatedPositioned(
                  duration: motion(context, const Duration(milliseconds: 380)),
                  curve: Ease.enter,
                  left: w * index + (w - _slotW) / 2,
                  top: _top,
                  width: _slotW,
                  height: _slotH,
                  child: Container(
                    decoration: BoxDecoration(
                      color: c.accentSoft,
                      borderRadius: BorderRadius.circular(_slotH / 2),
                    ),
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < n; i++)
                      Expanded(
                        child: Semantics(
                          button: true,
                          selected: i == index,
                          label: items[i].$3,
                          excludeSemantics: true,
                          onTap: () => onChanged(i),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => onChanged(i),
                            child: Padding(
                              padding: const EdgeInsets.only(
                                top: _top,
                                bottom: 10,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    height: _slotH,
                                    child: Center(
                                      child: AnimatedSwitcher(
                                        duration: motion(context, Dur.quick),
                                        transitionBuilder: (child, a) =>
                                            ScaleTransition(
                                              scale: Tween(
                                                begin: 0.7,
                                                end: 1.0,
                                              ).animate(a),
                                              child: FadeTransition(
                                                opacity: a,
                                                child: child,
                                              ),
                                            ),
                                        child: Icon(
                                          i == index
                                              ? items[i].$2
                                              : items[i].$1,
                                          key: ValueKey(i == index),
                                          size: 22,
                                          color: i == index ? c.accent : c.ink3,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  AnimatedDefaultTextStyle(
                                    duration: motion(context, Dur.quick),
                                    style: TextStyle(
                                      fontFamily: sansFamily,
                                      fontSize: 12,
                                      fontWeight: i == index
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: i == index ? c.accent : c.ink3,
                                    ),
                                    child: Text(items[i].$3, maxLines: 1),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
