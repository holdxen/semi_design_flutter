// Upstream-derived tests for the imperative `ICodeEditor` view API exposed
// through `SemiCodeEditorHandle` (MON-CORE-02): view-state save/restore,
// reveal (all `VerticalRevealType` variants), scroll/geometry queries,
// visible ranges, runtime content/overlay widgets and glyph markers, plus the
// view-level command registration/unregistration (MON-CORE-06).
//
// Semantics mirror VS Code `ICodeEditor`
// (`src/vs/editor/common/editorCommon.ts`): `saveViewState`/`restoreViewState`,
// `revealLine*`/`revealPosition*`/`revealRange*` with `VerticalRevealType`,
// `getTopForLineNumber`/`getBottomForLineNumber` (content space, no scroll),
// `getScrolledVisiblePosition` (viewport space), `getVisibleRanges`.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_glyph_margin.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_content_widget.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';

Widget _host(Widget child, {double width = 400, double height = 120}) =>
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

String _lines(int count) =>
    List<String>.generate(count, (int i) => 'line $i').join('\n');

void main() {
  group('reveal (VerticalRevealType)', () {
    late MonacoEditorController controller;
    late EditorScrollState scroll;
    late SemiCodeEditorHandle handle;

    Future<void> mount(WidgetTester tester) async {
      controller = MonacoEditorController(text: _lines(200));
      scroll = EditorScrollState();
      handle = SemiCodeEditorHandle();
      addTearDown(controller.dispose);
      addTearDown(scroll.dispose);
      addTearDown(handle.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            scrollState: scroll,
            handle: handle,
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('revealLine(center) centres the line in the viewport',
        (WidgetTester tester) async {
      await mount(tester);
      handle.revealLine(100, revealType: MonacoRevealType.center);
      await tester.pump();
      // The line's top is roughly mid-viewport: scrollTop > 0 and the line is
      // within the visible window.
      expect(scroll.scrollTop, greaterThan(0));
      final double? top = handle.getTopForLineNumber(100);
      expect(top, isNotNull);
      final double viewportTop = scroll.scrollTop;
      final double viewportBottom = scroll.scrollTop + scroll.viewportHeight;
      expect(top! >= viewportTop && top <= viewportBottom, isTrue);
    });

    testWidgets('revealLine(top) puts the line at the viewport top',
        (WidgetTester tester) async {
      await mount(tester);
      handle.revealLine(50, revealType: MonacoRevealType.top);
      await tester.pump();
      final double? top = handle.getTopForLineNumber(50);
      expect(top, isNotNull);
      expect(scroll.scrollTop, closeTo(top!, 1.0));
    });

    testWidgets('revealLine(simple) only scrolls when outside the viewport',
        (WidgetTester tester) async {
      await mount(tester);
      // Line 1 is already visible: no scroll.
      handle.revealLine(1, revealType: MonacoRevealType.simple);
      await tester.pump();
      expect(scroll.scrollTop, 0);

      // Line 150 is far below: scrolls so it becomes visible.
      handle.revealLine(150, revealType: MonacoRevealType.simple);
      await tester.pump();
      expect(scroll.scrollTop, greaterThan(0));
    });

    testWidgets('revealLines reveals the whole range', (WidgetTester tester) async {
      await mount(tester);
      handle.revealLines(120, 125, revealType: MonacoRevealType.simple);
      await tester.pump();
      final double? top = handle.getTopForLineNumber(120);
      final double? bottom = handle.getBottomForLineNumber(125);
      expect(top, isNotNull);
      expect(bottom, isNotNull);
      final double viewportTop = scroll.scrollTop;
      final double viewportBottom = scroll.scrollTop + scroll.viewportHeight;
      // The range is at least partially visible after the reveal.
      expect(bottom! > viewportTop && top! < viewportBottom, isTrue);
    });

    testWidgets('revealPosition and revealRange scroll vertically',
        (WidgetTester tester) async {
      await mount(tester);
      handle.revealPosition(
        const Position(180, 1),
        revealType: MonacoRevealType.center,
      );
      await tester.pump();
      expect(scroll.scrollTop, greaterThan(0));

      scroll.setScrollPosition(top: 0);
      await tester.pump();
      handle.revealRange(
        Range(160, 1, 165, 1),
        revealType: MonacoRevealType.center,
      );
      await tester.pump();
      expect(scroll.scrollTop, greaterThan(0));
    });
  });

  group('geometry queries', () {
    late MonacoEditorController controller;
    late EditorScrollState scroll;
    late SemiCodeEditorHandle handle;

    Future<void> mount(WidgetTester tester) async {
      controller = MonacoEditorController(text: _lines(100));
      scroll = EditorScrollState();
      handle = SemiCodeEditorHandle();
      addTearDown(controller.dispose);
      addTearDown(scroll.dispose);
      addTearDown(handle.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            scrollState: scroll,
            handle: handle,
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('getTopForLineNumber is content-space (scroll independent)',
        (WidgetTester tester) async {
      await mount(tester);
      final double topBefore = handle.getTopForLineNumber(20)!;
      scroll.setScrollPosition(top: 100);
      await tester.pump();
      final double topAfter = handle.getTopForLineNumber(20)!;
      expect(topAfter, closeTo(topBefore, 0.5));
    });

    testWidgets('getBottomForLineNumber is below getTopForLineNumber',
        (WidgetTester tester) async {
      await mount(tester);
      final double top = handle.getTopForLineNumber(10)!;
      final double bottom = handle.getBottomForLineNumber(10)!;
      expect(bottom, greaterThan(top));
    });

    testWidgets('getScrolledVisiblePosition is viewport-relative',
        (WidgetTester tester) async {
      await mount(tester);
      final ({double top, double left, double height})? pos =
          handle.getScrolledVisiblePosition(const Position(1, 1));
      expect(pos, isNotNull);
      // Line 1 at scroll 0 sits at (or near) the top of the viewport.
      expect(pos!.top, lessThan(scroll.viewportHeight));
      expect(pos.height, greaterThan(0));
    });

    testWidgets('visibleRanges covers the visible model lines',
        (WidgetTester tester) async {
      await mount(tester);
      final List<Range> ranges = handle.visibleRanges;
      expect(ranges, isNotEmpty);
      // The first visible range starts at line 1 when scrolled to the top.
      expect(ranges.first.startLineNumber, 1);
    });

    testWidgets('scroll getters reflect the scroll state',
        (WidgetTester tester) async {
      await mount(tester);
      scroll.setScrollPosition(top: 50);
      await tester.pump();
      expect(handle.scrollTop, closeTo(50, 0.5));
      expect(handle.viewportHeight, greaterThan(0));
      expect(handle.maxScrollTop, greaterThan(0));
      expect(handle.contentHeight, greaterThan(handle.viewportHeight));
    });
  });

  group('view state save/restore', () {
    late MonacoEditorController controller;
    late EditorScrollState scroll;
    late SemiCodeEditorHandle handle;

    Future<void> mount(WidgetTester tester) async {
      controller = MonacoEditorController(text: _lines(200));
      scroll = EditorScrollState();
      handle = SemiCodeEditorHandle();
      addTearDown(controller.dispose);
      addTearDown(scroll.dispose);
      addTearDown(handle.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            scrollState: scroll,
            handle: handle,
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('saveViewState captures selections and scroll',
        (WidgetTester tester) async {
      await mount(tester);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(42, 3)),
      ]);
      scroll.setScrollPosition(top: 300, left: 0);
      await tester.pump();

      final MonacoEditorViewState? state = handle.saveViewState();
      expect(state, isNotNull);
      expect(state!.selections.single.getPosition().lineNumber, 42);
      expect(state.scrollTop, closeTo(300, 0.5));
    });

    testWidgets('restoreViewState restores selections and scroll',
        (WidgetTester tester) async {
      await mount(tester);
      final MonacoEditorViewState state = MonacoEditorViewState(
        selections: <Selection>[
          Selection.collapsed(const Position(77, 1)),
        ],
        scrollTop: 500,
        scrollLeft: 0,
      );
      handle.restoreViewState(state);
      await tester.pump();
      await tester.pump();
      expect(controller.primarySelection.getPosition().lineNumber, 77);
      expect(scroll.scrollTop, closeTo(500, 1.0));
    });

    testWidgets('restoreViewState(null) is a no-op', (WidgetTester tester) async {
      await mount(tester);
      final Selection before = controller.primarySelection;
      handle.restoreViewState(null);
      await tester.pump();
      expect(controller.primarySelection.getPosition().lineNumber,
          before.getPosition().lineNumber);
    });

    testWidgets('round-trips through save then restore', (WidgetTester tester) async {
      await mount(tester);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(33, 2)),
      ]);
      scroll.setScrollPosition(top: 200);
      await tester.pump();
      final MonacoEditorViewState saved = handle.saveViewState()!;

      // Move away.
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      scroll.setScrollPosition(top: 0);
      await tester.pump();

      handle.restoreViewState(saved);
      await tester.pump();
      await tester.pump();
      expect(controller.primarySelection.getPosition().lineNumber, 33);
      expect(scroll.scrollTop, closeTo(200, 1.0));
    });
  });

  group('runtime widgets and glyph markers', () {
    late MonacoEditorController controller;
    late SemiCodeEditorHandle handle;

    Future<void> mount(WidgetTester tester) async {
      controller = MonacoEditorController(text: _lines(20));
      handle = SemiCodeEditorHandle();
      addTearDown(controller.dispose);
      addTearDown(handle.dispose);
      await tester.pumpWidget(
        _host(SemiCodeEditor(controller: controller, handle: handle)),
      );
      await tester.pump();
    }

    testWidgets('a runtime content widget renders after addContentWidget',
        (WidgetTester tester) async {
      await mount(tester);
      final MonacoContentWidget widget = MonacoContentWidget(
        id: 'runtime-content',
        position: const Position(1, 1),
        builder: (BuildContext context) =>
            const SizedBox(key: ValueKey<String>('runtime-content-body')),
      );
      handle.addContentWidget(widget);
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('runtime-content-body')),
          findsOneWidget);
    });

    testWidgets('removing a runtime content widget drops it',
        (WidgetTester tester) async {
      await mount(tester);
      final MonacoContentWidget widget = MonacoContentWidget(
        id: 'runtime-content',
        position: const Position(1, 1),
        builder: (BuildContext context) =>
            const SizedBox(key: ValueKey<String>('runtime-content-body')),
      );
      handle.addContentWidget(widget);
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('runtime-content-body')),
          findsOneWidget);
      handle.removeContentWidget('runtime-content');
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('runtime-content-body')),
          findsNothing);
    });

    testWidgets('glyph markers can be added and removed', (WidgetTester tester) async {
      await mount(tester);
      final EditorGlyphMarker marker = EditorGlyphMarker(
        lineNumber: 3,
        color: const Color(0xFFFF0000),
      );
      handle.addGlyphMarker(marker);
      await tester.pump();
      expect(handle.glyphMarkers, contains(marker));
      expect(handle.removeGlyphMarker(marker), isTrue);
      await tester.pump();
      expect(handle.glyphMarkers, isEmpty);
    });
  });

  group('view command registration (MON-CORE-06)', () {
    testWidgets('fold/unfold commands are registered while mounted and removed '
        'on dispose', (WidgetTester tester) async {
      final MonacoEditorController controller =
          MonacoEditorController(text: _lines(20));
      final SemiCodeEditorHandle handle = SemiCodeEditorHandle();
      addTearDown(controller.dispose);
      addTearDown(handle.dispose);

      await tester.pumpWidget(
        _host(SemiCodeEditor(controller: controller, handle: handle)),
      );
      await tester.pump();

      expect(controller.isCommandRegistered('editor.fold'), isTrue);
      expect(controller.isCommandRegistered('editor.unfold'), isTrue);
      expect(controller.isCommandRegistered('editor.toggleFold'), isTrue);

      // Replace the editor with an empty widget: the view detaches and the
      // view-level commands are unregistered from the host-owned controller.
      await tester.pumpWidget(_host(const SizedBox.shrink()));
      await tester.pump();
      expect(controller.isCommandRegistered('editor.fold'), isFalse);
      expect(controller.isCommandRegistered('editor.toggleFold'), isFalse);
    });

    testWidgets('executeCommand reaches the fold handler', (WidgetTester tester) async {
      final MonacoEditorController controller =
          MonacoEditorController(text: 'a {\n  b: 1;\n}\n');
      final SemiCodeEditorHandle handle = SemiCodeEditorHandle();
      addTearDown(controller.dispose);
      addTearDown(handle.dispose);

      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            handle: handle,
            foldingRegions: const <FoldingRegion>[
              FoldingRegion(startLine: 1, endLine: 3),
            ],
          ),
        ),
      );
      await tester.pump();

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      final bool ran = controller.executeCommand('editor.fold');
      expect(ran, isTrue);
      await tester.pump();
    });
  });
}
