// Minimal libmpv bindings for the audio capture worker.
//
// The app already ships libmpv for playback (media_kit). Capture opens a
// second, headless mpv core through these few functions, so it adds no
// size to the app.
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

final class MpvEvent extends Struct {
  @Int32()
  external int eventId;
  @Int32()
  external int error;
  @Uint64()
  external int replyUserdata;
  external Pointer<Void> data;
}

final class MpvEventEndFile extends Struct {
  @Int32()
  external int reason;
  @Int32()
  external int error;
}

final class MpvEventLogMessage extends Struct {
  external Pointer<Utf8> prefix;
  external Pointer<Utf8> level;
  external Pointer<Utf8> text;
  @Int32()
  external int logLevel;
}

abstract final class MpvEvents {
  static const none = 0;
  static const shutdown = 1;
  static const logMessage = 2;
  static const startFile = 6;
  static const endFile = 7;
  static const fileLoaded = 8;
  static const audioReconfig = 18;
  static const playbackRestart = 21;
}

abstract final class MpvEndReason {
  static const eof = 0;
  static const stop = 2;
  static const quit = 3;
  static const error = 4;
}

class LibMpv {
  LibMpv(DynamicLibrary lib)
      : create = lib.lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>('mpv_create'),
        initialize = lib.lookupFunction<Int32 Function(Pointer<Void>), int Function(Pointer<Void>)>(
            'mpv_initialize'),
        terminateDestroy = lib.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
            'mpv_terminate_destroy'),
        _setOption = lib.lookupFunction<Int32 Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>),
            int Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>)>('mpv_set_option_string'),
        _command = lib.lookupFunction<Int32 Function(Pointer<Void>, Pointer<Pointer<Utf8>>),
            int Function(Pointer<Void>, Pointer<Pointer<Utf8>>)>('mpv_command'),
        waitEvent = lib.lookupFunction<Pointer<MpvEvent> Function(Pointer<Void>, Double),
            Pointer<MpvEvent> Function(Pointer<Void>, double)>('mpv_wait_event'),
        _errorString = lib.lookupFunction<Pointer<Utf8> Function(Int32), Pointer<Utf8> Function(int)>(
            'mpv_error_string'),
        _requestLog = lib.lookupFunction<Int32 Function(Pointer<Void>, Pointer<Utf8>),
            int Function(Pointer<Void>, Pointer<Utf8>)>('mpv_request_log_messages');

  final Pointer<Void> Function() create;
  final int Function(Pointer<Void>) initialize;
  final void Function(Pointer<Void>) terminateDestroy;
  final int Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>) _setOption;
  final int Function(Pointer<Void>, Pointer<Pointer<Utf8>>) _command;
  final Pointer<MpvEvent> Function(Pointer<Void>, double) waitEvent;
  final Pointer<Utf8> Function(int) _errorString;
  final int Function(Pointer<Void>, Pointer<Utf8>) _requestLog;

  /// The library media_kit uses on this platform.
  static LibMpv open([String? path]) {
    if (path != null) return LibMpv(DynamicLibrary.open(path));
    final names = Platform.isWindows
        ? ['libmpv-2.dll', 'mpv-2.dll', 'mpv-1.dll']
        : Platform.isAndroid
            ? ['libmpv.so']
            : Platform.isMacOS
                ? ['Mpv.framework/Mpv', 'libmpv.dylib', 'libmpv.2.dylib']
                : ['libmpv.so', 'libmpv.so.2', 'libmpv.so.1'];
    Object? last;
    for (final n in names) {
      try {
        return LibMpv(DynamicLibrary.open(n));
      } catch (e) {
        last = e;
      }
    }
    throw StateError('libmpv not found: $last');
  }

  int setOption(Pointer<Void> h, String name, String value) => using((a) {
        return _setOption(h, name.toNativeUtf8(allocator: a), value.toNativeUtf8(allocator: a));
      });

  int command(Pointer<Void> h, List<String> args) => using((a) {
        final argv = a<Pointer<Utf8>>(args.length + 1);
        for (var i = 0; i < args.length; i++) {
          argv[i] = args[i].toNativeUtf8(allocator: a);
        }
        argv[args.length] = nullptr;
        return _command(h, argv);
      });

  int requestLog(Pointer<Void> h, String level) =>
      using((a) => _requestLog(h, level.toNativeUtf8(allocator: a)));

  String errorString(int code) => _errorString(code).toDartString();
}
