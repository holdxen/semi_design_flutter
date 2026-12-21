// Upstream-derived tests for the TextMate branch of `editor.maxTokenizationLineLength`
// (`SyntaxHighlighter`, MON-F-59).
//
// Upstream reference:
//   * `workbench/services/textMate/browser/tokenizationSupport/
//     tokenizationSupportWithLineLimit.ts:40`:
//       `if (line.length >= this._maxTokenizationLineLength.get()) return
//        nullTokenizeEncoded(this._encodedLanguageId, state);`
//   * `common/languages/nullTokenize.ts:25-38`: `nullTokenizeEncoded` returns a
//     single token at offset 0 with `DefaultForeground`/`DefaultBackground`
//     (`Other`, `FontStyle.None`) and the *incoming* state unchanged.
//   * `workbench/services/textMate/browser/textMateTokenizationFeatureImpl.ts:
//     305-331`: the observable limit is read from
//     `editor.maxTokenizationLineLength` (default 20000,
//     `common/config/editorConfigurationSchema.ts:94`).
//
// The port's TextMate state is `StateStackImpl`; the initial state is
// `StateStackImpl.nullState` (vscode-textmate's `INITIAL`), so a skipped first
// line stores that sentinel and the next line starts from the root rule.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/line_limit.dart';
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart';

const int _defaultFg = 0xFF111111;
const int _stringFg = 0xFF22AA33;

/// Minimal grammar: a double-quoted string. While inside it, every following
/// line stays `string`-scoped until the closing quote.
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

SyntaxHighlighter _highlighter({int maxTokenizationLineLength = 20000}) {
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
    maxTokenizationLineLength: maxTokenizationLineLength,
  );
}

List<(int, int, int)> _runs(List<SyntaxSpan> spans) =>
    spans.map((SyntaxSpan s) => (s.start, s.end, s.foreground)).toList();

void main() {
  test('default limit is the upstream configuration default 20000', () {
    expect(kDefaultMaxTokenizationLineLength, 20000);
    expect(_highlighter().maxTokenizationLineLength, 20000);
  });

  test('a line at or above the limit gets one default token and keeps its state', () {
    final SyntaxHighlighter highlighter = _highlighter(
      maxTokenizationLineLength: 8,
    );
    final List<String> doc = <String>['"', 'abcdefgh', 'abc'];
    String lineText(int line) => doc[line - 1];

    // Line 1 (length 1) tokenized: opens a string; the opening quote is string.
    expect(
      _runs(highlighter.spansFor(1, lineText, totalLines: 3)),
      <(int, int, int)>[(0, 1, _stringFg)],
    );

    // Line 2 (length 8 == limit): skipped. `nullTokenizeEncoded` gives one
    // default-foreground, no-font-style token over the whole line.
    final List<SyntaxSpan> skipped = highlighter.spansFor(
      2,
      lineText,
      totalLines: 3,
    );
    expect(_runs(skipped), <(int, int, int)>[(0, 8, _defaultFg)]);
    expect(skipped.single.fontStyle, 0);
    expect(skipped.single.background, isNull);

    // Line 3 is still inside the string opened on line 1: the skipped line
    // returned the incoming `StateStackImpl` unchanged. A reset state would
    // leave `abc` as plain text (`_defaultFg`).
    expect(
      _runs(highlighter.spansFor(3, lineText, totalLines: 3)),
      <(int, int, int)>[(0, 3, _stringFg)],
    );
  });

  test('the >= boundary: length 7 is tokenized, length 8 is skipped', () {
    // A fresh highlighter per line: `spansFor` is cached by line number and the
    // caller's contract is to invalidate on text changes.
    List<(int, int, int)> firstLine(String line) => _runs(
      _highlighter(maxTokenizationLineLength: 8)
          .spansFor(1, (_) => line, totalLines: 1),
    );

    // Unterminated string: the whole line stays string-scoped when tokenized.
    expect(firstLine('"abcdef'), <(int, int, int)>[(0, 7, _stringFg)]);
    expect(firstLine('"abcdefg'), <(int, int, int)>[(0, 8, _defaultFg)]);
  });

  test('a skipped first line starts the next line from the initial state', () {
    final SyntaxHighlighter highlighter = _highlighter(
      maxTokenizationLineLength: 4,
    );
    final List<String> doc = <String>['abcdefgh', '"', 'abc'];
    String lineText(int line) => doc[line - 1];

    // Line 1 is skipped (length 8 >= 4): default token over the whole line.
    expect(
      _runs(highlighter.spansFor(1, lineText, totalLines: 3)),
      <(int, int, int)>[(0, 8, _defaultFg)],
    );
    // Line 2 is tokenized from TextMate's INITIAL stack: the quote opens a
    // string. Line 3 continues inside it.
    expect(
      _runs(highlighter.spansFor(2, lineText, totalLines: 3)),
      <(int, int, int)>[(0, 1, _stringFg)],
    );
    expect(
      _runs(highlighter.spansFor(3, lineText, totalLines: 3)),
      <(int, int, int)>[(0, 3, _stringFg)],
    );
  });

  test('changing the limit invalidates the cache and retokenizes', () {
    final SyntaxHighlighter highlighter = _highlighter(
      maxTokenizationLineLength: 8,
    );
    final List<String> doc = <String>['"', 'abcdefgh', 'abc'];
    String lineText(int line) => doc[line - 1];

    expect(
      _runs(highlighter.spansFor(2, lineText, totalLines: 3)),
      <(int, int, int)>[(0, 8, _defaultFg)],
    );

    highlighter.maxTokenizationLineLength = 100;
    // 8 < 100 now: line 2 is tokenized, and it is inside the string opened on
    // line 1.
    expect(
      _runs(highlighter.spansFor(2, lineText, totalLines: 3)),
      <(int, int, int)>[(0, 8, _stringFg)],
    );
    expect(highlighter.tokenizedLineCount, greaterThanOrEqualTo(2));
  });

  test('the default 20000 threshold applies to the TextMate path too', () {
    // An unterminated string is string-colored when tokenized and default
    // colored when skipped.
    final String below = '"${'a' * 19998}'; // 19999
    final String atLimit = '"${'a' * 19999}'; // 20000
    final List<SyntaxSpan> tokenized = _highlighter().spansFor(
      1,
      (_) => below,
      totalLines: 1,
    );
    expect(tokenized, isNotEmpty);
    expect(tokenized.last.end, 19999);
    expect(
      tokenized.every((SyntaxSpan s) => s.foreground == _stringFg),
      isTrue,
    );

    final List<SyntaxSpan> skipped = _highlighter().spansFor(
      1,
      (_) => atLimit,
      totalLines: 1,
    );
    expect(_runs(skipped), <(int, int, int)>[(0, 20000, _defaultFg)]);
  });
}
