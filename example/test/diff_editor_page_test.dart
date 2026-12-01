// Diff editor demo: two panes, overview ruler, and a collapsible unchanged band.
import 'package:example/pages/diff_editor.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

void main() {
  testWidgets('页面渲染、双栏对齐与折叠区域展开', (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() async => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const SemiApp(home: DiffEditorPage()));
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.takeException(), isNull);
    expect(find.byType(DiffPane), findsNWidgets(2));
    expect(
      find.byKey(const ValueKey<String>('diff-overview-ruler')),
      findsOneWidget,
    );

    // One band per pane, at the same vertical position.
    expect(find.textContaining('unchanged lines'), findsNWidgets(2));
    await tester.tap(find.textContaining('unchanged lines').first);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('unchanged lines'), findsNothing);

    // Monaco's `renderSideBySide: false` is a single inline column.
    await tester.tap(find.text('Side by side'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(DiffPane), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('diff-gutter-unified')),
      findsOneWidget,
    );

    await tester.tap(find.text('Side by side'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(DiffPane), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the diff editor follows the window height', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() async => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const SemiApp(home: DiffEditorPage()));
    await tester.pump(const Duration(milliseconds: 100));
    final double tall = tester.getSize(find.byType(SemiDiffEditor)).height;

    await tester.binding.setSurfaceSize(const Size(1200, 800));
    await tester.pump(const Duration(milliseconds: 100));
    final double short = tester.getSize(find.byType(SemiDiffEditor)).height;

    expect(short, lessThan(tall));
    expect(short, greaterThan(0));
    expect(tester.takeException(), isNull);
  });
}
