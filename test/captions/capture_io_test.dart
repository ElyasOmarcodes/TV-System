// Real capture through libmpv: decodes a 44.1 kHz stereo WAV and checks
// that 16 kHz mono PCM comes out of the pipe. Skipped where libmpv is not
// installed (it is on the Linux CI runner: apt-get install libmpv2).
@TestOn('linux')
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tv_system/captions/capture/capture.dart';
import 'package:tv_system/captions/capture/capture_io.dart' as io;
import 'package:tv_system/captions/capture/mpv_ffi.dart';

void main() {
  String? lib;
  for (final n in ['libmpv.so', 'libmpv.so.2', 'libmpv.so.1']) {
    try {
      LibMpv.open(n);
      lib = n;
      break;
    } catch (_) {}
  }

  test('libmpv decodes a stream to 16 kHz mono blocks', () async {
    final dir = await Directory.systemTemp.createTemp('capture');
    // 3 s of a 1 kHz tone at half scale, 44.1 kHz stereo.
    const rate = 44100;
    final n = rate * 3;
    final data = ByteData(n * 4);
    for (var i = 0; i < n; i++) {
      final v = (math.sin(2 * math.pi * 1000 * i / rate) * 16384).round();
      data.setInt16(i * 4, v, Endian.little);
      data.setInt16(i * 4 + 2, v, Endian.little);
    }
    final wav = BytesBuilder()
      ..add('RIFF'.codeUnits)
      ..add(_u32(36 + n * 4))
      ..add('WAVEfmt '.codeUnits)
      ..add(_u32(16))
      ..add(_u16(1))
      ..add(_u16(2))
      ..add(_u32(rate))
      ..add(_u32(rate * 4))
      ..add(_u16(4))
      ..add(_u16(16))
      ..add('data'.codeUnits)
      ..add(_u32(n * 4))
      ..add(data.buffer.asUint8List());
    final file = File('${dir.path}/tone.wav')..writeAsBytesSync(wav.takeBytes());

    io.libmpvPathOverride = lib;
    io.captureTempDir = dir.path;
    final pcm = <int>[];
    final states = <CaptureState>[];
    final sub = captureAudio(file.path).listen((e) {
      if (e is CapturePcm) {
        expect(e.pcm.length, 1600);
        pcm.addAll(e.pcm);
      } else if (e is CaptureStatus) {
        states.add(e.state);
      }
    });
    final sw = Stopwatch()..start();
    while (pcm.length < 16000 * 2.5 && sw.elapsed < const Duration(seconds: 20)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    await sub.cancel();
    expect(states, contains(CaptureState.running));
    expect(pcm.length, greaterThanOrEqualTo(40000));
    // Skip resampler warm-up; measure level and pitch.
    final x = pcm.sublist(1600, 33600);
    final rms = math.sqrt(x.fold<double>(0, (s, v) => s + v * v) / x.length);
    expect(rms, inInclusiveRange(9000, 14000)); // 16384 / √2 ≈ 11585
    var crossings = 0;
    for (var i = 1; i < x.length; i++) {
      if ((x[i - 1] < 0) != (x[i] < 0)) crossings++;
    }
    final hz = crossings / 2 / (x.length / 16000);
    expect(hz, closeTo(1000, 20));
    await Future<void>.delayed(const Duration(milliseconds: 500));
    // The pipe is removed when the worker stops.
    expect(dir.listSync().whereType<File>().where((f) => f.path.endsWith('.pcm')), isEmpty);
    await dir.delete(recursive: true);
  }, skip: lib == null ? 'libmpv is not installed' : false, timeout: const Timeout(Duration(seconds: 40)));
}

List<int> _u32(int v) => (ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List();
List<int> _u16(int v) => (ByteData(2)..setUint16(0, v, Endian.little)).buffer.asUint8List();
