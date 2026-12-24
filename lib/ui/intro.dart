import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/gemini_check.dart';
import '../app/scope.dart';
import '../captions/policy.dart';
import 'brand.dart';
import 'glass.dart';
import 'theme.dart';

/// The first second: the bars of a voice lie down and become writing.
/// The app is built behind it meanwhile, so nothing waits for it.
class Splash extends StatefulWidget {
  const Splash({super.key, required this.child});
  final Widget child;

  @override
  State<Splash> createState() => _SplashState();
}

class _SplashState extends State<Splash> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1750));
  bool _over = false;

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed) setState(() => _over = true);
    });
    // From the first frame that is really drawn.
    SchedulerBinding.instance.addPostFrameCallback((_) => _c.forward());
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(textDirection: TextDirection.rtl, children: [
      widget.child,
      if (!_over)
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, _) {
                final v = _c.value;
                final out = Curves.easeInCubic.transform(((v - 0.82) / 0.18).clamp(0, 1));
                final name = Curves.easeOutCubic.transform(((v - 0.5) / 0.22).clamp(0, 1));
                return Opacity(
                  opacity: 1 - out,
                  child: ColoredBox(
                    color: _night,
                    child: Center(
                      child: Transform.scale(
                        scale: 1 + out * 0.25,
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          CustomPaint(
                            size: const Size.square(150),
                            painter: LogoPainter(tile: false, t: ((v - 0.2) / 0.5).clamp(0, 1), beat: v * 3.2),
                          ),
                          Opacity(
                            opacity: name,
                            child: Transform.translate(
                              offset: Offset(0, 14 * (1 - name)),
                              child: const Text(
                                appName,
                                textDirection: TextDirection.rtl,
                                style: TextStyle(
                                    fontFamily: 'Vazirmatn',
                                    color: Colors.white,
                                    fontSize: 38,
                                    fontWeight: FontWeight.w900,
                                    height: 1.3,
                                    decoration: TextDecoration.none),
                              ),
                            ),
                          ),
                        ]),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
    ]);
  }
}

/// The start and the introduction stand on one plain colour as well.
const _night = AppColors.lapisDeep;

/// What the app does, in five moving pictures drawn by code from what it
/// really does, and the key at the end.
class Intro extends StatefulWidget {
  const Intro({super.key});

  @override
  State<Intro> createState() => _IntroState();
}

class _IntroState extends State<Intro> with SingleTickerProviderStateMixin {
  final _pages = PageController();
  late final _clock = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();
  int _page = 0;

  static const _slides = <(String, String, _Scene)>[
    ('هر غږ، سملاسي لیکنه', 'راډیو یا تلویزیون چلوئ؛ خبرې یې کلمه په کلمه، د غږ سره سم لیکل کېږي.', _Scene.voice),
    ('ټول چینلونه په یو ځای کې', 'د هېواد او بهر چینلونه، د FM څپو، سپوږمکیو او د جریان د پتو سره.', _Scene.channels),
    ('هره جمله دوه ځله کتل کېږي', 'یو قوي موډل لیکنه بېرته له غږ سره پرتله کوي او غلطې کلمې سموي.', _Scene.check),
    ('پوهېږي چې څه اوري', 'خبرې، موسیقي، د خبرونو تر شا موسیقي او ټلیفوني اړیکې یو له بله بېلوي.', _Scene.ear),
    ('تاسو اصول ټاکئ، دی څارنه کوي', 'کلمه، موضوع یا احساس وټاکئ؛ چې وویل شي، خبر مو کړي او غږ یې ثبت کړي.', _Scene.rules),
  ];

  int get _count => _slides.length + 1;

  @override
  void dispose() {
    _clock.dispose();
    _pages.dispose();
    super.dispose();
  }

  void _done() => AppScope.of(context).settings.introSeen.value = true;

  void _next() {
    buzz(context);
    if (_page + 1 >= _count) return _done();
    _pages.nextPage(duration: const Duration(milliseconds: 520), curve: Curves.easeInOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    final last = _page == _count - 1;
    return Theme(
      data: darkTheme,
      child: Scaffold(
        backgroundColor: _night,
        body: SafeArea(
          child: Column(children: [
            SizedBox(
              height: 56,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(children: [
                  const Text(appName, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 18)),
                  const Spacer(),
                  if (!last)
                    TextButton(
                      onPressed: () => _pages.animateToPage(_count - 1,
                          duration: const Duration(milliseconds: 520), curve: Curves.easeInOutCubic),
                      child: const Text('تېر شئ', style: TextStyle(color: Colors.white70)),
                    ),
                ]),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pages,
                onPageChanged: (i) => setState(() => _page = i),
                itemCount: _count,
                itemBuilder: (context, i) => i == _slides.length ? const _KeySlide() : _slide(i),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
              child: Row(children: [
                for (var i = 0; i < _count; i++)
                  AnimatedContainer(
                    duration: Motion.medium,
                    curve: Motion.enter,
                    margin: const EdgeInsetsDirectional.only(end: 6),
                    width: i == _page ? 26 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: i == _page ? AppColors.saffron : Colors.white24,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                const Spacer(),
                Pressable(
                  key: const Key('intro-next'),
                  label: last ? 'پیل' : 'بل',
                  onTap: _next,
                  child: AnimatedContainer(
                    duration: Motion.medium,
                    curve: Motion.enter,
                    height: 58,
                    width: last ? 132 : 58,
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(29)),
                    alignment: Alignment.center,
                    child: last
                        ? const Text('پیل یې کړئ',
                            maxLines: 1, style: TextStyle(color: AppColors.lapisDeep, fontWeight: FontWeight.w800, fontSize: 15))
                        : const Icon(Icons.arrow_forward_rounded, color: AppColors.lapisDeep),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _slide(int i) {
    final (title, text, scene) = _slides[i];
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth > box.maxHeight * 1.2;
      final picture = AnimatedBuilder(
        animation: _pages,
        builder: (context, child) {
          final at = _pages.hasClients && _pages.position.haveDimensions ? (_pages.page ?? 0) - i : (_page - i).toDouble();
          // The picture lags behind the page: depth.
          return Transform.translate(
            offset: Offset(at * -70, 0),
            child: Opacity(opacity: (1 - at.abs() * 1.1).clamp(0, 1), child: child),
          );
        },
        child: RepaintBoundary(
          child: CustomPaint(size: Size.infinite, painter: _ScenePainter(scene, _clock, on: i == _page)),
        ),
      );
      final words = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(color: Colors.white, fontSize: wide ? 38 : 28, fontWeight: FontWeight.w900, height: 1.4)),
          const SizedBox(height: 10),
          Text(text, style: TextStyle(color: Colors.white70, fontSize: wide ? 19 : 16, height: 1.8)),
        ],
      );
      if (wide) {
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: Row(children: [
              Expanded(flex: 4, child: Padding(padding: const EdgeInsets.all(28), child: words)),
              Expanded(flex: 5, child: picture),
            ]),
          ),
        );
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(flex: 5, child: picture),
        Expanded(flex: 3, child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(28, 4, 28, 12), child: words)),
      ]);
    });
  }
}

enum _Scene { voice, channels, check, ear, rules }

class _ScenePainter extends CustomPainter {
  _ScenePainter(this.scene, this.clock, {required this.on}) : super(repaint: on ? clock : null);

  final _Scene scene;
  final Animation<double> clock;
  final bool on;

  static final _texts = <(String, double, Color, FontWeight), TextPainter>{};

  double _width(String s, double size, Color color, FontWeight weight) => (TextPainter(
        text: TextSpan(text: s, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: size, color: color, fontWeight: weight)),
        textDirection: TextDirection.rtl,
      )..layout())
          .width;

  /// Draws [s] with its right edge (or its middle) at [at]; returns its width.
  double _text(Canvas c, String s, Offset at, double size, Color color,
      {FontWeight weight = FontWeight.w700, bool center = false}) {
    final p = _texts.putIfAbsent(
      (s, size.roundToDouble(), color, weight),
      () => TextPainter(
        text: TextSpan(
            text: s, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: size.roundToDouble(), color: color, fontWeight: weight)),
        textDirection: TextDirection.rtl,
      )..layout(),
    );
    p.paint(c, Offset(at.dx - (center ? p.width / 2 : p.width), at.dy - p.height / 2));
    return p.width;
  }

  void _icon(Canvas c, IconData icon, Offset at, double size, Color color) {
    final p = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(fontFamily: icon.fontFamily, package: icon.fontPackage, fontSize: size, color: color),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    p.paint(c, at - Offset(p.width / 2, p.height / 2));
  }

  static double _ease(double v, double from, double to) =>
      Curves.easeInOutCubic.transform(((v - from) / (to - from)).clamp(0.0, 1.0));

  static double _voiceAt(double x) =>
      (math.sin(x * 1.7).abs() * 0.5 + math.sin(x * 3.9 + 1).abs() * 0.35 + math.sin(x * 0.6).abs() * 0.3).clamp(0.08, 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    if (_texts.length > 160) _texts.clear();
    // Everything is drawn on a field of 360 × 360, scaled to fit.
    final k = math.min(size.width, size.height) / 360;
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(k)
      ..translate(-180, -180);
    final t = clock.value;
    switch (scene) {
      case _Scene.voice:
        _voice(canvas, t);
      case _Scene.channels:
        _channels(canvas, t);
      case _Scene.check:
        _check(canvas, t);
      case _Scene.ear:
        _ear(canvas, t);
      case _Scene.rules:
        _rules(canvas, t);
    }
    canvas.restore();
  }

  // A mast sends; the voice runs along; words light up as it passes.
  void _voice(Canvas c, double t) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 5
      ..color = Colors.white;
    const top = Offset(180, 70);
    for (var i = 0; i < 4; i++) {
      final v = (t * 3 + i / 4) % 1;
      final r = 14 + v * 92;
      final arc = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..color = AppColors.saffron.withValues(alpha: (1 - v) * 0.9);
      c
        ..drawArc(Rect.fromCircle(center: top, radius: r), -0.55, 1.1, false, arc)
        ..drawArc(Rect.fromCircle(center: top, radius: r), math.pi - 0.55, 1.1, false, arc);
    }
    c
      ..drawLine(top, const Offset(150, 165), p)
      ..drawLine(top, const Offset(210, 165), p)
      ..drawLine(const Offset(166, 115), const Offset(194, 115), p)
      ..drawLine(const Offset(158, 140), const Offset(202, 140), p)
      ..drawCircle(top, 8, Paint()..color = AppColors.saffron);

    // The voice, right to left.
    final bar = Paint()..strokeCap = StrokeCap.round;
    final head = (t * 1.12).clamp(0.0, 1.0);
    for (var i = 0; i < 42; i++) {
      final x = 340 - i * 7.8;
      final said = i / 42 < head;
      final near = (1 - ((i / 42 - head).abs() * 9)).clamp(0.0, 1.0);
      final h = 8 + 34 * _voiceAt(i * 0.63) * (0.7 + 0.3 * math.sin(t * 40 + i)) * (0.55 + 0.45 * near);
      bar
        ..strokeWidth = 4
        ..color = said ? Color.lerp(Colors.white, AppColors.saffron, near)! : Colors.white24;
      c.drawLine(Offset(x, 212 - h / 2), Offset(x, 212 + h / 2), bar);
    }

    const words = ['سلام', 'درنو', 'اورېدونکو،', 'د', 'کابل', 'هوا', 'نن', 'لمرینه', 'ده.'];
    var x = 338.0;
    var y = 272.0;
    for (var i = 0; i < words.length; i++) {
      if (i == 5) {
        x = 338;
        y = 316;
      }
      final v = ((head * words.length) - i).clamp(0.0, 1.0);
      final color = v <= 0 ? Colors.white30 : (v < 1 ? AppColors.saffron : Colors.white);
      final w = _text(c, words[i], Offset(x, y - 5 * math.sin(math.pi * v)), 29, color, weight: FontWeight.w800);
      x -= w + 9;
    }
  }

  // Stations circle around the app and send to it.
  void _channels(Canvas c, double t) {
    const mid = Offset(180, 180);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = Colors.white24;
    const orbits = [(84.0, 4, 1.0), (140.0, 6, -1.0)];
    for (final (r, _, _) in orbits) {
      c.drawCircle(mid, r, ring);
    }
    const icons = [
      Icons.live_tv_rounded, Icons.radio_rounded, Icons.satellite_alt_rounded, Icons.podcasts_rounded, //
      Icons.settings_input_antenna_rounded, Icons.live_tv_rounded, Icons.radio_rounded, Icons.newspaper_rounded, //
      Icons.live_tv_rounded, Icons.music_note_rounded,
    ];
    const names = ['', '', '', '', '105.2 FM', 'HD', '98.1 FM', '52.5°E', 'HD', '89.3 FM'];
    const colors = [AppColors.saffron, Color(0xFF37C5C0), Color(0xFF8FA5FF), Color(0xFFFF8A8A)];
    var n = 0;
    for (final (r, count, dir) in orbits) {
      for (var i = 0; i < count; i++, n++) {
        final a = 2 * math.pi * (i / count + dir * t / (r > 100 ? 3 : 2) * 0.999);
        final at = mid + Offset(math.cos(a), math.sin(a)) * r;
        final v = (t * 4 + n * 0.37) % 1;
        c.drawCircle(Offset.lerp(at, mid, v)!, 3.5 * (1 - v * 0.5), Paint()..color = colors[n % 4].withValues(alpha: 1 - v * 0.7));
        final box = RRect.fromRectAndRadius(Rect.fromCenter(center: at, width: 48, height: 48), const Radius.circular(15));
        c.drawRRect(box, Paint()..color = colors[n % 4]);
        _icon(c, icons[n], at - Offset(0, names[n].isEmpty ? 0 : 5), names[n].isEmpty ? 26 : 21, AppColors.lapisDeep);
        if (names[n].isNotEmpty) {
          _text(c, names[n], at + const Offset(0, 14), 8, AppColors.lapisDeep, center: true, weight: FontWeight.w800);
        }
      }
    }
    final pulse = 1 + 0.04 * math.sin(t * 8 * math.pi);
    c
      ..save()
      ..translate(mid.dx - 42 * pulse, mid.dy - 42 * pulse);
    LogoPainter(beat: t * 6).paint(c, Size.square(84 * pulse));
    c.restore();
  }

  // A line is written with a wrong word; a beam compares it with the
  // sound; the word is set right.
  void _check(Canvas c, double t) {
    final card = RRect.fromRectAndRadius(const Rect.fromLTWH(20, 62, 320, 236), const Radius.circular(28));
    c.drawRRect(card, Paint()..color = Colors.white.withValues(alpha: 0.08));
    final bar = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 4;
    final beam = _ease(t, 0.28, 0.72);
    final bx = lerpDouble(332, 28, beam)!;
    final scanning = t > 0.28 && t < 0.72;
    for (var i = 0; i < 34; i++) {
      final x = 318 - i * 8.4;
      final h = 6 + 40 * _voiceAt(i * 0.8 + 3);
      bar.color = beam > 0 && x > bx ? AppColors.turquoise : Colors.white38;
      c.drawLine(Offset(x, 118 - h / 2), Offset(x, 118 + h / 2), bar);
    }
    const line = [('د', 'د'), ('هرات', 'هرات'), ('په', 'په'), ('ولایط', 'ولایت'), ('کې', 'کې')];
    const line2 = [('نوی', 'نوی'), ('شوونځی', 'ښوونځی'), ('پرانیستل', 'پرانیستل'), ('شو', 'شو')];
    var y = 194.0;
    var first = true;
    for (final l in [line, line2]) {
      var x = 318.0;
      for (final (wrong, right) in l) {
        final bad = wrong != right;
        final done = bad && beam > 0 && x - 40 > bx;
        final now = done ? _ease(t, 0.0, 1) : 0.0;
        final color = !bad ? Colors.white : (done ? const Color(0xFF4FE0D8) : const Color(0xFFFF9A9A));
        final w = _text(c, done ? right : wrong, Offset(x, y), 27, color, weight: FontWeight.w800);
        if (bad && !done) {
          final wave = Path()..moveTo(x, y + 21);
          for (var d = 0.0; d <= w; d += 4) {
            wave.lineTo(x - d, y + 21 + ((d ~/ 4).isEven ? 0 : 3));
          }
          c.drawPath(
              wave,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 2
                ..color = const Color(0xFFFF9A9A));
        } else if (done && now > 0) {
          _icon(c, Icons.check_circle_rounded, Offset(x + 1, y - 21), 15, const Color(0xFF4FE0D8));
        }
        x -= w + 9;
      }
      if (first) y = 250;
      first = false;
    }
    if (scanning) {
      c.drawRect(
        Rect.fromLTWH(bx, 70, 46, 220),
        Paint()
          ..shader = LinearGradient(colors: [AppColors.turquoise.withValues(alpha: 0.55), Colors.transparent])
              .createShader(Rect.fromLTWH(bx, 70, 46, 220)),
      );
      c.drawLine(
          Offset(bx, 66),
          Offset(bx, 294),
          Paint()
            ..color = const Color(0xFF4FE0D8)
            ..strokeWidth = 3
            ..strokeCap = StrokeCap.round);
    }
    final stamp = Curves.elasticOut.transform(((t - 0.74) / 0.2).clamp(0.0, 1.0));
    if (stamp > 0 && t < 0.97) {
      c.drawCircle(const Offset(58, 72), 27 * stamp, Paint()..color = AppColors.turquoise);
      _icon(c, Icons.check_rounded, const Offset(58, 72), 34 * stamp, Colors.white);
    }
  }

  // Sound runs under a lens that names what it hears.
  void _ear(Canvas c, double t) {
    const kinds = [
      ('خبرې', Icons.record_voice_over_rounded, Color(0xFF8FA5FF)),
      ('موسیقي', Icons.music_note_rounded, Color(0xFFD59BFF)),
      ('خبرې + موسیقي', Icons.queue_music_rounded, AppColors.saffron),
      ('ټلیفوني اړیکه', Icons.phone_in_talk_rounded, Color(0xFF4FE0D8)),
    ];
    final pos = t * 4;
    int kindAt(double x) => ((pos + (180 - x) / 180 + 4.5) % 4).floor();
    final bar = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 4.5;
    for (var i = -1; i < 52; i++) {
      final x = 360 - i * 7.4;
      final u = pos * 24.3 + i;
      final kind = kindAt(x);
      final speech = 60 * _voiceAt(u.floor() * 0.9) * (math.sin(u.floor() * 0.33) > -0.55 ? 1 : 0.1);
      final h = 8 +
          switch (kind) {
            0 => speech,
            1 => 44 + 16 * math.sin(u * 0.5),
            2 => math.max(speech, 26 + 8 * math.sin(u * 0.5)),
            _ => 28.0 * (_voiceAt(u.floor() * 1.3) > 0.45 ? 1 : 0.25),
          };
      final inside = (x - 180).abs() < 70;
      bar.color = kinds[kind].$3.withValues(alpha: inside ? 1 : 0.35);
      c.drawLine(Offset(x, 190 - h / 2), Offset(x, 190 + h / 2), bar);
    }
    final (name, icon, color) = kinds[kindAt(180)];
    final into = (pos + 0.5) % 1;
    final pop = Curves.easeOutBack.transform((math.min(into, 1 - into) * 7).clamp(0.0, 1.0));
    c
      ..drawCircle(const Offset(180, 190), 76, Paint()..color = Colors.white.withValues(alpha: 0.07))
      ..drawCircle(
          const Offset(180, 190),
          76,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 7
            ..color = Colors.white)
      ..drawLine(
          const Offset(126, 246),
          const Offset(86, 288),
          Paint()
            ..strokeWidth = 14
            ..strokeCap = StrokeCap.round
            ..color = Colors.white)
      ..save()
      ..translate(180, 72)
      ..scale(pop);
    final width = 82 + _width(name, 18, AppColors.lapisDeep, FontWeight.w800);
    c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: width, height: 46), const Radius.circular(23)),
        Paint()..color = color);
    _icon(c, icon, Offset(width / 2 - 25, 0), 24, AppColors.lapisDeep);
    _text(c, name, Offset(width / 2 - 44, 0), 18, AppColors.lapisDeep, weight: FontWeight.w800);
    c.restore();
  }

  // Lines run by; one has the word of a rule: it is caught, and becomes a
  // warning with its sound.
  void _rules(Canvas c, double t) {
    c
      ..save()
      ..clipRect(const Rect.fromLTWH(0, 20, 360, 190));
    const lines = ['د پوهنې وزارت نوې پروګرامونه', 'په بدخشان کې زلزله وشوه', 'د سبا هوا به ورېځنه وي', 'د کرکټ لوبډله بریالۍ شوه'];
    final hit = _ease(t, 0.34, 0.44);
    final gone = _ease(t, 0.92, 1);
    for (var i = 0; i < 8; i++) {
      final y = 262 + i * 46.0 - t * 4 * 46;
      final s = lines[i % 4];
      final me = i == 1 || i == 5;
      if (me && i == 1) {
        final w = 24.0 + s.length * 11;
        c.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(344 - w * hit, y - 20, w * hit, 40), const Radius.circular(13)),
          Paint()..color = AppColors.saffron.withValues(alpha: 0.95),
        );
      }
      _text(c, s, Offset(334, y), 21, me && i == 1 && hit > 0.5 ? AppColors.lapisDeep : Colors.white.withValues(alpha: 0.62));
    }
    c.restore();
    final up = Curves.easeOutBack.transform(((t - 0.42) / 0.14).clamp(0.0, 1.0)) * (1 - gone);
    if (up <= 0) return;
    final top = lerpDouble(380, 218, up)!;
    final card = Rect.fromLTWH(22, top, 316, 116);
    c.drawRRect(RRect.fromRectAndRadius(card, const Radius.circular(26)), Paint()..color = Colors.white);
    final ringing = math.sin(t * 90) * 0.22 * (1 - _ease(t, 0.6, 0.8));
    c
      ..drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(272, top + 16, 50, 50), const Radius.circular(17)), Paint()..color = AppColors.live)
      ..save()
      ..translate(297, top + 41)
      ..rotate(ringing);
    _icon(c, Icons.notifications_active_rounded, Offset.zero, 29, Colors.white);
    c.restore();
    _text(c, 'خبرداری: زلزله', Offset(260, top + 30), 19, AppColors.ink, weight: FontWeight.w900);
    _text(c, 'ملي راډیو · غږ ثبت شو', Offset(260, top + 54), 13, AppColors.muted, weight: FontWeight.w600);
    final got = _ease(t, 0.56, 0.86);
    final bar = Paint()
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 38; i++) {
      final h = 4 + 20 * _voiceAt(i * 0.77);
      bar.color = i / 38 < got ? AppColors.lapis : AppColors.border;
      c.drawLine(Offset(320 - i * 7.6, top + 90 - h / 2), Offset(320 - i * 7.6, top + 90 + h / 2), bar);
    }
  }

  @override
  bool shouldRepaint(_ScenePainter old) => old.on != on || old.scene != scene;
}

/// The last page: the free key live text needs (or our own model).
class _KeySlide extends StatefulWidget {
  const _KeySlide();

  @override
  State<_KeySlide> createState() => _KeySlideState();
}

class _KeySlideState extends State<_KeySlide> {
  late final _app = AppScope.of(context);
  late final _c = TextEditingController(text: _app.settings.apiKey.value);
  bool _busy = false;
  KeyCheck? _result;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _test() async {
    final k = _c.text.trim();
    _app.settings.apiKey.value = k;
    setState(() => _busy = true);
    final r = await checkGeminiKey(k, const ['gemini-transcribe-live-1']);
    if (mounted) {
      setState(() {
        _busy = false;
        _result = r;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    const small = TextStyle(color: Colors.white70, fontSize: 15, height: 1.8);
    final r = _result;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Align(alignment: AlignmentDirectional.centerStart, child: AppLogo(size: 84)),
            const SizedBox(height: 22),
            const Text('یوازې یوه کیلي پاتې ده',
                style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900, height: 1.4)),
            const SizedBox(height: 8),
            const Text(
              'چینلونه بې کیلي هم چلېږي. د ژوندي متن لپاره د Google Gemini وړیا API کیلي پکار ده؛ '
              'دوه دقیقې وخت نیسي او یوازې په همدې وسیله کې ساتل کېږي.',
              style: small,
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _c,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              textDirection: TextDirection.ltr,
              onChanged: (v) => _app.settings.apiKey.value = v.trim(),
              decoration: const InputDecoration(hintText: 'AIza…', prefixIcon: Icon(Icons.vpn_key_rounded)),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 10, runSpacing: 10, children: [
              FilledButton.icon(
                onPressed: _busy ? null : _test,
                icon: _busy
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.check_rounded),
                label: const Text('وازمویئ'),
              ),
              TextButton.icon(
                onPressed: () => launchUrl(Uri.parse('https://aistudio.google.com/apikey'), mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.open_in_new_rounded),
                label: const Text('وړیا کیلي واخلئ'),
              ),
              TextButton.icon(
                onPressed: () {
                  _app.settings.writer.value = CaptionWriter.sammaa;
                  _app.settings.introSeen.value = true;
                  _app.tab.value = Tabs.settings;
                },
                icon: const Icon(Icons.graphic_eq_rounded),
                label: const Text('یا زموږ خپل موډل، سمّاع، ونښلوئ'),
              ),
            ]),
            if (r != null) ...[
              const SizedBox(height: 12),
              Text(r.ok ? '✓ کیلي سمه ده' : r.message,
                  style: TextStyle(color: r.ok ? const Color(0xFF4FE0D8) : const Color(0xFFFF9A9A), height: 1.6)),
            ],
          ]),
        ),
      ),
    );
  }
}
