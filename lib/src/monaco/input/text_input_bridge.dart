// Bridges Flutter's platform text input to the editor controller.
//
// M2 step 1: connect on focus, mirror the controller's text/selection into the
// platform, diff each incoming `TextEditingValue` into a minimal controller
// edit, and report composition bounds so the widget can show a preedit marker.
// The IME model is "apply the preedit text to the document immediately, close
// the undo group when composition ends"; this keeps the model and platform in
// sync while still producing one undo step for a completed composition.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show FocusNode;

import '../controller/monaco_editor_controller.dart';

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

  bool get isAttached => _connection != null;
  TextRange get composingRange => _composing;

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
    if (!_composing.isCollapsed) {
      _composing = TextRange.empty;
      onCompositionChanged?.call();
    }
  }

  TextEditingValue _valueFromController() {
    final String text = controller.value;
    final int length = text.length;
    final anchor = controller.model.getOffsetAt(
      controller.primarySelection.getStartPosition().lineNumber,
      controller.primarySelection.getStartPosition().column,
    ).clamp(0, length);
    final extent = controller.model.getOffsetAt(
      controller.primarySelection.getPosition().lineNumber,
      controller.primarySelection.getPosition().column,
    ).clamp(0, length);
    return TextEditingValue(
      text: text,
      selection: TextSelection(
        baseOffset: anchor,
        extentOffset: extent,
      ),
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
    final bool wasComposing =
        _composing.isValid && !_composing.isCollapsed;
    final bool composingNow =
        value.composing.isValid && !value.composing.isCollapsed;

    _applying = true;
    try {
      controller.applyTextInput(
        text,
        selectionAnchorOffset: anchor,
        selectionExtentOffset: extent,
        // A finished composition is one undo step; ordinary typing remains in
        // the open group so consecutive keys undo together.
        closeUndoGroup: wasComposing && !composingNow,
      );
      _composing = value.composing;
    } finally {
      _applying = false;
    }
    if (wasComposing != composingNow) onCompositionChanged?.call();
  }

  @override
  void performAction(TextInputAction action) {
    if (_disposed || _connection == null) return;
    if (action == TextInputAction.newline) {
      _insertText('\n');
      return;
    }
    // Any explicit platform action ends the current undo group.
    controller.model.pushStackElement();
  }

  void _insertText(String text) {
    final String value = controller.value;
    final int length = value.length;
    final int anchor = controller.model.getOffsetAt(
      controller.primarySelection.getStartPosition().lineNumber,
      controller.primarySelection.getStartPosition().column,
    ).clamp(0, length);
    final int extent = controller.model.getOffsetAt(
      controller.primarySelection.getPosition().lineNumber,
      controller.primarySelection.getPosition().column,
    ).clamp(0, length);
    final int start = anchor < extent ? anchor : extent;
    final int end = anchor < extent ? extent : anchor;
    final String next = value.substring(0, start) + text + value.substring(end);
    _applying = true;
    try {
      controller.applyTextInput(
        next,
        selectionAnchorOffset: start + text.length,
        selectionExtentOffset: start + text.length,
        closeUndoGroup: true,
      );
      _composing = TextRange.empty;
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
