import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

/// The palette. Lapis from Badakhshan is the brand, saffron marks the
/// words being spoken, turquoise means "checked": three Afghan colours on
/// calm blue-greys.
abstract final class AppColors {
  // Light.
  static const background = Color(0xFFF1F3F9);
  static const card = Color(0xFFFFFFFF);
  static const sunken = Color(0xFFE8EBF4);
  static const border = Color(0xFFDDE2EE);
  static const ink = Color(0xFF0E1430);
  static const muted = Color(0xFF59617D);
  static const faint = Color(0xFF969DB4);

  // Dark.
  static const darkBackground = Color(0xFF080C1D);
  static const darkCard = Color(0xFF111731);
  static const darkSunken = Color(0xFF1A2140);
  static const darkBorder = Color(0xFF252D50);
  static const darkInk = Color(0xFFEFF1FA);
  static const darkMuted = Color(0xFFA3ABC8);
  static const darkFaint = Color(0xFF6A7396);

  static const lapis = Color(0xFF2340C9);
  static const lapisDark = Color(0xFF8FA5FF);
  static const lapisDeep = Color(0xFF131F6B);

  /// The word that is heard now.
  static const saffron = Color(0xFFF5A524);
  static const saffronInk = Color(0xFF9A5B00);

  /// Checked by a stronger model.
  static const turquoise = Color(0xFF0FA3A3);

  static const live = Color(0xFFE5374B);
  static const ok = turquoise;
  static const warn = Color(0xFFCB7A08);
  static const checking = Color(0xFF7C8DF0);

  /// Under a picture, whatever the theme.
  static const stage = Color(0xFF05081A);

  static const pastels = <Color>[
    Color(0xFFDDE4FF),
    Color(0xFFFFE9C4),
    Color(0xFFCDEFEC),
    Color(0xFFFADDE1),
    Color(0xFFE6DFFB),
    Color(0xFFDCEBD3),
  ];

  static const pastelInks = <Color>[
    Color(0xFF2340C9),
    Color(0xFF8A5600),
    Color(0xFF0B6E6E),
    Color(0xFFA62A3C),
    Color(0xFF5B3FA8),
    Color(0xFF3F6A24),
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
  final accent = dark ? AppColors.lapisDark : AppColors.lapis;
  final bg = dark ? AppColors.darkBackground : AppColors.background;
  final card = dark ? AppColors.darkCard : AppColors.card;
  final sunken = dark ? AppColors.darkSunken : AppColors.sunken;
  final border = dark ? AppColors.darkBorder : AppColors.border;
  final ink = dark ? AppColors.darkInk : AppColors.ink;
  final muted = dark ? AppColors.darkMuted : AppColors.muted;
  final faint = dark ? AppColors.darkFaint : AppColors.faint;
  final accentSoft = dark ? const Color(0xFF1E2A66) : const Color(0xFFE1E7FF);

  final scheme = ColorScheme(
    brightness: dark ? Brightness.dark : Brightness.light,
    primary: accent,
    onPrimary: dark ? const Color(0xFF0A1140) : Colors.white,
    primaryContainer: accentSoft,
    onPrimaryContainer: dark ? const Color(0xFFDCE3FF) : const Color(0xFF14257F),
    secondary: accent,
    onSecondary: Colors.white,
    secondaryContainer: sunken,
    onSecondaryContainer: ink,
    tertiary: AppColors.saffron,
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

  final radius = BorderRadius.circular(16);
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
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide.none),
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
      decoration: BoxDecoration(color: dark ? const Color(0xFF26305A) : AppColors.ink, borderRadius: BorderRadius.circular(8)),
      textStyle: t(12, FontWeight.w500, Colors.white),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dark ? const Color(0xFF26305A) : AppColors.ink,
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
      headlineMedium: t(30, FontWeight.w900, ink, height: 1.25),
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

/// A colour field from the top right to the bottom left.
///
/// Drawn on a small canvas and scaled up: on some graphics chips the
/// gradient of a large surface breaks off after 256 px, because the
/// shader counts in half precision.
class ColorField extends Decoration {
  const ColorField(this.colors, {this.stops, this.radius = 0});

  final List<Color> colors;
  final List<double>? stops;
  final double radius;

  @override
  Path getClipPath(Rect rect, TextDirection textDirection) =>
      Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _ColorFieldPainter(this);
}

class _ColorFieldPainter extends BoxPainter {
  _ColorFieldPainter(this.d);
  final ColorField d;

  static const _unit = Rect.fromLTWH(0, 0, 100, 100);
  late final _paint = Paint()
    ..shader = LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: d.colors, stops: d.stops)
        .createShader(_unit);

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size!;
    if (size.isEmpty) return;
    final kx = size.width / 100, ky = size.height / 100;
    canvas
      ..save()
      ..translate(offset.dx, offset.dy)
      ..scale(kx, ky)
      ..drawRRect(RRect.fromRectAndRadius(_unit, Radius.elliptical(d.radius / kx, d.radius / ky)), _paint)
      ..restore();
  }
}
