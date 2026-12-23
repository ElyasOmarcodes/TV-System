import 'dart:ui' show lerpDouble;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

/// The palette. Lapis from Badakhshan is the brand, saffron marks the
/// words being spoken, turquoise means "checked": three Afghan colours on
/// one calm blue: the page is of one colour, without a pattern.
abstract final class AppColors {
  // Light.
  static const background = Color(0xFFD9E2F6);
  static const card = Color(0xFFFFFFFF);
  static const sunken = Color(0xFFE8EBF4);
  static const border = Color(0xFFDDE2EE);
  static const ink = Color(0xFF0E1430);
  static const muted = Color(0xFF59617D);
  static const faint = Color(0xFF969DB4);

  // Dark.
  static const darkBackground = Color(0xFF0F1635);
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
    required this.glass,
  });

  /// The body of a pane: the colour of the page shines through it.
  final Color glass;

  final Color sunken;
  final Color border;
  final Color faint;
  final Color accentSoft;
  final bool dark;

  static Palette of(BuildContext context) => Theme.of(context).extension<Palette>()!;

  @override
  Palette copyWith({Color? sunken, Color? border, Color? faint, Color? accentSoft, bool? dark, Color? glass}) => Palette(
        sunken: sunken ?? this.sunken,
        border: border ?? this.border,
        faint: faint ?? this.faint,
        accentSoft: accentSoft ?? this.accentSoft,
        dark: dark ?? this.dark,
        glass: glass ?? this.glass,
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
      glass: Color.lerp(glass, other.glass, t)!,
    );
  }
}

/// The edge of a pane of glass: it catches light at the top left and,
/// weaker, at the bottom right. As a shape, every card, button, chip, menu
/// and dialog of the app gets it from the theme.
class GlassBorder extends OutlinedBorder {
  const GlassBorder({this.radius = 24, this.dark = false, this.strength = 1, this.bottom = true, super.side});

  final double radius;
  final bool dark;
  final double strength;

  /// False for sheets that stand on the lower edge of the screen.
  final bool bottom;

  RRect _r(Rect rect, [double inset = 0]) {
    final r = Radius.circular((radius > rect.shortestSide / 2 ? rect.shortestSide / 2 : radius) - inset);
    final box = rect.deflate(inset);
    return bottom ? RRect.fromRectAndRadius(box, r) : RRect.fromRectAndCorners(box, topLeft: r, topRight: r);
  }

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  GlassBorder copyWith({BorderSide? side}) =>
      GlassBorder(radius: radius, dark: dark, strength: strength, bottom: bottom, side: side ?? this.side);

  @override
  GlassBorder scale(double t) => GlassBorder(radius: radius * t, dark: dark, strength: strength, bottom: bottom, side: side.scale(t));

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => a is GlassBorder
      ? GlassBorder(
          radius: lerpDouble(a.radius, radius, t)!,
          dark: dark,
          strength: lerpDouble(a.strength, strength, t)!,
          bottom: bottom,
          side: BorderSide.lerp(a.side, side, t))
      : super.lerpFrom(a, t);

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => b is GlassBorder ? b.lerpFrom(this, t) : super.lerpTo(b, t);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => Path()..addRRect(_r(rect));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => Path()..addRRect(_r(rect));

  @override
  void paintInterior(Canvas canvas, Rect rect, Paint paint, {TextDirection? textDirection}) => canvas.drawRRect(_r(rect), paint);

  @override
  bool get preferPaintInterior => true;

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (rect.isEmpty) return;
    if (side.style != BorderStyle.none && side.width > 0) {
      canvas.drawRRect(_r(rect, side.width / 2), side.toPaint());
      return;
    }
    // From the middle: far coordinates break gradients on some chips.
    canvas
      ..save()
      ..translate(rect.center.dx, rect.center.dy);
    final here = rect.shift(-rect.center);
    final a = (dark ? 0.30 : 0.95) * strength;
    canvas
      ..drawRRect(
        _r(here, 0.55),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: a),
              Colors.white.withValues(alpha: a * 0.22),
              Colors.white.withValues(alpha: a * 0.18),
              Colors.white.withValues(alpha: a * 0.6),
            ],
            stops: const [0, 0.35, 0.7, 1],
          ).createShader(here),
      )
      ..restore();
  }

  @override
  bool operator ==(Object other) =>
      other is GlassBorder &&
      other.radius == radius &&
      other.dark == dark &&
      other.strength == strength &&
      other.bottom == bottom &&
      other.side == side;

  @override
  int get hashCode => Object.hash(radius, dark, strength, bottom, side);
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
  final accentSoft = dark ? const Color(0x4D6C86FF) : const Color(0x294C6BFF);
  final glass = dark ? const Color(0x14C9D4FF) : const Color(0x8FFFFFFF);
  // Panes that stand over text (menus, dialogs) let less through.
  final thick = dark ? const Color(0xEB141B38) : const Color(0xEBF9FAFF);
  GlassBorder rim(double radius, {double strength = 1, bool bottom = true}) =>
      GlassBorder(radius: radius, dark: dark, strength: strength, bottom: bottom);
  const pill = 99.0;
  final field = BorderRadius.circular(22);

  final scheme = ColorScheme(
    brightness: dark ? Brightness.dark : Brightness.light,
    primary: accent,
    onPrimary: dark ? const Color(0xFF0A1140) : Colors.white,
    primaryContainer: dark ? const Color(0xFF1E2A66) : const Color(0xFFE1E7FF),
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
    extensions: [Palette(sunken: sunken, border: border, faint: faint, accentSoft: accentSoft, dark: dark, glass: glass)],
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
    }),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: t(18, FontWeight.w800, ink),
    ),
    cardTheme: CardThemeData(
      color: glass,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      margin: EdgeInsets.zero,
      shape: rim(26),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: glass,
      selectedColor: accentSoft,
      side: BorderSide.none,
      shape: rim(pill),
      labelStyle: t(13, FontWeight.w700, WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? accent : ink)),
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 6),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: rim(pill, strength: dark ? 1.4 : 0.6),
        elevation: 0,
        textStyle: t(14, FontWeight.w700, Colors.white),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: rim(pill),
        side: BorderSide.none,
        backgroundColor: glass,
        foregroundColor: ink,
        textStyle: t(14, FontWeight.w600, ink),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: const StadiumBorder(),
        textStyle: t(14, FontWeight.w700, ink),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(shape: const CircleBorder()),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: accent,
      foregroundColor: scheme.onPrimary,
      elevation: 0,
      highlightElevation: 0,
      hoverElevation: 0,
      shape: rim(pill, strength: dark ? 1.4 : 0.6),
      extendedTextStyle: t(14, FontWeight.w800, scheme.onPrimary),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: muted,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(20))),
      titleTextStyle: t(15, FontWeight.w700, ink),
      subtitleTextStyle: t(12.5, FontWeight.w400, muted),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? const Color(0x1AC9D4FF) : const Color(0x99FFFFFF),
      hintStyle: t(14, FontWeight.w400, faint),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      border: OutlineInputBorder(borderRadius: field, borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(
          borderRadius: field, borderSide: BorderSide(color: dark ? const Color(0x2EFFFFFF) : const Color(0xE6FFFFFF))),
      focusedBorder: OutlineInputBorder(borderRadius: field, borderSide: BorderSide(color: accent, width: 1.4)),
    ),
    switchTheme: SwitchThemeData(
      trackOutlineColor: WidgetStatePropertyAll(dark ? const Color(0x40FFFFFF) : const Color(0xF2FFFFFF)),
      trackOutlineWidth: const WidgetStatePropertyAll(1.2),
      // The same size on and off, like a bead in a glass tube.
      thumbIcon: const WidgetStatePropertyAll(Icon(Icons.circle, color: Colors.transparent)),
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected)
          ? (dark ? AppColors.lapis : accent)
          : (dark ? const Color(0x33C9D4FF) : const Color(0x33596BA8))),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: accent,
      thumbColor: accent,
      inactiveTrackColor: dark ? const Color(0x33C9D4FF) : const Color(0x33596BA8),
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
      shape: const GlassBorder(radius: pill, dark: true),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: thick,
      surfaceTintColor: Colors.transparent,
      shape: rim(24),
      textStyle: t(14, FontWeight.w500, ink),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: dark ? const Color(0xC4141B38) : const Color(0xC7F6F8FF),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: rim(32),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: dark ? const Color(0xC4141B38) : const Color(0xC7F6F8FF),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      showDragHandle: true,
      shape: rim(34, bottom: false),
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
