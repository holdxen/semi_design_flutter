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
  /// `ClickLinkOptions`; the port does not wire middle-click actions
  /// (`options_registry.dart`: `mouseMiddleClickAction` explicit exception).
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
}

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
