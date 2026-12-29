import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The little this program remembers. It stays on this device.
class Keep {
  Keep(this._p) {
    for (final (key, v) in [('server', server), ('code', code), ('token', token), ('notebook', notebook)]) {
      v.value = _p.getString(key) ?? '';
      v.addListener(() => _p.setString(key, v.value));
    }
  }

  static Future<Keep> load() async => Keep(await SharedPreferences.getInstance());

  final SharedPreferences _p;

  /// The address of the class; empty as long as nobody has come in.
  final server = ValueNotifier<String>('');

  /// What this person was invited with. The owner has none, but [token].
  final code = ValueNotifier<String>('');

  /// The owner's token of Hugging Face, of the type "Read".
  final token = ValueNotifier<String>('');

  /// The owner's own notebook on Kaggle, where the training is started.
  final notebook = ValueNotifier<String>('');
}
