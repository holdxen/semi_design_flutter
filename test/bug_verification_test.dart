// Regression tests for the bugs found in the component audit.
//
// Every case here failed before the fix (it asserted the correct behavior the
// component should have, so the failure proved the bug) and passes after it.
// Keep them passing: a regression turns one of these red.
//
// Run: flutter test test/bug_verification_test.dart
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/overlay/dialog_engine/flutter_smart_dialog.dart';
import 'package:semi_design_flutter/src/overlay/dialog_engine/helper/dialog_proxy.dart';
import 'package:semi_design_flutter/src/semi_data_grid/cells/semi_cell_types.dart';
import 'package:semi_design_flutter/src/semi_data_grid/cells/semi_sparkline_cell.dart';
import 'package:semi_design_flutter/src/semi_data_grid/internal/data_grid/semi_geometry.dart';

final _hostBody = ValueNotifier<Widget>(const SizedBox.shrink());

Widget _host(Widget child, {double width = 600, double height = 400}) {
  _hostBody.value = child;
  return SemiTheme(
    data: const SemiThemeData.light(),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(1200, 900)),
        child: Overlay(
          initialEntries: [
            OverlayEntry(
              builder: (context) => ValueListenableBuilder<Widget>(
                valueListenable: _hostBody,
                builder: (context, child, _) => Center(
                  child: SizedBox(width: width, height: height, child: child),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> _pump(WidgetTester tester, Widget child,
    {double width = 600, double height = 400}) async {
  await tester.binding.setSurfaceSize(const Size(1200, 1200));
  await tester.pumpWidget(_host(child, width: width, height: height));
  await tester.pump();
}

/// Rebuilds the host body in place (keeps element identity -> didUpdateWidget).
Future<void> _setBody(WidgetTester tester, Widget child,
    {double width = 600, double height = 400}) async {
  _hostBody.value = child;
  await tester.pump();
  await tester.pump();
}

void main() {
  // -------------------------------------------------------------------------
  // Pure Dart / localization
  // -------------------------------------------------------------------------

  test('formatNumeral: positive exponent "1e+3" is one number', () {
    expect(formatNumeral('1e+3', precision: 2), '1000.00');
    expect(formatNumeral('1e-3', precision: 3), '0.001');
    // `numbers` formats without a thousands separator (as for 1000 itself).
    expect(formatNumeral('1e+3', rule: SemiNumeralRule.numbers), '1000');
  });

  test('ca locale: transferTotal substitutes the count, no literal {total}',
      () {
    final ca = SemiLocalizations.forLocale(const Locale('ca'));
    expect(ca.transferTotal(3), isNot(contains('{total}')));
    expect(ca.transferTotal(3), contains('3'));
    expect(ca.transferSelected(2), isNot(contains('{total}')));
  });

  test('SemiTextMetrics cache key distinguishes textAlign/textDirection', () {
    final metrics = SemiTextMetrics();
    const style = TextStyle(fontSize: 12);
    final left = metrics.painter(
      'hello',
      style,
      maxWidth: 100,
      textAlign: TextAlign.left,
      textDirection: TextDirection.ltr,
    );
    final right = metrics.painter(
      'hello',
      style,
      maxWidth: 100,
      textAlign: TextAlign.right,
      textDirection: TextDirection.ltr,
    );
    expect(
      identical(left, right),
      isFalse,
      reason: 'a cached painter must not be reused across textAlign values',
    );
    expect(right.textAlign, TextAlign.right);
  });

  testWidgets('sparkline: an empty yAxis does not throw during paint',
      (tester) async {
    const renderer = SemiSparklineCellRenderer();
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final args = SemiDrawCellArgs(
      canvas: canvas,
      theme: SemiDataGridTheme.light(),
      col: 0,
      row: 0,
      rect: const SemiRectangle(x: 0, y: 0, width: 100, height: 30),
      cell: const SemiSparklineCell(
        data: SemiSparklineCellData(values: [1, 2, 3], yAxis: []),
      ),
      highlighted: false,
      metrics: SemiTextMetrics(),
    );
    expect(
      () => renderer.draw(args),
      returnsNormally,
      reason: 'StateError: No element on an empty yAxis crashes the grid paint',
    );
  });

  // -------------------------------------------------------------------------
  // App / date picker localization
  // -------------------------------------------------------------------------

  testWidgets('SemiApp: dark mode wires the dark theme color into WidgetsApp',
      (tester) async {
    await tester.pumpWidget(
      const SemiApp(
        themeMode: SemiThemeMode.dark,
        home: SizedBox.shrink(),
      ),
    );
    await tester.pump();
    final app = tester.widget<WidgetsApp>(find.byType(WidgetsApp));
    expect(
      app.color,
      const SemiThemeData.dark().colors.colorBg0,
      reason: 'WidgetsApp.color must follow the resolved (dark) theme',
    );
  });

  testWidgets('date picker: trigger semantics uses the locale label, not '
      'hardcoded English', (tester) async {
    await tester.pumpWidget(
      const SemiApp(
        locale: Locale('en', 'US'),
        home: Center(child: SemiDatePicker()),
      ),
    );
    await tester.pumpAndSettle();
    final expected = SemiLocalizations.forLocale(
      const Locale('en', 'US'),
    ).chooseDate;
    final semantics = tester.getSemantics(find.byType(SemiDatePicker));
    expect(
      semantics.label,
      expected,
      reason: 'the trigger label must come from SemiLocalizations.chooseDate',
    );
  });

  // -------------------------------------------------------------------------
  // Form
  // -------------------------------------------------------------------------

  group('form', () {
    testWidgets('required-only rule accepts non-String values (Switch)',
        (tester) async {
      final controller = SemiFormController();
      await _pump(
        tester,
        SemiForm(
          controller: controller,
          initValues: const {'on': true},
          child: SemiFormSwitch(
            field: 'on',
            label: 'On',
            rules: const [SemiFormFieldRule(required: true)],
          ),
        ),
      );
      Object? thrown;
      try {
        await controller.validate();
      } catch (e) {
        thrown = e;
      }
      expect(
        controller.getError('on'),
        isNull,
        reason: 'required-only rule must not type-check bool as string; '
            'validate threw: $thrown',
      );
    });

    testWidgets('reset() restores the form initValues after an ancestor rebuild',
        (tester) async {
      final controller = SemiFormController();
      late StateSetter setLocal;
      await _pump(tester, StatefulBuilder(builder: (context, setState) {
        setLocal = setState;
        return SemiForm(
          controller: controller,
          initValues: const {'a': 'init'},
          child: Column(
            children: [
              SemiFormField(
                field: 'a',
                builder: (context, control) => SemiInput(
                  value: control.value as String?,
                  onChanged: control.onChanged,
                ),
              ),
              const SemiInput(),
            ],
          ),
        );
      }));
      await tester.enterText(find.byType(SemiInput).first, 'edited');
      await tester.pump();
      expect(controller.getValue('a'), 'edited');
      // Any ancestor rebuild re-creates the SemiFormField widget instance.
      setLocal(() {});
      await tester.pump();
      controller.reset();
      await tester.pump();
      expect(
        controller.getValue('a'),
        'init',
        reason: 'reset must restore initValues, not the edited value',
      );
    });

    testWidgets('integer rule accepts a whole-number double (5.0)',
        (tester) async {
      final controller = SemiFormController();
      await _pump(
        tester,
        SemiForm(
          controller: controller,
          initValues: const {'n': 5.0},
          child: SemiFormField(
            field: 'n',
            initValue: 5.0,
            rules: const [
              SemiFormFieldRule(type: SemiFormFieldRuleType.integer),
            ],
            builder: (context, control) => Text('${control.value}'),
          ),
        ),
      );
      Object? thrown;
      try {
        await controller.validate();
      } catch (e) {
        thrown = e;
      }
      expect(
        controller.getError('n'),
        isNull,
        reason: '5.0 is an integer; validate threw: $thrown',
      );
    });

    testWidgets('setValues fires onChange once for the whole call',
        (tester) async {
      final controller = SemiFormController();
      var onChangeCalls = 0;
      await _pump(
        tester,
        SemiForm(
          controller: controller,
          initValues: const {'a': '1', 'b': '2'},
          onChange: (_) => onChangeCalls++,
          child: Column(
            children: const [
              SemiFormInput(field: 'a', label: 'A'),
              SemiFormInput(field: 'b', label: 'B'),
            ],
          ),
        ),
      );
      onChangeCalls = 0;
      controller.setValues({'a': '9', 'b': '8'});
      await tester.pump();
      expect(onChangeCalls, 1);
    });
  });

  // -------------------------------------------------------------------------
  // Dialog engine
  // -------------------------------------------------------------------------

  group('dialog', () {
    tearDown(DialogProxy.instance.resetForTest);

    testWidgets(
        'external pop of a useSystem dialog must not close an unrelated dialog',
        (tester) async {
      await tester.pumpWidget(const SemiApp(home: Text('home')));
      await tester.pump();

      SmartDialog.show<void>(
        useAnimation: false,
        builder: (_) => const Text('dialog-A'),
      ).ignore();
      await tester.pump();
      expect(find.text('dialog-A'), findsOneWidget);

      SmartDialog.show<void>(
        useSystem: true,
        useAnimation: false,
        builder: (_) => const Text('dialog-B'),
      ).ignore();
      await tester.pumpAndSettle();
      expect(find.text('dialog-B'), findsOneWidget);

      // Simulate the platform back button on the system dialog route.
      final navigator = DialogProxy.contextNavigator!;
      Navigator.of(navigator, rootNavigator: true).pop();
      await tester.pumpAndSettle();

      expect(
        find.text('dialog-A'),
        findsOneWidget,
        reason: 'popping the system dialog route must not dismiss dialog A',
      );
      expect(find.text('dialog-B'), findsNothing);
      // The system dialog left the queue; dialog A legitimately remains.
      expect(
        DialogProxy.instance.dialogQueue.where((i) => i.useSystem).toList(),
        isEmpty,
        reason: 'the popped system dialog must leave the dialog queue',
      );
    });
  });

  // -------------------------------------------------------------------------
  // Tabs keyboard nav with `more`
  // -------------------------------------------------------------------------

  testWidgets('tabs: arrowRight at the last visible tab wraps to the first',
      (tester) async {
    const list = [
      SemiTabData(itemKey: '1', tab: 'Tab 1', content: Text('pane1')),
      SemiTabData(itemKey: '2', tab: 'Tab 2', content: Text('pane2')),
      SemiTabData(itemKey: '3', tab: 'Tab 3', content: Text('pane3')),
      SemiTabData(itemKey: '4', tab: 'Tab 4', content: Text('pane4')),
    ];
    await _pump(
      tester,
      const SemiTabs(
        tabList: list,
        more: 2,
        tabPaneMotion: false,
      ),
    );
    await tester.tap(find.text('Tab 2'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(
      find.text('pane1'),
      findsOneWidget,
      reason: 'focus should wrap from the last visible tab to Tab 1',
    );
  });

  // -------------------------------------------------------------------------
  // Pagination / breadcrumb / slider / carousel edge inputs
  // -------------------------------------------------------------------------

  testWidgets('pagination: updating pageSize to 0 must not throw during build',
      (tester) async {
    await _pump(tester, const SemiPagination(total: 100, pageSize: 10));
    await _setBody(tester, const SemiPagination(total: 100, pageSize: 0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('breadcrumb: maxItemCount 0 must not throw during build',
      (tester) async {
    await _pump(
      tester,
      const SemiBreadcrumb(
        routes: ['a', 'b', 'c', 'd'],
        maxItemCount: 0,
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('slider: step 0 must not emit NaN', (tester) async {
    final values = <Object?>[];
    await _pump(
      tester,
      SizedBox(
        width: 300,
        child: SemiSlider(
          min: 0,
          max: 100,
          step: 0,
          defaultValue: 50,
          onChanged: values.add,
        ),
      ),
    );
    // Tap away from the handle (which sits at the centre for defaultValue: 50).
    final rail = tester.getRect(find.byKey(SemiSlider.railKey));
    await tester.tapAt(
      Offset(rail.left + rail.width * 0.1, rail.center.dy),
    );
    await tester.pump();
    expect(values, isNotEmpty);
    expect(
      values.where((v) => v is double && v.isNaN),
      isEmpty,
      reason: 'step: 0 produced NaN: $values',
    );
  });

  testWidgets('carousel: out-of-range defaultActiveIndex clamps to a valid item',
      (tester) async {
    await _pump(
      tester,
      const SemiCarousel(
        defaultActiveIndex: 5,
        autoPlay: false,
        children: [Text('slide-a'), Text('slide-b')],
      ),
      width: 300,
      height: 200,
    );
    final rendered = find
        .byType(Text)
        .evaluate()
        .map((e) => (e.widget as Text).data)
        .where((t) => t == 'slide-a' || t == 'slide-b')
        .toList();
    expect(
      rendered,
      isNotEmpty,
      reason: 'the carousel must render a valid slide, not a blank body',
    );
  });

  // -------------------------------------------------------------------------
  // Upload
  // -------------------------------------------------------------------------

  testWidgets('upload: picking with an over-limit list does not throw',
      (tester) async {
    await _pump(
      tester,
      SemiUpload(
        limit: 2,
        defaultFileList: const [
          SemiUploadFile(uid: 'u1', name: 'a.png', size: 10),
          SemiUploadFile(uid: 'u2', name: 'b.png', size: 10),
          SemiUploadFile(uid: 'u3', name: 'c.png', size: 10),
        ],
        onPickFiles: () async =>
            const [SemiUploadFile(uid: 'u4', name: 'd.png', size: 10)],
        onRequest: (_) {},
        children: const Text('trigger'),
      ),
    );
    await tester.tap(find.text('trigger'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull,
        reason: 'limit < current list must not hit take(negative)');
  });

  // -------------------------------------------------------------------------
  // Navigation
  // -------------------------------------------------------------------------

  testWidgets('navigation: selected item nested >=2 levels deep opens all ancestors',
      (tester) async {
    await _pump(
      tester,
      SemiNavigation(
        defaultSelectedKeys: const ['leaf'],
        items: const [
          SemiNavigationItem(
            itemKey: 'sub1',
            text: 'Sub1',
            items: [
              SemiNavigationItem(
                itemKey: 'sub2',
                text: 'Sub2',
                items: [
                  SemiNavigationItem(itemKey: 'leaf', text: 'Leaf'),
                ],
              ),
            ],
          ),
        ],
      ),
      width: 240,
      height: 400,
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Leaf'),
      findsOneWidget,
      reason: 'both Sub1 and Sub2 ancestors must be opened',
    );
  });

  // -------------------------------------------------------------------------
  // Scroll bar
  // -------------------------------------------------------------------------

  testWidgets('SemiApp: a nested scrollable gets its own SemiScrollBar',
      (tester) async {
    final semiBar = find.byWidgetPredicate(
      (w) => w is SemiScrollBar && w.thickness == null,
    );
    await tester.pumpWidget(
      SemiApp(
        builder: (_, _) => Directionality(
          textDirection: TextDirection.ltr,
          child: ListView(
            children: [
              const SizedBox(height: 50),
              SizedBox(
                height: 150,
                child: ListView(
                  children: [
                    for (var i = 0; i < 20; i++)
                      SizedBox(height: 30, child: Text('inner$i')),
                  ],
                ),
              ),
              for (var i = 0; i < 30; i++)
                SizedBox(height: 30, child: Text('outer$i')),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(semiBar, findsNWidgets(2),
        reason: 'outer + inner scrollables should each be decorated');
  });

  // -------------------------------------------------------------------------
  // Button theme token
  // -------------------------------------------------------------------------

  testWidgets('button: spacingButtonDefaultPaddingRight is honored by the end side',
      (tester) async {
    await _pump(
      tester,
      SemiTheme(
        data: const SemiThemeData.light().copyWith(
          components: const SemiComponentThemes(
            button: SemiButtonThemeData(
              spacingButtonDefaultPaddingLeft: 16,
              spacingButtonDefaultPaddingRight: 40,
            ),
          ),
        ),
        child: const SemiButton('Go'),
      ),
    );
    final box = tester.widget<AnimatedContainer>(
      find.descendant(
        of: find.byType(SemiButton),
        matching: find.byType(AnimatedContainer),
      ),
    );
    final padding = box.padding! as EdgeInsetsDirectional;
    expect(padding.start, 16);
    expect(
      padding.end,
      40,
      reason: 'the end side must read spacingButtonDefaultPaddingRight',
    );
  });

  // -------------------------------------------------------------------------
  // Data grid
  // -------------------------------------------------------------------------

  group('data grid', () {
    SemiGridCell _cell(SemiItem item, [bool? sticky]) =>
        const SemiTextCell(data: '', displayData: '');

    Widget grid(SemiDataEditorController controller, {int rows = 40}) =>
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 500,
            height: 300,
            child: SemiDataEditor(
              controller: controller,
              props: SemiDataEditorProps(
                columns: [
                  for (var i = 0; i < 10; i++)
                    SemiGridColumn(title: 'C$i', width: 100),
                ],
                rows: rows,
                rowHeight: const SemiRowHeight.fixed(30),
                headerHeight: 30,
                freezeColumns: 1,
                getCellContent: _cell,
                theme: SemiDataGridTheme.light(),
              ),
            ),
          ),
        );

    testWidgets('freezeColumns: horizontal max scroll reaches the true right edge',
        (tester) async {
      final controller = SemiDataEditorController();
      await _pump(tester, grid(controller), width: 500, height: 300);
      await tester.pumpAndSettle();

      controller.scrollTo(
        const SemiScrollPosition.pixel(1e6),
        const SemiScrollPosition.pixel(0),
      );
      await tester.pumpAndSettle();

      final bounds = controller.getBounds(null, null)!;
      // 10*100 content, 500 viewport -> max scrollX must be 500, and the
      // content's right edge must land at the viewport's right edge.
      expect(
        -bounds.x,
        500,
        reason: 'maxScrollX should be columnsWidth - viewportWidth',
      );
      expect(bounds.x + bounds.width, 500);
    });

    testWidgets('shrinking rows re-clamps the scroll offset (row 0 stays visible)',
        (tester) async {
      final controller = SemiDataEditorController();
      await _pump(tester, grid(controller), width: 500, height: 300);
      await tester.pumpAndSettle();

      controller.scrollTo(
        const SemiScrollPosition.pixel(0),
        const SemiScrollPosition.pixel(1e6),
      );
      await tester.pumpAndSettle();
      expect(controller.getBounds(0, 30), isNotNull);

      // Shrink the data set so the old scroll offset is past the end.
      await _setBody(tester, grid(controller, rows: 5), width: 500, height: 300);
      await tester.pumpAndSettle();
      final row0 = controller.getBounds(0, 0)!;
      expect(
        row0.y,
        closeTo(30, 0.01),
        reason: 'after rows shrink to 5 the view must show row 0 at the top '
            'of the body, not keep the stale scroll offset',
      );
    });
  });
}
