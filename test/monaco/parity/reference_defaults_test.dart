import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';

import 'reference.dart';

void main() {
  group('upstream reference snapshots', () {
    test(
      'aligned MonacoEditorOptions defaults match Monaco 0.57 standalone',
      () {
        final Map<String, Object?> upstream = loadReference('defaults.json');
        final MonacoEditorOptions local = MonacoEditorOptions.defaults;

        // `editor.api.js:14` overrides the VS Code desktop autoIndent default
        // (`full`, 4) with `advanced` (3) for the Monaco standalone API this
        // port follows; the captured snapshot and the local enum both say 3.
        expect(
          local.autoIndent.index,
          referenceValue(upstream, 'autoIndent'),
        );
        // autoClosingBrackets is tracked separately (G-3.9) and is not
        // asserted here yet.
        expect(local.readOnly, referenceValue(upstream, 'readOnly'));
        expect(local.lineHeight, referenceValue(upstream, 'lineHeight'));
        expect(local.letterSpacing, referenceValue(upstream, 'letterSpacing'));
        expect(local.wordWrap.name, referenceValue(upstream, 'wordWrap'));
        expect(
          local.wordWrapColumn,
          referenceValue(upstream, 'wordWrapColumn'),
        );
        expect(
          local.scrollBeyondLastLine,
          referenceValue(upstream, 'scrollBeyondLastLine'),
        );
        expect(
          local.showIndentGuides,
          referenceValue(upstream, 'bracketPairGuides.indentation'),
        );
        expect(local.glyphMargin, referenceValue(upstream, 'glyphMargin'));
        expect(
          local.mouseWheelZoom,
          referenceValue(upstream, 'mouseWheelZoom'),
        );
        expect(local.minimap, referenceValue(upstream, 'minimap.enabled'));
        expect(
          local.bracketPairColorization,
          referenceValue(upstream, 'bracketPairColorization.enabled'),
        );
        expect(
          local.stickyScroll,
          referenceValue(upstream, 'stickyScroll.enabled'),
        );
        expect(
          local.renderWhitespace.name,
          referenceValue(upstream, 'renderWhitespace'),
        );

        final bool mac = defaultTargetPlatform == TargetPlatform.macOS;
        expect(local.fontSize, mac ? 12 : 14);
        expect(local.fontFamily, switch (defaultTargetPlatform) {
          TargetPlatform.macOS => "Menlo, Monaco, 'Courier New', monospace",
          TargetPlatform.windows => "Consolas, 'Courier New', monospace",
          _ => "'Droid Sans Mono', monospace",
        });

        final Map<String, Object?> model = loadReference('model-defaults.json');
        expect(local.tabSize, referenceValue(model, 'tabSize'));
        expect(local.insertSpaces, referenceValue(model, 'insertSpaces'));
      },
    );

    test('reference manifest pins the same upstream versions as the plan', () {
      final Map<String, Object?> manifest = loadReference('manifest.json');
      expect(manifest['monacoVersion'], '0.57.0');
      expect(manifest['vscodeCommit'], 'bfbf12b35b9');
      expect(manifest['platform'], 'mac');
    });
  });
}
