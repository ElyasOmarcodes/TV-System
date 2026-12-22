import 'types.dart';

/// The web preview keeps captions in memory only.
class TranscriptWriter {
  TranscriptWriter(String? dir, String channelId, String channelName);

  String? get path => null;

  void add(CaptionLine line) {}

  Future<void> close() async {}
}
