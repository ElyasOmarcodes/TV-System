import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../captions/observable.dart';
import 'alert.dart';
import 'alert_files.dart';

/// All warnings, newest first, saved on the device with their recordings.
class AlertStore with Observable {
  AlertStore({String? dir, this.maxAlerts = 1000}) : files = AlertFiles(dir);

  final AlertFiles files;

  /// Older ones go (not the ones the user kept).
  final int maxAlerts;

  final List<Alert> all = [];
  Timer? _saving;

  int get unseen => all.where((a) => !a.seen).length;

  Future<void> load() async {
    final s = await files.read();
    if (s == null) return;
    try {
      final old = [for (final j in jsonDecode(s) as List) Alert.fromJson(j as Map<String, dynamic>)];
      all.addAll(old.where((o) => !all.any((a) => a.id == o.id)));
      all.sort((a, b) => b.at.compareTo(a.at));
      notifySoon();
    } catch (_) {}
  }

  void add(Alert a) {
    all.insert(0, a);
    while (all.length > maxAlerts) {
      final i = all.lastIndexWhere((x) => !x.kept);
      if (i <= 0) break;
      _drop(all.removeAt(i));
    }
    changed();
  }

  /// Something in a warning changed: tell the page, and save soon.
  void changed() {
    notifySoon();
    _saving ??= Timer(const Duration(seconds: 1), save);
  }

  Future<void> save() async {
    _saving?.cancel();
    _saving = null;
    await files.write(jsonEncode([for (final a in all) a.toJson()]));
  }

  Future<bool> saveMedia(String name, Uint8List bytes) => files.save(name, bytes);

  void remove(Alert a) {
    if (all.remove(a)) _drop(a);
    changed();
  }

  void clear({bool keepKept = true}) {
    for (final a in [...all]) {
      if (keepKept && a.kept) continue;
      all.remove(a);
      _drop(a);
    }
    changed();
  }

  /// Puts back what [remove] took away. (Its recordings are deleted after
  /// a while only, see [_drop].)
  void restore(Alert a) {
    _dropping.remove(a.id)?.cancel();
    if (all.any((x) => x.id == a.id)) return;
    all.add(a);
    all.sort((x, y) => y.at.compareTo(x.at));
    changed();
  }

  void markAllSeen() {
    for (final a in all) {
      a.seen = true;
    }
    changed();
  }

  final _dropping = <String, Timer>{};

  void _drop(Alert a) {
    if (a.audio == null && a.video == null) return;
    _dropping[a.id] = Timer(const Duration(seconds: 8), () {
      _dropping.remove(a.id);
      for (final f in [a.audio, a.video]) {
        if (f != null) unawaited(files.delete(f));
      }
    });
  }
}
