// Port of VS Code's inline message contributions:
//
//  * `contrib/message/browser/messageController.ts` — `MessageController`
//    shows a transient message anchored at an editor position and owns the
//    `messageVisible` context key.
//  * `contrib/readOnlyMessage/browser/contribution.ts` —
//    `ReadOnlyMessageController` listens to `onDidAttemptReadOnlyEdit` and
//    shows `editor.readOnlyMessage` (or the localized default) at the primary
//    cursor.
//
// Dart differences: the overlay widget itself lives in `MonacoEditorView`;
// this controller only owns the message state so headless controllers can
// expose and test it. Upstream closes the message on cursor position change,
// blur, model change, dispose or the `leaveEditorMessage` Escape command; the
// controller closes it on content/selection/option changes and the view closes
// it on blur and Escape.

import 'package:flutter/foundation.dart';

import '../textbuffer/position.dart';

/// Upstream `nls.localize('editor.readonly', "Cannot edit in read-only editor")`.
const String kReadOnlyEditorDefaultMessage =
    'Cannot edit in read-only editor';

/// Upstream `nls.localize('editor.simple.readonly', "Cannot edit in read-only input")`.
const String kReadOnlySimpleWidgetDefaultMessage =
    'Cannot edit in read-only input';

/// 1:1-ish `MessageController` state.
///
/// The hosting view renders `message` at `position` while [isVisible] is true.
class MonacoMessageController extends ChangeNotifier {
  String? _message;
  Position? _position;
  bool _visible = false;
  bool _disposed = false;

  /// Whether the inline message is currently shown (`messageVisible`).
  bool get isVisible => _visible;

  /// Text of the currently shown message, or null.
  String? get message => _message;

  /// Model position the message is anchored to (upstream `MessageWidget`
  /// position), or null while hidden.
  Position? get position => _position;

  /// 1:1 `MessageController.showMessage`: shows [message] anchored at
  /// [position], replacing any previous message. Repeated attempts show and
  /// announce the message again, like upstream's `alert()` + new widget.
  void showMessage(String message, Position position) {
    if (_disposed) return;
    _visible = true;
    _message = message;
    _position = position;
    notifyListeners();
  }

  /// 1:1 `MessageController.closeMessage`: hides the message. Idempotent.
  void closeMessage() {
    if (_disposed) return;
    if (!_visible && _message == null) return;
    _visible = false;
    _message = null;
    _position = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
