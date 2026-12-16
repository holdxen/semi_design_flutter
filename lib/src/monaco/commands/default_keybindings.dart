// Built-in keybindings for the Flutter editor, covering the core commands that
// exist in M1. The chords mirror the default rules in VS Code's
// `browser/coreCommands.ts` (and the undo/redo rules in `history.ts`) for the
// key combinations that are already implemented.
//
// Where the existing read-only viewer accepted either Ctrl or Meta as the word
// modifier on every platform, the defaults here keep those combinations working
// while also adding the platform-correct ones (Option on macOS). Extra rules
// are harmless: a chord that no widget produces never resolves.
import 'keybinding.dart';

EditorKeyChord _c(
  EditorKey key, {
  bool ctrl = false,
  bool shift = false,
  bool alt = false,
  bool meta = false,
}) => EditorKeyChord(key, ctrl: ctrl, shift: shift, alt: alt, meta: meta);

EditorKeyChord _withShift(EditorKeyChord chord, [bool shift = true]) =>
    EditorKeyChord(
      chord.key,
      ctrl: chord.ctrl,
      shift: shift,
      alt: chord.alt,
      meta: chord.meta,
    );

/// Default keybindings for [os].
List<KeybindingRule> defaultMonacoKeybindings({
  required MonacoOperatingSystem os,
}) {
  final List<KeybindingRule> rules = <KeybindingRule>[];

  void add(EditorKeyChord chord, String command) {
    rules.add(KeybindingRule(chord, command));
  }

  void addPair(EditorKeyChord chord, String command, String selectCommand) {
    add(chord, command);
    add(_withShift(chord), selectCommand);
  }

  // Plain arrows.
  addPair(_c(EditorKey.arrowLeft), 'cursorLeft', 'cursorLeftSelect');
  addPair(_c(EditorKey.arrowRight), 'cursorRight', 'cursorRightSelect');
  addPair(_c(EditorKey.arrowUp), 'cursorUp', 'cursorUpSelect');
  addPair(_c(EditorKey.arrowDown), 'cursorDown', 'cursorDownSelect');

  // Home/End: smart home (first non-whitespace) is Monaco's `cursorHome`; the
  // raw line start is a separate command bound to Ctrl+A on macOS.
  addPair(_c(EditorKey.home), 'cursorHome', 'cursorHomeSelect');
  addPair(_c(EditorKey.end), 'cursorEnd', 'cursorEndSelect');
  addPair(_c(EditorKey.pageUp), 'cursorPageUp', 'cursorPageUpSelect');
  addPair(_c(EditorKey.pageDown), 'cursorPageDown', 'cursorPageDownSelect');

  // Document top/bottom. The existing viewer maps Meta+Up/Down on every
  // platform; Ctrl+Home/End is the Windows/Linux convention and stays as a
  // second rule so either input works.
  addPair(_c(EditorKey.arrowUp, meta: true), 'cursorTop', 'cursorTopSelect');
  addPair(
    _c(EditorKey.arrowDown, meta: true),
    'cursorBottom',
    'cursorBottomSelect',
  );
  addPair(_c(EditorKey.home, ctrl: true), 'cursorTop', 'cursorTopSelect');
  addPair(_c(EditorKey.end, ctrl: true), 'cursorBottom', 'cursorBottomSelect');
  addPair(_c(EditorKey.home, meta: true), 'cursorTop', 'cursorTopSelect');
  addPair(_c(EditorKey.end, meta: true), 'cursorBottom', 'cursorBottomSelect');

  // Word movement.
  addPair(
    _c(EditorKey.arrowLeft, ctrl: true),
    'cursorWordLeft',
    'cursorWordLeftSelect',
  );
  addPair(
    _c(EditorKey.arrowRight, ctrl: true),
    'cursorWordRight',
    'cursorWordRightSelect',
  );
  if (os == MonacoOperatingSystem.mac) {
    addPair(
      _c(EditorKey.arrowLeft, alt: true),
      'cursorWordLeft',
      'cursorWordLeftSelect',
    );
    addPair(
      _c(EditorKey.arrowRight, alt: true),
      'cursorWordRight',
      'cursorWordRightSelect',
    );
    // macOS: Cmd+Left/Right go to the line's start/end; keep Ctrl+Left/Right
    // working as word movement for compatibility with the existing tests and
    // users coming from the read-only viewer.
    addPair(
      _c(EditorKey.arrowLeft, meta: true),
      'cursorHome',
      'cursorHomeSelect',
    );
    addPair(
      _c(EditorKey.arrowRight, meta: true),
      'cursorEnd',
      'cursorEndSelect',
    );
  }

  // Select all.
  add(_c(EditorKey.keyA, ctrl: true), 'editor.action.selectAll');
  add(_c(EditorKey.keyA, meta: true), 'editor.action.selectAll');

  // Editing keys.
  add(_c(EditorKey.backspace), 'deleteLeft');
  add(_c(EditorKey.delete), 'deleteRight');
  if (os == MonacoOperatingSystem.mac) {
    // macOS uses Ctrl+H as a secondary binding for deleteLeft.
    add(_c(EditorKey.keyH, ctrl: true), 'deleteLeft');
  }
  add(_c(EditorKey.backspace, ctrl: true), 'deleteWordLeft');
  add(_c(EditorKey.delete, ctrl: true), 'deleteWordRight');
  if (os == MonacoOperatingSystem.mac) {
    add(_c(EditorKey.backspace, alt: true), 'deleteWordLeft');
    add(_c(EditorKey.delete, alt: true), 'deleteWordRight');
  }
  add(_c(EditorKey.tab), 'tab');
  add(_c(EditorKey.tab, shift: true), 'outdent');
  add(_c(EditorKey.keyA, alt: true, shift: true), 'editor.action.blockComment');
  add(_c(EditorKey.keyK, ctrl: true, shift: true), 'editor.action.deleteLines');
  add(_c(EditorKey.keyK, meta: true, shift: true), 'editor.action.deleteLines');
  add(_c(EditorKey.keyJ, ctrl: true), 'editor.action.joinLines');
  add(_c(EditorKey.keyJ, meta: true), 'editor.action.joinLines');
  add(
    _c(EditorKey.arrowUp, ctrl: true, alt: true),
    'editor.action.insertCursorAbove',
  );
  add(
    _c(EditorKey.arrowUp, meta: true, alt: true),
    'editor.action.insertCursorAbove',
  );
  add(
    _c(EditorKey.arrowDown, ctrl: true, alt: true),
    'editor.action.insertCursorBelow',
  );
  add(
    _c(EditorKey.arrowDown, meta: true, alt: true),
    'editor.action.insertCursorBelow',
  );
  add(
    _c(EditorKey.keyD, ctrl: true),
    'editor.action.addSelectionToNextFindMatch',
  );
  add(
    _c(EditorKey.keyD, meta: true),
    'editor.action.addSelectionToNextFindMatch',
  );
  add(
    _c(EditorKey.keyL, ctrl: true, shift: true),
    'editor.action.selectHighlights',
  );
  add(
    _c(EditorKey.keyL, meta: true, shift: true),
    'editor.action.selectHighlights',
  );
  add(_c(EditorKey.keyU, ctrl: true), 'cursorUndo');
  add(_c(EditorKey.keyU, meta: true), 'cursorUndo');
  add(
    _c(EditorKey.arrowUp, ctrl: true, alt: true, shift: true),
    'cursorColumnSelectUp',
  );
  add(
    _c(EditorKey.arrowDown, ctrl: true, alt: true, shift: true),
    'cursorColumnSelectDown',
  );
  add(
    _c(EditorKey.arrowUp, meta: true, alt: true, shift: true),
    'cursorColumnSelectUp',
  );
  add(
    _c(EditorKey.arrowDown, meta: true, alt: true, shift: true),
    'cursorColumnSelectDown',
  );
  add(
    _c(EditorKey.pageUp, ctrl: true, alt: true, shift: true),
    'cursorColumnSelectPageUp',
  );
  add(
    _c(EditorKey.pageDown, ctrl: true, alt: true, shift: true),
    'cursorColumnSelectPageDown',
  );
  if (os == MonacoOperatingSystem.mac) {
    add(
      _c(EditorKey.arrowRight, meta: true, ctrl: true, shift: true),
      'editor.action.smartSelect.expand',
    );
    add(
      _c(EditorKey.arrowLeft, meta: true, ctrl: true, shift: true),
      'editor.action.smartSelect.shrink',
    );
  } else {
    add(
      _c(EditorKey.arrowRight, alt: true, shift: true),
      'editor.action.smartSelect.expand',
    );
    add(
      _c(EditorKey.arrowLeft, alt: true, shift: true),
      'editor.action.smartSelect.shrink',
    );
  }
  add(_c(EditorKey.arrowUp, alt: true), 'editor.action.moveLinesUpAction');
  add(_c(EditorKey.arrowDown, alt: true), 'editor.action.moveLinesDownAction');
  add(
    _c(EditorKey.arrowUp, alt: true, shift: true),
    'editor.action.copyLinesUpAction',
  );
  add(
    _c(EditorKey.arrowDown, alt: true, shift: true),
    'editor.action.copyLinesDownAction',
  );
  add(_c(EditorKey.keyC, ctrl: true), 'editor.action.clipboardCopyAction');
  add(_c(EditorKey.keyC, meta: true), 'editor.action.clipboardCopyAction');
  add(_c(EditorKey.keyX, ctrl: true), 'editor.action.clipboardCutAction');
  add(_c(EditorKey.keyX, meta: true), 'editor.action.clipboardCutAction');
  add(_c(EditorKey.keyV, ctrl: true), 'editor.action.clipboardPasteAction');
  add(_c(EditorKey.keyV, meta: true), 'editor.action.clipboardPasteAction');
  add(_c(EditorKey.slash, ctrl: true), 'editor.action.commentLine');
  add(_c(EditorKey.slash, meta: true), 'editor.action.commentLine');

  // History.
  add(_c(EditorKey.keyZ, ctrl: true), 'undo');
  add(_c(EditorKey.keyZ, ctrl: true, shift: true), 'redo');
  add(_c(EditorKey.keyZ, meta: true), 'undo');
  add(_c(EditorKey.keyZ, meta: true, shift: true), 'redo');
  if (os != MonacoOperatingSystem.mac) {
    add(_c(EditorKey.keyY, ctrl: true), 'redo');
  }

  return rules;
}
