import 'class_room.dart';

/// The pieces that came in together: those of one file, one recording, or one
/// helping of radio.
class Batch {
  Batch(Piece first)
      : kind = first.kind,
        title = first.kind == 'radio' ? 'د راډیو ټوټې' : first.title,
        made = first.made;

  final String kind;
  final String title;
  final DateTime? made;

  /// Still to be corrected, in the order they were spoken.
  final open = <Piece>[];

  /// Sent already.
  final done = <Piece>[];

  String get key => '$kind/$title/${made?.millisecondsSinceEpoch}';
  double get seconds => [...open, ...done].fold(0, (a, p) => a + p.seconds);

  bool takes(Piece p) =>
      p.kind == kind &&
      (kind == 'radio' || p.title == title) &&
      ((p.made ?? DateTime(0)).difference(made ?? DateTime(0)).inSeconds).abs() <= 90;

  /// The number [p] has in its file. A server that does not tell it yet: the
  /// place among those that are left.
  int? numberOf(Piece p) {
    if (p.place > 0) return p.place;
    final i = open.indexWhere((o) => o.id == p.id);
    return i < 0 ? null : i + 1;
  }

  /// All of them as they were spoken; from a server that does not tell the
  /// numbers, those that are done come first.
  List<Piece> get all {
    final all = [...done, ...open];
    return all.every((p) => p.place > 0) ? (all..sort((x, y) => x.place.compareTo(y.place))) : all;
  }

  int get of => open.followedBy(done).fold(open.length, (a, p) => p.places > a ? p.places : a);
}

/// The newest file first; in it the pieces stay in their order.
List<Batch> batches(Iterable<Piece> open, [Iterable<Piece> done = const []]) {
  final all = <Batch>[];
  Batch of(Piece p) {
    for (final b in all.reversed) {
      if (b.takes(p)) return b;
    }
    all.add(Batch(p));
    return all.last;
  }

  for (final p in open) {
    of(p).open.add(p);
  }
  for (final p in done) {
    of(p).done.add(p);
  }
  for (final b in all) {
    b.done.sort((x, y) => x.place.compareTo(y.place));
  }
  final at = {for (final (i, b) in all.indexed) b: i};
  return all
    ..sort((x, y) {
      final late = (y.made ?? DateTime(0)).compareTo(x.made ?? DateTime(0));
      return late != 0 ? late : at[x]!.compareTo(at[y]!);
    });
}
