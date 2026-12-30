import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../core/keep.dart';

/// Judges, unseen, whether this device carries the flowing colours with ease,
/// and turns them on where it does. Whoever has chosen for themselves is not
/// overruled.
///
/// A phone with very much memory is a strong one. On every other device the
/// silk is drawn a few times where nobody sees it, and the time is taken; and
/// where it was turned on, it is watched for a while on the pages themselves.
class Strength {
  Strength(this.keep);
  final Keep keep;

  static const _device = MethodChannel('sammaa/device');

  /// What a phone sold with 14 GB and more tells of itself.
  static const much = 13 * 1024 * 1024 * 1024;

  /// Milliseconds one picture of the silk may take; it is drawn 25 times a second.
  static const quick = 5.0;

  Timer? _soon;
  TimingsCallback? _watch;
  bool _asked = false;

  /// True or false where the memory alone says it.
  static bool? byMemory(int? bytes, {bool weak = false}) => weak ? false : ((bytes ?? 0) >= much ? true : null);

  /// Whether too many pictures came too late, [budget] in milliseconds.
  static bool stumbles(List<double> took, double budget) => took.where((t) => t > budget).length > took.length * 0.12;

  static double middle(List<double> of) => ([...of]..sort())[of.length ~/ 2];

  /// When the first page stands still.
  void begin(ui.FlutterView view) {
    if (keep.flowBy.value == 'light') return _look(view);
    if (_asked || keep.flowBy.value.isNotEmpty) return;
    _asked = true;
    _soon = Timer(const Duration(seconds: 5), () => unawaited(_judge(view)));
  }

  void end() {
    _soon?.cancel();
    if (_watch case final w?) SchedulerBinding.instance.removeTimingsCallback(w);
    _watch = null;
  }

  void _say(bool on, String why) {
    if (keep.flowBy.value == 'person') return;
    keep.flowBy.value = why;
    keep.flow.value = on;
  }

  Future<void> _judge(ui.FlutterView view) async {
    try {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        final d = await _device.invokeMapMethod<String, Object?>('strength');
        final known = byMemory(d?['memory'] as int?, weak: d?['weak'] == true);
        if (known != null) return _say(known, known ? 'memory' : 'heavy');
      }
      final took = await _pace(view);
      _say(took <= quick, took <= quick ? 'light' : 'heavy');
      if (took <= quick) _look(view);
    } catch (e) {
      debugPrint('strength: $e'); // the colours rest
    }
  }

  /// What the silk costs more than a plain colour of the same size.
  static Future<double> _pace(ui.FlutterView view) async {
    final shader = (await ui.FragmentProgram.fromAsset('shaders/silk.frag')).fragmentShader();
    final w = math.min(2200, view.physicalSize.width).ceil(), h = (240 * view.devicePixelRatio).ceil();
    Future<double> one(int i, bool silk) async {
      final clock = Stopwatch()..start();
      final large = ui.PictureRecorder();
      final p = ui.Paint()..color = const ui.Color(0xFF7A3FF2);
      if (silk) {
        for (final (k, v) in [w.toDouble(), h.toDouble(), i * 0.7, for (var c = 0; c < 4; c++) ...[0.2 * c, 0.3, 0.8, 1.0]].indexed) {
          shader.setFloat(k, v);
        }
        p.shader = shader;
      }
      ui.Canvas(large).drawRect(ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), p);
      final drawn = large.endRecording(), image = await drawn.toImage(w, h);
      // To read a little of it back, all of it must have been drawn.
      final small = ui.PictureRecorder();
      ui.Canvas(small).drawImageRect(image, ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), const ui.Rect.fromLTWH(0, 0, 8, 8), ui.Paint());
      final shrunk = small.endRecording(), little = await shrunk.toImage(8, 8);
      await little.toByteData();
      clock.stop();
      for (final d in [drawn, shrunk]) {
        d.dispose();
      }
      image.dispose();
      little.dispose();
      // Between them the page has the device for itself.
      await Future<void>.delayed(const Duration(milliseconds: 40));
      return clock.elapsedMicroseconds / 1000;
    }

    final plain = <double>[], silk = <double>[];
    for (var i = 0; i < 12; i++) {
      final a = await one(i, false), b = await one(i, true);
      if (i < 3) continue; // the first ones only wake the device up
      plain.add(a);
      silk.add(b);
    }
    shader.dispose();
    return math.max(0, middle(silk) - middle(plain));
  }

  /// The pages themselves, with the colours on them.
  void _look(ui.FlutterView view) {
    if (_watch != null) return;
    final took = <double>[];
    final budget = math.max(12.0, 1000 / math.max(30, view.display.refreshRate));
    _watch = (all) {
      if (keep.flowBy.value != 'light') return end();
      took.addAll([for (final t in all) math.max(t.rasterDuration.inMicroseconds, t.buildDuration.inMicroseconds) / 1000]);
      if (took.length < 460) return;
      // Not the first ones: everything is drawn for the first time there.
      if (stumbles(took.sublist(60), budget)) _say(false, 'heavy');
      end();
    };
    SchedulerBinding.instance.addTimingsCallback(_watch!);
  }
}
