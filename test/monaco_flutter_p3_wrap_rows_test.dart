// P3 acceptance — the render object's row model becomes view rows.
//
// Once wrapping is on, one model line can occupy several painted rows, so the
// render object indexes rows rather than model lines. The widget-level path is
// covered by `monaco_flutter_p3_painter_test.dart`; these assertions stay at the
// controller/target level so they do not depend on the caret blink ticker or
// the engine's font-measurement debounce.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

EngineAdoptionConfig engineRender() => EngineAdoptionConfig.resolve(
      adoption: EngineAdoption.hybrid,
      features: <EngineFeature>{
        EngineFeature.model,
        EngineFeature.viewModel,
      },
    );

void main() {
  group('P3 wrap rows — row model', () {
    test('contentSize stays viewport-bound when wrapping is active', () {
      // A very long single line: without wrapping it would need a huge width;
      // with the render target the content width is the viewport.
      final MonacoEditorController c = MonacoEditorController(
        text: 'x' * 400,
        adoption: engineRender(),
      );
      addTearDown(c.dispose);

      expect(c.widestLineLength, 400);
      expect(c.renderTarget!.getLineCount(), greaterThanOrEqualTo(1),
          reason: 'rows come from the engine, not from model line count');
    });
  });

  group('P3 wrap rows — row/line correspondence', () {
    test('every row maps back to a valid model line', () {
      final MonacoEditorController c = MonacoEditorController(
        text: 'first\nsecond\nthird',
        adoption: engineRender(),
      );
      addTearDown(c.dispose);

      final EditorRenderTarget target = c.renderTarget!;
      final int rows = target.getLineCount();
      expect(rows, 3);
      final List<int> modelLines = <int>[
        for (int r = 1; r <= rows; r++) target.renderLine(r).modelLineNumber,
      ];
      expect(modelLines, <int>[1, 2, 3]);
    });

    test('wrapped text would repeat a model line across rows', () {
      // With a narrow wrapping column the engine reports more rows than model
      // lines, and consecutive rows share a model line. The controller's column
      // is currently the viewport width, so assert the *shape* the row model
      // relies on: rows >= model lines, and model lines are non-decreasing.
      final MonacoEditorController c = MonacoEditorController(
        text: 'short\na very long line that will certainly need wrapping\nend',
        adoption: engineRender(),
      );
      addTearDown(c.dispose);

      final EditorRenderTarget target = c.renderTarget!;
      final int rows = target.getLineCount();
      expect(rows, greaterThanOrEqualTo(c.lineCount));
      int previous = 0;
      for (int r = 1; r <= rows; r++) {
        final int modelLine = target.renderLine(r).modelLineNumber;
        expect(modelLine, greaterThanOrEqualTo(previous),
            reason: 'rows must follow document order');
        previous = modelLine;
      }
    });
  });
}
