import 'package:material_ui/material_ui.dart';

/// Flat, pastel "bento dashboard" palette taken from the user's reference:
/// very light background, white rounded cards, slim dark-navy rail,
/// pastel pink / yellow / teal fills, no shadows anywhere.
abstract final class AppColors {
  static const background = Color(0xFFF7F7F8);
  static const card = Color(0xFFFFFFFF);
  static const border = Color(0xFFECEEF1);
  static const ink = Color(0xFF1D1F30);
  static const muted = Color(0xFF8A8FA3);
  static const rail = Color(0xFF1D1F30);

  static const darkBackground = Color(0xFF14151F);
  static const darkCard = Color(0xFF1F2130);
  static const darkBorder = Color(0xFF2C2E40);
  static const darkInk = Color(0xFFF2F2F5);
  static const darkMuted = Color(0xFF9BA0B4);

  /// Deep magenta — the user's "watermelon" color, used sparingly.
  static const magenta = Color(0xFFA70D67);

  static const pastels = <Color>[
    Color(0xFFFADCE6), // pink
    Color(0xFFFBEBC8), // yellow
    Color(0xFFCDEEE7), // teal
    Color(0xFFDCE4FA), // soft blue
    Color(0xFFE7DFF7), // lavender
    Color(0xFFFDE3D3), // peach
  ];

  static const pastelInks = <Color>[
    Color(0xFF9C2B57),
    Color(0xFF8A6414),
    Color(0xFF14685A),
    Color(0xFF2C4A8A),
    Color(0xFF57418F),
    Color(0xFF94502A),
  ];

  static Color pastel(int index, bool dark) {
    final base = pastels[index % pastels.length];
    return dark
        ? Color.alphaBlend(base.withValues(alpha: 0.22), darkCard)
        : base;
  }

  static Color pastelInk(int index, bool dark) {
    return dark
        ? pastels[index % pastels.length]
        : pastelInks[index % pastelInks.length];
  }
}

ThemeData buildAppTheme({required bool dark, required Color accent}) {
  final bg = dark ? AppColors.darkBackground : AppColors.background;
  final card = dark ? AppColors.darkCard : AppColors.card;
  final border = dark ? AppColors.darkBorder : AppColors.border;
  final ink = dark ? AppColors.darkInk : AppColors.ink;
  final muted = dark ? AppColors.darkMuted : AppColors.muted;

  final scheme = ColorScheme(
    brightness: dark ? Brightness.dark : Brightness.light,
    primary: accent,
    onPrimary: Colors.white,
    secondary: accent,
    onSecondary: Colors.white,
    error: const Color(0xFFB3261E),
    onError: Colors.white,
    surface: card,
    onSurface: ink,
    surfaceContainerHighest: dark
        ? AppColors.darkBorder
        : const Color(0xFFF0F0F2),
    onSurfaceVariant: muted,
    outline: border,
    outlineVariant: border,
  );

  const radius = 26.0;

  return ThemeData(
    useMaterial3: true,
    brightness: dark ? Brightness.dark : Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    fontFamily: 'Vazirmatn',
    fontFamilyFallback: const ['Manrope'],
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
    ),
    cardTheme: CardThemeData(
      color: card,
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: BorderSide(color: border),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: card,
      selectedColor: AppColors.pastels.first,
      side: BorderSide(color: border),
      shape: const StadiumBorder(),
      labelStyle: TextStyle(color: ink, fontFamily: 'Vazirmatn'),
      showCheckmark: false,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: card,
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      indicatorColor: AppColors.pastels.first,
      labelTextStyle: WidgetStatePropertyAll(
        TextStyle(fontSize: 12, color: ink, fontFamily: 'Vazirmatn'),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? accent
            : (dark ? AppColors.darkBorder : const Color(0xFFD9DBE2)),
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: accent,
      inactiveTrackColor: dark ? AppColors.darkBorder : const Color(0xFFE4E5EA),
      thumbColor: accent,
      overlayColor: accent.withValues(alpha: 0.12),
      trackHeight: 5,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: card,
      hintStyle: TextStyle(color: muted, fontFamily: 'Vazirmatn'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(999),
        borderSide: BorderSide(color: border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(999),
        borderSide: BorderSide(color: border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(999),
        borderSide: BorderSide(color: accent, width: 1.4),
      ),
    ),
    textTheme: TextTheme(
      headlineSmall: TextStyle(
        fontSize: 24,
        fontWeight: FontWeight.w800,
        color: ink,
        fontFamily: 'Vazirmatn',
      ),
      titleLarge: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w800,
        color: ink,
        fontFamily: 'Vazirmatn',
      ),
      titleMedium: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w700,
        color: ink,
        fontFamily: 'Vazirmatn',
      ),
      bodyMedium: TextStyle(fontSize: 14, color: ink, fontFamily: 'Vazirmatn'),
      bodySmall: TextStyle(
        fontSize: 12.5,
        color: muted,
        fontFamily: 'Vazirmatn',
      ),
      labelSmall: TextStyle(
        fontSize: 11.5,
        color: muted,
        fontFamily: 'Vazirmatn',
      ),
    ),
  );
}

/// Latin / numeral style (Manrope), as in the reference's clean numerals.
TextStyle numeralStyle({
  double size = 20,
  FontWeight weight = FontWeight.w800,
  Color? color,
}) {
  return TextStyle(
    fontFamily: 'Manrope',
    fontSize: size,
    fontWeight: weight,
    color: color,
    height: 1.1,
  );
}
