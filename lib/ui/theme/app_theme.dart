import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import 'design_tokens.dart';

/// Builds the dark and light themes from the design tokens.
class AppTheme {
  AppTheme._();

  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData light() => _build(Brightness.light);

  static ThemeData _build(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final background = dark
        ? IdColors.darkBackground
        : IdColors.lightBackground;
    final surface = IdGlass.solid(brightness);
    final onSurface = dark ? IdColors.darkOnSurface : IdColors.lightOnSurface;
    final muted = dark
        ? IdColors.darkOnSurfaceMuted
        : IdColors.lightOnSurfaceMuted;
    final primary = dark ? IdColors.accentGlow : IdColors.linkLight;
    final onPrimary = dark ? IdColors.darkBackground : Colors.white;
    final border = IdGlass.border(brightness);
    final glass = IdGlass.fill(brightness);
    final focus = dark ? IdColors.accentPurple : IdColors.accentBlue;
    final gradient = IdColors.gradientFor(brightness);
    final onGradient = IdColors.onGradient(brightness);
    final error = dark ? IdColors.danger : IdColors.lightDanger;
    final onError = dark ? IdColors.darkBackground : Colors.white;

    final scheme = ColorScheme.fromSeed(
      seedColor: focus,
      brightness: brightness,
    ).copyWith(
      primary: primary,
      onPrimary: onPrimary,
      secondary: focus,
      onSecondary: onGradient,
      surface: surface,
      onSurface: onSurface,
      onSurfaceVariant: muted,
      outline: border,
      error: error,
      onError: onError,
    );

    final outline = OutlineInputBorder(
      borderRadius: BorderRadius.circular(IdRadii.md),
      borderSide: BorderSide(color: border),
    );

    TextStyle display(double size, FontWeight weight, {double spacing = 0}) =>
        TextStyle(
          fontFamily: IdFonts.display,
          fontSize: size,
          fontWeight: weight,
          letterSpacing: spacing,
          color: onSurface,
        );
    TextStyle body(double size, Color color, {FontWeight weight = FontWeight.w400}) =>
        TextStyle(
          fontFamily: IdFonts.body,
          fontSize: size,
          fontWeight: weight,
          color: color,
        );

    final shapePill = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(IdRadii.button),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: IdFonts.body,
      // Opaque, so the contrast test measures real text-on-background.
      // The running app paints [PortalGlow] and makes scaffolds transparent.
      scaffoldBackgroundColor: background,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: IdPageTransitions(),
          TargetPlatform.windows: IdPageTransitions(),
          TargetPlatform.linux: IdPageTransitions(),
          TargetPlatform.macOS: IdPageTransitions(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      extensions: [dark ? IdStatusColors.dark : IdStatusColors.light],
      splashFactory: InkSparkle.splashFactory,
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        foregroundColor: onSurface,
        titleTextStyle: display(20, FontWeight.w600, spacing: -0.4),
        iconTheme: IconThemeData(color: onSurface),
      ),
      cardTheme: CardThemeData(
        color: glass,
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        margin: const EdgeInsets.only(bottom: IdSpacing.cardGap),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(IdRadii.card),
          side: BorderSide(color: border),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(IdRadii.panel),
          side: BorderSide(color: border),
        ),
        titleTextStyle: display(20, FontWeight.w600),
        contentTextStyle: body(14, onSurface),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(IdRadii.panel),
          ),
          side: BorderSide(color: border),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: dark ? const Color(0xF214172A) : surface,
        contentTextStyle: body(14, dark ? IdColors.darkOnSurface : onSurface),
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(IdRadii.md),
          side: BorderSide(color: border),
        ),
      ),
      textTheme: TextTheme(
        displaySmall: display(IdTypeSizes.display, FontWeight.w600, spacing: -0.68),
        headlineSmall: display(IdTypeSizes.headline, FontWeight.w600, spacing: -0.56),
        titleLarge: display(20, FontWeight.w600, spacing: -0.4),
        titleMedium: display(IdTypeSizes.title, FontWeight.w600),
        titleSmall: body(14, onSurface, weight: FontWeight.w600),
        bodyLarge: body(IdTypeSizes.body, onSurface),
        bodyMedium: body(IdTypeSizes.body, onSurface),
        bodySmall: body(IdTypeSizes.caption, muted),
        labelLarge: body(16, onSurface, weight: FontWeight.w600),
        labelMedium: body(12, onSurface, weight: FontWeight.w500),
        labelSmall: body(IdTypeSizes.navLabel, muted, weight: FontWeight.w500),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          elevation: const WidgetStatePropertyAll(0),
          minimumSize: const WidgetStatePropertyAll(
            Size(48, IdLayout.minTouchTarget),
          ),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          ),
          shape: WidgetStatePropertyAll(shapePill),
          foregroundColor: WidgetStateProperty.resolveWith((s) {
            if (s.contains(WidgetState.disabled)) return muted;
            return onGradient;
          }),
          backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
          overlayColor: WidgetStatePropertyAll(
            onGradient.withValues(alpha: 0.08),
          ),
          textStyle: WidgetStatePropertyAll(
            body(16, onGradient, weight: FontWeight.w600),
          ),
          backgroundBuilder: (context, states, child) {
            final disabled = states.contains(WidgetState.disabled);
            return DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(IdRadii.button),
                gradient: disabled ? null : gradient,
                color: disabled ? muted.withValues(alpha: 0.18) : null,
              ),
              child: child,
            );
          },
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          elevation: const WidgetStatePropertyAll(0),
          minimumSize: const WidgetStatePropertyAll(
            Size(48, IdLayout.minTouchTarget),
          ),
          foregroundColor: WidgetStatePropertyAll(onSurface),
          backgroundColor: WidgetStatePropertyAll(glass),
          side: WidgetStatePropertyAll(BorderSide(color: border)),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(IdRadii.md),
            ),
          ),
          textStyle: WidgetStatePropertyAll(
            body(14, onSurface, weight: FontWeight.w600),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          textStyle: body(14, primary, weight: FontWeight.w500),
          minimumSize: const Size(48, IdLayout.minTouchTarget),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: muted),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: glass,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        hintStyle: body(14, muted),
        labelStyle: body(14, muted),
        border: outline,
        enabledBorder: outline,
        focusedBorder: outline.copyWith(
          borderSide: BorderSide(color: focus, width: 1.5),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: glass,
        selectedColor: focus.withValues(alpha: 0.18),
        disabledColor: glass,
        side: BorderSide(color: border),
        shape: const StadiumBorder(),
        labelStyle: body(13, onSurface, weight: FontWeight.w500),
        secondaryLabelStyle: body(13, onSurface, weight: FontWeight.w600),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((s) {
            if (s.contains(WidgetState.selected)) {
              return focus.withValues(alpha: dark ? 0.35 : 0.16);
            }
            return glass;
          }),
          foregroundColor: WidgetStatePropertyAll(onSurface),
          side: WidgetStatePropertyAll(BorderSide(color: border)),
          textStyle: WidgetStatePropertyAll(
            body(14, onSurface, weight: FontWeight.w500),
          ),
          visualDensity: VisualDensity.standard,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) {
          if (s.contains(WidgetState.selected)) return Colors.white;
          return muted;
        }),
        trackColor: WidgetStateProperty.resolveWith((s) {
          if (s.contains(WidgetState.selected)) return focus;
          return glass;
        }),
        trackOutlineColor: WidgetStatePropertyAll(border),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((s) {
          if (s.contains(WidgetState.selected)) return focus;
          return Colors.transparent;
        }),
        checkColor: const WidgetStatePropertyAll(Colors.white),
        side: BorderSide(color: border, width: 1.4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: focus,
        linearTrackColor: border,
        linearMinHeight: 6,
        circularTrackColor: border,
      ),
      navigationBarTheme: NavigationBarThemeData(
        elevation: 0,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        indicatorColor: Colors.transparent,
        indicatorShape: const StadiumBorder(),
        iconTheme: WidgetStateProperty.resolveWith((s) {
          final selected = s.contains(WidgetState.selected);
          return IconThemeData(
            size: 22,
            color: selected ? Colors.white : muted,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((s) {
          final selected = s.contains(WidgetState.selected);
          return body(
            IdTypeSizes.navLabel,
            selected ? onSurface : muted,
            weight: selected ? FontWeight.w500 : FontWeight.w400,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: Colors.transparent,
        elevation: 0,
        indicatorColor: Colors.transparent,
        selectedIconTheme: const IconThemeData(color: Colors.white, size: 22),
        unselectedIconTheme: IconThemeData(color: muted, size: 22),
        labelType: NavigationRailLabelType.none,
        minWidth: 72,
        useIndicator: false,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: muted,
        textColor: onSurface,
        titleTextStyle: body(14, onSurface, weight: FontWeight.w500),
        subtitleTextStyle: body(12, muted),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: border),
        ),
        textStyle: body(12, onSurface),
      ),
    );
  }
}

/// Fade-forwards page transition, or none when animations are disabled.
class IdPageTransitions extends PageTransitionsBuilder {
  const IdPageTransitions();

  static const _fade = FadeForwardsPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return child;
    return _fade.buildTransitions(
      route,
      context,
      animation,
      secondaryAnimation,
      child,
    );
  }
}
