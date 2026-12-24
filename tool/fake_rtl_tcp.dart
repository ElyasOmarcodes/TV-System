// A stand-in for an RTL-SDR stick: speaks the rtl_tcp protocol and has a few
// FM stations in the air. For tests, and to try the app without a stick:
//
//   dart run tool/fake_rtl_tcp.dart [port] [sound.raw (48 kHz mono s16)]
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

class FakeStick {
  FakeStick(this.stations);

  /// Wave in Hz → sound, -1…1, by the second.
  final Map<int, double Function(double t)> stations;
  late ServerSocket _server;
  int get port => _server.port;
  final _rnd = math.Random(1);
  bool _closed = false;

  Future<void> start([int port = 0]) async {
    _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
    _server.listen(_serve);
  }

  Future<void> stop() async {
    _closed = true;
    await _server.close();
  }

  Future<void> _serve(Socket s) async {
    var rate = 0, hz = 0, gone = false;
    s.done.catchError((_) {}).whenComplete(() => gone = true);
    final cmd = <int>[];
    s.listen((d) {
      cmd.addAll(d);
      while (cmd.length >= 5) {
        final v = cmd[1] << 24 | cmd[2] << 16 | cmd[3] << 8 | cmd[4];
        if (cmd[0] == 1) hz = v;
        if (cmd[0] == 2) rate = v;
        cmd.removeRange(0, 5);
      }
    }, onDone: () => gone = true, onError: (_) => gone = true);
    s.add([0x52, 0x54, 0x4C, 0x30, 0, 0, 0, 5, 0, 0, 0, 29]);
    final phases = {for (final f in stations.keys) f: 0.0};
    var n = 0;
    final begin = DateTime.now();
    while (!gone && !_closed) {
      await Future<void>.delayed(const Duration(milliseconds: 8));
      if (rate == 0 || hz == 0) continue;
      final due = DateTime.now().difference(begin).inMicroseconds * rate ~/ 1000000;
      final count = math.min(due - n, rate ~/ 10);
      if (count <= 0) continue;
      final out = Uint8List(count * 2);
      final here = [for (final e in stations.entries) if ((e.key - hz).abs() < rate / 2) e];
      for (var i = 0; i < count; i++) {
        var x = (_rnd.nextDouble() - _rnd.nextDouble()) * 6, y = (_rnd.nextDouble() - _rnd.nextDouble()) * 6;
        for (final e in here) {
          final p = phases[e.key]! + 2 * math.pi * (e.key - hz + 60000 * e.value((n + i) / rate)) / rate;
          phases[e.key] = p % (2 * math.pi);
          x += 60 * math.cos(p);
          y += 60 * math.sin(p);
        }
        out[2 * i] = (x + 127.4).round().clamp(0, 255);
        out[2 * i + 1] = (y + 127.4).round().clamp(0, 255);
      }
      n = due;
      try {
        s.add(out);
        await s.flush();
      } catch (_) {
        break;
      }
    }
    s.destroy();
  }
}

Future<void> main(List<String> args) async {
  double tone(double t) => 0.5 * math.sin(2 * math.pi * 1000 * t);
  var sound = tone;
  if (args.length > 1) {
    final pcm = Int16List.sublistView(File(args[1]).readAsBytesSync());
    sound = (t) => pcm[(t * 48000).floor() % pcm.length] / 32768;
  }
  final f = FakeStick({105700000: sound, 94000000: tone, 98100000: tone});
  await f.start(args.isEmpty ? 1234 : int.parse(args[0]));
  print('a stick on 127.0.0.1:${f.port} with ${f.stations.keys.map((h) => h / 1e6).join(', ')} MHz');
}
