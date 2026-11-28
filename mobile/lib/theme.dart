import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The app's visual language: Poppins for headings, soft tinted surfaces,
/// generous radii and quiet borders instead of heavy shadows.
const headingFont = 'Poppins';

ThemeData buildTheme(Color seed, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: seed,
    brightness: brightness,
    dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
  ).copyWith(
    surface: dark ? const Color(0xFF0F1318) : const Color(0xFFF5F7FA),
    surfaceContainerLowest: dark ? const Color(0xFF151A20) : Colors.white,
    surfaceContainerLow: dark ? const Color(0xFF1A2027) : const Color(0xFFFBFCFD),
  );

  final base = ThemeData(colorScheme: scheme, useMaterial3: true, brightness: brightness);
  TextStyle? heading(TextStyle? s, double size, FontWeight w, {double spacing = -0.2}) =>
      s?.copyWith(fontFamily: headingFont, fontSize: size, fontWeight: w, letterSpacing: spacing);
  final t = base.textTheme;
  final text = t.copyWith(
    displaySmall: heading(t.displaySmall, 32, FontWeight.w700, spacing: -0.8),
    headlineLarge: heading(t.headlineLarge, 28, FontWeight.w700, spacing: -0.6),
    headlineMedium: heading(t.headlineMedium, 24, FontWeight.w700, spacing: -0.5),
    headlineSmall: heading(t.headlineSmall, 21, FontWeight.w600, spacing: -0.4),
    titleLarge: heading(t.titleLarge, 18, FontWeight.w600, spacing: -0.2),
    titleMedium: heading(t.titleMedium, 15.5, FontWeight.w600, spacing: -0.1),
    titleSmall: heading(t.titleSmall, 13.5, FontWeight.w600, spacing: 0),
    labelLarge: heading(t.labelLarge, 14, FontWeight.w600, spacing: 0.1),
    labelMedium: heading(t.labelMedium, 12, FontWeight.w500, spacing: 0.2),
    bodyLarge: t.bodyLarge?.copyWith(height: 1.45),
    bodyMedium: t.bodyMedium?.copyWith(height: 1.4, color: scheme.onSurface.withValues(alpha: 0.85)),
    bodySmall: t.bodySmall?.copyWith(height: 1.35, color: scheme.onSurfaceVariant),
  );

  final border = scheme.outlineVariant.withValues(alpha: dark ? 0.35 : 0.55);
  final radius14 = BorderRadius.circular(14);

  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: scheme.surface,
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: text.headlineSmall?.copyWith(color: scheme.onSurface),
      // Transparent status bar on every Android version (9 and older tint it).
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        statusBarBrightness: dark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      ),
    ),
    cardTheme: CardThemeData(
      color: scheme.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: border),
      ),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      shape: RoundedRectangleBorder(borderRadius: radius14),
      titleTextStyle: text.titleSmall?.copyWith(color: scheme.onSurface, fontSize: 14.5),
      subtitleTextStyle: text.bodySmall,
      iconColor: scheme.onSurfaceVariant,
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 70,
      elevation: 0,
      backgroundColor: scheme.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      indicatorColor: scheme.primary.withValues(alpha: dark ? 0.28 : 0.13),
      iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? (dark ? scheme.primaryFixedDim : scheme.primary)
                : scheme.onSurfaceVariant,
          )),
      indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      labelTextStyle: WidgetStateProperty.resolveWith((states) => text.labelMedium?.copyWith(
            color: states.contains(WidgetState.selected) ? scheme.onSurface : scheme.onSurfaceVariant,
            fontWeight: states.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
          )),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 50),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: radius14),
        textStyle: text.labelLarge,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 50),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: radius14),
        side: BorderSide(color: border, width: 1.2),
        textStyle: text.labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: text.labelLarge,
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      elevation: 2,
      highlightElevation: 4,
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      extendedTextStyle: text.labelLarge,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHighest.withValues(alpha: dark ? 0.35 : 0.45),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(borderRadius: radius14, borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: radius14, borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
          borderRadius: radius14, borderSide: BorderSide(color: scheme.primary, width: 1.6)),
      errorBorder: OutlineInputBorder(
          borderRadius: radius14, borderSide: BorderSide(color: scheme.error, width: 1.2)),
      labelStyle: TextStyle(color: scheme.onSurfaceVariant),
      floatingLabelStyle: TextStyle(color: scheme.primary, fontWeight: FontWeight.w600),
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      side: BorderSide(color: border),
      labelStyle: text.labelMedium,
      backgroundColor: scheme.surfaceContainerLowest,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      titleTextStyle: text.titleLarge?.copyWith(color: scheme.onSurface),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: radius14),
      backgroundColor: dark ? const Color(0xFF2A323B) : const Color(0xFF1F2933),
      contentTextStyle: const TextStyle(color: Colors.white),
    ),
    dividerTheme: DividerThemeData(color: border, thickness: 1, space: 32),
    switchTheme: SwitchThemeData(
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
    }),
  );
}
