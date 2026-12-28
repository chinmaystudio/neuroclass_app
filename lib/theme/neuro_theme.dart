import 'package:material_ui/material_ui.dart';

import 'package:flutter/foundation.dart'
    show LicenseRegistry, LicenseEntryWithLineBreaks;
import 'package:flutter/services.dart' show rootBundle;

export 'neuro_appearance.dart' show neuroAppearance, NeuroAppearance;

bool _fontLicenseRegistered = false;
void _registerTypeface() {
  if (_fontLicenseRegistered) return;
  _fontLicenseRegistered = true;
  LicenseRegistry.addLicense(() async* {
    final license = await rootBundle.loadString('assets/fonts/OFL.txt');
    yield LicenseEntryWithLineBreaks(const ['Inter'], license);
  });
}

/// Values mirror frontend/index.css. A role, state or score is never conveyed by colour alone.
class NeuroPalette {
  const NeuroPalette(this.dark);
  final bool dark;
  static NeuroPalette of(BuildContext c) =>
      NeuroPalette(Theme.of(c).brightness == Brightness.dark);
  Color get canvas => Color(dark ? 0xff121314 : 0xfff8fafd);
  Color get surface => Color(dark ? 0xff1e1f22 : 0xffffffff);
  Color get secondarySurface => Color(dark ? 0xff2a2b2e : 0xfff1f3f4);
  Color get ink => Color(dark ? 0xffe8eaed : 0xff202124);
  Color get muted => Color(dark ? 0xffbdc1c6 : 0xff5f6368);
  Color get line => Color(dark ? 0xff3c4043 : 0xffdadce0);
  Color get lineSoft => Color(dark ? 0xff303134 : 0xffe8eaed);
  Color get brand => Color(dark ? 0xff8ab4f8 : 0xff1a73e8);
  Color get brandSoft => Color(dark ? 0xff2c3544 : 0xffe8f0fe);
  Color get onBrand => Color(dark ? 0xff062e6f : 0xffffffff);
  Color get brandInk => Color(dark ? 0xffd2e3fc : 0xff174ea6);
  Color get success => Color(dark ? 0xff81c995 : 0xff137333);
  Color get successSoft => Color(dark ? 0xff2c382f : 0xffe6f4ea);
  Color get danger => Color(dark ? 0xfff28b82 : 0xffb3261e);
  List<Color> get gradient => dark
      ? const [Color(0xff174ea6), Color(0xff1a5ac8), Color(0xff1a73e8)]
      : const [Color(0xff1a73e8), Color(0xff287ae6), Color(0xff4285f4)];
}

ThemeData neuroTheme(Brightness brightness) {
  _registerTypeface();
  final dark = brightness == Brightness.dark,
      p = NeuroPalette(brightness == Brightness.dark);
  final scheme =
      ColorScheme.fromSeed(seedColor: p.brand, brightness: brightness).copyWith(
        primary: p.brand,
        onPrimary: p.onBrand,
        primaryContainer: p.brandSoft,
        onPrimaryContainer: p.brandInk,
        secondary: p.brand,
        secondaryContainer: p.brandSoft,
        onSecondaryContainer: p.brandInk,
        surface: p.surface,
        surfaceContainer: p.surface,
        surfaceContainerLow: p.canvas,
        surfaceContainerHighest: p.secondarySurface,
        onSurface: p.ink,
        onSurfaceVariant: p.muted,
        outline: p.line,
        outlineVariant: p.lineSoft,
        error: p.danger,
        surfaceTint: Colors.transparent,
      );
  TextStyle type(
    double size,
    double line,
    FontWeight weight,
    Color color, {
    double? axis,
  }) => TextStyle(
    fontFamily: 'Inter',
    fontFamilyFallback: const ['Roboto', 'Arial'],
    fontSize: size,
    height: line / size,
    fontWeight: weight,
    color: color,
    letterSpacing: 0,
    fontVariations: axis == null ? null : [FontVariation('wght', axis)],
  );
  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: 'Inter',
  );
  final text = base.textTheme.copyWith(
    headlineMedium: type(28, 36, FontWeight.w600, p.ink, axis: 650),
    headlineSmall: type(24, 32, FontWeight.w600, p.ink),
    titleLarge: type(20, 28, FontWeight.w600, p.ink),
    titleMedium: type(16, 24, FontWeight.w600, p.ink),
    titleSmall: type(14, 20, FontWeight.w600, p.ink),
    bodyLarge: type(15, 24, FontWeight.w400, p.ink),
    bodyMedium: type(15, 24, FontWeight.w400, p.ink),
    bodySmall: type(13, 20, FontWeight.w400, p.muted),
    labelLarge: type(14, 20, FontWeight.w500, p.ink),
    labelMedium: type(12, 16, FontWeight.w500, p.muted),
  );
  final buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(5),
  );
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(4),
    borderSide: BorderSide(color: p.line),
  );
  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: p.canvas,
    dividerColor: p.lineSoft,
    appBarTheme: AppBarTheme(
      backgroundColor: p.surface,
      foregroundColor: p.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.surface,
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: BorderSide(color: p.brand, width: 2),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: buttonShape,
        minimumSize: const Size(48, 46),
        textStyle: text.labelLarge,
        foregroundColor: p.onBrand,
        backgroundColor: p.brand,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: buttonShape,
        minimumSize: const Size(48, 46),
        side: BorderSide(color: p.line),
        foregroundColor: p.brand,
        textStyle: text.labelLarge,
      ),
    ),
    cardTheme: CardThemeData(
      color: p.surface,
      surfaceTintColor: Colors.transparent,
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: p.line),
      ),
    ),
    dividerTheme: DividerThemeData(color: p.lineSoft, thickness: 1, space: 1),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: p.surface,
      indicatorColor: p.brandSoft,
      elevation: 0,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => type(
          12,
          16,
          states.contains(WidgetState.selected)
              ? FontWeight.w600
              : FontWeight.w500,
          states.contains(WidgetState.selected) ? p.brandInk : p.muted,
        ),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: p.surface,
      indicatorColor: p.brandSoft,
      selectedLabelTextStyle: text.labelLarge?.copyWith(color: p.brandInk),
      unselectedLabelTextStyle: text.labelLarge?.copyWith(color: p.muted),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dark ? p.secondarySurface : const Color(0xff303134),
      contentTextStyle: text.bodyMedium?.copyWith(color: Colors.white),
    ),
  );
}
