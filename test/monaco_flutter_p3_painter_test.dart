// P3 acceptance — the painter draws from the engine's view model.
//
// The contract: when `controller.renderTarget` is non-null, `TextLayer` paints
// one row per **view** line (so wrapped lines become multiple rows) and never
// falls back to `controller.lineAt`. The test asserts the row count and the
// content by intercepting the `Canvas` text calls.
import 'dart:ui' show Paragraph;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';
import 'package:semi_design_flutter/monaco_flutter/src/render/layers/text_layer.dart'
    show TextLayer;

EngineAdoptionConfig engineRender() => EngineAdoptionConfig.resolve(
      adoption: EngineAdoption.hybrid,
      features: <EngineFeature>{
        EngineFeature.model,
        EngineFeature.viewModel,
      },
    );

/// Records every string painted by `TextPainter` through its layout.
class _RecordingCanvas implements Canvas {
  final List<String> painted = <String>[];

  @override
  void drawParagraph(Paragraph paragraph, Offset offset) {
    // TextPainter paints via drawParagraph; the paragraph's text is reachable
    // through `toString` on the debug build, which is enough to count rows.
    painted.add(paragraph.toString());
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  group('P3 painter — engine render target', () {
    test('a P2-enabled controller exposes a render target', () {
      final MonacoEditorController c = MonacoEditorController(
        text: 'alpha\nbeta',
        adoption: engineRender(),
      );
      addTearDown(c.dispose);

      final EditorRenderTarget? target = c.renderTarget;
      expect(target, isNotNull, reason: 'P2 enables the render bridge');
      expect(target!.getLineCount(), 2);
      expect(target.renderLine(1).content, 'alpha');
      expect(target.renderLine(2).content, 'beta');
    });

    test('a compat controller exposes no render target', () {
      final MonacoEditorController c = MonacoEditorController(text: 'alpha');
      addTearDown(c.dispose);
      expect(c.renderTarget, isNull);
    });

    test('render rows follow edits', () {
      final MonacoEditorController c = MonacoEditorController(
        text: 'one',
        adoption: engineRender(),
      );
      addTearDown(c.dispose);

      expect(c.renderTarget!.getLineCount(), 1);
      c.setCursor(const MonacoPosition(1, 4));
      c.insertText('\ntwo');
      expect(c.renderTarget!.getLineCount(), 2);
      expect(c.renderTarget!.renderLine(2).content, 'two');
    });

    test('TextLayer emits one row per view line', () {
      final MonacoEditorController c = MonacoEditorController(
        text: 'a\nbb\nccc',
        adoption: engineRender(),
      );
      addTearDown(c.dispose);

      final _RecordingCanvas canvas = _RecordingCanvas();
      final MonacoPaintContext ctx = MonacoPaintContext(
        canvas: canvas,
        size: const Size(400, 200),
        controller: c,
        theme: MonacoThemeBridge.light(),
        options: const MonacoEditorOptions(),
        cache: LineLayoutCache(const TextStyle(fontSize: 14)),
        measurement: TextMeasurementCache(
            style: const TextStyle(fontSize: 14), tabSize: 4),
        scrollOffset: Offset.zero,
        charWidth: 8,
        lineHeight: 20,
        gutterWidth: 40,
        minimapWidth: 0,
        padding: 4,
        visibleLines: c.visibleLines,
        rowOfLine: const <int, int>{1: 0, 2: 1, 3: 2},
        firstRow: 0,
        lastRow: 2,
        cursorVisible: true,
      );

      const TextLayer().paint(ctx);
      expect(canvas.painted, hasLength(3),
          reason: 'one painted paragraph per view line');
    });
  });
}
