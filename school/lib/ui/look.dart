import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/keep.dart';

/// One colour for one thing: a light and a deep end, and what is written on it.
class Tone {
  const Tone(this.light, this.deep, {this.on = Colors.white, this.night});

  final Color light;
  final Color deep;
  final Color on;

  /// Instead of [deep] for marks and words on a dark ground.
  final Color? night;

  LinearGradient get sweep => LinearGradient(begin: AlignmentDirectional.topEnd, end: AlignmentDirectional.bottomStart, colors: [light, Color.lerp(light, deep, 0.62)!, deep], stops: const [0, 0.42, 0.8]);

  /// On the ground of the page.
  Color ink(Look l) => l.dark ? night ?? light : deep;

  /// A breath of it, behind something.
  Color veil(Look l) => l.dark ? Color.alphaBlend(light.withValues(alpha: 0.16), l.card) : Color.alphaBlend(light.withValues(alpha: 0.13), l.card);

  static const rose = Tone(Color(0xFFFF6B8B), Color(0xFFE02D5F), night: Color(0xFFFF8AA3));
  static const coral = Tone(Color(0xFFFF9A62), Color(0xFFE4511F), night: Color(0xFFFFA477));
  static const amber = Tone(Color(0xFFFFD15C), Color(0xFFFFAE1A), on: Color(0xFF3D2400), night: Color(0xFFFFC857));
  static const leaf = Tone(Color(0xFF5FD38A), Color(0xFF1C8A4C), night: Color(0xFF6FDC97));
  static const sea = Tone(Color(0xFF35CDB9), Color(0xFF0A8C82), night: Color(0xFF52DDC9));
  static const sky = Tone(Color(0xFF58B7FF), Color(0xFF1C74E0), night: Color(0xFF7DC5FF));
  static const violet = Tone(Color(0xFFA583FF), Color(0xFF6B3FE8), night: Color(0xFFBBA2FF));
  static const orchid = Tone(Color(0xFFF08BE0), Color(0xFFB836B0), night: Color(0xFFF5A3E8));
  static const slate = Tone(Color(0xFF8C97B8), Color(0xFF55607F), night: Color(0xFFABB5D1));

  /// Of the amber the deep end is too light for words on white.
  Color word(Look l) => this == amber && !l.dark ? const Color(0xFF935800) : ink(l);
}

/// The colour of the whole program. The person chooses.
class Accent {
  const Accent(this.name, this.key, this.night, this.silk);

  final String name;

  /// Of keys and marks, by day and by night.
  final Color key;
  final Color night;

  /// From the dark side to the light one.
  final List<Color> silk;

  static const all = [
    Accent('شفق', Color(0xFF7A34D9), Color(0xFFB48BFF), [Color(0xFF3A1478), Color(0xFFA62BB5), Color(0xFFFF5F7E), Color(0xFFFFB65C)]),
    Accent('فېروزه', Color(0xFF07817B), Color(0xFF4AD9C8), [Color(0xFF053B52), Color(0xFF0B8C8E), Color(0xFF35CDAE), Color(0xFFD9F27A)]),
    Accent('لاجورد', Color(0xFF2459E0), Color(0xFF86AEFF), [Color(0xFF121E70), Color(0xFF2B62F0), Color(0xFF35B6F2), Color(0xFFA9F1E2)]),
    Accent('انار', Color(0xFFC81E50), Color(0xFFFF8BA4), [Color(0xFF4C0B31), Color(0xFFC41F52), Color(0xFFFF6A5F), Color(0xFFFFBE8C)]),
    Accent('زعفران', Color(0xFFB35300), Color(0xFFFFBE5C), [Color(0xFF6B2203), Color(0xFFCF5F05), Color(0xFFFFA722), Color(0xFFFFE48A)]),
    Accent('پسته', Color(0xFF2A7D3A), Color(0xFF8EDB84), [Color(0xFF0C4133), Color(0xFF23874A), Color(0xFF86CC4C), Color(0xFFF3F29A)]),
  ];
}

/// How everything looks: soft white cards on a tinted ground, one strong
/// colour for each thing, IBM Plex for every word.
class Look extends ThemeExtension<Look> {
  const Look({required this.dark, required this.accent, required this.motion, this.flow = false});

  final bool dark;
  final Accent accent;

  /// Things move and flow.
  final bool motion;

  /// The silk flows on and on.
  final bool flow;

  static Look of(BuildContext context) => Theme.of(context).extension<Look>()!;

  Color get key => dark ? accent.night : accent.key;
  Color get onKey => dark ? const Color(0xFF17102B) : Colors.white;

  Color get page => dark ? const Color(0xFF120E1F) : const Color(0xFFF6F4FB);
  Color get card => dark ? const Color(0xFF1D1830) : Colors.white;

  /// Fields and tracks, a little deeper than their card.
  Color get sunk => dark ? const Color(0xFF292340) : const Color(0xFFF0EDF8);
  Color get line => dark ? const Color(0xFF352E50) : const Color(0xFFE5E0F0);
  Color get ink => dark ? const Color(0xFFF4F1FC) : const Color(0xFF211A36);
  Color get dim => dark ? const Color(0xFFB5AECB) : const Color(0xFF645C7C);
  Color get faint => dark ? const Color(0xFF7D7598) : const Color(0xFF9C95B3);

  Color get yes => dark ? const Color(0xFF6FDC97) : const Color(0xFF14783F);
  Color get no => dark ? const Color(0xFFFF8E8E) : const Color(0xFFC92A3A);
  Color get wait => dark ? const Color(0xFFFFC857) : const Color(0xFF935800);

  /// Behind a word somebody changed.
  Color get marker => dark ? const Color(0xFF5A4212) : const Color(0xFFFFE9A8);

  /// The languages in charts. Told apart by everybody, also on dark ground.
  Color tongue(String lang) => switch (lang) {
        'ps' => dark ? const Color(0xFF8A66F5) : const Color(0xFF7A4DF0),
        'fa' => dark ? const Color(0xFF1AA392) : const Color(0xFF0C9F92),
        'ar' => dark ? const Color(0xFFD98518) : const Color(0xFFF08A00),
        _ => dark ? const Color(0xFFDB4F96) : const Color(0xFFE23D86),
      };

  static TextStyle _t(double size, FontWeight w, double height) =>
      TextStyle(fontFamily: 'Plex', fontSize: size, fontWeight: w, height: height, leadingDistribution: TextLeadingDistribution.even);

  TextStyle get huge => _t(27, FontWeight.w700, 1.45).copyWith(color: ink);
  TextStyle get head => _t(20, FontWeight.w600, 1.5).copyWith(color: ink);
  TextStyle get title => _t(16.5, FontWeight.w600, 1.5).copyWith(color: ink);
  TextStyle get body => _t(15.5, FontWeight.w400, 1.65).copyWith(color: ink);
  TextStyle get small => _t(13.5, FontWeight.w400, 1.55).copyWith(color: dim);
  TextStyle get label => _t(14.5, FontWeight.w600, 1.45).copyWith(color: ink);

  /// What is read and written: large, with room for every dot.
  TextStyle get script => _t(20, FontWeight.w400, 2.0).copyWith(color: ink);

  /// Two soft shadows: one near, one far and tinted.
  List<BoxShadow> shade([Color? tint, double much = 1]) => dark
      ? [BoxShadow(color: Colors.black.withValues(alpha: 0.28 * much), blurRadius: 24, offset: const Offset(0, 10))]
      : [
          BoxShadow(color: (tint ?? const Color(0xFF4B3A86)).withValues(alpha: (tint == null ? 0.05 : 0.10) * much), blurRadius: 4, offset: const Offset(0, 1)),
          BoxShadow(color: (tint ?? const Color(0xFF4B3A86)).withValues(alpha: (tint == null ? 0.09 : 0.26) * much), blurRadius: 28, spreadRadius: -6, offset: const Offset(0, 14)),
        ];

  static ShapeBorder round(double r, {BorderSide side = BorderSide.none}) => _Round(borderRadius: BorderRadius.circular(r), side: side);

  static ThemeData theme(Keep keep, {required bool dark, required bool still}) {
    final l = Look(dark: dark, accent: Accent.all[keep.accent.value.clamp(0, Accent.all.length - 1)], motion: keep.motion.value && !still, flow: keep.flow.value && keep.motion.value && !still);
    final scheme = ColorScheme.fromSeed(seedColor: l.accent.key, brightness: dark ? Brightness.dark : Brightness.light)
        .copyWith(primary: l.key, onPrimary: l.onKey, surface: l.card, onSurface: l.ink, onSurfaceVariant: l.dim, error: l.no, outline: l.line, outlineVariant: l.line);
    InputBorder edge(Color c, double w) => OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide(color: c, width: w));
    return ThemeData(
      useMaterial3: true,
      brightness: scheme.brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: l.page,
      canvasColor: l.card,
      fontFamily: 'Plex',
      splashFactory: InkSparkle.splashFactory,
      extensions: [l],
      textTheme: TextTheme(
        titleLarge: l.head, titleMedium: l.title, titleSmall: l.label, //
        bodyLarge: l.body, bodyMedium: l.body, bodySmall: l.small, labelLarge: l.label, labelMedium: l.small, labelSmall: l.small,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle: dark ? SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent) : SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent),
      ),
      dividerTheme: DividerThemeData(color: l.line, thickness: 1, space: 1),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: l.key, linearTrackColor: l.sunk),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: l.sunk,
        hintStyle: l.body.copyWith(color: l.faint),
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        border: edge(Colors.transparent, 0),
        enabledBorder: edge(Colors.transparent, 0),
        focusedBorder: edge(l.key, 1.8),
        errorStyle: l.small.copyWith(color: l.no),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: l.key, textStyle: l.label, minimumSize: const Size(44, 44), padding: const EdgeInsets.symmetric(horizontal: 14), shape: const StadiumBorder()),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? l.onKey : l.card),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? l.key : l.faint.withValues(alpha: 0.5)),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        thumbIcon: const WidgetStatePropertyAll(Icon(null)),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: l.key, inactiveTrackColor: l.sunk, thumbColor: l.key, overlayColor: l.key.withValues(alpha: 0.12), trackHeight: 8, //
        activeTickMarkColor: Colors.transparent, inactiveTickMarkColor: l.faint,
      ),
      dialogTheme: DialogThemeData(backgroundColor: l.card, surfaceTintColor: Colors.transparent, shape: round(30), titleTextStyle: l.head, contentTextStyle: l.body.copyWith(color: l.dim)),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: l.card, surfaceTintColor: Colors.transparent, shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(34)))),
      popupMenuTheme: PopupMenuThemeData(color: l.card, surfaceTintColor: Colors.transparent, shape: round(22), textStyle: l.body, elevation: 10, shadowColor: Colors.black38),
      tooltipTheme: TooltipThemeData(
        decoration: ShapeDecoration(color: dark ? const Color(0xFFEDE8FB) : const Color(0xFF2B2145), shape: round(12)),
        textStyle: l.small.copyWith(color: dark ? const Color(0xFF211A36) : Colors.white),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      ),
      textSelectionTheme: TextSelectionThemeData(cursorColor: l.key, selectionColor: l.key.withValues(alpha: 0.24), selectionHandleColor: l.key),
      pageTransitionsTheme: PageTransitionsTheme(builders: {for (final p in TargetPlatform.values) p: const _Soft()}),
    );
  }

  @override
  Look copyWith() => this;

  @override
  Look lerp(Look? other, double t) => t < 0.5 || other == null ? this : other;

  @override
  bool operator ==(Object other) => other is Look && other.dark == dark && other.accent == accent && other.motion == motion && other.flow == flow;

  @override
  int get hashCode => Object.hash(dark, accent, motion, flow);
}

/// Drawn as a path: CanvasKit moves a shader together with a superellipse, and
/// the colours would begin at another place.
///
/// A shadow is that of a plain round corner: nobody sees the difference, and
/// the device has a short way to blur it. The blur of a free path costs many
/// times as much, again in every picture while something scrolls.
class _Round extends RoundedSuperellipseBorder {
  const _Round({super.side, super.borderRadius});

  @override
  bool get preferPaintInterior => true;

  @override
  void paintInterior(Canvas canvas, Rect rect, Paint paint, {TextDirection? textDirection}) {
    if (paint.maskFilter != null) {
      canvas.drawRRect(borderRadius.resolve(textDirection).toRRect(rect), paint);
    } else if (paint.shader != null) {
      canvas.drawPath(getOuterPath(rect, textDirection: textDirection), paint);
    } else {
      super.paintInterior(canvas, rect, paint, textDirection: textDirection);
    }
  }
}

/// A new page comes in from the side it leads to, over the old one, which
/// stands still: only one page has to be drawn anew.
class _Soft extends PageTransitionsBuilder {
  const _Soft();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 300);

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation, Animation<double> secondary, Widget child) {
    if (!Look.of(context).motion) return child;
    return FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: const Interval(0, 0.5, curve: Curves.easeOut)),
      child: SlideTransition(
        position: Tween(begin: const Offset(0.09, 0), end: Offset.zero).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic)),
        textDirection: Directionality.of(context),
        child: child,
      ),
    );
  }
}
