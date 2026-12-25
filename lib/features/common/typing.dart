import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// True while the keyboard focus is in something that takes typed text:
/// a TextField, the Note editor (flutter_quill), or any other widget whose
/// state is a [TextInputClient]. App shortcuts must step aside then, so
/// letters, Space, Delete and Ctrl+C/V/X/A reach the field.
bool isTyping([BuildContext? focus]) {
  final c = focus ?? FocusManager.instance.primaryFocus?.context;
  if (c == null) return false;
  bool takesText(Element e) =>
      e.widget is EditableText ||
      (e is StatefulElement &&
          (e.state is TextInputClient || e.state is EditableTextState));
  if (c is Element && takesText(c)) return true;
  var found = false;
  c.visitAncestorElements((e) {
    found = takesText(e);
    return !found;
  });
  return found;
}

/// Calls [onKey] for keys pressed outside text fields only. Unlike
/// `CallbackShortcuts`, a key pressed while typing is passed on untouched,
/// so the field's own copy, paste and editing keys keep working.
class ShortcutsOutsideText extends StatelessWidget {
  const ShortcutsOutsideText({
    super.key,
    required this.bindings,
    required this.child,
  });

  final Map<ShortcutActivator, VoidCallback> bindings;
  final Widget child;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onKeyEvent: (node, event) {
      if (isTyping()) return KeyEventResult.ignored;
      for (final b in bindings.entries) {
        if (b.key.accepts(event, HardwareKeyboard.instance)) {
          b.value();
          return KeyEventResult.handled;
        }
      }
      return KeyEventResult.ignored;
    },
    child: child,
  );
}
