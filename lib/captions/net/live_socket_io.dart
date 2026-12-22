import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'live_socket_api.dart';

Future<LiveSocket> connectLiveSocket(Uri uri) async {
  final ws = await WebSocket.connect(uri.toString())
      .timeout(const Duration(seconds: 15));
  ws.pingInterval = const Duration(seconds: 20);
  return _IoLiveSocket(ws);
}

class _IoLiveSocket implements LiveSocket {
  _IoLiveSocket(this._ws);

  final WebSocket _ws;

  @override
  late final Stream<String> messages = _ws
      .map((m) => m is String ? m : utf8.decode(m as List<int>, allowMalformed: true))
      .asBroadcastStream();

  @override
  void send(String text) {
    if (_ws.readyState == WebSocket.open) _ws.add(text);
  }

  @override
  Future<void> close([int? code, String? reason]) =>
      _ws.close(code ?? WebSocketStatus.normalClosure, reason);

  @override
  int? get closeCode => _ws.closeCode;

  @override
  String? get closeReason => _ws.closeReason;
}
