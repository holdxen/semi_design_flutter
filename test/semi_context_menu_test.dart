import 'dart:async';

import 'package:flutter/gestures.dart';
// Only for the "renders without any Material dependency" assertion.
import 'package:flutter/material.dart' show MaterialApp;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

/// Opaque box so presses always hit the trigger subtree.
Widget _trigger() =>
    SizedBox(key: const Key('trigger'), width: 600, height: 500);

Widget _app(Widget body, {TextDirection textDirection = TextDirection.ltr}) =>
    SemiTheme(
      data: const SemiThemeData.light(),
      child: Directionality(
        textDirection: textDirection,
        child: Overlay(
          initialEntries: [
            OverlayEntry(
              builder: (context) =>
                  Align(alignment: Alignment.center, child: body),
            ),
          ],
        ),
      ),
    );

/// Bounded frame pumping: the overlay insert plus the measure/reposition pass
/// take a few frames; timers are pumped explicitly by each test.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump();
  }
}

/// Opens the context menu at [point]. `kind: touch` keeps the mouse device
/// free for hover gestures later in the same test (the mouse tracker asserts
/// Added/Removed pairing per device).
Future<void> _rightClickAt(
  WidgetTester tester,
  Offset point, {
  PointerDeviceKind kind = PointerDeviceKind.mouse,
}) async {
  await tester.tapAt(point, kind: kind, buttons: kSecondaryMouseButton);
  await _settle(tester);
}

/// Motion off: show/hide is synchronous so assertions need no animation
/// settling.
SemiContextMenu _menu({
  required List<SemiDropdownNode> nodes,
  required Widget child,
  bool closeOnEsc = true,
  bool enabled = true,
  bool longPressEnabled = true,
  bool motion = false,
  bool? visible,
  ValueChanged<bool>? onVisibleChange,
  Offset? Function()? onShowAt,
  VoidCallback? onClickOutSide,
  VoidCallback? onEscKeyDown,
}) => SemiContextMenu(
  nodes: nodes,
  motion: motion,
  closeOnEsc: closeOnEsc,
  enabled: enabled,
  longPressEnabled: longPressEnabled,
  visible: visible,
  onVisibleChange: onVisibleChange,
  onShowAt: onShowAt,
  onClickOutSide: onClickOutSide,
  onEscKeyDown: onEscKeyDown,
  child: child,
);

List<SemiDropdownNode> _basicNodes(List<String> hits) => [
  SemiDropdownItemData(name: 'Item A', onTap: () => hits.add('A')),
  SemiDropdownDividerData(),
  SemiDropdownItemData(name: 'Item B', onTap: () => hits.add('B')),
];

void main() {
  group('open and close', () {
    testWidgets('right-click opens the menu at the pointer point', (
      tester,
    ) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(_menu(nodes: _basicNodes(hits), child: _trigger())),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      expect(find.byType(SemiMenuSurface), findsOneWidget);
      // Radix `sideOffset: 2`: the menu's preferred corner sits 2px off the
      // pointer point.
      expect(
        tester.getRect(find.byType(SemiMenuSurface)).topLeft,
        const Offset(152, 122),
        reason: 'top-left should sit at the pointer + 2px gap',
      );
    });

    testWidgets('right-click opens only after the secondary tap completes', (
      tester,
    ) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(_menu(nodes: _basicNodes(hits), child: _trigger())),
      );
      final gesture = await tester.startGesture(
        const Offset(150, 120),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      // Holding the secondary button is not enough: no recognizer opens the
      // menu before the tap wins on pointer-up.
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byType(SemiMenuSurface), findsNothing);
      // The anchor is the release point, matching the browser's contextmenu
      // event location when the menu opens on mouse-up.
      await gesture.moveBy(const Offset(4, 4));
      await gesture.up();
      await _settle(tester);
      expect(find.byType(SemiMenuSurface), findsOneWidget);
      expect(
        tester.getRect(find.byType(SemiMenuSurface)).topLeft,
        const Offset(156, 126),
      );
    });

    testWidgets('a secondary drag does not open the menu', (tester) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(_menu(nodes: _basicNodes(hits), child: _trigger())),
      );
      final gesture = await tester.startGesture(
        const Offset(150, 120),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.moveBy(const Offset(20, 20));
      await gesture.up();
      await _settle(tester);
      expect(find.byType(SemiMenuSurface), findsNothing);
    });

    testWidgets('the menu flips and clamps near the viewport edge', (
      tester,
    ) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(_menu(nodes: _basicNodes(hits), child: _trigger())),
      );
      await _rightClickAt(tester, const Offset(695, 545));
      final rect = tester.getRect(find.byType(SemiMenuSurface));
      expect(rect.left, greaterThanOrEqualTo(8));
      expect(rect.top, greaterThanOrEqualTo(8));
      expect(rect.right, lessThanOrEqualTo(800 - 8));
      expect(rect.bottom, lessThanOrEqualTo(600 - 8));
    });

    testWidgets('right-click again re-anchors the open menu', (tester) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(_menu(nodes: _basicNodes(hits), child: _trigger())),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      await _rightClickAt(tester, const Offset(300, 200));
      expect(find.byType(SemiMenuSurface), findsOneWidget);
      final rect = tester.getRect(find.byType(SemiMenuSurface));
      expect(rect.topLeft, const Offset(302, 202));
    });

    testWidgets('re-show during the hide animation uses the new anchor', (
      tester,
    ) async {
      var showAt = const Offset(150, 120);
      final hits = <String>[];
      await tester.pumpWidget(
        _app(
          _menu(
            nodes: _basicNodes(hits),
            motion: true,
            onShowAt: () => showAt,
            child: _trigger(),
          ),
        ),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byType(SemiMenuSurface)).topLeft,
        const Offset(152, 122),
      );

      // The old menu is still fading out when the second click completes. The
      // immutable OverlayEntry is reused, but onShowAt's new anchor must still
      // be measured and applied before the menu fades back in.
      showAt = const Offset(300, 200);
      await _rightClickAt(tester, const Offset(300, 200));
      await tester.pumpAndSettle();
      expect(find.byType(SemiMenuSurface), findsOneWidget);
      expect(
        tester.getRect(find.byType(SemiMenuSurface)).topLeft,
        const Offset(302, 202),
      );
    });

    testWidgets('re-show does not paint the old anchor before remeasuring', (
      tester,
    ) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(_menu(nodes: _basicNodes(hits), motion: true, child: _trigger())),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      await tester.pumpAndSettle();
      // Same anchor first, then re-show at a different anchor mid-hide.
      final gesture = await tester.startGesture(
        const Offset(300, 200),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.up();
      final seenTopLeft = <Offset>[];
      for (var i = 0; i < 5; i++) {
        await tester.pump();
        final surfaces = find.byType(SemiMenuSurface);
        if (surfaces.evaluate().isNotEmpty) {
          seenTopLeft.add(tester.getRect(surfaces).topLeft);
        }
      }
      // A fresh entry may have a hidden pre-measure frame at Offset.zero, but
      // must never be painted at the previous anchor on the way to the new one.
      expect(seenTopLeft, isNotEmpty);
      expect(seenTopLeft, isNot(contains(const Offset(152, 122))));
      expect(seenTopLeft.last, const Offset(302, 202));
    });

    testWidgets('re-show during the hide animation collapses old submenus', (
      tester,
    ) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(
          _menu(
            nodes: [
              SemiDropdownSubmenuItemData(
                name: 'Open more',
                children: [
                  SemiDropdownItemData(
                    name: 'Nested',
                    onTap: () => hits.add('nested'),
                  ),
                ],
              ),
            ],
            motion: true,
            child: _trigger(),
          ),
        ),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open more'));
      await tester.pumpAndSettle();
      expect(find.text('Nested'), findsOneWidget);

      // The second trigger click completes while the old menu is still fading
      // out, so the OverlayEntry is reused; it still represents a fresh show.
      await _rightClickAt(tester, const Offset(650, 500));
      await tester.pumpAndSettle();
      expect(find.text('Open more'), findsOneWidget);
      expect(find.text('Nested'), findsNothing);
    });

    testWidgets('re-anchoring dismisses the old menu before reopening it', (
      tester,
    ) async {
      final changes = <bool>[];
      var outside = 0;
      final hits = <String>[];
      await tester.pumpWidget(
        _app(
          _menu(
            nodes: _basicNodes(hits),
            onVisibleChange: changes.add,
            onClickOutSide: () => outside++,
            child: _trigger(),
          ),
        ),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      expect(changes, [true]);
      // The barrier still sees the second secondary press as a press outside
      // the old menu: it dismisses on down, then the completed tap re-anchors
      // and reopens the menu on up. This mirrors the browser/Radix flow.
      await _rightClickAt(tester, const Offset(300, 200));
      expect(changes, [true, false, true]);
      expect(outside, 1);
      expect(find.byType(SemiMenuSurface), findsOneWidget);
      expect(
        tester.getRect(find.byType(SemiMenuSurface)).topLeft,
        const Offset(302, 202),
      );
    });

    testWidgets('an outside press closes the menu and reports it', (
      tester,
    ) async {
      var outside = 0;
      final hits = <String>[];
      await tester.pumpWidget(
        _app(
          _menu(
            nodes: _basicNodes(hits),
            onClickOutSide: () => outside++,
            child: _trigger(),
          ),
        ),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      await tester.tapAt(const Offset(60, 60));
      await _settle(tester);
      expect(find.byType(SemiMenuSurface), findsNothing);
      expect(outside, 1);
    });

    testWidgets('Escape closes the whole menu and reports', (tester) async {
      var escapes = 0;
      final hits = <String>[];
      await tester.pumpWidget(
        _app(
          _menu(
            nodes: _basicNodes(hits),
            onEscKeyDown: () => escapes++,
            child: _trigger(),
          ),
        ),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester);
      expect(find.byType(SemiMenuSurface), findsNothing);
      expect(escapes, 1);
    });

    testWidgets('closeOnEsc false keeps the menu open', (tester) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(
          _menu(nodes: _basicNodes(hits), closeOnEsc: false, child: _trigger()),
        ),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byType(SemiMenuSurface), findsOneWidget);
    });

    testWidgets('a disabled trigger never opens the menu', (tester) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(
          _menu(nodes: _basicNodes(hits), enabled: false, child: _trigger()),
        ),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      expect(find.byType(SemiMenuSurface), findsNothing);
    });

    testWidgets('touch long-press opens the menu after Flutter\'s 500ms', (
      tester,
    ) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(_menu(nodes: _basicNodes(hits), child: _trigger())),
      );
      final gesture = await tester.startGesture(
        const Offset(150, 120),
        kind: PointerDeviceKind.touch,
      );
      await tester.pump(
        kSemiContextMenuLongPressDelay - const Duration(milliseconds: 1),
      );
      expect(find.byType(SemiMenuSurface), findsNothing);
      await tester.pump(const Duration(milliseconds: 1));
      await _settle(tester);
      expect(find.byType(SemiMenuSurface), findsOneWidget);
      expect(
        tester.getRect(find.byType(SemiMenuSurface)).topLeft,
        const Offset(152, 122),
      );
      await gesture.up();
    });

    testWidgets('small finger drift within the long-press slop still opens', (
      tester,
    ) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(_menu(nodes: _basicNodes(hits), child: _trigger())),
      );
      final gesture = await tester.startGesture(
        const Offset(150, 120),
        kind: PointerDeviceKind.touch,
      );
      await gesture.moveBy(const Offset(4, 4));
      await tester.pump(kSemiContextMenuLongPressDelay);
      await _settle(tester);
      expect(find.byType(SemiMenuSurface), findsOneWidget);
      await gesture.up();
    });

    testWidgets('holding the primary mouse button never opens the menu', (
      tester,
    ) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(_menu(nodes: _basicNodes(hits), child: _trigger())),
      );
      final gesture = await tester.startGesture(
        const Offset(150, 120),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(kSemiContextMenuLongPressDelay);
      await _settle(tester);
      expect(find.byType(SemiMenuSurface), findsNothing);
      await gesture.up();
    });

    testWidgets('longPressEnabled false disables touch long-press', (
      tester,
    ) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(
          _menu(
            nodes: _basicNodes(hits),
            longPressEnabled: false,
            child: _trigger(),
          ),
        ),
      );
      final gesture = await tester.startGesture(
        const Offset(150, 120),
        kind: PointerDeviceKind.touch,
      );
      await tester.pump(kSemiContextMenuLongPressDelay);
      await _settle(tester);
      expect(find.byType(SemiMenuSurface), findsNothing);
      await gesture.up();
    });

    testWidgets('moving the finger cancels the long-press', (tester) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(_menu(nodes: _basicNodes(hits), child: _trigger())),
      );
      final gesture = await tester.startGesture(
        const Offset(150, 120),
        kind: PointerDeviceKind.touch,
      );
      await gesture.moveBy(const Offset(20, 20));
      await tester.pump(const Duration(milliseconds: 700));
      await _settle(tester);
      expect(find.byType(SemiMenuSurface), findsNothing);
      await gesture.up();
    });

    testWidgets('controlled visible drives the menu', (tester) async {
      final changes = <bool>[];
      final hits = <String>[];
      final visible = ValueNotifier<bool>(false);
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder<bool>(
            valueListenable: visible,
            builder: (context, value, _) => _menu(
              nodes: _basicNodes(hits),
              visible: value,
              onVisibleChange: changes.add,
              child: _trigger(),
            ),
          ),
        ),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      expect(find.byType(SemiMenuSurface), findsNothing);
      expect(changes, [true]);
      // Controlled mode: the parent drives visibility, interactions only
      // report.
      visible.value = true;
      await _settle(tester);
      expect(find.byType(SemiMenuSurface), findsOneWidget);
      visible.value = false;
      await _settle(tester);
      expect(find.byType(SemiMenuSurface), findsNothing);
      // Parent-driven flips do not echo through onVisibleChange (events only
      // notify, like SemiDropdown).
      expect(changes, [true]);
    });

    testWidgets('onShowAt overrides the gesture anchor on each show', (
      tester,
    ) async {
      var calls = 0;
      final hits = <String>[];
      await tester.pumpWidget(
        _app(
          _menu(
            nodes: _basicNodes(hits),
            onShowAt: () {
              calls += 1;
              return const Offset(300, 400);
            },
            child: _trigger(),
          ),
        ),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      expect(calls, 1);
      expect(
        tester.getRect(find.byType(SemiMenuSurface)).topLeft,
        const Offset(302, 402),
      );
      // Re-triggering while open closes on down and opens on up; each new
      // show consults onShowAt and still uses its returned position.
      await _rightClickAt(tester, const Offset(300, 200));
      expect(calls, 2);
      expect(
        tester.getRect(find.byType(SemiMenuSurface)).topLeft,
        const Offset(302, 402),
      );
    });

    testWidgets('a null onShowAt result falls back to the gesture anchor', (
      tester,
    ) async {
      var calls = 0;
      final hits = <String>[];
      await tester.pumpWidget(
        _app(
          _menu(
            nodes: _basicNodes(hits),
            onShowAt: () {
              calls += 1;
              return null;
            },
            child: _trigger(),
          ),
        ),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      expect(calls, 1);
      expect(
        tester.getRect(find.byType(SemiMenuSurface)).topLeft,
        const Offset(152, 122),
      );
    });

    testWidgets('controlled shows call onShowAt once and use its position', (
      tester,
    ) async {
      var calls = 0;
      final changes = <bool>[];
      final visible = ValueNotifier<bool>(true);
      final hits = <String>[];
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder<bool>(
            valueListenable: visible,
            builder: (context, value, _) => _menu(
              nodes: _basicNodes(hits),
              visible: value,
              onVisibleChange: changes.add,
              onShowAt: () {
                calls += 1;
                return calls.isOdd
                    ? const Offset(300, 400)
                    : const Offset(200, 300);
              },
              child: _trigger(),
            ),
          ),
        ),
      );
      await _settle(tester);
      expect(calls, 1);
      expect(
        tester.getRect(find.byType(SemiMenuSurface)).topLeft,
        const Offset(302, 402),
      );

      visible.value = false;
      await _settle(tester);
      visible.value = true;
      await _settle(tester);
      expect(calls, 2);
      expect(
        tester.getRect(find.byType(SemiMenuSurface)).topLeft,
        const Offset(202, 302),
      );
      expect(changes, isEmpty);
    });

    testWidgets(
      'controlled gesture show calls onShowAt once and overrides it',
      (tester) async {
        var calls = 0;
        final changes = <bool>[];
        final visible = ValueNotifier<bool>(false);
        final hits = <String>[];
        await tester.pumpWidget(
          _app(
            ValueListenableBuilder<bool>(
              valueListenable: visible,
              builder: (context, value, _) => _menu(
                nodes: _basicNodes(hits),
                visible: value,
                onVisibleChange: (value) {
                  changes.add(value);
                  visible.value = value;
                },
                onShowAt: () {
                  calls += 1;
                  return const Offset(300, 400);
                },
                child: _trigger(),
              ),
            ),
          ),
        );
        await _rightClickAt(tester, const Offset(150, 120));
        expect(changes, [true]);
        expect(calls, 1);
        expect(
          tester.getRect(find.byType(SemiMenuSurface)).topLeft,
          const Offset(302, 402),
        );
      },
    );

    testWidgets('controlled re-click reanchors after visibility round trip', (
      tester,
    ) async {
      var showAt = const Offset(150, 120);
      final changes = <bool>[];
      final visible = ValueNotifier<bool>(true);
      final hits = <String>[];
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder<bool>(
            valueListenable: visible,
            builder: (context, value, _) => _menu(
              nodes: _basicNodes(hits),
              visible: value,
              motion: true,
              onVisibleChange: (value) {
                changes.add(value);
                visible.value = value;
              },
              onShowAt: () => showAt,
              child: _trigger(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byType(SemiMenuSurface)).topLeft,
        const Offset(152, 122),
      );
      showAt = const Offset(300, 200);
      await _rightClickAt(tester, const Offset(300, 200));
      await tester.pumpAndSettle();
      expect(find.byType(SemiMenuSurface), findsOneWidget);
      expect(changes, [false, true]);
      expect(
        tester.getRect(find.byType(SemiMenuSurface)).topLeft,
        const Offset(302, 202),
      );
    });

    testWidgets('controlled open menu ignores outside-close and reanchors', (
      tester,
    ) async {
      var showAt = const Offset(150, 120);
      final hits = <String>[];
      await tester.pumpWidget(
        _app(
          _menu(
            nodes: _basicNodes(hits),
            visible: true,
            motion: true,
            onShowAt: () => showAt,
            child: _trigger(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      showAt = const Offset(300, 200);
      await _rightClickAt(tester, const Offset(300, 200));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byType(SemiMenuSurface)).topLeft,
        const Offset(302, 202),
      );
    });

    testWidgets('manual controlled open from child secondary tap reanchors', (
      tester,
    ) async {
      var open = false;
      var showAt = const Offset(150, 120);
      late StateSetter setHarnessState;
      final hits = <String>[];
      await tester.pumpWidget(
        _app(
          StatefulBuilder(
            builder: (context, setState) {
              setHarnessState = setState;
              return _menu(
                nodes: _basicNodes(hits),
                visible: open,
                motion: true,
                onVisibleChange: (value) {
                  if (value) return;
                  setHarnessState(() => open = value);
                },
                onShowAt: () => showAt,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onSecondaryTapUp: (details) {
                    showAt = details.globalPosition;
                  },
                  onSecondaryTap: () {
                    scheduleMicrotask(() => setHarnessState(() => open = true));
                  },
                  child: _trigger(),
                ),
              );
            },
          ),
        ),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byType(SemiMenuSurface)).topLeft,
        const Offset(152, 122),
      );

      await _rightClickAt(tester, const Offset(300, 200));
      await tester.pumpAndSettle();
      expect(find.byType(SemiMenuSurface), findsOneWidget);
      expect(
        tester.getRect(find.byType(SemiMenuSurface)).topLeft,
        const Offset(302, 202),
      );
    });

    testWidgets(
      'manual controlled open reanchors when down crosses a frame before up',
      (tester) async {
        var open = false;
        var showAt = const Offset(150, 120);
        late StateSetter setHarnessState;
        final hits = <String>[];
        await tester.pumpWidget(
          _app(
            StatefulBuilder(
              builder: (context, setState) {
                setHarnessState = setState;
                return _menu(
                  nodes: _basicNodes(hits),
                  visible: open,
                  motion: true,
                  onVisibleChange: (value) {
                    if (value) return;
                    setHarnessState(() => open = value);
                  },
                  onShowAt: () => showAt,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onSecondaryTapUp: (details) {
                      showAt = details.globalPosition;
                    },
                    onSecondaryTap: () {
                      scheduleMicrotask(
                        () => setHarnessState(() => open = true),
                      );
                    },
                    child: _trigger(),
                  ),
                );
              },
            ),
          ),
        );
        await _rightClickAt(tester, const Offset(150, 120));
        await tester.pumpAndSettle();
        expect(
          tester.getRect(find.byType(SemiMenuSurface)).topLeft,
          const Offset(152, 122),
        );

        final gesture = await tester.startGesture(
          const Offset(300, 200),
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
        expect(find.byType(SemiMenuSurface), findsOneWidget);
        expect(
          tester.getRect(find.byType(SemiMenuSurface)).topLeft,
          const Offset(302, 202),
        );
      },
    );

    testWidgets('controlled hide animates without a build-phase error', (
      tester,
    ) async {
      // Regression: a prop-driven `visible: false` reaches `didUpdateWidget`
      // while the parent builds; starting the reverse animation there used to
      // mark the overlay transitions dirty mid-build.
      final hits = <String>[];
      final visible = ValueNotifier<bool>(true);
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder<bool>(
            valueListenable: visible,
            builder: (context, value, _) => SemiContextMenu(
              nodes: _basicNodes(hits),
              visible: value,
              child: _trigger(),
            ),
          ),
        ),
      );
      await _settle(tester);
      await tester.pump(const Duration(milliseconds: 200));
      await _settle(tester);
      expect(find.byType(SemiMenuSurface), findsOneWidget);
      visible.value = false;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.byType(SemiMenuSurface), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('closing the menu restores the previously focused node', (
      tester,
    ) async {
      final node = FocusNode();
      addTearDown(node.dispose);
      await tester.pumpWidget(
        _app(
          _menu(
            nodes: _basicNodes(<String>[]),
            child: Focus(focusNode: node, child: _trigger()),
          ),
        ),
      );
      node.requestFocus();
      await tester.pump();
      expect(node.hasFocus, isTrue);
      await _rightClickAt(tester, const Offset(150, 120));
      expect(find.byType(SemiMenuSurface), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester);
      expect(find.byType(SemiMenuSurface), findsNothing);
      expect(node.hasFocus, isTrue);
    });

    testWidgets('renders without any Material dependency', (tester) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(_menu(nodes: _basicNodes(hits), child: _trigger())),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      expect(find.byType(SemiMenuSurface), findsOneWidget);
      expect(find.byType(MaterialApp), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('items', () {
    testWidgets('tapping an item fires onTap and closes', (tester) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(_menu(nodes: _basicNodes(hits), child: _trigger())),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      await tester.tap(find.text('Item A'));
      await _settle(tester);
      expect(hits, ['A']);
      expect(find.byType(SemiMenuSurface), findsNothing);
    });

    testWidgets('disabled items never fire and keep the menu open', (
      tester,
    ) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(
          _menu(
            nodes: [
              SemiDropdownItemData(
                name: 'Off',
                disabled: true,
                onTap: () => hits.add('off'),
              ),
              SemiDropdownItemData(name: 'On', onTap: () => hits.add('on')),
            ],
            child: _trigger(),
          ),
        ),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      await tester.tap(find.text('Off'));
      await tester.pump();
      expect(hits, isEmpty);
      expect(find.byType(SemiMenuSurface), findsOneWidget);
    });

    testWidgets('titles and dividers render', (tester) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(
          _menu(
            nodes: [
              const SemiDropdownTitleData('Group 1'),
              ..._basicNodes(hits),
            ],
            child: _trigger(),
          ),
        ),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      expect(find.text('Group 1'), findsOneWidget);
      expect(
        find.byWidgetPredicate((w) => w is SizedBox && w.height == 1),
        findsOneWidget,
      );
    });

    testWidgets('checkbox rows toggle and close', (tester) async {
      final checkedChanges = <bool>[];
      await tester.pumpWidget(
        _app(
          _menu(
            nodes: [
              SemiDropdownCheckboxItemData(
                name: 'Option',
                checked: true,
                onCheckedChange: checkedChanges.add,
              ),
            ],
            child: _trigger(),
          ),
        ),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      await tester.tap(find.text('Option'));
      await _settle(tester);
      expect(checkedChanges, [false]);
      expect(find.byType(SemiMenuSurface), findsNothing);
    });

    testWidgets('indeterminate checkbox activates to true', (tester) async {
      final checkedChanges = <bool>[];
      await tester.pumpWidget(
        _app(
          _menu(
            nodes: [
              SemiDropdownCheckboxItemData(
                name: 'Option',
                indeterminate: true,
                onCheckedChange: checkedChanges.add,
              ),
            ],
            child: _trigger(),
          ),
        ),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      await tester.tap(find.text('Option'));
      await _settle(tester);
      expect(checkedChanges, [true]);
    });

    testWidgets('radio rows report their value', (tester) async {
      final values = <String>[];
      await tester.pumpWidget(
        _app(
          _menu(
            nodes: [
              SemiDropdownRadioGroupData(
                value: 'a',
                onValueChange: values.add,
                children: const [
                  SemiDropdownRadioItemData(value: 'a', name: 'Choice A'),
                  SemiDropdownRadioItemData(value: 'b', name: 'Choice B'),
                ],
              ),
            ],
            child: _trigger(),
          ),
        ),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      await tester.tap(find.text('Choice B'));
      await _settle(tester);
      expect(values, ['b']);
      expect(find.byType(SemiMenuSurface), findsNothing);
    });
  });

  group('submenu', () {
    List<SemiDropdownNode> submenuNodes(List<String> hits) => [
      SemiDropdownItemData(name: 'Plain', onTap: () => hits.add('plain')),
      SemiDropdownSubmenuItemData(
        name: 'Open more',
        children: [
          SemiDropdownItemData(name: 'Nested', onTap: () => hits.add('nested')),
        ],
      ),
      SemiDropdownItemData(name: 'Tail', onTap: () => hits.add('tail')),
    ];

    testWidgets('submenu chevron sits at the end of the row', (tester) async {
      await tester.pumpWidget(
        _app(
          _menu(
            nodes: <SemiDropdownNode>[
              const SemiDropdownItemData(
                name: 'A noticeably longer plain menu item than the rest',
              ),
              const SemiDropdownSubmenuItemData(
                name: 'Open more',
                children: <SemiDropdownNode>[
                  SemiDropdownItemData(name: 'Nested'),
                ],
              ),
            ],
            child: _trigger(),
          ),
        ),
      );
      await _rightClickAt(
        tester,
        const Offset(150, 120),
        kind: PointerDeviceKind.touch,
      );

      final row = find.ancestor(
        of: find.text('Open more'),
        matching: find.byType(SemiMenuRow),
      );
      final arrow = find.descendant(
        of: row,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is SemiIcon && widget.data == SemiIcons.chevronRight,
        ),
      );
      expect(arrow, findsOneWidget);
      // Upstream `IconChevronRight style={{ marginLeft: 'auto' }}` pins the
      // chevron to the row end: only the 16px row end padding is left.
      expect(tester.getRect(row).right - tester.getRect(arrow).right, 16);
    });

    testWidgets('hovering a submenu row opens it after 100ms', (tester) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(_menu(nodes: submenuNodes(hits), child: _trigger())),
      );
      await _rightClickAt(
        tester,
        const Offset(150, 120),
        kind: PointerDeviceKind.touch,
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(-10, -10));
      addTearDown(mouse.removePointer);
      await tester.pump();
      await mouse.moveTo(tester.getCenter(find.text('Open more')));
      await tester.pump();
      expect(find.text('Nested'), findsNothing);
      await tester.pump(kSemiContextMenuSubmenuOpenDelay);
      await _settle(tester);
      expect(find.text('Nested'), findsOneWidget);
    });

    testWidgets(
      'submenu follows its parent row while the parent menu scrolls',
      (tester) async {
        await tester.pumpWidget(
          _app(
            _menu(
              nodes: [
                SemiDropdownItemData(name: 'Plain', onTap: () {}),
                SemiDropdownSubmenuItemData(
                  name: 'Open more',
                  children: [
                    SemiDropdownItemData(name: 'Nested', onTap: () {}),
                  ],
                ),
                for (var i = 0; i < 50; i++)
                  SemiDropdownItemData(name: 'Item $i', onTap: () {}),
              ],
              child: _trigger(),
            ),
          ),
        );
        await _rightClickAt(
          tester,
          const Offset(150, 120),
          kind: PointerDeviceKind.touch,
        );
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: const Offset(-10, -10));
        addTearDown(mouse.removePointer);
        await tester.pump();
        await mouse.moveTo(tester.getCenter(find.text('Open more')));
        await tester.pump();
        await tester.pump(kSemiContextMenuSubmenuOpenDelay);
        await _settle(tester);
        expect(find.text('Nested'), findsOneWidget);

        // Park the pointer outside every row so the scroll does not hover a
        // different row and close the submenu; the 300ms grace keeps it open.
        await mouse.moveTo(const Offset(5, 5));
        await tester.pump();
        final rowBefore = tester.getRect(find.text('Open more'));
        final submenuBefore = tester.getRect(
          find.ancestor(
            of: find.text('Nested'),
            matching: find.byType(SemiMenuSurface),
          ),
        );
        final rootScrollable = tester.state<ScrollableState>(
          find.descendant(
            of: find.byType(SemiMenuSurface).first,
            matching: find.byType(Scrollable),
          ),
        );
        // Scroll only a little: the parent row must stay inside the viewport
        // (a row scrolled above the top would clamp the submenu to the margin).
        rootScrollable.position.jumpTo(24);
        await tester.pump();
        await _settle(tester);
        final rowAfter = tester.getRect(find.text('Open more'));
        final submenuAfter = tester.getRect(
          find.ancestor(
            of: find.text('Nested'),
            matching: find.byType(SemiMenuSurface),
          ),
        );
        expect(rowAfter.top, lessThan(rowBefore.top));
        expect(
          submenuAfter.top - rowAfter.top,
          closeTo(submenuBefore.top - rowBefore.top, 0.5),
        );
        expect(submenuAfter.top, lessThan(submenuBefore.top));
        // Drain the submenu grace timer.
        await tester.pump(kSemiContextMenuSubmenuCloseDelay);
        await _settle(tester);
        expect(find.text('Nested'), findsNothing);
      },
    );

    testWidgets('hovering another row closes the open submenu', (tester) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(_menu(nodes: submenuNodes(hits), child: _trigger())),
      );
      await _rightClickAt(
        tester,
        const Offset(150, 120),
        kind: PointerDeviceKind.touch,
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(-10, -10));
      addTearDown(mouse.removePointer);
      await tester.pump();
      await mouse.moveTo(tester.getCenter(find.text('Open more')));
      await tester.pump();
      await tester.pump(kSemiContextMenuSubmenuOpenDelay);
      await _settle(tester);
      expect(find.text('Nested'), findsOneWidget);
      await mouse.moveTo(tester.getCenter(find.text('Tail')));
      await tester.pump();
      await _settle(tester);
      expect(find.text('Nested'), findsNothing);
    });

    testWidgets('leaving every row keeps the submenu for the 300ms grace', (
      tester,
    ) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(_menu(nodes: submenuNodes(hits), child: _trigger())),
      );
      await _rightClickAt(
        tester,
        const Offset(150, 120),
        kind: PointerDeviceKind.touch,
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(-10, -10));
      addTearDown(mouse.removePointer);
      await tester.pump();
      await mouse.moveTo(tester.getCenter(find.text('Open more')));
      await tester.pump();
      await tester.pump(kSemiContextMenuSubmenuOpenDelay);
      await _settle(tester);
      expect(find.text('Nested'), findsOneWidget);
      await mouse.moveTo(const Offset(-10, -10));
      await tester.pump();
      await tester.pump(
        kSemiContextMenuSubmenuCloseDelay - const Duration(milliseconds: 1),
      );
      expect(find.text('Nested'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1));
      await _settle(tester);
      expect(find.text('Nested'), findsNothing);
    });

    testWidgets('clicking a submenu row toggles its child menu', (
      tester,
    ) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(_menu(nodes: submenuNodes(hits), child: _trigger())),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      await tester.tap(find.text('Open more'));
      await _settle(tester);
      expect(find.text('Nested'), findsOneWidget);
      await tester.tap(find.text('Open more'));
      await _settle(tester);
      expect(find.text('Nested'), findsNothing);
    });

    testWidgets('keyboard opens and closes the submenu', (tester) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(_menu(nodes: submenuNodes(hits), child: _trigger())),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      // Down → Plain, Down → Open more, ArrowRight opens with focus inside.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await _settle(tester);
      expect(find.text('Nested'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _settle(tester);
      expect(hits, ['nested']);
      expect(find.byType(SemiMenuSurface), findsNothing);
    });

    testWidgets('ArrowLeft closes the submenu and refocuses its trigger', (
      tester,
    ) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(_menu(nodes: submenuNodes(hits), child: _trigger())),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await _settle(tester);
      expect(find.text('Nested'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await _settle(tester);
      expect(find.text('Nested'), findsNothing);
      // Enter re-opens the submenu: the highlight is back on its trigger row.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _settle(tester);
      expect(find.text('Nested'), findsOneWidget);
    });

    testWidgets('hover-opening a submenu does not steal keyboard focus', (
      tester,
    ) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(_menu(nodes: submenuNodes(hits), child: _trigger())),
      );
      await _rightClickAt(
        tester,
        const Offset(150, 120),
        kind: PointerDeviceKind.touch,
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(-10, -10));
      addTearDown(mouse.removePointer);
      await tester.pump();
      await mouse.moveTo(tester.getCenter(find.text('Open more')));
      await tester.pump();
      await tester.pump(kSemiContextMenuSubmenuOpenDelay);
      await _settle(tester);
      expect(find.text('Nested'), findsOneWidget);
      // Focus stayed on the root menu: Down moves from the hovered submenu
      // row to Tail and Enter activates Tail (focus inside the child would
      // activate Nested instead).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _settle(tester);
      expect(hits, ['tail']);
    });

    testWidgets(
      'closing a keyboard-opened submenu by hover keeps focus in the menu',
      (tester) async {
        final hits = <String>[];
        await tester.pumpWidget(
          _app(_menu(nodes: submenuNodes(hits), child: _trigger())),
        );
        await _rightClickAt(
          tester,
          const Offset(150, 120),
          kind: PointerDeviceKind.touch,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await _settle(tester);
        expect(find.text('Nested'), findsOneWidget);

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: const Offset(-10, -10));
        addTearDown(mouse.removePointer);
        await tester.pump();
        // Moving to another parent row closes the submenu via hover.
        await mouse.moveTo(tester.getCenter(find.text('Tail')));
        await tester.pump();
        await _settle(tester);
        expect(find.text('Nested'), findsNothing);

        // The parent menu is still keyboard-operable: Tail wraps to Plain.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await _settle(tester);
        expect(hits, ['plain']);
        expect(find.byType(SemiMenuSurface), findsNothing);
      },
    );
  });

  group('keyboard', () {
    testWidgets('arrows cycle the highlight and Enter activates', (
      tester,
    ) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(
          _menu(
            nodes: [
              SemiDropdownItemData(name: 'A', onTap: () => hits.add('A')),
              SemiDropdownItemData(
                name: 'Off',
                disabled: true,
                onTap: () => hits.add('Off'),
              ),
              SemiDropdownItemData(name: 'B', onTap: () => hits.add('B')),
            ],
            child: _trigger(),
          ),
        ),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(hits, ['A']);
      await _rightClickAt(tester, const Offset(150, 120));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(hits, ['A', 'B']);
      await _rightClickAt(tester, const Offset(150, 120));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      // Disabled rows are skipped: the second Down lands on B.
      expect(hits, ['A', 'B', 'B']);
    });

    testWidgets('Home and End jump to the edge rows', (tester) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(
          _menu(
            nodes: [
              for (final name in ['A', 'B', 'C'])
                SemiDropdownItemData(name: name, onTap: () => hits.add(name)),
            ],
            child: _trigger(),
          ),
        ),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(hits, ['C']);
      await _rightClickAt(tester, const Offset(150, 120));
      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(hits, ['C', 'A']);
    });

    testWidgets('typeahead matches the typed prefix with wrap-around', (
      tester,
    ) async {
      final hits = <String>[];
      await tester.pumpWidget(
        _app(
          _menu(
            nodes: [
              for (final name in ['Apple', 'Bravo', 'Bridge', 'Cherry'])
                SemiDropdownItemData(name: name, onTap: () => hits.add(name)),
            ],
            child: _trigger(),
          ),
        ),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(hits, ['Bravo']);
    });
  });

  group('viewport overflow', () {
    List<SemiDropdownNode> manyNodes() => [
      for (var i = 0; i < 50; i++)
        SemiDropdownItemData(name: 'Item $i', onTap: () {}),
    ];

    testWidgets('a menu taller than the viewport is capped and wheel-scrolls', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(_menu(nodes: manyNodes(), child: _trigger())),
      );
      await _rightClickAt(tester, const Offset(150, 120));

      // The popup is bounded to the viewport (8px margin) instead of being
      // laid out at full content height and clipped at the window edge.
      final rect = tester.getRect(find.byType(SemiMenuSurface));
      expect(rect.top, greaterThanOrEqualTo(8));
      expect(rect.bottom, lessThanOrEqualTo(600 - 8));
      expect(rect.height, lessThanOrEqualTo(600 - 16));

      // The clipped tail is reachable by scrolling the menu body.
      final scrollable = tester.state<ScrollableState>(
        find.descendant(
          of: find.byType(SemiMenuSurface),
          matching: find.byType(Scrollable),
        ),
      );
      expect(scrollable.position.maxScrollExtent, greaterThan(0));

      // Mouse wheel over the menu scrolls it (not the page underneath).
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      pointer.hover(rect.center);
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 300)));
      await tester.pump();
      expect(scrollable.position.pixels, greaterThan(0));

      // Scrolling to the end reveals the tail rows inside the capped surface.
      scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
      await tester.pump();
      final lastRow = tester.getRect(find.text('Item 49'));
      expect(lastRow.top, greaterThanOrEqualTo(rect.top - 0.5));
      expect(lastRow.bottom, lessThanOrEqualTo(rect.bottom + 0.5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a tall menu caps beside its anchor instead of jumping to top', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          _menu(
            nodes: manyNodes(),
            onShowAt: () => const Offset(55.5, 157.9),
            child: _trigger(),
          ),
        ),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      final rect = tester.getRect(find.byType(SemiMenuSurface));
      // The cap must come from the larger side beside the anchor, not from the
      // whole viewport: otherwise the flip+clamp puts a tall menu at y=8 even
      // though the anchor itself is valid.
      expect(rect.left, closeTo(57.5, 0.01));
      expect(rect.top, closeTo(159.9, 0.01));
      expect(rect.bottom, lessThanOrEqualTo(600 - 8 + 0.01));
      final scrollable = tester.state<ScrollableState>(
        find.descendant(
          of: find.byType(SemiMenuSurface),
          matching: find.byType(Scrollable),
        ),
      );
      expect(scrollable.position.maxScrollExtent, greaterThan(0));
    });

    testWidgets('parent rebuild with a fresh node list keeps scroll offset', (
      tester,
    ) async {
      final rebuild = ValueNotifier<int>(0);
      addTearDown(rebuild.dispose);
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder<int>(
            valueListenable: rebuild,
            builder: (context, _, _) =>
                _menu(nodes: manyNodes(), child: _trigger()),
          ),
        ),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      ScrollableState scrollable() => tester.state<ScrollableState>(
        find.descendant(
          of: find.byType(SemiMenuSurface),
          matching: find.byType(Scrollable),
        ),
      );
      expect(scrollable().position.maxScrollExtent, greaterThan(0));
      scrollable().position.jumpTo(scrollable().position.maxScrollExtent);
      await tester.pump();
      final before = scrollable().position.pixels;
      expect(before, greaterThan(0));

      // Recreating equal nodes (as a parent build commonly does) must not
      // replace the mounted surface/scrollable.
      rebuild.value += 1;
      await tester.pumpAndSettle();
      expect(scrollable().position.pixels, before);
      expect(find.byType(SemiMenuSurface), findsOneWidget);
    });

    testWidgets('a short menu is not capped and does not scroll', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(_menu(nodes: _basicNodes(<String>[]), child: _trigger())),
      );
      await _rightClickAt(tester, const Offset(150, 120));
      // Position/cap behavior is unchanged when the content already fits.
      expect(
        tester.getRect(find.byType(SemiMenuSurface)).topLeft,
        const Offset(152, 122),
      );
      final scrollable = tester.state<ScrollableState>(
        find.descendant(
          of: find.byType(SemiMenuSurface),
          matching: find.byType(Scrollable),
        ),
      );
      expect(scrollable.position.maxScrollExtent, 0);
    });
  });
}
