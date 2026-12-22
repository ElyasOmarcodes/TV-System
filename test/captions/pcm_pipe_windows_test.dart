// The Windows capture pipe: mpv opens \\.\pipe\name like a file and
// writes PCM into it; the worker reads without blocking. Here a client
// handle stands in for mpv. Runs on the Windows CI runner.
@TestOn('windows')
library;

import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tv_system/captions/capture/pcm_pipe.dart';

final _k32 = DynamicLibrary.open('kernel32.dll');
final _createFile = _k32.lookupFunction<
    IntPtr Function(Pointer<Utf16>, Uint32, Uint32, Pointer<Void>, Uint32, Uint32, IntPtr),
    int Function(Pointer<Utf16>, int, int, Pointer<Void>, int, int, int)>('CreateFileW');
final _writeFile = _k32.lookupFunction<
    Int32 Function(IntPtr, Pointer<Uint8>, Uint32, Pointer<Uint32>, Pointer<Void>),
    int Function(int, Pointer<Uint8>, int, Pointer<Uint32>, Pointer<Void>)>('WriteFile');
final _closeHandle = _k32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');

/// [disposition] 2 is CREATE_ALWAYS, what mpv's fopen(path, "wb") uses;
/// 3 is OPEN_EXISTING, what pipe clients usually use.
int openWriter(String path, {int disposition = 3}) => using((a) => _createFile(
      path.toNativeUtf16(allocator: a),
      0x40000000, // GENERIC_WRITE
      0,
      nullptr,
      disposition,
      0,
      0,
    ));

void write(int h, List<int> bytes) => using((a) {
      final buf = a<Uint8>(bytes.length);
      buf.asTypedList(bytes.length).setAll(0, bytes);
      final n = a<Uint32>();
      expect(_writeFile(h, buf, bytes.length, n, nullptr), isNot(0));
      expect(n.value, bytes.length);
    });

void main() {
  test('reads what a writer puts in, never blocks, accepts a new writer', () {
    final pipe = PcmPipe.create('', 'tvsys-test-${DateTime.now().microsecondsSinceEpoch}');
    final buf = calloc<Uint8>(65536);
    try {
      // Nothing connected yet: returns at once with nothing.
      expect(pipe.read(buf, 65536), 0);

      final w = openWriter(pipe.path, disposition: 2);
      expect(w, isNot(-1));
      expect(pipe.read(buf, 65536), 0); // connected, empty
      write(w, List.generate(3200, (i) => i % 256));
      var got = 0;
      for (var i = 0; i < 10 && got < 3200; i++) {
        got += pipe.read(Pointer<Uint8>.fromAddress(buf.address + got), 65536 - got);
      }
      expect(got, 3200);
      expect(buf[3199], 3199 % 256);
      _closeHandle(w);
      expect(pipe.read(buf, 65536), 0); // writer gone

      // mpv re-opens its output after a reconnect: the pipe takes it.
      final w2 = openWriter(pipe.path);
      expect(w2, isNot(-1));
      write(w2, [1, 2, 3, 4]);
      var n = 0;
      for (var i = 0; i < 10 && n == 0; i++) {
        n = pipe.read(buf, 65536);
      }
      expect(n, 4);
      _closeHandle(w2);
    } finally {
      calloc.free(buf);
      pipe.close();
    }
  });
}
