// Upstream-derived port of `ClickLinkGesture`'s modifier selection and the
// `cmd/ctrl` vs `option/alt` key hint labels.
//
// Reference (`bfbf12b35b9` = VS Code 1.148.0):
//  * `src/vs/editor/contrib/gotoSymbol/browser/link/clickLinkGesture.ts`
//    - `hasModifier` (:15-17) reads the event's `ctrlKey` / `shiftKey` /
//      `altKey` / `metaKey` flag for the selected modifier;
//    - `TriggerModifier = 'ctrlKey' | 'shiftKey' | 'altKey' | 'metaKey'`
//      (:68);
//    - `ClickLinkOptions` (:70-99) carries `triggerKey`, `triggerModifier`,
//      `triggerSideBySideKey`, `triggerSideBySideModifier` and
//      `mouseMiddleClickAction`;
//    - `createOptions` (:101-113) is STRICT per platform:
//        altKey  -> Mac: trigger Meta/metaKey, side Alt/altKey;
//                   non-Mac: trigger Ctrl/ctrlKey, side Alt/altKey;
//        ctrlKey or metaKey -> Mac: trigger Alt/altKey, side Meta/metaKey;
//                   non-Mac: trigger Alt/altKey, side Ctrl/ctrlKey.
//  * `src/vs/editor/common/config/editorOptions.ts:3723-3727`
//    (`_multiCursorModifierFromString`): the public `ctrlCmd` option value
//    normalizes to `'metaKey'` on macOS and `'ctrlKey'` elsewhere; `'alt'`
//    normalizes to `'altKey'`. The port's `MonacoMultiCursorModifier` enum
//    keeps the raw public values `{altKey, ctrlCmd}`.
//  * `src/vs/editor/contrib/links/browser/links.ts:363-378`
//    (`getHoverMessage`) and `inlayHintsHover.ts:121-126`: the key hint is
//    `useMetaKey = multiCursorModifier === 'altKey'`, then `cmd + click` /
//    `ctrl + click` (meta) or `option + click` / `alt + click` (alt).
//
// NOTE: this is intentionally NOT the `hoverUtils.isTriggerModifierPressed`
// logic (`contrib/hover/browser/hoverUtils.ts:51-62`), which accepts Ctrl OR
// Cmd for `altKey` regardless of platform for `editor.hover.enabled:
// 'onKeyboardModifier'`. Hover's shouldShowHover path keeps that behaviour.
//
// Platform: upstream `platform.isMacintosh` is darwin only
// (`base/common/platform.ts:78,104,148`); call sites pass
// `isMacintosh: defaultTargetPlatform == TargetPlatform.macOS` (or the port's
// `currentMonacoOperatingSystem() == MonacoOperatingSystem.mac`, which maps
// only `TargetPlatform.macOS` to mac, `input/flutter_keymap.dart:11-24`).

import 'package:flutter/services.dart' show LogicalKeyboardKey;

import '../controller/editor_options.dart' show MonacoMultiCursorModifier;

/// Upstream `TriggerModifier = 'ctrlKey' | 'shiftKey' | 'altKey' | 'metaKey'`
/// (`clickLinkGesture.ts:68`).
enum TriggerModifier { ctrlKey, shiftKey, altKey, metaKey }

/// Upstream `KeyCode` values used by `ClickLinkGesture.createOptions`
/// (`clickLinkGesture.ts:101-113`): Meta, Ctrl and Alt.
enum ClickLinkKey { meta, ctrl, alt }

/// 1:1 port of `ClickLinkOptions` (`clickLinkGesture.ts:70-99`).
class ClickLinkOptions {
  const ClickLinkOptions({
    required this.triggerKey,
    required this.triggerModifier,
    required this.triggerSideBySideKey,
    required this.triggerSideBySideModifier,
    this.mouseMiddleClickAction = 'default',
  });

  final ClickLinkKey triggerKey;
  final TriggerModifier triggerModifier;
  final ClickLinkKey triggerSideBySideKey;
  final TriggerModifier triggerSideBySideModifier;

  /// Upstream `MouseMiddleClickAction = 'default' | 'openLink' |
  /// 'ctrlLeftClick'` (`editorOptions.ts:7102`). Carried through like
  /// `ClickLinkOptions` and consumed by [ClickLinkMouseEvent] /
  /// [ClickLinkGestureState] exactly like `clickLinkGesture.ts:39-47,206`.
  final String mouseMiddleClickAction;

  /// `ClickLinkMouseEvent.hasTriggerModifier` /
  /// `ClickLinkKeyboardEvent.hasTriggerModifier`
  /// (`clickLinkGesture.ts:15-17,42,65`).
  bool triggerModifierPressed(Set<LogicalKeyboardKey> pressed) =>
      clickLinkModifierPressed(triggerModifier, pressed);

  /// `ClickLinkMouseEvent.hasSideBySideModifier`
  /// (`clickLinkGesture.ts:15-17,48`).
  bool sideBySideModifierPressed(Set<LogicalKeyboardKey> pressed) =>
      clickLinkModifierPressed(triggerSideBySideModifier, pressed);

  /// `ClickLinkKeyboardEvent.keyCodeIsTriggerKey`
  /// (`clickLinkGesture.ts:56-66`: `source.keyCode === opts.triggerKey`).
  bool isTriggerKey(LogicalKeyboardKey key) =>
      clickLinkKeyPressed(triggerKey, key);

  /// `ClickLinkKeyboardEvent.keyCodeIsSideBySideKey`
  /// (`clickLinkGesture.ts:56-66`: `source.keyCode === opts.triggerKey`).
  bool isSideBySideKey(LogicalKeyboardKey key) =>
      clickLinkKeyPressed(triggerSideBySideKey, key);

  /// Upstream `ClickLinkOptions.equals` (`clickLinkGesture.ts:90-98`).
  bool equals(ClickLinkOptions other) =>
      triggerKey == other.triggerKey &&
      triggerModifier == other.triggerModifier &&
      triggerSideBySideKey == other.triggerSideBySideKey &&
      triggerSideBySideModifier == other.triggerSideBySideModifier &&
      mouseMiddleClickAction == other.mouseMiddleClickAction;
}

/// 1:1 port of `ClickLinkMouseEvent` (`clickLinkGesture.ts:22-51`) plus the
/// line number `_extractLineNumberFromMouseEvent` yields for it
/// (`clickLinkGesture.ts:145`: `target.position ? target.position.lineNumber
/// : 0`).
class ClickLinkMouseEvent {
  const ClickLinkMouseEvent({
    required this.hasTriggerModifier,
    required this.hasSideBySideModifier,
    required this.isNoneOrSingleMouseDown,
    required this.isLeftClick,
    required this.isMiddleClick,
    required this.isRightClick,
    required this.mouseMiddleClickAction,
    required this.lineNumber,
  });

  /// Mirrors `new ClickLinkMouseEvent(source, opts)`
  /// (`clickLinkGesture.ts:34-50`):
  ///  - `isLeftClick`/`isMiddleClick`/`isRightClick` come from the mouse
  ///    event's `leftButton`/`middleButton`/`rightButton`;
  ///  - `isMiddleClick && opts.mouseMiddleClickAction === 'ctrlLeftClick'`
  ///    redirects a middle click to a left click with `hasTriggerModifier`
  ///    forced true (`:42-47`);
  ///  - `hasSideBySideModifier` and `isNoneOrSingleMouseDown` follow `:48-49`.
  factory ClickLinkMouseEvent.fromMouse({
    required ClickLinkOptions options,
    required bool leftButton,
    required bool middleButton,
    required bool rightButton,
    required bool triggerModifierPressed,
    required bool sideBySideModifierPressed,
    int detail = 1,
    int lineNumber = 0,
  }) {
    bool isLeft = leftButton;
    bool isMiddle = middleButton;
    bool hasTrigger = triggerModifierPressed;
    final String action = options.mouseMiddleClickAction;
    if (isMiddle && action == 'ctrlLeftClick') {
      // Redirect middle click to left click with modifier
      isMiddle = false;
      isLeft = true;
      hasTrigger = true;
    }
    return ClickLinkMouseEvent(
      hasTriggerModifier: hasTrigger,
      hasSideBySideModifier: sideBySideModifierPressed,
      isNoneOrSingleMouseDown: detail <= 1,
      isLeftClick: isLeft,
      isMiddleClick: isMiddle,
      isRightClick: rightButton,
      mouseMiddleClickAction: action,
      lineNumber: lineNumber,
    );
  }

  /// `ClickLinkMouseEvent.hasTriggerModifier` (`clickLinkGesture.ts:25,40,46`).
  final bool hasTriggerModifier;

  /// `ClickLinkMouseEvent.hasSideBySideModifier` (`clickLinkGesture.ts:26,48`).
  final bool hasSideBySideModifier;

  /// `(source.event.detail <= 1)` (`clickLinkGesture.ts:27,49`).
  final bool isNoneOrSingleMouseDown;

  /// `source.event.leftButton` (`clickLinkGesture.ts:28,36`), after the
  /// `ctrlLeftClick` redirect (`:45`).
  final bool isLeftClick;

  /// `source.event.middleButton` (`clickLinkGesture.ts:29,37`), false after
  /// the `ctrlLeftClick` redirect (`:44`).
  final bool isMiddleClick;

  /// `source.event.rightButton` (`clickLinkGesture.ts:30,38`).
  final bool isRightClick;

  /// `opts.mouseMiddleClickAction` (`clickLinkGesture.ts:32,39`).
  final String mouseMiddleClickAction;

  /// `_extractLineNumberFromMouseEvent`
  /// (`clickLinkGesture.ts:145`): target position line, or `0`.
  final int lineNumber;
}

/// 1:1 port of `ClickLinkKeyboardEvent` (`clickLinkGesture.ts:56-67`).
class ClickLinkKeyboardEvent {
  const ClickLinkKeyboardEvent({
    required this.keyCodeIsTriggerKey,
    required this.keyCodeIsSideBySideKey,
    required this.hasTriggerModifier,
  });

  /// Mirrors `new ClickLinkKeyboardEvent(source, opts)`: key equality with
  /// `opts.triggerKey` / `opts.triggerSideBySideKey` and the modifier flag
  /// from the event (`clickLinkGesture.ts:62-66`).
  factory ClickLinkKeyboardEvent.fromKey({
    required ClickLinkOptions options,
    required LogicalKeyboardKey key,
    required Set<LogicalKeyboardKey> pressed,
  }) => ClickLinkKeyboardEvent(
    keyCodeIsTriggerKey: options.isTriggerKey(key),
    keyCodeIsSideBySideKey: options.isSideBySideKey(key),
    hasTriggerModifier: options.triggerModifierPressed(pressed),
  );

  /// `source.keyCode === opts.triggerKey` (`clickLinkGesture.ts:58,63`).
  final bool keyCodeIsTriggerKey;

  /// `source.keyCode === opts.triggerSideBySideKey` (`clickLinkGesture.ts:59,64`).
  final bool keyCodeIsSideBySideKey;

  /// `hasModifier(source, opts.triggerModifier)` (`clickLinkGesture.ts:60,65`).
  final bool hasTriggerModifier;
}

/// Outcome of `ClickLinkGesture._onEditorKeyDown` (`clickLinkGesture.ts:211-223`).
class ClickLinkKeyDownOutcome {
  const ClickLinkKeyDownOutcome._({
    this.lastMouseMoveEvent,
    this.keyboardEvent,
    this.cancel = false,
  });

  /// `this._onMouseMoveOrRelevantKeyDown.fire([this._lastMouseMoveEvent, e])`
  /// (`clickLinkGesture.ts:219`).
  const ClickLinkKeyDownOutcome.fireMouseMoveOrRelevantKeyDown(
    ClickLinkMouseEvent lastMouseMoveEvent,
    ClickLinkKeyboardEvent keyboardEvent,
  ) : this._(
        lastMouseMoveEvent: lastMouseMoveEvent,
        keyboardEvent: keyboardEvent,
      );

  /// `this._onCancel.fire()` (`clickLinkGesture.ts:221`).
  const ClickLinkKeyDownOutcome.cancel() : this._(cancel: true);

  /// Neither branch of `_onEditorKeyDown` matched (`clickLinkGesture.ts:212-222`).
  const ClickLinkKeyDownOutcome.none() : this._();

  final ClickLinkMouseEvent? lastMouseMoveEvent;
  final ClickLinkKeyboardEvent? keyboardEvent;
  final bool cancel;

  bool get firesMouseMoveOrRelevantKeyDown => lastMouseMoveEvent != null;
}

/// 1:1 port of the state machine of `ClickLinkGesture`
/// (`clickLinkGesture.ts:122-235`), minus the emitters:
///  - [`onMouseMove`] stores `_lastMouseMoveEvent` (`:188-192`);
///  - [`onMouseDown`] captures `_hasTriggerKeyOnMouseDown` and
///    `_lineNumberOnMouseDown` (`:194-201`);
///  - [`onMouseUp`] returns the mouse event when `onExecute` would fire
///    (`:203-209`);
///  - [`onKeyDown`] returns the `onMouseMoveOrRelevantKeyDown` payload or the
///    `onCancel` outcome (`:211-223`);
///  - [`onKeyUp`] returns whether `onCancel` fires for a trigger-key release
///    (`:225-229`);
///  - [`reset`] mirrors `_resetHandler` (`:231-235`);
///  - [`setOptions`] mirrors the configuration-change listener (`:152-164`).
class ClickLinkGestureState {
  ClickLinkGestureState({ClickLinkOptions options = defaultClickLinkOptions})
    : _opts = options;

  ClickLinkOptions _opts;
  ClickLinkMouseEvent? _lastMouseMoveEvent;
  bool _hasTriggerKeyOnMouseDown = false;
  int _lineNumberOnMouseDown = 0;

  ClickLinkOptions get options => _opts;
  ClickLinkMouseEvent? get lastMouseMoveEvent => _lastMouseMoveEvent;
  bool get hasTriggerKeyOnMouseDown => _hasTriggerKeyOnMouseDown;
  int get lineNumberOnMouseDown => _lineNumberOnMouseDown;

  /// `onDidChangeConfiguration` (`clickLinkGesture.ts:152-164`): when
  /// `multiCursorModifier` or `mouseMiddleClickAction` changed the options,
  /// reset the gesture state and fire `onCancel`. Returns true when `onCancel`
  /// fires (the new options differ from the current ones).
  bool setOptions(ClickLinkOptions newOptions) {
    if (_opts.equals(newOptions)) return false;
    _opts = newOptions;
    _lastMouseMoveEvent = null;
    _hasTriggerKeyOnMouseDown = false;
    _lineNumberOnMouseDown = 0;
    return true;
  }

  /// `_onEditorMouseMove` (`clickLinkGesture.ts:188-192`): stores the event and
  /// would fire `onMouseMoveOrRelevantKeyDown([mouseEvent, null])`.
  void onMouseMove(ClickLinkMouseEvent mouseEvent) {
    _lastMouseMoveEvent = mouseEvent;
  }

  /// `_onEditorMouseDown` (`clickLinkGesture.ts:194-201`).
  void onMouseDown(ClickLinkMouseEvent mouseEvent) {
    _hasTriggerKeyOnMouseDown = mouseEvent.hasTriggerModifier;
    _lineNumberOnMouseDown = mouseEvent.lineNumber;
  }

  /// `_onEditorMouseUp` (`clickLinkGesture.ts:203-209`): returns the event when
  /// `onExecute` fires, else null.
  ClickLinkMouseEvent? onMouseUp(ClickLinkMouseEvent mouseEvent) {
    final int currentLineNumber = mouseEvent.lineNumber;
    final bool lineNumbersCorrect =
        _lineNumberOnMouseDown != 0 &&
        _lineNumberOnMouseDown == currentLineNumber;
    if (lineNumbersCorrect &&
        (_hasTriggerKeyOnMouseDown ||
            (mouseEvent.isMiddleClick &&
                mouseEvent.mouseMiddleClickAction == 'openLink'))) {
      return mouseEvent;
    }
    return null;
  }

  /// `_onEditorKeyDown` (`clickLinkGesture.ts:211-223`).
  ClickLinkKeyDownOutcome onKeyDown(ClickLinkKeyboardEvent e) {
    final ClickLinkMouseEvent? last = _lastMouseMoveEvent;
    if (last != null &&
        (e.keyCodeIsTriggerKey ||
            (e.keyCodeIsSideBySideKey && e.hasTriggerModifier))) {
      return ClickLinkKeyDownOutcome.fireMouseMoveOrRelevantKeyDown(last, e);
    } else if (e.hasTriggerModifier) {
      return const ClickLinkKeyDownOutcome.cancel();
    }
    return const ClickLinkKeyDownOutcome.none();
  }

  /// `_onEditorKeyUp` (`clickLinkGesture.ts:225-229`): returns true when
  /// `onCancel` fires.
  bool onKeyUp(ClickLinkKeyboardEvent e) {
    return e.keyCodeIsTriggerKey;
  }

  /// `_resetHandler` (`clickLinkGesture.ts:231-235`). Note the upstream reset
  /// does NOT clear `_lineNumberOnMouseDown`; only `setOptions` does (`:161`).
  void reset() {
    _lastMouseMoveEvent = null;
    _hasTriggerKeyOnMouseDown = false;
  }
}

/// `createOptions` for macOS + `altKey` with the default middle-click action;
/// used only as a convenient default for [ClickLinkGestureState] tests.
const ClickLinkOptions defaultClickLinkOptions = ClickLinkOptions(
  triggerKey: ClickLinkKey.meta,
  triggerModifier: TriggerModifier.metaKey,
  triggerSideBySideKey: ClickLinkKey.alt,
  triggerSideBySideModifier: TriggerModifier.altKey,
);

/// Flutter's `LogicalKeyboardKey` distinguishes left/right modifier keys; the
/// upstream modifier flags are shared, so both sides count as held.
bool clickLinkModifierPressed(
  TriggerModifier modifier,
  Set<LogicalKeyboardKey> pressed,
) {
  bool held(LogicalKeyboardKey left, LogicalKeyboardKey right) =>
      pressed.contains(left) || pressed.contains(right);
  switch (modifier) {
    case TriggerModifier.ctrlKey:
      return held(
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.controlRight,
      );
    case TriggerModifier.shiftKey:
      return held(LogicalKeyboardKey.shiftLeft, LogicalKeyboardKey.shiftRight);
    case TriggerModifier.altKey:
      return held(LogicalKeyboardKey.altLeft, LogicalKeyboardKey.altRight);
    case TriggerModifier.metaKey:
      return held(LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.metaRight);
  }
}

/// Whether [key] is the Flutter logical key for the upstream [ClickLinkKey]
/// (both left/right variants).
bool clickLinkKeyPressed(ClickLinkKey key, LogicalKeyboardKey pressed) {
  switch (key) {
    case ClickLinkKey.meta:
      return pressed == LogicalKeyboardKey.metaLeft ||
          pressed == LogicalKeyboardKey.metaRight;
    case ClickLinkKey.ctrl:
      return pressed == LogicalKeyboardKey.controlLeft ||
          pressed == LogicalKeyboardKey.controlRight;
    case ClickLinkKey.alt:
      return pressed == LogicalKeyboardKey.altLeft ||
          pressed == LogicalKeyboardKey.altRight;
  }
}

/// 1:1 port of `_multiCursorModifierFromString`
/// (`editorOptions.ts:3723-3727`): `'ctrlCmd'` -> `'metaKey'` on macOS and
/// `'ctrlKey'` otherwise; `'alt'` / `altKey` -> `'altKey'`.
String multiCursorModifierFromOption({
  required MonacoMultiCursorModifier multiCursorModifier,
  required bool isMacintosh,
}) {
  if (multiCursorModifier == MonacoMultiCursorModifier.altKey) {
    return 'altKey';
  }
  return isMacintosh ? 'metaKey' : 'ctrlKey';
}

/// 1:1 port of `createOptions` (`clickLinkGesture.ts:101-113`).
///
/// [multiCursorModifier] is the already-normalized upstream option value:
/// `'altKey' | 'ctrlKey' | 'metaKey'`. Other values are rejected like the
/// upstream type contract.
ClickLinkOptions createClickLinkOptions({
  required bool isMacintosh,
  required String multiCursorModifier,
  String mouseMiddleClickAction = 'default',
}) {
  switch (multiCursorModifier) {
    case 'altKey':
      if (isMacintosh) {
        return ClickLinkOptions(
          triggerKey: ClickLinkKey.meta,
          triggerModifier: TriggerModifier.metaKey,
          triggerSideBySideKey: ClickLinkKey.alt,
          triggerSideBySideModifier: TriggerModifier.altKey,
          mouseMiddleClickAction: mouseMiddleClickAction,
        );
      }
      return ClickLinkOptions(
        triggerKey: ClickLinkKey.ctrl,
        triggerModifier: TriggerModifier.ctrlKey,
        triggerSideBySideKey: ClickLinkKey.alt,
        triggerSideBySideModifier: TriggerModifier.altKey,
        mouseMiddleClickAction: mouseMiddleClickAction,
      );
    case 'metaKey':
    case 'ctrlKey':
      if (isMacintosh) {
        return ClickLinkOptions(
          triggerKey: ClickLinkKey.alt,
          triggerModifier: TriggerModifier.altKey,
          triggerSideBySideKey: ClickLinkKey.meta,
          triggerSideBySideModifier: TriggerModifier.metaKey,
          mouseMiddleClickAction: mouseMiddleClickAction,
        );
      }
      return ClickLinkOptions(
        triggerKey: ClickLinkKey.alt,
        triggerModifier: TriggerModifier.altKey,
        triggerSideBySideKey: ClickLinkKey.ctrl,
        triggerSideBySideModifier: TriggerModifier.ctrlKey,
        mouseMiddleClickAction: mouseMiddleClickAction,
      );
    default:
      throw ArgumentError.value(
        multiCursorModifier,
        'multiCursorModifier',
        "Upstream ClickLinkGesture only accepts 'altKey' | 'ctrlKey' | 'metaKey'",
      );
  }
}

/// Port convenience: `ClickLinkGesture.createOptions` applied to the port's
/// raw `MonacoMultiCursorModifier` option ({altKey, ctrlCmd}) after the
/// upstream normalization (`editorOptions.ts:3723-3727`).
ClickLinkOptions clickLinkOptionsFor({
  required MonacoMultiCursorModifier multiCursorModifier,
  required bool isMacintosh,
  String mouseMiddleClickAction = 'default',
}) => createClickLinkOptions(
  isMacintosh: isMacintosh,
  multiCursorModifier: multiCursorModifierFromOption(
    multiCursorModifier: multiCursorModifier,
    isMacintosh: isMacintosh,
  ),
  mouseMiddleClickAction: mouseMiddleClickAction,
);

/// Port convenience: `ClickLinkMouseEvent.hasTriggerModifier` for the port's
/// raw option and a set of currently pressed Flutter logical keys.
bool clickLinkTriggerModifierPressedFor({
  required MonacoMultiCursorModifier multiCursorModifier,
  required bool isMacintosh,
  required Set<LogicalKeyboardKey> pressed,
}) => clickLinkOptionsFor(
  multiCursorModifier: multiCursorModifier,
  isMacintosh: isMacintosh,
).triggerModifierPressed(pressed);

/// Port convenience: `ClickLinkMouseEvent.hasSideBySideModifier`
/// (`clickLinkGesture.ts:48`) for the port's raw option and a set of currently
/// pressed Flutter logical keys.
///
/// Upstream computes it independently of the trigger modifier
/// (`hasModifier(source.event, opts.triggerSideBySideModifier)`); the
/// trigger-modified click gates (`LinkDetector.isEnabled`,
/// `ClickLinkGesture._onEditorMouseUp`) still require `hasTriggerModifier`
/// separately, so a side-only press never activates a link.
bool clickLinkSideBySideModifierPressedFor({
  required MonacoMultiCursorModifier multiCursorModifier,
  required bool isMacintosh,
  required Set<LogicalKeyboardKey> pressed,
}) => clickLinkOptionsFor(
  multiCursorModifier: multiCursorModifier,
  isMacintosh: isMacintosh,
).sideBySideModifierPressed(pressed);

/// 1:1 port of the hover key hint in `getHoverMessage`
/// (`links.ts:363-378`) and `InlayHintsHover.computeAsync`
/// (`inlayHintsHover.ts:121-126`).
///
/// `useMetaKey = multiCursorModifier === 'altKey'`, then `cmd + click` /
/// `ctrl + click` (meta) or `option + click` / `alt + click` (alt).
/// [multiCursorModifier] is the normalized upstream value.
String clickLinkKeyHintLabel({
  required String multiCursorModifier,
  required bool isMacintosh,
}) {
  final bool useMetaKey = multiCursorModifier == 'altKey';
  if (useMetaKey) {
    return isMacintosh ? 'cmd + click' : 'ctrl + click';
  }
  return isMacintosh ? 'option + click' : 'alt + click';
}

/// Port convenience: [clickLinkKeyHintLabel] from the port's raw
/// `MonacoMultiCursorModifier` option.
String clickLinkKeyHintLabelFor({
  required MonacoMultiCursorModifier multiCursorModifier,
  required bool isMacintosh,
}) => clickLinkKeyHintLabel(
  multiCursorModifier: multiCursorModifierFromOption(
    multiCursorModifier: multiCursorModifier,
    isMacintosh: isMacintosh,
  ),
  isMacintosh: isMacintosh,
);
