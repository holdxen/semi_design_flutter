// Upstream-derived tests for the semantic-over-TextMate merge.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/common/tokens/sparseTokensStore.ts`
//    (`SparseTokensStore.addSparseTokens`) — the per-property mask rule
//    (`(aMetadata & aMask) | (bMetadata & bMask)`);
//  * `src/vs/editor/test/common/model/tokensStore.test.ts` — "addSparseTokens
//    skips overlapping semantic tokens that produce backward endOffsets" (the
//    monotonic-end-offset guarantee) and the basic merge expectations;
//  * `src/vs/editor/common/model/tokens/tokenizationTextModelPart.ts`
//    (`getLineTokens` = grammar tokens + `addSparseTokens`).
//
// Dart target: `lib/src/monaco/language/semantic_token_merge.dart`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_token_merge.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_token_styling.dart';

/// Grammar token colour used by most expectations (a TextMate `mtk` colour).
const int _grammarForeground = 0xFF00AA00;

/// Builds the TextMate token stream for one line: one span covering it.
List<SyntaxSpan> _grammarSingle(String text, {int fontStyle = 0}) =>
    <SyntaxSpan>[
      SyntaxSpan(
        start: 0,
        end: text.length,
        foreground: _grammarForeground,
        fontStyle: fontStyle,
      ),
    ];

/// Packs a style the way `getMetadata` would.
SemanticTokenLineSpan _semantic(
  int start,
  int end, {
  int? foreground,
  int? background,
  bool? bold,
  bool? italic,
}) {
  final SemanticTokenStyle style = SemanticTokenStyle(
    foreground: foreground,
    background: background,
    bold: bold,
    italic: italic,
  );
  return SemanticTokenLineSpan(
    startCharacter: start,
    endCharacter: end,
    metadata: SemanticTokenMetadata.encode(style),
    style: style,
  );
}

void main() {
  group('mergeSemanticTokens (sparseTokensStore.addSparseTokens)', () {
    test('no semantic tokens keeps the grammar spans', () {
      final List<SyntaxSpan> grammar = _grammarSingle('const x = 1;');
      final List<SyntaxSpan> merged = mergeSemanticTokens(
        grammar,
        const <SemanticTokenLineSpan>[],
        'const x = 1;',
      );
      expect(merged, same(grammar));
    });

    test('an empty line is left alone', () {
      final List<SyntaxSpan> grammar = _grammarSingle('');
      expect(
        mergeSemanticTokens(
          grammar,
          <SemanticTokenLineSpan>[_semantic(0, 1, foreground: 0xFF0000FF)],
          '',
        ),
        same(grammar),
      );
    });

    test('a semantic token splits the line into before / token / after', () {
      const String text = 'const x = 1;';
      final List<SyntaxSpan> merged = mergeSemanticTokens(
        _grammarSingle(text),
        <SemanticTokenLineSpan>[_semantic(6, 7, foreground: 0xFF8888FF)],
        text,
      );
      expect(merged, hasLength(3));
      // 'const ' keeps the grammar colour.
      expect(merged[0].start, 0);
      expect(merged[0].end, 6);
      expect(merged[0].foreground, _grammarForeground);
      // 'x' takes the semantic colour.
      expect(merged[1].start, 6);
      expect(merged[1].end, 7);
      expect(merged[1].foreground, 0xFF8888FF);
      // ' = 1;' keeps the grammar colour again.
      expect(merged[2].start, 7);
      expect(merged[2].end, text.length);
      expect(merged[2].foreground, _grammarForeground);
    });

    test('a semantic token covering the whole line produces one span', () {
      const String text = 'x';
      final List<SyntaxSpan> merged = mergeSemanticTokens(
        _grammarSingle(text),
        <SemanticTokenLineSpan>[_semantic(0, 1, foreground: 0xFFFF0000)],
        text,
      );
      expect(merged.single.foreground, 0xFFFF0000);
      expect(merged.single.start, 0);
      expect(merged.single.end, 1);
    });

    test('a font style the semantic token does not set survives', () {
      // Upstream: bMask only carries the SEMANTIC_USE_* bits the token set, so
      // the grammar token's italic bit is `(a & ~bMask)`.
      const String text = 'abc';
      final List<SyntaxSpan> merged = mergeSemanticTokens(
        _grammarSingle(text, fontStyle: 1), // grammar is italic
        <SemanticTokenLineSpan>[_semantic(0, 3, bold: true)],
        text,
      );
      // Italic survives, bold is added.
      expect(merged.single.fontStyle & 1, 1);
      expect(merged.single.fontStyle & 2, 2);
    });

    test('an explicit false font style clears the grammar bit', () {
      const String text = 'abc';
      final List<SyntaxSpan> merged = mergeSemanticTokens(
        _grammarSingle(text, fontStyle: 1),
        <SemanticTokenLineSpan>[_semantic(0, 3, italic: false)],
        text,
      );
      expect(merged.single.fontStyle & 1, 0);
    });

    test('a semantic token that sets no colour keeps the grammar colour', () {
      const String text = 'abc';
      final List<SyntaxSpan> merged = mergeSemanticTokens(
        _grammarSingle(text),
        <SemanticTokenLineSpan>[_semantic(1, 2, bold: true)],
        text,
      );
      expect(merged, hasLength(3));
      expect(merged[1].foreground, _grammarForeground);
      expect(merged[1].fontStyle, 2);
    });

    test('a semantic background overrides the grammar background', () {
      const String text = 'abc';
      final List<SyntaxSpan> merged = mergeSemanticTokens(
        <SyntaxSpan>[
          const SyntaxSpan(
            start: 0,
            end: 3,
            foreground: _grammarForeground,
            background: 0xFF444444,
          ),
        ],
        <SemanticTokenLineSpan>[
          _semantic(0, 3, background: 0xFF0000FF),
        ],
        text,
      );
      expect(merged.single.background, 0xFF0000FF);
      expect(merged.single.foreground, _grammarForeground);
    });

    test('tokens are clamped to the line length', () {
      const String text = 'ab';
      final List<SyntaxSpan> merged = mergeSemanticTokens(
        _grammarSingle(text),
        <SemanticTokenLineSpan>[_semantic(0, 99, foreground: 0xFF00FF00)],
        text,
      );
      expect(merged.single.end, 2);
      expect(merged.single.foreground, 0xFF00FF00);
    });

    test('multiple semantic tokens on one line each win their range', () {
      const String text = 'ab cd';
      final List<SyntaxSpan> merged = mergeSemanticTokens(
        _grammarSingle(text),
        <SemanticTokenLineSpan>[
          _semantic(0, 2, foreground: 0xFF111111),
          _semantic(3, 5, foreground: 0xFF222222),
        ],
        text,
      );
      expect(merged, hasLength(3));
      expect(merged[0].foreground, 0xFF111111);
      expect(merged[1].start, 2);
      expect(merged[1].end, 3); // ' ' keeps the grammar colour
      expect(merged[1].foreground, _grammarForeground);
      expect(merged[2].foreground, 0xFF222222);
      expect(merged[2].start, 3);
      expect(merged[2].end, 5);
    });

    test('overlapping semantic tokens never produce backward end offsets', () {
      // Upstream tokensStore.test.ts: "addSparseTokens skips overlapping
      // semantic tokens that produce backward endOffsets" — a stale token that
      // overlaps a freshly expanded one must not duplicate characters.
      const String text = 'f=1+a2';
      final List<SyntaxSpan> merged = mergeSemanticTokens(
        _grammarSingle(text),
        <SemanticTokenLineSpan>[
          _semantic(0, 1, foreground: 0xFF111111),
          _semantic(1, 2, foreground: 0xFF222222),
          _semantic(2, 3, foreground: 0xFF111111),
          _semantic(3, 5, foreground: 0xFF222222),
          _semantic(4, 5, foreground: 0xFF111111),
        ],
        text,
      );
      int last = 0;
      for (final SyntaxSpan span in merged) {
        expect(span.start, last, reason: 'spans must be contiguous');
        expect(span.end, greaterThan(span.start));
        last = span.end;
      }
      expect(last, text.length);
    });

    test('a semantic token starting before the line is clamped to 0', () {
      const String text = 'abc';
      final List<SyntaxSpan> merged = mergeSemanticTokens(
        _grammarSingle(text),
        <SemanticTokenLineSpan>[_semantic(-3, 1, foreground: 0xFFABCDEF)],
        text,
      );
      expect(merged, hasLength(2));
      expect(merged[0].start, 0);
      expect(merged[0].end, 1);
      expect(merged[0].foreground, 0xFFABCDEF);
    });

    test('a degenerate semantic range is ignored', () {
      const String text = 'abc';
      final List<SyntaxSpan> grammar = _grammarSingle(text);
      expect(
        mergeSemanticTokens(
          grammar,
          <SemanticTokenLineSpan>[_semantic(2, 2, foreground: 0xFF0000FF)],
          text,
        ),
        // Value-equal to the grammar spans: the degenerate token contributes
        // nothing, so the line renders exactly as before.
        grammar,
      );
    });

    test('merging is stable across several grammar spans', () {
      // Two grammar spans: 'ab' in one colour, 'cde' in another; the semantic
      // token covers 'bc' and only recolours what it covers.
      const String text = 'abcde';
      final List<SyntaxSpan> merged = mergeSemanticTokens(
        <SyntaxSpan>[
          const SyntaxSpan(start: 0, end: 2, foreground: 0xFF000011),
          const SyntaxSpan(start: 2, end: 5, foreground: 0xFF000022),
        ],
        <SemanticTokenLineSpan>[_semantic(1, 3, foreground: 0xFF0000FF)],
        text,
      );
      expect(merged, hasLength(4));
      expect(merged[0].start, 0);
      expect(merged[0].end, 1);
      expect(merged[0].foreground, 0xFF000011);
      expect(merged[1].start, 1);
      expect(merged[1].end, 2);
      expect(merged[1].foreground, 0xFF0000FF);
      expect(merged[2].start, 2);
      expect(merged[2].end, 3);
      expect(merged[2].foreground, 0xFF0000FF);
      expect(merged[3].start, 3);
      expect(merged[3].end, 5);
      expect(merged[3].foreground, 0xFF000022);
    });
  });
}
