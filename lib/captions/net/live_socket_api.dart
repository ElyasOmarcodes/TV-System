/// A text WebSocket, small enough to fake in tests.
abstract class LiveSocket {
  /// Server messages as text (binary frames are decoded as UTF-8).
  Stream<String> get messages;

  void send(String text);

  Future<void> close([int? code, String? reason]);

  /// Set once [messages] is done.
  int? get closeCode;
  String? get closeReason;
}

typedef LiveConnector = Future<LiveSocket> Function(Uri uri);
