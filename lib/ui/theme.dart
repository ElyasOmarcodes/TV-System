import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

/// The palette: calm neutrals, one berry accent, clear state colours.
abstract final class AppColors {
  // Light.
  static const background = Color(0xFFF4F5F8);
  static const card = Color(0xFFFFFFFF);
  static const sunken = Color(0xFFECEEF3);
  static const border = Color(0xFFE2E5EC);
  static const ink = Color(0xFF131722);
  static const muted = Color(0xFF5F6779);
  static const faint = Color(0xFF9AA0B0);

  // Dark.
  static const darkBackground = Color(0xFF0D0F16);
  static const darkCard = Color(0xFF151823);
  static const darkSunken = Color(0xFF1B1F2C);
  static const darkBorder = Color(0xFF262B3B);
  static const darkInk = Color(0xFFEEF0F6);
  static const darkMuted = Color(0xFF9CA3B6);
  static const darkFaint = Color(0xFF687087);

  /// The brand accent (the CC button, the live text's marks).
  static const berry = Color(0xFFB0126E);
  static const berryDark = Color(0xFFF2669F);

  static const live = Color(0xFFE5484D);
  static const ok = Color(0xFF1D9A5B);
  static const warn = Color(0xFFC27C0E);

  /// A line being checked by a stronger model.
  static const checking = Color(0xFF3B6FE0);

  /// The navigation rail (always dark).
  static const rail = Color(0xFF10131C);
  static const railInk = Color(0xFFB7BCCB);

  static const pastels = <Color>[
    Color(0xFFFADCE8),
    Color(0xFFFBEACB),
    Color(0xFFCFEFE6),
    Color(0xFFDCE5FB),
    Color(0xFFE8E0F8),
    Color(0xFFFDE4D4),
  ];

  static const pastelInks = <Color>[
    Color(0xFF9C2B5A),
    Color(0xFF85600F),
    Color(0xFF13695A),
    Color(0xFF2B4B8C),
    Color(0xFF574190),
    Color(0xFF93502A),
  ];
}

/// Durations and curves of every animation, so motion feels of one piece.
abstract final class Motion {
  static const fast = Duration(milliseconds: 140);
  static const medium = Duration(milliseconds: 240);
  static const slow = Duration(milliseconds: 380);

  /// Things that arrive.
  static const enter = Cubic(0.2, 0.0, 0.0, 1.0);

  /// Things that leave.
  static const exit = Cubic(0.4, 0.0, 1.0, 1.0);
}

/// Colours that are not in the Material scheme.
@immutable
class Palette extends ThemeExtension<Palette> {
  const Palette({
    required this.sunken,
    required this.border,
    required this.faint,
    required this.accentSoft,
    required this.dark,
  });

  final Color sunken;
  final Color border;
  final Color faint;
  final Color accentSoft;
  final bool dark;

  static Palette of(BuildContext context) => Theme.of(context).extension<Palette>()!;

  @override
  Palette copyWith({Color? sunken, Color? border, Color? faint, Color? accentSoft, bool? dark}) => Palette(
        sunken: sunken ?? this.sunken,
        border: border ?? this.border,
        faint: faint ?? this.faint,
        accentSoft: accentSoft ?? this.accentSoft,
        dark: dark ?? this.dark,
      );

  @override
  Palette lerp(Palette? other, double t) {
    if (other == null) return this;
    return Palette(
      sunken: Color.lerp(sunken, other.sunken, t)!,
      border: Color.lerp(border, other.border, t)!,
      faint: Color.lerp(faint, other.faint, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      dark: t < 0.5 ? dark : other.dark,
    );
  }
}

/// Built once per brightness (not on every rebuild).
final ThemeData lightTheme = _build(dark: false);
final ThemeData darkTheme = _build(dark: true);

ThemeData _build({required bool dark}) {
  final accent = dark ? AppColors.berryDark : AppColors.berry;
  final bg = dark ? AppColors.darkBackground : AppColors.background;
  final card = dark ? AppColors.darkCard : AppColors.card;
  final sunken = dark ? AppColors.darkSunken : AppColors.sunken;
  final border = dark ? AppColors.darkBorder : AppColors.border;
  final ink = dark ? AppColors.darkInk : AppColors.ink;
  final muted = dark ? AppColors.darkMuted : AppColors.muted;
  final faint = dark ? AppColors.darkFaint : AppColors.faint;
  final accentSoft = dark ? const Color(0xFF3A1630) : const Color(0xFFFBE4F0);

  final scheme = ColorScheme(
    brightness: dark ? Brightness.dark : Brightness.light,
    primary: accent,
    onPrimary: dark ? const Color(0xFF2E0019) : Colors.white,
    primaryContainer: accentSoft,
    onPrimaryContainer: dark ? const Color(0xFFFFD9EA) : const Color(0xFF6A0A42),
    secondary: accent,
    onSecondary: Colors.white,
    secondaryContainer: sunken,
    onSecondaryContainer: ink,
    tertiary: AppColors.checking,
    onTertiary: Colors.white,
    error: const Color(0xFFD6334A),
    onError: Colors.white,
    surface: card,
    onSurface: ink,
    surfaceContainerLowest: card,
    surfaceContainerLow: card,
    surfaceContainer: sunken,
    surfaceContainerHigh: sunken,
    surfaceContainerHighest: border,
    onSurfaceVariant: muted,
    outline: border,
    outlineVariant: border,
    shadow: Colors.black,
    inverseSurface: dark ? AppColors.darkInk : AppColors.ink,
    onInverseSurface: dark ? AppColors.ink : Colors.white,
  );

  TextStyle t(double size, FontWeight w, Color c, {double height = 1.45}) =>
      TextStyle(fontSize: size, fontWeight: w, color: c, fontFamily: 'Vazirmatn', height: height);

  final radius = BorderRadius.circular(14);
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
    hoverColor: ink.withValues(alpha: 0.04),
    focusColor: accent.withValues(alpha: 0.12),
    highlightColor: Colors.transparent,
    extensions: [Palette(sunken: sunken, border: border, faint: faint, accentSoft: accentSoft, dark: dark)],
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
    }),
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
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: border)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: card,
      selectedColor: accentSoft,
      side: BorderSide(color: border),
      shape: const StadiumBorder(),
      labelStyle: t(13, FontWeight.w600, ink),
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 6),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        visualDensity: VisualDensity.compact,
        side: WidgetStatePropertyAll(BorderSide(color: border)),
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? accentSoft : card),
        foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? scheme.onPrimaryContainer : ink),
        textStyle: WidgetStatePropertyAll(t(13, FontWeight.w600, ink)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: radius),
        textStyle: t(14, FontWeight.w700, Colors.white),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: radius),
        side: BorderSide(color: border),
        foregroundColor: ink,
        textStyle: t(14, FontWeight.w600, ink),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: radius),
        textStyle: t(14, FontWeight.w600, ink),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: card,
      elevation: 0,
      height: 66,
      surfaceTintColor: Colors.transparent,
      indicatorColor: accentSoft,
      indicatorShape: const StadiumBorder(),
      labelTextStyle: WidgetStatePropertyAll(t(12, FontWeight.w700, ink)),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: muted,
      shape: RoundedRectangleBorder(borderRadius: radius),
      titleTextStyle: t(15, FontWeight.w700, ink),
      subtitleTextStyle: t(12.5, FontWeight.w400, muted),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: sunken,
      hintStyle: t(14, FontWeight.w400, faint),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      border: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: Colors.transparent)),
      focusedBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: accent, width: 1.4)),
    ),
    switchTheme: SwitchThemeData(
      trackOutlineColor: WidgetStateProperty.resolveWith(
          (st) => st.contains(WidgetState.selected) ? Colors.transparent : faint),
      thumbColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? Colors.white : faint),
      trackColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? accent : sunken),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: accent,
      thumbColor: accent,
      inactiveTrackColor: border,
      trackHeight: 4,
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 450),
      decoration: BoxDecoration(color: dark ? const Color(0xFF2A3042) : AppColors.ink, borderRadius: BorderRadius.circular(8)),
      textStyle: t(12, FontWeight.w500, Colors.white),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dark ? const Color(0xFF2A3042) : AppColors.ink,
      contentTextStyle: t(14, FontWeight.w500, Colors.white),
      shape: RoundedRectangleBorder(borderRadius: radius),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: radius, side: BorderSide(color: border)),
      textStyle: t(14, FontWeight.w500, ink),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: card,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll(6),
      radius: const Radius.circular(3),
      thumbColor: WidgetStatePropertyAll(faint.withValues(alpha: 0.5)),
    ),
    textTheme: TextTheme(
      headlineSmall: t(24, FontWeight.w800, ink, height: 1.3),
      titleLarge: t(20, FontWeight.w800, ink, height: 1.35),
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
  return dark ? Color.alphaBlend(base.withValues(alpha: 0.20), AppColors.darkCard) : base;
}

Color pastelInkFor(String id, bool dark) {
  final i = id.hashCode.abs() % AppColors.pastels.length;
  return dark ? AppColors.pastels[i] : AppColors.pastelInks[i];
}
