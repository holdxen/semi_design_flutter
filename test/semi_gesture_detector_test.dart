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
  testWidgets('immediateTap fires two taps and one double tap', (tester) async {
    final events = <String>[];
    await tester.pumpWidget(
      _host(
        SemiGestureDetector(
          key: _target,
          immediateTap: true,
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => events.add('down'),
          onTapUp: (_) => events.add('up'),
          onTap: () => events.add('tap'),
          onDoubleTapDown: (_) => events.add('double down'),
          onDoubleTap: () => events.add('double'),
          child: const SizedBox.square(dimension: 100),
        ),
      ),
    );
    final target = find.byKey(_target);
    await tester.tap(target, kind: PointerDeviceKind.mouse);
    expect(events, ['down', 'up', 'tap']);
    await tester.pump(const Duration(milliseconds: 70));
    final second = await tester.startGesture(tester.getCenter(target));
    expect(events, ['down', 'up', 'tap', 'double down']);
    await second.up();
    expect(events, ['down', 'up', 'tap', 'double down', 'up', 'tap', 'double']);
    await tester.pump(kDoubleTapTimeout);
  });

  testWidgets('immediateTap resets after timeout and out-of-bounds taps', (
    tester,
  ) async {
    final events = <String>[];
    await tester.pumpWidget(
      _host(
        SemiGestureDetector(
          key: _target,
          immediateTap: true,
          behavior: HitTestBehavior.opaque,
          onTap: () => events.add('tap'),
          onDoubleTap: () => events.add('double'),
          child: const SizedBox.square(dimension: 150),
        ),
      ),
    );
    final target = find.byKey(_target);
    final origin = tester.getCenter(target);
    await tester.tapAt(origin);
    await tester.pump(const Duration(milliseconds: 25));
    await tester.tapAt(origin);
    expect(events, ['tap', 'tap']);
    await tester.pump(kDoubleTapTimeout);
    await tester.tapAt(origin);
    expect(events, ['tap', 'tap', 'tap']);
    await tester.pump(kDoubleTapTimeout);
  });

  testWidgets('immediateTap keeps right click and ordinary child priority', (
    tester,
  ) async {
    final events = <String>[];
    await tester.pumpWidget(
      _host(
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => events.add('parent'),
          child: SemiGestureDetector(
            key: _target,
            immediateTap: true,
            behavior: HitTestBehavior.opaque,
            onTap: () => events.add('row'),
            onDoubleTap: () => events.add('double'),
            onSecondaryTapDown: (_) => events.add('right down'),
            onSecondaryTapUp: (_) => events.add('right up'),
            onSecondaryTap: () => events.add('right'),
            child: const SizedBox.square(dimension: 100),
          ),
        ),
      ),
    );
    final target = find.byKey(_target);
    await tester.tap(
      target,
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    expect(events, ['right down', 'right up', 'right']);
    await tester.tap(target, kind: PointerDeviceKind.mouse);
    expect(events, ['right down', 'right up', 'right', 'row']);
    await tester.pump(kDoubleTapTimeout);
  });

  testWidgets('immediateTap keeps Flutter semantics', (tester) async {
    final semantics = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      _host(
        SemiGestureDetector(
          key: _target,
          immediateTap: true,
          onTap: () => taps++,
          onDoubleTap: () {},
          child: const SizedBox.square(dimension: 100),
        ),
      ),
    );
    final target = find.byKey(_target);
    final node = tester.getSemantics(target);
    node.owner!.performAction(node.id, SemanticsAction.tap);
    expect(taps, 1);
    await tester.pump(kDoubleTapTimeout);
    semantics.dispose();
  });

  testWidgets('defaults to Flutter GestureDetector including delayed taps', (
    tester,
  ) async {
    final events = <String>[];
    await tester.pumpWidget(
      _host(
        SemiGestureDetector(
          key: _target,
          behavior: HitTestBehavior.opaque,
          onTap: () => events.add('tap'),
          onDoubleTap: () => events.add('double'),
          child: const SizedBox.square(dimension: 100),
        ),
      ),
    );
    final target = find.byKey(_target);
    await tester.tap(target);
    expect(events, isEmpty);
    await tester.pump(kDoubleTapTimeout);
    expect(events, ['tap']);
  });
}
