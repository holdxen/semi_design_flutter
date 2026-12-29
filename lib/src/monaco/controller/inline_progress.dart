// Inline progress for `contrib/inlineProgress`.
//
// Port of VS Code's `InlineProgressManager` / `InlineProgressWidget` state
// machine (src/vs/editor/contrib/inlineProgress/browser/inlineProgress.ts):
//
//   * a progress indicator is shown only after a 500 ms delay
//     (`_showDelay`); a fast operation never flashes the spinner;
//   * each `show` gets an operation id/token; a newer operation replaces the
//     old one, and the old operation's completion only clears the display when
//     it is still the current operation (`_currentOperation === operationId`);
//   * while visible there is an inline placeholder decoration at the anchor
//     position (`inline-progress-widget` after-content decoration) and a
//     clickable widget anchored to it;
//   * clicking the widget cancels the operation through the delegate's
//     `cancel()` callback.
//
// The manager is pure Dart: it owns the timer, the operation state and the
// decoration data. `SemiCodeEditor` subscribes to the manager's listeners and
// renders the decoration through the content-decoration layer while the
// spinner is registered as a real content widget on the editor's
// `ContentWidgetRegistry` (upstream `editor.addContentWidget` in
// `InlineProgressWidget`'s constructor).

import 'dart:async';

import '../textbuffer/position.dart';
import '../textbuffer/range.dart';

/// Upstream `InlineProgressWidget.getId()` base id
/// (`editor.widget.inlineProgressWidget`), suffixed with the manager's
/// `typeId` (`contrib/inlineProgress/browser/inlineProgress.ts`).
const String inlineProgressWidgetBaseId = 'editor.widget.inlineProgressWidget';

/// Upstream `InlineProgressWidget.getId()`: `baseId + '.' + typeId`.
String inlineProgressWidgetId(String typeId) =>
    '$inlineProgressWidgetBaseId.$typeId';

/// The widget's height, upstream `updateSize` uses the editor's
/// `EditorOption.lineHeight` (already zoom-scaled by the editor options).
double inlineProgressWidgetHeight(double lineHeight) => lineHeight;

/// The widget's width, upstream `updateSize`: `ceil(0.8 * lineHeight)`.
double inlineProgressWidgetWidth(double lineHeight) =>
    (0.8 * lineHeight).ceilToDouble();

/// The spinner's codicon size: upstream `.inline-progress-widget .icon`
/// (`font-size: 80%`) and its hover rule (`font-size: 90%`).
double inlineProgressIconSize(double lineHeight, {bool hovered = false}) =>
    lineHeight * (hovered ? 0.9 : 0.8);

/// The codicon shown while the operation runs (`Codicon.loading` plus the
/// `codicon-modifier-spin` class).
const String inlineProgressCodicon = 'loading';

/// The codicon shown while the pointer hovers the widget. Upstream swaps the
/// `loading` icon for the theme icon `x` (`--vscode-icon-x-content`, the
/// codicon `close`) so the widget reads as a click-to-cancel button.
const String inlineProgressHoverCodicon = 'close';

/// Ids and titles of the managers upstream's built-in contributions create:
/// `dropIntoEditorController.ts` (`_dropProgressManager`,
/// `dropIntoEditorProgress`) and `copyPasteController.ts`
/// (`_pasteProgressManager`, `pasteIntoEditorProgress` / `resolveProcess`).
///
/// Hosts that port those contributions use these to stay on the upstream
/// content-widget ids and messages.
abstract final class BuiltInInlineProgress {
  /// `new InlineProgressManager('dropIntoEditor', editor, ...)`.
  static const String dropIntoEditorId = 'dropIntoEditor';

  /// `localize('dropIntoEditorProgress', "Running drop handlers. Click to
  /// cancel")`.
  static const String dropIntoEditorTitle =
      'Running drop handlers. Click to cancel';

  /// `new InlineProgressManager('pasteIntoEditor', editor, ...)`.
  static const String pasteIntoEditorId = 'pasteIntoEditor';

  /// `localize('pasteIntoEditorProgress', "Running paste handlers. Click to
  /// cancel and do basic paste")`.
  static const String pasteIntoEditorTitle =
      'Running paste handlers. Click to cancel and do basic paste';

  /// `localize('resolveProcess', "Resolving paste edit for '{0}'. Click to
  /// cancel", edit.title)`.
  static String resolvePasteEditTitle(String editTitle) =>
      "Resolving paste edit for '$editTitle'. Click to cancel";
}

/// The inline placeholder decoration shown while progress is visible.
///
/// Upstream sets an empty range decoration at the anchor with the
/// `inline-editor-progress-decoration` inline class, which reserves a 1em-wide
/// slot after the position. The progress widget is anchored to the same start
/// position.
class InlineProgressDecoration {
  const InlineProgressDecoration({required this.range});

  final Range range;

  @override
  String toString() => 'InlineProgressDecoration($range)';
}

/// A single `show` call: the operation id/token plus its anchor and title.
///
/// Mirrors upstream's `_operationIdPool` counter and the `range` / `title` /
/// `delegate` captured by the delayed timer. [cancel] cancels this operation
/// only while it is still the manager's current operation.
class InlineProgressOperation {
  InlineProgressOperation._({
    required this.id,
    required this.managerId,
    required this.position,
    required this.title,
    this.onCancel,
  }) : range = Range.fromPositions(position);

  /// Monotonic id from the manager's operation pool (upstream
  /// `_operationIdPool`).
  final int id;

  /// Id of the manager that owns this operation (upstream `typeId`).
  final String managerId;

  /// Anchor position passed to `show`.
  final Position position;

  /// Tooltip/title shown on the widget (upstream `domNode.title`).
  final String title;

  /// The empty range decoration anchored at [position].
  final Range range;

  /// Per-operation cancel callback. Overrides the manager's `onCancel`.
  final void Function()? onCancel;

  InlineProgressManager? _manager;
  bool _visible = false;
  bool _cancelled = false;

  /// True once the show delay elapsed and the widget/decoration are displayed.
  bool get isVisible => _visible;

  /// True while this is the manager's current operation (shown or pending).
  bool get isActive => _manager?._current == this;

  /// True after [cancel] ran for this operation.
  bool get isCancelled => _cancelled;

  /// Upstream content-widget id of this operation's widget:
  /// `InlineProgressWidget.getId()` = `editor.widget.inlineProgressWidget.<id>`.
  String get contentWidgetId => inlineProgressWidgetId(managerId);

  /// The inline placeholder decoration while visible; null otherwise.
  InlineProgressDecoration? get decoration =>
      _visible ? InlineProgressDecoration(range: range) : null;

  /// Cancels this operation if it is still current. Returns whether the
  /// operation was cancelled.
  bool cancel() => _manager?.cancel(this) ?? false;

  @override
  String toString() =>
      'InlineProgressOperation($id, ${title.isEmpty ? '<untitled>' : title}, '
      'position: $position, visible: $_visible)';
}

/// Mirrors upstream `InlineProgressManager`.
///
/// One manager is normally created per feature (for example rename or
/// format) with a stable [id]; the editor renders at most one progress widget
/// per manager. Hosts pass the managers to `SemiCodeEditor`.
class InlineProgressManager {
  InlineProgressManager({
    required this.id,
    this.showDelay = const Duration(milliseconds: 500),
    this.onCancel,
    this.onDispose,
  });

  /// The manager upstream `DropIntoEditorController` creates
  /// (`new InlineProgressManager('dropIntoEditor', editor, ...)`).
  InlineProgressManager.dropIntoEditor({
    Duration showDelay = const Duration(milliseconds: 500),
  }) : this(id: BuiltInInlineProgress.dropIntoEditorId, showDelay: showDelay);

  /// The manager upstream `CopyPasteController` creates
  /// (`new InlineProgressManager('pasteIntoEditor', editor, ...)`).
  InlineProgressManager.pasteIntoEditor({
    Duration showDelay = const Duration(milliseconds: 500),
  }) : this(
         id: BuiltInInlineProgress.pasteIntoEditorId,
         showDelay: showDelay,
       );

  /// Widget/type id; upstream `InlineProgressWidget.getId()` is
  /// `editor.widget.inlineProgressWidget.<id>`.
  final String id;

  /// Delay before the progress widget is shown (upstream `_showDelay = 500`).
  final Duration showDelay;

  /// Default cancel callback invoked with the operation when it is cancelled
  /// and the operation itself has no `onCancel`.
  void Function(InlineProgressOperation operation)? onCancel;

  /// Invoked once when the manager is disposed.
  void Function()? onDispose;

  int _operationIdPool = 0;
  InlineProgressOperation? _current;
  Timer? _showTimer;
  bool _disposed = false;
  final List<void Function()> _listeners = <void Function()>[];

  /// The current operation (shown or still waiting for the show delay).
  InlineProgressOperation? get current => _current;

  /// Upstream content-widget id of the progress widget this manager renders
  /// (`editor.widget.inlineProgressWidget.<id>`).
  String get contentWidgetId => inlineProgressWidgetId(id);

  /// True once the current operation passed the show delay and is displayed.
  bool get isShowing => _current?.isVisible ?? false;

  /// The active placeholder decoration, or null while hidden/pending.
  InlineProgressDecoration? get decoration =>
      isShowing ? _current!.decoration : null;

  /// Starts a progress operation and returns its token.
  ///
  /// Any previous operation is replaced immediately (without calling its
  /// cancel callback, like upstream `clear()`); its pending timer is cancelled.
  /// [delayOverride] replaces [showDelay] for this operation (upstream
  /// `delayOverride` ms).
  InlineProgressOperation show({
    required Position position,
    required String title,
    void Function()? onCancel,
    Duration? delayOverride,
  }) {
    _checkNotDisposed();
    final InlineProgressOperation operation = InlineProgressOperation._(
      id: _operationIdPool++,
      managerId: id,
      position: position,
      title: title,
      onCancel: onCancel,
    ).._manager = this;
    _clear();
    _current = operation;
    final Duration delay = delayOverride ?? showDelay;
    _showTimer = Timer(delay, () {
      _showTimer = null;
      if (_disposed || !identical(_current, operation)) return;
      operation._visible = true;
      _notify();
    });
    _notify();
    return operation;
  }

  /// Upstream `showWhile`: shows progress while [future] is pending and clears
  /// it when the future settles, as long as this operation is still current.
  ///
  /// A fast future (settling before the show delay) never shows the widget.
  /// If the operation was cancelled, superseded or the manager disposed, the
  /// completion does not touch the newer state.
  Future<R> showWhile<R>({
    required Position position,
    required String title,
    required Future<R> future,
    void Function()? onCancel,
    Duration? delayOverride,
  }) async {
    final InlineProgressOperation operation = show(
      position: position,
      title: title,
      onCancel: onCancel,
      delayOverride: delayOverride,
    );
    try {
      return await future;
    } finally {
      if (identical(_current, operation)) {
        _clear();
        if (!_disposed) _notify();
      }
    }
  }

  /// Cancels [operation] (or the current operation when omitted).
  ///
  /// Mirrors the widget click path: the inline decoration/widget is cleared
  /// immediately and the operation's `onCancel` callback (or the manager's
  /// fallback) runs once. A stale token that is no longer current is a no-op.
  /// Returns whether an operation was cancelled.
  bool cancel([InlineProgressOperation? operation]) {
    if (_disposed) return false;
    final InlineProgressOperation? current = _current;
    if (current == null) return false;
    if (operation != null && !identical(operation, current)) return false;
    current._cancelled = true;
    _clear();
    final void Function()? callback = current.onCancel;
    _notify();
    if (callback != null) {
      callback();
    } else {
      onCancel?.call(current);
    }
    return true;
  }

  /// Upstream `clear`: hides the widget/decoration and cancels any pending
  /// show timer without invoking the cancel callback.
  void clear() {
    if (_disposed) return;
    if (_current == null && _showTimer == null) return;
    _clear();
    _notify();
  }

  void addListener(void Function() listener) => _listeners.add(listener);

  void removeListener(void Function() listener) => _listeners.remove(listener);

  /// Clears the display/timer and invokes [onDispose]. As upstream, disposing
  /// the manager does not cancel the host's in-flight operation (no `onCancel`
  /// call), so the caller stays responsible for its future.
  void dispose() {
    if (_disposed) return;
    _clear();
    _disposed = true;
    // Let views drop the widget/decoration before the listener list is
    // released (a manager can be disposed while its spinner is visible).
    _notify();
    _listeners.clear();
    onDispose?.call();
  }

  void _checkNotDisposed() {
    if (_disposed) {
      throw StateError('InlineProgressManager($id) has been disposed.');
    }
  }

  void _clear() {
    _showTimer?.cancel();
    _showTimer = null;
    final InlineProgressOperation? operation = _current;
    if (operation != null) {
      operation._visible = false;
      operation._manager = null;
    }
    _current = null;
  }

  void _notify() {
    for (final void Function() listener in List<void Function()>.of(
      _listeners,
    )) {
      listener();
    }
  }
}
