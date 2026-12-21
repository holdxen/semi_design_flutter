// Width-based layout: upstream `diffEditor.renderSideBySideInlineBreakpoint`
// (default 900) and `diffEditor.useInlineViewWhenSpaceIsLimited` (default
// `true`).
//
// `DiffEditorOptions.couldShowInlineViewBecauseOfSize` switches a side-by-side
// diff to the inline/unified view when its width is `<=` the breakpoint and the
// space-limited option is on. The effective layout is read from the render
// constraints, so resizing across the breakpoint flips the panes without
// dropping the computed diff or collapse state.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart';

Widget _host(Widget child, {double width = 800, double height = 400}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    );

/// Both layouts render real inner editors (`DiffEditorPane`): two side by side,
/// or one single-column modified editor in the inline/unified layout.
Finder _sideBySidePanes() => find.byType(DiffEditorPane);
Finder _inlinePanes() => find.byType(DiffEditorPane);

const SemiDiffEditor _editor = SemiDiffEditor(
  originalText: 'a\nc',
  modifiedText: 'a\nb\nc',
);

void main() {
  setUp(() {
    clearFontMeasurementCache();
    // Wide enough for the 1000px hosts below (the default surface is 800x600).
    final TestFlutterView view = TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .views
        .first;
    view.physicalSize = const Size(1200, 800);
    view.devicePixelRatio = 1.0;
  });
  tearDown(() {
    final TestFlutterView view = TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .views
        .first;
    view.resetPhysicalSize();
    view.resetDevicePixelRatio();
    clearFontMeasurementCache();
  });

  testWidgets(
    'default breakpoint 900 uses inline at <= 900 and side by side above',
    (WidgetTester tester) async {
      // 900 is inclusive: `width <= renderSideBySideInlineBreakpoint` -> inline.
      await tester.pumpWidget(_host(_editor, width: 900));
      await tester.pump();
      expect(_inlinePanes(), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('diff-gutter-unified')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<MonacoEditorView>(find.byType(MonacoEditorView))
            .document
            .getLineCount(),
        3,
      );

      // 901 is above the breakpoint -> side by side (two aligned panes).
      await tester.pumpWidget(_host(_editor, width: 901));
      await tester.pump();
      expect(_sideBySidePanes(), findsNWidgets(2));
      expect(
        find.byKey(const ValueKey<String>('diff-gutter-unified')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('renderSideBySideInlineBreakpoint can be overridden', (
    WidgetTester tester,
  ) async {
    const SemiDiffEditor editor = SemiDiffEditor(
      originalText: 'a\nc',
      modifiedText: 'a\nb\nc',
      renderSideBySideInlineBreakpoint: 500,
    );

    // 600 > 500 -> side by side even though it is below the default 900.
    await tester.pumpWidget(_host(editor, width: 600));
    await tester.pump();
    expect(_sideBySidePanes(), findsNWidgets(2));

    // 500 <= 500 -> inline.
    await tester.pumpWidget(_host(editor, width: 500));
    await tester.pump();
    expect(_inlinePanes(), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('diff-gutter-unified')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('useInlineViewWhenSpaceIsLimited: false forces side by side', (
    WidgetTester tester,
  ) async {
    const SemiDiffEditor editor = SemiDiffEditor(
      originalText: 'a\nc',
      modifiedText: 'a\nb\nc',
      useInlineViewWhenSpaceIsLimited: false,
    );
    // Narrow (below the default 900 breakpoint) but the option is off.
    await tester.pumpWidget(_host(editor, width: 500));
    await tester.pump();
    expect(_sideBySidePanes(), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('renderSideBySide: false stays inline at any width', (
    WidgetTester tester,
  ) async {
    const SemiDiffEditor editor = SemiDiffEditor(
      originalText: 'a\nc',
      modifiedText: 'a\nb\nc',
      renderSideBySide: false,
    );
    await tester.pumpWidget(_host(editor, width: 1000));
    await tester.pump();
    expect(_inlinePanes(), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('diff-gutter-unified')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'resizing across the breakpoint flips between inline and side by side',
    (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      final SemiDiffEditor editor = SemiDiffEditor(
        originalText: <String>[
          'a',
          for (int i = 1; i <= 20; i++) 'same$i',
          'z',
        ].join('\n'),
        modifiedText: <String>[
          'a2',
          for (int i = 1; i <= 20; i++) 'same$i',
          'z2',
        ].join('\n'),
        hideUnchangedRegions: true,
        revealLineCount: 4,
        scrollState: scroll,
      );

      // Wide: two panes, one band per pane.
      await tester.pumpWidget(_host(editor, width: 1000));
      await tester.pump();
      expect(_sideBySidePanes(), findsNWidgets(2));
      expect(find.text('14 hidden lines'), findsNWidgets(2));
      await tester.tap(
        find.byKey(const ValueKey<String>('diff-reveal-above-modified-1')),
      );
      await tester.pump();
      expect(find.text('10 hidden lines'), findsNWidgets(2));

      // Narrow: the same diff flips to the inline layout; the unified band
      // replaces the two side-by-side bands.
      await tester.pumpWidget(_host(editor, width: 700));
      await tester.pump();
      expect(_inlinePanes(), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('diff-gutter-unified')),
        findsOneWidget,
      );
      expect(find.text('10 hidden lines'), findsOneWidget);

      // Wide again: back to two panes and two bands.
      await tester.pumpWidget(_host(editor, width: 1000));
      await tester.pump();
      expect(_sideBySidePanes(), findsNWidgets(2));
      expect(find.text('10 hidden lines'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the inline view keeps the unified rows and reveal behaviour', (
    WidgetTester tester,
  ) async {
    // Default width 800 <= 900 -> inline without setting renderSideBySide.
    await tester.pumpWidget(
      _host(
        SemiDiffEditor(originalText: 'a\nc', modifiedText: 'a\nb\nc'),
        width: 800,
      ),
    );
    await tester.pump();
    expect(_inlinePanes(), findsOneWidget);
    final MonacoEditorView view = tester.widget<MonacoEditorView>(
      find.byType(MonacoEditorView),
    );
    expect(view.document.getLineCount(), 3);
    expect(view.document.getLineContent(2), 'b');
    expect(tester.takeException(), isNull);
  });
}
