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
          onHorizontalDragUpdate: (_) => drags++,
          onSecondaryTap: () => secondaryTaps++,
          child: const SizedBox.square(dimension: 100),
        ),
      ),
    );
    final target = find.byKey(_target);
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
