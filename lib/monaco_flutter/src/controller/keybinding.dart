import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyEvent, LogicalKeyboardKey;

/// A chord that triggers an [EditorCommand] id.
///
/// [mod] is the platform "command" modifier (⌘ on macOS, Ctrl elsewhere).
class KeyBinding {
  const KeyBinding({
    required this.key,
    required this.commandId,
    this.mod = false,
    this.shift = false,
    this.alt = false,
  });

  final LogicalKeyboardKey key;
  final String commandId;
  final bool mod;
  final bool shift;
  final bool alt;

  bool matches(KeyEvent event) {
    if (event.logicalKey != key) return false;
    final HardwareKeyboard hw = HardwareKeyboard.instance;
    final bool hasMod = hw.isControlPressed || hw.isMetaPressed;
    return hasMod == mod && hw.isShiftPressed == shift && hw.isAltPressed == alt;
  }
}

/// Ordered set of [KeyBinding]s → command ids, resolved most-specific-first.
class KeybindingRegistry {
  KeybindingRegistry();

  final List<KeyBinding> _bindings = <KeyBinding>[];

  void bind(KeyBinding binding) => _bindings.add(binding);

  void bindAll(Iterable<KeyBinding> bindings) => _bindings.addAll(bindings);

  /// Returns the command id for [event], or null.
  String? resolve(KeyEvent event) {
    for (final KeyBinding b in _bindings) {
      if (b.matches(event)) return b.commandId;
    }
    return null;
  }

  List<KeyBinding> get bindings => List<KeyBinding>.unmodifiable(_bindings);

  /// Default desktop bindings (⌘/Ctrl variants folded into [KeyBinding.mod]).
  factory KeybindingRegistry.standard() {
    final KeybindingRegistry r = KeybindingRegistry();
    r.bindAll(<KeyBinding>[
      // More specific (with Shift) before plain mod.
      const KeyBinding(
          key: LogicalKeyboardKey.keyZ, commandId: 'redo', mod: true, shift: true),
      const KeyBinding(key: LogicalKeyboardKey.keyZ, commandId: 'undo', mod: true),
      const KeyBinding(key: LogicalKeyboardKey.keyY, commandId: 'redo', mod: true),
      const KeyBinding(
          key: LogicalKeyboardKey.keyA, commandId: 'selectAll', mod: true),
      const KeyBinding(key: LogicalKeyboardKey.keyC, commandId: 'copy', mod: true),
      const KeyBinding(key: LogicalKeyboardKey.keyX, commandId: 'cut', mod: true),
      const KeyBinding(key: LogicalKeyboardKey.keyV, commandId: 'paste', mod: true),
      const KeyBinding(key: LogicalKeyboardKey.keyF, commandId: 'find', mod: true),
      const KeyBinding(
          key: LogicalKeyboardKey.arrowUp, commandId: 'addCursorAbove', alt: true),
      const KeyBinding(
          key: LogicalKeyboardKey.arrowDown, commandId: 'addCursorBelow', alt: true),
      const KeyBinding(
          key: LogicalKeyboardKey.escape, commandId: 'clearSecondaryCursors'),
    ]);
    return r;
  }
}
