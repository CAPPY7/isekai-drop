import 'package:flutter/material.dart';

/// Design tokens: the single source of colours, spacing, radii and type
/// sizes for Isekai Drop. Screens must use these instead of raw numbers.
///
/// Portal look (0.12.3): dark navy or pale lavender, glass cards, and a
/// purple-to-cyan brand gradient. Token names are unchanged.
class IdColors {
  IdColors._();

  // Brand. Dark gradient starts at accentPurple; light gradient at accentBlue.
  // accentGlow is the dark-theme link colour (also colorScheme.primary).
  static const Color accentBlue = Color(0xFF5B3DF5);
  static const Color accentPurple = Color(0xFF7C5CFF);
  static const Color accentGlow = Color(0xFF8FA2FF);

  /// Light-theme link / primary. Dark enough for white button text (7.8:1).
  static const Color linkLight = Color(0xFF4A2FD8);

  /// Light lavender used for the main action pill (dark theme).
  /// Text on it is near-black, so it stays easy to read.
  static const Color pill = Color(0xFFC4B5FD);
  static const Color pillText = Color(0xFF14121C);

  /// Light-theme gradient end. Darker than the design's #0A8FC4 (3.7:1)
  /// so white text stays at least 4.5:1 (#0878A6 is 4.9:1).
  static const Color gradientCyanLight = Color(0xFF0878A6);

  // Dark surfaces.
  static const Color darkBackground = Color(0xFF07080F);
  static const Color darkSurface = Color(0xFF16182A);
  static const Color darkSurfaceRaised = Color(0xFF1A1D33);
  static const Color darkOnSurface = Color(0xFFEEF0FF);
  static const Color darkOnSurfaceMuted = Color(0xFFA9AFCB);

  // Light surfaces.
  static const Color lightBackground = Color(0xFFEDEFF8);
  static const Color lightSurface = Color(0xFFF7F8FC);
  static const Color lightOnSurface = Color(0xFF141726);
  static const Color lightOnSurfaceMuted = Color(0xFF4F5670);

  // Status colours (unchanged: they still clear 4.5:1 on the new surfaces).
  static const Color lightSuccess = Color(0xFF166B3E);
  static const Color lightWarning = Color(0xFF8A5A00);
  static const Color lightDanger = Color(0xFFC62828);
  static const Color success = Color(0xFF2FBF71);
  static const Color warning = Color(0xFFF5A524);
  static const Color danger = Color(0xFFFF6B6F);

  /// Small "ready" dots on the status pill (not used as text).
  static const Color readyDot = Color(0xFF3DDC97);
  static const Color readyDotLight = Color(0xFF13824F);

  static const LinearGradient brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [accentPurple, Color(0xFF28D7FF)],
  );

  static const LinearGradient brandGradientLight = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [accentBlue, gradientCyanLight],
  );

  static LinearGradient gradientFor(Brightness brightness) =>
      brightness == Brightness.dark ? brandGradient : brandGradientLight;

  /// Text on the brand gradient. Dark theme uses near-black (white fails
  /// on the cyan end). Light theme uses white (cyan end was darkened).
  static Color onGradient(Brightness brightness) =>
      brightness == Brightness.dark ? darkBackground : Colors.white;

  static Color glass(Brightness b) => IdGlass.fill(b);
  static Color glassBorder(Brightness b) => IdGlass.border(b);
  static LinearGradient gradient(Brightness b) => gradientFor(b);
  static Color ring(Brightness b) =>
      b == Brightness.dark ? const Color(0xFF5B6290) : const Color(0xFF8D93B0);
  static Color deviceFill(Brightness b) =>
      b == Brightness.dark ? const Color(0xFF14172A) : Colors.white;
  static Color portalFill(Brightness b) =>
      b == Brightness.dark ? const Color(0xFF0D0F1D) : Colors.white;
  static const Color accentCyan = Color(0xFF28D7FF);
  static Color ready(Brightness b) =>
      b == Brightness.dark ? readyDot : readyDotLight;
}

/// Glass fills. Translucent values are for painting on top of [PortalGlow].
/// [solid] is the opaque equivalent used by dialogs and the contrast tokens.
class IdGlass {
  IdGlass._();

  static Color fill(Brightness b) => b == Brightness.dark
      ? const Color(0x0EFFFFFF) // white 5.5%
      : const Color(0xB8FFFFFF); // white 72%

  static Color inner(Brightness b) => b == Brightness.dark
      ? const Color(0x0AFFFFFF) // white 4%
      : const Color(0xCCFFFFFF); // white 80%

  static Color border(Brightness b) => b == Brightness.dark
      ? const Color(0x1CFFFFFF) // white 11%
      : const Color(0x1F141726); // rgba(20, 23, 38, 0.12)

  static Color solid(Brightness b) =>
      b == Brightness.dark ? IdColors.darkSurface : IdColors.lightSurface;

  static Color navFill(Brightness b) => b == Brightness.dark
      ? const Color(0xD914172A) // rgba(20, 23, 42, 0.85)
      : const Color(0xD9FFFFFF);
}

class IdSpacing {
  IdSpacing._();
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;

  /// Card gap and inner padding from the portal design.
  static const double cardGap = 12;
  static const double gap = cardGap;
  static const double cardPad = 14;
  static const double panelPad = 20;
}

class IdRadii {
  IdRadii._();
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double pill = 999;

  static const double card = 18;
  static const double panel = 24;
  static const double xl = panel;
  static const double navPhone = 34;
  static const double navDesktop = 32;
  static const double button = 28;
  static const double iconBox = 14;
}

class IdFonts {
  IdFonts._();
  static const String display = 'Space Grotesk';
  static const String body = 'Inter';
}

class IdTypeSizes {
  IdTypeSizes._();
  static const double caption = 12;
  static const double body = 14;
  static const double title = 20;
  static const double headline = 28;
  static const double display = 34;
  static const double navLabel = 11;
}

class IdLayout {
  IdLayout._();

  /// Widths at or above this use the desktop layout, below it phone/tablet.
  static const double desktopBreakpoint = 900;

  /// Minimum size of anything the user taps (accessibility).
  static const double minTouchTarget = 48;

  /// 0.11.0 (spec D21): pages are at most this wide, centred (tablets,
  /// landscape, desktop).
  static const double maxContentWidth = 600;
}

class IdMotion {
  IdMotion._();
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration normal = Duration(milliseconds: 280);
  static const Curve curve = Curves.easeOutCubic;
}

/// 0.11.0: status colours of the current theme (dark or light), so success /
/// warning / error text keeps WCAG AA contrast in both themes.
@immutable
class IdStatusColors extends ThemeExtension<IdStatusColors> {
  const IdStatusColors({
    required this.success,
    required this.warning,
    required this.danger,
  });

  final Color success;
  final Color warning;
  final Color danger;

  static const dark = IdStatusColors(
    success: IdColors.success,
    warning: IdColors.warning,
    danger: IdColors.danger,
  );
  static const light = IdStatusColors(
    success: IdColors.lightSuccess,
    warning: IdColors.lightWarning,
    danger: IdColors.lightDanger,
  );

  @override
  IdStatusColors copyWith({Color? success, Color? warning, Color? danger}) =>
      IdStatusColors(
        success: success ?? this.success,
        warning: warning ?? this.warning,
        danger: danger ?? this.danger,
      );

  @override
  IdStatusColors lerp(IdStatusColors? other, double t) =>
      other == null || t < 0.5 ? this : other;
}

/// Status colours for [context] (dark set when the theme has none).
IdStatusColors idStatus(BuildContext context) =>
    Theme.of(context).extension<IdStatusColors>() ?? IdStatusColors.dark;

/// Filled button that stays the error colour. The theme's filled button is
/// the brand gradient, so a plain backgroundColor would be covered.
ButtonStyle idDangerButton(ColorScheme scheme) => FilledButton.styleFrom(
  backgroundColor: scheme.error,
  foregroundColor: scheme.onError,
  minimumSize: const Size(48, IdLayout.minTouchTarget),
).copyWith(
  backgroundBuilder: (context, states, child) =>
      ColoredBox(color: scheme.error, child: child),
);
