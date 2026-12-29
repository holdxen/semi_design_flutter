// Upstream-derived tests for `editor.lineNumbers` Custom (renderFn) in the
// diff sub-editors: `diffEditorEditors.ts:180-210` creates the original /
// modified editors from the base editor options, so `lineNumbers` — including
// the `(lineNumber) => string` form — is inherited by both panes;
// `lineNumbers.ts:109-112` calls the function for each visible model line.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart'
    show
        DiffEditorGutterPainter,
        DiffEditorPane,
        DiffInlineOriginalLineNumberStripPainter;
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_pane.dart'
    show DiffGutterPainter;
import 'package:semi_design_flutter/src/monaco/diff/editor/semi_diff_editor.dart';

Widget _host(Widget child, {double width = 1000, double height = 400}) =>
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

Future<({MonacoEditorController original, MonacoEditorController modified})>
_mount(
  WidgetTester tester, {
  required MonacoEditorOptions options,
  String originalText = 'a\nb\nc\nd\ne',
  String modifiedText = 'a\nb\nc\nX\ne',
  bool renderSideBySide = true,
}) async {
  final MonacoEditorController original = MonacoEditorController(
    text: originalText,
    options: options.copyWith(readOnly: true),
  );
  final MonacoEditorController modified = MonacoEditorController(
    text: modifiedText,
    options: options,
  );
  addTearDown(() {
    original.dispose();
    modified.dispose();
  });
  await tester.pumpWidget(
    _host(
      SemiDiffEditor(
        originalText: originalText,
        modifiedText: modifiedText,
        originalController: original,
        modifiedController: modified,
        readOnly: false,
        renderSideBySide: renderSideBySide,
        useInlineViewWhenSpaceIsLimited: false,
      ),
    ),
  );
  await tester.pump();
  return (original: original, modified: modified);
}

DiffEditorGutterPainter _gutter(WidgetTester tester, String side) {
  final CustomPaint paint = tester.widget<CustomPaint>(
    find.byKey(ValueKey<String>('diff-gutter-$side')),
  );
  return paint.painter! as DiffEditorGutterPainter;
}

void main() {
  testWidgets('side-by-side panes inherit the Custom render function', (
    WidgetTester tester,
  ) async {
    String custom(int n) => 'L$n';
    final ({MonacoEditorController original, MonacoEditorController modified})
    editors = await _mount(
      tester,
      options: MonacoEditorOptions(lineNumbers: custom),
    );
    expect(editors.modified.options.lineNumbers, MonacoLineNumbers.custom);
    expect(editors.original.options.lineNumbers, MonacoLineNumbers.custom);
    final DiffEditorGutterPainter modifiedGutter = _gutter(tester, 'original');
    expect(modifiedGutter.lineNumbersMode, MonacoLineNumbers.custom);
    expect(modifiedGutter.lineNumberRenderFn, isNotNull);
    expect(modifiedGutter.labelForModelLine(1), 'L1');
    expect(modifiedGutter.labelForModelLine(3), 'L3');
    final List<DiffEditorPane> panes = tester
        .widgetList<DiffEditorPane>(find.byType(DiffEditorPane))
        .toList();
    expect(panes, isNotEmpty);
  });

  testWidgets(
    'inline layout original strip uses the original render function',
    (WidgetTester tester) async {
      String custom(int n) => 'L$n';
      await _mount(
        tester,
        options: MonacoEditorOptions(lineNumbers: custom),
        renderSideBySide: false,
      );
      final CustomPaint paint = tester.widget<CustomPaint>(
        find.byKey(const ValueKey<String>('diff-inline-original-strip')),
      );
      final DiffInlineOriginalLineNumberStripPainter painter =
          paint.painter! as DiffInlineOriginalLineNumberStripPainter;
      expect(painter.lineNumbersMode, MonacoLineNumbers.custom);
      expect(painter.lineNumberRenderFn, isNotNull);
      // Row 1 is unchanged (original line 1), row 4 is inserted (no original).
      expect(painter.labelForModifiedLine(1), 'L1');
      expect(painter.labelForModifiedLine(4), '');
      expect(painter.labelForModifiedLine(3), 'L3');
    },
  );

  testWidgets(
    'unified fallback DiffPane carries the modified render function',
    (WidgetTester tester) async {
      String custom(int n) => 'L$n';
      final ({MonacoEditorController original, MonacoEditorController modified})
      editors = await _mount(
        tester,
        options: MonacoEditorOptions(lineNumbers: custom),
        renderSideBySide: false,
      );
      // `experimental.useTrueInlineView` selects the display-document fallback
      // (`DiffPane`), whose gutter reads the inner editor's options.
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: 'a\nb\nc\nd\ne',
            modifiedText: 'a\nb\nc\nX\ne',
            originalController: editors.original,
            modifiedController: editors.modified,
            readOnly: false,
            renderSideBySide: false,
            useTrueInlineView: true,
            useInlineViewWhenSpaceIsLimited: false,
          ),
        ),
      );
      await tester.pump();
      final CustomPaint paint = tester.widget<CustomPaint>(
        find.byKey(const ValueKey<String>('diff-gutter-unified')),
      );
      final DiffGutterPainter painter = paint.painter! as DiffGutterPainter;
      expect(painter.lineNumbersMode, MonacoLineNumbers.custom);
      expect(painter.lineNumberRenderFn, isNotNull);
      expect(painter.labelForLineNumber(1), 'L1');
    },
  );
}
