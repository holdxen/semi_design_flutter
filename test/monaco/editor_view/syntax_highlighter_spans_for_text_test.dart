// Upstream-derived tests for the non-document tokenization helper
// `SyntaxHighlighter.spansForText`, added for the reference peek preview
// (MON-F-49 residual `preview 无语法高亮（纯文本+高亮行）`).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/contrib/gotoSymbol/browser/peek/referencesWidget.ts:573-605`
//     — the preview is an embedded editor whose model is the target document's
//     `ITextModel`, so its tokenization is the model's language/theme
//     tokenization, independent of the requesting editor's document. The peek
//     preview text is therefore tokenized as its own text, never rewriting the
//     editor document's token cache.
//   * `src/vs/editor/common/model/tokenizationTextModelPart.ts` — the token
//     cache is keyed by document line number and carries state line-to-line;
//     a standalone text must start from the initial state and carry its own.
//   * `src/vs/editor/common/model/textModelTokens.ts` `safeTokenize` and
//     `tokenizationSupportWithLineLimit.ts:40` — a line at/above
//     `editor.maxTokenizationLineLength` takes the null tokenization (one
//     whole-line default token, incoming state kept).
//
// The JavaScript grammar fixture is the upstream first-mate one from this repo
// (no external `/tmp/ref-vscode-textmate` checkout needed), which exercises
// block-comment state across lines, keywords, strings and numbers.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart';

const String _jsGrammarPath =
    'test/monaco/textmate/reference/test-cases/first-mate/fixtures/javascript.json';
const int _defaultForeground = 0xFF111111;
const int _stringColor = 0xFF22AA33;
const int _numberColor = 0xFFCC0000;
const int _keywordColor = 0xFF0000FF;
const int _commentColor = 0xFF008000;

RawTheme _rawTheme({
  String comment = '#008000',
  String keyword = '#0000ff',
  String string = '#22aa33',
  String number = '#cc0000',
}) => <String, Object?>{
  'settings': <Object?>[
    <String, Object?>{
      'settings': <String, Object?>{
        'foreground': '#111111',
        'background': '#ffffff',
      },
    },
    <String, Object?>{
      'scope': 'comment',
      'settings': <String, Object?>{'foreground': comment},
    },
    <String, Object?>{
      'scope': 'keyword',
      'settings': <String, Object?>{'foreground': keyword},
    },
    <String, Object?>{
      'scope': 'storage',
      'settings': <String, Object?>{'foreground': keyword},
    },
    <String, Object?>{
      'scope': 'string',
      'settings': <String, Object?>{'foreground': string},
    },
    <String, Object?>{
      'scope': 'constant.numeric',
      'settings': <String, Object?>{'foreground': number},
    },
  ],
};

class _GrammarFixture {
  _GrammarFixture(this.grammar, this.registry);

  final Grammar grammar;
  final SyncRegistry registry;

  SyntaxHighlighter highlighter({int maxTokenizationLineLength = 20000}) =>
      SyntaxHighlighter(
        grammar: grammar,
        colorMap: registry.getColorMap(),
        defaultForeground: _defaultForeground,
        maxTokenizationLineLength: maxTokenizationLineLength,
      );
}

_GrammarFixture _jsFixture({RawTheme? theme}) {
  final File file = File(_jsGrammarPath);
  final RawGrammar rawGrammar = parseRawGrammar(
    file.readAsStringSync(),
    file.path,
  );
  final Theme parsed = Theme.createFromRawTheme(theme ?? _rawTheme());
  final SyncRegistry registry = SyncRegistry(
    parsed,
    const OnigurumaDartOnigLib(),
  );
  registry.addGrammar(rawGrammar);
  final Grammar grammar = registry.grammarForScopeName('source.js', 1)!;
  return _GrammarFixture(grammar, registry);
}

/// The span covering [offset] in a line's spans.
SyntaxSpan _spanAt(List<SyntaxSpan> spans, int offset) => spans.firstWhere(
  (SyntaxSpan span) => span.start <= offset && offset < span.end,
  orElse: () => fail(
    'no span covering offset $offset among '
    '${spans.map((SyntaxSpan s) => '${s.start}-${s.end}').toList()}',
  ),
);

/// The foreground at the first occurrence of [needle] in [line].
int _colorOf(List<SyntaxSpan> spans, String line, String needle) {
  final int index = line.indexOf(needle);
  expect(index, greaterThanOrEqualTo(0), reason: '"$needle" not in "$line"');
  return _spanAt(spans, index).foreground;
}

void main() {
  test('spansForText tokenizes standalone text without touching the document '
      'cache', () {
    final _GrammarFixture fixture = _jsFixture();
    final SyntaxHighlighter highlighter = fixture.highlighter();
    final List<List<SyntaxSpan>> preview = highlighter.spansForText(
      'const x = 1;\nconst y = "s";',
    );
    expect(preview.length, 2);
    expect(_spanAt(preview[0], 0).foreground, _keywordColor);
    expect(_colorOf(preview[0], 'const x = 1;', '1'), _numberColor);
    expect(_colorOf(preview[1], 'const y = "s";', '"s"'), _stringColor);

    // None of the per-document caches (or counters) were touched.
    expect(highlighter.tokenizedLineCount, 0);
    expect(highlighter.retokenizedLineCount, 0);
    expect(highlighter.hasLine(1), isFalse);
    expect(highlighter.textTokenizedLineCount, 2);

    // The document path still tokenizes the document's own text.
    final List<SyntaxSpan> docSpans = highlighter.spansFor(
      1,
      (int line) => 'const z = 3;',
      totalLines: 1,
    );
    expect(_colorOf(docSpans, 'const z = 3;', 'const'), _keywordColor);
    expect(_colorOf(docSpans, 'const z = 3;', '3'), _numberColor);
    expect(highlighter.tokenizedLineCount, 1);
    expect(highlighter.retokenizedLineCount, 1);
    expect(highlighter.textTokenizedLineCount, 2);
  });

  test('standalone state carries across lines (block comment opened in the '
      'text colours the following text lines)', () {
    final _GrammarFixture fixture = _jsFixture();
    final SyntaxHighlighter highlighter = fixture.highlighter();
    final String text =
        '/* comment\nstill comment */\nconst x = 1;\nconst s = "hi";';
    final List<String> lines = text.split('\n');
    final List<List<SyntaxSpan>> spans = highlighter.spansForText(text);
    expect(spans.length, lines.length);
    expect(_colorOf(spans[0], lines[0], 'comment'), _commentColor);
    expect(_colorOf(spans[1], lines[1], 'still'), _commentColor);
    expect(_colorOf(spans[2], lines[2], 'const'), _keywordColor);
    expect(_colorOf(spans[2], lines[2], '1'), _numberColor);
    expect(_colorOf(spans[3], lines[3], '"hi"'), _stringColor);
    expect(highlighter.textTokenizedLineCount, lines.length);
  });

  test('an over-long standalone line takes the null tokenization and keeps the '
      'incoming state for the next line', () {
    final _GrammarFixture fixture = _jsFixture();
    final SyntaxHighlighter highlighter = fixture.highlighter(
      maxTokenizationLineLength: 10,
    );
    final String text = '/*\nconst x = 12345678901234567890;\n*/';
    final List<String> lines = text.split('\n');
    final List<List<SyntaxSpan>> spans = highlighter.spansForText(text);
    expect(spans.length, 3);

    // Line 1 opens a block comment (`/*`, 2 chars < 10 → tokenized).
    expect(_colorOf(spans[0], lines[0], '/*'), _commentColor);

    // Line 2 is at/above the limit: exactly one default token covering it,
    // exactly like the upstream null tokenization.
    expect(spans[1].length, 1);
    expect(spans[1].single.start, 0);
    expect(spans[1].single.end, lines[1].length);
    expect(spans[1].single.foreground, _defaultForeground);
    expect(spans[1].single.fontStyle, 0);

    // The skipped line returned the incoming state unchanged, so the closing
    // `*/` on line 3 is still inside the comment opened on line 1.
    expect(_colorOf(spans[2], lines[2], '*/'), _commentColor);

    // Raising the limit re-tokenizes the over-long line normally — and it
    // still starts in the block-comment state line 1 left behind.
    highlighter.maxTokenizationLineLength = 20000;
    final List<List<SyntaxSpan>> re = highlighter.spansForText(text);
    expect(_colorOf(re[1], lines[1], 'const'), _commentColor);
    expect(_colorOf(re[1], lines[1], '12345678901234567890'), _commentColor);
  });

  test('retheme swaps the standalone token colours; themeRevision tracks '
      'retheme and line-limit changes', () {
    final _GrammarFixture themeA = _jsFixture();
    final _GrammarFixture themeB = _jsFixture(
      theme: _rawTheme(
        comment: '#800080',
        keyword: '#ff00ff',
        string: '#0099ff',
        number: '#ff8800',
      ),
    );
    final SyntaxHighlighter highlighter = themeA.highlighter();
    final String text = '/* c */\nconst x = 1; // s';
    List<List<SyntaxSpan>> spans = highlighter.spansForText(text);
    expect(_colorOf(spans[0], '/* c */', 'c'), _commentColor);
    expect(_colorOf(spans[1], 'const x = 1; // s', 'const'), _keywordColor);
    expect(_colorOf(spans[1], 'const x = 1; // s', '1'), _numberColor);

    final int revision = highlighter.themeRevision;
    highlighter.retheme(
      grammar: themeB.grammar,
      colorMap: themeB.registry.getColorMap(),
      defaultForeground: _defaultForeground,
    );
    expect(highlighter.themeRevision, greaterThan(revision));
    spans = highlighter.spansForText(text);
    expect(_colorOf(spans[0], '/* c */', 'c'), 0xFF800080);
    expect(_colorOf(spans[1], 'const x = 1; // s', 'const'), 0xFFFF00FF);
    expect(_colorOf(spans[1], 'const x = 1; // s', '1'), 0xFFFF8800);

    // `maxTokenizationLineLength` changes are part of the same revision.
    final int afterRetheme = highlighter.themeRevision;
    highlighter.maxTokenizationLineLength = 20001;
    expect(highlighter.themeRevision, greaterThan(afterRetheme));
  });

  test('CRLF line endings split like a model (a trailing CR is not '
      'tokenized)', () {
    final _GrammarFixture fixture = _jsFixture();
    final SyntaxHighlighter highlighter = fixture.highlighter();
    final List<List<SyntaxSpan>> spans = highlighter.spansForText(
      'const x = 1;\r\nconst y = 2;',
    );
    expect(spans.length, 2);
    // The last span of line 1 stops before the CR.
    expect(spans[0].last.end, 'const x = 1;'.length);
    expect(_colorOf(spans[0], 'const x = 1;', '1'), _numberColor);
    expect(_colorOf(spans[1], 'const y = 2;', 'y'), _defaultForeground);
    expect(_colorOf(spans[1], 'const y = 2;', '2'), _numberColor);
    expect(highlighter.textTokenizedLineCount, 2);
    expect(highlighter.tokenizedLineCount, 0);
  });
}
