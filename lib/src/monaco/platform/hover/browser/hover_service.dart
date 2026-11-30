// ---------------------------------------------------------------------------
// Port of vscode/src/vs/platform/hover/browser/hoverService.ts @bfbf12b
// (871 lines, 33 DOM refs). Translated 1:1 for the pure-logic parts:
//   * `getHoverOptionsIdentity` / `getHoverIdFromContent` / `getStringContent`
//   * `eventIsRelatedToTarget` / `getHoverTargetElement`
//   * `resolveMouseStyleHoverTarget`
//   * the hover-position adjustment (`hoverPosition.x + 10`)
//   * the dispose-time hover stack unwinding (focus restore + nested dispose)
//
// Adaptations (no algorithm/control-flow change):
//   * `HTMLElement` handles are `Object?` read through dynamic members
//     (`hasAttribute`, `parentElement`, `setAttribute`, `removeAttribute`).
//   * `isHTMLElement` / `stripIcons` / `isManagedHoverTooltipMarkdownString`
//     are injectable seams with faithful defaults.
//   * `isNumber` is a plain type check.
// ---------------------------------------------------------------------------

import '../../../base/common/icon_labels.dart' show stripIcons;
import '../../../base/common/types.dart' show isNumber;

/// 1:1: `isHTMLElement(x)` seam (the user agent's element test).
bool Function(Object? value) isHTMLElementLike = (Object? value) =>
    value != null && !(value is String) && !(value is num) && !(value is bool);

/// 1:1: `isManagedHoverTooltipMarkdownString(x)` seam.
bool Function(Object? value) isManagedHoverTooltipMarkdownStringLike =
    (Object? value) =>
        value != null && (value as dynamic).markdownNotSupportedFallback != null;

/// 1:1: `getHoverOptionsIdentity(options)`.
Object? getHoverOptionsIdentity(Object? options) {
  if (options == null) {
    return null;
  }
  final Object? id = (options as dynamic).id;
  return id ?? options;
}

/// 1:1: `getHoverIdFromContent(content)`.
String? getHoverIdFromContent(Object? content) {
  if (isHTMLElementLike(content)) {
    return null;
  }
  if (content is String) {
    return content;
  }
  return (content as dynamic).value as String?;
}

/// 1:1: `getStringContent(contentOrFactory)`.
String? getStringContent(Object? contentOrFactory) {
  final Object? content =
      contentOrFactory is Function ? contentOrFactory() : contentOrFactory;
  if (content is String) {
    // Icons don't render in the native hover so we strip them out
    return stripIcons(content);
  }
  if (isManagedHoverTooltipMarkdownStringLike(content)) {
    return (content as dynamic).markdownNotSupportedFallback as String?;
  }
  return null;
}

/// 1:1: `eventIsRelatedToTarget(event, target)`.
bool eventIsRelatedToTarget(Object? event, Object? target) {
  final Object? eventTarget = (event as dynamic).target;
  return isHTMLElementLike(eventTarget) &&
      identical(hoverTargetElement(eventTarget, target), target);
}

/// 1:1: `getHoverTargetElement(element, stopElement?)` — walks up until the
/// element has `custom-hover` or reaches the stop element / body.
Object? hoverTargetElement(Object? element, [Object? stopElement]) {
  Object? stop = stopElement;
  stop ??= _documentBody(element);
  Object? current = element;
  while (current != null &&
      !((current as dynamic).hasAttribute('custom-hover') as bool) &&
      !identical(current, stop)) {
    current = (current as dynamic).parentElement;
  }
  return current;
}

/// `getWindow(element).document.body` seam.
Object? Function(Object? element) documentBodyOf =
    (Object? element) => (element as dynamic).ownerDocument?.body;

Object? _documentBody(Object? element) => documentBodyOf(element);

/// 1:1: `resolveMouseStyleHoverTarget(target, e)`.
Map<String, Object?> resolveMouseStyleHoverTarget(
        Object? target, Object? e) =>
    <String, Object?>{
      'targetElements': <Object?>[target],
      'x': ((e as dynamic).x as num) + 10,
    };

/// 1:1: `setupNativeHover(targetElement, content)` — the `title` attribute
/// maintenance (the browser supplies the tooltip itself).
class NativeHover {
  NativeHover(this.targetElement, Object? content) {
    _updateTitle(getStringContent(content));
  }

  final Object targetElement;

  void _updateTitle(String? title) {
    if (title != null && title.isNotEmpty) {
      (targetElement as dynamic).setAttribute('title', title);
    } else {
      (targetElement as dynamic).removeAttribute('title');
    }
  }

  void update(Object? content) => _updateTitle(getStringContent(content));

  void show() {}

  void hide() {}

  void dispose() {}
}

/// 1:1: the hover position adjustment from `_showHover`:
/// `options.position.hoverPosition && !isNumber(hoverPosition)` →
/// `target = { targetElements, x: hoverPosition.x + 10 }`.
({Object? target, Map<String, Object?>? adjusted}) adjustHoverPosition(
  Object? options,
) {
  final dynamic opts = options;
  final Object? position = opts?.position;
  if (position == null) {
    return (target: opts?.target, adjusted: null);
  }
  final Object? hoverPosition = (position as dynamic).hoverPosition;
  if (hoverPosition == null || isNumber(hoverPosition)) {
    return (target: opts.target, adjusted: null);
  }

  final Object? target = opts.target;
  final List<Object?> targetElements = isHTMLElementLike(target)
      ? <Object?>[target]
      : ((target as dynamic).targetElements as List<Object?>);
  return (
    target: <String, Object?>{
      'targetElements': targetElements,
      'x': ((hoverPosition as dynamic).x as num) + 10,
    },
    adjusted: null,
  );
}

/// 1:1: a hover-stack entry.
class HoverStackEntry {
  HoverStackEntry({
    required this.hover,
    required this.contextView,
    this.lastFocusedElementBeforeOpen,
  });

  final Object hover;
  final Object contextView;
  final Object? lastFocusedElementBeforeOpen;
}

/// 1:1: the `onDispose` stack unwinding from `_showHover`.
///
/// Pops any nested hovers above this one, restores focus if this hover had it,
/// then removes this hover and disposes its context view.
List<String> unwindHoverStack(
  List<HoverStackEntry> stack,
  Object hover, {
  required bool Function(Object? element) isAncestorOfActiveElement,
  required void Function(Object element) focusElement,
}) {
  final List<String> log = <String>[];
  final int stackIndex = stack.indexWhere(
      (HoverStackEntry entry) => identical(entry.hover, hover));
  if (stackIndex < 0) {
    return log;
  }
  final HoverStackEntry entry = stack[stackIndex];
  // Restore focus if this hover was focused
  final bool hoverWasFocused = isAncestorOfActiveElement(
      (hover as dynamic).domNode as Object?);
  if (hoverWasFocused && entry.lastFocusedElementBeforeOpen != null) {
    focusElement(entry.lastFocusedElementBeforeOpen!);
    log.add('restoreFocus');
  }
  // Also dispose all nested hovers (hovers at higher indices in the stack).
  // Dispose from end to avoid index shifting issues.
  while (stack.length > stackIndex + 1) {
    final HoverStackEntry nestedEntry = stack.removeLast();
    (nestedEntry.contextView as dynamic).dispose();
    (nestedEntry.hover as dynamic).dispose();
    log.add('disposeNested');
  }
  // Remove this hover from stack and dispose its context view
  stack.removeAt(stackIndex);
  (entry.contextView as dynamic).dispose();
  log.add('disposeSelf');
  return log;
}
