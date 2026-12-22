import 'live_socket_api.dart';

/// Live captions need the native app (Android, Windows); the web preview
/// has no audio capture.
Future<LiveSocket> connectLiveSocket(Uri uri) =>
    Future.error(UnsupportedError('WebSocket captions need the native app'));
