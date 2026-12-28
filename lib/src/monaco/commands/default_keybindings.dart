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
    String when, {
    int weight = 0,
  }) {
    rules.add(
      KeybindingRule(
        first,
        command,
        when: when,
        weight: weight,
        nextChord: second,
      ),
    );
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
      'cursorWordEndRight',
      'cursorWordEndRightSelect',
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
      'cursorWordEndRight',
      'cursorWordEndRightSelect',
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
    ctrlCmd(EditorKey.backspace, alt: true),
    'editor.action.removeBrackets',
    'editorTextFocus && !editorReadonly',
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
  // `editor.action.moveSelectionToNextFindMatch`: CtrlCmd+K CtrlCmd+D.
  addChord(
    ctrlCmd(EditorKey.keyK),
    ctrlCmd(EditorKey.keyD),
    'editor.action.moveSelectionToNextFindMatch',
    'editorFocus',
  );
  // `editor.action.changeAll`: CtrlCmd+F2 (`editorTextFocus`, writable).
  addWhen(
    ctrlCmd(EditorKey.f2),
    'editor.action.changeAll',
    'editorTextFocus && !editorReadonly',
  );
  // `editor.action.insertCursorAtEndOfEachLineSelected`: Shift+Alt+I.
  addWhen(
    _c(EditorKey.keyI, shift: true, alt: true),
    'editor.action.insertCursorAtEndOfEachLineSelected',
    'editorTextFocus',
  );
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
  // `_executeSelectionRangeProvider` (`smartSelect.ts`
  // `CommandsRegistry.registerCommand`, the `vscode.executeSelectionRangeProvider`
  // bridge) is internal and takes the positions argument; upstream gives it no
  // keybinding, so no rule is added here.

  // Command palette: F1, mirroring upstream `GotoLineAction` in
  // `standaloneCommandsQuickAccess.ts` (id `editor.action.quickCommand`).
  // `SemiCodeEditor` handles the action in its preview key handler, but the
  // rule lives here so the chord is discoverable through quick help and
  // resolvable like every other shortcut.
  addWhen(_c(EditorKey.f1), 'editor.action.quickCommand', 'editorTextFocus');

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

  // Selection anchor (`contrib/anchorSelect/browser/anchorSelect.ts`):
  //   * setSelectionAnchor      CtrlCmd+K CtrlCmd+B (editorTextFocus)
  //   * selectFromAnchorToCursor CtrlCmd+K CtrlCmd+K (editorTextFocus &&
  //                                selectionAnchorSet; the when lives on the
  //                                rule so the chord is unavailable without an
  //                                anchor)
  //   * cancelSelectionAnchor   Escape (textInputFocus && selectionAnchorSet,
  //                                EditorContrib weight: outranks the core
  //                                removeSecondaryCursors/cancelSelection rules)
  //   * goToSelectionAnchor     no default keybinding upstream
  addChord(
    ctrlCmd(EditorKey.keyK),
    ctrlCmd(EditorKey.keyB),
    'editor.action.setSelectionAnchor',
    'editorTextFocus',
  );
  addChord(
    ctrlCmd(EditorKey.keyK),
    ctrlCmd(EditorKey.keyK),
    'editor.action.selectFromAnchorToCursor',
    'editorTextFocus && selectionAnchorSet',
  );
  addWhen(
    _c(EditorKey.escape),
    'editor.action.cancelSelectionAnchor',
    'textInputFocus && selectionAnchorSet',
    // Core rules use 1000/1001; upstream's EditorContrib weight puts the
    // anchor cancel above them.
    weight: 1100,
  );

  // Parameter hints (`contrib/parameterHints/browser/parameterHints.ts`):
  //   * editor.action.triggerParameterHints — CtrlCmd+Shift+Space
  //     (editorTextFocus; the command precondition is
  //     `editorHasSignatureHelpProvider`)
  //   * closeParameterHints — Escape / Shift+Escape (focus &&
  //     parameterHintsVisible)
  //   * showPrev/NextParameterHint — Up/Down (and Alt+Up/Down) while visible
  //     with multiple signatures
  // Upstream registers these at `EditorContrib + 75`, above the core cursor
  // rules and the anchor cancel, so the same weight is used here.
  addWhen(
    ctrlCmd(EditorKey.space, shift: true),
    'editor.action.triggerParameterHints',
    'editorTextFocus',
  );
  addWhen(
    _c(EditorKey.escape),
    'closeParameterHints',
    'editorTextFocus && parameterHintsVisible',
    weight: 1175,
  );
  addWhen(
    _c(EditorKey.escape, shift: true),
    'closeParameterHints',
    'editorTextFocus && parameterHintsVisible',
    weight: 1175,
  );
  addWhen(
    _c(EditorKey.arrowUp),
    'showPrevParameterHint',
    'editorTextFocus && parameterHintsVisible && '
        'parameterHintsMultipleSignatures',
    weight: 1175,
  );
  addWhen(
    _c(EditorKey.arrowUp, alt: true),
    'showPrevParameterHint',
    'editorTextFocus && parameterHintsVisible && '
        'parameterHintsMultipleSignatures',
    weight: 1175,
  );
  addWhen(
    _c(EditorKey.arrowDown),
    'showNextParameterHint',
    'editorTextFocus && parameterHintsVisible && '
        'parameterHintsMultipleSignatures',
    weight: 1175,
  );
  addWhen(
    _c(EditorKey.arrowDown, alt: true),
    'showNextParameterHint',
    'editorTextFocus && parameterHintsVisible && '
        'parameterHintsMultipleSignatures',
    weight: 1175,
  );

  // Code actions (`contrib/codeAction/browser/codeActionCommands.ts`):
  //   * editor.action.quickFix — CtrlCmd+. (textInputFocus; writable &&
  //     hasCodeActionsProvider folded into the when)
  //   * editor.action.refactor — CtrlCmd+Shift+R
  //   * editor.action.organizeImports — Shift+Alt+O
  //   * editor.action.sourceAction — no default keybinding upstream
  const String codeActionsWhen = 'writable && editorHasCodeActionsProvider';
  addWhen(ctrlCmd(EditorKey.period), 'editor.action.quickFix', codeActionsWhen);
  addWhen(
    _c(EditorKey.keyR, ctrl: true, shift: true),
    'editor.action.refactor',
    codeActionsWhen,
  );
  addWhen(
    _c(EditorKey.keyO, shift: true, alt: true),
    'editor.action.organizeImports',
    codeActionsWhen,
  );

  // `contrib/dropOrPasteInto` (`copyPasteContribution.ts` /
  // `dropIntoEditorContribution.ts`): while a post-edit chooser is visible,
  // CtrlCmd+. reopens it and Escape closes it. Upstream binds both as
  // `EditorCommand`s with precondition `pasteWidgetVisible` /
  // `dropWidgetVisible` at `KeybindingWeight.EditorContrib`, i.e. above
  // quickFix and the core Escape rules (`removeSecondaryCursors` 1001,
  // `cancelSelection` 1000) and below `leaveEditorMessage` (1300).
  addWhen(
    ctrlCmd(EditorKey.period),
    'editor.changePasteType',
    'pasteWidgetVisible',
    weight: 1200,
  );
  addWhen(
    ctrlCmd(EditorKey.period),
    'editor.changeDropType',
    'dropWidgetVisible',
    weight: 1200,
  );
  addWhen(
    _c(EditorKey.escape),
    'editor.hidePasteWidget',
    'pasteWidgetVisible',
    weight: 1200,
  );
  addWhen(
    _c(EditorKey.escape),
    'editor.hideDropWidget',
    'dropWidgetVisible',
    weight: 1200,
  );

  // Linked editing (`contrib/linkedEditing/browser/linkedEditing.ts`):
  //   * editor.action.linkedEditing — CtrlCmd+Shift+F2 (editorTextFocus;
  //     upstream's action precondition is writable && hasRenameProvider, and
  //     EditorAction folds the precondition into the keybinding's `when`. The
  //     rule therefore carries both `writable` and `editorHasRenameProvider`
  //     (`EditorContextKeys.hasRenameProvider`'s key string), so read-only
  //     editors and editors without a rename provider do not consume the
  //     chord or run the action).
  //   * cancelLinkedEditingInput — Escape (editorTextFocus &&
  //     LinkedEditingInputVisible), weight EditorContrib+99 so it outranks the
  //     anchor cancel and core selection commands; upstream also binds
  //     Shift+Escape as a secondary chord.
  addWhen(
    ctrlCmd(EditorKey.f2, shift: true),
    'editor.action.linkedEditing',
    'editorTextFocus && writable && editorHasRenameProvider',
    weight: 1100,
  );
  addWhen(
    _c(EditorKey.escape),
    'cancelLinkedEditingInput',
    'textInputFocus && LinkedEditingInputVisible',
    weight: 1200,
  );
  addWhen(
    _c(EditorKey.escape, shift: true),
    'cancelLinkedEditingInput',
    'textInputFocus && LinkedEditingInputVisible',
    weight: 1200,
  );

  // Toggle tab focus mode (`contrib/toggleTabFocusMode/browser/toggleTabFocusMode.ts`):
  //   * primary `CtrlCmd+M`, with the macOS override
  //     `WinCtrl+Shift+M` replacing the primary: Windows/Linux use Ctrl+M,
  //     macOS uses Control+Shift+M (not Command).
  //   * weight `KeybindingWeight.EditorContrib` (100 upstream; this port uses
  //     1100 for contrib rules, above the 1000/1001 core rules). Upstream has
  //     no `when`/precondition, so the action also runs on read-only editors
  //     and while another widget owns the keyboard.
  rules.add(
    KeybindingRule(
      mac
          ? _c(EditorKey.keyM, ctrl: true, shift: true)
          : _c(EditorKey.keyM, ctrl: true),
      'editor.action.toggleTabFocusMode',
      weight: 1100,
    ),
  );

  // In-place replace (`contrib/inPlaceReplace/browser/inPlaceReplace.ts`):
  //   * editor.action.inPlaceReplace.up   CtrlCmd+Shift+,
  //   * editor.action.inPlaceReplace.down CtrlCmd+Shift+.
  // Both use `editorTextFocus` and weight `EditorContrib` (1100 here) and are
  // guarded by the writable precondition, so read-only editors do not consume
  // the chord. Upstream `.up` replaces with the *previous* value and `.down`
  // with the next one.
  addWhen(
    ctrlCmd(EditorKey.comma, shift: true),
    'editor.action.inPlaceReplace.up',
    'editorTextFocus && writable',
    weight: 1100,
  );
  addWhen(
    ctrlCmd(EditorKey.period, shift: true),
    'editor.action.inPlaceReplace.down',
    'editorTextFocus && writable',
    weight: 1100,
  );

  // Word highlighter (`contrib/wordHighlighter/browser/wordHighlighter.ts`):
  //   * next  F7         (editorTextFocus && hasWordHighlights)
  //   * prev  Shift+F7   (editorTextFocus && hasWordHighlights)
  //   * trigger has no default keybinding upstream (`primary: 0`).
  addWhen(
    _c(EditorKey.f7),
    'editor.action.wordHighlight.next',
    'editorTextFocus && hasWordHighlights',
  );
  addWhen(
    _c(EditorKey.f7, shift: true),
    'editor.action.wordHighlight.prev',
    'editorTextFocus && hasWordHighlights',
  );

  // Marker navigation (`contrib/gotoError/browser/gotoError.ts`):
  //   * editor.action.marker.next        Alt+F8
  //   * editor.action.marker.prev        Shift+Alt+F8
  //   * editor.action.marker.nextInFiles F8
  //   * editor.action.marker.prevInFiles Shift+F8
  // Upstream binds all four with `EditorContextKeys.focus` and weight
  // `EditorContrib`; this port's contrib rules use `editorTextFocus` (the
  // editor's focus keys move together) and weight 1100, like the other
  // contrib actions.
  addWhen(
    _c(EditorKey.f8, alt: true),
    'editor.action.marker.next',
    'editorTextFocus',
    weight: 1100,
  );
  addWhen(
    _c(EditorKey.f8, alt: true, shift: true),
    'editor.action.marker.prev',
    'editorTextFocus',
    weight: 1100,
  );
  addWhen(
    _c(EditorKey.f8),
    'editor.action.marker.nextInFiles',
    'editorTextFocus',
    weight: 1100,
  );
  addWhen(
    _c(EditorKey.f8, shift: true),
    'editor.action.marker.prevInFiles',
    'editorTextFocus',
    weight: 1100,
  );

  // `closeMarkersNavigation` (upstream `gotoError.ts`): Escape / Shift+Escape
  // while the marker navigation widget is visible, weight
  // `EditorContrib + 50` (1150 here), above the anchor cancel and core
  // Escape rules and below the linked-editing cancel (1200).
  addWhen(
    _c(EditorKey.escape),
    'closeMarkersNavigation',
    'editorTextFocus && markersNavigationVisible',
    weight: 1150,
  );
  addWhen(
    _c(EditorKey.escape, shift: true),
    'closeMarkersNavigation',
    'editorTextFocus && markersNavigationVisible',
    weight: 1150,
  );

  // `contrib/message/browser/messageController.ts`: Escape closes the inline
  // message (`leaveEditorMessage`) while it is visible. Upstream weight is
  // `EditorContrib + 30`, above the marker navigation / anchor cancel rules.
  addWhen(
    _c(EditorKey.escape),
    'leaveEditorMessage',
    'editorTextFocus && messageVisible',
    weight: 1300,
  );

  // `contrib/snippet/browser/snippetController2.ts:378-390` `leaveSnippet`:
  // `EditorCommand` with precondition `SnippetController2.InSnippetMode`
  // (`inSnippetMode`) and `kbOpts.kbExpr` `EditorContextKeys.textInputFocus`
  // (`textInputFocus`). Upstream `Command.register`
  // (`editorExtensions.ts:136-141`) folds `precondition && kbExpr` into the
  // keybinding `when`, and `kbOpts` declares `primary: KeyCode.Escape` and
  // `secondary: [KeyMod.Shift | KeyCode.Escape]`, producing both rules here.
  // Upstream weight is `KeybindingWeight.EditorContrib + 30` (upstream 100+30;
  // this port's 1000-based contrib scale uses EditorContrib = 1100, so 1130).
  // That outranks core Escape `removeSecondaryCursors` (1001) and
  // `cancelSelection` (1000) and stays below `closeParameterHints` (1175,
  // upstream EditorContrib + 75) and suggest `hideSuggestWidget` (upstream
  // EditorContrib + 90 = 190; handled before keymap in SemiCodeEditor).
  // `acceptSnippet` is deliberately NOT bound: upstream's `kbOpts` for it is
  // commented out (`snippetController2.ts:393-398`).
  addWhen(
    _c(EditorKey.escape),
    'leaveSnippet',
    'inSnippetMode && textInputFocus',
    weight: 1130,
  );
  addWhen(
    _c(EditorKey.escape, shift: true),
    'leaveSnippet',
    'inSnippetMode && textInputFocus',
    weight: 1130,
  );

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

  // Folding (`contrib/folding/browser/folding.ts`). The Dart port keeps these
  // at default weight so host `extraKeybindings` (e.g. a Ctrl+K single-chord
  // rule) can still outrank the Ctrl+K chord sequences, matching the existing
  // host-override contract tested by `extra keybinding rules are resolved
  // before defaults`.
  //   * editor.fold       CtrlCmd+Shift+[ (mac: CtrlCmd+Alt+[)
  //   * editor.unfold     CtrlCmd+Shift+] (mac: CtrlCmd+Alt+])
  //   * editor.toggleFold CtrlCmd+K CtrlCmd+L
  //   * editor.foldRecursively / unfoldRecursively / toggleFoldRecursively
  //   * editor.foldAll    CtrlCmd+K CtrlCmd+0
  //   * editor.unfoldAll  CtrlCmd+K CtrlCmd+J
  // All share the `foldingEnabled` precondition, bound from `editor.folding`.
  const String foldWhen = 'editorTextFocus && foldingEnabled';
  final EditorKeyChord foldChord = mac
      ? _c(EditorKey.bracketLeft, meta: true, alt: true)
      : _c(EditorKey.bracketLeft, ctrl: true, shift: true);
  final EditorKeyChord unfoldChord = mac
      ? _c(EditorKey.bracketRight, meta: true, alt: true)
      : _c(EditorKey.bracketRight, ctrl: true, shift: true);
  addWhen(foldChord, 'editor.fold', foldWhen);
  addWhen(unfoldChord, 'editor.unfold', foldWhen);
  addChord(
    ctrlCmd(EditorKey.keyK),
    ctrlCmd(EditorKey.keyL),
    'editor.toggleFold',
    foldWhen,
  );
  addChord(
    ctrlCmd(EditorKey.keyK),
    foldChord,
    'editor.foldRecursively',
    foldWhen,
  );
  addChord(
    ctrlCmd(EditorKey.keyK),
    unfoldChord,
    'editor.unfoldRecursively',
    foldWhen,
  );
  addChord(
    ctrlCmd(EditorKey.keyK),
    ctrlCmd(EditorKey.keyL, shift: true),
    'editor.toggleFoldRecursively',
    foldWhen,
  );
  addChord(
    ctrlCmd(EditorKey.keyK),
    ctrlCmd(EditorKey.digit0),
    'editor.foldAll',
    foldWhen,
  );
  addChord(
    ctrlCmd(EditorKey.keyK),
    ctrlCmd(EditorKey.keyJ),
    'editor.unfoldAll',
    foldWhen,
  );
  // Upstream also binds the remaining folding actions to chords whose keys the
  // shared `EditorKey` vocabulary now carries (`digit1..digit9`, `minus`,
  // `equal` — added for these bindings): block comments, marker regions,
  // fold-except, `editor.foldLevel1..7` and the manual-range commands.
  addChord(
    ctrlCmd(EditorKey.keyK),
    ctrlCmd(EditorKey.slash),
    'editor.foldAllBlockComments',
    foldWhen,
  );
  addChord(
    ctrlCmd(EditorKey.keyK),
    ctrlCmd(EditorKey.digit8, shift: true),
    'editor.foldAllMarkerRegions',
    foldWhen,
  );
  addChord(
    ctrlCmd(EditorKey.keyK),
    ctrlCmd(EditorKey.digit9, shift: true),
    'editor.unfoldAllMarkerRegions',
    foldWhen,
  );
  addChord(
    ctrlCmd(EditorKey.keyK),
    ctrlCmd(EditorKey.minus),
    'editor.foldAllExcept',
    foldWhen,
  );
  addChord(
    ctrlCmd(EditorKey.keyK),
    ctrlCmd(EditorKey.equal),
    'editor.unfoldAllExcept',
    foldWhen,
  );
  const List<EditorKey> foldLevelKeys = <EditorKey>[
    EditorKey.digit1,
    EditorKey.digit2,
    EditorKey.digit3,
    EditorKey.digit4,
    EditorKey.digit5,
    EditorKey.digit6,
    EditorKey.digit7,
  ];
  for (int level = 1; level <= foldLevelKeys.length; level++) {
    addChord(
      ctrlCmd(EditorKey.keyK),
      ctrlCmd(foldLevelKeys[level - 1]),
      'editor.foldLevel$level',
      foldWhen,
    );
  }
  addChord(
    ctrlCmd(EditorKey.keyK),
    ctrlCmd(EditorKey.comma),
    'editor.createFoldingRangeFromSelection',
    foldWhen,
  );
  addChord(
    ctrlCmd(EditorKey.keyK),
    ctrlCmd(EditorKey.period),
    'editor.removeManualFoldingRanges',
    foldWhen,
  );

  // Navigation/editor view actions registered by the mounted editor widget.
  //   * editor.action.quickOutline      CtrlCmd+Shift+O
  //     (`standaloneGotoSymbolQuickAccess.ts`, hasDocumentSymbolProvider)
  //   * editor.action.revealDefinition  F12
  //     (`contrib/gotoSymbol/browser/goToCommands.ts`)
  //   * editor.action.goToReferences    Shift+F12
  //   * editor.action.rename            F2 (`contrib/rename/browser/rename.ts`)
  //   * editor.action.gotoLine          Ctrl+G (mac: Ctrl+G)
  //     (`standaloneGotoLineQuickAccess.ts`)
  //   * editor.action.showHover         CtrlCmd+K CtrlCmd+I
  //     (`contrib/hover/browser/hoverActions.ts`)
  //   * editor.action.triggerSuggest    Ctrl+Space
  //     (`contrib/suggest/browser/suggestController.ts`)
  //   * editor.action.showContextMenu   Shift+F10
  //     (`contrib/contextmenu/browser/contextmenu.ts`)
  addWhen(
    ctrlCmd(EditorKey.keyO, shift: true),
    'editor.action.quickOutline',
    'editorTextFocus && editorHasDocumentSymbolProvider',
  );
  // `workbench.action.showAllSymbols`
  // (`workbench/contrib/search/browser/searchActionsSymbol.ts:15-49`):
  // primary `CtrlCmd | KeyT`, weight `WorkbenchContrib` = 200. Upstream binds
  // it unconditionally; the port gates it on a registered workspace symbol
  // provider (`quick_access.dart` `symbolsQuickAccessProvider`), so a host
  // without a `WorkspaceSymbolService` keeps the chord. CtrlCmd is
  // Cmd on macOS, where Ctrl+T stays `editor.action.transposeLetters`.
  addWhen(
    ctrlCmd(EditorKey.keyT),
    'workbench.action.showAllSymbols',
    'hasWorkspaceSymbolProvider',
    weight: 200,
  );
  addWhen(
    _c(EditorKey.f12),
    'editor.action.revealDefinition',
    'editorTextFocus && editorHasDefinitionProvider',
  );
  addWhen(
    _c(EditorKey.f12, shift: true),
    'editor.action.goToReferences',
    'editorTextFocus && editorHasReferenceProvider',
  );

  // References peek (`contrib/gotoSymbol/browser/peek/referencesController.ts`
  // + `contrib/gotoSymbol/browser/symbolNavigation.ts`).
  //
  // Upstream chords (all folded onto the action/command precondition, as
  // VS Code does for `EditorAction`/`EditorCommand`):
  //   * goToNextReference      — F4, secondary F12
  //     (`referenceSearchVisible || inPeekEditor`, weight
  //     `EditorContrib - 10` = 90);
  //   * goToPreviousReference  — Shift+F4, secondary Shift+F12 (same when and
  //     weight);
  //   * closeReferenceSearch   — Escape, secondary Shift+Escape
  //     (`referenceSearchVisible && !config.editor.stablePeek`, weight
  //     `WorkbenchContrib + 50` = 250);
  //   * revealReference        — Enter, mac secondary Cmd+DownArrow
  //     (`referenceSearchVisible && WorkbenchListFocusContextKey &&
  //     !WorkbenchTreeElementCanCollapse && !WorkbenchTreeElementCanExpand`,
  //     weight `WorkbenchContrib` = 200);
  //   * openReferenceToSide    — Ctrl+Enter (`primary: CtrlCmd+Enter`,
  //     `mac: WinCtrl+Enter`; `WinCtrl` is Control on mac, so the chord is
  //     Ctrl+Enter on every platform), same when, weight `EditorContrib` = 100;
  //   * openReference          — `CommandsRegistry` command, no keybinding;
  //   * editor.gotoNextSymbolFromResult        — F12 (`hasSymbols`, weight
  //     `EditorContrib` = 100);
  //   * editor.gotoNextSymbolFromResult.cancel — Escape (`hasSymbols`, same
  //     weight).
  //
  // The port keeps the same relative ordering with its 1000-based contrib
  // weights: `EditorContrib` is 1100, `WorkbenchContrib` is 1200 (see the
  // inline-suggestion block below), so `EditorContrib - 10` is 1090 and the
  // higher `WorkbenchContrib + 50` Escape rule sits above every other Escape
  // rule in this file (the marker navigation rule uses 1150, the linked
  // editing cancel 1200 and the inline message 1300). That keeps Enter for
  // `revealReference` (1200) above the core/sticky/color-picker Enter rules
  // (0/1100/1180) and Ctrl+Enter for `openReferenceToSide` (1100) above
  // `editor.action.insertLineAfter` (0).
  //
  // `revealReference` and `openReferenceToSide` are additionally gated on the
  // focused results list and the focused tree element's collapse/expand state
  // (`WorkbenchListFocusContextKey`, `WorkbenchTreeElementCanCollapse`,
  // `WorkbenchTreeElementCanExpand`). The mounted `SemiCodeEditor` publishes
  // `listFocus` as the composite `listFocus && !inputFocus &&
  // !treestickyScrollFocused`, plus `treeElementCanCollapse` and
  // `treeElementCanExpand` from the focused tree row
  // (`ReferencePeekWidget.onContextKeysChanged` -> `_buildKeyContext`).
  // `goToNextReference` / `goToPreviousReference` / `closeReferenceSearch`
  // stay gated only on `referenceSearchVisible`, as upstream.
  //
  // Upstream's `secondary` chords become separate rules with the same `when`
  // and weight because [KeybindingRule] has no secondary list.
  //
  // `editor.action.referenceSearch.trigger` (Peek References) has **no**
  // default keybinding upstream — it only lives in the
  // `MenuId.EditorContextPeek` menu — and neither do the argument-only
  // `editor.action.findReferences` / `goToLocations` / `peekLocations`
  // commands, so no rule is added for them.
  addWhen(
    _c(EditorKey.f4),
    'goToNextReference',
    'referenceSearchVisible',
    weight: 1090,
  );
  addWhen(
    _c(EditorKey.f12),
    'goToNextReference',
    'referenceSearchVisible',
    weight: 1090,
  );
  addWhen(
    _c(EditorKey.f4, shift: true),
    'goToPreviousReference',
    'referenceSearchVisible',
    weight: 1090,
  );
  addWhen(
    _c(EditorKey.f12, shift: true),
    'goToPreviousReference',
    'referenceSearchVisible',
    weight: 1090,
  );
  addWhen(
    _c(EditorKey.enter),
    'revealReference',
    'referenceSearchVisible && listFocus && !treeElementCanCollapse && '
        '!treeElementCanExpand',
    weight: 1200,
  );
  if (mac) {
    // `mac: { primary: Enter, secondary: [KeyMod.CtrlCmd | KeyCode.DownArrow] }`.
    addWhen(
      _c(EditorKey.arrowDown, meta: true),
      'revealReference',
      'referenceSearchVisible && listFocus && !treeElementCanCollapse && '
          '!treeElementCanExpand',
      weight: 1200,
    );
  }
  addWhen(
    _c(EditorKey.enter, ctrl: true),
    'openReferenceToSide',
    'referenceSearchVisible && listFocus && !treeElementCanCollapse && '
        '!treeElementCanExpand',
    weight: 1100,
  );
  addWhen(
    _c(EditorKey.escape),
    'closeReferenceSearch',
    'referenceSearchVisible && !config.editor.stablePeek',
    weight: 1400,
  );
  addWhen(
    _c(EditorKey.escape, shift: true),
    'closeReferenceSearch',
    'referenceSearchVisible && !config.editor.stablePeek',
    weight: 1400,
  );
  addWhen(
    _c(EditorKey.f12),
    'editor.gotoNextSymbolFromResult',
    'hasSymbols',
    weight: 1100,
  );
  addWhen(
    _c(EditorKey.escape),
    'editor.gotoNextSymbolFromResult.cancel',
    'hasSymbols',
    weight: 1100,
  );
  addWhen(
    _c(EditorKey.f2),
    'editor.action.rename',
    'editorTextFocus && writable && editorHasRenameProvider',
  );
  addWhen(
    _c(EditorKey.keyG, ctrl: true),
    'editor.action.gotoLine',
    'editorTextFocus',
  );
  addChord(
    ctrlCmd(EditorKey.keyK),
    ctrlCmd(EditorKey.keyI),
    'editor.action.showHover',
    'editorTextFocus && editorHasHoverProvider',
  );
  addWhen(
    _c(EditorKey.space, ctrl: true),
    'editor.action.triggerSuggest',
    'editorTextFocus && writable && editorHasCompletionItemProvider',
  );

  // Suggest details focus (`contrib/suggest/browser/suggestController.ts`):
  //   * editor.action.toggleSuggestionFocus — weight `EditorContrib + 90`
  //     (1190), precondition `suggestWidgetVisible` folded with `kbExpr`
  //     `textInputFocus`; `primary: CtrlCmd+Alt+Space`, `mac: WinCtrl+Alt+Space`.
  //     `WinCtrl` is Control, so both resolve to Ctrl+Alt+Space.
  //   * suggestWidgetCopy — weight `EditorContrib + 90 + 10` (1200),
  //     precondition and `kbExpr` both `suggestWidgetDetailsFocused`, primary
  //     CtrlCmd+C, with a Windows-only secondary CtrlCmd+Insert (VS Code
  //     #207014, fixed in 4e1f33661de). The port's `EditorKey` has no Insert
  //     yet, so that secondary chord is matched in
  //     `SemiCodeEditor._handleSuggestDetailsKeyEvent` instead.
  addWhen(
    _c(EditorKey.space, ctrl: true, alt: true),
    'editor.action.toggleSuggestionFocus',
    'suggestWidgetVisible && textInputFocus',
    weight: 1190,
  );
  addWhen(
    ctrlCmd(EditorKey.keyC),
    'suggestWidgetCopy',
    'suggestWidgetDetailsFocused',
    weight: 1200,
  );

  // Inline suggestion cycling
  // (`contrib/inlineCompletions/browser/controller/commands.ts`):
  //   * editor.action.inlineSuggest.showNext     Alt+]   (weight 100)
  //   * editor.action.inlineSuggest.showPrevious Alt+[   (weight 100)
  // Both are `EditorAction`s whose precondition
  // `writable && inlineSuggestionVisible` is folded into the keybinding's
  // `when` clause; weight 100 is `KeybindingWeight.EditorContrib`.
  addWhen(
    _c(EditorKey.bracketRight, alt: true),
    'editor.action.inlineSuggest.showNext',
    'editorTextFocus && writable && inlineSuggestionVisible',
    weight: 1100,
  );
  addWhen(
    _c(EditorKey.bracketLeft, alt: true),
    'editor.action.inlineSuggest.showPrevious',
    'editorTextFocus && writable && inlineSuggestionVisible',
    weight: 1100,
  );

  // Inline suggestion acceptance and hiding
  // (`contrib/inlineCompletions/browser/controller/commands.ts`). All are
  // `EditorAction`s, so the precondition is folded into the rule's `when`:
  //   * AcceptInlineCompletion (`editor.action.inlineSuggest.commit`) — Tab,
  //     weight 200 (`WorkbenchContrib`, above the suggest widget's Tab at
  //     `EditorContrib + 90` = 190 and the core `tab` at `EditorCore` = 0);
  //     kbExpr `inlineSuggestionVisible && !tabMovesFocus && !suggestWidgetVisible
  //     && !hoverFocused && !hasSelection && inlineSuggestionHasIndentationLessThanTabSize`
  //     (`InlineCompletionContextKeys.hasSelection` is `editor.hasSelection`).
  //   * AcceptNextWordOfInlineCompletion — CtrlCmd+Right, weight
  //     `EditorContrib + 1`; kbExpr `writable && inlineSuggestionVisible &&
  //     cursorBeforeGhostText && !accessibilityModeEnabled`.
  //   * HideInlineCompletion — Escape, weight `EditorContrib + 90` (same as
  //     hiding the suggest widget).
  // The port's 1000-based contrib scale puts `EditorContrib` at 1100, so Tab
  // is 1200 and acceptNextWord is 1101; `HideInlineCompletion` has no kbExpr
  // besides `editorTextFocus` (its precondition is
  // `inlineSuggestionVisible || inlineEditVisible`), so its rule is
  // `editorTextFocus && inlineSuggestionVisible`. The suggest widget's own
  // Tab/Escape keys are handled in `SemiCodeEditor._handleSuggestKeyEvent`
  // before these rules are resolved, so the suggest widget wins those keys
  // while it is visible, matching upstream's equal-weight tie-break
  // (`hideSuggestWidget` sorts after `editor.action.inlineSuggest.hide`; the
  // inline commit rule already carries `!suggestWidgetVisible`).
  // `_SemiCodeEditorState._buildKeyContext` publishes the view-owned keys these
  // `when` clauses read: `cursorBeforeGhostText` and the two
  // `inlineSuggestionHasIndentation*` keys
  // (`InlineCompletionsController` + `InlineCompletionsModel.getIndentationInfo`),
  // `editorHoverFocused` (`EditorContextKeys.hoverFocused`),
  // `editor.hasSelection` (`InlineCompletionContextKeys.hasSelection`) and
  // `accessibilityModeEnabled` (`editor.accessibilitySupport` 'on', or 'auto'
  // with the platform's accessible-navigation flag).
  addWhen(
    _c(EditorKey.tab),
    'editor.action.inlineSuggest.commit',
    'inlineSuggestionVisible && !editorTabMovesFocus && '
        '!suggestWidgetVisible && !editorHoverFocused && '
        '!editor.hasSelection && '
        'inlineSuggestionHasIndentationLessThanTabSize',
    weight: 1200,
  );
  addWhen(
    ctrlCmd(EditorKey.arrowRight),
    'editor.action.inlineSuggest.acceptNextWord',
    'writable && inlineSuggestionVisible && cursorBeforeGhostText && '
        '!accessibilityModeEnabled',
    weight: 1101,
  );
  addWhen(
    _c(EditorKey.escape),
    'editor.action.inlineSuggest.hide',
    'editorTextFocus && inlineSuggestionVisible',
    weight: 1190,
  );
  // Inline-edit (NES) acceptance chords
  // (`contrib/inlineCompletions/browser/controller/commands.ts`):
  //   * JumpToNextInlineEdit (`editor.action.inlineSuggest.jump`) — Tab,
  //     weight 201 (port 1201, above `inlineSuggest.commit` at 1200); kbExpr
  //     `inlineEditVisible && !tabMovesFocus && !suggestWidgetVisible &&
  //     !hoverFocused && tabShouldJumpToInlineEdit`, with the EditorAction
  //     precondition `inlineEditVisible` folded into the same `when`.
  //   * AcceptInlineCompletionAlternativeAction
  //     (`editor.action.inlineSuggest.commitAlternativeAction`) — Shift+Tab,
  //     weight 203 (1203); precondition
  //     `inlineSuggestionAlternativeActionVisible && inlineEditVisible`
  //     folded into `when`. Upstream also registers a weight-203 preview-editor
  //     rule with `when: inInlineEditsPreviewEditor`; the port has no inline
  //     edit preview editor, so that rule has no equivalent here.
  // The port has no inline-edit (NES) state: `_buildKeyContext` publishes
  // `inlineEditVisible`, `inlineSuggestionAlternativeActionVisible`,
  // `tabShouldJumpToInlineEdit` and `tabShouldAcceptInlineEdit` as false, so
  // these rules document the upstream chords/preconditions and stay inactive
  // (Tab keeps resolving to `inlineSuggest.commit` while a ghost is visible).
  addWhen(
    _c(EditorKey.tab),
    'editor.action.inlineSuggest.jump',
    'editorTextFocus && inlineEditVisible && !editorTabMovesFocus && '
        '!suggestWidgetVisible && !editorHoverFocused && '
        'tabShouldJumpToInlineEdit',
    weight: 1201,
  );
  addWhen(
    _c(EditorKey.tab, shift: true),
    'editor.action.inlineSuggest.commitAlternativeAction',
    'editorTextFocus && inlineSuggestionAlternativeActionVisible && '
        'inlineEditVisible',
    weight: 1203,
  );
  addWhen(
    _c(EditorKey.f10, shift: true),
    'editor.action.showContextMenu',
    'textInputFocus',
  );

  // Standalone color picker
  // (`contrib/colorPicker/browser/standaloneColorPicker/
  // standaloneColorPickerActions.ts`):
  //   * editor.action.hideColorPicker — Escape, precondition
  //     `standaloneColorPickerVisible == true`, weight EditorContrib;
  //   * editor.action.insertColorWithStandaloneColorPicker — Enter,
  //     precondition `standaloneColorPickerFocused == true`, weight
  //     EditorContrib.
  // `editor.action.showOrFocusStandaloneColorPicker` has no default
  // keybinding upstream (it only lives in MenuId.CommandPalette).
  // The picker's own focus node handles Escape/Enter while it owns the
  // keyboard; the rules also give the commands their palette labels and let a
  // host/chord reach them when the picker is visible.
  addWhen(
    _c(EditorKey.escape),
    'editor.action.hideColorPicker',
    'standaloneColorPickerVisible',
    weight: 1180,
  );
  addWhen(
    _c(EditorKey.enter),
    'editor.action.insertColorWithStandaloneColorPicker',
    'standaloneColorPickerFocused',
    weight: 1180,
  );

  // Sticky scroll focus family
  // (`contrib/stickyScroll/browser/stickyScrollActions.ts`):
  //   * editor.action.selectNextStickyScrollLine     — DownArrow
  //   * editor.action.selectPreviousStickyScrollLine — UpArrow
  //   * editor.action.goToFocusedStickyScrollLine    — Enter
  //   * editor.action.selectEditor                   — Escape
  // every rule has precondition `stickyScrollFocused == true` and weight
  // `KeybindingWeight.EditorContrib` (port scale 1100), so they outrank the
  // core cursor / Enter / Escape rules only while the sticky widget owns
  // focus. `editor.action.focusStickyScroll` has no default keybinding
  // upstream (it is reachable through the palette only).
  addWhen(
    _c(EditorKey.arrowDown),
    'editor.action.selectNextStickyScrollLine',
    'stickyScrollFocused',
    weight: 1100,
  );
  addWhen(
    _c(EditorKey.arrowUp),
    'editor.action.selectPreviousStickyScrollLine',
    'stickyScrollFocused',
    weight: 1100,
  );
  addWhen(
    _c(EditorKey.enter),
    'editor.action.goToFocusedStickyScrollLine',
    'stickyScrollFocused',
    weight: 1100,
  );
  addWhen(
    _c(EditorKey.escape),
    'editor.action.selectEditor',
    'stickyScrollFocused',
    weight: 1100,
  );

  return rules;
}
