import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

/// Colour tokens: ivory paper, ink, sage (to receive), terracotta (to pay), forest accent.
@immutable
class Tokens extends ThemeExtension<Tokens> {
  const Tokens({
    required this.paper,
    required this.surface,
    required this.muted,
    required this.ink,
    required this.inkSoft,
    required this.line,
    required this.accent,
    required this.onAccent,
    required this.positive,
    required this.negative,
    required this.warning,
  });
  final Color paper, surface, muted, ink, inkSoft, line, accent, onAccent, positive, negative, warning;

  static const light = Tokens(
    paper: Color(0xFFF6F3EC), surface: Color(0xFFFFFDF8), muted: Color(0xFFE7E5D8),
    ink: Color(0xFF1F2421), inkSoft: Color(0xFF5F665F), line: Color(0x1A1F2421),
    accent: Color(0xFF2F4A38), onAccent: Color(0xFFF6F3EC),
    positive: Color(0xFF47704C), negative: Color(0xFFA8492F), warning: Color(0xFF8A6116),
  );
  static const dark = Tokens(
    paper: Color(0xFF121512), surface: Color(0xFF1B1F1C), muted: Color(0xFF2A302B),
    ink: Color(0xFFECE9E1), inkSoft: Color(0xFFA5ABA4), line: Color(0x1FECE9E1),
    accent: Color(0xFFA9C8AC), onAccent: Color(0xFF14201A),
    positive: Color(0xFF93BC98), negative: Color(0xFFE09679), warning: Color(0xFFD9B36A),
  );

  @override
  Tokens copyWith() => this;
  @override
  Tokens lerp(Tokens? other, double t) => t < 0.5 || other == null ? this : other;
}

extension ThemeX on BuildContext {
  Tokens get t => Theme.of(this).extension<Tokens>()!;
  TextTheme get text => Theme.of(this).textTheme;
}

/// Spacing scale.
abstract final class Gap {
  static const xs = 4.0, s = 8.0, m = 12.0, l = 20.0, xl = 32.0;
}

const radius = 14.0;

ThemeData buildTheme(Brightness b, {bool fetchFont = true}) {
  final t = b == Brightness.light ? Tokens.light : Tokens.dark;
  final base = ThemeData(brightness: b, useMaterial3: true);
  TextStyle style(double size, FontWeight w, {double spacing = 0}) => TextStyle(
      fontSize: size, fontWeight: w, letterSpacing: spacing, color: t.ink, height: 1.35,
      fontFeatures: const [FontFeature.tabularFigures()]);
  var text = base.textTheme.copyWith(
    displaySmall: style(36, FontWeight.w700, spacing: -1),
    headlineSmall: style(24, FontWeight.w700, spacing: -.4),
    titleLarge: style(19, FontWeight.w700, spacing: -.2),
    titleMedium: style(16, FontWeight.w600),
    bodyLarge: style(16, FontWeight.w500),
    bodyMedium: style(14, FontWeight.w500),
    bodySmall: style(12.5, FontWeight.w500).copyWith(color: t.inkSoft),
    labelLarge: style(14, FontWeight.w600),
  );
  // ponytail: Manrope is fetched once then cached; bundle the TTFs for a styled first offline launch.
  if (fetchFont) text = GoogleFonts.manropeTextTheme(text);
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius), borderSide: BorderSide(color: c, width: w));

  return base.copyWith(
    extensions: [t],
    textTheme: text,
    scaffoldBackgroundColor: t.paper,
    colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2F4A38), brightness: b).copyWith(
      primary: t.accent, onPrimary: t.onAccent, surface: t.surface, onSurface: t.ink,
      onSurfaceVariant: t.inkSoft, error: t.negative, outline: t.line, outlineVariant: t.line,
      secondaryContainer: t.muted, onSecondaryContainer: t.ink,
      // Without these the seed colour tints menus, pickers and dialogs lavender-grey.
      surfaceTint: Colors.transparent,
      surfaceContainerLowest: t.surface, surfaceContainerLow: t.surface, surfaceContainer: t.surface,
      surfaceContainerHigh: t.surface, surfaceContainerHighest: t.muted,
    ),
    canvasColor: t.surface,
    popupMenuTheme: PopupMenuThemeData(
        color: t.surface, elevation: 3,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: BorderSide(color: t.line))),
    dividerTheme: DividerThemeData(color: t.line, thickness: 1, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: t.paper, foregroundColor: t.ink, elevation: 0, scrolledUnderElevation: 0,
      titleTextStyle: text.titleLarge,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true, fillColor: t.surface,
      border: border(t.line), enabledBorder: border(t.line), focusedBorder: border(t.accent, 1.5),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(64, 50), shape: shape, textStyle: text.labelLarge),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 50), shape: shape, side: BorderSide(color: t.line),
          foregroundColor: t.ink, textStyle: text.labelLarge),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: t.paper, selectedColor: t.muted, side: BorderSide(color: t.line),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)), labelStyle: text.labelLarge,
    ),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: t.paper, showDragHandle: true),
    dialogTheme: DialogThemeData(backgroundColor: t.surface, shape: shape),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: t.accent, foregroundColor: t.onAccent, elevation: 2, shape: shape),
  );
}
