import 'package:flutter/material.dart';

/// Design tokens: single source of colors, spacing, radii, and type sizes.
/// Values mirror `DESIGN.md` exactly.
class IdColors {
  IdColors._();

  // Single calm brand accent (steel blue family).
  static const Color accentLight = Color(0xFF0066D6);
  static const Color accentDark = Color(0xFF4DA3FF);

  // Primary button fill: #0066D6 with #FFFFFF text gives 5.42:1 contrast
  // in both Light and Dark mode.
  static const Color primaryFill = Color(0xFF0066D6);
  static const Color primaryOnFill = Color(0xFFFFFFFF);

  // Compatibility aliases mapped to the single accent tokens.
  static const Color accentBlue = accentDark;
  static const Color accentPurple = accentDark;
  static const Color accentGlow = accentDark;
  static const Color linkLight = accentLight;
  static const Color gradientCyanLight = accentLight;
  static const Color accentCyan = accentDark;
  static const Color pill = primaryFill;
  static const Color pillText = primaryOnFill;
  static const Color pillLight = primaryFill;
  static const Color pillLightText = primaryOnFill;

  // Dark neutral surfaces.
  static const Color darkBackground = Color(0xFF161618);
  static const Color darkSidebar = Color(0xFF1B1B1E);
  static const Color darkSurface = Color(0xFF222226);
  static const Color darkSurfaceRaised = Color(0xFF2C2C31);
  static const Color darkDivider = Color(0xFF34343A);
  static const Color darkOnSurface = Color(0xFFF5F5F7);
  static const Color darkOnSurfaceMuted = Color(0xFFA0A0A8);
  static const Color darkSwitchOff = Color(0xFF3D3D44);
  static const Color darkHover = Color(0x12FFFFFF);

  // Light neutral surfaces.
  static const Color lightBackground = Color(0xFFF2F2F7);
  static const Color lightSidebar = Color(0xFFEAEAEF);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceRaised = Color(0xFFE8E8EE);
  static const Color lightDivider = Color(0xFFD8D8DE);
  static const Color lightOnSurface = Color(0xFF1C1C1E);
  static const Color lightOnSurfaceMuted = Color(0xFF5A5A60);
  static const Color lightSwitchOff = Color(0xFFCFCFD6);
  static const Color lightHover = Color(0x0C1C1C1E);

  // Floating overlay shadow (used ONLY for dialogs, menus, and sheets).
  static const Color floatingShadow = Color(0x26000000);

  // Semantic status colors (WCAG AA >= 4.5:1 on canvas and cards).
  static const Color lightSuccess = Color(0xFF146C31);
  static const Color lightWarning = Color(0xFF8A4F00);
  static const Color lightDanger = Color(0xFFC4161C);
  static const Color success = Color(0xFF34C759);
  static const Color warning = Color(0xFFFFB340);
  static const Color danger = Color(0xFFFF6961);

  static const Color readyDot = success;
  static const Color readyDotLight = lightSuccess;

  static Color accentFor(Brightness b) =>
      b == Brightness.dark ? accentDark : accentLight;

  static Color sidebarFor(Brightness b) =>
      b == Brightness.dark ? darkSidebar : lightSidebar;

  static Color hoverFor(Brightness b) =>
      b == Brightness.dark ? darkHover : lightHover;

  static Color switchOffFor(Brightness b) =>
      b == Brightness.dark ? darkSwitchOff : lightSwitchOff;

  static Color ring(Brightness b) =>
      b == Brightness.dark ? darkDivider : lightDivider;

  static Color deviceFill(Brightness b) =>
      b == Brightness.dark ? darkSurfaceRaised : lightSurface;

  static Color portalFill(Brightness b) =>
      b == Brightness.dark ? darkSurface : lightSurface;

  static Color ready(Brightness b) =>
      b == Brightness.dark ? readyDot : readyDotLight;

  static Color glass(Brightness b) => IdGlass.fill(b);
  static Color glassBorder(Brightness b) => IdGlass.border(b);
  static Color onGradient(Brightness b) => primaryOnFill;

  static const LinearGradient brandGradient = LinearGradient(
    colors: [primaryFill, primaryFill],
  );
  static const LinearGradient brandGradientLight = LinearGradient(
    colors: [primaryFill, primaryFill],
  );
  static LinearGradient gradientFor(Brightness b) => brandGradient;
  static LinearGradient gradient(Brightness b) => brandGradient;
}

/// Solid neutral surface helpers (kept class name for compatibility).
class IdGlass {
  IdGlass._();

  static Color fill(Brightness b) =>
      b == Brightness.dark ? IdColors.darkSurface : IdColors.lightSurface;

  static Color inner(Brightness b) => b == Brightness.dark
      ? IdColors.darkSurfaceRaised
      : IdColors.lightSurfaceRaised;

  static Color border(Brightness b) =>
      b == Brightness.dark ? IdColors.darkDivider : IdColors.lightDivider;

  static Color solid(Brightness b) =>
      b == Brightness.dark ? IdColors.darkSurface : IdColors.lightSurface;

  static Color navFill(Brightness b) =>
      b == Brightness.dark ? IdColors.darkSurface : IdColors.lightSurface;
}

/// Strict spacing scale: 4, 8, 12, 16, 24, 32.
class IdSpacing {
  IdSpacing._();
  static const double xs = 4;
  static const double sm = 8;
  static const double gap = 12;
  static const double cardGap = 12;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;

  static const double cardPad = 16;
  static const double panelPad = 20;
  static const double sectionGap = 20;
}

/// Unified corner radius scale: 10 (controls), 14 (cards), 18 (sheets/dialogs).
class IdRadii {
  IdRadii._();
  static const double sm = 10;
  static const double md = 10;
  static const double button = 10;
  static const double iconBox = 10;
  static const double card = 14;
  static const double lg = 18;
  static const double panel = 18;
  static const double xl = 18;
  static const double navPhone = 18;
  static const double navDesktop = 18;
  static const double pill = 999;
}

/// Bundled free Inter font across platforms.
class IdFonts {
  IdFonts._();
  static const String display = 'Inter';
  static const String body = 'Inter';
}

/// Clean 4-size type scale (12, 14, 18, 24).
class IdTypeSizes {
  IdTypeSizes._();
  static const double caption = 12;
  static const double navLabel = 12;
  static const double body = 14;
  static const double title = 18;
  static const double headline = 24;
  static const double display = 24;
}

class IdLayout {
  IdLayout._();

  static const double desktopBreakpoint = 680;
  static const double minTouchTarget = 48;
  static const double maxContentWidth = 600;
  static const double desktopMaxWidth = 1040;
  static const double sidebarWidth = 224;
}

class IdMotion {
  IdMotion._();
  static const Duration fast = Duration(milliseconds: 160);
  static const Duration normal = Duration(milliseconds: 240);
  static const Curve curve = Curves.easeOutCubic;
}

/// Status colors of the current theme (dark or light).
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

IdStatusColors idStatus(BuildContext context) =>
    Theme.of(context).extension<IdStatusColors>() ?? IdStatusColors.dark;

/// Primary destructive button style with guaranteed contrast.
ButtonStyle idDangerButton(ColorScheme scheme) => FilledButton.styleFrom(
  backgroundColor: scheme.error,
  foregroundColor: scheme.onError,
  minimumSize: const Size(48, IdLayout.minTouchTarget),
  shape: RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(IdRadii.button),
  ),
);
