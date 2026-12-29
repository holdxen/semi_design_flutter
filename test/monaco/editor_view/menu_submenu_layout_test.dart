// Pure (widget-free) coverage for the nested context-menu submenu helpers in
// `lib/src/monaco/editor_view/menu_submenu_layout.dart`:
//
//  * `calculateSubmenuMenuLayout` — a direct port of upstream
//    `SubmenuMenuActionViewItem.calculateSubmenuMenuLayout`
//    (`src/vs/base/browser/ui/menu/menu.ts:932-957`, VS Code HEAD
//    `bfbf12b35b9`) on top of `layout()`
//    (`src/vs/base/common/layout.ts:66-87`): default expand Right + Below,
//    the Left/Above flips near the viewport edges and the 10px overlap
//    nudge;
//  * `SubmenuHoverController` — the 250ms hover-to-open / 750ms
//    hide-on-leave decision state machine ported from
//    `SubmenuMenuActionViewItem`'s `showScheduler` / `hideScheduler`
//    (`menu.ts:812-827`, `:862-883`), driven through an injected timer
//    factory so the timing decisions are asserted without wall-clock time.
//
// The widget-level wiring (hover events, `Positioned` geometry, keyboard) is
// covered by `context_menu_submenu_test.dart`.
import 'dart:async';

import 'dart:ui' show Rect, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/menu_submenu_layout.dart';

/// A `Timer` whose firing is under the test's control.
class _ManualTimer implements Timer {
  _ManualTimer(this.delay, this.callback);

  final Duration delay;
  final void Function() callback;
  bool _active = true;

  @override
  bool get isActive => _active;

  @override
  int get tick => _active ? 0 : 1;

  @override
  void cancel() => _active = false;

  void fire() {
    if (!_active) return;
    _active = false;
    callback();
  }
}

/// Records every scheduled timer and lets the test fire or inspect them.
class _ManualTimers {
  final List<_ManualTimer> scheduled = <_ManualTimer>[];

  SubmenuTimerFactory get factory =>
      (Duration delay, void Function() callback) {
        final _ManualTimer timer = _ManualTimer(delay, callback);
        scheduled.add(timer);
        return timer;
      };

  /// The single still-active timer (fails the test when there is not one).
  _ManualTimer get onlyActive {
    final List<_ManualTimer> active = scheduled
        .where((_ManualTimer t) => t.isActive)
        .toList();
    expect(
      active,
      hasLength(1),
      reason: 'expected exactly one pending scheduler run, '
          'got ${scheduled.length} scheduled / ${active.length} active',
    );
    return active.single;
  }

  int get activeCount =>
      scheduled.where((_ManualTimer t) => t.isActive).length;
}

void main() {
  group('calculateSubmenuMenuLayout (menu.ts:932-957)', () {
    test('defaults to expand Right + Below and anchors at the trigger', () {
      expect(
        SubmenuExpandDirection.defaultExpandDirection.horizontal,
        SubmenuHorizontalDirection.right,
      );
      expect(
        SubmenuExpandDirection.defaultExpandDirection.vertical,
        SubmenuVerticalDirection.below,
      );

      // Room to the right: the popup starts at the trigger's right edge and
      // its top aligns with the trigger's top ("Below" default, `:936,949`).
      final ({double top, double left}) position =
          calculateSubmenuMenuLayout(
            viewportWidth: 800,
            viewportHeight: 600,
            submenu: const Size(160, 100),
            entry: const Rect.fromLTWH(100, 200, 196, 28),
          );
      expect(position.left, 296); // entry.right
      expect(position.top, 200); // entry.top
    });

    test('flips Left when the right edge would be crossed', () {
      // entry.right = 396 in a 400px window: no room right (160 > 4), but
      // the popup fits to the left of the trigger (160 <= entry.left = 200)
      // -> the `layout()` flip (`layout.ts:74-76`).
      final ({double top, double left}) position =
          calculateSubmenuMenuLayout(
            viewportWidth: 400,
            viewportHeight: 600,
            submenu: const Size(160, 100),
            entry: const Rect.fromLTWH(200, 200, 196, 28),
          );
      expect(position.left, 40); // entry.left - submenu.width
      expect(position.top, 200);
    });

    test('overlaps the trigger with the upstream 10px nudge when neither '
        'side fits', () {
      // 300px window, trigger from 100 to 296, popup 160 wide: neither
      // side fits -> `layout()` returns viewport - width = 140, which lands
      // on the trigger (`:939`), so the popup moves to entry.left + 10 and
      // the trigger box drops 10px for the vertical pass (`:940-946`).
      final ({double top, double left}) position =
          calculateSubmenuMenuLayout(
            viewportWidth: 300,
            viewportHeight: 600,
            submenu: const Size(160, 100),
            entry: const Rect.fromLTWH(100, 200, 196, 28),
          );
      expect(position.left, 110); // entry.left + 10
      expect(position.top, 210); // entry.top + 10, height reset to 0
    });

    test('flips Above near the bottom edge and realigns with the trigger', () {
      // 300px tall window, trigger top at 250: only 50px below but 250 above
      // -> flip up (250 - 100 = 150, `layout.ts:74-76`), then the `:952-956`
      // shift aligns the popup's bottom with the trigger's bottom
      // (150 + 28 = 178).
      final ({double top, double left}) position =
          calculateSubmenuMenuLayout(
            viewportWidth: 800,
            viewportHeight: 300,
            submenu: const Size(160, 100),
            entry: const Rect.fromLTWH(100, 250, 196, 28),
          );
      expect(position.top, 178); // flipped 150, then + entry.height
      expect(position.left, 296);
    });

    test('clamps to the bottom edge when neither vertical side fits', () {
      // 160px window, trigger top at 100, popup 140 tall: no room below
      // (60) nor above (140 > 100) -> overlap case clamps to the edge
      // (`layout.ts:77-79`), and the `:952` exact-equality check fails, so
      // no realignment happens.
      final ({double top, double left}) position =
          calculateSubmenuMenuLayout(
            viewportWidth: 800,
            viewportHeight: 160,
            submenu: const Size(160, 140),
            entry: const Rect.fromLTWH(100, 100, 196, 28),
          );
      expect(position.top, 20); // viewportHeight - submenu.height
    });

    test('expand Left lays the popup out before the trigger', () {
      final ({double top, double left}) position =
          calculateSubmenuMenuLayout(
            viewportWidth: 800,
            viewportHeight: 600,
            submenu: const Size(160, 100),
            entry: const Rect.fromLTWH(300, 100, 196, 28),
            expandDirection: const SubmenuExpandDirection(
              horizontal: SubmenuHorizontalDirection.left,
            ),
          );
      expect(position.left, 140); // entry.left - submenu.width
      expect(position.top, 100);
    });

    test('submenuPopupRect wraps the layout position with the popup size', () {
      final Rect rect = submenuPopupRect(
        viewportWidth: 800,
        viewportHeight: 600,
        submenu: const Size(160, 100),
        entry: const Rect.fromLTWH(100, 200, 196, 28),
      );
      expect(rect, const Rect.fromLTWH(296, 200, 160, 100));
    });
  });

  group('SubmenuHoverController (menu.ts:812-827, 862-883)', () {
    late _ManualTimers timers;
    late List<Object> shown;
    late List<Object> hidden;
    late Object? open;

    // The trigger tokens stand in for the port's `_ScrollbarContextSubmenu`.
    const Object triggerA = 'a';
    const Object triggerB = 'b';

    SubmenuHoverController controller() => SubmenuHoverController(
      onShow: shown.add,
      onHide: hidden.add,
      openTrigger: () => open,
      timerFactory: timers.factory,
    );

    setUp(() {
      timers = _ManualTimers();
      shown = <Object>[];
      hidden = <Object>[];
      open = null;
    });

    test('only a pointer move schedules the 250ms show (MOUSE_MOVE, :862-872)',
        () {
      final SubmenuHoverController c = controller();
      // Enter without movement: upstream early-outs on movementX/Y === 0
      // (`:863-866`), so nothing is scheduled.
      c.triggerEntered(triggerA);
      expect(c.mouseOver, isTrue);
      expect(timers.activeCount, 0);

      c.triggerMoved(triggerA);
      expect(c.showScheduled, isTrue);
      expect(timers.onlyActive.delay, kSubmenuShowDelay);
      expect(kSubmenuShowDelay, const Duration(milliseconds: 250));
    });

    test('the show fires only after 250ms and only while still hovered', () {
      final SubmenuHoverController c = controller();
      c.triggerMoved(triggerA);
      final _ManualTimer show = timers.onlyActive;

      // Pointer left before the deadline: the run no-ops (`:813`).
      c.triggerLeft();
      show.fire();
      expect(shown, isEmpty);

      // Still hovered: fires with the hovered trigger.
      c.triggerMoved(triggerA);
      timers.onlyActive.fire();
      expect(shown, <Object>[triggerA]);
    });

    test('every move reschedules the show (RunOnceScheduler.schedule resets)',
        () {
      final SubmenuHoverController c = controller();
      c.triggerMoved(triggerA);
      final _ManualTimer first = timers.onlyActive;
      c.triggerMoved(triggerA);
      expect(first.isActive, isFalse, reason: 'schedule() cancels first');
      expect(timers.activeCount, 1);
      expect(timers.onlyActive.delay, kSubmenuShowDelay);
    });

    test('a pending show for another trigger swaps submenus on fire', () {
      final SubmenuHoverController c = controller();
      open = triggerA;
      c.triggerMoved(triggerB);
      timers.onlyActive.fire();
      expect(shown, <Object>[triggerB]);
    });

    test('leaving the trigger schedules the 750ms hide only while its '
        'submenu is open (:819-827)', () {
      final SubmenuHoverController c = controller();

      // No open submenu -> no timer at all (upstream's run would no-op).
      c.triggerMoved(triggerA);
      timers.onlyActive.fire(); // opens it in the real widget
      timers.scheduled.clear();
      c.triggerLeft();
      expect(c.hideScheduled, isFalse, reason: 'submenu not open yet');

      open = triggerA;
      c.triggerLeft();
      expect(c.hideScheduled, isTrue);
      expect(timers.onlyActive.delay, kSubmenuHideDelay);
      expect(kSubmenuHideDelay, const Duration(milliseconds: 750));
    });

    test('the hide fires only while the pointer is outside and the submenu '
        'is still the active one (:820-826)', () {
      final SubmenuHoverController c = controller();
      open = triggerA;
      c.triggerMoved(triggerA);
      timers.onlyActive.fire(); // show ran -> the widget opened the submenu
      c.triggerLeft();
      final _ManualTimer hide = timers.onlyActive;

      // Pointer returned to the trigger before the deadline: cancelHide.
      c.triggerEntered(triggerA);
      expect(c.hideScheduled, isFalse);
      hide.fire(); // already cancelled -> no-op
      expect(hidden, isEmpty);

      // Pointer went elsewhere and the submenu is still open: fires.
      c.triggerMoved(triggerA);
      timers.scheduled.clear();
      c.triggerLeft();
      timers.onlyActive.fire();
      expect(hidden, <Object>[triggerA]);
    });

    test('entering the submenu cancels the pending hide (isAncestor check, '
        ':820-822)', () {
      final SubmenuHoverController c = controller();
      open = triggerA;
      c.triggerMoved(triggerA);
      timers.onlyActive.fire();
      c.triggerLeft();
      expect(c.hideScheduled, isTrue);

      c.submenuEntered();
      expect(c.hideScheduled, isFalse);
      expect(c.pointerInSubmenu, isTrue);

      // Leaving the popup without returning to a trigger re-schedules it.
      c.submenuLeft();
      expect(c.hideScheduled, isTrue);
      timers.onlyActive.fire();
      expect(hidden, <Object>[triggerA]);
    });

    test('a hide whose submenu was already swapped away is dropped', () {
      final SubmenuHoverController c = controller();
      open = triggerA;
      c.triggerMoved(triggerA);
      timers.onlyActive.fire();
      c.triggerLeft();
      final _ManualTimer hide = timers.onlyActive;

      // Another trigger's submenu took over before the deadline.
      open = triggerB;
      hide.fire();
      expect(hidden, isEmpty, reason: 'parentData.submenu !== mysubmenu');
    });

    test('cancelShow/reset leave no pending runs', () {
      final SubmenuHoverController c = controller();
      c.triggerMoved(triggerA);
      expect(timers.activeCount, 1, reason: 'show pending');
      c.cancelShow();
      expect(c.showScheduled, isFalse);
      expect(timers.activeCount, 0);

      // Show + hide both pending: reset() clears the pair and the hover.
      c.triggerMoved(triggerA);
      open = triggerA;
      c.triggerLeft();
      expect(timers.activeCount, 2);
      c.reset();
      expect(c.showScheduled, isFalse);
      expect(c.hideScheduled, isFalse);
      expect(c.mouseOver, isFalse);
      expect(timers.activeCount, 0);
    });
  });
}
