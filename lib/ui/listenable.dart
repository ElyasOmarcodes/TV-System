import 'package:flutter/foundation.dart';

import '../captions/observable.dart';

/// Lets Flutter widgets listen to the plain-Dart caption objects.
class ObservableListenable implements Listenable {
  const ObservableListenable(this.source);

  final Observable source;

  @override
  void addListener(VoidCallback listener) => source.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => source.removeListener(listener);
}
