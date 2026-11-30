import 'package:flutter/services.dart';

import '../controller/monaco_editor_controller.dart';
import 'editing_value_diff.dart';
import 'ime_composition.dart';

/// Raw `TextInputClient` bridge that connects a [MonacoEditorController] to the
/// platform IME / text-input pipeline.
///
/// Uses the platform's *full editing value* protocol: every update carries the
/// whole text + selection + composing range, which we reduce to a minimal edit
/// with [computeEditingValueDiff]. Composing (预编辑) spans are coalesced into a
/// single undo entry via the controller's composition API.
///
/// This is the "裸 TextInputClient + composition 状态机" approach chosen for M2:
/// no `EditableText` is used; the editor remains fully self-drawn.
class MonacoTextInputBridge with TextInputClient {
  MonacoTextInputBridge({
    required this.controller,
    this.onSubmitted,
    this.onConnectionClosed,
  });

  final MonacoEditorController controller;
  final void Function(String text)? onSubmitted;
  final VoidCallback? onConnectionClosed;

  TextInputConnection? _connection;
  final ImeCompositionState _ime = ImeCompositionState();
  bool _open = false;
  bool _applying = false;

  bool get isOpen => _open;
  bool get isComposing => _ime.isComposing;

  /// Attaches to the platform text-input and requests the keyboard.
  void open() {
    if (_open) return;
    _open = true;
    controller.addListener(_onControllerChanged);
    _connection = TextInput.attach(
      this,
      const TextInputConfiguration(
        inputType: TextInputType.multiline,
        inputAction: TextInputAction.newline,
        autocorrect: false,
        enableSuggestions: false,
      ),
    )..show();
  }

  /// Detaches from the platform text-input and hides the keyboard.
  void close() {
    if (!_open) return;
    _open = false;
    controller.removeListener(_onControllerChanged);
    _connection?.close();
    _connection = null;
    _ime.reset();
  }

  /// Reports the caret rectangle (viewport-local) so the IME candidate window
  /// appears next to the caret.
  void updateCaretRect(Rect caret) {
    _connection?.setCaretRect(caret);
    _connection?.setComposingRect(caret);
  }

  // --- TextInputClient -------------------------------------------------------

  @override
  TextEditingValue? get currentTextEditingValue => _buildValue();

  @override
  AutofillScope? get currentAutofillScope => null;

  @override
  void updateEditingValue(TextEditingValue value) {
    if (controller.readOnly) return;

    final String current = controller.text;

    // With multiple cursors, apply pure insertions/deletions at every caret and
    // resync the platform with our resulting document.
    if (controller.hasMultipleSelections) {
      _ime.updateFrom(value);
      final EditingValueDiff diff = computeEditingValueDiff(current, value);
      if (diff.isEmpty) return;
      _applying = true;
      if (diff.replacement.isNotEmpty && diff.start == diff.end) {
        controller.insertText(diff.replacement);
      } else if (diff.replacement.isEmpty) {
        controller.deleteBackward();
      } else {
        controller.replaceRange(diff.start, diff.end, diff.replacement);
      }
      _applying = false;
      _connection?.setEditingState(_buildValue());
      return;
    }

    final bool wasComposing = _ime.isComposing;
    final bool composing = _ime.updateFrom(value);
    final EditingValueDiff diff = computeEditingValueDiff(current, value);

    if (diff.isEmpty) {
      // Selection-only change (cursor move within the editable).
      _syncSelection(value.selection);
      if (!composing) controller.endComposition();
      return;
    }

    if (composing && !wasComposing) controller.beginComposition();

    _applying = true;
    controller.replaceRange(diff.start, diff.end, diff.replacement);
    _syncSelection(value.selection);
    _applying = false;

    if (!composing) controller.endComposition();
  }

  @override
  void performAction(TextInputAction action) {
    switch (action) {
      case TextInputAction.newline:
        controller.insertText('\n');
        break;
      case TextInputAction.done:
        onSubmitted?.call(controller.text);
        break;
      default:
        break;
    }
  }

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}

  @override
  void showAutocorrectionPromptRect(int start, int end) {}

  @override
  void connectionClosed() {
    _open = false;
    _ime.reset();
    onConnectionClosed?.call();
  }

  // --- helpers ---------------------------------------------------------------

  TextEditingValue _buildValue() {
    final int anchor = controller.offsetAt(controller.selection.anchor);
    final int active = controller.offsetAt(controller.selection.active);
    final TextSelection selection = anchor == active
        ? TextSelection.collapsed(offset: active)
        : TextSelection(baseOffset: anchor, extentOffset: active);
    final TextRange composing = _ime.composingRange;
    final TextRange clampedComposing =
        composing.isValid && composing.end <= controller.text.length
            ? composing
            : TextRange.empty;
    return TextEditingValue(
      text: controller.text,
      selection: selection,
      composing: clampedComposing,
    );
  }

  void _syncSelection(TextSelection selection) {
    if (!selection.isValid) return;
    final MonacoPosition a = controller.positionAt(selection.baseOffset);
    final MonacoPosition b = controller.positionAt(selection.extentOffset);
    final MonacoSelection next = MonacoSelection(a, b);
    if (next != controller.selection) controller.setSelection(next);
  }

  void _onControllerChanged() {
    if (_applying || !_open) return;
    _connection?.setEditingState(_buildValue());
  }
}
