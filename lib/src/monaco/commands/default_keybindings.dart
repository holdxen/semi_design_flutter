// Built-in keybindings for the Flutter editor.
//
// Mirrors VS Code's default rules for the commands this editor implements.
// `CtrlCmd` is Cmd on macOS and Ctrl on Windows/Linux; platform-specific
// bindings (word movement, delete word, copy/move lines, column selection)
// follow the upstream tables instead of binding both modifiers everywhere.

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
  final bool mac = os == MonacoOperatingSystem.mac;
  final bool linux = os == MonacoOperatingSystem.linux;

  void add(EditorKeyChord chord, String command) {
    rules.add(KeybindingRule(chord, command));
  }

  void addPair(EditorKeyChord chord, String command, String selectCommand) {
    add(chord, command);
    add(_withShift(chord), selectCommand);
  }

  void addWhen(
    EditorKeyChord chord,
    String command,
    String when, {
    int weight = 0,
  }) {
    rules.add(KeybindingRule(chord, command, when: when, weight: weight));
  }

  void addChord(
    EditorKeyChord first,
    EditorKeyChord second,
    String command,
    String when,
  ) {
    rules.add(KeybindingRule(first, command, when: when, nextChord: second));
  }

  EditorKeyChord ctrlCmd(
    EditorKey key, {
    bool shift = false,
    bool alt = false,
  }) => mac
      ? _c(key, meta: true, shift: shift, alt: alt)
      : _c(key, ctrl: true, shift: shift, alt: alt);

  // Plain arrows.
  addPair(_c(EditorKey.arrowLeft), 'cursorLeft', 'cursorLeftSelect');
  addPair(_c(EditorKey.arrowRight), 'cursorRight', 'cursorRightSelect');
  addPair(_c(EditorKey.arrowUp), 'cursorUp', 'cursorUpSelect');
  addPair(_c(EditorKey.arrowDown), 'cursorDown', 'cursorDownSelect');

  // Home/End: smart home (first non-whitespace) is Monaco's `cursorHome`;
  // the raw line start is a separate command.
  addPair(_c(EditorKey.home), 'cursorHome', 'cursorHomeSelect');
  addPair(_c(EditorKey.end), 'cursorEnd', 'cursorEndSelect');
  addPair(_c(EditorKey.pageUp), 'cursorPageUp', 'cursorPageUpSelect');
  addPair(_c(EditorKey.pageDown), 'cursorPageDown', 'cursorPageDownSelect');

  // Document top/bottom: Ctrl+Home/End on Windows/Linux, Cmd+Up/Down on
  // macOS.
  if (mac) {
    addPair(_c(EditorKey.arrowUp, meta: true), 'cursorTop', 'cursorTopSelect');
    addPair(
      _c(EditorKey.arrowDown, meta: true),
      'cursorBottom',
      'cursorBottomSelect',
    );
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
  } else {
    addPair(_c(EditorKey.home, ctrl: true), 'cursorTop', 'cursorTopSelect');
    addPair(
      _c(EditorKey.end, ctrl: true),
      'cursorBottom',
      'cursorBottomSelect',
    );
  }

  // Word movement: Option+Arrow on macOS, Ctrl+Arrow elsewhere.
  if (mac) {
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
    // Word-part movement: Ctrl+Alt+Arrow on macOS (upstream
    // `wordPartOperations.ts` binds these only on macOS).
    addWhen(
      _c(EditorKey.arrowLeft, ctrl: true, alt: true),
      'cursorWordPartLeft',
      'textInputFocus',
    );
    addWhen(
      _c(EditorKey.arrowLeft, ctrl: true, alt: true, shift: true),
      'cursorWordPartLeftSelect',
      'textInputFocus',
    );
    addWhen(
      _c(EditorKey.arrowRight, ctrl: true, alt: true),
      'cursorWordPartRight',
      'textInputFocus',
    );
    addWhen(
      _c(EditorKey.arrowRight, ctrl: true, alt: true, shift: true),
      'cursorWordPartRightSelect',
      'textInputFocus',
    );
    // macOS raw line start/end: Ctrl+A / Ctrl+E.
    addPair(
      _c(EditorKey.keyA, ctrl: true),
      'cursorLineStart',
      'cursorLineStartSelect',
    );
    addPair(
      _c(EditorKey.keyE, ctrl: true),
      'cursorLineEnd',
      'cursorLineEndSelect',
    );
  } else {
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
  }

  // Select all: Cmd+A on macOS, Ctrl+A elsewhere.
  add(ctrlCmd(EditorKey.keyA), 'editor.action.selectAll');

  // Expand line selection: Cmd+L on macOS, Ctrl+L elsewhere (upstream
  // `lineSelection.ts`). Selection-only, so it also works when read-only.
  addWhen(ctrlCmd(EditorKey.keyL), 'expandLineSelection', 'textInputFocus');

  // Transpose letters: Ctrl+T on macOS only (upstream `transpose.ts`).
  if (mac) {
    addWhen(
      _c(EditorKey.keyT, ctrl: true),
      'editor.action.transposeLetters',
      'editorTextFocus && !editorReadonly',
    );
  }

  // Editing keys. macOS uses Option+Backspace/Delete for words and
  // Ctrl+Backspace/Delete as secondary single-character deletes.
  add(_c(EditorKey.backspace), 'deleteLeft');
  add(_c(EditorKey.delete), 'deleteRight');
  if (mac) {
    add(_c(EditorKey.keyH, ctrl: true), 'deleteLeft');
    add(_c(EditorKey.backspace, ctrl: true), 'deleteLeft');
    add(_c(EditorKey.delete, ctrl: true), 'deleteRight');
    add(_c(EditorKey.backspace, alt: true), 'deleteWordLeft');
    add(_c(EditorKey.delete, alt: true), 'deleteWordRight');
    // Word-part delete: Ctrl+Alt+Backspace / Ctrl+Alt+Delete on macOS only.
    addWhen(
      _c(EditorKey.backspace, ctrl: true, alt: true),
      'deleteWordPartLeft',
      'editorTextFocus && !editorReadonly',
    );
    addWhen(
      _c(EditorKey.delete, ctrl: true, alt: true),
      'deleteWordPartRight',
      'editorTextFocus && !editorReadonly',
    );
  } else {
    add(_c(EditorKey.backspace, ctrl: true), 'deleteWordLeft');
    add(_c(EditorKey.delete, ctrl: true), 'deleteWordRight');
  }
  addWhen(
    _c(EditorKey.tab),
    'tab',
    'editorTextFocus && !editorReadonly && !editorTabMovesFocus',
  );
  addWhen(
    _c(EditorKey.tab, shift: true),
    'outdent',
    'editorTextFocus && !editorReadonly && !editorTabMovesFocus',
  );
  addWhen(
    ctrlCmd(EditorKey.bracketRight),
    'editor.action.indentLines',
    'editorTextFocus && !editorReadonly',
  );
  addWhen(
    ctrlCmd(EditorKey.bracketLeft),
    'editor.action.outdentLines',
    'editorTextFocus && !editorReadonly',
  );
  addWhen(
    ctrlCmd(EditorKey.backslash, shift: true),
    'editor.action.jumpToBracket',
    'editorTextFocus',
  );
  addWhen(
    ctrlCmd(EditorKey.enter),
    'editor.action.insertLineAfter',
    'editorTextFocus && !editorReadonly',
  );
  addWhen(
    ctrlCmd(EditorKey.enter, shift: true),
    'editor.action.insertLineBefore',
    'editorTextFocus && !editorReadonly',
  );

  // Comments.
  if (linux) {
    add(
      _c(EditorKey.keyA, ctrl: true, shift: true),
      'editor.action.blockComment',
    );
  } else {
    add(
      _c(EditorKey.keyA, alt: true, shift: true),
      'editor.action.blockComment',
    );
  }
  addWhen(
    ctrlCmd(EditorKey.slash),
    'editor.action.commentLine',
    'editorTextFocus && !editorReadonly',
  );
  addChord(
    ctrlCmd(EditorKey.keyK),
    ctrlCmd(EditorKey.keyC),
    'editor.action.addCommentLine',
    'editorTextFocus && !editorReadonly',
  );
  addChord(
    ctrlCmd(EditorKey.keyK),
    ctrlCmd(EditorKey.keyU),
    'editor.action.removeCommentLine',
    'editorTextFocus && !editorReadonly',
  );

  // Formatting providers. The commands are registered only when a formatting
  // service is supplied; these bindings mirror upstream formatActions.ts.
  if (linux) {
    addWhen(
      _c(EditorKey.keyI, ctrl: true, shift: true),
      'editor.action.formatDocument',
      'editorTextFocus && !editorReadonly',
    );
  } else {
    addWhen(
      _c(EditorKey.keyF, alt: true, shift: true),
      'editor.action.formatDocument',
      'editorTextFocus && !editorReadonly',
    );
  }
  addChord(
    ctrlCmd(EditorKey.keyK),
    ctrlCmd(EditorKey.keyF),
    'editor.action.formatSelection',
    'editorTextFocus && !editorReadonly',
  );

  // Scroll commands (executed by the view).
  addWhen(_c(EditorKey.arrowUp, ctrl: true), 'scrollLineUp', 'textInputFocus');
  addWhen(
    _c(EditorKey.arrowDown, ctrl: true),
    'scrollLineDown',
    'textInputFocus',
  );
  if (mac) {
    addWhen(_c(EditorKey.pageUp, meta: true), 'scrollPageUp', 'textInputFocus');
    addWhen(
      _c(EditorKey.pageDown, meta: true),
      'scrollPageDown',
      'textInputFocus',
    );
  } else {
    addWhen(_c(EditorKey.pageUp, alt: true), 'scrollPageUp', 'textInputFocus');
    addWhen(
      _c(EditorKey.pageDown, alt: true),
      'scrollPageDown',
      'textInputFocus',
    );
  }

  // Lines.
  add(ctrlCmd(EditorKey.keyK, shift: true), 'editor.action.deleteLines');
  if (mac) {
    // Upstream binds joinLines only on macOS (Ctrl+J).
    add(_c(EditorKey.keyJ, ctrl: true), 'editor.action.joinLines');
  }
  add(_c(EditorKey.arrowUp, alt: true), 'editor.action.moveLinesUpAction');
  add(_c(EditorKey.arrowDown, alt: true), 'editor.action.moveLinesDownAction');
  if (linux) {
    add(
      _c(EditorKey.arrowUp, ctrl: true, alt: true, shift: true),
      'editor.action.copyLinesUpAction',
    );
    add(
      _c(EditorKey.arrowDown, ctrl: true, alt: true, shift: true),
      'editor.action.copyLinesDownAction',
    );
  } else {
    add(
      _c(EditorKey.arrowUp, alt: true, shift: true),
      'editor.action.copyLinesUpAction',
    );
    add(
      _c(EditorKey.arrowDown, alt: true, shift: true),
      'editor.action.copyLinesDownAction',
    );
  }

  // Multi-cursor: Option+Cmd+Arrow on macOS, Ctrl+Alt+Arrow on Windows,
  // Shift+Alt+Arrow and Ctrl+Shift+Arrow on Linux.
  if (mac) {
    add(
      _c(EditorKey.arrowUp, alt: true, meta: true),
      'editor.action.insertCursorAbove',
    );
    add(
      _c(EditorKey.arrowDown, alt: true, meta: true),
      'editor.action.insertCursorBelow',
    );
  } else if (linux) {
    add(
      _c(EditorKey.arrowUp, shift: true, alt: true),
      'editor.action.insertCursorAbove',
    );
    add(
      _c(EditorKey.arrowDown, shift: true, alt: true),
      'editor.action.insertCursorBelow',
    );
    add(
      _c(EditorKey.arrowUp, ctrl: true, shift: true),
      'editor.action.insertCursorAbove',
    );
    add(
      _c(EditorKey.arrowDown, ctrl: true, shift: true),
      'editor.action.insertCursorBelow',
    );
  } else {
    add(
      _c(EditorKey.arrowUp, ctrl: true, alt: true),
      'editor.action.insertCursorAbove',
    );
    add(
      _c(EditorKey.arrowDown, ctrl: true, alt: true),
      'editor.action.insertCursorBelow',
    );
  }
  add(ctrlCmd(EditorKey.keyD), 'editor.action.addSelectionToNextFindMatch');
  add(ctrlCmd(EditorKey.keyL, shift: true), 'editor.action.selectHighlights');
  add(ctrlCmd(EditorKey.keyU), 'cursorUndo');
  if (!linux) {
    addWhen(
      ctrlCmd(EditorKey.arrowUp, shift: true, alt: true),
      'cursorColumnSelectUp',
      'textInputFocus',
    );
    addWhen(
      ctrlCmd(EditorKey.arrowDown, shift: true, alt: true),
      'cursorColumnSelectDown',
      'textInputFocus',
    );
    addWhen(
      ctrlCmd(EditorKey.arrowLeft, shift: true, alt: true),
      'cursorColumnSelectLeft',
      'textInputFocus',
    );
    addWhen(
      ctrlCmd(EditorKey.arrowRight, shift: true, alt: true),
      'cursorColumnSelectRight',
      'textInputFocus',
    );
    addWhen(
      ctrlCmd(EditorKey.pageUp, shift: true, alt: true),
      'cursorColumnSelectPageUp',
      'textInputFocus',
    );
    addWhen(
      ctrlCmd(EditorKey.pageDown, shift: true, alt: true),
      'cursorColumnSelectPageDown',
      'textInputFocus',
    );
  }
  // `editor.columnSelection`: Shift+arrows grow a rectangular selection.
  const String columnModeWhen = 'editorColumnSelection && textInputFocus';
  addWhen(
    _c(EditorKey.arrowUp, shift: true),
    'cursorColumnSelectUp',
    columnModeWhen,
    weight: 1,
  );
  addWhen(
    _c(EditorKey.arrowDown, shift: true),
    'cursorColumnSelectDown',
    columnModeWhen,
    weight: 1,
  );
  addWhen(
    _c(EditorKey.arrowLeft, shift: true),
    'cursorColumnSelectLeft',
    columnModeWhen,
    weight: 1,
  );
  addWhen(
    _c(EditorKey.arrowRight, shift: true),
    'cursorColumnSelectRight',
    columnModeWhen,
    weight: 1,
  );
  addWhen(
    _c(EditorKey.pageUp, shift: true),
    'cursorColumnSelectPageUp',
    columnModeWhen,
    weight: 1,
  );
  addWhen(
    _c(EditorKey.pageDown, shift: true),
    'cursorColumnSelectPageDown',
    columnModeWhen,
    weight: 1,
  );

  // Smart select.
  if (mac) {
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

  // Clipboard.
  add(ctrlCmd(EditorKey.keyC), 'editor.action.clipboardCopyAction');
  add(ctrlCmd(EditorKey.keyX), 'editor.action.clipboardCutAction');
  add(ctrlCmd(EditorKey.keyV), 'editor.action.clipboardPasteAction');

  // History.
  add(ctrlCmd(EditorKey.keyZ), 'undo');
  add(ctrlCmd(EditorKey.keyZ, shift: true), 'redo');
  if (!mac) {
    add(_c(EditorKey.keyY, ctrl: true), 'redo');
  }

  // Escape first removes secondary cursors (higher priority) and then
  // collapses the remaining selection, matching Monaco's core commands.
  addWhen(
    _c(EditorKey.escape),
    'removeSecondaryCursors',
    'editorHasMultipleSelections && textInputFocus',
    weight: 1001,
  );
  addWhen(
    _c(EditorKey.escape),
    'cancelSelection',
    'editorHasSelection && textInputFocus',
    weight: 1000,
  );

  return rules;
}
