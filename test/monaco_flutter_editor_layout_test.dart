import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';
import 'package:semi_design_flutter/monaco_flutter/src/render/editor_layout.dart';

void main() {
  test('gutter uses Monaco glyph + numbers + folding decorations', () {
    final info = MonacoEditorLayout.compute(
      options: const MonacoEditorOptions(
        showLineNumbers: true,
        lineNumbersMinChars: 3,
        lineDecorationsWidth: 10,
        glyphMargin: false,
      ),
      viewportWidth: 800,
      viewportHeight: 400,
      lineHeight: 20,
      typicalHalfwidthCharacterWidth: 8,
      maxDigitWidth: 8,
      lineCount: 120,
      lineNumbersDigitCount: 3,
    );
    expect(info.glyphMarginWidth, 0);
    expect(info.lineNumbersWidth, 24);
    expect(info.decorationsWidth, 26); // 10 + 16 folding controls
    expect(info.contentLeft, 50);
    expect(info.minimap.minimapWidth, 0);
  });

  test('glyph margin and wider line numbers shift the content origin', () {
    final info = MonacoEditorLayout.compute(
      options: const MonacoEditorOptions(
        showLineNumbers: true,
        lineNumbersMinChars: 3,
        lineDecorationsWidth: 10,
        glyphMargin: true,
      ),
      viewportWidth: 800,
      viewportHeight: 400,
      lineHeight: 20,
      typicalHalfwidthCharacterWidth: 8,
      maxDigitWidth: 8,
      lineCount: 10000,
      lineNumbersDigitCount: 5,
    );
    expect(info.glyphMarginWidth, 20);
    expect(info.lineNumbersWidth, 40); // max(5, 3) * 8
    expect(info.contentLeft, 86);
  });

  test('minimap width comes from the layout computation and is capped', () {
    final info = MonacoEditorLayout.compute(
      options: const MonacoEditorOptions(
        showLineNumbers: true,
        showMinimap: true,
        minimapWidth: 64,
        lineNumbersMinChars: 3,
        lineDecorationsWidth: 10,
      ),
      viewportWidth: 800,
      viewportHeight: 400,
      lineHeight: 20,
      typicalHalfwidthCharacterWidth: 8,
      maxDigitWidth: 8,
      lineCount: 100,
      lineNumbersDigitCount: 3,
    );
    expect(info.minimap.minimapWidth, 64);
    expect(info.contentLeft, 50); // right-side minimap does not shift content
  });
}
