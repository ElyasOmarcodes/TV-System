/// Runs heavy work (packing sound, building requests) away from the thread
/// that draws. The app sets it to an isolate; tests and the web run it in
/// place.
///
/// The function given must not hold on to anything that cannot be sent to
/// another isolate: build it in a small function of its own.
abstract final class Offload {
  static Future<R> Function<R>(R Function() work) run = _here;

  static Future<R> _here<R>(R Function() work) async => work();
}
