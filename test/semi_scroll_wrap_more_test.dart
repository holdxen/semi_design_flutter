import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

/// `scrollWrap` on the remaining components that scroll internally. Each case
/// renders the component, triggers its scrollable, and checks the same three
/// things: the callback received the component's own scroll widget, the
/// returned wrap ends up around it, and there is exactly one scrollbar there.
void main() {
  final anyScrollbar = find.byWidgetPredicate((w) => w is RawScrollbar);
  final area = find.byType(SemiScrollArea);

  /// What the component handed to the callback.
  final received = <(Type, ScrollController?)>[];

  /// The wrap the tests inject. [controller] is passed straight through,
  /// which is all a user has to do.
  SemiScrollWrap record() {
    received.clear();
    return (scrollable, controller) {
        received.add((scrollable.runtimeType, controller));
        return SemiScrollArea(
          controller: controller,
          thumbVisibility: true,
          child: scrollable,
        );
      };
  }

  Future<void> pump(WidgetTester tester, Widget child, {Size? size}) async {
    await tester.binding.setSurfaceSize(const Size(1400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      SemiApp(
        builder: (_, _) => Directionality(
          textDirection: TextDirection.ltr,
          child: Overlay(
            initialEntries: [
              OverlayEntry(
                builder: (_) => Center(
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

  /// Every [SemiScrollArea] on screen owns exactly one scrollbar.
  void expectOneScrollbarPerArea(WidgetTester tester) {
    expect(area, findsWidgets);
    for (final a in tester.widgetList<SemiScrollArea>(area)) {
      expect(
        find.descendant(of: find.byWidget(a), matching: anyScrollbar),
        findsOneWidget,
        reason: 'one scrollbar per area: its own',
      );
    }
  }

  /// The shared post-condition once the scrollable is on screen.
  void expectWrapped(WidgetTester tester, {required Type scrollable}) {
    expect(received, isNotEmpty);
    expect(
      received.every((r) => r.$1 == scrollable),
      isTrue,
      reason: 'callback should receive a $scrollable, got $received',
    );
    expect(
      find.descendant(of: area, matching: find.byType(scrollable)),
      findsWidgets,
    );
    expectOneScrollbarPerArea(tester);
  }

  group('rendered directly', () {
    testWidgets('SemiNavigation', (tester) async {
      final wrap = record();
      await pump(
        tester,
        SizedBox(
          width: 240,
          height: 200,
          child: SemiNavigation(
            scrollWrap: wrap,
            items: [
              const SemiNavigationItem(itemKey: 'a', text: 'Item a'),
              for (var i = 0; i < 40; i++)
                SemiNavigationItem(itemKey: 'n$i', text: 'Item $i'),
            ],
          ),
        ),
        size: const Size(240, 200),
      );
      expectWrapped(tester, scrollable: SingleChildScrollView);
    });

    testWidgets('SemiScrollList (body; its controller is passed through)', (
      tester,
    ) async {
      final wrap = record();
      await pump(
        tester,
        SizedBox(
          width: 240,
          height: 180,
          child: SemiScrollList(
            bodyHeight: 180,
            children: [
              // One item is the list body; its rows are the data.
              SemiScrollItem(
                scrollWrap: wrap,
                mode: SemiScrollItemMode.normal,
                list: [
                  for (var i = 0; i < 30; i++)
                    SemiScrollItemData(value: i, text: 'row $i'),
                ],
              ),
            ],
          ),
        ),
        size: const Size(240, 180),
      );
      expect(received, isNotEmpty);
      expect(received.every((r) => r.$1 == SingleChildScrollView), isTrue);
      expect(
        received.every((r) => r.$2 != null),
        isTrue,
        reason: 'SemiScrollItem drives its scrollable with a controller',
      );
      expect(area, findsOneWidget);
      expectOneScrollbarPerArea(tester);
    });

    testWidgets('SemiCommitGraph', (tester) async {
      final wrap = record();
      await pump(
        tester,
        SizedBox(
          width: 400,
          height: 200,
          child: SemiCommitGraph(
            scrollWrap: wrap,
            commits: [
              for (var i = 0; i < 40; i++)
                SemiCommitGraphNode(
                  id: 'c$i',
                  shortId: 'c$i',
                  summary: 'commit $i',
                ),
            ],
          ),
        ),
        size: const Size(400, 200),
      );
      // The graph wraps its ListView; a layout helper may report a
      // controller-less scrollable first, so look at the ListView itself.
      final listCalls = received.where((r) => r.$1 == ListView).toList();
      expect(listCalls, isNotEmpty);
      expect(
        find.descendant(of: area, matching: find.byType(ListView)),
        findsWidgets,
      );
      expectOneScrollbarPerArea(tester);
    });

    testWidgets('SemiTimePicker', (tester) async {
      final wrap = record();
      await pump(
        tester,
        SizedBox(
          width: 260,
          height: 260,
          child: SemiTimePicker(
            scrollWrap: wrap,
            type: SemiTimePickerType.time,
            infinite: false,
          ),
        ),
        size: null,
      );
      // Like SemiSelect, the panel only exists once the trigger is clicked.
      expect(received, isEmpty);
      await tester.tap(find.byType(SemiInput).first);
      await tester.pumpAndSettle();
      expect(received, isNotEmpty);
      expect(received.every((r) => r.$1 == SingleChildScrollView), isTrue);
      expect(area, findsWidgets);
      expectOneScrollbarPerArea(tester);
    });

    testWidgets('SemiDatePicker (year/month panel: two columns)', (
      tester,
    ) async {
      final wrap = record();
      await pump(
        tester,
        SizedBox(
          width: 300,
          height: 320,
          child: SemiDatePicker(
            scrollWrap: wrap,
            type: SemiDatePickerType.month,
          ),
        ),
        size: null,
      );
      await tester.tap(find.byType(SemiInput).first);
      await tester.pumpAndSettle();
      expect(received, isNotEmpty);
      expect(received.every((r) => r.$1 == SingleChildScrollView), isTrue);
      expect(area, findsWidgets);
      expectOneScrollbarPerArea(tester);
    });

    /// Opens the "more" overflow menu and checks its list is the wrapped one.
    Future<void> checkMoreMenu(
      WidgetTester tester,
      String name,
      Widget Function(SemiScrollWrap) build,
    ) async {
      final wrap = record();
      // Wide enough for the tab bar itself.
      await pump(tester, SizedBox(width: 1400, child: build(wrap)));

      // The trigger's label is localized ("更多" / "More"); look it up.
      final moreLabel = SemiLocalizations.of(
        tester.element(find.text('Tab 0').first),
      ).tabsMore;
      await tester.tap(find.text(moreLabel).first);
      await tester.pumpAndSettle();

      expect(received.last.$1, SingleChildScrollView, reason: name);
      expect(area, findsOneWidget, reason: name);
      // `more: n` keeps the first n tabs; the rest are only in this menu.
      expect(
        find.descendant(of: area, matching: find.text('Tab 11')),
        findsOneWidget,
        reason: '$name: the folded tabs are inside the wrapped menu',
      );
      expectOneScrollbarPerArea(tester);
    }

    testWidgets('SemiTabs ("more" menu)', (tester) async {
      await checkMoreMenu(
        tester,
        'SemiTabs',
        (w) => SemiTabs(
          scrollWrap: w,
          more: 3,
          tabList: [
            for (var i = 0; i < 12; i++)
              SemiTabData(itemKey: '$i', tab: 'Tab $i', content: Text('p$i')),
          ],
        ),
      );
    });

    testWidgets('SemiTabStrip ("more" menu)', (tester) async {
      await checkMoreMenu(
        tester,
        'SemiTabStrip',
        (w) => SemiTabStrip(
          scrollWrap: w,
          more: 3,
          tabList: [
            for (var i = 0; i < 12; i++)
              SemiTabStripData(itemKey: '$i', tab: 'Tab $i'),
          ],
        ),
      );
    });
  });

  group('popups', () {
    testWidgets('SemiTreeSelect', (tester) async {
      final wrap = record();
      await pump(
        tester,
        SizedBox(
          width: 260,
          child: SemiTreeSelect(
            scrollWrap: wrap,
            motion: false,
            placeholder: 'pick',
            treeData: [
              for (var i = 0; i < 40; i++)
                SemiTreeNodeData<SemiTreeNodeData>(key: 'n$i', label: 'node $i'),
            ],
          ),
        ),
      );
      await tester.tap(find.text('pick'));
      await tester.pumpAndSettle();
      expectWrapped(tester, scrollable: SingleChildScrollView);
    });

    testWidgets('SemiCascader', (tester) async {
      final wrap = record();
      await pump(
        tester,
        SizedBox(
          width: 520,
          child: SemiCascader(
            scrollWrap: wrap,
            motion: false,
            placeholder: 'pick',
            treeData: [
              for (var i = 0; i < 40; i++)
                SemiCascaderData(
                  value: 'n$i',
                  label: 'node $i',
                  children: [
                    for (var j = 0; j < 40; j++)
                      SemiCascaderData(value: 'n$i-$j', label: 'child $j'),
                  ],
                ),
            ],
          ),
        ),
      );
      await tester.tap(find.text('pick'));
      await tester.pumpAndSettle();
      expectWrapped(tester, scrollable: SingleChildScrollView);
    });

    testWidgets('SemiAutoComplete', (tester) async {
      final wrap = record();
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await pump(
        tester,
        SizedBox(
          width: 260,
          child: SemiAutoComplete(
            scrollWrap: wrap,
            controller: controller,
            data: [
              for (var i = 0; i < 40; i++)
                SemiAutoCompleteOption(value: 'option $i'),
            ],
          ),
        ),
      );
      await tester.enterText(find.byType(SemiAutoComplete), 'option');
      await tester.pumpAndSettle();
      expectWrapped(tester, scrollable: SingleChildScrollView);
    });

    testWidgets('SemiContextMenu (menu scrollable owns its controller)', (
      tester,
    ) async {
      final wrap = record();
      await pump(
        tester,
        SizedBox(
          width: 200,
          height: 100,
          child: SemiContextMenu(
            scrollWrap: wrap,
            motion: false,
            nodes: [
              for (var i = 0; i < 40; i++)
                SemiDropdownItemData(name: 'item $i', onTap: () {}),
            ],
            child: const SizedBox.expand(child: Text('right click me')),
          ),
        ),
        size: const Size(200, 100),
      );
      expect(area, findsNothing);

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('right click me')),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.up();
      await tester.pumpAndSettle();

      expect(received.last.$1, SingleChildScrollView);
      expect(
        received.last.$2,
        isNotNull,
        reason: 'the menu scrollable must own the controller the bar uses',
      );
      expect(area, findsOneWidget);
      expectOneScrollbarPerArea(tester);
    });
  });

  testWidgets('SemiMenuSurface without a wrap keeps the standalone scrollable', (
    tester,
  ) async {
    late BuildContext ctx;
    await pump(
      tester,
      SizedBox(
        width: 120,
        height: 80,
        child: Builder(
          builder: (context) {
            ctx = context;
            return SemiMenuSurface(
              theme: SemiDropdownTheme.resolve(ctx),
              children: const [SizedBox(height: 400)],
            );
          },
        ),
      ),
      size: const Size(120, 80),
    );
    expect(area, findsNothing);
    expect(
      find.descendant(
        of: find.byType(SemiMenuSurface),
        matching: anyScrollbar,
      ),
      findsOneWidget,
      reason: 'the app-wide overlay scrollbar still applies',
    );
  });
}
