import 'dart:async';

class NoFmReceiver implements Exception {
  const NoFmReceiver(this.where);
  final String where;
}

class FmFound {
  const FmFound(this.mhz, this.quality);
  final double mhz;
  final double quality;
}

/// A browser cannot reach a receiver.
abstract final class FmReceiver {
  static Future<bool> present(String where) async => false;
  static Stream<(double, List<FmFound>)> scan(String where) => Stream.error(NoFmReceiver(where));
}
