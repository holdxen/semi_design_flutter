// Upstream-derived behavior tests for syntax tokenization (MON-CORE-09).
//
// Every expectation is read from test/monaco/behavior/reference/tokenization.json,
// which is captured from Monaco 0.57's real `monaco.editor.tokenize` in headless
// Chromium (macOS platform) using the pinned checkout's own language definitions:
// Monarch definitions for typescript/javascript/css/html, the JSON/JSONC
// tokenizer for json, and plaintext (which has no tokenizer upstream).
//
// The Flutter side calls only the public `Monaco.tokenize` / `tokenizeResult`
// APIs (backed by the real language tokenizers under
// `lib/src/monaco/languages/`) and compares the canonical token stream:
// per-line `[startIndex, endIndex)` ranges and token types. The canonical form
// is described in
// `tool/monaco_behavior/families/tokenization.mjs`: the language's token postfix
// is stripped (`keyword.ts` -> `keyword`), subcategories such as
// `delimiter.parenthesis` / `string.key` are kept and asserted, embedded
// language tokens keep their own postfix, and upstream's unscoped token `''` is
// recorded as `text`.
//
// All 15 captured scenarios (including the 9 original tokenization gaps) now
// run unskipped; the tokenization slice has no known gaps. The known-gaps
// mechanism is still honored generally, so run
// `MONACO_BEHAVIOR_RUN_GAPS=1 flutter test test/monaco/behavior` to execute any
// future gap scenarios unchanged.

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';

import 'behavior_reference.dart';

const String _family = 'tokenization';

/// Splits `Monaco.tokenize`'s flat token list into the per-line canonical form
/// used by the reference. Real tokenizer tokens are already per-line (they
/// never span `\n`), while fallback tokens may include newlines in a
/// whitespace `text` token; anything crossing a line boundary is clipped to
/// each line, and newline-only pieces are dropped. Per-line offsets are
/// relative to the line start.
List<Map<String, Object?>> _canonicalLines(
  String text,
  List<MonacoToken> tokens,
) {
  final List<String> lines = text.split('\n');
  final List<Map<String, Object?>> result = <Map<String, Object?>>[];
  int lineStart = 0;
  for (int i = 0; i < lines.length; i++) {
    final String line = lines[i];
    final int lineEnd = lineStart + line.length;
    final List<Map<String, Object?>> lineTokens = <Map<String, Object?>>[];
    for (final MonacoToken token in tokens) {
      if (token.endIndex <= lineStart || token.startIndex >= lineEnd) continue;
      final int start = math.max(token.startIndex, lineStart) - lineStart;
      final int end = math.min(token.endIndex, lineEnd) - lineStart;
      if (end > start) {
        lineTokens.add(<String, Object?>{
          'startIndex': start,
          'endIndex': end,
          'type': token.type,
        });
      }
    }
    result.add(<String, Object?>{'lineNumber': i + 1, 'tokens': lineTokens});
    lineStart = lineEnd + 1;
  }
  return result;
}

Map<String, Object?> _actualTokenization(TokenizationScenarioSpec input) {
  final Monaco monaco = Monaco();
  try {
    final List<MonacoToken> tokens = monaco.tokenize(
      input.text,
      languageId: input.languageId,
    );
    return <String, Object?>{'lines': _canonicalLines(input.text, tokens)};
  } finally {
    monaco.dispose();
  }
}

void main() {
  final TokenizationReference reference = loadTokenizationReference();
  final List<TokenizationScenarioSpec> specs = loadTokenizationScenarios();
  final Map<String, BehaviorKnownGap> gaps = loadBehaviorKnownGaps();
  final bool runGaps = runKnownBehaviorGaps;

  group('tokenization behavior reference integrity', () {
    test('reference pins the upstream baseline from the closure plan', () {
      expect(reference.family, _family);
      expect(reference.upstream['monacoVersion'], '0.57.0');
      expect(reference.upstream['monacoCommit'], '85549d055d7');
      expect(reference.upstream['vscodeCommit'], 'bfbf12b35b9');
      expect(reference.upstream['platform'], 'mac');
      expect(reference.generatedAt, isNotEmpty);
      expect(reference.scenarios, isNotEmpty);
    });

    test('scenario inputs match the captured reference (no stale capture)', () {
      final Map<String, TokenizationScenarioSpec> specById =
          <String, TokenizationScenarioSpec>{
            for (final TokenizationScenarioSpec spec in specs) spec.id: spec,
          };
      expect(
        reference.scenarios.keys.toSet(),
        specById.keys.toSet(),
        reason: 'reference and scenarios file must list the same ids',
      );
      for (final MapEntry<String, TokenizationReferenceScenario> entry
          in reference.scenarios.entries) {
        final TokenizationScenarioSpec spec = specById[entry.key]!;
        expect(
          entry.value.description,
          spec.description,
          reason: '${entry.key}: description drifted from the scenario file',
        );
        expect(
          entry.value.input.toInputJson(),
          spec.toInputJson(),
          reason:
              '${entry.key}: reference input differs from the scenario file; '
              're-run capture_behavior.mjs instead of editing the reference',
        );
      }
    });

    test('known gaps for this family point at captured scenarios', () {
      for (final BehaviorKnownGap gap in gaps.values) {
        if (!reference.scenarios.containsKey(gap.id)) continue;
        expect(gap.todo, isNotEmpty, reason: '${gap.id}: todo is required');
        expect(
          gap.upstream,
          isNotEmpty,
          reason: '${gap.id}: upstream evidence is required',
        );
        expect(
          gap.flutter,
          isNotEmpty,
          reason: '${gap.id}: Flutter side location is required',
        );
        expect(
          gap.observed,
          isNotEmpty,
          reason: '${gap.id}: observed mismatch is required',
        );
      }
    });
  });

  group('tokenization behavior (upstream Monaco 0.57 reference)', () {
    for (final MapEntry<String, TokenizationReferenceScenario> entry
        in reference.scenarios.entries) {
      final String id = entry.key;
      final TokenizationReferenceScenario scenario = entry.value;
      final BehaviorKnownGap? gap = gaps[id];
      test(
        id,
        () {
          final Map<String, Object?> actual = _actualTokenization(
            scenario.input,
          );
          expect(
            actual,
            scenario.expected.toJson(),
            reason:
                '$id: token stream differs from upstream '
                '(${scenario.input.languageId})',
          );
        },
        skip: gap != null && !runGaps
            ? 'TODO(${gap.todo}): ${gap.flutter}'
            : false,
      );
    }
  });

  test('every captured language is tokenized by a real registered tokenizer', () {
    final Monaco monaco = Monaco();
    addTearDown(monaco.dispose);
    for (final MapEntry<String, TokenizationReferenceScenario> entry
        in reference.scenarios.entries) {
      final String id = entry.key;
      final TokenizationScenarioSpec input = entry.value.input;
      expect(
        monaco.hasTokenizer(input.languageId),
        isTrue,
        reason:
            '$id: ${input.languageId} must be registered as a real tokenizer, '
            'not handled by upstream null tokenization',
      );
      final MonacoTokenizationResult result = monaco.tokenizeResult(
        input.text,
        languageId: input.languageId,
      );
      expect(
        result.source,
        MonacoTokenizationSource.languageTokenizer,
        reason: '$id: ${input.languageId} fell back to null tokenization',
      );
      expect(result.usedFallback, isFalse, reason: id);
      for (final MonacoToken token in result.tokens) {
        expect(token.isFallback, isFalse, reason: '$id: ${token.type}');
        if (token.type != 'text') {
          expect(
            token.scope,
            isNotNull,
            reason: '$id: scoped token ${token.type} must carry a scope',
          );
          expect(
            token.language,
            isNotNull,
            reason: '$id: scoped token ${token.type} must carry a language',
          );
        }
      }
      // Non-plaintext scenarios must exercise at least one scoped token; the
      // canonical normalization of `plaintext` is a single unscoped `text`.
      if (input.languageId != 'plaintext') {
        expect(
          result.tokens.where((MonacoToken t) => t.scope != null),
          isNotEmpty,
          reason: '$id: expected at least one scoped token',
        );
      }
    }
  });

  test('captured scenarios cover languages, comments and multi-line state', () {
    expect(reference.scenarios.length, greaterThanOrEqualTo(10));
    expect(reference.scenarios.length, lessThanOrEqualTo(15));

    final Set<String> languages = <String>{
      for (final TokenizationReferenceScenario s in reference.scenarios.values)
        s.input.languageId,
    };
    expect(
      languages,
      containsAll(<String>[
        'typescript',
        'javascript',
        'css',
        'html',
        'json',
        'plaintext',
      ]),
    );

    final Iterable<TokenizationExpected> expected = reference.scenarios.values
        .map((TokenizationReferenceScenario s) => s.expected);

    expect(
      expected.any(
        (TokenizationExpected e) =>
            e.lines.length > 1 &&
            e.lines.first.tokens.any(
              (TokenizationToken t) => t.type == 'comment',
            ),
      ),
      isTrue,
      reason:
          'multi-line comment state (tokenize across lines) must be covered',
    );
    expect(
      expected.any(
        (TokenizationExpected e) => e.lines.any(
          (TokenizationLine line) =>
              line.tokens.any((TokenizationToken t) => t.type.contains('.')),
        ),
      ),
      isTrue,
      reason:
          'token subcategories (e.g. delimiter.parenthesis) must be covered',
    );
    expect(
      reference.scenarios.values.any(
        (TokenizationReferenceScenario s) =>
            s.input.languageId == 'plaintext' &&
            s.expected.lines.length == 1 &&
            s.expected.lines.single.tokens.length == 1 &&
            s.expected.lines.single.tokens.single.type == 'text' &&
            s.expected.lines.single.tokens.single.startIndex == 0 &&
            s.expected.lines.single.tokens.single.endIndex ==
                s.input.text.length,
      ),
      isTrue,
      reason: 'plaintext must be captured as one unscoped token',
    );
    for (final TokenizationReferenceScenario scenario
        in reference.scenarios.values) {
      final List<String> lines = scenario.input.text.split('\n');
      expect(
        scenario.expected.lines.length,
        lines.length,
        reason: '${scenario.id}: one reference line per input line',
      );
      for (int i = 0; i < lines.length; i++) {
        final TokenizationLine line = scenario.expected.lines[i];
        expect(
          line.lineNumber,
          i + 1,
          reason: '${scenario.id}: line numbers must be 1-based and in order',
        );
        int cursor = 0;
        for (final TokenizationToken token in line.tokens) {
          expect(
            token.startIndex,
            cursor,
            reason: '${scenario.id}: line ${i + 1} tokens must be contiguous',
          );
          expect(
            token.endIndex,
            greaterThan(token.startIndex),
            reason: '${scenario.id}: token ranges must be non-empty',
          );
          expect(
            token.endIndex,
            lessThanOrEqualTo(lines[i].length),
            reason: '${scenario.id}: token ranges must stay within the line',
          );
          cursor = token.endIndex;
        }
        expect(
          cursor,
          lines[i].length,
          reason: '${scenario.id}: line ${i + 1} tokens must cover the line',
        );
      }
    }
  });
}
