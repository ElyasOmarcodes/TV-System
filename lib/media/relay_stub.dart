import 'relay_api.dart';

/// No relay (web): streams are opened directly.
StreamRelay createRelay() => _NoRelay();

class _NoRelay implements StreamRelay {
  @override
  bool get supported => false;

  @override
  Future<RelayLink?> open(String url,
          {required RelayRole role, int maxBitrate = 0, bool soundOnly = false, double? Function()? from}) async =>
      null;

  @override
  void warm(String url, {int maxBitrate = 0, bool soundOnly = false}) {}

  @override
  Future<void> close() async {}
}
