// Diff editor demo: two panes, overview ruler, and a collapsible unchanged band.
import 'package:example/pages/diff_editor.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart' show DiffEditorPane;

/// A pane of either layout: the side-by-side diff renders two real inner
/// editors (`DiffEditorPane`), the inline layout still uses the display-document
/// `DiffPane` (upstream renders the inline view with one modified editor plus
/// deleted-code view zones).
Finder _panes() => find.byWidgetPredicate(
  (Widget widget) => widget is DiffPane || widget is DiffEditorPane,
);

void main() {
  testWidgets('页面渲染、双栏对齐与折叠区域展开', (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() async => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const SemiApp(home: DiffEditorPage()));
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.takeException(), isNull);
    expect(_panes(), findsNWidgets(2));
    expect(
      find.byKey(const ValueKey<String>('diff-overview-ruler')),
      findsOneWidget,
    );

    // One band per pane, at the same vertical position.
    expect(find.textContaining('hidden lines'), findsNWidgets(2));
    await tester.tap(find.textContaining('hidden lines').first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('hidden lines'), findsNothing);

    // Monaco's `renderSideBySide: false` is a single inline column.
    await tester.tap(find.text('Side by side'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(_panes(), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('diff-gutter-unified')),
      findsOneWidget,
    );

    await tester.tap(find.text('Side by side'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(_panes(), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  // 默认 800×600 窗口（macOS xib 的 contentRect）下编辑区约 750px，小于
  // `diffEditor.renderSideBySideInlineBreakpoint` 的默认 900。示例关掉了
  // `useInlineViewWhenSpaceIsLimited`，所以 “Side by side” 开关在窄窗口下也
  // 决定布局；否则宽度回退会把布局钉在 inline，看起来像“点了没反应”。
  testWidgets('the Side by side toggle wins at the default 800x600 window', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 600));
    addTearDown(() async => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const SemiApp(home: DiffEditorPage()));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    // The demo page is the app's `home`, so the 240px navigation is not part of
    // this tree: the editor is ~750px, still below the 900 breakpoint.
    expect(_panes(), findsNWidgets(2));

    await tester.tap(find.text('Side by side'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(_panes(), findsOneWidget);

    await tester.tap(find.text('Side by side'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(_panes(), findsNWidgets(2));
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
