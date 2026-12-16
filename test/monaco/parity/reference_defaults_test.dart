import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';

import 'reference.dart';

void main() {
  group('upstream reference snapshots', () {
    test('aligned MonacoEditorOptions defaults match Monaco 0.57 standalone', () {
      final Map<String, Object?> upstream = loadReference('defaults.json');
      final MonacoEditorOptions local = MonacoEditorOptions.defaults;

      // These defaults are already aligned and must stay aligned. Defaults that
      // are still tracked as open gaps (fontSize/fontFamily/minimap/bracket
      // colourisation/renderWhitespace/stickyScroll/autoIndent/
      // autoClosingBrackets) are intentionally not asserted here yet; see
      // docs/monaco_parity/gaps.md (G-7.1, G-1.x, G-3.9).
      expect(local.readOnly, referenceValue(upstream, 'readOnly'));
      expect(local.lineHeight, referenceValue(upstream, 'lineHeight'));
      expect(local.letterSpacing, referenceValue(upstream, 'letterSpacing'));
      expect(local.wordWrap.name, referenceValue(upstream, 'wordWrap'));
      expect(local.wordWrapColumn, referenceValue(upstream, 'wordWrapColumn'));
      expect(
        local.scrollBeyondLastLine,
        referenceValue(upstream, 'scrollBeyondLastLine'),
      );
      expect(
        local.showIndentGuides,
        referenceValue(upstream, 'bracketPairGuides.indentation'),
      );
      expect(local.glyphMargin, referenceValue(upstream, 'glyphMargin'));
      expect(local.mouseWheelZoom, referenceValue(upstream, 'mouseWheelZoom'));

      final Map<String, Object?> model =
          loadReference('model-defaults.json');
      expect(local.tabSize, referenceValue(model, 'tabSize'));
      expect(local.insertSpaces, referenceValue(model, 'insertSpaces'));
    });

    test('reference manifest pins the same upstream versions as the plan', () {
      final Map<String, Object?> manifest = loadReference('manifest.json');
      expect(manifest['monacoVersion'], '0.57.0');
      expect(manifest['vscodeCommit'], 'bfbf12b35b9');
      expect(manifest['platform'], 'mac');
    });
  });
}
