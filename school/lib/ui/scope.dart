import 'package:material_ui/material_ui.dart';

import '../core/teacher.dart';

/// What every page may ask for.
class Scope extends InheritedWidget {
  const Scope({super.key, required this.teacher, required this.sound, required super.child});

  final Teacher teacher;
  final bool sound;

  static Scope of(BuildContext context) => context.getInheritedWidgetOfExactType<Scope>()!;

  @override
  bool updateShouldNotify(Scope old) => false;
}
