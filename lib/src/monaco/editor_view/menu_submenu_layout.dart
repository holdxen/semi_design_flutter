// Upstream-derived side-popup placement and hover timing for nested
// context-menu submenus (audit entry `MON-F-11 contextmenu`, residual
// "嵌套菜单侧向弹出与 250ms 悬停展开").
//
// Sources (VS Code HEAD `bfbf12b35b9`):
//
//  * `src/vs/base/browser/ui/menu/menu.ts` — `SubmenuMenuActionViewItem`
//    (`:792-935`):
//      - `:810` default `expandDirection = { horizontal: Right,
//        vertical: Below }`;
//      - `:812-818` `showScheduler` = 250ms hover-to-open, and it only runs
//        its body while `mouseOver` (`:813`);
//      - `:819-827` `hideScheduler` = 750ms, running only when focus left the
//        item *and* the submenu is still the active one (`:820-826`);
//      - `:862-872` `MOUSE_MOVE` marks `mouseOver` and (re)schedules the show
//        — `RunOnceScheduler.schedule()` (`src/vs/base/common/async.ts`)
//        cancels the pending run first, so continuous movement pushes the
//        deadline out;
//      - `:874-876` `MOUSE_LEAVE` clears `mouseOver`;
//      - `:932-957` `calculateSubmenuMenuLayout(...)`, built on the
//        one-dimensional `layout()` helper
//        (`src/vs/base/common/layout.ts:66-87`);
//      - `:1022-1046` `_layoutSubmenu()` feeds the trigger item's bounding
//        box and `window.innerWidth/innerHeight` into that math.
//
// Everything in this file is widget-free so the decision and layout logic is
// unit-testable without the widget tree; `semi_code_editor.dart` only wires
// `MouseRegion` events, `Timer`s and `Positioned` geometry to it.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show Rect, Size;

/// Upstream `HorizontalDirection` of `IMenuDirection` (`menu.ts`).
enum SubmenuHorizontalDirection {
  right,
  left,
}

/// Upstream `VerticalDirection` of `IMenuDirection` (`menu.ts`).
enum SubmenuVerticalDirection {
  below,
  above,
}

/// Upstream `IMenuDirection`: how a submenu expands from its trigger item.
///
/// The default mirrors `menu.ts:810`
/// (`{ horizontal: HorizontalDirection.Right, vertical: VerticalDirection.Below
/// }`). [vertical] is kept for API parity only: upstream's
/// `calculateSubmenuMenuLayout` (`menu.ts:932-957`) reads [horizontal] alone —
/// the vertical pass always anchors at the trigger's top edge and flips above
/// purely when the bottom edge would be crossed (`:949-956`).
class SubmenuExpandDirection {
  const SubmenuExpandDirection({
    this.horizontal = SubmenuHorizontalDirection.right,
    this.vertical = SubmenuVerticalDirection.below,
  });

  /// Upstream default (`menu.ts:810`).
  static const SubmenuExpandDirection defaultExpandDirection =
      SubmenuExpandDirection();

  final SubmenuHorizontalDirection horizontal;
  final SubmenuVerticalDirection vertical;
}

/// Upstream `layout()` (`src/vs/base/common/layout.ts:66-87`) for one axis in
/// the default `LayoutAnchorMode.STICK` mode.
///
/// [before] is `LayoutAnchorPosition.Before` (the view starts at the anchor's
/// trailing boundary and flips to before it when the viewport edge is
/// crossed); `false` is `LayoutAnchorPosition.After`. Returns the position on
/// that axis, exactly as upstream computes it.
double submenuLayoutAxis({
  required double viewportSize,
  required double viewSize,
  required double offset,
  required double size,
  required bool before,
}) {
  final double layoutAfterAnchorBoundary = offset + size;
  final double layoutBeforeAnchorBoundary = offset;
  if (before) {
    // Lay it out after the anchor (happy case), before it (flipped), or
    // overlapping it (sad case).
    if (viewSize <= viewportSize - layoutAfterAnchorBoundary) {
      return layoutAfterAnchorBoundary;
    }
    if (viewSize <= layoutBeforeAnchorBoundary) {
      return layoutBeforeAnchorBoundary - viewSize;
    }
    return math.max(viewportSize - viewSize, 0);
  }
  if (viewSize <= layoutBeforeAnchorBoundary) {
    return layoutBeforeAnchorBoundary - viewSize;
  }
  if (viewSize <= viewportSize - layoutAfterAnchorBoundary &&
      layoutBeforeAnchorBoundary < viewSize / 2) {
    return layoutAfterAnchorBoundary;
  }
  return 0;
}

/// Upstream `SubmenuMenuActionViewItem.calculateSubmenuMenuLayout`
/// (`menu.ts:932-957`), ported operation-for-operation.
///
/// [viewportWidth] / [viewportHeight] are upstream's
/// `window.innerWidth/innerHeight` (`:1040`); the port passes the editor
/// viewport instead — the documented Flutter approximation, since a Flutter
/// app has no separate OS window around the editor. [submenu] is the popup's
/// size, [entry] the trigger item's bounding box in the same coordinate space
/// (`_layoutSubmenu`'s `entryBoxUpdated`, `menu.ts:1030-1037`), and
/// [expandDirection] the item's direction (`:810` default Right/Below).
///
/// JS and Dart share IEEE-754 doubles, so the exact-equality check of
/// `:952` behaves identically here.
({double top, double left}) calculateSubmenuMenuLayout({
  required double viewportWidth,
  required double viewportHeight,
  required Size submenu,
  required Rect entry,
  SubmenuExpandDirection expandDirection =
      SubmenuExpandDirection.defaultExpandDirection,
}) {
  double entryTop = entry.top;
  double entryHeight = entry.height;

  // Horizontal first: `Right` lays the popup out after (to the right of) the
  // trigger, `Left` before it (`:936-937`).
  double left = submenuLayoutAxis(
    viewportSize: viewportWidth,
    viewSize: submenu.width,
    offset: entry.left,
    size: entry.width,
    before: expandDirection.horizontal == SubmenuHorizontalDirection.right,
  );

  // The horizontal pass had to overlap the trigger: nudge the popup 10px into
  // the trigger when that still fits, and drop the trigger box so the
  // vertical pass aligns to the nudged top (`:939-947`).
  if (left >= entry.left && left < entry.left + entry.width) {
    if (entry.left + 10 + submenu.width <= viewportWidth) {
      left = entry.left + 10;
    }
    entryTop += 10;
    entryHeight = 0;
  }

  // Vertical: always `Before` at the trigger's top edge — the "Below"
  // default — flipping above only when the bottom edge is crossed
  // (`:949-956`).
  final double top = submenuLayoutAxis(
    viewportSize: viewportHeight,
    viewSize: submenu.height,
    offset: entryTop,
    size: 0,
    before: true,
  );

  double adjustedTop = top;
  // When the flip landed the popup's bottom exactly on the trigger's top and
  // shifting it down by the trigger height still fits, align the two boxes
  // (`:952-956`; upstream's `===` on doubles).
  if (top + submenu.height == entryTop &&
      top + entryHeight + submenu.height <= viewportHeight) {
    adjustedTop = top + entryHeight;
  }

  return (top: adjustedTop, left: left);
}

/// The popup rect for a trigger [entry], i.e. the `position: absolute`
/// `top`/`left` pair upstream writes in `_layoutSubmenu` (`menu.ts:1043-1044`).
Rect submenuPopupRect({
  required double viewportWidth,
  required double viewportHeight,
  required Size submenu,
  required Rect entry,
  SubmenuExpandDirection expandDirection =
      SubmenuExpandDirection.defaultExpandDirection,
}) {
  final ({double top, double left}) position = calculateSubmenuMenuLayout(
    viewportWidth: viewportWidth,
    viewportHeight: viewportHeight,
    submenu: submenu,
    entry: entry,
    expandDirection: expandDirection,
  );
  return Rect.fromLTWH(position.left, position.top, submenu.width, submenu.height);
}

/// Upstream `showScheduler` delay (`menu.ts:812-818`): hovering a submenu
/// trigger for 250ms opens the popup.
const Duration kSubmenuShowDelay = Duration(milliseconds: 250);

/// Upstream `hideScheduler` delay (`menu.ts:819-827`): 750ms after the
/// pointer/focus left the trigger, the still-open submenu closes.
const Duration kSubmenuHideDelay = Duration(milliseconds: 750);

/// Creates the timer behind one scheduled run of the hover controller.
///
/// Injectable so tests can drive the 250ms/750ms decisions without waiting on
/// wall-clock time; the widget uses real `Timer`s (Flutter's test binding runs
/// them under fake async anyway).
typedef SubmenuTimerFactory =
    Timer Function(Duration delay, void Function() callback);

Timer _realTimer(Duration delay, void Function() callback) =>
    Timer(delay, callback);

/// The hover/leave decision state machine behind a submenu trigger, a
/// widget-free port of `SubmenuMenuActionViewItem`'s schedulers
/// (`menu.ts:792-935`).
///
/// Upstream mapping:
///
///  * `MOUSE_MOVE` (`:862-872`) → [triggerMoved]: the trigger becomes hovered
///    and the 250ms show is *rescheduled* (`RunOnceScheduler.schedule()`
///    cancels first, `async.ts`), so continuous movement pushes the deadline
///    out; the run itself only acts while the trigger is still hovered
///    (`:813`);
///  * `MOUSE_LEAVE` (`:874-876`) → [triggerLeft];
///  * the hide run fires only when the pointer is neither over the trigger nor
///    its popup *and* that trigger's submenu is still the open one
///    (`:820-826`: `!isAncestor(activeElement, this.element) &&
///    parentData.submenu === this.mysubmenu`); entering the submenu — a DOM
///    child of the trigger element (`:976`) — or the trigger again cancels it,
///    which is what [submenuEntered] / [triggerEntered] do. The port ties this
///    to the pointer because the port's menu rows never take DOM focus;
///  * [onShow] fires with the hovered trigger, so a hover over a *different*
///    trigger swaps submenus the way `cleanupExistingSubmenu(false);
///    createSubmenu(false)` does (`:814-816`).
class SubmenuHoverController {
  SubmenuHoverController({
    required this.onShow,
    required this.onHide,
    required this.openTrigger,
    this.showDelay = kSubmenuShowDelay,
    this.hideDelay = kSubmenuHideDelay,
    SubmenuTimerFactory? timerFactory,
  }) : _timerFactory = timerFactory ?? _realTimer;

  /// Upstream `showScheduler` delay (`menu.ts:817`).
  final Duration showDelay;

  /// Upstream `hideScheduler` delay (`menu.ts:827`).
  final Duration hideDelay;

  /// Opens (or swaps to) [trigger]'s submenu; called 250ms after the last
  /// pointer move onto it while it is still hovered.
  final void Function(Object trigger) onShow;

  /// Closes [trigger]'s submenu if it is still the open one.
  final void Function(Object trigger) onHide;

  /// The trigger whose submenu is currently open, or null — the port of
  /// upstream's `parentData.submenu === this.mysubmenu` guard (`:820`).
  final Object? Function() openTrigger;

  final SubmenuTimerFactory _timerFactory;

  Object? _hovered;
  bool _pointerInSubmenu = false;
  Object? _hideTarget;
  Timer? _showTimer;
  Timer? _hideTimer;

  /// Upstream `mouseOver` (`menu.ts:799`).
  bool get mouseOver => _hovered != null;

  /// The trigger the pointer is currently over, if any.
  Object? get hoveredTrigger => _hovered;

  /// Whether the pointer is inside the open popup.
  bool get pointerInSubmenu => _pointerInSubmenu;

  /// Test/diagnostic hooks: whether a run is pending.
  bool get showScheduled => _showTimer != null;
  bool get hideScheduled => _hideTimer != null;

  /// Upstream `MOUSE_ENTER`/first `MOUSE_MOVE` over the trigger: mark it
  /// hovered (the show is scheduled by [triggerMoved] only, mirroring the
  /// `movementX/Y === 0` early-out at `:863-866`) and cancel a hide that
  /// targets this trigger — focus/pointer came back into the item.
  void triggerEntered(Object trigger) {
    _hovered = trigger;
    _pointerInSubmenu = false;
    if (_hideTarget == trigger) {
      cancelHide();
    }
  }

  /// Upstream `MOUSE_MOVE` on the trigger (`:862-872`): (re)schedule the
  /// 250ms show for this trigger and cancel a hide targeting it.
  void triggerMoved(Object trigger) {
    _hovered = trigger;
    _pointerInSubmenu = false;
    if (_hideTarget == trigger) {
      cancelHide();
    }
    // `RunOnceScheduler.schedule()` = cancel the pending run, then schedule.
    _showTimer?.cancel();
    _showTimer = _timerFactory(showDelay, () {
      _showTimer = null;
      final Object? target = _hovered;
      // Upstream `:813`: only while `mouseOver` (still hovered, same item).
      if (target != null && target == trigger) {
        cancelHide();
        onShow(target);
      }
    });
  }

  /// Upstream `MOUSE_LEAVE` (`:874-876`): clear `mouseOver` and schedule the
  /// 750ms hide for the still-open submenu.
  void triggerLeft() {
    _hovered = null;
    _maybeScheduleHide();
  }

  /// The pointer entered the popup: cancel any pending hide (upstream's hide
  /// body checks `isAncestor(activeElement, this.element)` and no-ops while
  /// focus is inside the submenu container, `:976` + `:820-822`).
  void submenuEntered() {
    _pointerInSubmenu = true;
    cancelHide();
  }

  /// The pointer left the popup without returning to a trigger: schedule the
  /// hide for the open submenu.
  void submenuLeft() {
    _pointerInSubmenu = false;
    _maybeScheduleHide();
  }

  void _maybeScheduleHide() {
    // Upstream schedules the hide from `FOCUS_OUT` regardless and no-ops on
    // fire; the port skips the timer entirely unless the pointer really is
    // outside the trigger + popup pair and that pair owns the open submenu,
    // so an idle pointer never leaves a pending timer behind.
    if (_pointerInSubmenu || _hovered != null) return;
    final Object? open = openTrigger();
    if (open == null) return;
    if (_hideTarget == open && _hideTimer != null) {
      // `RunOnceScheduler.schedule()`: a fresh leave resets the deadline.
      _hideTimer!.cancel();
    }
    _hideTarget = open;
    _hideTimer = _timerFactory(hideDelay, () {
      _hideTimer = null;
      final Object? target = _hideTarget;
      _hideTarget = null;
      // Upstream `:820-826`: only when the pointer/focus is still outside and
      // this item's submenu is still the active one.
      if (target != null &&
          !_pointerInSubmenu &&
          _hovered == null &&
          openTrigger() == target) {
        onHide(target);
      }
    });
  }

  /// Cancel a pending show (e.g. the owner closed the submenu by keyboard or
  /// by scrolling the parent menu, so a later run must not reopen it).
  void cancelShow() {
    _showTimer?.cancel();
    _showTimer = null;
  }

  /// Cancel a pending hide (e.g. the submenu was reopened by click/keyboard).
  void cancelHide() {
    _hideTimer?.cancel();
    _hideTimer = null;
    _hideTarget = null;
  }

  /// Cancel both schedulers without touching hover state.
  void cancelAll() {
    cancelShow();
    cancelHide();
  }

  /// Cancel both schedulers and forget the hovered trigger.
  void reset() {
    cancelAll();
    _hovered = null;
    _pointerInSubmenu = false;
  }

  /// [reset] plus release of the timers; call from the owner's `dispose`.
  void dispose() => reset();
}
