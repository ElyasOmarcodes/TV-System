// Draws every launcher icon from the app's own mark:
//   flutter test tool/brand/make_icons_test.dart
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tv_system/ui/brand.dart';

Future<Uint8List> _png(int px, void Function(Canvas c, double s) draw) async {
  final r = ui.PictureRecorder();
  draw(Canvas(r), px.toDouble());
  final image = await r.endRecording().toImage(px, px);
  return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

const _back = LinearGradient(
  begin: Alignment.topRight,
  end: Alignment.bottomLeft,
  colors: [Color(0xFF3F61F2), Color(0xFF2340C9), Color(0xFF131F6B)],
  stops: [0, 0.45, 1],
);

void _full(Canvas c, double s) => c.drawRect(Offset.zero & Size(s, s), Paint()..shader = _back.createShader(Offset.zero & Size(s, s)));

void _mark(Canvas c, double s, double share, {Color color = Colors.white, Color? dot}) {
  final m = s * share;
  c.save();
  c.translate((s - m) / 2, (s - m) / 2);
  LogoPainter(tile: false, color: color, dot: dot ?? const LogoPainter().dot).paint(c, Size(m, m));
  c.restore();
}

void main() {
  test('icons', () async {
    Future<void> save(String path, int px, void Function(Canvas, double) draw) async {
      final f = File(path);
      await f.create(recursive: true);
      await f.writeAsBytes(await _png(px, draw));
    }

    void tile(Canvas c, double s) => const LogoPainter().paint(c, Size(s, s));
    const res = 'android/app/src/main/res';
    for (final (name, k) in const [('mdpi', 1.0), ('hdpi', 1.5), ('xhdpi', 2.0), ('xxhdpi', 3.0), ('xxxhdpi', 4.0)]) {
      await save('$res/mipmap-$name/ic_launcher.png', (48 * k).round(), tile);
      // Launchers show the middle 72 of 108 dp and may cut it to a circle.
      await save('$res/mipmap-$name/ic_launcher_foreground.png', (108 * k).round(), (c, s) => _mark(c, s, 0.62));
      await save('$res/mipmap-$name/ic_launcher_mono.png', (108 * k).round(), (c, s) => _mark(c, s, 0.62, dot: Colors.white));
    }
    await save('web/favicon.png', 48, tile);
    for (final px in [192, 512]) {
      await save('web/icons/Icon-$px.png', px, tile);
      await save('web/icons/Icon-maskable-$px.png', px, (c, s) {
        _full(c, s);
        _mark(c, s, 0.8);
      });
    }
    await save('tool/brand/logo.png', 512, tile);

    // Windows .ico: a header, then PNG pictures.
    const sizes = [16, 24, 32, 48, 64, 128, 256];
    final pics = [for (final s in sizes) await _png(s, tile)];
    final head = ByteData(6 + 16 * sizes.length)
      ..setUint16(2, 1, Endian.little)
      ..setUint16(4, sizes.length, Endian.little);
    var at = head.lengthInBytes;
    for (var i = 0; i < sizes.length; i++) {
      final o = 6 + 16 * i;
      head
        ..setUint8(o, sizes[i] % 256)
        ..setUint8(o + 1, sizes[i] % 256)
        ..setUint16(o + 4, 1, Endian.little)
        ..setUint16(o + 6, 32, Endian.little)
        ..setUint32(o + 8, pics[i].length, Endian.little)
        ..setUint32(o + 12, at, Endian.little);
      at += pics[i].length;
    }
    await File('tool/brand/app_icon.ico').writeAsBytes([...head.buffer.asUint8List(), for (final p in pics) ...p]);
  });
}
