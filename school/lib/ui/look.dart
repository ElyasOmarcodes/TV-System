import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const programName = 'د سمّاع ښوونځی';

/// The colours of a classroom: the green board, chalk, exercise books with
/// blue lines and a red margin, and one marigold for what to do next.
class Look {
  const Look._({
    required this.dark,
    required this.page,
    required this.paper,
    required this.line,
    required this.ink,
    required this.dim,
    required this.rule,
    required this.margin,
    required this.yes,
    required this.no,
    required this.wait,
    required this.marker,
  });

  final bool dark;
  final Color page;
  final Color paper;
  final Color line;
  final Color ink;
  final Color dim;

  /// The lines and the margin of an exercise book.
  final Color rule;
  final Color margin;

  /// Accepted, refused, not decided yet.
  final Color yes;
  final Color no;
  final Color wait;

  /// Behind words somebody has changed.
  final Color marker;

  static const board = Color(0xFF12402F);
  static const boardLine = Color(0xFF2C5F4B);
  static const chalk = Color(0xFFF3FBF5);
  static const chalkDim = Color(0xFFB9D5C6);
  static const marigold = Color(0xFFFFC02E);
  static const marigoldDeep = Color(0xFFC98A00);
  static const onMarigold = Color(0xFF2A1C00);

  static const light = Look._(
    dark: false,
    page: Color(0xFFEEF3F0),
    paper: Color(0xFFFFFFFF),
    line: Color(0xFFC8D6CE),
    ink: Color(0xFF12241C),
    dim: Color(0xFF50645A),
    rule: Color(0xFFC3DCE9),
    margin: Color(0xFFEDA79E),
    yes: Color(0xFF167A4B),
    no: Color(0xFFBC3527),
    wait: Color(0xFF8A5B00),
    marker: Color(0xFFFFE08A),
  );

  static const night = Look._(
    dark: true,
    page: Color(0xFF0B1411),
    paper: Color(0xFF14211B),
    line: Color(0xFF2C3F36),
    ink: Color(0xFFE8F1EC),
    dim: Color(0xFFA0B5AA),
    rule: Color(0xFF243F4A),
    margin: Color(0xFF6E3630),
    yes: Color(0xFF52C48A),
    no: Color(0xFFF0897C),
    wait: Color(0xFFF0B84A),
    marker: Color(0xFF6A5010),
  );

  static Look of(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? night : light;

  /// Headings, buttons and numbers.
  static TextStyle title(double size, {Color? color, FontWeight weight = FontWeight.w700, double height = 1.55}) =>
      TextStyle(fontFamily: 'Kufi', fontSize: size, fontWeight: weight, height: height, color: color);

  /// What is read.
  static TextStyle text(double size, {Color? color, FontWeight weight = FontWeight.w500, double height = 1.65}) =>
      TextStyle(fontFamily: 'Naskh', fontSize: size, fontWeight: weight, height: height, color: color);

  ThemeData get theme {
    final b = dark ? Brightness.dark : Brightness.light;
    final scheme = ColorScheme.fromSeed(seedColor: board, brightness: b).copyWith(
      primary: dark ? marigold : board,
      onPrimary: dark ? onMarigold : chalk,
      surface: paper,
      onSurface: ink,
      onSurfaceVariant: dim,
      outline: line,
      outlineVariant: line,
      error: no,
      surfaceTint: Colors.transparent,
    );
    OutlineInputBorder border(Color c, double w) => OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: c, width: w));
    return ThemeData(
      brightness: b,
      colorScheme: scheme,
      scaffoldBackgroundColor: page,
      fontFamily: 'Naskh',
      splashFactory: InkRipple.splashFactory,
      textTheme: ThemeData(brightness: b).textTheme.apply(fontFamily: 'Naskh', bodyColor: ink, displayColor: ink).copyWith(
            titleLarge: title(20, color: ink),
            titleMedium: title(17, color: ink),
            titleSmall: title(15, color: ink),
            bodyLarge: text(18, color: ink),
            bodyMedium: text(16.5, color: ink),
            bodySmall: text(15, color: dim),
            labelLarge: title(15, color: ink),
          ),
      appBarTheme: AppBarTheme(
        backgroundColor: page,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: title(19, color: ink),
        systemOverlayStyle: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        shape: Border(bottom: BorderSide(color: line, width: 1.5)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: paper,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: line, width: 1.5)),
        titleTextStyle: title(18, color: ink),
        contentTextStyle: text(17, color: ink),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: paper,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(14))),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: dark ? const Color(0xFFE8F1EC) : ink,
        contentTextStyle: text(16, color: dark ? const Color(0xFF12241C) : chalk),
        actionTextColor: dark ? board : marigold,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: dark ? marigold : board,
          textStyle: title(14.5),
          minimumSize: const Size(56, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: paper,
        hintStyle: text(16, color: dim),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        enabledBorder: border(line, 1.5),
        border: border(line, 1.5),
        focusedBorder: border(dark ? marigold : board, 2.5),
        errorBorder: border(no, 1.5),
        focusedErrorBorder: border(no, 2.5),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: dark ? marigold : board, linearTrackColor: line),
      popupMenuTheme: PopupMenuThemeData(
        color: paper,
        textStyle: text(16.5, color: ink),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: line, width: 1.5)),
      ),
      tooltipTheme: TooltipThemeData(textStyle: text(14, color: dark ? const Color(0xFF12241C) : chalk)),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        side: BorderSide(color: dim, width: 2),
      ),
    );
  }
}
