import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

const _target = ValueKey('target');

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Center(child: child),
);

void main() {
  testWidgets('serial taps fire immediately, pair up and reset on timeout', (
    tester,
  ) async {
    final events = <String>[];
    await tester.pumpWidget(
      _host(
        SemiGestureDetector.serialTap(
          key: _target,
          behavior: HitTestBehavior.opaque,
          onTap: () => events.add('tap'),
          onDoubleTap: () => events.add('double'),
          child: const SizedBox.square(dimension: 300),
        ),
      ),
    );
    final target = find.byKey(_target);
    expect(find.byType(GestureDetector), findsNothing);
    expect(find.byType(RawGestureDetector), findsOneWidget);
    await tester.tap(target, kind: PointerDeviceKind.mouse);
    expect(events, ['tap']);
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 70));
      await tester.tap(target, kind: PointerDeviceKind.mouse);
    }
    expect(events, ['tap', 'double', 'tap', 'double']);

    await tester.pump(kDoubleTapTimeout);
    await tester.tap(target);
    expect(events.last, 'tap');
    await tester.pump(const Duration(milliseconds: 70));
    final distant = tester.getTopLeft(target) + const Offset(10, 10);
    await tester.tapAt(distant);
    expect(events, ['tap', 'double', 'tap', 'double', 'tap', 'tap']);
    await tester.pump(kDoubleTapTimeout);
  });

  testWidgets('serial mode without a double callback handles every tap', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      _host(
        SemiGestureDetector.serialTap(
          key: _target,
          behavior: HitTestBehavior.opaque,
          onTap: () => taps++,
          child: const SizedBox.square(dimension: 100),
        ),
      ),
    );
    await tester.tap(find.byKey(_target));
    await tester.tap(find.byKey(_target));
    expect(taps, 2);
  });

  testWidgets('serial mode keeps press, right click and drag callbacks', (
    tester,
  ) async {
    final events = <String>[];
    var drags = 0;
    await tester.pumpWidget(
      _host(
        SemiGestureDetector.serialTap(
          key: _target,
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => events.add('down'),
          onTapMove: (_) => events.add('move'),
          onTapUp: (_) => events.add('up'),
          onTapCancel: () => events.add('cancel'),
          onTap: () => events.add('tap'),
          onDoubleTapDown: (_) => events.add('double down'),
          onDoubleTap: () => events.add('double'),
          onDoubleTapCancel: () => events.add('double cancel'),
          onSecondaryTapDown: (_) => events.add('right down'),
          onSecondaryTapUp: (_) => events.add('right up'),
          onSecondaryTap: () => events.add('right tap'),
          onHorizontalDragUpdate: (_) => drags++,
          child: const SizedBox.square(dimension: 100),
        ),
      ),
    );
    final target = find.byKey(_target);
    final center = tester.getCenter(target);
    final first = await tester.startGesture(center);
    expect(events, ['down']);
    await first.moveBy(const Offset(2, 0));
    await first.up();
    expect(events, ['down', 'move', 'up', 'tap']);

    await tester.pump(const Duration(milliseconds: 70));
    final second = await tester.startGesture(center);
    expect(events.sublist(4), ['down', 'double down']);
    await second.cancel();
    expect(events.sublist(6), ['cancel', 'double cancel']);

    events.clear();
    await tester.tap(
      target,
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    expect(events, ['right down', 'right up', 'right tap']);

    events.clear();
    await tester.drag(target, const Offset(100, 0));
    expect(events, ['down', 'cancel']);
    expect(drags, greaterThan(0));
    await tester.pump(kDoubleTapMinTime);
  });

  testWidgets('serial mode keeps a semantic tap and wins over a parent tap', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var taps = 0;
    var parentTaps = 0;
    await tester.pumpWidget(
      _host(
        GestureDetector(
          onTap: () => parentTaps++,
          excludeFromSemantics: true,
          child: SemiGestureDetector.serialTap(
            key: _target,
            onTap: () => taps++,
            onDoubleTap: () {},
            behavior: HitTestBehavior.opaque,
            child: Semantics(
              label: 'Target',
              child: const SizedBox.square(dimension: 100),
            ),
          ),
        ),
      ),
    );
    final target = find.byKey(_target);
    final node = tester.getSemantics(target);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    node.owner!.performAction(node.id, SemanticsAction.tap);
    expect(taps, 1);
    await tester.tap(target, kind: PointerDeviceKind.mouse);
    expect(taps, 2);
    expect(parentTaps, 0);
    await tester.tap(
      target,
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    expect(taps, 2);
    await tester.pump(kDoubleTapTimeout);
    semantics.dispose();
  });

  testWidgets('default constructor preserves horizontal drag and right tap', (
    tester,
  ) async {
    var drags = 0;
    var secondaryTaps = 0;
    await tester.pumpWidget(
      _host(
        SemiGestureDetector(
          key: _target,
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onHorizontalDragUpdate: (_) => drags++,
          onSecondaryTap: () => secondaryTaps++,
          child: const SizedBox.square(dimension: 100),
        ),
      ),
    );
    final target = find.byKey(_target);
    expect(tester.widget(target), isNot(isA<GestureDetector>()));
    final inner = tester.widget<GestureDetector>(
      find.descendant(of: target, matching: find.byType(GestureDetector)),
    );
    expect(inner.behavior, HitTestBehavior.opaque);
    expect(inner.dragStartBehavior, DragStartBehavior.down);
    await tester.drag(target, const Offset(100, 0));
    await tester.tap(
      target,
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    expect(drags, greaterThan(0));
    expect(secondaryTaps, 1);
  });
}
