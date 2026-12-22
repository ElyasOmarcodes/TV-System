import 'package:material_ui/material_ui.dart';

/// Flat, light palette: white cards, slim navy rail, one magenta accent.
abstract final class AppColors {
  static const background = Color(0xFFF7F7F8);
  static const card = Color(0xFFFFFFFF);
  static const border = Color(0xFFECEEF1);
  static const ink = Color(0xFF1D1F30);
  static const muted = Color(0xFF6E7387);
  static const rail = Color(0xFF1D1F30);

  static const darkBackground = Color(0xFF14151F);
  static const darkCard = Color(0xFF1F2130);
  static const darkBorder = Color(0xFF2C2E40);
  static const darkInk = Color(0xFFF2F2F5);
  static const darkMuted = Color(0xFF9BA0B4);

  static const magenta = Color(0xFFA70D67);
  static const live = Color(0xFFD93A3A);
  static const ok = Color(0xFF1E8E5A);
  static const warn = Color(0xFFB7791F);

  static const pastels = <Color>[
    Color(0xFFFADCE6),
    Color(0xFFFBEBC8),
    Color(0xFFCDEEE7),
    Color(0xFFDCE4FA),
    Color(0xFFE7DFF7),
    Color(0xFFFDE3D3),
  ];

  static const pastelInks = <Color>[
    Color(0xFF9C2B57),
    Color(0xFF8A6414),
    Color(0xFF14685A),
    Color(0xFF2C4A8A),
    Color(0xFF57418F),
    Color(0xFF94502A),
  ];
}

/// Built once per brightness (not on every rebuild).
final ThemeData lightTheme = _build(dark: false);
final ThemeData darkTheme = _build(dark: true);

ThemeData _build({required bool dark}) {
  const accent = AppColors.magenta;
  final bg = dark ? AppColors.darkBackground : AppColors.background;
  final card = dark ? AppColors.darkCard : AppColors.card;
  final border = dark ? AppColors.darkBorder : AppColors.border;
  final ink = dark ? AppColors.darkInk : AppColors.ink;
  final muted = dark ? AppColors.darkMuted : AppColors.muted;

  final scheme = ColorScheme(
    brightness: dark ? Brightness.dark : Brightness.light,
    primary: dark ? const Color(0xFFF08BC4) : accent,
    onPrimary: dark ? const Color(0xFF3B0023) : Colors.white,
    primaryContainer: dark ? const Color(0xFF5A1B3E) : AppColors.pastels.first,
    onPrimaryContainer: dark ? const Color(0xFFFFD8EA) : const Color(0xFF6B0B43),
    secondary: accent,
    onSecondary: Colors.white,
    // Tonal buttons (play, CC) sit on this; it must not be the accent.
    secondaryContainer: dark ? const Color(0xFF3A2A35) : const Color(0xFFF6E3EC),
    onSecondaryContainer: dark ? const Color(0xFFFFD8EA) : const Color(0xFF6B0B43),
    error: const Color(0xFFB3261E),
    onError: Colors.white,
    surface: card,
    onSurface: ink,
    surfaceContainerHighest: dark ? AppColors.darkBorder : const Color(0xFFF0F0F2),
    surfaceContainer: dark ? const Color(0xFF242638) : const Color(0xFFF4F4F6),
    onSurfaceVariant: muted,
    outline: border,
    outlineVariant: border,
  );

  TextStyle t(double size, FontWeight w, Color c) =>
      TextStyle(fontSize: size, fontWeight: w, color: c, fontFamily: 'Vazirmatn', height: 1.45);

  return ThemeData(
    useMaterial3: true,
    brightness: scheme.brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    canvasColor: bg,
    fontFamily: 'Vazirmatn',
    fontFamilyFallback: const ['Manrope'],
    splashFactory: InkRipple.splashFactory,
    visualDensity: VisualDensity.standard,
    dividerColor: border,
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: t(18, FontWeight.w800, ink),
    ),
    cardTheme: CardThemeData(
      color: card,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: border),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: card,
      selectedColor: scheme.primaryContainer,
      side: BorderSide(color: border),
      shape: const StadiumBorder(),
      labelStyle: t(13, FontWeight.w600, ink),
      showCheckmark: false,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: card,
      elevation: 0,
      height: 64,
      surfaceTintColor: Colors.transparent,
      indicatorColor: scheme.primaryContainer,
      labelTextStyle: WidgetStatePropertyAll(t(12, FontWeight.w600, ink)),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: AppColors.rail,
      indicatorColor: const Color(0xFF3A3D57),
      selectedIconTheme: const IconThemeData(color: Colors.white),
      unselectedIconTheme: const IconThemeData(color: Color(0xFFB9BCCD)),
      selectedLabelTextStyle: t(12, FontWeight.w700, Colors.white),
      unselectedLabelTextStyle: t(12, FontWeight.w500, const Color(0xFFB9BCCD)),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: muted,
      titleTextStyle: t(15, FontWeight.w700, ink),
      subtitleTextStyle: t(12.5, FontWeight.w400, muted),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: card,
      hintStyle: t(14, FontWeight.w400, muted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: border)),
      enabledBorder:
          OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: border)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: scheme.primary, width: 1.4)),
    ),
    switchTheme: SwitchThemeData(
      trackOutlineColor: WidgetStateProperty.resolveWith(
          (st) => st.contains(WidgetState.selected) ? Colors.transparent : muted),
      thumbColor: WidgetStateProperty.resolveWith(
          (st) => st.contains(WidgetState.selected) ? Colors.white : muted),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: scheme.primary,
      thumbColor: scheme.primary,
      inactiveTrackColor: border,
      trackHeight: 4,
    ),
    textTheme: TextTheme(
      titleLarge: t(20, FontWeight.w800, ink),
      titleMedium: t(16, FontWeight.w700, ink),
      titleSmall: t(14, FontWeight.w700, ink),
      bodyLarge: t(16, FontWeight.w400, ink),
      bodyMedium: t(14, FontWeight.w400, ink),
      bodySmall: t(12.5, FontWeight.w400, muted),
      labelLarge: t(14, FontWeight.w700, ink),
      labelMedium: t(12.5, FontWeight.w600, muted),
      labelSmall: t(11.5, FontWeight.w500, muted),
    ),
  );
}

Color pastelFor(String id, bool dark) {
  final i = id.hashCode.abs() % AppColors.pastels.length;
  final base = AppColors.pastels[i];
  return dark ? Color.alphaBlend(base.withValues(alpha: 0.22), AppColors.darkCard) : base;
}

Color pastelInkFor(String id, bool dark) {
  final i = id.hashCode.abs() % AppColors.pastels.length;
  return dark ? AppColors.pastels[i] : AppColors.pastelInks[i];
}
