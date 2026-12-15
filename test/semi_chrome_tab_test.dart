import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

const _hostWidth = 640.0;

final ValueNotifier<Widget> _body = ValueNotifier<Widget>(
  const SizedBox.shrink(),
);

Widget _host({
  SemiThemeData theme = const SemiThemeData.light(),
  Locale locale = const Locale('en', 'US'),
}) => SemiTheme(
  data: theme,
  child: Localizations(
    locale: locale,
    delegates: const <LocalizationsDelegate<dynamic>>[
      SemiLocalizations.delegate,
      DefaultWidgetsLocalizations.delegate,
    ],
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(800, 600)),
        child: Overlay(
          initialEntries: <OverlayEntry>[
            OverlayEntry(
              builder: (_) => Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: _hostWidth,
                  child: ValueListenableBuilder<Widget>(
                    valueListenable: _body,
                    builder: (_, child, _) => child,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  ),
);

Future<void> pumpHost(
  WidgetTester tester,
  Widget child, {
  SemiThemeData theme = const SemiThemeData.light(),
  Locale locale = const Locale('en', 'US'),
}) async {
  await tester.binding.setSurfaceSize(const Size(800, 600));
  _body.value = child;
  await tester.pumpWidget(_host(theme: theme, locale: locale));
  await tester.pump();
}

Future<void> update(WidgetTester tester, Widget child) async {
  _body.value = child;
  await tester.pump();
}

Future<TestGesture> startMouse(WidgetTester tester) async {
  final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await gesture.addPointer(location: const Offset(1, 1));
  addTearDown(gesture.removePointer);
  return gesture;
}

List<SemiChromeTabItem> manyTabs(int count) => <SemiChromeTabItem>[
  for (var i = 0; i < count; i++) SemiChromeTabItem(id: 't$i', title: 'T$i'),
];

double tabWidth(WidgetTester tester, String id) =>
    tester.getSize(find.byKey(ValueKey<String>('semi-chrome-tab-$id'))).width;

/// The semantics tree requires a WidgetsApp host; these tests assert the
/// installed labels directly on the [Semantics] widgets instead.
Finder byLabel(String label) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == label,
);

SemiChromeTab _tabs({
  required List<SemiChromeTabItem> tabs,
  String? activeTabId,
  List<SemiChromeTabGroup> groups = const <SemiChromeTabGroup>[],
  String? activeGroupId,
  bool hideAddButton = false,
  bool hideGroupButton = false,
  SemiChromeTabTooltipMode tooltipMode = SemiChromeTabTooltipMode.truncated,
  SemiChromeTabLayoutAnimation layoutAnimation =
      SemiChromeTabLayoutAnimation.chromium,
  ValueChanged<String>? onTabActivate,
  ValueChanged<String>? onTabEditAddress,
  ValueChanged<String>? onTabClose,
  VoidCallback? onTabAdd,
  ValueChanged<SemiChromeTabReorderInfo>? onTabReorder,
  ValueChanged<String>? onTabCloseLeft,
  ValueChanged<String>? onTabCloseRight,
  ValueChanged<String>? onTabCloseOthers,
  ValueChanged<String>? onGroupSwitch,
  VoidCallback? onGroupAdd,
  ValueChanged<String>? onGroupRename,
  ValueChanged<String>? onGroupDelete,
  Widget? Function(SemiChromeTabItem tab)? renderTabIcon,
  Widget? Function(SemiChromeTabItem tab)? renderTabTooltip,
  Widget? leading,
  Widget? trailing,
  Widget? emptyArea,
}) => SemiChromeTab(
  tabs: tabs,
  activeTabId: activeTabId,
  groups: groups,
  activeGroupId: activeGroupId,
  hideAddButton: hideAddButton,
  hideGroupButton: hideGroupButton,
  tooltipMode: tooltipMode,
  layoutAnimation: layoutAnimation,
  onTabActivate: onTabActivate,
  onTabEditAddress: onTabEditAddress,
  onTabClose: onTabClose,
  onTabAdd: onTabAdd,
  onTabReorder: onTabReorder,
  onTabCloseLeft: onTabCloseLeft,
  onTabCloseRight: onTabCloseRight,
  onTabCloseOthers: onTabCloseOthers,
  onGroupSwitch: onGroupSwitch,
  onGroupAdd: onGroupAdd,
  onGroupRename: onGroupRename,
  onGroupDelete: onGroupDelete,
  renderTabIcon: renderTabIcon,
  renderTabTooltip: renderTabTooltip,
  leading: leading,
  trailing: trailing,
  emptyArea: emptyArea,
);

ScrollPosition _scrollPosition(WidgetTester tester) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: find.byType(SemiChromeTab),
            matching: find.byType(Scrollable),
          )
          .first,
    )
    .position;

/// The on-screen "A RenderFlex overflowed" banner paints whenever a flex lays
/// its children out past its own bounds, but the layout assert is silent — it
/// never reaches [FlutterError.onError] or fails a test. Scan the render tree
/// so layout regressions surface as expectation failures instead.
List<String> _flexOverflows(WidgetTester tester) {
  final out = <String>[];
  final root = tester.renderObject(find.byType(SemiChromeTab));
  void walk(RenderObject node) {
    if (node is RenderFlex) {
      var childExtent = 0.0;
      RenderBox? child = node.firstChild;
      while (child != null) {
        childExtent += node.direction == Axis.horizontal
            ? child.size.width
            : child.size.height;
        child = node.childAfter(child);
      }
      final selfExtent = node.direction == Axis.horizontal
          ? node.size.width
          : node.size.height;
      if (childExtent > selfExtent + 0.01) {
        out.add(
          '${node.direction} overflows '
          '${(childExtent - selfExtent).toStringAsFixed(1)}px',
        );
      }
    }
    node.visitChildren(walk);
  }

  walk(root);
  return out;
}

void main() {
  test('resolved defaults follow the Semi theme tokens', () {
    const theme = SemiThemeData.light();
    final resolved = const SemiChromeTabThemeData().resolve(theme);
    expect(resolved.chromeTabsHeight, 38);
    expect(resolved.chromeTabHeight, 38);
    expect(resolved.chromeTabsFontSize, theme.typography.fontSizeSmall);
    expect(resolved.chromeTabMinWidth, 52);
    expect(resolved.chromeTabMaxWidth, 120);
    expect(resolved.chromeTabRadius, theme.radius.borderRadiusMedium.value);
    expect(resolved.chromeTabsBackground, theme.colors.colorFill1);
    expect(resolved.chromeTabTextColor, theme.colors.colorText2);
    expect(resolved.chromeTabActiveTextColor, theme.colors.colorText0);
    expect(resolved.chromeTabHoverBackground, theme.colors.colorFill2);
    expect(resolved.chromeTabActiveBackground, theme.colors.colorBg3);
    expect(resolved.chromeTabDividerColor, theme.colors.colorBorder);
    expect(resolved.chromeTabsAccentColor, theme.colors.colorPrimary);
    expect(resolved.chromeTabsMenuIconBackground, theme.colors.colorFill0);
    expect(resolved.chromeTabsMenuTextColor, theme.colors.colorText1);
    expect(resolved.chromeTabsMenuIconColor, theme.colors.colorText2);
    expect(resolved.chromeTabsMenuBackground, theme.colors.colorBg3);
    expect(resolved.chromeTabsMenuBorderColor, theme.colors.colorBorder);
    expect(resolved.chromeTabsMenuHoverBackground, theme.colors.colorFill0);
    expect(resolved.chromeTabsMenuShadow, theme.shadows.shadowElevated);
    expect(resolved.chromeTabsTooltipBackground, theme.colors.colorBg3);
    expect(resolved.chromeTabsTooltipBorderColor, theme.colors.colorBorder);
    expect(resolved.chromeTabsTooltipTextColor, theme.colors.colorText0);
    expect(resolved.chromeTabsTooltipShadow, theme.shadows.shadowElevated);
    expect(resolved.chromeTabEnterDuration, const Duration(milliseconds: 200));
    expect(resolved.chromeTabCloseDuration, const Duration(milliseconds: 200));
    expect(
      resolved.chromeTabTooltipMoveDuration,
      const Duration(milliseconds: 140),
    );
  });

  test('dark theme resolves dark Semi surface tokens', () {
    const theme = SemiThemeData.dark();
    final resolved = const SemiChromeTabThemeData().resolve(theme);
    expect(resolved.chromeTabsBackground, theme.colors.colorBg1);
    expect(resolved.chromeTabTextColor, theme.colors.colorText2);
    expect(resolved.chromeTabActiveTextColor, theme.colors.colorText0);
    expect(resolved.chromeTabHoverBackground, theme.colors.colorFill0);
    expect(resolved.chromeTabActiveBackground, theme.colors.colorBg4);
    expect(resolved.chromeTabsMenuBackground, theme.colors.colorBg3);
    expect(resolved.chromeTabsAccentColor, theme.colors.colorPrimary);
    expect(resolved.chromeTabTextColor, isNot(const Color(0xff5f6368)));
    // Dark mode needs a visible gap between the strip and the active tab.
    expect(
      resolved.chromeTabActiveBackground,
      isNot(resolved.chromeTabsBackground),
    );
  });

  testWidgets('dark theme paints menu and tooltip inset shadows', (
    tester,
  ) async {
    final mouse = await startMouse(tester);
    await pumpHost(
      tester,
      _tabs(
        tabs: manyTabs(3),
        activeTabId: 't0',
        groups: const <SemiChromeTabGroup>[
          SemiChromeTabGroup(id: 'work', name: 'Work'),
        ],
        activeGroupId: 'work',
        tooltipMode: SemiChromeTabTooltipMode.always,
        renderTabTooltip: (_) => const Text('DARK TIP'),
      ),
      theme: const SemiThemeData.dark(),
    );

    await mouse.moveTo(
      tester.getCenter(find.byKey(const ValueKey('semi-chrome-tab-t0'))),
    );
    await tester.pumpAndSettle();
    expect(find.text('DARK TIP'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(byLabel('Select group'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(
      find.byKey(const ValueKey('semi-chrome-tab-t1')),
      buttons: kSecondaryButton,
    );
    await tester.pumpAndSettle();
    expect(find.text('Close all to the left'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('chrome-tab-height is max(strip height, 28)', () {
    final short = const SemiChromeTabThemeData(chromeTabsHeight: 24)
        .resolve(const SemiThemeData.light());
    final tall = const SemiChromeTabThemeData(chromeTabsHeight: 46)
        .resolve(const SemiThemeData.light());
    expect(short.chromeTabHeight, 28);
    expect(tall.chromeTabHeight, 46);
  });

  test('layout animation duration defaults to Chromium bounds timing', () {
    final resolved = const SemiChromeTabThemeData().resolve(
      const SemiThemeData.light(),
    );
    expect(resolved.chromeTabLayoutDuration, const Duration(milliseconds: 200));
  });

  testWidgets('immediate layout mode updates widths without animation', (
    tester,
  ) async {
    await pumpHost(
      tester,
      _tabs(
        tabs: manyTabs(3),
        activeTabId: 't0',
        layoutAnimation: SemiChromeTabLayoutAnimation.immediate,
      ),
    );
    expect(tabWidth(tester, 't0'), 120);

    await update(
      tester,
      _tabs(
        tabs: manyTabs(10),
        activeTabId: 't0',
        layoutAnimation: SemiChromeTabLayoutAnimation.immediate,
      ),
    );
    expect(tabWidth(tester, 't0'), closeTo(56.2, 0.01));
  });

  testWidgets('Chromium layout mode animates tab width bounds', (tester) async {
    await pumpHost(
      tester,
      _tabs(
        tabs: manyTabs(3),
        activeTabId: 't0',
        layoutAnimation: SemiChromeTabLayoutAnimation.chromium,
      ),
    );
    final startWidth = tabWidth(tester, 't0');

    await update(
      tester,
      _tabs(
        tabs: manyTabs(10),
        activeTabId: 't0',
        layoutAnimation: SemiChromeTabLayoutAnimation.chromium,
      ),
    );
    final firstFrameWidth = tabWidth(tester, 't0');
    expect(firstFrameWidth, startWidth);

    await tester.pump(const Duration(milliseconds: 100));
    final middleWidth = tabWidth(tester, 't0');
    expect(middleWidth, lessThan(startWidth));
    expect(middleWidth, greaterThan(56.2));

    await tester.pump(const Duration(milliseconds: 120));
    expect(tabWidth(tester, 't0'), closeTo(56.2, 0.01));
  });

  testWidgets('tabs shrink from max to min width before overflowing', (
    tester,
  ) async {
    await pumpHost(
      tester,
      _tabs(
        tabs: manyTabs(3),
        activeTabId: 't0',
        layoutAnimation: SemiChromeTabLayoutAnimation.immediate,
      ),
    );
    await pumpHost(
      tester,
      _tabs(
        tabs: manyTabs(3),
        activeTabId: 't0',
        layoutAnimation: SemiChromeTabLayoutAnimation.immediate,
      ),
    );
    expect(tabWidth(tester, 't0'), 120);

    await update(
      tester,
      _tabs(
        tabs: manyTabs(10),
        activeTabId: 't0',
        layoutAnimation: SemiChromeTabLayoutAnimation.immediate,
      ),
    );
    expect(tabWidth(tester, 't0'), closeTo(56.2, 0.01));

    await update(
      tester,
      _tabs(
        tabs: manyTabs(12),
        activeTabId: 't0',
        layoutAnimation: SemiChromeTabLayoutAnimation.immediate,
      ),
    );
    expect(tabWidth(tester, 't0'), 52);
    expect(_scrollPosition(tester).maxScrollExtent, greaterThan(0));
  });

  testWidgets('click activates and a second click reports edit-address', (
    tester,
  ) async {
    final activated = <String>[];
    final edited = <String>[];
    await pumpHost(
      tester,
      _tabs(
        tabs: manyTabs(3),
        activeTabId: 't0',
        onTabActivate: activated.add,
        onTabEditAddress: edited.add,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('semi-chrome-tab-t1')));
    await tester.pump();
    expect(activated, <String>['t1']);
    expect(edited, isEmpty);

    await tester.tap(find.byKey(const ValueKey('semi-chrome-tab-t1')));
    await tester.pump();
    expect(activated, <String>['t1', 't1']);
    expect(edited, <String>['t1']);

    await tester.pump(const Duration(milliseconds: 320));
    await tester.tap(find.byKey(const ValueKey('semi-chrome-tab-t1')));
    await tester.pump();
    expect(activated, <String>['t1', 't1', 't1']);
    expect(edited, <String>['t1']);
  });

  testWidgets('close collapses the tab and emits after the bounds animation', (
    tester,
  ) async {
    final closed = <String>[];
    final activated = <String>[];
    final mouse = await startMouse(tester);
    await pumpHost(
      tester,
      _tabs(
        tabs: manyTabs(3),
        activeTabId: 't0',
        onTabClose: closed.add,
        onTabActivate: activated.add,
      ),
    );
    await mouse.moveTo(
      tester.getCenter(find.byKey(const ValueKey('semi-chrome-tab-t2'))),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('semi-chrome-tab-close-t2')));
    await tester.pump();
    expect(closed, isEmpty);
    // A closing tab stops hit-testing immediately (`pointer-events: none`).
    await tester.tap(
      find.byKey(const ValueKey('semi-chrome-tab-t2')),
      warnIfMissed: false,
    );
    await tester.pump();
    expect(activated, isEmpty);
    // Chromium keeps the tab in the layout and collapses it toward its left
    // neighbor; the remaining tabs are already at their new bounds.
    expect(tabWidth(tester, 't2'), 120);
    expect(tabWidth(tester, 't0'), 120);
    await tester.pump(const Duration(milliseconds: 100));
    expect(closed, isEmpty);
    expect(tabWidth(tester, 't2'), greaterThan(0));
    expect(tabWidth(tester, 't2'), lessThan(120));
    await tester.pump(const Duration(milliseconds: 120));
    expect(closed, <String>['t2']);

    // The remaining tabs were laid out as if t2 were already gone, so the
    // removal does not start a second reflow.
    await update(tester, _tabs(tabs: manyTabs(2), activeTabId: 't0'));
    expect(tabWidth(tester, 't0'), 120);
    expect(tabWidth(tester, 't1'), 120);
  });

  testWidgets('closing the active tab collapses it and hands off activation', (
    tester,
  ) async {
    final closed = <String>[];
    var tabs = manyTabs(3);
    var active = 't1';
    await pumpHost(
      tester,
      StatefulBuilder(
        builder: (context, setState) => _tabs(
          tabs: tabs,
          activeTabId: active,
          onTabClose: (id) {
            closed.add(id);
            setState(() {
              tabs = tabs.where((tab) => tab.id != id).toList();
              if (active == id) active = tabs.first.id;
            });
          },
        ),
      ),
    );
    final mouse = await startMouse(tester);
    await mouse.moveTo(
      tester.getCenter(find.byKey(const ValueKey('semi-chrome-tab-t1'))),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('semi-chrome-tab-close-t1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    expect(tabWidth(tester, 't1'), greaterThan(0));
    expect(tabWidth(tester, 't1'), lessThan(120));
    await tester.pump(const Duration(milliseconds: 120));
    expect(closed, <String>['t1']);
    expect(find.byKey(const ValueKey('semi-chrome-tab-t1')), findsNothing);
    expect(active, 't0');
  });

  testWidgets('immediate layout mode closes without an animation', (
    tester,
  ) async {
    final closed = <String>[];
    var tabs = manyTabs(3);
    await pumpHost(
      tester,
      StatefulBuilder(
        builder: (context, setState) => _tabs(
          tabs: tabs,
          activeTabId: 't0',
          layoutAnimation: SemiChromeTabLayoutAnimation.immediate,
          onTabClose: (id) {
            closed.add(id);
            setState(() {
              tabs = tabs.where((tab) => tab.id != id).toList();
            });
          },
        ),
      ),
    );
    final mouse = await startMouse(tester);
    await mouse.moveTo(
      tester.getCenter(find.byKey(const ValueKey('semi-chrome-tab-t2'))),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('semi-chrome-tab-close-t2')));
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(closed, <String>['t2']);
    expect(find.byKey(const ValueKey('semi-chrome-tab-t2')), findsNothing);
  });

  testWidgets('closing a tab while remaining tabs widen does not overflow', (
    tester,
  ) async {
    final mouse = await startMouse(tester);
    var tabs = manyTabs(10);
    var activeTabId = 't0';
    final closed = <String>[];

    await pumpHost(
      tester,
      StatefulBuilder(
        builder: (context, setState) => _tabs(
          tabs: tabs,
          activeTabId: activeTabId,
          onTabActivate: (id) => setState(() => activeTabId = id),
          onTabClose: (id) {
            closed.add(id);
            setState(() {
              tabs = tabs.where((tab) => tab.id != id).toList();
              if (activeTabId == id) activeTabId = tabs.first.id;
            });
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final lastTab = find.byKey(const ValueKey('semi-chrome-tab-t9'));
    await mouse.moveTo(tester.getCenter(lastTab));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('semi-chrome-tab-close-t9')));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(closed, isEmpty);

    // The close callback removes the tab; all remaining bounds animate toward
    // their wider targets. Check every intermediate frame for RenderFlex errors.
    for (var elapsed = 0; elapsed < 360; elapsed += 20) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(tester.takeException(), isNull);
    }
    expect(closed, <String>['t9']);
    expect(tabs, hasLength(9));
    expect(tabWidth(tester, 't0'), greaterThan(56));
  });

  testWidgets('the add button reports onTabAdd', (tester) async {
    var added = false;
    await pumpHost(
      tester,
      _tabs(tabs: manyTabs(2), activeTabId: 't0', onTabAdd: () => added = true),
    );
    await tester.tap(byLabel('Add tab'));
    await tester.pump();
    expect(added, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a new tab expands from the insertion point like Chromium', (
    tester,
  ) async {
    await pumpHost(tester, _tabs(tabs: manyTabs(2), activeTabId: 't0'));
    final addButton = byLabel('Add tab');
    final initialAddLeft = tester.getRect(addButton).left;

    await update(tester, _tabs(tabs: manyTabs(3), activeTabId: 't0'));
    final newTab = find.byKey(const ValueKey('semi-chrome-tab-t2'));

    // Chromium starts the inserted tab as a zero-width sliver joined to the
    // previous tab's current right edge (the overlap width is zero here
    // because our tabs are adjacent), then expands it to its ideal bounds.
    expect(tester.getTopLeft(newTab).dx, 240);
    expect(tester.getSize(newTab).width, 0);
    expect(tester.getRect(addButton).left, initialAddLeft);
    expect(
      find.byKey(const ValueKey('semi-chrome-tab-entering-t2')),
      findsNothing,
    );

    await tester.pump(const Duration(milliseconds: 100));
    final midWidth = tester.getSize(newTab).width;
    expect(midWidth, greaterThan(0));
    expect(midWidth, lessThan(120));
    // The add slot moves with the strip instead of jumping into place.
    expect(tester.getRect(addButton).left, greaterThan(initialAddLeft));

    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getSize(newTab).width, 120);
    expect(tester.getTopLeft(newTab).dx, 240);
    expect(tester.getRect(addButton).left, closeTo(initialAddLeft + 120, 0.5));
  });

  testWidgets('inserts at the front and back expand from their gaps', (
    tester,
  ) async {
    await pumpHost(tester, _tabs(tabs: manyTabs(3), activeTabId: 't1'));
    await update(
      tester,
      _tabs(
        tabs: <SemiChromeTabItem>[
          const SemiChromeTabItem(id: 'lead', title: 'Lead'),
          ...manyTabs(3),
          const SemiChromeTabItem(id: 'tail', title: 'Tail'),
        ],
        activeTabId: 't1',
      ),
    );
    final lead = find.byKey(const ValueKey('semi-chrome-tab-lead'));
    final tail = find.byKey(const ValueKey('semi-chrome-tab-tail'));
    expect(tester.getSize(lead).width, 0);
    expect(tester.getTopLeft(lead).dx, 0);
    expect(tester.getSize(tail).width, 0);
    // The trailing insert starts at the old last tab's right edge.
    expect(tester.getTopLeft(tail).dx, 360);

    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 30));
      expect(tester.takeException(), isNull);
    }
    expect(tester.getSize(lead).width, closeTo(112.4, 0.01));
    expect(tester.getSize(tail).width, closeTo(112.4, 0.01));
  });

  testWidgets('a new tab with an icon does not overflow while expanding', (
    tester,
  ) async {
    await pumpHost(tester, _tabs(tabs: manyTabs(2), activeTabId: 't0'));
    await update(
      tester,
      _tabs(
        tabs: <SemiChromeTabItem>[
          ...manyTabs(2),
          const SemiChromeTabItem(
            id: 't2',
            title: 'New tab',
            icon: SizedBox(width: 16, height: 16),
          ),
        ],
        activeTabId: 't0',
      ),
    );
    for (var i = 0; i < 9; i++) {
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('drag and drop reports before/after against the target', (
    tester,
  ) async {
    SemiChromeTabReorderInfo? reorder;
    await pumpHost(
      tester,
      _tabs(
        tabs: manyTabs(3),
        activeTabId: 't0',
        onTabReorder: (info) => reorder = info,
      ),
    );
    final mouse = await startMouse(tester);
    final source = tester.getCenter(
      find.byKey(const ValueKey('semi-chrome-tab-t0')),
    );
    final target = tester.getCenter(
      find.byKey(const ValueKey('semi-chrome-tab-t1')),
    );
    await mouse.moveTo(source);
    await mouse.down(source);
    await tester.pump();
    await mouse.moveTo(target + const Offset(30, 0));
    await tester.pump();
    await mouse.up();
    await tester.pump();
    expect(reorder, isNotNull);
    expect(reorder!.tabId, 't0');
    expect(reorder!.targetTabId, 't1');
    expect(reorder!.position, SemiChromeTabReorderPosition.after);
  });

  testWidgets('context menu emits batch close actions', (tester) async {
    String? closeLeft;
    await pumpHost(
      tester,
      _tabs(
        tabs: manyTabs(3),
        activeTabId: 't1',
        onTabCloseLeft: (id) => closeLeft = id,
      ),
    );
    await tester.tap(
      find.byKey(const ValueKey('semi-chrome-tab-t1')),
      buttons: kSecondaryButton,
    );
    await tester.pumpAndSettle();
    // The menu is rendered by the shared SemiContextMenu, not a local popup.
    expect(find.byType(SemiMenuSurface), findsOneWidget);
    expect(find.text('Close all to the right'), findsOneWidget);
    expect(find.text('Close other tabs'), findsOneWidget);
    await tester.tap(find.text('Close all to the left'));
    await tester.pumpAndSettle();
    expect(closeLeft, 't1');
    expect(find.text('Close all to the left'), findsNothing);
  });

  testWidgets('long press opens the context menu on touch devices', (
    tester,
  ) async {
    String? activated;
    await pumpHost(
      tester,
      _tabs(
        tabs: manyTabs(3),
        activeTabId: 't1',
        onTabActivate: (id) => activated = id,
      ),
    );
    // Radix `ContextMenuTrigger` uses a 700ms touch long press (longer than
    // the test framework's 600ms `longPress`), and the release must not
    // activate the tab.
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('semi-chrome-tab-t2'))),
    );
    await tester.pump(
      kSemiContextMenuLongPressDelay + const Duration(milliseconds: 50),
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('Close all to the left'), findsOneWidget);
    expect(find.text('Close other tabs'), findsOneWidget);
    expect(activated, isNull);
  });

  testWidgets('group menu switches groups and exposes row actions on hover', (
    tester,
  ) async {
    String? switched;
    String? renamed;
    var added = false;
    await pumpHost(
      tester,
      _tabs(
        tabs: manyTabs(2),
        activeTabId: 't0',
        groups: const <SemiChromeTabGroup>[
          SemiChromeTabGroup(id: 'work', name: 'Work'),
          SemiChromeTabGroup(id: 'study', name: 'Study'),
        ],
        activeGroupId: 'work',
        onGroupSwitch: (id) => switched = id,
        onGroupRename: (id) => renamed = id,
        onGroupAdd: () => added = true,
      ),
    );
    await tester.tap(byLabel('Select group'));
    await tester.pumpAndSettle();
    final work = tester.widget<Text>(find.text('Work'));
    expect(work.style?.color, const SemiThemeData.light().colors.colorPrimary);
    expect(work.style?.fontWeight, FontWeight.w600);
    expect(find.text('＋ New group'), findsOneWidget);
    expect(byLabel('Rename Work'), findsNothing);

    final mouse = await startMouse(tester);
    await mouse.moveTo(tester.getCenter(find.text('Work')));
    await tester.pump();
    expect(byLabel('Rename Work'), findsOneWidget);
    await tester.tap(byLabel('Rename Work'));
    await tester.pumpAndSettle();
    expect(renamed, 'work');
    expect(find.text('Study'), findsNothing);

    await tester.tap(byLabel('Select group'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Study'));
    await tester.pumpAndSettle();
    expect(switched, 'study');

    await tester.tap(byLabel('Select group'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('＋ New group'));
    await tester.pumpAndSettle();
    expect(added, isTrue);
  });

  testWidgets('overflow buttons and hidden-tab popover', (tester) async {
    String? activated;
    await pumpHost(
      tester,
      _tabs(
        tabs: manyTabs(12),
        activeTabId: 't0',
        onTabActivate: (id) => activated = id,
      ),
    );
    await tester.pump();
    expect(byLabel('Scroll tabs left'), findsNothing);
    expect(byLabel('Scroll tabs right'), findsOneWidget);

    final mouse = await startMouse(tester);
    await mouse.moveTo(tester.getCenter(byLabel('Scroll tabs right')));
    await tester.pumpAndSettle();
    // The last tab is clipped to the right of the visible area.
    expect(find.text('T11'), findsNWidgets(2));
    await tester.tap(find.text('T11').last);
    await tester.pump();
    expect(activated, 't11');

    await tester.tap(byLabel('Scroll tabs right'));
    await tester.pumpAndSettle();
    expect(_scrollPosition(tester).pixels, greaterThan(0));
    expect(byLabel('Scroll tabs left'), findsOneWidget);
  });

  testWidgets('mouse wheel scrolls the strip horizontally', (tester) async {
    await pumpHost(tester, _tabs(tabs: manyTabs(12), activeTabId: 't0'));
    await tester.pump();
    final mouse = await startMouse(tester);
    final center = tester.getCenter(
      find.byKey(const ValueKey('semi-chrome-tab-t3')),
    );
    await mouse.moveTo(center);
    await tester.sendEventToBinding(
      PointerScrollEvent(position: center, scrollDelta: const Offset(0, 120)),
    );
    await tester.pump();
    expect(_scrollPosition(tester).pixels, 62);
  });

  testWidgets('active tab is revealed when it changes', (tester) async {
    await pumpHost(tester, _tabs(tabs: manyTabs(12), activeTabId: 't11'));
    await tester.pump();
    expect(_scrollPosition(tester).pixels, greaterThan(0));
    final scrolled = _scrollPosition(tester).pixels;

    await update(tester, _tabs(tabs: manyTabs(12), activeTabId: 't0'));
    await tester.pump();
    expect(_scrollPosition(tester).pixels, lessThan(scrolled));
    expect(_scrollPosition(tester).pixels, 0);
  });

  testWidgets('Chromium title tail fade only wraps overflowing title text', (
    tester,
  ) async {
    final mouse = await startMouse(tester);
    await pumpHost(
      tester,
      _tabs(
        tabs: const <SemiChromeTabItem>[
          SemiChromeTabItem(
            id: 'long',
            title: 'A very long title that overflows the tab',
          ),
          SemiChromeTabItem(id: 'short', title: 'Short'),
        ],
        activeTabId: 'long',
        renderTabIcon: (tab) => const SizedBox.square(dimension: 16),
      ),
    );

    await mouse.moveTo(
      tester.getCenter(find.byKey(const ValueKey('semi-chrome-tab-long'))),
    );
    await tester.pump();
    final fade = find.byKey(const ValueKey('semi-chrome-tab-title-fade'));
    expect(fade, findsOneWidget);
    final fadeRect = tester.getRect(fade);
    final titleRect = tester.getRect(
      find.byKey(const ValueKey('semi-chrome-tab-title-long')),
    );
    final tabRect = tester.getRect(
      find.byKey(const ValueKey('semi-chrome-tab-long')),
    );
    expect(fadeRect.left, greaterThanOrEqualTo(titleRect.left));
    expect(fadeRect.right, lessThanOrEqualTo(titleRect.right));
    expect(fadeRect.right, lessThanOrEqualTo(tabRect.right));
    expect(find.byType(ShaderMask), findsOneWidget);
  });

  testWidgets('short titles do not create a Chromium fade mask', (
    tester,
  ) async {
    final mouse = await startMouse(tester);
    await pumpHost(
      tester,
      _tabs(
        tabs: const <SemiChromeTabItem>[
          SemiChromeTabItem(id: 'short', title: 'Short'),
        ],
        activeTabId: 'short',
      ),
    );
    await mouse.moveTo(
      tester.getCenter(find.byKey(const ValueKey('semi-chrome-tab-short'))),
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey('semi-chrome-tab-title-fade')),
      findsNothing,
    );
  });

  testWidgets('Chromium title fade follows RTL tail direction', (tester) async {
    final mouse = await startMouse(tester);
    await pumpHost(
      tester,
      Directionality(
        textDirection: TextDirection.rtl,
        child: _tabs(
          tabs: const <SemiChromeTabItem>[
            SemiChromeTabItem(
              id: 'rtl',
              title: 'عنوان طويل جدا لا يتسع داخل اللسان',
            ),
          ],
          activeTabId: 'rtl',
        ),
      ),
    );
    await mouse.moveTo(
      tester.getCenter(find.byKey(const ValueKey('semi-chrome-tab-rtl'))),
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey('semi-chrome-tab-title-fade')),
      findsOneWidget,
    );
  });

  testWidgets('tooltip follows truncated/always/never and custom renderers', (
    tester,
  ) async {
    final mouse = await startMouse(tester);
    const longTitle = 'A very long tab title that cannot possibly fit';
    var rendererCalls = 0;

    await pumpHost(
      tester,
      _tabs(
        tabs: const <SemiChromeTabItem>[
          SemiChromeTabItem(id: 'long', title: longTitle),
          SemiChromeTabItem(id: 'short', title: 'Short'),
        ],
        activeTabId: 'long',
        renderTabTooltip: (tab) {
          rendererCalls++;
          return Text('TIP ${tab.id}');
        },
      ),
    );
    await mouse.moveTo(
      tester.getCenter(find.byKey(const ValueKey('semi-chrome-tab-long'))),
    );
    // SemiTooltip defers its overlay by a frame or two while it positions.
    await tester.pumpAndSettle();
    expect(find.text('TIP long'), findsOneWidget);

    await mouse.moveTo(
      tester.getCenter(find.byKey(const ValueKey('semi-chrome-tab-short'))),
    );
    await tester.pump();
    expect(find.text('TIP short'), findsNothing);
    await tester.pump(const Duration(milliseconds: 140));
    expect(find.text('TIP long'), findsNothing);

    await update(
      tester,
      _tabs(
        tabs: const <SemiChromeTabItem>[
          SemiChromeTabItem(id: 'short', title: 'Short'),
        ],
        activeTabId: 'short',
        tooltipMode: SemiChromeTabTooltipMode.always,
        layoutAnimation: SemiChromeTabLayoutAnimation.immediate,
        renderTabTooltip: (_) => const Text('ALWAYS'),
      ),
    );
    await tester.pump();
    await mouse.moveTo(
      tester.getCenter(find.byKey(const ValueKey('semi-chrome-tab-short'))),
    );
    await tester.pumpAndSettle();
    expect(find.text('ALWAYS'), findsOneWidget);

    await update(
      tester,
      _tabs(
        tabs: const <SemiChromeTabItem>[
          SemiChromeTabItem(id: 'long', title: longTitle),
        ],
        activeTabId: 'long',
        renderTabTooltip: (_) => null,
      ),
    );
    await tester.pump();
    await mouse.moveTo(const Offset(1, 1));
    await tester.pump(const Duration(milliseconds: 140));
    await mouse.moveTo(
      tester.getCenter(find.byKey(const ValueKey('semi-chrome-tab-long'))),
    );
    await tester.pump();
    expect(rendererCalls, greaterThan(0));
    expect(find.text('TIP long'), findsNothing);

    await update(
      tester,
      _tabs(
        tabs: const <SemiChromeTabItem>[
          SemiChromeTabItem(id: 'long', title: longTitle),
        ],
        activeTabId: 'long',
        tooltipMode: SemiChromeTabTooltipMode.never,
        renderTabTooltip: (_) => const Text('NEVER'),
      ),
    );
    await mouse.moveTo(const Offset(1, 1));
    await tester.pump(const Duration(milliseconds: 140));
    await mouse.moveTo(
      tester.getCenter(find.byKey(const ValueKey('semi-chrome-tab-long'))),
    );
    await tester.pump();
    expect(find.text('NEVER'), findsNothing);
  });

  testWidgets('adding the first tab animates without layout overflow', (
    tester,
  ) async {
    await pumpHost(tester, _tabs(tabs: const <SemiChromeTabItem>[]));
    await tester.pumpAndSettle();
    await update(tester, _tabs(tabs: manyTabs(1), activeTabId: 't0'));
    for (final ms in <int>[0, 16, 50, 100, 150, 250]) {
      if (ms > 0) await tester.pump(Duration(milliseconds: ms));
      // The trailing slot (tab divider + add button) used to be squeezed by
      // its own width animation here, flashing a RenderFlex overflow banner
      // for the whole insert animation.
      expect(_flexOverflows(tester), isEmpty, reason: 'overflow at +${ms}ms');
    }
    await tester.pumpAndSettle();
    expect(_flexOverflows(tester), isEmpty);
  });

  testWidgets('labels follow SemiLocalizations', (tester) async {
    await pumpHost(
      tester,
      _tabs(tabs: manyTabs(1), activeTabId: 't0'),
      locale: const Locale('zh', 'CN'),
    );
    expect(byLabel('添加标签页'), findsOneWidget);

    await pumpHost(
      tester,
      _tabs(tabs: manyTabs(1), activeTabId: 't0'),
      locale: const Locale('ko', 'KR'),
    );
    expect(byLabel('탭 추가'), findsOneWidget);

    // Languages added with the upstream locale port use the translated
    // Chrome-tab dictionary (German here).
    await pumpHost(
      tester,
      _tabs(tabs: manyTabs(1), activeTabId: 't0'),
      locale: const Locale('de'),
    );
    expect(byLabel('Tab hinzufügen'), findsOneWidget);
  });

  testWidgets('hide flags remove the add and group controls', (tester) async {
    await pumpHost(
      tester,
      _tabs(
        tabs: manyTabs(2),
        activeTabId: 't0',
        hideAddButton: true,
        hideGroupButton: true,
      ),
    );
    expect(find.text('+'), findsNothing);
    expect(byLabel('Select group'), findsNothing);
    expect(byLabel('Add tab'), findsNothing);
  });

  testWidgets('empty tabs still show the add button and group menu', (
    tester,
  ) async {
    await pumpHost(
      tester,
      _tabs(
        tabs: const <SemiChromeTabItem>[],
        activeGroupId: 'work',
        groups: const <SemiChromeTabGroup>[
          SemiChromeTabGroup(id: 'work', name: 'Work'),
        ],
      ),
    );
    expect(byLabel('Add tab'), findsOneWidget);
    await tester.tap(byLabel('Select group'));
    await tester.pumpAndSettle();
    expect(find.text('＋ New group'), findsOneWidget);
  });

  testWidgets('local and nested themes merge before resolving', (tester) async {
    late SemiResolvedChromeTabThemeData resolved;
    await pumpHost(
      tester,
      SemiChromeTabTheme(
        data: const SemiChromeTabThemeData(chromeTabsHeight: 48),
        child: SemiChromeTabTheme(
          data: const SemiChromeTabThemeData(chromeTabRadius: 12),
          child: Builder(
            builder: (context) {
              resolved = SemiChromeTabTheme.resolve(context);
              return _tabs(
                tabs: manyTabs(2),
                activeTabId: 't0',
                hideAddButton: true,
                hideGroupButton: true,
              );
            },
          ),
        ),
      ),
    );
    expect(resolved.chromeTabsHeight, 48);
    expect(resolved.chromeTabHeight, 48);
    expect(resolved.chromeTabRadius, 12);
    expect(tester.getSize(find.byType(SemiChromeTab)).height, 48);
  });

  group('leading / trailing slots', () {
    const leadingKey = ValueKey<String>('slot-leading');
    const trailingKey = ValueKey<String>('slot-trailing');
    Finder tabBox(String id) =>
        find.byKey(ValueKey<String>('semi-chrome-tab-$id'));

    testWidgets('no slots keeps the first tab at the strip origin', (
      tester,
    ) async {
      await pumpHost(tester, _tabs(tabs: manyTabs(2), activeTabId: 't0'));
      final strip = tester.getRect(find.byType(SemiChromeTab));
      expect(strip.left, 0);
      expect(tester.getRect(tabBox('t0')).left, strip.left);
    });

    testWidgets('leading shifts the first tab and stretches to strip height', (
      tester,
    ) async {
      String? activated;
      await pumpHost(
        tester,
        _tabs(
          tabs: manyTabs(2),
          activeTabId: 't0',
          leading: const SizedBox(key: leadingKey, width: 72),
          onTabActivate: (id) => activated = id,
        ),
      );
      final strip = tester.getRect(find.byType(SemiChromeTab));
      final slot = tester.getRect(find.byKey(leadingKey));
      expect(slot.left, strip.left);
      expect(slot.width, 72);
      expect(slot.height, strip.height);

      final first = tester.getRect(tabBox('t0'));
      final second = tester.getRect(tabBox('t1'));
      expect(first.left, strip.left + 72);
      expect(first.right, lessThanOrEqualTo(second.left));

      // The slot does not take tab gestures; the shifted tabs still receive
      // theirs.
      await tester.tapAt(slot.center);
      await tester.pump();
      expect(activated, isNull);
      await tester.tap(tabBox('t1'));
      await tester.pump();
      expect(activated, 't1');
      expect(_flexOverflows(tester), isEmpty);
    });

    testWidgets('trailing sits at the right edge, after the add button', (
      tester,
    ) async {
      await pumpHost(
        tester,
        _tabs(
          tabs: manyTabs(2),
          activeTabId: 't0',
          trailing: const SizedBox(key: trailingKey, width: 138),
        ),
      );
      final strip = tester.getRect(find.byType(SemiChromeTab));
      final trailing = tester.getRect(find.byKey(trailingKey));
      expect(trailing.right, strip.right);
      expect(trailing.width, 138);
      expect(trailing.height, strip.height);
      final add = tester.getRect(byLabel('Add tab'));
      expect(add.right, lessThanOrEqualTo(trailing.left));
      expect(_flexOverflows(tester), isEmpty);
    });

    testWidgets('group button stays before trailing', (tester) async {
      await pumpHost(
        tester,
        _tabs(
          tabs: manyTabs(2),
          activeTabId: 't0',
          groups: const <SemiChromeTabGroup>[
            SemiChromeTabGroup(id: 'g', name: 'G'),
          ],
          activeGroupId: 'g',
          trailing: const SizedBox(key: trailingKey, width: 138),
        ),
      );
      final trailing = tester.getRect(find.byKey(trailingKey));
      final group = tester.getRect(byLabel('Select group'));
      expect(group.right, lessThanOrEqualTo(trailing.left));
      expect(_flexOverflows(tester), isEmpty);
    });

    testWidgets('both slots with many tabs: no overlap, overflow or drift', (
      tester,
    ) async {
      await pumpHost(
        tester,
        _tabs(
          tabs: manyTabs(30),
          activeTabId: 't0',
          hideGroupButton: true,
          leading: const SizedBox(key: leadingKey, width: 72),
          trailing: const SizedBox(key: trailingKey, width: 138),
        ),
      );
      await tester.pumpAndSettle();
      final strip = tester.getRect(find.byType(SemiChromeTab));
      final slot = tester.getRect(find.byKey(leadingKey));
      final trailing = tester.getRect(find.byKey(trailingKey));
      expect(slot.left, strip.left);
      expect(trailing.right, strip.right);
      expect(slot.right, lessThanOrEqualTo(trailing.left));
      final first = tester.getRect(tabBox('t0'));
      expect(first.left, greaterThanOrEqualTo(slot.right));
      expect(first.right, lessThanOrEqualTo(trailing.left));
      expect(byLabel('Scroll tabs right'), findsOneWidget);
      expect(_flexOverflows(tester), isEmpty);

      // Scrolling the tabs leaves the slots fixed.
      final gesture = await startMouse(tester);
      await gesture.moveTo(tester.getCenter(byLabel('Scroll tabs right')));
      await tester.tap(byLabel('Scroll tabs right'));
      await tester.pumpAndSettle();
      expect(_scrollPosition(tester).pixels, greaterThan(0));
      expect(tester.getRect(find.byKey(leadingKey)), slot);
      expect(tester.getRect(find.byKey(trailingKey)), trailing);
      expect(_flexOverflows(tester), isEmpty);
    });
  });

  group('emptyArea slot', () {
    const areaKey = ValueKey<String>('slot-empty-area');

    testWidgets('fills only the space after the last tab and add button', (
      tester,
    ) async {
      await pumpHost(
        tester,
        _tabs(
          tabs: manyTabs(2),
          activeTabId: 't0',
          emptyArea: const SizedBox(key: areaKey),
        ),
      );
      final strip = tester.getRect(find.byType(SemiChromeTab));
      final area = tester.getRect(find.byKey(areaKey));
      final add = tester.getRect(byLabel('Add tab'));
      final last = tester.getRect(
        find.byKey(const ValueKey<String>('semi-chrome-tab-t1')),
      );
      expect(area.left, greaterThanOrEqualTo(add.right));
      // 视口右侧留给 group 按钮（默认显示），所以它到分界为止。
      expect(area.right, lessThanOrEqualTo(strip.right));
      expect(area.height, strip.height);
      expect(last.right, lessThanOrEqualTo(add.left));
      expect(_flexOverflows(tester), isEmpty);
    });

    testWidgets('does not cover tabs or the add button, clicks still land', (
      tester,
    ) async {
      String? activated;
      var added = 0;
      await pumpHost(
        tester,
        _tabs(
          tabs: manyTabs(2),
          activeTabId: 't0',
          emptyArea: const SizedBox(key: areaKey),
          onTabActivate: (id) => activated = id,
          onTabAdd: () => added++,
        ),
      );
      final area = tester.getRect(find.byKey(areaKey));
      expect(area.width, greaterThan(50));
      await tester.tap(
        find.byKey(const ValueKey<String>('semi-chrome-tab-t1')),
      );
      await tester.tap(byLabel('Add tab'));
      await tester.pump();
      expect(activated, 't1');
      expect(added, 1);
    });

    testWidgets('many tabs: no empty area, no overlap', (tester) async {
      await pumpHost(
        tester,
        _tabs(
          tabs: manyTabs(30),
          activeTabId: 't0',
          emptyArea: const SizedBox(key: areaKey),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(areaKey).evaluate().isEmpty ||
            tester.getSize(find.byKey(areaKey)).width == 0,
        isTrue,
      );
      expect(_flexOverflows(tester), isEmpty);
    });
  });
}
