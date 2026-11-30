// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/hover/test/browser/hoverUtils.test.ts
// @bfbf12b — all cases preserved (shouldShowHover / isMousePositionWithinElement
// / isTriggerModifierPressed).
// DOM elements are replaced by an injected hoverElementRectProvider.
// ---------------------------------------------------------------------------

import '../../browser/hover_utils.dart'
    show
        HoverElementRect,
        HoverMouseFlags,
        IEditorMouseEventForHover,
        hoverElementRectProvider,
        isMousePositionWithinElement,
        isTriggerModifierPressed,
        shouldShowHover;

class _MouseEvent implements IEditorMouseEventForHover {
  _MouseEvent(this.ctrlKey, this.altKey, this.metaKey);
  @override
  final HoverMouseFlags event = HoverMouseFlags();
  void _init() {
    event.ctrlKey = ctrlKey;
    event.altKey = altKey;
    event.metaKey = metaKey;
  }
  final bool ctrlKey, altKey, metaKey;
}

_MouseEvent _mouse(bool ctrl, bool alt, bool meta) {
  final _MouseEvent e = _MouseEvent(ctrl, alt, meta);
  e._init();
  return e;
}

Object _element(num left, num top, num width, num height) {
  // Marker object; provider returns the rect captured via a map.
  return _ElementRect(left, top, width, height);
}

class _ElementRect {
  _ElementRect(this.left, this.top, this.width, this.height);
  final num left, top, width, height;
}

void _within(Object element, num x, num y, bool expected, String msg) {
  final bool actual = isMousePositionWithinElement(element, x, y);
  assert(actual == expected, '$msg: expected $expected, got $actual');
}

void _show(String enabled, String mod, bool ctrl, bool alt, bool meta,
    bool expected, String msg) {
  final bool actual = shouldShowHover(enabled, mod, _mouse(ctrl, alt, meta));
  assert(actual == expected, '$msg: expected $expected, got $actual');
}

void _trigger(String mod, bool ctrl, bool alt, bool meta, bool expected,
    String msg) {
  final bool actual = isTriggerModifierPressed(
      mod, HoverMouseFlags(ctrlKey: ctrl, altKey: alt, metaKey: meta));
  assert(actual == expected, '$msg: expected $expected, got $actual');
}

void testShouldShowHover() {
  _show('on', 'altKey', false, false, false, true, 'on');
  _show('off', 'altKey', false, false, false, false, 'off');
  _show('onKeyboardModifier', 'altKey', true, false, false, true, 'alt+ctrl');
  _show('onKeyboardModifier', 'altKey', false, false, false, false, 'alt+none');
  _show('onKeyboardModifier', 'altKey', false, false, true, true, 'alt+meta');
  _show('onKeyboardModifier', 'ctrlKey', false, true, false, true, 'ctrl+alt');
  _show('onKeyboardModifier', 'ctrlKey', false, false, false, false, 'ctrl+none');
  _show('onKeyboardModifier', 'metaKey', false, true, false, true, 'meta+alt');
  _show('onKeyboardModifier', 'altKey', false, true, false, false, 'ignores alt');
  _show('onKeyboardModifier', 'ctrlKey', true, false, false, false, 'ignores ctrl');
}

void testMousePosition() {
  // Install fake provider (restore default not needed in test isolate).
  hoverElementRectProvider = (Object e) {
    final _ElementRect r = e as _ElementRect;
    return HoverElementRect(
        left: r.left, top: r.top, width: r.width, height: r.height);
  };
  final Object el = _element(100, 100, 200, 100);
  _within(el, 150, 150, true, 'inside');
  _within(el, 200, 150, true, 'inside2');
  _within(el, 250, 180, true, 'inside3');
  _within(el, 100, 100, false, 'top-left');
  _within(el, 300, 100, false, 'top-right');
  _within(el, 100, 200, false, 'bottom-left');
  _within(el, 300, 200, false, 'bottom-right');
  _within(el, 99, 150, false, 'left1');
  _within(el, 50, 150, false, 'left2');
  _within(el, 301, 150, false, 'right1');
  _within(el, 400, 150, false, 'right2');
  _within(el, 200, 99, false, 'above1');
  _within(el, 200, 50, false, 'above2');
  _within(el, 200, 201, false, 'below1');
  _within(el, 200, 300, false, 'below2');

  final Object origin = _element(0, 0, 100, 100);
  _within(origin, 0, 0, false, 'origin corner');
  _within(origin, 50, 50, true, 'origin inside');
  _within(origin, 100, 100, false, 'origin edge');
  _within(origin, 101, 101, false, 'origin out');

  final Object small = _element(100, 100, 1, 1);
  _within(small, 100, 100, false, 'small corner');
  _within(small, 101, 101, false, 'small edge');
  _within(small, 102, 102, false, 'small out');
}

void testTriggerModifier() {
  _trigger('altKey', true, false, false, true, 'alt+ctrl');
  _trigger('altKey', false, false, true, true, 'alt+meta');
  _trigger('altKey', true, false, true, true, 'alt+both');
  _trigger('altKey', false, false, false, false, 'alt+none');
  _trigger('altKey', false, true, false, false, 'alt ignores alt');
  _trigger('ctrlKey', false, true, false, true, 'ctrl+alt');
  _trigger('ctrlKey', false, false, false, false, 'ctrl+none');
  _trigger('ctrlKey', true, false, false, false, 'ctrl ignores ctrl');
  _trigger('metaKey', false, true, false, true, 'meta+alt');
  _trigger('metaKey', false, false, false, false, 'meta+none');
  _trigger('metaKey', false, false, true, false, 'meta ignores meta');
}

void runAll() {
  testShouldShowHover();
  testMousePosition();
  testTriggerModifier();
}
