import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

const _kTrigger = Key('trigger');

/// Opaque box so taps and hovers always hit the trigger subtree.
Widget _trigger() => Listener(
  behavior: HitTestBehavior.opaque,
  onPointerDown: (_) {},
  child: const SizedBox(key: _kTrigger, width: 40, height: 20),
);

Widget _app(
  Widget body, {
  SemiTooltipThemeData tooltipTheme = const SemiTooltipThemeData(),
  TextDirection textDirection = TextDirection.ltr,
  Alignment alignment = Alignment.center,
  Key? overlayKey,
}) => SemiTheme(
  data: const SemiThemeData.light(),
  child: SemiTooltipTheme(
    data: tooltipTheme,
    child: Directionality(
      textDirection: textDirection,
      child: Overlay(
        key: overlayKey,
        initialEntries: [
          OverlayEntry(
            builder: (context) => Align(alignment: alignment, child: body),
          ),
        ],
      ),
    ),
  ),
);

/// Frame 1 inserts the overlay entry, frame 2 measures and positions it,
/// frame 3 renders it in place.
Future<void> _settleOpen(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

SemiTooltipPopup _popup(WidgetTester tester) =>
    tester.widget<SemiTooltipPopup>(find.byType(SemiTooltipPopup));

/// Every semantics node the platform may offer as a focus target. A non-null
/// `isFocused` tristate is the post-3.36 spelling of the old `isFocusable`
/// flag (see the DataGrid semantics tests).
List<SemanticsNode> _focusableSemantics(WidgetTester tester) {
  final owner = tester.binding.renderViews
      .map((view) => view.owner?.semanticsOwner)
      .firstWhere((candidate) => candidate != null)!;
  final root = owner.rootSemanticsNode!;
  final found = <SemanticsNode>[];
  void visit(SemanticsNode node) {
    final flags = node.getSemanticsData().flagsCollection;
    if (flags.isFocused != ui.Tristate.none) found.add(node);
    for (final child in node.debugListChildrenInOrder(
      DebugSemanticsDumpOrder.traversalOrder,
    )) {
      visit(child);
    }
  }

  visit(root);
  return found;
}

void main() {
  testWidgets('click shows the popup and clickToHide hides it', (tester) async {
    final log = <bool>[];
    await tester.pumpWidget(
      _app(
        SemiTooltip(
          trigger: SemiTooltipTrigger.click,
          clickToHide: true,
          motion: false,
          onVisibleChange: log.add,
          content: const Text('Hint'),
          child: _trigger(),
        ),
      ),
    );
    await tester.tap(find.byKey(_kTrigger), warnIfMissed: false);
    await _settleOpen(tester);
    expect(find.byType(SemiTooltipPopup), findsOneWidget);
    expect(log, [true]);

    await tester.tap(find.byType(SemiTooltipPopup), warnIfMissed: false);
    await tester.pump();
    expect(find.byType(SemiTooltipPopup), findsNothing);
    expect(log, [true, false]);
  });

  testWidgets('click trigger cancels a press moved past touch slop', (
    tester,
  ) async {
    const key = Key('big-trigger');
    await tester.pumpWidget(
      _app(
        SemiTooltip(
          trigger: SemiTooltipTrigger.click,
          motion: false,
          content: const Text('Hint'),
          child: const SizedBox(key: key, width: 120, height: 120),
        ),
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(key)),
    );
    await tester.pump();
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    await gesture.up();
    await _settleOpen(tester);
    expect(find.byType(SemiTooltipPopup), findsNothing);
  });

  testWidgets('click trigger still opens when moving within touch slop', (
    tester,
  ) async {
    const key = Key('big-trigger');
    await tester.pumpWidget(
      _app(
        SemiTooltip(
          trigger: SemiTooltipTrigger.click,
          motion: false,
          content: const Text('Hint'),
          child: const SizedBox(key: key, width: 120, height: 120),
        ),
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(key)),
    );
    await tester.pump();
    await gesture.moveBy(const Offset(10, 0));
    await tester.pump();
    await gesture.up();
    await _settleOpen(tester);
    expect(find.byType(SemiTooltipPopup), findsOneWidget);
  });

  testWidgets('click trigger ignores non-primary buttons', (tester) async {
    await tester.pumpWidget(
      _app(
        SemiTooltip(
          trigger: SemiTooltipTrigger.click,
          motion: false,
          content: const Text('Hint'),
          child: _trigger(),
        ),
      ),
    );
    await tester.tap(
      find.byKey(_kTrigger),
      buttons: kSecondaryMouseButton,
      warnIfMissed: false,
    );
    await tester.pump();
    expect(find.byType(SemiTooltipPopup), findsNothing);
  });

  testWidgets('click trigger cancels when pressed buttons change', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        SemiTooltip(
          trigger: SemiTooltipTrigger.click,
          motion: false,
          content: const Text('Hint'),
          child: _trigger(),
        ),
      ),
    );
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    final position = tester.getCenter(find.byKey(_kTrigger));
    await tester.sendEventToBinding(pointer.down(position));
    await tester.sendEventToBinding(
      pointer.move(
        position + const Offset(2, 0),
        buttons: kPrimaryButton | kSecondaryMouseButton,
      ),
    );
    await tester.sendEventToBinding(pointer.up());
    await _settleOpen(tester);
    expect(find.byType(SemiTooltipPopup), findsNothing);
  });

  testWidgets('only the click trigger claims taps via SemiGestureDetector', (
    tester,
  ) async {
    for (final trigger in [
      SemiTooltipTrigger.hover,
      SemiTooltipTrigger.focus,
      SemiTooltipTrigger.contextMenu,
      SemiTooltipTrigger.click,
    ]) {
      await tester.pumpWidget(
        _app(
          SemiTooltip(
            trigger: trigger,
            motion: false,
            content: const Text('Hint'),
            child: _trigger(),
          ),
          overlayKey: UniqueKey(),
        ),
      );
      final detector = find.descendant(
        of: find.byType(SemiTooltip),
        matching: find.byType(SemiGestureDetector),
      );
      if (trigger == SemiTooltipTrigger.click) {
        expect(detector, findsOneWidget);
        expect(tester.widget<SemiGestureDetector>(detector).onTap, isNotNull);
      } else {
        expect(detector, findsNothing);
      }
    }
  });

  testWidgets('click outside closes and reports onClickOutSide', (
    tester,
  ) async {
    var outside = 0;
    await tester.pumpWidget(
      _app(
        SemiTooltip(
          trigger: SemiTooltipTrigger.click,
          motion: false,
          onClickOutSide: () => outside++,
          content: const Text('Hint'),
          child: _trigger(),
        ),
      ),
    );
    await tester.tap(find.byKey(_kTrigger), warnIfMissed: false);
    await _settleOpen(tester);
    expect(find.byType(SemiTooltipPopup), findsOneWidget);

    await tester.tapAt(const Offset(5, 5));
    await tester.pump();
    expect(find.byType(SemiTooltipPopup), findsNothing);
    expect(outside, 1);
  });

  testWidgets('hover delays 50/50 and survives the trigger-popup gap', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        SemiTooltip(
          trigger: SemiTooltipTrigger.hover,
          motion: false,
          content: const Text('Hint'),
          child: _trigger(),
        ),
      ),
    );
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);

    final triggerCenter = tester.getCenter(find.byKey(_kTrigger));
    await gesture.moveTo(triggerCenter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 49));
    expect(find.byType(SemiTooltipPopup), findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    await tester.pump();
    expect(find.byType(SemiTooltipPopup), findsOneWidget);

    // Exit the trigger into the gap: the 50ms hide timer starts.
    final gap = Offset(triggerCenter.dx, triggerCenter.dy - 14);
    await gesture.moveTo(gap);
    await tester.pump(const Duration(milliseconds: 30));
    // Enter the popup before the timer elapses: the shared timer is cleared.
    await gesture.moveTo(tester.getRect(find.byType(SemiTooltipPopup)).center);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(SemiTooltipPopup), findsOneWidget);

    // Leave both regions: the 50ms hide delay closes it.
    await gesture.moveTo(const Offset(5, 395));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(find.byType(SemiTooltipPopup), findsNothing);
  });

  testWidgets('hover tooltip ignores synthetic enter under an idle cursor', (
    tester,
  ) async {
    // 宿主 body 经 ValueListenable 交换（Overlay.initialEntries 重建不换
    // 内容，二次 pumpWidget 换不掉子树）。
    final body = ValueNotifier<Widget>(_trigger());
    Widget host() => SemiTheme(
      data: const SemiThemeData.light(),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Overlay(
          initialEntries: [
            OverlayEntry(
              builder: (context) => ValueListenableBuilder<Widget>(
                valueListenable: body,
                builder: (context, value, _) =>
                    Align(alignment: Alignment.center, child: value),
              ),
            ),
          ],
        ),
      ),
    );
    // 光标真实移动到位（无 tooltip 的触发器）。
    await tester.pumpWidget(host());
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    final triggerCenter = tester.getCenter(find.byKey(_kTrigger));
    await gesture.moveTo(triggerCenter);
    await tester.pump();
    // 光标不动，带 tooltip 的触发器换新出现在光标下（收起侧边栏场景）：
    // Flutter 会合成 MouseRegion enter，web mouseenter 不触发——tooltip
    // 不应弹出。
    body.value = SemiTooltip(
      trigger: SemiTooltipTrigger.hover,
      motion: false,
      content: const Text('Hint'),
      child: _trigger(),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(SemiTooltipPopup), findsNothing);
    // 真实移动才算 hover 意图，tooltip 正常显示。
    await gesture.moveTo(triggerCenter + const Offset(1, 0));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump();
    await tester.pump();
    expect(find.byType(SemiTooltipPopup), findsOneWidget);
  });

  testWidgets('hover stays on without oscillating while the popup settles', (
    tester,
  ) async {
    // Regression: the un-positioned popup used to sit at the trigger origin
    // and steal the trigger's hover for a frame — hover-driven tooltips
    // flapped on a 3-frame cycle (the mouse cursor flickered over slider
    // handles). The un-measured popup is IgnorePointer'd until positioned.
    await tester.pumpWidget(
      _app(
        SemiTooltip(
          trigger: SemiTooltipTrigger.hover,
          content: const Text('Hint'),
          child: _trigger(),
        ),
      ),
    );
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    await gesture.moveTo(tester.getCenter(find.byKey(_kTrigger)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 110)); // 50ms delay + show
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        find.byType(SemiTooltipPopup),
        findsOneWidget,
        reason: 'tooltip flapped on frame $i',
      );
    }
  });

  testWidgets('focus shows and blur hides', (tester) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    await tester.pumpWidget(
      _app(
        SemiTooltip(
          trigger: SemiTooltipTrigger.focus,
          motion: false,
          content: const Text('Hint'),
          child: Focus(focusNode: node, child: _trigger()),
        ),
      ),
    );
    node.requestFocus();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    await tester.pump();
    expect(find.byType(SemiTooltipPopup), findsOneWidget);

    node.unfocus();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(find.byType(SemiTooltipPopup), findsNothing);
  });

  testWidgets('visible non-null controls visibility; events only notify', (
    tester,
  ) async {
    final log = <bool>[];
    final visible = ValueNotifier<bool>(false);
    await tester.pumpWidget(
      _app(
        ValueListenableBuilder<bool>(
          valueListenable: visible,
          builder: (context, value, _) => SemiTooltip(
            trigger: SemiTooltipTrigger.click,
            visible: value,
            motion: false,
            onVisibleChange: log.add,
            content: const Text('Hint'),
            child: _trigger(),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(_kTrigger), warnIfMissed: false);
    await _settleOpen(tester);
    expect(find.byType(SemiTooltipPopup), findsNothing);
    expect(log, [true]);

    visible.value = true;
    await _settleOpen(tester);
    expect(find.byType(SemiTooltipPopup), findsOneWidget);

    visible.value = false;
    await tester.pump();
    await tester.pump();
    expect(find.byType(SemiTooltipPopup), findsNothing);
  });

  testWidgets('custom shows only from visible', (tester) async {
    await tester.pumpWidget(
      _app(
        SemiTooltip(
          key: const ValueKey('condition-controlled'),
          trigger: SemiTooltipTrigger.custom,
          visible: true,
          motion: false,
          content: const Text('Hint'),
          child: _trigger(),
        ),
      ),
    );
    await _settleOpen(tester);
    expect(find.byType(SemiTooltipPopup), findsOneWidget);
  });

  testWidgets('afterClose fires once after the leave animation finishes', (
    tester,
  ) async {
    final visible = ValueNotifier<bool>(false);
    var closes = 0;
    await tester.pumpWidget(
      _app(
        ValueListenableBuilder<bool>(
          valueListenable: visible,
          builder: (context, value, _) => SemiTooltip(
            trigger: SemiTooltipTrigger.click,
            visible: value,
            motion: true,
            afterClose: () => closes++,
            content: const Text('Hint'),
            child: _trigger(),
          ),
        ),
      ),
    );
    visible.value = true;
    await _settleOpen(tester);
    await tester.pumpAndSettle();
    expect(find.byType(SemiTooltipPopup), findsOneWidget);
    expect(closes, 0);

    visible.value = false;
    await tester.pump();
    // The leave animation is still running; the overlay has not been removed.
    expect(find.byType(SemiTooltipPopup), findsOneWidget);
    expect(closes, 0);
    await tester.pumpAndSettle();
    expect(find.byType(SemiTooltipPopup), findsNothing);
    expect(closes, 1);
  });

  testWidgets('condition false suppresses event-triggered tooltip', (
    tester,
  ) async {
    final log = <bool>[];
    await tester.pumpWidget(
      _app(
        SemiTooltip(
          trigger: SemiTooltipTrigger.click,
          condition: false,
          onVisibleChange: log.add,
          motion: false,
          content: const Text('Hint'),
          child: _trigger(),
        ),
      ),
    );
    await tester.tap(find.byKey(_kTrigger), warnIfMissed: false);
    await _settleOpen(tester);
    expect(find.byType(SemiTooltipPopup), findsNothing);
    expect(log, isEmpty);
  });

  testWidgets('condition false does not gate controlled visible', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        SemiTooltip(
          trigger: SemiTooltipTrigger.custom,
          condition: false,
          visible: true,
          motion: false,
          content: const Text('Hint'),
          child: _trigger(),
        ),
      ),
    );
    await _settleOpen(tester);
    expect(find.byType(SemiTooltipPopup), findsOneWidget);
  });

  testWidgets('contextMenu opens on secondary tap; outside tap closes', (
    tester,
  ) async {
    var outside = 0;
    await tester.pumpWidget(
      _app(
        SemiTooltip(
          trigger: SemiTooltipTrigger.contextMenu,
          motion: false,
          onClickOutSide: () => outside++,
          content: const Text('Hint'),
          child: _trigger(),
        ),
      ),
    );
    await tester.tap(
      find.byKey(_kTrigger),
      buttons: kSecondaryMouseButton,
      warnIfMissed: false,
    );
    await _settleOpen(tester);
    expect(find.byType(SemiTooltipPopup), findsOneWidget);

    await tester.tapAt(const Offset(5, 5));
    await tester.pump();
    expect(find.byType(SemiTooltipPopup), findsNothing);
    expect(outside, 1);
  });

  testWidgets('Escape is consumed only when it can close', (tester) async {
    for (final c in [
      (visible: false, closeOnEsc: true, parent: 1, esc: 0),
      (visible: true, closeOnEsc: false, parent: 1, esc: 0),
      (visible: true, closeOnEsc: true, parent: 0, esc: 1),
    ]) {
      var parent = 0;
      var esc = 0;
      // A fresh overlay per case: OverlayEntry does not rebuild on pumpWidget.
      await tester.pumpWidget(
        KeyedSubtree(
          key: UniqueKey(),
          child: _app(
            Focus(
              onKeyEvent: (node, event) {
                if (event is KeyDownEvent) parent++;
                return KeyEventResult.ignored;
              },
              child: SemiTooltip(
                trigger: SemiTooltipTrigger.custom,
                visible: c.visible,
                closeOnEsc: c.closeOnEsc,
                motion: false,
                onEscKeyDown: () => esc++,
                content: const Text('Hint'),
                child: Focus(autofocus: true, child: _trigger()),
              ),
            ),
          ),
        ),
      );
      await _settleOpen(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(
        parent,
        c.parent,
        reason: 'visible=${c.visible} closeOnEsc=${c.closeOnEsc}',
      );
      expect(
        esc,
        c.esc,
        reason: 'visible=${c.visible} closeOnEsc=${c.closeOnEsc}',
      );
    }
  });

  testWidgets('show requested during the hide animation is replayed', (
    tester,
  ) async {
    final visible = ValueNotifier<bool>(true);
    await tester.pumpWidget(
      _app(
        ValueListenableBuilder<bool>(
          valueListenable: visible,
          builder: (context, value, _) => SemiTooltip(
            trigger: SemiTooltipTrigger.custom,
            visible: value,
            content: const Text('tip'),
            child: _trigger(),
          ),
        ),
      ),
    );
    await _settleOpen(tester);
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.byType(SemiTooltipPopup), findsOneWidget);

    visible.value = false;
    await tester.pump(); // hide animation starts
    visible.value = true;
    await tester.pump(); // parked as pending show
    await tester.pump(const Duration(milliseconds: 150)); // replay
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.byType(SemiTooltipPopup), findsOneWidget);
  });

  testWidgets('a later hide stays the final request', (tester) async {
    final visible = ValueNotifier<bool>(true);
    await tester.pumpWidget(
      _app(
        ValueListenableBuilder<bool>(
          valueListenable: visible,
          builder: (context, value, _) => SemiTooltip(
            trigger: SemiTooltipTrigger.custom,
            visible: value,
            content: const Text('tip'),
            child: _trigger(),
          ),
        ),
      ),
    );
    await _settleOpen(tester);
    await tester.pump(const Duration(milliseconds: 150));

    visible.value = false;
    await tester.pump();
    visible.value = true;
    await tester.pump();
    visible.value = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    expect(find.byType(SemiTooltipPopup), findsNothing);
  });

  testWidgets('uncontrolled hover reopens during the hide animation', (
    tester,
  ) async {
    final log = <bool>[];
    await tester.pumpWidget(
      _app(
        SemiTooltip(
          trigger: SemiTooltipTrigger.hover,
          mouseEnterDelay: Duration.zero,
          mouseLeaveDelay: Duration.zero,
          onVisibleChange: log.add,
          content: const Text('Hint'),
          child: _trigger(),
        ),
      ),
    );
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    final triggerCenter = tester.getCenter(find.byKey(_kTrigger));
    await gesture.moveTo(triggerCenter);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    // One more frame lets the ticker advance past its first tick so the show
    // animation actually reaches its end before we leave.
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.byType(SemiTooltipPopup), findsOneWidget);
    expect(log, [true]);

    // Leave: the 100ms hide reverse animation starts while the overlay entry
    // is still alive.
    await gesture.moveTo(const Offset(5, 5));
    await tester.pump();
    expect(find.byType(SemiTooltipPopup), findsOneWidget);
    expect(log, [true, false]);

    // Re-enter mid-hide: the show request must be parked and replayed when the
    // reverse animation finishes, not swallowed because `_entry != null`.
    await gesture.moveTo(triggerCenter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(find.byType(SemiTooltipPopup), findsOneWidget);
    expect(log, [true, false, true]);
  });

  testWidgets('motion disabled reopens immediately', (tester) async {
    final visible = ValueNotifier<bool>(true);
    await tester.pumpWidget(
      _app(
        ValueListenableBuilder<bool>(
          valueListenable: visible,
          builder: (context, value, _) => SemiTooltip(
            trigger: SemiTooltipTrigger.custom,
            visible: value,
            motion: false,
            content: const Text('tip'),
            child: _trigger(),
          ),
        ),
      ),
    );
    await _settleOpen(tester);
    expect(find.byType(SemiTooltipPopup), findsOneWidget);

    visible.value = false;
    await tester.pump();
    await tester.pump();
    expect(find.byType(SemiTooltipPopup), findsNothing);

    visible.value = true;
    await _settleOpen(tester);
    expect(find.byType(SemiTooltipPopup), findsOneWidget);
  });

  testWidgets('MediaQuery.disableAnimations skips the motion', (tester) async {
    final visible = ValueNotifier<bool>(true);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: _app(
          ValueListenableBuilder<bool>(
            valueListenable: visible,
            builder: (context, value, _) => SemiTooltip(
              trigger: SemiTooltipTrigger.custom,
              visible: value,
              content: const Text('tip'),
              child: _trigger(),
            ),
          ),
        ),
      ),
    );
    await _settleOpen(tester);
    expect(find.byType(SemiTooltipPopup), findsOneWidget);

    visible.value = false;
    await tester.pump();
    await tester.pump();
    expect(find.byType(SemiTooltipPopup), findsNothing);
  });

  testWidgets('TickerMode disabled skips the motion', (tester) async {
    final visible = ValueNotifier<bool>(true);
    await tester.pumpWidget(
      TickerMode(
        enabled: false,
        child: _app(
          ValueListenableBuilder<bool>(
            valueListenable: visible,
            builder: (context, value, _) => SemiTooltip(
              trigger: SemiTooltipTrigger.custom,
              visible: value,
              content: const Text('tip'),
              child: _trigger(),
            ),
          ),
        ),
      ),
    );
    await _settleOpen(tester);
    expect(find.byType(SemiTooltipPopup), findsOneWidget);

    visible.value = false;
    await tester.pump();
    await tester.pump();
    expect(find.byType(SemiTooltipPopup), findsNothing);
  });

  testWidgets('small surface flips the placement and reports it', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(300, 300);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      _app(
        SemiTooltip(
          trigger: SemiTooltipTrigger.click,
          motion: false,
          content: const SizedBox(width: 120, height: 80),
          child: _trigger(),
        ),
        alignment: const Alignment(0, -0.8),
      ),
    );
    await tester.tap(find.byKey(_kTrigger), warnIfMissed: false);
    await _settleOpen(tester);
    expect(find.byType(SemiTooltipPopup), findsOneWidget);
    expect(_popup(tester).placement, TooltipPlacement.bottom);
  });

  testWidgets('arrow offset stays clamped on a narrow surface', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(200, 400);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      _app(
        SemiTooltip(
          trigger: SemiTooltipTrigger.click,
          motion: false,
          content: const SizedBox(width: 300, height: 40),
          child: _trigger(),
        ),
        alignment: const Alignment(-0.8, 0),
      ),
    );
    await tester.tap(find.byKey(_kTrigger), warnIfMissed: false);
    await _settleOpen(tester);
    expect(find.byType(SemiTooltipPopup), findsOneWidget);
    final popup = _popup(tester);
    expect(popup.placement, TooltipPlacement.top);
    final fraction = popup.arrowOffset!.fraction!;
    expect(fraction, greaterThanOrEqualTo(0.075 - 1e-9));
    expect(fraction, lessThanOrEqualTo(0.925 + 1e-9));
    expect(fraction, isNot(0.5));
  });

  testWidgets('RTL mirrors the content padding', (tester) async {
    const theme = SemiTooltipThemeData(
      spacingTooltipContentPaddingLeft: 30,
      spacingTooltipContentPaddingRight: 5,
    );
    const contentKey = Key('content');
    Future<void> pumpWith(TextDirection direction) async {
      await tester.pumpWidget(
        _app(
          SemiTooltip(
            trigger: SemiTooltipTrigger.click,
            motion: false,
            content: const SizedBox(key: contentKey, width: 40, height: 20),
            child: _trigger(),
          ),
          tooltipTheme: theme,
          textDirection: direction,
          overlayKey: UniqueKey(),
        ),
      );
      await tester.tap(find.byKey(_kTrigger), warnIfMissed: false);
      await _settleOpen(tester);
    }

    await pumpWith(TextDirection.ltr);
    final ltrDx =
        tester.getTopLeft(find.byKey(contentKey)).dx -
        tester.getTopLeft(find.byType(SemiTooltipPopup)).dx;
    expect(ltrDx, closeTo(30, 0.01));

    await pumpWith(TextDirection.rtl);
    final rtlDx =
        tester.getTopLeft(find.byKey(contentKey)).dx -
        tester.getTopLeft(find.byType(SemiTooltipPopup)).dx;
    expect(rtlDx, closeTo(5, 0.01));
  });

  testWidgets('tooltip renders without Material', (tester) async {
    await tester.pumpWidget(
      _app(
        SemiTooltip(
          trigger: SemiTooltipTrigger.click,
          motion: false,
          content: const Text('Hint'),
          child: _trigger(),
        ),
      ),
    );
    await tester.tap(find.byKey(_kTrigger), warnIfMissed: false);
    await _settleOpen(tester);
    expect(find.byType(SemiTooltipPopup), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w.runtimeType.toString() == 'Material'),
      findsNothing,
    );
  });

  testWidgets('growing popup content repositions the tooltip', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(300, 300);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final taller = ValueNotifier<bool>(false);
    addTearDown(taller.dispose);
    await tester.pumpWidget(
      _app(
        ValueListenableBuilder<bool>(
          valueListenable: taller,
          builder: (context, value, _) => SemiTooltip(
            trigger: SemiTooltipTrigger.click,
            motion: false,
            position: SemiTooltipPosition.bottom,
            content: SizedBox(width: 120, height: value ? 120 : 40),
            child: _trigger(),
          ),
        ),
        alignment: const Alignment(0, 0.2),
      ),
    );
    await tester.tap(find.byKey(_kTrigger), warnIfMissed: false);
    await _settleOpen(tester);
    expect(_popup(tester).placement, TooltipPlacement.bottom);

    // The content grows past the bottom edge of the 300px viewport; the
    // tooltip must flip up and stay inside the viewport.
    taller.value = true;
    await tester.pump();
    await tester.pump();
    await tester.pump();
    final popup = _popup(tester);
    expect(popup.placement, TooltipPlacement.top);
    final rect = tester.getRect(find.byType(SemiTooltipPopup));
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(300));
  });

  testWidgets('unload removes the entry and cancels pending timers', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        SemiTooltip(
          trigger: SemiTooltipTrigger.click,
          motion: false,
          content: const Text('Hint'),
          child: _trigger(),
        ),
      ),
    );
    await tester.tap(find.byKey(_kTrigger), warnIfMissed: false);
    await _settleOpen(tester);
    expect(find.byType(SemiTooltipPopup), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(find.byType(SemiTooltipPopup), findsNothing);
    await tester.pump(const Duration(milliseconds: 500));

    // A pending hover show timer must not fire after unmount.
    await tester.pumpWidget(
      _app(
        SemiTooltip(
          trigger: SemiTooltipTrigger.hover,
          motion: false,
          content: const Text('Hint'),
          child: _trigger(),
        ),
      ),
    );
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    await gesture.moveTo(tester.getCenter(find.byKey(_kTrigger)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(SemiTooltipPopup), findsNothing);
  });

  group('theme', () {
    test('all 26 fields resolve with the documented defaults', () {
      const theme = SemiThemeData.light();
      final r = const SemiTooltipThemeData().resolve(theme);
      expect(r.colorTooltipBgDefault, theme.palette.grey7.toColor(1));
      expect(r.colorTooltipTextDefault, theme.colors.colorBg0);
      expect(r.colorTooltipIconDefault, theme.palette.grey7.toColor(1));
      expect(r.colorTooltipArrowIconDefault, theme.palette.grey7.toColor(1));
      expect(r.radiusTooltip, theme.radius.borderRadiusMedium.value);
      expect(r.spacingTooltipContentPaddingLeft, 12);
      expect(r.spacingTooltipContentPaddingRight, 12);
      expect(r.spacingTooltipContentPaddingTop, 8);
      expect(r.spacingTooltipContentPaddingBottom, 8);
      expect(r.fontSize, theme.typography.fontSizeRegular);
      expect(r.widthTooltip, 240);
      expect(r.widthTooltipArrow, 24);
      expect(r.heightTooltipArrow, 7);
      expect(r.heightTooltipArrowVertical, 24);
      expect(r.widthTooltipArrowVertical, 7);
      expect(r.arrowOffsetX, 1);
      expect(r.arrowOffsetY, 1);
      expect(r.arrowAdjustedOffsetY, 5);
      expect(r.arrowAdjustedOffsetX, 5.76);
      expect(r.zoomScaleFrom, 0.8);
      expect(r.zoomOpacityFrom, 0);
      expect(r.zoomOpacityTo, 1);
      expect(r.animationDurationIn, const Duration(milliseconds: 100));
      expect(r.animationDurationOut, const Duration(milliseconds: 100));
      expect(
        semiCurveEquals(
          r.animationFunctionIn,
          const Cubic(0.215, 0.61, 0.355, 1),
        ),
        isTrue,
      );
      expect(
        semiCurveEquals(
          r.animationFunctionOut,
          const Cubic(0.215, 0.61, 0.355, 1),
        ),
        isTrue,
      );
    });

    test('overrides survive copyWith/merge and live references follow', () {
      const base = SemiTooltipThemeData();
      final override = base.copyWith(
        colorTooltipIconDefault: const Color(0xff123456),
        fontSize: 20,
      );
      expect(override.copyWith().fontSize, 20);
      final merged = override.merge(
        const SemiTooltipThemeData(widthTooltip: 300),
      );
      expect(merged.fontSize, 20);
      expect(merged.widthTooltip, 300);
      final r = merged.resolve(const SemiThemeData.light());
      expect(r.fontSize, 20);
      expect(r.widthTooltip, 300);
      // Live reference: the arrow icon default follows the icon override.
      expect(r.colorTooltipArrowIconDefault, const Color(0xff123456));
      expect(
        r.colorTooltipBgDefault,
        const SemiThemeData.light().palette.grey7.toColor(1),
      );
    });

    test('curve fields compare by value, not identity', () {
      final a = SemiTooltipThemeData(
        animationFunctionIn: Cubic(0.215, 0.61, 0.355, 1),
      );
      final b = SemiTooltipThemeData(
        animationFunctionIn: Cubic(0.215, 0.61, 0.355, 1),
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    testWidgets(
      'nested capture keeps patches and rebinds destination globals',
      (tester) async {
        late CapturedThemes captured;
        late Widget Function(Widget) wrap;
        await tester.pumpWidget(
          SemiTheme(
            data: const SemiThemeData.light(),
            child: Builder(
              builder: (outer) => SemiTooltipTheme(
                data: const SemiTooltipThemeData(widthTooltip: 333),
                child: SemiTooltipTheme(
                  data: const SemiTooltipThemeData(fontSize: 19),
                  child: Builder(
                    builder: (inner) {
                      captured = InheritedTheme.capture(from: inner, to: outer);
                      wrap = captured.wrap;
                      return const SizedBox();
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        for (final color in [
          const Color(0xff112233),
          const Color(0xff556677),
        ]) {
          await tester.pumpWidget(
            SemiTheme(
              data: SemiThemeData.light(colors: SemiColors(colorBg0: color)),
              child: wrap(
                Builder(
                  builder: (context) {
                    final t = SemiTooltipTheme.resolve(context);
                    expect(t.widthTooltip, 333);
                    expect(t.fontSize, 19);
                    expect(t.colorTooltipTextDefault, color);
                    return const SizedBox();
                  },
                ),
              ),
            ),
          );
        }
      },
    );
  });

  group('popupBare and pointer exemption', () {
    testWidgets('popupBare skips the bubble decoration', (tester) async {
      await tester.pumpWidget(
        _app(
          SemiTooltip(
            trigger: SemiTooltipTrigger.click,
            motion: false,
            popupBare: true,
            content: const Text('Bare'),
            child: _trigger(),
          ),
        ),
      );
      await tester.tap(find.byKey(_kTrigger), warnIfMissed: false);
      await _settleOpen(tester);
      expect(find.byType(SemiTooltipPopup), findsOneWidget);
      // No background, padding or max width: content paints its own surface.
      expect(
        find.descendant(
          of: find.byType(SemiTooltipPopup),
          matching: find.byType(DecoratedBox),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(SemiTooltipPopup),
          matching: find.byType(Padding),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(SemiTooltipPopup),
          matching: find.byType(ConstrainedBox),
        ),
        findsNothing,
      );
    });

    testWidgets('the default popup keeps the bubble decoration', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          SemiTooltip(
            trigger: SemiTooltipTrigger.click,
            motion: false,
            content: const Text('Decorated'),
            child: _trigger(),
          ),
        ),
      );
      await tester.tap(find.byKey(_kTrigger), warnIfMissed: false);
      await _settleOpen(tester);
      expect(find.byType(SemiTooltipPopup), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SemiTooltipPopup),
          matching: find.byType(DecoratedBox),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a nested popup rect is exempt; outside hits still close', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          SemiTooltip(
            trigger: SemiTooltipTrigger.click,
            motion: false,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Outer body'),
                SemiTooltip(
                  trigger: SemiTooltipTrigger.custom,
                  visible: true,
                  motion: false,
                  popupBare: true,
                  content: const SizedBox(
                    key: Key('inner-popup'),
                    width: 80,
                    height: 40,
                  ),
                  child: const SizedBox(width: 10, height: 10),
                ),
              ],
            ),
            child: _trigger(),
          ),
        ),
      );
      await tester.tap(find.byKey(_kTrigger), warnIfMissed: false);
      // The nested popup mounts with the outer entry and inserts one frame
      // later.
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      expect(find.byType(SemiTooltipPopup), findsNWidgets(2));

      // Inside the registered inner popup rect the bare content falls through
      // to the outer barrier, which must treat the hit as inside.
      await tester.tapAt(
        tester.getCenter(find.byKey(const Key('inner-popup'))),
      );
      await tester.pump();
      expect(find.text('Outer body'), findsOneWidget);

      // Outside everything the outer closes; the inner disposes with its
      // content and drops its entry on the following frame.
      await tester.tapAt(const Offset(2, 2));
      await tester.pump();
      await tester.pump();
      expect(find.byType(SemiTooltipPopup), findsNothing);
    });
  });

  testWidgets(
    'SemiText(type: inherit) inside content takes bubble text color',
    (tester) async {
      await tester.pumpWidget(
        _app(
          SemiTooltip(
            visible: true,
            motion: false,
            content: const SemiText('提示', type: SemiTextType.inherit),
            child: _trigger(),
          ),
        ),
      );
      await _settleOpen(tester);

      final tooltip = SemiTooltipTheme.resolve(
        tester.element(find.byType(SemiTooltip)),
      );
      final painted = tester.widget<Text>(find.text('提示')).style!;
      expect(painted.color, tooltip.colorTooltipTextDefault);
      // 字号仍是 SemiText 自己的档位（默认 14），与气泡字号一致。
      expect(painted.fontSize, 14);
    },
  );

  testWidgets('mounting a tooltip inside a route defers its history entry', (
    tester,
  ) async {
    // Regression: registering the local history entry in
    // didChangeDependencies called ModalRoute.setState during build when the
    // tooltip first mounted, crashing the whole route.
    await tester.pumpWidget(
      SemiApp(
        home: SemiTooltip(
          motion: false,
          content: const Text('Hint'),
          child: _trigger(),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a hover tooltip adds no focus stop around a focusable child', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final start = FocusNode(debugLabel: 'before-tooltip');
    addTearDown(start.dispose);
    final after = FocusNode(debugLabel: 'after-tooltip');
    addTearDown(after.dispose);
    var toggles = 0;

    await tester.pumpWidget(
      SemiApp(
        home: Center(
          child: FocusTraversalGroup(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Not part of traversal: only seeds primary focus so one Tab
                // lands on the first stop after it.
                Focus(
                  focusNode: start,
                  skipTraversal: true,
                  includeSemantics: false,
                  child: const SizedBox(width: 20, height: 20),
                ),
                SemiTooltip(
                  motion: false,
                  content: const Text('Tip'),
                  child: SemiCheckbox(label: 'A', onChanged: (_) => toggles++),
                ),
                Focus(
                  focusNode: after,
                  includeSemantics: false,
                  child: const SizedBox(width: 20, height: 20),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    // The first frame hosts the child in the focus tree; the probe moves the
    // Tooltip wrapper out of traversal/per-focusable semantics.
    await tester.pump();
    await tester.pump();

    final focusableNodes = _focusableSemantics(tester);
    expect(focusableNodes, hasLength(1));
    expect(focusableNodes.single.label, 'A');

    start.requestFocus();
    await tester.pump();
    final checkboxFocus = Focus.of(tester.element(find.text('A')));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, same(checkboxFocus));

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(toggles, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, same(after));
    semantics.dispose();
  });

  testWidgets('a focus trigger stays Tab-reachable and follows focus', (
    tester,
  ) async {
    final start = FocusNode(debugLabel: 'before-focus-trigger');
    addTearDown(start.dispose);
    final after = FocusNode(debugLabel: 'after-focus-trigger');
    addTearDown(after.dispose);

    await tester.pumpWidget(
      SemiApp(
        home: Center(
          child: FocusTraversalGroup(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Focus(
                  focusNode: start,
                  skipTraversal: true,
                  includeSemantics: false,
                  child: const SizedBox(width: 20, height: 20),
                ),
                const SemiTooltip(
                  trigger: SemiTooltipTrigger.focus,
                  motion: false,
                  content: Text('Hint'),
                  child: Text('Target'),
                ),
                Focus(
                  focusNode: after,
                  includeSemantics: false,
                  child: const SizedBox(width: 20, height: 20),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    start.requestFocus();
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(
      FocusManager.instance.primaryFocus,
      same(Focus.of(tester.element(find.text('Target')))),
    );
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump();
    expect(find.text('Hint'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, same(after));
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump();
    expect(find.text('Hint'), findsNothing);
  });

  testWidgets('a focus trigger does not double-focus its focusable child', (
    tester,
  ) async {
    final start = FocusNode(debugLabel: 'before-focusable-focus-trigger');
    addTearDown(start.dispose);
    final child = FocusNode(debugLabel: 'focusable-trigger-child');
    addTearDown(child.dispose);
    final after = FocusNode(debugLabel: 'after-focusable-focus-trigger');
    addTearDown(after.dispose);

    await tester.pumpWidget(
      SemiApp(
        home: Center(
          child: FocusTraversalGroup(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Focus(
                  focusNode: start,
                  skipTraversal: true,
                  includeSemantics: false,
                  child: const SizedBox(width: 20, height: 20),
                ),
                SemiTooltip(
                  trigger: SemiTooltipTrigger.focus,
                  motion: false,
                  content: const Text('Hint'),
                  child: Focus(
                    focusNode: child,
                    child: const SizedBox(width: 20, height: 20),
                  ),
                ),
                Focus(
                  focusNode: after,
                  includeSemantics: false,
                  child: const SizedBox(width: 20, height: 20),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    start.requestFocus();
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, same(child));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump();
    expect(find.text('Hint'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, same(after));
  });

  testWidgets('hover tooltip still follows descendant focus', (tester) async {
    final childFocus = FocusNode(debugLabel: 'hover-target');
    addTearDown(childFocus.dispose);
    await tester.pumpWidget(
      _app(
        SemiTooltip(
          motion: false,
          content: const Text('Hint'),
          child: Focus(focusNode: childFocus, child: _trigger()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    childFocus.requestFocus();
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump();
    expect(find.text('Hint'), findsOneWidget);

    childFocus.unfocus();
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump();
    expect(find.text('Hint'), findsNothing);
  });
}
