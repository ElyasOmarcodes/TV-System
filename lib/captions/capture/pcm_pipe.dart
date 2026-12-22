// A pipe that mpv writes decoded PCM into (`ao=pcm`, `ao-pcm-file=`) and
// the capture worker reads without blocking, so the worker can also
// watch mpv's events and stop at once.
//
// - Android, Linux, macOS: a FIFO (mkfifo) opened O_RDONLY|O_NONBLOCK.
// - Windows: a named pipe \\.\pipe\... in PIPE_NOWAIT mode; mpv opens it
//   like a file. A new client (mpv re-opening its audio output) is
//   accepted after the previous one disconnects.
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

abstract class PcmPipe {
  /// The path to give mpv as `ao-pcm-file`.
  String get path;

  /// Copies up to [max] waiting bytes into [buf]; 0 when none waits.
  int read(Pointer<Uint8> buf, int max);

  void close();

  static PcmPipe create(String dir, String name) =>
      Platform.isWindows ? WindowsPipe(name) : PosixFifo('$dir/$name.pcm');
}

class PosixFifo implements PcmPipe {
  PosixFifo(this.path) {
    final f = File(path);
    if (f.existsSync()) f.deleteSync();
    final rc = using((a) => _mkfifo(path.toNativeUtf8(allocator: a), 384 /* 0600 */));
    if (rc != 0) throw StateError('mkfifo failed for $path');
    _fd = using((a) => _open(path.toNativeUtf8(allocator: a), _oNonblock));
    if (_fd < 0) throw StateError('open fifo failed for $path');
  }

  static final _libc = DynamicLibrary.process();
  static final _mkfifo = _libc.lookupFunction<Int32 Function(Pointer<Utf8>, Uint32),
      int Function(Pointer<Utf8>, int)>('mkfifo');
  static final _open = _libc.lookupFunction<Int32 Function(Pointer<Utf8>, Int32),
      int Function(Pointer<Utf8>, int)>('open');
  static final _read = _libc.lookupFunction<IntPtr Function(Int32, Pointer<Uint8>, IntPtr),
      int Function(int, Pointer<Uint8>, int)>('read', isLeaf: true);
  static final _close = _libc.lookupFunction<Int32 Function(Int32), int Function(int)>('close');

  // O_RDONLY (0) | O_NONBLOCK; 0x800 on Linux and Android, 0x4 on macOS.
  static final int _oNonblock = Platform.isMacOS ? 0x4 : 0x800;

  @override
  final String path;
  late final int _fd;

  @override
  int read(Pointer<Uint8> buf, int max) {
    final n = _read(_fd, buf, max);
    return n > 0 ? n : 0; // -1: nothing yet (EAGAIN); 0: no writer
  }

  @override
  void close() {
    _close(_fd);
    try {
      File(path).deleteSync();
    } catch (_) {}
  }
}

class WindowsPipe implements PcmPipe {
  WindowsPipe(String name) : path = r'\\.\pipe\' + name {
    _h = using((a) => _create(
          path.toNativeUtf16(allocator: a),
          0x00000001, // PIPE_ACCESS_INBOUND
          0x00000001, // PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_NOWAIT
          1, // one instance: one mpv writer
          0,
          1 << 20, // 1 MiB in-buffer (~30 s of 16 kHz audio)
          0,
          nullptr,
        ));
    if (_h == -1 || _h == 0) throw StateError('CreateNamedPipe failed for $path');
  }

  static final _k32 = DynamicLibrary.open('kernel32.dll');
  static final _create = _k32.lookupFunction<
      IntPtr Function(Pointer<Utf16>, Uint32, Uint32, Uint32, Uint32, Uint32, Uint32, Pointer<Void>),
      int Function(Pointer<Utf16>, int, int, int, int, int, int, Pointer<Void>)>('CreateNamedPipeW');
  static final _connect = _k32.lookupFunction<Int32 Function(IntPtr, Pointer<Void>),
      int Function(int, Pointer<Void>)>('ConnectNamedPipe');
  static final _disconnect =
      _k32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('DisconnectNamedPipe');
  static final _peek = _k32.lookupFunction<
      Int32 Function(IntPtr, Pointer<Void>, Uint32, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint32>),
      int Function(int, Pointer<Void>, int, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint32>)>('PeekNamedPipe');
  static final _readFile = _k32.lookupFunction<
      Int32 Function(IntPtr, Pointer<Uint8>, Uint32, Pointer<Uint32>, Pointer<Void>),
      int Function(int, Pointer<Uint8>, int, Pointer<Uint32>, Pointer<Void>)>('ReadFile');
  static final _closeHandle =
      _k32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');

  @override
  final String path;
  late final int _h;
  bool _connected = false;
  final Pointer<Uint32> _avail = calloc<Uint32>();
  final Pointer<Uint32> _got = calloc<Uint32>();

  @override
  int read(Pointer<Uint8> buf, int max) {
    // In PIPE_NOWAIT mode this only (re)starts listening; it never waits.
    _connect(_h, nullptr);
    final ok = _peek(_h, nullptr, 0, nullptr, _avail, nullptr) != 0;
    if (!ok) {
      if (_connected) {
        // The writer left. Listen again at once, so a writer that re-opens
        // the pipe (mpv after an audio reinit) finds it ready.
        _disconnect(_h);
        _connect(_h, nullptr);
        _connected = false;
      }
      return 0;
    }
    _connected = true;
    final avail = _avail.value;
    if (avail == 0) return 0;
    final want = avail < max ? avail : max;
    if (_readFile(_h, buf, want, _got, nullptr) == 0) return 0;
    return _got.value;
  }

  @override
  void close() {
    _closeHandle(_h);
    calloc.free(_avail);
    calloc.free(_got);
  }
}
