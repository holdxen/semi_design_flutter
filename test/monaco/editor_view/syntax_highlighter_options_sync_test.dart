// `SemiCodeEditor` -> caller-owned `SyntaxHighlighter` options auto-sync
// (MON-F-59).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//   * `workbench/services/textMate/browser/textMateTokenizationFeatureImpl.ts:
//       305-309`: the per-language tokenizer captures
//       `editor.maxTokenizationLineLength` via
//       `observableConfigValue('editor.maxTokenizationLineLength', languageId,
//       -1, configurationService)`;
//     `:530-538`: `observableConfigValue(key, languageId, ...)` reads
//       `getValue(key, { overrideIdentifier: languageId })`, i.e. a
//       `"[json]": { "editor.maxTokenizationLineLength": ... }` override wins
//       over the global editor option;
//     `:322-323`: the tokenization support is rebuilt per language with the
//       resolved limit.
//   * `standalone/common/monarch/monarchLexer.ts:430-437`: the standalone
//       tokenizer does the same capture + re-read on `onDidChangeConfiguration`.
//   * `workbench/services/textMate/browser/tokenizationSupport/
//       tokenizationSupportWithLineLimit.ts:40`: the limit is what makes a line
//       at/above the threshold fall back to `nullTokenizeEncoded`.
//
// The port's `SyntaxHighlighter` is caller-owned and has no configuration
// service, so `SemiCodeEditor` pushes the registry's resolved value
// (`maxTokenizationLineLengthFor(languageId)`) into it on mount, on registry
// changes (editor option / per-language override), on language changes, and
// when the highlighter prop is swapped.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart'
    show Monaco;
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart';

const int _defaultFg = 0xFF111111;
const int _stringFg = 0xFF22AA33;

/// Minimal grammar: a double-quoted string that spans lines.
const String _tinyGrammar = r'''
{
  "scopeName": "source.tiny",
  "patterns": [
    {"include": "#string"}
  ],
  "repository": {
    "string": {
      "name": "string.quoted.double.tiny",
      "begin": "\"",
      "end": "\""
    }
  }
}
''';

RawTheme _theme() => <String, Object?>{
  'settings': <Object?>[
    <String, Object?>{
      'settings': <String, Object?>{
        'foreground': '#111111',
        'background': '#ffffff',
      },
    },
    <String, Object?>{
      'scope': 'string',
      'settings': <String, Object?>{'foreground': '#22aa33'},
    },
  ],
};

/// A fresh highlighter with the upstream default limit (20000).
SyntaxHighlighter _highlighter() {
  final RawGrammar raw = parseRawGrammar(_tinyGrammar, 'tiny.json');
  final Theme theme = Theme.createFromRawTheme(_theme());
  final SyncRegistry registry = SyncRegistry(
    theme,
    const OnigurumaDartOnigLib(),
  );
  registry.addGrammar(raw);
  final Grammar grammar = registry.grammarForScopeName('source.tiny', 1)!;
  return SyntaxHighlighter(
    grammar: grammar,
    colorMap: registry.getColorMap(),
    defaultForeground: _defaultFg,
  );
}

List<(int, int, int)> _runs(List<SyntaxSpan> spans) =>
    spans.map((SyntaxSpan s) => (s.start, s.end, s.foreground)).toList();

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, height: 200, child: child),
    ),
  ),
);

/// `"` / `abcdefgh` (8 chars) / `abc`: with a limit of 8 the middle line is at
/// the threshold and line 3 resumes inside the string opened on line 1.
List<String> get _doc => <String>['"', 'abcdefgh', 'abc'];
String _lineText(int line) => _doc[line - 1];

void main() {
  testWidgets(
    'the editor option is pushed into the highlighter and re-applied on option changes',
    (WidgetTester tester) async {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoEditorController controller = MonacoEditorController(
        text: _doc.join('\n'),
        languageId: 'plaintext',
        options: MonacoEditorOptions(maxTokenizationLineLength: 8),
      );
      addTearDown(controller.dispose);
      final SyntaxHighlighter highlighter = _highlighter();
      expect(highlighter.maxTokenizationLineLength, 20000);

      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            monaco: monaco,
            highlighter: highlighter,
          ),
        ),
      );
      await tester.pump();

      // `editor.maxTokenizationLineLength` (the construction option) wins over
      // the highlighter's standalone default.
      expect(highlighter.maxTokenizationLineLength, 8);
      // Line 2 (8 chars, at the threshold) is skipped: nullTokenizeEncoded's
      // single default-foreground token.
      expect(
        _runs(highlighter.spansFor(2, _lineText, totalLines: 3)),
        <(int, int, int)>[(0, 8, _defaultFg)],
      );

      // Changing the editor option re-resolves the limit and drops the cached
      // spans (`SyntaxHighlighter.maxTokenizationLineLength` setter).
      controller.options = controller.options.copyWith(
        maxTokenizationLineLength: 100,
      );
      await tester.pump();
      expect(highlighter.maxTokenizationLineLength, 100);
      // 8 < 100 now: line 2 is tokenized inside the string opened on line 1.
      expect(
        _runs(highlighter.spansFor(2, _lineText, totalLines: 3)),
        <(int, int, int)>[(0, 8, _stringFg)],
      );

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'per-language overrides win over the global option and follow language changes',
    (WidgetTester tester) async {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoEditorController controller = MonacoEditorController(
        text: _doc.join('\n'),
        languageId: 'json',
        options: MonacoEditorOptions(maxTokenizationLineLength: 100),
      );
      addTearDown(controller.dispose);

      // `"[json]": { "editor.maxTokenizationLineLength": 5 }`: a language
      // override for the initial language.
      monaco.tokenizers.setMaxTokenizationLineLengthOverride('json', 5);
      final SyntaxHighlighter highlighter = _highlighter();

      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            monaco: monaco,
            highlighter: highlighter,
          ),
        ),
      );
      await tester.pump();
      expect(highlighter.maxTokenizationLineLength, 5);

      // Changing the override while mounted reaches the highlighter through
      // the registry listener, without any widget rebuild.
      monaco.tokenizers.setMaxTokenizationLineLengthOverride('json', 7);
      expect(highlighter.maxTokenizationLineLength, 7);

      // Changing the global option does not beat a per-language override.
      controller.options = controller.options.copyWith(
        maxTokenizationLineLength: 50,
      );
      await tester.pump();
      expect(highlighter.maxTokenizationLineLength, 7);

      // A language without an override inherits the global option.
      controller.languageId = 'typescript';
      await tester.pump();
      expect(highlighter.maxTokenizationLineLength, 50);

      // An override for the new language applies on the registry change.
      monaco.tokenizers.setMaxTokenizationLineLengthOverride('typescript', 3);
      expect(highlighter.maxTokenizationLineLength, 3);

      // Switching back re-resolves the json override.
      controller.languageId = 'json';
      await tester.pump();
      expect(highlighter.maxTokenizationLineLength, 7);

      // Removing the override falls back to the current global option.
      monaco.tokenizers.setMaxTokenizationLineLengthOverride('json', null);
      expect(highlighter.maxTokenizationLineLength, 50);
      // And with the override gone the global option applies directly.
      monaco.tokenizers.maxTokenizationLineLength = 42;
      expect(highlighter.maxTokenizationLineLength, 42);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a swapped highlighter adopts the editor limit and the listener detaches on dispose',
    (WidgetTester tester) async {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoEditorController controller = MonacoEditorController(
        text: _doc.join('\n'),
        languageId: 'plaintext',
        options: MonacoEditorOptions(maxTokenizationLineLength: 12),
      );
      addTearDown(controller.dispose);

      final SyntaxHighlighter first = _highlighter();
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            monaco: monaco,
            highlighter: first,
          ),
        ),
      );
      await tester.pump();
      expect(first.maxTokenizationLineLength, 12);

      // Replacing `widget.highlighter` follows the new instance (the old one
      // is no longer touched by later registry changes).
      final SyntaxHighlighter second = _highlighter();
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            monaco: monaco,
            highlighter: second,
          ),
        ),
      );
      await tester.pump();
      expect(second.maxTokenizationLineLength, 12);

      // Removing the highlighter is tolerated: option changes do not throw.
      await tester.pumpWidget(
        _host(SemiCodeEditor(controller: controller, monaco: monaco)),
      );
      await tester.pump();
      controller.options = controller.options.copyWith(
        maxTokenizationLineLength: 99,
      );
      await tester.pump();

      // The unmounted view detached its registry listener: later limit changes
      // no longer reach the old highlighter objects.
      await tester.pumpWidget(const SizedBox.shrink());
      expect(second.maxTokenizationLineLength, 12);
      monaco.tokenizers.maxTokenizationLineLength = 77;
      expect(second.maxTokenizationLineLength, 12);
      expect(first.maxTokenizationLineLength, 12);
    },
  );
}
