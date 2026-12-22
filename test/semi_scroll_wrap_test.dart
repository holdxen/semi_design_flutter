import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

/// Every component with an internal scrollable exposes a `scrollWrap`
/// callback. Passing a [SemiScrollArea] through it must actually wrap that
/// scrollable, and must not leave a second (overlay) scrollbar behind.
void main() {
  /// Any scrollbar, including [SemiScrollBar]'s private subclass.
  final anyScrollbar = find.byWidgetPredicate((widget) => widget is RawScrollbar);

  /// Records the scrollable each call receives.
  final seen = <(Type, ScrollController?)>[];
  late Widget Function(Widget, ScrollController?) wrap;

  setUp(() {
    seen.clear();
    wrap =
        (scrollable, controller) => SemiScrollArea(
          controller: controller,
          thumbVisibility: true,
          child: scrollable,
        );
  });

  /// The component's own scrollable, i.e. the one nested under the
  /// [SemiScrollArea] the callback returned.
  Finder wrappedScrollable(Type type) => find.descendant(
    of: find.byType(SemiScrollArea),
    matching: find.byType(type),
  );

  /// [size] bounds the component; pass null for popup components, whose
  /// overlays must be free to size and position themselves (a tight box
  /// pushes the panel off-screen).
  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Size? size = const Size(400, 240),
  }) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // `SemiApp` with only a `builder` creates no Navigator/Overlay, but
    // popup components mount their panels on an Overlay — the same host the
    // existing popup tests use.
    await tester.pumpWidget(
      SemiApp(
        builder: (_, _) => Directionality(
          textDirection: TextDirection.ltr,
          child: Overlay(
            initialEntries: [
              OverlayEntry(
                builder: (context) => Center(
                  child: size == null
                      ? child
                      : SizedBox.fromSize(size: size, child: child),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Scrollables inside [SemiScrollArea] must have exactly one scrollbar: the
  /// area's own. The app-wide overlay bar is suppressed underneath it.
  void expectSingleScrollbar(WidgetTester tester, Finder within) {
    expect(
      find.descendant(of: within, matching: anyScrollbar),
      findsOneWidget,
      reason: 'the wrapped scrollable must have exactly one scrollbar',
    );
  }

  group('scrollWrap is called with the internal scrollable', () {
    testWidgets('SemiTree (virtual list, own controller)', (tester) async {
      final nodes = [
        for (var i = 0; i < 60; i++) SemiTreeNodeData<SemiTreeNodeData>(key: '$i', label: 'n$i'),
      ];
      await pump(
        tester,
        SizedBox(
          width: 300,
          height: 200,
          child: SemiTree(
            treeData: nodes,
            virtualize: const SemiTreeVirtualize(itemSize: 32),
            scrollWrap: (s, c) {
              seen.add((s.runtimeType, c));
              return wrap(s, c);
            },
          ),
        ),
      );
      expect(seen, hasLength(1));
      expect(seen.single.$1, ListView);
      expect(seen.single.$2, isNotNull, reason: 'tree owns a controller');
      expect(find.byType(SemiScrollArea), findsOneWidget);
      expect(wrappedScrollable(ListView), findsOneWidget);
      expectSingleScrollbar(tester, find.byType(SemiScrollArea));
    });

    testWidgets('SemiTransfer (both lists, no controller)', (tester) async {
      final items = [
        for (var i = 0; i < 40; i++)
          SemiTransferItem(key: 'k$i', label: 'item $i'),
      ];
      await pump(
        tester,
        // Wide enough for the two panels; narrower boxes overflow whether or
        // not a wrap is supplied.
        SizedBox(
          width: 900,
          height: 220,
          child: SemiTransfer(
            dataSource: items,
            scrollWrap: (s, c) {
              seen.add((s.runtimeType, c));
              return wrap(s, c);
            },
          ),
        ),
        size: null,
      );
      // Only the left list exists until something is selected.
      expect(seen, hasLength(1));
      expect(seen.single.$2, isNull, reason: 'no controller of its own');
      expect(find.byType(SemiScrollArea), findsOneWidget);

      // Move the first row to the right; that builds the right list too.
      await tester.tap(
        find.descendant(
          of: find.byKey(SemiTransfer.leftListKey),
          matching: find.text('item 0'),
        ),
      );
      await tester.pumpAndSettle();
      // The callback also runs on every rebuild, so assert on the tree, not
      // the call count: now both lists are wrapped.
      expect(seen, hasLength(greaterThan(1)));
      expect(seen.every((e) => e.$1 == ListView && e.$2 == null), isTrue);
      expect(find.byType(SemiScrollArea), findsNWidgets(2));
      expect(
        find.descendant(
          of: find.byType(SemiScrollArea),
          matching: find.byKey(SemiTransfer.leftListKey),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(SemiScrollArea),
          matching: find.byKey(SemiTransfer.rightListKey),
        ),
        findsOneWidget,
      );
      // Each area has exactly one scrollbar: its own.
      for (final area in tester.widgetList<SemiScrollArea>(
        find.byType(SemiScrollArea),
      )) {
        expectSingleScrollbar(tester, find.byWidget(area));
      }
    });

    testWidgets('SemiPagination (rest list, in its popover)', (tester) async {
      await pump(
        tester,
        SizedBox(
          width: 800,
          height: 60,
          child: SemiPagination(
            total: 5000,
            scrollWrap: (s, c) {
              seen.add((s.runtimeType, c));
              return wrap(s, c);
            },
          ),
        ),
        size: const Size(1000, 100),
      );
      // The rest list lives in a popover that opens on hovering the "…" item.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.text('...').first));
      await tester.pumpAndSettle();
      expect(seen, isNotEmpty);
      expect(seen.every((e) => e.$1 == ListView && e.$2 == null), isTrue);
      expect(find.byType(SemiScrollArea), findsWidgets);
      expect(wrappedScrollable(ListView), findsWidgets);
    });

    testWidgets('SemiAnchor (content)', (tester) async {
      await pump(
        tester,
        SizedBox(
          width: 300,
          height: 150,
          child: SemiAnchor(
            maxHeight: 150,
            scrollWrap: (s, c) {
              seen.add((s.runtimeType, c));
              return wrap(s, c);
            },
            children: [
              for (var i = 0; i < 40; i++)
                SemiAnchorLink(href: '#s$i', title: 'link $i'),
            ],
          ),
        ),
      );
      expect(seen, hasLength(1));
      expect(seen.single.$1, SingleChildScrollView);
      expect(find.byType(SemiScrollArea), findsOneWidget);
    });
  });

  group('popup components', () {
    testWidgets('SemiSelect (option list)', (tester) async {
      await pump(
        tester,
        SizedBox(
          width: 260,
          child: SemiSelect(
            placeholder: 'pick',
            scrollWrap: (s, c) {
              seen.add((s.runtimeType, c));
              return wrap(s, c);
            },
            options: [
              for (var i = 0; i < 40; i++)
                SemiSelectOption(value: i, label: 'option $i'),
            ],
          ),
        ),
        size: null,
      );
      // Closed: the panel is built ahead of time to size it, so the callback
      // runs, but nothing is on screen yet.
      expect(seen, isNotEmpty);
      expect(seen.every((e) => e.$1 == SingleChildScrollView), isTrue);
      expect(seen.every((e) => e.$2 == null), isTrue);
      expect(find.byType(SemiScrollArea), findsNothing);

      await tester.tap(find.text('pick'));
      await tester.pumpAndSettle();
      // Open: the option list is the one inside the area, with one scrollbar.
      expect(find.byType(SemiScrollArea), findsOneWidget);
      expect(wrappedScrollable(SingleChildScrollView), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SemiScrollArea),
          matching: find.text('option 0'),
        ),
        findsOneWidget,
      );
      expectSingleScrollbar(tester, find.byType(SemiScrollArea));
    });

    testWidgets('SemiDropdown (menu surface)', (tester) async {
      await pump(
        tester,
        SemiDropdown(
          trigger: SemiTooltipTrigger.click,
          motion: false,
          scrollWrap: (s, c) {
            seen.add((s.runtimeType, c));
            return wrap(s, c);
          },
          menu: [
            for (var i = 0; i < 40; i++)
              SemiDropdownItemData(name: 'item $i'),
          ],
          child: const SizedBox(width: 100, height: 40, child: Text('open')),
        ),
        size: null,
      );
      expect(seen, isEmpty);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(seen, hasLength(1));
      expect(seen.single.$1, SingleChildScrollView);
      expect(find.byType(SemiScrollArea), findsOneWidget);
    });
  });

  testWidgets('null scrollWrap keeps the default overlay scrollbar', (
    tester,
  ) async {
    await pump(
      tester,
      SizedBox(
        width: 300,
        height: 200,
        child: SemiTree(
          treeData: [
            for (var i = 0; i < 60; i++)
              SemiTreeNodeData<SemiTreeNodeData>(key: '$i', label: 'n$i'),
          ],
          virtualize: const SemiTreeVirtualize(itemSize: 32),
        ),
      ),
    );
    expect(find.byType(SemiScrollArea), findsNothing);
    expect(
      find.descendant(
        of: find.byType(SemiTree),
        matching: anyScrollbar,
      ),
      findsOneWidget,
      reason: 'SemiApp still provides the overlay SemiScrollBar',
    );
  });

  testWidgets('a custom wrap that returns the scrollable unchanged', (
    tester,
  ) async {
    Widget? received;
    await pump(
      tester,
      SizedBox(
        width: 300,
        height: 200,
        child: SemiTree(
          treeData: [
            for (var i = 0; i < 60; i++)
              SemiTreeNodeData<SemiTreeNodeData>(key: '$i', label: 'n$i'),
          ],
          virtualize: const SemiTreeVirtualize(itemSize: 32),
          scrollWrap: (s, c) {
            received = s;
            return s;
          },
        ),
      ),
    );
    expect(received, isA<ListView>());
    expect(find.byType(SemiScrollArea), findsNothing);
  });
}
