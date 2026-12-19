// `ViewLineRenderer` appends upstream's `Show more (<n> chars)` suffix to a
// line truncated by `editor.stopRenderingLineAfter` (`.mtkoverflow`). A
// *wrapped* model line occupies several view rows, and upstream truncates the
// model line once — the suffix belongs on the LAST row only. The read-only
// `MonacoEditorView` previously drew the suffix on every wrapped row. This
// pins the wrapped-row behaviour (and that the suffix is drawn at all in the
// read-only view).
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_viewport.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

Widget _view(
  MonacoEditorController controller, {
  ViewModel? viewModel,
}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        height: 300,
        child: MonacoEditorView(
          document: controller.model,
          controller: controller,
          metrics: _metrics,
          textStyle: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
          colors: EditorLayerPalettes.light,
          viewModel: viewModel,
          selection: Range(1, 1, 1, 1),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('a truncated wrapped line shows the suffix once, on the last row', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'aaaa bbbb cccc dddd eeee ffff gggg hhhh',
      options: MonacoEditorOptions(
        extraOptions: const <String, Object?>{'stopRenderingLineAfter': 10},
      ),
    );
    addTearDown(controller.dispose);
    final ViewModel viewModel = ViewModel(TextModel.wrap(controller.model))..setWrapColumn(20);
    await tester.pumpWidget(_view(controller, viewModel: viewModel));
    await tester.pump();
    await tester.pump();

    // The line is longer than the wrap column, so it occupies several rows.
    final List<EditorLineWidget> rows = tester
        .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
        .toList();
    expect(rows, hasLength(2));

    // `Show more (…)` appears exactly once — on the last row of the model line,
    // not once per wrapped row.
    final List<EditorLineWidget> suffixed = rows
        .where((EditorLineWidget row) => row.line.text.contains('Show more'))
        .toList();
    expect(suffixed, hasLength(1));
    expect(suffixed.single.line.text, contains('Show more ('));

    // The suffix carries the `.mtkoverflow` span colour (a non-empty span
    // covering the suffix, distinct from the plain text style).
    // The suffix carries the `.mtkoverflow` span colour: a span covering the
    // tail of the row, distinct from the plain text style.
    final SyntaxSpan suffixSpan = suffixed.single.line.spans.last;
    expect(suffixSpan.end, suffixed.single.line.text.length);
    expect(suffixSpan.start, greaterThan(0));
    expect(suffixSpan.foreground, isNonZero);
  });

  testWidgets('an untriggered line shows no suffix', (WidgetTester tester) async {
    final MonacoEditorController controller = MonacoEditorController(text: 'short');
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();
    expect(find.text('Show more'), findsNothing);
  });
}
