import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

import 'semi_tab_strip_test.dart' as harness;

void main() {
  testWidgets('auto more opens actual popup on hover and selects hidden tab', (
    tester,
  ) async {
    final changes = <String>[];
    final tabs = ValueNotifier(const [
      SemiTabStripData(itemKey: 'a', tab: 'Visible'),
      SemiTabStripData(itemKey: 'b', tab: 'Hidden second'),
      SemiTabStripData(itemKey: 'c', tab: 'Hidden third'),
    ]);
    addTearDown(tabs.dispose);
    await harness.pumpHost(
      tester,
      ValueListenableBuilder<List<SemiTabStripData>>(
        valueListenable: tabs,
        builder: (context, list, _) => SemiTabStrip(
          moreAuto: true,
          tabList: list,
          activeKey: 'a',
          onChange: changes.add,
        ),
      ),
      width: 220,
    );
    await tester.pumpAndSettle();
    // Adding a hidden tab leaves the visible count unchanged. The popup must
    // still contain all hidden entries after this rebuild.
    tabs.value = [
      ...tabs.value,
      const SemiTabStripData(itemKey: 'd', tab: 'Hidden fourth'),
    ];
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(900, 600));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('更多')));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Hidden fourth').hitTestable(), findsOneWidget);
    final menuRow = find.text('Hidden third').hitTestable();
    expect(menuRow, findsOneWidget);
    final rect = tester.getRect(menuRow);
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThan(800));
    await tester.tap(menuRow);
    await tester.pump();
    expect(changes, ['c']);
  });
}
