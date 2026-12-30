import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The little this program remembers. It stays on this device.
class Keep {
  Keep(this._p) {
    for (final (key, v) in [('server', server), ('code', code), ('token', token), ('notebook', notebook), ('light', light), ('seen', seen), ('flowBy', flowBy)]) {
      v.value = _p.getString(key) ?? v.value;
      v.addListener(() => _p.setString(key, v.value));
    }
    for (final (key, v) in [('motion', motion), ('flow', flow), ('autoplay', autoplay), ('loop', loop)]) {
      v.value = _p.getBool(key) ?? v.value;
      v.addListener(() => _p.setBool(key, v.value));
    }
    for (final (key, v) in [('speed', speed), ('letters', letters)]) {
      v.value = _p.getDouble(key) ?? v.value;
      v.addListener(() => _p.setDouble(key, v.value));
    }
    if (flowBy.value.isEmpty) flow.value = false; // from before there was a judge
    accent.value = _p.getInt('accent') ?? 0;
    accent.addListener(() => _p.setInt('accent', accent.value));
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

  /// `light`, `dark`, or as the device has it.
  final light = ValueNotifier<String>('');

  /// Which of the colours (`Accent.all`).
  final accent = ValueNotifier<int>(0);

  /// Things move and flow.
  final motion = ValueNotifier<bool>(true);

  /// The colours of the silk flow without end. That makes the device work, so
  /// it is on only where `Strength` finds the device strong enough, or where
  /// somebody wants it.
  final flow = ValueNotifier<bool>(false);

  /// Why [flow] is as it is: a `person` chose it, there is much `memory`, it is
  /// `light` or `heavy` for the device; empty as long as nobody has judged.
  final flowBy = ValueNotifier<String>('');

  /// How large the letters are; 1 as the device has them.
  final letters = ValueNotifier<double>(1);

  /// A clip is heard as soon as it is shown, and again and again.
  final autoplay = ValueNotifier<bool>(true);
  final loop = ValueNotifier<bool>(false);
  final speed = ValueNotifier<double>(1);

  /// The word of the owner that was put away.
  final seen = ValueNotifier<String>('');

  /// What changes how everything looks.
  Listenable get looks => Listenable.merge([light, accent, motion, flow, letters]);
}
