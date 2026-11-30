// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/goto_symbol/browser/link/clickLinkGesture.ts
// (236 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../../base/common/event.dart' show Emitter, Event;
import '../../../../../base/common/key_codes.dart' show KeyCode;
import '../../../../../base/common/lifecycle.dart' show Disposable;
import '../../../../../base/common/platform.dart' show isMacintosh;
import '../../../../common/config/editor_options.dart' show EditorOption;

/// 1:1: `export type MouseMiddleClickAction` (string union -> const class).
class MouseMiddleClickAction {
  const MouseMiddleClickAction._();
  static const String defaultValue = 'default';
  static const String openLink = 'openLink';
  static const String ctrlLeftClick = 'ctrlLeftClick';
}

/// 1:1: `export type TriggerModifier`.
typedef TriggerModifier = String;

bool _hasModifier(Object e, String modifier) {
  switch (modifier) {
    case 'ctrlKey':
      return (e as dynamic).ctrlKey == true;
    case 'shiftKey':
      return (e as dynamic).shiftKey == true;
    case 'altKey':
      return (e as dynamic).altKey == true;
    case 'metaKey':
      return (e as dynamic).metaKey == true;
  }
  return false;
}

int _defaultExtractLineNumber(ClickLinkMouseEvent e) {
  final Object? pos = (e.target as dynamic).position;
  return pos == null ? 0 : (pos as dynamic).lineNumber as int;
}

/// 1:1: `export class ClickLinkMouseEvent`.
class ClickLinkMouseEvent {
  ClickLinkMouseEvent(Object source, ClickLinkOptions opts)
      : target = (source as dynamic).target,
        isLeftClick = (source as dynamic).event.leftButton,
        isMiddleClick = (source as dynamic).event.middleButton,
        isRightClick = (source as dynamic).event.rightButton,
        mouseMiddleClickAction = opts.mouseMiddleClickAction,
        hasTriggerModifier =
            _hasModifier((source as dynamic).event, opts.triggerModifier),
        hasSideBySideModifier = _hasModifier(
            (source as dynamic).event, opts.triggerSideBySideModifier),
        isNoneOrSingleMouseDown = ((source as dynamic).event.detail <= 1) {
    if (isMiddleClick && opts.mouseMiddleClickAction ==
        MouseMiddleClickAction.ctrlLeftClick) {
      isMiddleClick = false;
      isLeftClick = true;
      hasTriggerModifier = true;
    }
  }

  final Object target;
  bool hasTriggerModifier;
  final bool hasSideBySideModifier;
  final bool isNoneOrSingleMouseDown;
  bool isLeftClick;
  bool isMiddleClick;
  final bool isRightClick;
  final String mouseMiddleClickAction;
}

/// 1:1: `export class ClickLinkKeyboardEvent`.
class ClickLinkKeyboardEvent {
  ClickLinkKeyboardEvent(Object source, ClickLinkOptions opts)
      : keyCodeIsTriggerKey = (source as dynamic).keyCode == opts.triggerKey,
        keyCodeIsSideBySideKey =
            (source as dynamic).keyCode == opts.triggerSideBySideKey,
        hasTriggerModifier =
            _hasModifier(source, opts.triggerModifier);

  final bool keyCodeIsTriggerKey;
  final bool keyCodeIsSideBySideKey;
  final bool hasTriggerModifier;
}

/// 1:1: `export class ClickLinkOptions`.
class ClickLinkOptions {
  ClickLinkOptions(
    this.triggerKey,
    this.triggerModifier,
    this.triggerSideBySideKey,
    this.triggerSideBySideModifier,
    this.mouseMiddleClickAction,
  );

  final int triggerKey;
  final String triggerModifier;
  final int triggerSideBySideKey;
  final String triggerSideBySideModifier;
  final String mouseMiddleClickAction;

  bool equals(ClickLinkOptions other) =>
      triggerKey == other.triggerKey &&
      triggerModifier == other.triggerModifier &&
      triggerSideBySideKey == other.triggerSideBySideKey &&
      triggerSideBySideModifier == other.triggerSideBySideModifier &&
      mouseMiddleClickAction == other.mouseMiddleClickAction;
}

ClickLinkOptions _createOptions(String multiCursorModifier, String action) {
  if (multiCursorModifier == 'altKey') {
    if (isMacintosh) {
      return ClickLinkOptions(KeyCode.Meta, 'metaKey', KeyCode.Alt, 'altKey', action);
    }
    return ClickLinkOptions(KeyCode.Ctrl, 'ctrlKey', KeyCode.Alt, 'altKey', action);
  }
  if (isMacintosh) {
    return ClickLinkOptions(KeyCode.Alt, 'altKey', KeyCode.Meta, 'metaKey', action);
  }
  return ClickLinkOptions(KeyCode.Alt, 'altKey', KeyCode.Ctrl, 'ctrlKey', action);
}

/// 1:1: `export class ClickLinkGesture`.
class ClickLinkGesture extends Disposable {
  ClickLinkGesture(Object editor, [Object? opts])
      :         _extractLineNumberFromMouseEvent = opts == null
            ? _defaultExtractLineNumber
            : (opts as dynamic).extractLineNumberFromMouseEvent as int Function(ClickLinkMouseEvent),
        _opts = _createOptions(
          (editor as dynamic).getOption(EditorOption.multiCursorModifier) as String,
          (editor as dynamic).getOption(EditorOption.mouseMiddleClickAction) as String,
        ) {
    final Emitter<List<Object?>> onMouseMoveOrRelevantKeyDownEmitter =
        register(Emitter<List<Object?>>());
    onMouseMoveOrRelevantKeyDown = onMouseMoveOrRelevantKeyDownEmitter.event;
    _onMouseMoveOrRelevantKeyDown = onMouseMoveOrRelevantKeyDownEmitter;

    final Emitter<ClickLinkMouseEvent> onExecuteEmitter =
        register(Emitter<ClickLinkMouseEvent>());
    onExecute = onExecuteEmitter.event;
    _onExecute = onExecuteEmitter;

    final Emitter<Object?> onCancelEmitter = register(Emitter<Object?>());
    onCancel = onCancelEmitter.event;
    _onCancel = onCancelEmitter;

    _lastMouseMoveEvent = null;
    _hasTriggerKeyOnMouseDown = false;
    _lineNumberOnMouseDown = 0;

    register((editor as dynamic).onDidChangeConfiguration((Object e) {
      if ((e as dynamic).hasChanged(EditorOption.multiCursorModifier) ||
          (e as dynamic).hasChanged(EditorOption.mouseMiddleClickAction)) {
        final ClickLinkOptions newOpts = _createOptions(
          (editor as dynamic).getOption(EditorOption.multiCursorModifier) as String,
          (editor as dynamic).getOption(EditorOption.mouseMiddleClickAction) as String,
        );
        if (_opts.equals(newOpts)) return;
        _opts = newOpts;
        _lastMouseMoveEvent = null;
        _hasTriggerKeyOnMouseDown = false;
        _lineNumberOnMouseDown = 0;
        _onCancel.fire(null);
      }
    }));
    register((editor as dynamic).onMouseMove((Object e) =>
        _onEditorMouseMove(ClickLinkMouseEvent(e, _opts))));
    register((editor as dynamic).onMouseDown((Object e) =>
        _onEditorMouseDown(ClickLinkMouseEvent(e, _opts))));
    register((editor as dynamic).onMouseUp((Object e) =>
        _onEditorMouseUp(ClickLinkMouseEvent(e, _opts))));
    register((editor as dynamic).onKeyDown((Object e) =>
        _onEditorKeyDown(ClickLinkKeyboardEvent(e, _opts))));
    register((editor as dynamic).onKeyUp((Object e) =>
        _onEditorKeyUp(ClickLinkKeyboardEvent(e, _opts))));
    register((editor as dynamic).onMouseDrag(() => _resetHandler()));
    register((editor as dynamic).onDidChangeCursorSelection((Object e) =>
        _onDidChangeCursorSelection(e)));
    register((editor as dynamic).onDidChangeModel((Object e) => _resetHandler()));
    register((editor as dynamic).onDidChangeModelContent(() => _resetHandler()));
    register((editor as dynamic).onDidScrollChange((Object e) {
      if ((e as dynamic).scrollTopChanged || (e as dynamic).scrollLeftChanged) {
        _resetHandler();
      }
    }));
  }

  final int Function(ClickLinkMouseEvent) _extractLineNumberFromMouseEvent;
  ClickLinkOptions _opts;
  ClickLinkMouseEvent? _lastMouseMoveEvent;
  bool _hasTriggerKeyOnMouseDown = false;
  int _lineNumberOnMouseDown = 0;

  late final Emitter<List<Object?>> _onMouseMoveOrRelevantKeyDown;
  late final Event<List<Object?>> onMouseMoveOrRelevantKeyDown;
  late final Emitter<ClickLinkMouseEvent> _onExecute;
  late final Event<ClickLinkMouseEvent> onExecute;
  late final Emitter<Object?> _onCancel;
  late final Event<Object?> onCancel;

  void _onDidChangeCursorSelection(Object e) {
    final Object? selection = (e as dynamic).selection;
    if (selection != null &&
        (selection as dynamic).startColumn != (selection as dynamic).endColumn) {
      _resetHandler();
    }
  }

  void _onEditorMouseMove(ClickLinkMouseEvent mouseEvent) {
    _lastMouseMoveEvent = mouseEvent;
    _onMouseMoveOrRelevantKeyDown.fire(<Object?>[mouseEvent, null]);
  }

  void _onEditorMouseDown(ClickLinkMouseEvent mouseEvent) {
    _hasTriggerKeyOnMouseDown = mouseEvent.hasTriggerModifier;
    _lineNumberOnMouseDown = _extractLineNumberFromMouseEvent(mouseEvent);
  }

  void _onEditorMouseUp(ClickLinkMouseEvent mouseEvent) {
    final int currentLineNumber = _extractLineNumberFromMouseEvent(mouseEvent);
    final bool lineNumbersCorrect =
        _lineNumberOnMouseDown != 0 && _lineNumberOnMouseDown == currentLineNumber;
    if (lineNumbersCorrect &&
        (_hasTriggerKeyOnMouseDown ||
            (mouseEvent.isMiddleClick &&
                mouseEvent.mouseMiddleClickAction ==
                    MouseMiddleClickAction.openLink))) {
      _onExecute.fire(mouseEvent);
    }
  }

  void _onEditorKeyDown(ClickLinkKeyboardEvent e) {
    if (_lastMouseMoveEvent != null &&
        (e.keyCodeIsTriggerKey ||
            (e.keyCodeIsSideBySideKey && e.hasTriggerModifier))) {
      _onMouseMoveOrRelevantKeyDown.fire(<Object?>[_lastMouseMoveEvent, e]);
    } else if (e.hasTriggerModifier) {
      _onCancel.fire(null);
    }
  }

  void _onEditorKeyUp(ClickLinkKeyboardEvent e) {
    if (e.keyCodeIsTriggerKey) {
      _onCancel.fire(null);
    }
  }

  void _resetHandler() {
    _lastMouseMoveEvent = null;
    _hasTriggerKeyOnMouseDown = false;
    _onCancel.fire(null);
  }
}
