/// The palette from design/prototype.html.
///
/// Neutrals are biased green so they read as chosen rather than inherited, and tie to
/// the accent. One accent — a deep chart-ink teal — reserved for *measured* state. Amber
/// is semantic only: the estimating state and the safety floor, never decoration.
///
/// Every number renders mono, every word sans: instruments label in sans and read out
/// in mono.
library;

import 'package:flutter/material.dart';

/// `ink3` carries most of the hint and label text, so it has to clear WCAG AA for body
/// copy (4.5:1) — not just the 3:1 large-text floor. The original #8B9A94 measured
/// 2.94:1 on white, failing even that. Verified with a contrast script rather than by
/// eye, because low-contrast grey is exactly the failure a designer stops seeing.
class Palette {
  final Color ground, surface, sunken, ink, ink2, ink3, line, accent, accentSoft;
  final Color warn, warnSoft, onAccent;

  /// The accent's bright partner: the far end of the hero gradients and the glow at
  /// the head of the energy ring. Never used on its own for text.
  final Color accentHi;

  /// Cards lift on a soft shadow in light mode instead of sitting in a hairline box —
  /// a page of bordered rectangles was most of why the app read as a form. Dark mode
  /// has no meaningful shadow, so there the card keeps its line and this is clear.
  final Color shadow;
  final bool dark;
  const Palette({
    required this.accentHi,
    required this.shadow,
    required this.dark,
    required this.ground,
    required this.surface,
    required this.sunken,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.line,
    required this.accent,
    required this.accentSoft,
    required this.warn,
    required this.warnSoft,
    required this.onAccent,
  });
}

const lightPalette = Palette(
  ground: Color(0xFFF6F8F7),
  surface: Color(0xFFFFFFFF),
  sunken: Color(0xFFF0F3F2),
  ink: Color(0xFF141C1A),
  ink2: Color(0xFF5C6B66),
  ink3: Color(0xFF697872),
  line: Color(0xFFE1E7E4),
  accent: Color(0xFF0E6B5B),
  accentSoft: Color(0xFFE4F0EC),
  warn: Color(0xFF9A5B0C),
  warnSoft: Color(0xFFF7EFE1),
  onAccent: Color(0xFFFFFFFF),
  accentHi: Color(0xFF1FA587),
  shadow: Color(0xFF0B2A23),
  dark: false,
);

const darkPalette = Palette(
  ground: Color(0xFF0E1513),
  surface: Color(0xFF151E1B),
  sunken: Color(0xFF111917),
  ink: Color(0xFFE9EFEC),
  ink2: Color(0xFF9DACA7),
  ink3: Color(0xFF7A8984),
  line: Color(0xFF24302C),
  accent: Color(0xFF46C0A4),
  accentSoft: Color(0xFF17322B),
  warn: Color(0xFFD69A4E),
  warnSoft: Color(0xFF2C2317),
  onAccent: Color(0xFF08110F),
  accentHi: Color(0xFF8BE6CF),
  shadow: Color(0x00000000),
  dark: true,
);

/// Bundled faces, both under licences that allow shipping them (OFL 1.1 and Apache
/// 2.0; the texts are in assets/fonts and registered with the licence page).
///
/// Inter for every word and every large figure; Roboto Mono for the instrument voice —
/// small labels and readouts. Bundled rather than left to the platform because the
/// platform's choice was the problem: Android's `monospace` is Droid Sans Mono, wide
/// and loose, and the default sans made the app indistinguishable from every other
/// Material screen. Subset to Latin, punctuation and the symbols the copy uses (−, ×,
/// ±, ›, ₹), about 385 KB together; anything outside that — a food named in
/// Devanagari — falls back to the system font for those glyphs, so nothing goes blank.
const sansFamily = 'Inter';
const monoFamily = 'RobotoMono';

class AppTheme extends InheritedWidget {
  final Palette c;
  const AppTheme({super.key, required this.c, required super.child});

  static Palette of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppTheme>()!.c;

  @override
  bool updateShouldNotify(AppTheme old) => old.c != c;
}

/// `ColorScheme.fromSeed` does real colour-space maths and was being re-run on every
/// store change — every water tap, every tick, for a result that never differed.
///
/// Keyed on the palette as well as the brightness. Brightness alone happens to be
/// sufficient today because there are exactly two const palettes, but a third accent
/// would then silently serve a stale theme, and a caching bug that only appears when
/// someone adds a colour is not worth the one word it costs to prevent.
final Map<(Palette, Brightness), ThemeData> _themeCache = {};

ThemeData buildTheme(Palette c, Brightness b) =>
    _themeCache[(c, b)] ??= _buildTheme(c, b);

ThemeData _buildTheme(Palette c, Brightness b) => ThemeData(
      brightness: b,
      fontFamily: sansFamily,
      scaffoldBackgroundColor: c.ground,
      colorScheme: ColorScheme.fromSeed(
        seedColor: c.accent,
        brightness: b,
      ).copyWith(surface: c.surface, primary: c.accent, onPrimary: c.onAccent),
      useMaterial3: true,
      splashFactory: InkSparkle.splashFactory,
      textTheme: Typography.material2021().black.apply(
            fontFamily: sansFamily,
            bodyColor: c.ink,
            displayColor: c.ink,
          ),
      // Floating and inverted, so an Undo reads as a passing note rather than a bar
      // bolted to the bottom edge — and it clears the tab bar instead of covering it.
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.dark ? const Color(0xFFE9EFEC) : const Color(0xFF16201D),
        contentTextStyle: TextStyle(
          fontFamily: sansFamily,
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          color: c.dark ? const Color(0xFF0E1513) : const Color(0xFFF2F6F4),
        ),
        actionTextColor: c.dark ? c.accent : c.accentHi,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        insetPadding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        elevation: 0,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface,
        modalBackgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
    );

/// The lift under a card. Two layers — a tight contact shadow and a wide soft one —
/// because a single blur either looks like a smudge or like nothing.
List<BoxShadow> cardShadow(Palette c, {double lift = 1}) => c.dark
    ? const []
    : [
        BoxShadow(
          color: c.shadow.withValues(alpha: 0.05 * lift),
          blurRadius: 2,
          offset: const Offset(0, 1),
        ),
        BoxShadow(
          color: c.shadow.withValues(alpha: 0.07 * lift),
          blurRadius: 22,
          spreadRadius: -4,
          offset: Offset(0, 8 * lift),
        ),
      ];

/// Small data and labels stay mono — that is the instrument voice.
///
/// Tabular figures everywhere digits line up. Roboto Mono is narrower than the Droid
/// Sans Mono this used to fall back to, so it needs only a touch of negative tracking
/// to sit as tight as the SF Mono the prototype was designed against.
TextStyle mono(Palette c,
        {double size = 13, Color? color, FontWeight weight = FontWeight.w500}) =>
    TextStyle(
      fontFamily: monoFamily,
      fontSize: size,
      color: color ?? c.ink,
      fontWeight: weight,
      letterSpacing: -0.15,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

/// Large readouts use the *sans* face with tabular figures, not mono.
///
/// The prototype's big numbers were SF Mono, which is handsome at 44px. Android's
/// monospace is not — it goes wide and clunky and drags the whole screen down with it.
/// Inter with tabular figures keeps the columns aligned while actually looking designed,
/// and tabular matters twice over now that readouts count: proportional digits change
/// width as they roll, and a counting number shivers.
TextStyle display(Palette c,
        {double size = 44, Color? color, FontWeight weight = FontWeight.w600}) =>
    TextStyle(
      fontSize: size,
      color: color ?? c.ink,
      fontWeight: weight,
      letterSpacing: size * -0.022,
      height: 1.0,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

TextStyle sans(Palette c, {double size = 13, Color? color, FontWeight? weight}) =>
    TextStyle(fontSize: size, color: color ?? c.ink2, fontWeight: weight, height: 1.5);

TextStyle labelStyle(Palette c) => TextStyle(
      fontFamily: monoFamily,
      fontSize: 10,
      letterSpacing: 1.2,
      color: c.ink3,
      fontWeight: FontWeight.w700,
    );

/// Card titles — one step up from body, clearly below a screen heading.
TextStyle cardTitle(Palette c) =>
    TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: c.ink, letterSpacing: -0.2);

TextStyle screenTitle(Palette c) =>
    TextStyle(fontSize: 30, fontWeight: FontWeight.w600, color: c.ink, letterSpacing: -0.9);
