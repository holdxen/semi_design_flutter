// Bridges Flutter's platform text input to the editor controller.
//
// M2 step 1: connect on focus, mirror the controller's text/selection into the
// platform, diff each incoming `TextEditingValue` into a minimal controller
// edit, and report composition bounds so the widget can show a preedit marker.
// The IME model is "apply the preedit text to the document immediately, close
// the undo group when composition ends"; this keeps the model and platform in
// sync while still producing one undo step for a completed composition.
// Composition edits also carry `isDoingComposition` into
// `controller.applyTextInput`: upstream passes `!!this._compositionState`
// into every `typeWithInterceptors` operation (`cursor.ts:578`,
// `cursorTypeOperations.ts:165-197`) and `compositionEndWithInterceptors`
// (`cursorTypeOperations.ts:75-163`) runs no auto-indent/electric step, so a
// committed IME character must not re-indent the line the way ordinary
// typing of the same character does.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show FocusNode;

import '../controller/monaco_editor_controller.dart';
import '../language/language_configuration.dart';
import '../textbuffer/selection.dart';

class EditorInputBridge with TextInputClient {
  EditorInputBridge({
    required this.controller,
    required this.focusNode,
    this.onCompositionChanged,
  }) {
    focusNode.addListener(_handleFocusChange);
    controller.addListener(_handleControllerChange);
    if (focusNode.hasFocus) _open();
  }

  final MonacoEditorController controller;
  final FocusNode focusNode;

  /// Called when a composing range starts, changes or ends.
  final void Function()? onCompositionChanged;

  TextInputConnection? _connection;
  TextRange _composing = TextRange.empty;
  bool _applying = false;
  bool _disposed = false;
  bool _deferredComposition = false;
  String _preeditText = '';
  int _preeditStartOffset = 0;

  bool get isAttached => _connection != null;
  TextRange get composingRange => _composing;

  /// Whether the current composition is previewed by the view instead of being
  /// written into the model.
  bool get isDeferredComposition => _deferredComposition;

  String get preeditText => _preeditText;

  /// Offset in the **base** document where the preedit starts.
  int get preeditStartOffset => _preeditStartOffset;

  void _handleFocusChange() {
    if (_disposed) return;
    if (focusNode.hasFocus) {
      _open();
    } else {
      _close();
    }
  }

  void _open() {
    if (_connection != null || controller.readOnly) return;
    final TextInputConfiguration config = const TextInputConfiguration(
      inputType: TextInputType.multiline,
      autocorrect: false,
      enableSuggestions: false,
      smartDashesType: SmartDashesType.disabled,
      smartQuotesType: SmartQuotesType.disabled,
      inputAction: TextInputAction.newline,
      enableIMEPersonalizedLearning: false,
      enableDeltaModel: false,
    );
    _connection = TextInput.attach(this, config)
      ..setEditingState(_valueFromController())
      ..show();
  }

  void _close() {
    if (_connection == null) return;
    _connection!.close();
    _connection = null;
    _deferredComposition = false;
    _preeditText = '';
    if (!_composing.isCollapsed) {
      _composing = TextRange.empty;
      onCompositionChanged?.call();
    }
  }

  TextEditingValue _valueFromController() {
    final String text = controller.value;
    final int length = text.length;
    final anchor = controller.model
        .getOffsetAt(
          controller.primarySelection.getStartPosition().lineNumber,
          controller.primarySelection.getStartPosition().column,
        )
        .clamp(0, length);
    final extent = controller.model
        .getOffsetAt(
          controller.primarySelection.getPosition().lineNumber,
          controller.primarySelection.getPosition().column,
        )
        .clamp(0, length);
    return TextEditingValue(
      text: text,
      selection: TextSelection(baseOffset: anchor, extentOffset: extent),
    );
  }

  void _handleControllerChange(MonacoEditorChange change) {
    if (_disposed || _applying) return;
    if (change.options && controller.readOnly) {
      _close();
      return;
    }
    if (change.options && !controller.readOnly && focusNode.hasFocus) {
      _open();
    }
    if (change.content || change.selection) {
      _deferredComposition = false;
      _preeditText = '';
      if (!_composing.isCollapsed) {
        _composing = TextRange.empty;
        onCompositionChanged?.call();
      }
      _connection?.setEditingState(_valueFromController());
    }
  }

  @override
  TextEditingValue? get currentTextEditingValue {
    if (_connection == null) return null;
    return _valueFromController();
  }

  @override
  AutofillScope? get currentAutofillScope => null;

  @override
  void updateEditingValue(TextEditingValue value) {
    if (_disposed || _connection == null) return;
    final String text = value.text;
    final int length = text.length;
    final TextSelection selection = value.selection;
    final int anchor = selection.isValid
        ? selection.baseOffset.clamp(0, length)
        : length;
    final int extent = selection.isValid
        ? selection.extentOffset.clamp(0, length)
        : length;
    final bool wasComposing = _composing.isValid && !_composing.isCollapsed;
    final bool composingNow =
        value.composing.isValid && !value.composing.isCollapsed;

    // Single-cursor composition is staged in the input layer and only committed
    // to the model when the platform ends the composition. Multi-cursor
    // composition keeps the distributed edit path below.
    if (controller.selections.length == 1) {
      if (composingNow && !wasComposing) {
        _deferredComposition = true;
        _preeditStartOffset = value.composing.start;
        _preeditText = value.text.substring(
          value.composing.start.clamp(0, value.text.length),
          value.composing.end.clamp(0, value.text.length),
        );
        _composing = value.composing;
        onCompositionChanged?.call();
        return;
      }
      if (composingNow && wasComposing) {
        _preeditStartOffset = value.composing.start;
        _preeditText = value.text.substring(
          value.composing.start.clamp(0, value.text.length),
          value.composing.end.clamp(0, value.text.length),
        );
        _composing = value.composing;
        onCompositionChanged?.call();
        return;
      }
      if (wasComposing && !composingNow) {
        final bool changedText = value.text != controller.value;
        // A finished composition must still run the auto-closing check when
        // the committed text inserted a single opening character
        // (upstream `compositionEndWithInterceptors`).
        final ({
          String text,
          TextSelection selection,
          int? autoClosedOpenStart,
          int? autoClosedCloseOffset,
        })?
        adjusted = _autoClose(oldText: controller.value, value: value);
        _applying = true;
        try {
          controller.applyTextInput(
            adjusted?.text ?? value.text,
            selectionAnchorOffset:
                adjusted?.selection.baseOffset ?? anchor,
            selectionExtentOffset:
                adjusted?.selection.extentOffset ?? extent,
            closeUndoGroup: changedText,
            // A composition commit: upstream runs
            // `compositionEndWithInterceptors`, which never reaches
            // `EnterOperation`/`AutoIndentOperation`/
            // `InterceptorElectricCharOperation`, and typing *during* a
            // composition passes `!!this._compositionState` (`cursor.ts:578`)
            // into `typeWithInterceptors`, where every one of those
            // operations early-returns (`cursorTypeEditOperations.ts:32,
            // 157, 431, 492, 576`). `_autoClose` above already performed the
            // auto-closing step upstream does run at composition end.
            isDoingComposition: true,
          );
          _composing = TextRange.empty;
          if (adjusted?.autoClosedOpenStart != null &&
              adjusted?.autoClosedCloseOffset != null) {
            controller.noteAutoClosedPair(
              openStart: adjusted!.autoClosedOpenStart!,
              closeOffset: adjusted.autoClosedCloseOffset!,
            );
          }
        } finally {
          _applying = false;
        }
        _deferredComposition = false;
        _preeditText = '';
        onCompositionChanged?.call();
        if (adjusted != null) {
          _connection?.setEditingState(_valueFromController());
        }
        return;
      }
    }

    String adjustedText = value.text;
    int adjustedAnchor = anchor;
    int adjustedExtent = extent;
    bool autoAdjusted = false;
    int? autoClosedOpenStart;
    int? autoClosedCloseOffset;
    if (!wasComposing && !composingNow) {
      // Upstream `typeWithInterceptors` order: auto-closing overtype /
      // skip-over, then auto-closing open chars, then surround, and only then
      // simple-character overtype. So try `_autoClose` first.
      ({
        String text,
        TextSelection selection,
        int? autoClosedOpenStart,
        int? autoClosedCloseOffset,
      })?
      adjusted = _autoClose(oldText: controller.value, value: value);
      if (adjusted == null) {
        final ({String text, TextSelection selection})? overtype =
            _adjustOvertype(oldText: controller.value, value: value);
        if (overtype != null) {
          adjusted = (
            text: overtype.text,
            selection: overtype.selection,
            autoClosedOpenStart: null,
            autoClosedCloseOffset: null,
          );
        }
      }
      if (adjusted != null) {
        adjustedText = adjusted.text;
        adjustedAnchor = adjusted.selection.baseOffset;
        adjustedExtent = adjusted.selection.extentOffset;
        autoAdjusted = true;
        autoClosedOpenStart = adjusted.autoClosedOpenStart;
        autoClosedCloseOffset = adjusted.autoClosedCloseOffset;
      }
    }

    _applying = true;
    try {
      controller.applyTextInput(
        adjustedText,
        selectionAnchorOffset: adjustedAnchor,
        selectionExtentOffset: adjustedExtent,
        // A finished composition is one undo step; ordinary typing remains in
        // the open group so consecutive keys undo together.
        closeUndoGroup: wasComposing && !composingNow,
        // True while the platform edit belongs to an IME composition: a
        // preedit update (`composingNow`) or the commit of a multi-cursor
        // composition (`wasComposing && !composingNow`). Ordinary typing keeps
        // `false`, which leaves this call byte-for-byte as before.
        isDoingComposition: wasComposing || composingNow,
      );
      if (autoClosedOpenStart != null && autoClosedCloseOffset != null) {
        controller.noteAutoClosedPair(
          openStart: autoClosedOpenStart,
          closeOffset: autoClosedCloseOffset,
        );
      }
      _composing = value.composing;
    } finally {
      _applying = false;
    }
    if (wasComposing != composingNow) onCompositionChanged?.call();
    if (autoAdjusted || controller.value != adjustedText) {
      // The platform still thinks the pre-adjustment text is in the field;
      // send back the controller's actual text/selection (for example `()`
      // with the caret between the pair, or the per-cursor auto-closes the
      // multi-cursor controller path inserted).
      _connection?.setEditingState(_valueFromController());
    }
  }

  /// Handles auto-closing pairs, skipping over existing closing characters and
  /// deleting a pair together. The pairs and all predicates come from the
  /// controller's cached `CursorConfiguration` snapshot.
  ///
  /// Returns an adjusted full text + selection, or null when the edit is left
  /// untouched. Platform selection offsets refer to [value.text].
  ({String text, TextSelection selection})? _adjustOvertype({
    required String oldText,
    required TextEditingValue value,
  }) {
    // Upstream `config.inputMode === 'overtype'` (`cursorCommon.ts:183-185`);
    // the bridge reads the controller's cached cursor snapshot like its
    // auto-closing predicates, so `editor.action.toggleOvertypeInsertMode`
    // and option changes both drive it.
    if (controller.cursorConfiguration.inputMode != 'overtype') return null;
    final TextSelection selection = value.selection;
    if (!selection.isValid || !selection.isCollapsed) return null;
    final Selection oldSelection = controller.primarySelection;
    final int oldStart = controller.model.getOffsetAt(
      oldSelection.startLineNumber,
      oldSelection.startColumn,
    );
    final int oldEnd = controller.model.getOffsetAt(
      oldSelection.endLineNumber,
      oldSelection.endColumn,
    );
    if (oldStart != oldEnd) return null;
    final int newCaret = selection.extentOffset.clamp(0, value.text.length);
    if (newCaret <= oldStart) return null;
    final String inserted = value.text.substring(oldStart, newCaret);
    if (inserted.isEmpty) return null;
    // Overtype replaces only within the initial line; Enter inserts a newline.
    if (inserted.contains('\n')) return null;
    final String oldTail = oldText.substring(oldStart);
    if (oldTail.isEmpty) return null;
    final int lineBreak = oldTail.indexOf('\n');
    final int onLineLength = lineBreak == -1 ? oldTail.length : lineBreak;
    final int removeCount = inserted.length < onLineLength
        ? inserted.length
        : onLineLength;
    final String adjusted =
        oldText.substring(0, oldStart) +
        inserted +
        oldTail.substring(removeCount);
    return (
      text: adjusted,
      selection: TextSelection.collapsed(offset: oldStart + inserted.length),
    );
  }

  ({
    String text,
    TextSelection selection,
    int? autoClosedOpenStart,
    int? autoClosedCloseOffset,
  })?
  _autoClose({required String oldText, required TextEditingValue value}) {
    // Multi-cursor auto-closing is applied per cursor by the controller, since
    // the platform text only mirrors the primary cursor.
    if (controller.selections.length > 1) return null;
    final List<CharacterPair> pairs = controller.autoClosingPairs;
    if (pairs.isEmpty) return null;
    final String newText = value.text;
    if (newText == oldText) return null;
    final TextSelection platformSelection = value.selection;
    if (!platformSelection.isValid || !platformSelection.isCollapsed) {
      return null;
    }
    final int newCaret = platformSelection.extentOffset.clamp(
      0,
      newText.length,
    );

    final Selection oldSelection = controller.primarySelection;
    final int oldStart = controller.model.getOffsetAt(
      oldSelection.startLineNumber,
      oldSelection.startColumn,
    );
    final int oldEnd = controller.model.getOffsetAt(
      oldSelection.endLineNumber,
      oldSelection.endColumn,
    );

    if (newCaret > oldStart) {
      final String inserted = newText.substring(oldStart, newCaret);
      final String removed = oldText.substring(oldStart, oldEnd);
      if (inserted.isEmpty) return null;

      // Typing an opening token over a selection surrounds it using the
      // language's `surroundingPairs` (falling back to autoClosingPairs).
      if (removed.isNotEmpty) {
        for (final CharacterPair pair in controller.surroundingPairs) {
          if (pair.open != inserted) continue;
          if (!controller.canSurroundSelection(pair, oldStart, oldEnd)) {
            continue;
          }
          final String adjusted =
              oldText.substring(0, oldStart) +
              pair.open +
              removed +
              pair.close +
              oldText.substring(oldEnd);
          // Upstream `SurroundSelectionCommand.computeCursorState()` selects
          // from after the opening character to before the closing one, i.e.
          // the original text now sitting between the pair.
          final int selectionStart = oldStart + pair.open.length;
          final int selectionEnd = selectionStart + removed.length;
          return (
            text: adjusted,
            selection: TextSelection(
              baseOffset: selectionStart,
              extentOffset: selectionEnd,
            ),
            autoClosedOpenStart: null,
            autoClosedCloseOffset: null,
          );
        }
        return null;
      }

      // Skip over a matching closing token already in front of the caret when
      // `autoClosingOvertype` allows it (`auto` only for a character the
      // editor inserted). This runs before auto-closing an opener.
      if (inserted.length == 1 &&
          controller.canOvertypeCloseCharacter(inserted, oldEnd)) {
        final int caret = oldEnd + inserted.length;
        return (
          text: oldText,
          selection: TextSelection.collapsed(offset: caret),
          autoClosedOpenStart: null,
          autoClosedCloseOffset: null,
        );
      }

      // Upstream types one character at a time; a multi-character platform
      // edit (composition commit, paste) is never auto-closed.
      if (inserted.length == 1) {
        // `_findAutoClosingPairOpen` picks the longest opening token ending in
        // the typed character whose preceding tokens are already before the
        // caret and whose `beforeText` matches (e.g. HTML `<!--`). This
        // replaces the old single-character `pair.open != inserted` match.
        final CharacterPair? pair = controller.findAutoClosingPairOpen(
          oldEnd,
          inserted,
        );
        if (pair != null && controller.canAutoClosePair(pair, oldEnd)) {
          if (oldText.startsWith(pair.close, oldEnd)) {
            // The closing token already follows the caret: only the typed
            // character is inserted, the opening prefix is already present.
            return (
              text: newText,
              selection: TextSelection.collapsed(offset: newCaret),
              autoClosedOpenStart: null,
              autoClosedCloseOffset: null,
            );
          }
          final String adjusted =
              newText.substring(0, newCaret) +
              pair.close +
              newText.substring(newCaret);
          // The close token starts at the caret; for a multi-character open
          // the opening token starts `pair.open.length` characters before it
          // (`TypeWithAutoClosingCommand` with `insertOpenCharacter: false` in
          // upstream, and the controller's multi-cursor path).
          return (
            text: adjusted,
            selection: TextSelection.collapsed(offset: newCaret),
            autoClosedOpenStart: newCaret - pair.open.length,
            autoClosedCloseOffset: newCaret,
          );
        }
      }
      return null;
    }

    if (newCaret < oldStart && oldStart == oldEnd) {
      final String removed = oldText.substring(newCaret, oldStart);
      final bool matchesBackspace =
          newText ==
          oldText.substring(0, newCaret) + oldText.substring(oldStart);
      if (matchesBackspace) {
        for (final CharacterPair pair in pairs) {
          if (removed != pair.open) continue;
          if (!controller.canDeleteAutoClosingPair(oldStart)) continue;
          if (!oldText.startsWith(pair.close, oldStart)) continue;
          final String adjusted =
              oldText.substring(0, newCaret) +
              oldText.substring(oldStart + pair.close.length);
          return (
            text: adjusted,
            selection: TextSelection.collapsed(offset: newCaret),
            autoClosedOpenStart: null,
            autoClosedCloseOffset: null,
          );
        }
      }
    }
    return null;
  }

  @override
  void performAction(TextInputAction action) {
    if (_disposed || _connection == null) return;
    if (action == TextInputAction.newline) {
      _insertNewline();
      return;
    }
    // Any explicit platform action ends the current undo group.
    controller.model.pushStackElement();
  }

  void _insertNewline() {
    if (_connection == null) return;
    _applying = true;
    try {
      controller.executeCommand('editor.action.insertNewline');
      _composing = TextRange.empty;
      _deferredComposition = false;
      _preeditText = '';
    } finally {
      _applying = false;
    }
    onCompositionChanged?.call();
    _connection?.setEditingState(_valueFromController());
  }

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}

  @override
  void showAutocorrectionPromptRect(int start, int end) {}

  @override
  void connectionClosed() {
    _connection = null;
    if (!_composing.isCollapsed) {
      _composing = TextRange.empty;
      onCompositionChanged?.call();
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    focusNode.removeListener(_handleFocusChange);
    controller.removeListener(_handleControllerChange);
    _connection?.close();
    _connection = null;
  }
}
