import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The arrow keys move the cursor to the side they point to. Flutter moves it
/// forward and back in the text, which in Pashto is the wrong way round.
class Arrows extends StatefulWidget {
  const Arrows({super.key, required this.child});
  final Widget child;

  @override
  State<Arrows> createState() => _ArrowsState();
}

class _ArrowsState extends State<Arrows> {
  final _manager = _Manager();

  @override
  void dispose() {
    _manager.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Shortcuts.manager(manager: _manager, child: widget.child);
}

class _Manager extends ShortcutManager {
  @override
  KeyEventResult handleKeypress(BuildContext context, KeyEvent event) {
    final left = event.logicalKey == LogicalKeyboardKey.arrowLeft, keys = HardwareKeyboard.instance;
    if (event is KeyUpEvent || (!left && event.logicalKey != LogicalKeyboardKey.arrowRight) || keys.isAltPressed || keys.isMetaPressed) return KeyEventResult.ignored;
    final at = primaryFocus?.context, field = at?.findAncestorStateOfType<EditableTextState>();
    if (at == null || field == null || field.renderEditable.textDirection != TextDirection.rtl) return KeyEventResult.ignored;
    final alone = !keys.isShiftPressed;
    Actions.maybeInvoke(
      at,
      keys.isControlPressed ? ExtendSelectionToNextWordBoundaryIntent(forward: left, collapseSelection: alone) : ExtendSelectionByCharacterIntent(forward: left, collapseSelection: alone),
    );
    return KeyEventResult.handled;
  }
}
