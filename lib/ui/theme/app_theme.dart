import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;

import 'design_tokens.dart';

/// Builds the calm, neutral Light and Dark themes defined in `DESIGN.md`.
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
    final innerSurface = IdGlass.inner(brightness);
    final onSurface = dark ? IdColors.darkOnSurface : IdColors.lightOnSurface;
    final muted = dark
        ? IdColors.darkOnSurfaceMuted
        : IdColors.lightOnSurfaceMuted;
    final accent = IdColors.accentFor(brightness);
    final divider = IdGlass.border(brightness);
    final error = dark ? IdColors.danger : IdColors.lightDanger;
    final onError = dark ? IdColors.darkBackground : IdColors.primaryOnFill;

    final scheme =
        ColorScheme.fromSeed(
          seedColor: IdColors.primaryFill,
          brightness: brightness,
        ).copyWith(
          primary: accent,
          onPrimary: dark ? IdColors.darkBackground : IdColors.primaryOnFill,
          secondary: accent,
          onSecondary: IdColors.primaryOnFill,
          surface: surface,
          onSurface: onSurface,
          onSurfaceVariant: muted,
          outline: divider,
          outlineVariant: divider,
          error: error,
          onError: onError,
        );

    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(IdRadii.sm),
      borderSide: BorderSide.none,
    );

    TextStyle text(
      double size,
      Color color, {
      FontWeight weight = FontWeight.w400,
      double? spacing,
      double? height,
    }) => TextStyle(
      fontFamily: IdFonts.body,
      fontSize: size,
      fontWeight: weight,
      letterSpacing: spacing,
      height: height,
      color: color,
    );

    final controlShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(IdRadii.button),
    );

    final overlay = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: dark
          ? Brightness.light
          : Brightness.dark,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: IdFonts.body,
      colorScheme: scheme,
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
      splashFactory: InkRipple.splashFactory,
      dividerTheme: DividerThemeData(color: divider, thickness: 0.6, space: 1),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        systemOverlayStyle: overlay,
        foregroundColor: onSurface,
        titleTextStyle: text(
          IdTypeSizes.title,
          onSurface,
          weight: FontWeight.w600,
          spacing: -0.2,
        ),
        iconTheme: IconThemeData(color: onSurface, size: 22),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        margin: const EdgeInsets.only(bottom: IdSpacing.cardGap),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(IdRadii.card),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: dark ? IdColors.darkSurfaceRaised : surface,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shadowColor: IdColors.floatingShadow,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        constraints: const BoxConstraints(maxWidth: 420),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(IdRadii.panel),
        ),
        titleTextStyle: text(
          IdTypeSizes.title,
          onSurface,
          weight: FontWeight.w600,
        ),
        contentTextStyle: text(IdTypeSizes.body, onSurface, height: 1.45),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: dark ? IdColors.darkSurfaceRaised : surface,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shadowColor: IdColors.floatingShadow,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(IdRadii.panel),
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: dark ? IdColors.darkSurfaceRaised : surface,
        elevation: 4,
        shadowColor: IdColors.floatingShadow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(IdRadii.sm),
        ),
        textStyle: text(IdTypeSizes.body, onSurface),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: dark
            ? IdColors.darkSurfaceRaised
            : IdColors.lightOnSurface,
        contentTextStyle: text(IdTypeSizes.body, IdColors.primaryOnFill),
        behavior: SnackBarBehavior.floating,
        elevation: 3,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(IdRadii.sm),
        ),
      ),
      textTheme: TextTheme(
        displaySmall: text(
          IdTypeSizes.headline,
          onSurface,
          weight: FontWeight.w600,
          spacing: -0.3,
        ),
        headlineSmall: text(
          IdTypeSizes.headline,
          onSurface,
          weight: FontWeight.w600,
          spacing: -0.3,
        ),
        titleLarge: text(
          IdTypeSizes.title,
          onSurface,
          weight: FontWeight.w600,
          spacing: -0.2,
        ),
        titleMedium: text(
          IdTypeSizes.title,
          onSurface,
          weight: FontWeight.w600,
        ),
        titleSmall: text(IdTypeSizes.body, onSurface, weight: FontWeight.w600),
        bodyLarge: text(IdTypeSizes.body, onSurface, height: 1.4),
        bodyMedium: text(IdTypeSizes.body, onSurface, height: 1.4),
        bodySmall: text(IdTypeSizes.caption, muted, height: 1.35),
        labelLarge: text(IdTypeSizes.body, onSurface, weight: FontWeight.w600),
        labelMedium: text(
          IdTypeSizes.caption,
          onSurface,
          weight: FontWeight.w500,
        ),
        labelSmall: text(IdTypeSizes.caption, muted, weight: FontWeight.w500),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          elevation: const WidgetStatePropertyAll(0),
          minimumSize: const WidgetStatePropertyAll(
            Size(48, IdLayout.minTouchTarget),
          ),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          ),
          shape: WidgetStatePropertyAll(controlShape),
          foregroundColor: WidgetStateProperty.resolveWith((s) {
            if (s.contains(WidgetState.disabled)) return muted;
            return IdColors.primaryOnFill;
          }),
          backgroundColor: WidgetStateProperty.resolveWith((s) {
            if (s.contains(WidgetState.disabled)) {
              return muted.withValues(alpha: 0.18);
            }
            return IdColors.primaryFill;
          }),
          textStyle: WidgetStatePropertyAll(
            text(
              IdTypeSizes.body,
              IdColors.primaryOnFill,
              weight: FontWeight.w600,
            ),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          elevation: const WidgetStatePropertyAll(0),
          minimumSize: const WidgetStatePropertyAll(
            Size(48, IdLayout.minTouchTarget),
          ),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          ),
          foregroundColor: WidgetStatePropertyAll(onSurface),
          backgroundColor: WidgetStatePropertyAll(innerSurface),
          side: const WidgetStatePropertyAll(BorderSide.none),
          shape: WidgetStatePropertyAll(controlShape),
          textStyle: WidgetStatePropertyAll(
            text(IdTypeSizes.body, onSurface, weight: FontWeight.w600),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accent,
          textStyle: text(IdTypeSizes.body, accent, weight: FontWeight.w600),
          minimumSize: const Size(48, IdLayout.minTouchTarget),
          shape: controlShape,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: muted),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? IdColors.darkSurface : innerSurface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        hintStyle: text(IdTypeSizes.body, muted),
        labelStyle: text(IdTypeSizes.body, muted),
        border: inputBorder,
        enabledBorder: inputBorder,
        focusedBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: accent, width: 1.5),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: innerSurface,
        selectedColor: accent.withValues(alpha: dark ? 0.22 : 0.12),
        disabledColor: innerSurface,
        side: BorderSide.none,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(IdRadii.sm),
        ),
        labelStyle: text(
          IdTypeSizes.caption,
          onSurface,
          weight: FontWeight.w500,
        ),
        secondaryLabelStyle: text(
          IdTypeSizes.caption,
          onSurface,
          weight: FontWeight.w600,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((s) {
            if (s.contains(WidgetState.selected)) {
              return accent.withValues(alpha: dark ? 0.22 : 0.12);
            }
            return innerSurface;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((s) {
            if (s.contains(WidgetState.selected)) return accent;
            return onSurface;
          }),
          side: const WidgetStatePropertyAll(BorderSide.none),
          shape: WidgetStatePropertyAll(controlShape),
          textStyle: WidgetStatePropertyAll(
            text(IdTypeSizes.body, onSurface, weight: FontWeight.w500),
          ),
          visualDensity: VisualDensity.standard,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(IdColors.primaryOnFill),
        trackColor: WidgetStateProperty.resolveWith((s) {
          if (s.contains(WidgetState.selected)) return IdColors.primaryFill;
          return IdColors.switchOffFor(brightness);
        }),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((s) {
          if (s.contains(WidgetState.selected)) return IdColors.primaryFill;
          return Colors.transparent;
        }),
        checkColor: const WidgetStatePropertyAll(IdColors.primaryOnFill),
        side: BorderSide(color: muted, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: accent,
        linearTrackColor: innerSurface,
        linearMinHeight: 6,
        circularTrackColor: innerSurface,
      ),
      navigationBarTheme: NavigationBarThemeData(
        elevation: 0,
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        indicatorColor: accent.withValues(alpha: dark ? 0.18 : 0.12),
        indicatorShape: const StadiumBorder(),
        iconTheme: WidgetStateProperty.resolveWith((s) {
          final selected = s.contains(WidgetState.selected);
          return IconThemeData(size: 22, color: selected ? accent : muted);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((s) {
          final selected = s.contains(WidgetState.selected);
          return text(
            IdTypeSizes.navLabel,
            selected ? accent : muted,
            weight: selected ? FontWeight.w600 : FontWeight.w500,
          );
        }),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: muted,
        textColor: onSurface,
        titleTextStyle: text(
          IdTypeSizes.body,
          onSurface,
          weight: FontWeight.w500,
        ),
        subtitleTextStyle: text(IdTypeSizes.caption, muted),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: dark ? IdColors.darkSurfaceRaised : IdColors.lightOnSurface,
          borderRadius: BorderRadius.circular(IdRadii.sm),
        ),
        textStyle: text(IdTypeSizes.caption, IdColors.primaryOnFill),
      ),
    );
  }
}

/// Calm fade-forwards transition that respects reduced motion.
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
