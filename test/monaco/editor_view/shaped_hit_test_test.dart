import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_inlay_hint.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 24,
  lineHeight: 32,
  charWidth: 32,
  letterSpacing: 0,
);

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: 400, height: 120, child: child),
  ),
);

Widget _view(
  Document document, {
  required ValueChanged<Position> onCaretMoved,
  ViewModel? viewModel,
  List<EditorInlayHint> inlayHints = const <EditorInlayHint>[],
  TextStyle style = const TextStyle(fontSize: 24, fontFamily: 'Roboto'),
}) => _host(
  MonacoEditorView(
    document: document,
    metrics: _metrics,
    textStyle: style,
    colors: EditorLayerPalettes.light,
    selection: Range(1, 6, 1, 6),
    onCaretMoved: onCaretMoved,
    viewModel: viewModel,
    inlayHints: inlayHints,
  ),
);

void main() {
  testWidgets('proportional glyph tap uses shaped half-glyph hit testing', (
    WidgetTester tester,
  ) async {
    final Document document = Document.create('iiiiWW');
    addTearDown(document.dispose);
    final List<Position> reports = <Position>[];
    await tester.pumpWidget(_view(document, onCaretMoved: reports.add));

    final RenderEditorLine row = tester.renderObject<RenderEditorLine>(
      find.byType(EditorLineWidget).first,
    );
    final double firstGlyphAdvance = row.localOffsetOfColumn(2);
    expect(firstGlyphAdvance, lessThan(_metrics.charWidth));
    final double tapX = firstGlyphAdvance * 0.75;
    expect(row.columnAtLocalOffset(tapX), 2);

    final Offset origin = tester.getTopLeft(
      find.byType(EditorLineWidget).first,
    );
    await tester.tapAt(origin + Offset(tapX, _metrics.lineHeight / 2));

    expect(reports.last, const Position(1, 2));
  });

  testWidgets('CJK and emoji taps resolve to shaped caret boundaries', (
    WidgetTester tester,
  ) async {
    final Document document = Document.create('界🙂x');
    addTearDown(document.dispose);
    final List<Position> reports = <Position>[];
    await tester.pumpWidget(_view(document, onCaretMoved: reports.add));

    final RenderEditorLine row = tester.renderObject<RenderEditorLine>(
      find.byType(EditorLineWidget).first,
    );
    final double afterCjk = row.localOffsetOfColumn(2);
    final double afterEmoji = row.localOffsetOfColumn(4);
    expect(afterCjk, greaterThan(0));
    expect(afterEmoji, greaterThan(afterCjk));

    final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
    await tester.tapAt(
      origin + Offset(afterCjk * 0.75, _metrics.lineHeight / 2),
    );
    expect(reports.last, const Position(1, 2));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tapAt(
      origin + Offset(afterCjk + (afterEmoji - afterCjk) * 0.8, 16),
    );
    expect(reports.last, const Position(1, 4));
  });

  testWidgets('hit testing crosses expanded tabs in model coordinates', (
    WidgetTester tester,
  ) async {
    final Document document = Document.create('\txyz');
    addTearDown(document.dispose);
    final List<Position> reports = <Position>[];
    await tester.pumpWidget(_view(document, onCaretMoved: reports.add));

    final Finder line = find.byType(EditorLineWidget).first;
    final RenderEditorLine row = tester.renderObject<RenderEditorLine>(line);
    final int afterX =
        tester.widget<EditorLineWidget>(line).line.text.indexOf('x') + 2;
    expect(afterX, greaterThan(4));
    await tester.tapAt(
      tester.getTopLeft(find.byType(MonacoEditorView)) +
          Offset(row.localOffsetOfColumn(afterX), 16),
    );
    expect(reports.last, const Position(1, 3));
  });

  testWidgets('shaped offsets preserve view-to-model and inlay mappings', (
    WidgetTester tester,
  ) async {
    final Document document = Document.create('abcdef');
    final TextModel model = TextModel.wrap(document);
    final ViewModel viewModel = ViewModel(model)..setWrapColumn(3);
    addTearDown(() {
      viewModel.dispose();
      model.dispose();
      document.dispose();
    });
    final List<Position> reports = <Position>[];
    await tester.pumpWidget(
      _view(
        document,
        viewModel: viewModel,
        onCaretMoved: reports.add,
        style: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
      ),
    );
    expect(viewModel.viewLineCount, 2);
    final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
    await tester.tapAt(origin + const Offset(1, 48));
    expect(reports.last, const Position(1, 4));

    final Document hintedDocument = Document.create('abc');
    addTearDown(hintedDocument.dispose);
    final List<Position> hintedReports = <Position>[];
    await tester.pumpWidget(
      _view(
        hintedDocument,
        onCaretMoved: hintedReports.add,
        inlayHints: const <EditorInlayHint>[
          EditorInlayHint(line: 1, column: 2, label: 'hint'),
        ],
      ),
    );
    final RenderEditorLine hintedRow = tester.renderObject<RenderEditorLine>(
      find.byType(EditorLineWidget).first,
    );
    final double insideHint = hintedRow.localOffsetOfColumn(4);
    final Offset hintedOrigin = tester.getTopLeft(
      find.byType(EditorLineWidget).first,
    );
    await tester.tapAt(
      hintedOrigin + Offset(insideHint, _metrics.lineHeight / 2),
    );
    expect(hintedReports.last, const Position(1, 2));
  });
}
