// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/hover/browser/hoverActions.ts @bfbf12b
// (472 lines, **no DOM references**). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ContentHoverController` (still pending) and the goto-definition
//     contribution are dynamic handles; every action's `run` decision chain is
//     ported as a plain method so the behaviour is replayable.
//   * Editor action registration (ids / labels / keybindings) is expressed as
//     constants + [HoverActionDescriptor] records; the contribution layer
//     performs the actual `registerEditorAction` calls.
// ---------------------------------------------------------------------------

import '../../../../base/common/key_codes.dart' show KeyChord, KeyCode, KeyMod;
import '../../../../platform/accessibility/common/accessibility.dart'
    show AccessibilitySupport;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/range.dart' show Range;

/// 1:1: `enum HoverFocusBehavior`.
abstract final class HoverFocusBehavior {
  static const String noAutoFocus = 'noAutoFocus';
  static const String focusIfVisible = 'focusIfVisible';
  static const String autoFocusImmediately = 'autoFocusImmediately';

  static const List<String> all = <String>[
    noAutoFocus,
    focusIfVisible,
    autoFocusImmediately,
  ];
}

/// JS property read for object-or-map shaped carriers.
Object? _prop(Object? target, String name) {
  if (target == null) {
    return null;
  }
  if (target is Map) {
    return target[name];
  }
  try {
    return (target as dynamic).toJson()[name];
  } catch (_) {
    return null;
  }
}

/// 1:1: `HoverStartMode`.
abstract final class HoverStartMode {
  static const int delayed = 0;
  static const int immediate = 1;
}

/// 1:1: `HoverStartSource`.
abstract final class HoverStartSource {
  static const String mouse = 'mouse';
  static const String keyboard = 'keyboard';
}

/// 1:1: the hover action ids (`hoverActionIds.ts`).
abstract final class HoverActionIds {
  static const String showOrFocusHover = 'editor.action.showHover';
  static const String showDefinitionPreviewHover =
      'editor.action.showDefinitionPreviewHover';
  static const String hideHover = 'editor.action.hideHover';
  static const String scrollUpHover = 'editor.action.scrollUpHover';
  static const String scrollDownHover = 'editor.action.scrollDownHover';
  static const String scrollLeftHover = 'editor.action.scrollLeftHover';
  static const String scrollRightHover = 'editor.action.scrollRightHover';
  static const String pageUpHover = 'editor.action.pageUpHover';
  static const String pageDownHover = 'editor.action.pageDownHover';
  static const String goToTopHover = 'editor.action.goToTopHover';
  static const String goToBottomHover = 'editor.action.goToBottomHover';
  static const String increaseHoverVerbosityLevel =
      'editor.action.increaseHoverVerbosityLevel';
  static const String decreaseHoverVerbosityLevel =
      'editor.action.decreaseHoverVerbosityLevel';
}

/// What an action asks the hover controller to do (the observable outcome).
class HoverActionOutcome {
  const HoverActionOutcome({
    this.showContentHover = false,
    this.showRange,
    this.focus = false,
    this.focusController = false,
    this.hide = false,
    this.scroll,
    this.verbosity,
  });

  final bool showContentHover;
  final Range? showRange;
  final bool focus;
  final bool focusController;
  final bool hide;

  /// `up` / `down` / `left` / `right` / `pageUp` / `pageDown` / `top` / `bottom`.
  final String? scroll;

  /// `increase` / `decrease`.
  final String? verbosity;

  Map<String, Object?> toJson() => <String, Object?>{
        'showContentHover': showContentHover,
        'showRange': showRange == null
            ? null
            : <int>[
                showRange!.startLineNumber,
                showRange!.startColumn,
                showRange!.endLineNumber,
                showRange!.endColumn,
              ],
        'focus': focus,
        'focusController': focusController,
        'hide': hide,
        'scroll': scroll,
        'verbosity': verbosity,
      };
}

/// 1:1: `ShowOrFocusHoverAction.run`.
///
/// `focusArgument` is the action's `args.focus` value: a [HoverFocusBehavior]
/// string, a bool, or null. `controller.isHoverVisible` drives the branch.
HoverActionOutcome runShowOrFocusHover({
  required dynamic editor,
  required dynamic controller,
  Object? focusArgument,
}) {
  String focusOption = HoverFocusBehavior.focusIfVisible;
  if (HoverFocusBehavior.all.contains(focusArgument)) {
    focusOption = focusArgument as String;
  } else if (focusArgument is bool && focusArgument) {
    focusOption = HoverFocusBehavior.autoFocusImmediately;
  }

  HoverActionOutcome showContentHover(bool focus) {
    final Object? position = (editor as dynamic).getPosition();
    final int lineNumber = _prop(position, 'lineNumber') as int;
    final int column = _prop(position, 'column') as int;
    final Range range =
        Range(lineNumber, column, lineNumber, column);
    return HoverActionOutcome(
      showContentHover: true,
      showRange: range,
      focus: focus,
    );
  }

  final bool accessibilitySupportEnabled =
      ((editor as dynamic).getOption(EditorOption.accessibilitySupport)
              as Object?) ==
          AccessibilitySupport.Enabled;

  final bool isHoverVisible = (controller as dynamic).isHoverVisible as bool;
  if (isHoverVisible) {
    if (focusOption != HoverFocusBehavior.noAutoFocus) {
      return const HoverActionOutcome(focusController: true);
    } else {
      return showContentHover(accessibilitySupportEnabled);
    }
  } else {
    return showContentHover(accessibilitySupportEnabled ||
        focusOption == HoverFocusBehavior.autoFocusImmediately);
  }
}

/// 1:1: `ShowDefinitionPreviewHoverAction.run` — the goto promise is a host
/// handle; the outcome is the subsequent hover request.
HoverActionOutcome? runShowDefinitionPreviewHover({
  required dynamic editor,
  required dynamic controller,
  required dynamic gotoContribution,
}) {
  if (controller == null) {
    return null;
  }
  final Object? position = (editor as dynamic).getPosition();
  if (position == null) {
    return null;
  }
  final int lineNumber = _prop(position, 'lineNumber') as int;
  final int column = _prop(position, 'column') as int;
  final Range range = Range(lineNumber, column, lineNumber, column);
  if (gotoContribution == null) {
    return null;
  }
  return HoverActionOutcome(
    showContentHover: true,
    showRange: range,
    focus: true,
  );
}

/// 1:1: `HideContentHoverAction.run`.
HoverActionOutcome runHideContentHover({required dynamic controller}) =>
    const HoverActionOutcome(hide: true);

/// 1:1: the scroll family — every action forwards to
/// `controller.scrollUpHover()` etc.
HoverActionOutcome runScrollHover(String direction) =>
    HoverActionOutcome(scroll: direction);

/// 1:1: `IncreaseHoverVerbosityLevel.run` / `DecreaseHoverVerbosityLevel.run`.
///
/// The source resolves the actionable hover part index, then calls
/// `updateHoverVerbosityLevel(action, index, focus)`.
HoverActionOutcome runVerbosityHover(String action) =>
    HoverActionOutcome(verbosity: action);

/// 1:1: `resolveHoverVerbosityActionTargetIndex(controller, action)` — returns
/// the focused part index when it supports the action, otherwise the first
/// supporting part.
int? resolveHoverVerbosityActionTargetIndex(dynamic controller, String action) {
  if (controller == null) {
    return null;
  }
  final int focused = (controller as dynamic).focusedHoverPartIndex as int;
  final bool focusedSupports =
      (controller as dynamic).doesHoverAtIndexSupportVerbosityAction(
          focused, action) as bool;
  if (focusedSupports) {
    return focused;
  }
  final int count = (controller as dynamic).hoverPartsCount as int;
  for (int i = 0; i < count; i++) {
    if ((controller as dynamic)
            .doesHoverAtIndexSupportVerbosityAction(i, action) as bool) {
      return i;
    }
  }
  return null;
}

/// 1:1: an editor-action descriptor (id + label + keybinding), registered by
/// the contribution layer.
class HoverActionDescriptor {
  const HoverActionDescriptor({
    required this.id,
    required this.label,
    this.primary,
    this.keyMods = 0,
    this.keyCode = 0,
  });

  final String id;
  final String label;
  final Object? primary;
  final int keyMods;
  final int keyCode;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'label': label,
      };
}

/// 1:1: `ShowOrFocusHoverAction` keybinding: `CtrlCmd+K CtrlCmd+I`.
final HoverActionDescriptor showOrFocusHoverDescriptor = HoverActionDescriptor(
  id: HoverActionIds.showOrFocusHover,
  label: 'Show or Focus Hover',
  primary: KeyChord(KeyMod.CtrlCmd | KeyCode.KeyK, KeyMod.CtrlCmd | KeyCode.KeyI),
  keyMods: KeyMod.CtrlCmd,
  keyCode: KeyCode.KeyI,
);

/// 1:1: the full action table (ids + labels) in source order.
const List<HoverActionDescriptor> hoverActionDescriptors =
    <HoverActionDescriptor>[
  HoverActionDescriptor(
      id: HoverActionIds.showOrFocusHover, label: 'Show or Focus Hover'),
  HoverActionDescriptor(
      id: HoverActionIds.showDefinitionPreviewHover,
      label: 'Show Definition Preview Hover'),
  HoverActionDescriptor(
      id: HoverActionIds.hideHover, label: 'Hide Hover'),
  HoverActionDescriptor(
      id: HoverActionIds.scrollUpHover, label: 'Scroll Up Hover'),
  HoverActionDescriptor(
      id: HoverActionIds.scrollDownHover, label: 'Scroll Down Hover'),
  HoverActionDescriptor(
      id: HoverActionIds.scrollLeftHover, label: 'Scroll Left Hover'),
  HoverActionDescriptor(
      id: HoverActionIds.scrollRightHover, label: 'Scroll Right Hover'),
  HoverActionDescriptor(
      id: HoverActionIds.pageUpHover, label: 'Page Up Hover'),
  HoverActionDescriptor(
      id: HoverActionIds.pageDownHover, label: 'Page Down Hover'),
  HoverActionDescriptor(
      id: HoverActionIds.goToTopHover, label: 'Go To Top Hover'),
  HoverActionDescriptor(
      id: HoverActionIds.goToBottomHover, label: 'Go To Bottom Hover'),
  HoverActionDescriptor(
      id: HoverActionIds.increaseHoverVerbosityLevel,
      label: 'Increase Hover Verbosity Level'),
  HoverActionDescriptor(
      id: HoverActionIds.decreaseHoverVerbosityLevel,
      label: 'Decrease Hover Verbosity Level'),
];

/// 1:1: `HoverVerbosityAction` values.
abstract final class HoverVerbosityAction {
  static const String increase = 'increase';
  static const String decrease = 'decrease';
}
