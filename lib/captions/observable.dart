/// A tiny change-notifier without Flutter, so the caption engine stays
/// plain Dart. The app wraps it in a Flutter `Listenable` (see
/// `lib/ui/listenable.dart`).
mixin Observable {
  final List<void Function()> _listeners = [];
  bool _notifyScheduled = false;

  void addListener(void Function() l) => _listeners.add(l);

  void removeListener(void Function() l) => _listeners.remove(l);

  /// Notifies at once.
  void notify() {
    for (final l in List.of(_listeners)) {
      l();
    }
  }

  /// Notifies once at the end of this event-loop turn, however many
  /// changes happen before then (keeps the UI from rebuilding per word).
  void notifySoon() {
    if (_notifyScheduled) return;
    _notifyScheduled = true;
    Future.microtask(() {
      _notifyScheduled = false;
      notify();
    });
  }
}
