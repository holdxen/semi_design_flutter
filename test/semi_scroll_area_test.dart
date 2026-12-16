import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

/// `SemiScrollArea` reserves the scrollbar's gutter only while the content
/// overflows, then hands the space back. The thumb must land in that gutter.
void main() {
  const size = Size(200, 200);
  const gutter = 8.0; // SemiScrollBarThemeData default thickness
  final listView = find.byType(ListView);
  final thumbPaint = find.byWidgetPredicate(
    (widget) =>
        widget is CustomPaint &&
        widget.foregroundPainter is ScrollbarPainter,
  );

  /// Pumps [child] inside a [SemiScrollArea] filling a 200x200 box.
  Future<void> pumpArea(
    WidgetTester tester, {
    required Widget child,
    required ScrollController controller,
    bool thumbVisibility = true,
    TextDirection textDirection = TextDirection.ltr,
    double spacing = 0,
    Widget Function(Widget area)? wrap,
  }) async {
    final embed = wrap ?? (area) => area;
    final area = SemiScrollArea(
      controller: controller,
      thumbVisibility: thumbVisibility,
      spacing: spacing,
      child: child,
    );
    await tester.pumpWidget(
      SemiApp(
        builder: (_, _) => Directionality(
          textDirection: textDirection,
          child: Center(
            child: SizedBox.fromSize(size: size, child: embed(area)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Widget verticalList(ScrollController controller, {int itemCount = 10}) =>
      ListView.builder(
        controller: controller,
        itemExtent: 40,
        itemCount: itemCount,
        itemBuilder: (_, index) => Text('$index'),
      );

  Widget horizontalList(ScrollController controller) => ListView.builder(
    controller: controller,
    scrollDirection: Axis.horizontal,
    itemExtent: 40,
    itemCount: 10, // 400 > 200
    itemBuilder: (_, index) => Text('$index'),
  );

  /// Bounding boxes of every painted thumb in global coordinates.
  Future<List<Rect>> thumbRects(WidgetTester tester) async {
    final rects = <Rect>[];
    for (final paint in tester.widgetList<CustomPaint>(thumbPaint)) {
      final painter = paint.foregroundPainter! as ScrollbarPainter;
      final box = tester.renderObject(find.byWidget(paint)) as RenderBox;
      final origin = box.localToGlobal(Offset.zero);
      final points = <Offset>[
        for (var y = 0.5; y < box.size.height; y += 1)
          for (var x = 0.5; x < box.size.width; x += 1)
            if (painter.hitTestOnlyThumbInteractive(
              Offset(x, y),
              PointerDeviceKind.mouse,
            ))
              origin + Offset(x, y),
      ];
      if (points.isNotEmpty) rects.add(Rect.fromPoints(points.first, points.last));
    }
    return rects;
  }

  /// The single painted thumb, or null if none is painted.
  Future<Rect?> thumbRect(WidgetTester tester) async {
    final rects = await thumbRects(tester);
    expect(rects, hasLength(1), reason: 'expected exactly one thumb');
    return rects.isEmpty ? null : rects.single;
  }

  group('gutter is reserved only while overflowing', () {
    testWidgets('no gutter while the content fits', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await pumpArea(
        tester,
        controller: controller,
        child: verticalList(controller, itemCount: 3), // 120 < 200
      );
      expect(tester.getSize(listView), size);
    });

    testWidgets('gutter appears once the content overflows', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await pumpArea(
        tester,
        controller: controller,
        child: verticalList(controller),
      );
      // Width shrinks, height is untouched.
      expect(
        tester.getSize(listView),
        const Size(200 - gutter, 200),
      );
      // Only the area's own scrollbar; SemiApp does not add a second one.
      expect(
        find.byWidgetPredicate((widget) => widget is RawScrollbar),
        findsOneWidget,
      );
    });

    testWidgets('gutter is released when the content shrinks to fit', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await pumpArea(
        tester,
        controller: controller,
        child: verticalList(controller),
      );
      expect(tester.getSize(listView).width, size.width - gutter);
      await pumpArea(
        tester,
        controller: controller,
        child: verticalList(controller, itemCount: 3),
      );
      expect(tester.getSize(listView).width, size.width);
    });

    testWidgets('reserves gutters for both axes in one area', (tester) async {
      const horizontalKey = ValueKey('two-axis-horizontal');
      const verticalKey = ValueKey('two-axis-vertical');
      await tester.pumpWidget(
        SemiApp(
          builder: (_, _) => Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: SizedBox.fromSize(
                size: size,
                child: SemiScrollArea(
                  child: Column(
                    children: [
                      Expanded(
                        child: ListView.builder(
                          key: horizontalKey,
                          scrollDirection: Axis.horizontal,
                          itemExtent: 40,
                          itemCount: 10, // 400 > 192: horizontal gutter
                          itemBuilder: (_, index) => Text('h$index'),
                        ),
                      ),
                      Expanded(
                        child: ListView.builder(
                          key: verticalKey,
                          itemExtent: 20,
                          itemCount: 20, // 400 > 96: vertical gutter
                          itemBuilder: (_, index) => Text('v$index'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The right gutter narrows both lists; the bottom gutter shortens the
      // column, so each Expanded row is (200 - 8) / 2 tall.
      final expected = Size(size.width - gutter, (size.height - gutter) / 2);
      expect(tester.getSize(find.byKey(horizontalKey)), expected);
      expect(tester.getSize(find.byKey(verticalKey)), expected);
      expect(tester.takeException(), isNull);
    });

    testWidgets('gutter is released when the scrolling child is removed', (
      tester,
    ) async {
      const scrollKey = ValueKey('scrolling-child');
      const plainKey = ValueKey('plain-child');
      Widget area(Widget child) => SemiApp(
        builder: (_, _) => Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox.fromSize(
              size: size,
              child: SemiScrollArea(child: child),
            ),
          ),
        ),
      );
      Widget scrollingList() => ListView.builder(
        key: scrollKey,
        itemExtent: 40,
        itemCount: 10, // 400 > 200
        itemBuilder: (_, index) => Text('$index'),
      );

      await tester.pumpWidget(area(scrollingList()));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byKey(scrollKey)).width, size.width - gutter);

      // Rebuilding the same kind of scrollable must keep the gutter (no
      // one-frame flicker from the reconciliation below).
      await tester.pumpWidget(area(scrollingList()));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byKey(scrollKey)).width, size.width - gutter);

      // The scrollable is removed: no metrics notification follows, but the
      // stale gutter must still be released.
      await tester.pumpWidget(
        area(const SizedBox(key: plainKey, width: 200, height: 20)),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byKey(plainKey)).width, size.width);

      // A new scrollable restores it.
      await tester.pumpWidget(area(scrollingList()));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byKey(scrollKey)).width, size.width - gutter);
      expect(tester.takeException(), isNull);
    });

    testWidgets('gutter follows the theme thickness', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await pumpArea(
        tester,
        controller: controller,
        child: verticalList(controller),
        wrap: (area) => SemiScrollBarTheme(
          data: const SemiScrollBarThemeData(thickness: 12),
          child: area,
        ),
      );
      expect(tester.getSize(listView).width, size.width - 12);
    });

    testWidgets('hovering does not change the layout', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await pumpArea(
        tester,
        controller: controller,
        thumbVisibility: false,
        child: verticalList(controller),
      );
      final before = tester.getRect(listView);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(listView));
      await tester.pumpAndSettle();
      expect(tester.getRect(listView), before);
    });
  });

  // RawScrollbar paints the thumb just inside the scrollable's far edge:
  // right (LTR) or left (RTL) for a vertical bar, bottom for a horizontal one.
  // The gutter is reserved on that same side, outside the scrollable but
  // inside the scrollbar, so the thumb lands in the gutter.
  group('thumb sits in the gutter, not on the content', () {
    for (final axis in Axis.values) {
      for (final textDirection in TextDirection.values) {
        testWidgets('${axis.name} $textDirection', (tester) async {
          final controller = ScrollController();
          addTearDown(controller.dispose);
          await pumpArea(
            tester,
            controller: controller,
            textDirection: textDirection,
            child: axis == Axis.vertical
                ? verticalList(controller)
                : horizontalList(controller),
          );

          final thumb = await thumbRect(tester);
          expect(thumb, isNotNull, reason: 'no thumb painted');

          final area = tester.getRect(find.byType(SemiScrollArea));
          final view = tester.getRect(listView);
          // Never over the content.
          expect(thumb!.overlaps(view.deflate(0.5)), isFalse);
          // Entirely inside the area.
          expect(area.contains(thumb.topLeft), isTrue);
          expect(area.contains(thumb.bottomRight), isTrue);
          // Flush with the area's far edge.
          final edgeGap = switch ((axis, textDirection)) {
            (Axis.vertical, TextDirection.ltr) => area.right - thumb.right,
            (Axis.vertical, TextDirection.rtl) => thumb.left - area.left,
            (Axis.horizontal, _) => area.bottom - thumb.bottom,
          };
          expect(edgeGap, lessThan(1));

          switch (axis) {
            case Axis.vertical:
              expect(thumb.width, moreOrLessEquals(gutter, epsilon: 1));
              expect(view.width, size.width - gutter);
              expect(view.height, size.height);
              final beside = textDirection == TextDirection.ltr
                  ? view.right <= thumb.left
                  : thumb.right <= view.left;
              expect(beside, isTrue, reason: 'gutter is on the wrong side');
            case Axis.horizontal:
              expect(thumb.height, moreOrLessEquals(gutter, epsilon: 1));
              expect(view.width, size.width);
              expect(view.height, size.height - gutter);
              expect(view.bottom <= thumb.top, isTrue);
          }
        });
      }
    }
  });

  // `spacing` widens the gutter; the thumb stays flush with the area's edge
  // and the gap opens between it and the content.
  group('spacing', () {
    for (final axis in Axis.values) {
      for (final textDirection in TextDirection.values) {
        testWidgets('${axis.name} $textDirection', (tester) async {
          const spacing = 6.0;
          final controller = ScrollController();
          addTearDown(controller.dispose);
          await pumpArea(
            tester,
            controller: controller,
            textDirection: textDirection,
            spacing: spacing,
            child: axis == Axis.vertical
                ? verticalList(controller)
                : horizontalList(controller),
          );

          final thumb = (await thumbRect(tester))!;
          final area = tester.getRect(find.byType(SemiScrollArea));
          final view = tester.getRect(listView);

          // Content is inset by gutter + spacing.
          final contentGap = switch (axis) {
            Axis.vertical => area.width - view.width,
            Axis.horizontal => area.height - view.height,
          };
          expect(contentGap, moreOrLessEquals(gutter + spacing, epsilon: 0.01));

          // Thumb is still flush with the area's far edge and off the content.
          final edgeGap = switch ((axis, textDirection)) {
            (Axis.vertical, TextDirection.ltr) => area.right - thumb.right,
            (Axis.vertical, TextDirection.rtl) => thumb.left - area.left,
            (Axis.horizontal, _) => area.bottom - thumb.bottom,
          };
          expect(edgeGap, lessThan(1));
          // ...with exactly `spacing` between the thumb and the content.
          final thumbToContent = switch ((axis, textDirection)) {
            (Axis.vertical, TextDirection.ltr) => thumb.left - view.right,
            (Axis.vertical, TextDirection.rtl) => view.left - thumb.right,
            (Axis.horizontal, _) => thumb.top - view.bottom,
          };
          expect(thumbToContent, moreOrLessEquals(spacing, epsilon: 1));
          expect(thumb.overlaps(view.deflate(0.5)), isFalse);
        });
      }
    }

    testWidgets('spacing is not applied while the content fits', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await pumpArea(
        tester,
        controller: controller,
        spacing: 6,
        child: verticalList(controller, itemCount: 3), // 120 < 200
      );
      expect(tester.getSize(listView), size);
    });

    testWidgets('negative spacing is rejected', (tester) async {
      expect(
        () => SemiScrollArea(spacing: -1, child: const SizedBox()),
        throwsAssertionError,
      );
    });
  });

  // The common case: the caller supplies no controller and neither does the
  // scrollable. The area must wire the scrollbar to the scrollable itself, or
  // Flutter asserts "The Scrollbar's ScrollController has no ScrollPosition
  // attached" and the thumb cannot be dragged.
  group('without a controller', () {
    for (final entry in <String, Widget Function(int itemCount)>{
      'SingleChildScrollView': (n) => SingleChildScrollView(
        child: Column(
          children: [
            for (var i = 0; i < n; i++) SizedBox(height: 40, child: Text('$i')),
          ],
        ),
      ),
      'ListView': (n) => ListView.builder(
        itemExtent: 40,
        itemCount: n,
        itemBuilder: (_, index) => Text('$index'),
      ),
    }.entries) {
      final scrollable = entry.value;
      testWidgets('${entry.key}: thumb is bound and draggable', (tester) async {
        final errors = <FlutterErrorDetails>[];
        final oldOnError = FlutterError.onError;
        FlutterError.onError = errors.add;
        addTearDown(() => FlutterError.onError = oldOnError);

        await tester.pumpWidget(
          SemiApp(
            builder: (_, _) => Directionality(
              textDirection: TextDirection.ltr,
              child: Center(
                child: SizedBox.fromSize(
                  size: size,
                  child: SemiScrollArea(
                    thumbVisibility: true,
                    child: scrollable(10), // 400 > 200
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // No "no ScrollPosition attached" assertion.
        expect(
          errors.where(
            (e) => e.exceptionAsString().contains('no ScrollPosition'),
          ),
          isEmpty,
        );
        // The gutter was reserved, so the scrollbar saw real scroll metrics.
        final scroller = find.byType(scrollable(0).runtimeType);
        expect(tester.getSize(scroller).width, size.width - gutter);

        // Dragging the thumb scrolls the content.
        final thumb = (await thumbRect(tester))!;
        double offset() => tester
            .state<ScrollableState>(find.descendant(
              of: scroller,
              matching: find.byType(Scrollable),
            ))
            .position
            .pixels;
        expect(offset(), 0);
        final gesture = await tester.startGesture(thumb.center);
        await gesture.moveBy(const Offset(0, 40));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
        expect(offset(), greaterThan(0));
      });
    }

    testWidgets('a caller-supplied controller is still used', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await pumpArea(
        tester,
        controller: controller,
        child: verticalList(controller),
      );
      expect(
        tester.widget<RawScrollbar>(
          find.byWidgetPredicate((w) => w is RawScrollbar),
        ).controller,
        same(controller),
      );
    });
  });

  testWidgets('dragging the horizontal thumb scrolls the list', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await pumpArea(
      tester,
      controller: controller,
      child: horizontalList(controller),
    );
    expect(controller.offset, 0);

    final thumb = (await thumbRect(tester))!;
    final gesture = await tester.startGesture(thumb.center);
    await gesture.moveBy(const Offset(60, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(controller.offset, greaterThan(0));
  });

  testWidgets('nested areas reserve a gutter on both axes', (tester) async {
    final horizontal = ScrollController();
    final vertical = ScrollController();
    addTearDown(horizontal.dispose);
    addTearDown(vertical.dispose);
    // Outer area scrolls horizontally and reserves the bottom gutter; the
    // inner one scrolls vertically and reserves the right gutter of the width
    // it is given.
    await pumpArea(
      tester,
      controller: horizontal,
      child: SingleChildScrollView(
        controller: horizontal,
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: 400, // > 200, so the outer area overflows
          height: 400, // > 200 - 8, so the inner area overflows
          child: SemiScrollArea(
            controller: vertical,
            // Always-on, so the thumb is painted and its position can be
            // checked; the default hover-revealed bar would be faded out.
            thumbVisibility: true,
            child: verticalList(vertical),
          ),
        ),
      ),
    );

    final outer = tester.getRect(find.byType(SemiScrollArea).first);
    final inner = tester.getRect(find.byType(SemiScrollArea).last);
    final view = tester.getRect(listView);
    // The horizontal viewport passes its own height down, so the inner area is
    // 192 tall.
    expect(inner.size, const Size(400, 200 - gutter));
    expect(outer.bottom - inner.bottom, gutter);
    // Inner gutter on the right of the inner list, which still overflows.
    expect(view.size, const Size(400 - gutter, 200 - gutter));
    expect(inner.right - view.right, gutter);
    expect(vertical.position.maxScrollExtent, greaterThan(0));

    // Both thumbs are painted. The horizontal one (outer area) is pinned to
    // the viewport's bottom gutter and is visible.
    final thumbs = await thumbRects(tester);
    expect(thumbs, hasLength(2));
    final horizontalThumb = thumbs.firstWhere((t) => t.height < t.width);
    final verticalThumb = thumbs.firstWhere((t) => t.width < t.height);
    expect(horizontalThumb.height, moreOrLessEquals(gutter, epsilon: 1));
    expect(horizontalThumb.top, greaterThanOrEqualTo(inner.bottom - 0.5));
    expect(outer.bottom - horizontalThumb.bottom, lessThan(1));

    // Known limitation: the vertical thumb (inner area) sits at the inner
    // area's right edge, which is 400px wide, so it scrolls out of the 200px
    // viewport and is off-screen. Nesting only works when the inner scrollable
    // does not need its own visible scrollbar.
    expect(verticalThumb.width, moreOrLessEquals(gutter, epsilon: 1));
    expect(verticalThumb.left, greaterThanOrEqualTo(view.right - 0.5));
    expect(verticalThumb.left, greaterThanOrEqualTo(outer.right));
  });
}
