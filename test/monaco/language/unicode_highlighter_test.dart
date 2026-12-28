// Acceptance tests for the pure-Dart unicode highlighter core (MON-F-60).
//
// Expectations are derived from upstream VS Code semantics
// (`src/vs/editor/common/services/unicodeTextModelHighlighter.ts`,
// `src/vs/base/common/strings.ts`, `src/vs/editor/common/config/editorOptions.ts`
// and the upstream `unicodeTextModelHighlighter.test.ts` case #168068), not
// from the current implementation: characters, ranges and reasons below were
// cross-checked against a faithful port of the upstream algorithm.
//
// Token/comment integration lives in `unicode_highlighter_context_test.dart`.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter_data.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// Minimal target backed by in-memory lines (the same shape as `Document`).
class _Lines implements UnicodeCharacterSearcherTarget {
  _Lines(String text) : lines = text.split('\n');

  final List<String> lines;

  @override
  int getLineCount() => lines.length;

  @override
  String getLineContent(int lineNumber) => lines[lineNumber - 1];
}

UnicodeHighlighter _service({
  UnicodeHighlightOptions options = const UnicodeHighlightOptions(),
  bool workspaceTrusted = true,
  String? osLocale,
  String? vscodeLocale,
}) => UnicodeHighlighter(
  options: options,
  workspaceTrusted: workspaceTrusted,
  osLocale: osLocale,
  vscodeLocale: vscodeLocale,
);

UnicodeHighlightsResult _scan(
  String text, {
  UnicodeHighlightOptions options = const UnicodeHighlightOptions(),
  bool workspaceTrusted = true,
  String? osLocale,
  String? vscodeLocale,
  IRange? range,
  UnicodeHighlightContextProvider? contextProvider,
}) => _service(
  options: options,
  workspaceTrusted: workspaceTrusted,
  osLocale: osLocale,
  vscodeLocale: vscodeLocale,
).highlightTarget(_Lines(text), range: range, contextProvider: contextProvider);

/// `'line:startColumn-endColumn'` for each highlighted range, in scan order.
List<String> _positions(UnicodeHighlightsResult result) => result.highlights
    .map(
      (UnicodeHighlight h) =>
          '${h.range.startLineNumber}:${h.range.startColumn}-'
          '${h.range.endColumn}',
    )
    .toList(growable: false);

List<String> _kinds(UnicodeHighlightsResult result) => result.highlights
    .map((UnicodeHighlight h) => h.reason.kind.name)
    .toList(growable: false);

UnicodeAmbiguousReason _ambiguous(UnicodeHighlight highlight) {
  expect(
    highlight.reason,
    isA<UnicodeAmbiguousReason>(),
    reason: 'expected an ambiguous reason at ${highlight.range}',
  );
  return highlight.reason as UnicodeAmbiguousReason;
}

const List<String> _allAmbiguousLocales = <String>[
  'cs',
  'de',
  'es',
  'fr',
  'it',
  'ja',
  'ko',
  'pl',
  'pt-BR',
  'qps-ploc',
  'ru',
  'tr',
  'zh-hans',
  'zh-hant',
];

void main() {
  group('built-in Unicode data (upstream strings.ts)', () {
    test('ambiguous table covers the upstream buckets and pair counts', () {
      expect(ambiguousCharacterData.keys.toList(), <String>[
        '_common',
        '_default',
        'cs',
        'de',
        'es',
        'fr',
        'it',
        'ja',
        'ko',
        'pl',
        'pt-BR',
        'qps-ploc',
        'ru',
        'tr',
        'zh-hans',
        'zh-hant',
      ]);

      // Upstream AmbiguousCharacters at bfbf12b35b9: 2143 (code point, ASCII
      // confusable) pairs = 1574 common + 44 _default + 14 locale buckets.
      int pairCount(List<int> flat) => flat.length ~/ 2;
      expect(pairCount(ambiguousCharacterData['_common']!), 1574);
      expect(pairCount(ambiguousCharacterData['_default']!), 44);
      final int totalPairs = ambiguousCharacterData.values.fold<int>(
        0,
        (int sum, List<int> flat) => sum + pairCount(flat),
      );
      expect(totalPairs, 2143);
      for (final List<int> flat in ambiguousCharacterData.values) {
        expect(flat.length.isEven, isTrue);
      }
    });

    test('locale list matches upstream AmbiguousCharacters.getLocales()', () {
      expect(UnicodeAmbiguousCharacters.getLocales(), _allAmbiguousLocales);
    });

    test('invisible table is the flattened, deduplicated union of buckets', () {
      // Upstream InvisibleCharacters.getData(): 465 distinct code points from
      // 500 raw locale-bucket entries (including _common and locale buckets).
      expect(invisibleCharacterCodePoints.length, 465);
      expect(invisibleCharacterCodePoints.toSet().length, 465);
      final List<int> sorted = List<int>.from(invisibleCharacterCodePoints)
        ..sort();
      expect(invisibleCharacterCodePoints, sorted);
      expect(UnicodeInvisibleCharacters.codePoints.length, 465);

      for (final int codePoint in <int>[
        0x00A0, // NBSP, only present in locale buckets upstream
        0x00AD, // SOFT HYPHEN
        0x061C, // ARABIC LETTER MARK
        0x200B, // ZERO WIDTH SPACE
        0x200C, // ZERO WIDTH NON-JOINER
        0x200D, // ZERO WIDTH JOINER
        0x200E, // LEFT-TO-RIGHT MARK
        0x200F, // RIGHT-TO-LEFT MARK
        0x202A, // LEFT-TO-RIGHT EMBEDDING
        0x202E, // RIGHT-TO-LEFT OVERRIDE
        0x2066, // LEFT-TO-RIGHT ISOLATE
        0x2069, // POP DIRECTIONAL ISOLATE
        0xFE0F, // VARIATION SELECTOR-16
        0xFEFF, // ZERO WIDTH NO-BREAK SPACE (BOM)
      ]) {
        expect(
          UnicodeInvisibleCharacters.isInvisibleCharacter(codePoint),
          isTrue,
          reason: 'U+${codePoint.toRadixString(16)} should be invisible',
        );
      }
      // Space, tab and line feed are not in the table (they are "allowed
      // invisible" characters); CR is in the table but never highlighted.
      expect(UnicodeInvisibleCharacters.isInvisibleCharacter(0x20), isFalse);
      expect(UnicodeInvisibleCharacters.isInvisibleCharacter(0x09), isFalse);
      expect(UnicodeInvisibleCharacters.isInvisibleCharacter(0x0A), isFalse);
      expect(UnicodeInvisibleCharacters.isInvisibleCharacter(0x0D), isTrue);
      expect(UnicodeInvisibleCharacters.isInvisibleCharacter(0x41), isFalse);
      // containsInvisibleCharacter mirrors upstream and also counts space.
      expect(
        UnicodeInvisibleCharacters.containsInvisibleCharacter('a\u200Bb'),
        isTrue,
      );
      expect(
        UnicodeInvisibleCharacters.containsInvisibleCharacter('a b'),
        isTrue,
      );
      expect(
        UnicodeInvisibleCharacters.containsInvisibleCharacter('plain'),
        isFalse,
      );
    });

    test('AmbiguousCharacters locale merge, intersection and fallback', () {
      // No recognised locale -> `_default`: 1574 common + 44 default entries.
      final UnicodeAmbiguousCharacters fallback =
          UnicodeAmbiguousCharacters.getInstance(const <String>[]);
      expect(fallback.getConfusableCodePoints().length, 1618);
      expect(fallback.isAmbiguous(0x0430), isTrue); // Cyrillic а -> 'a'
      expect(fallback.getPrimaryConfusable(0x0430), 0x61);
      expect(fallback.isAmbiguous(0x2019), isTrue); // ’ -> '`'
      expect(fallback.isAmbiguous(0x2018), isTrue); // ‘ -> '`'
      expect(fallback.isAmbiguous(0xFF41), isTrue); // fullwidth ａ -> 'a'
      expect(fallback.isAmbiguous(0x00E9), isFalse); // é is not in the table
      expect(fallback.containsAmbiguousCharacter('aа'), isTrue);
      expect(fallback.containsAmbiguousCharacter('café'), isFalse);

      // Unknown locale (en-US) is not a bucket -> still `_default`.
      expect(
        UnicodeAmbiguousCharacters.getInstance(const <String>['en-US'])
            .getConfusableCodePoints()
            .length,
        1618,
      );

      // ru: 1574 common + 18 ru-specific entries; Cyrillic is native there,
      // U+2019 is absent from every bucket so any recognised locale clears it.
      final UnicodeAmbiguousCharacters ru =
          UnicodeAmbiguousCharacters.getInstance(const <String>['ru']);
      expect(ru.getConfusableCodePoints().length, 1592);
      expect(ru.isAmbiguous(0x0430), isFalse);
      expect(ru.isAmbiguous(0x2019), isFalse);
      expect(ru.isAmbiguous(0xFF41), isTrue); // common stays ambiguous

      // de: Cyrillic is still ambiguous, left single quote is native.
      final UnicodeAmbiguousCharacters de =
          UnicodeAmbiguousCharacters.getInstance(const <String>['de']);
      expect(de.isAmbiguous(0x0430), isTrue);
      expect(de.isAmbiguous(0x2018), isFalse);
      expect(de.isAmbiguous(0x2019), isFalse);

      // Intersection of buckets: a character is unambiguous if any allowed
      // locale's bucket omits it.
      final UnicodeAmbiguousCharacters ruDe =
          UnicodeAmbiguousCharacters.getInstance(const <String>['ru', 'de']);
      expect(ruDe.isAmbiguous(0x0430), isFalse);
      expect(ruDe.isAmbiguous(0x2018), isFalse);
      expect(ruDe.isAmbiguous(0xFF41), isTrue);
    });

    test('isBasicASCII matches upstream regex boundaries', () {
      expect(isBasicAscii(''), isTrue);
      expect(isBasicAscii('abc XYZ 019 ~!@#'), isTrue);
      expect(isBasicAscii('\t\n\r'), isTrue);
      expect(isBasicAscii('é'), isFalse);
      expect(isBasicAscii('aé'), isFalse);
      expect(isBasicAscii('\u007F'), isFalse); // DEL is outside U+0020..U+007E
      expect(isBasicAscii('\u000B'), isFalse); // VT is not tab/LF/CR
      expect(isBasicAscii('\u00A0'), isFalse);
      expect(isBasicAscii('\u200B'), isFalse);
      expect(isBasicAscii('😀'), isFalse);
      expect(isBasicAsciiCodePoint(0x20), isTrue);
      expect(isBasicAsciiCodePoint(0x7E), isTrue);
      expect(isBasicAsciiCodePoint(0x7F), isFalse);
      expect(isBasicAsciiCodePoint(0x1F), isFalse);
      expect(isBasicAsciiCodePoint(0x09), isTrue);
      expect(isBasicAsciiCodePoint(0x0A), isTrue);
      expect(isBasicAsciiCodePoint(0x0D), isTrue);
    });
  });

  group('empty and plain documents', () {
    test('empty document and newline-only document produce no highlights', () {
      final UnicodeHighlightsResult empty = _scan('');
      expect(empty.highlights, isEmpty);
      expect(empty.ranges, isEmpty);
      expect(empty.isEmpty, isTrue);
      expect(empty.hasHighlights, isFalse);
      expect(empty.hasMore, isFalse);
      expect(empty.ambiguousCharacterCount, 0);
      expect(empty.invisibleCharacterCount, 0);
      expect(empty.nonBasicAsciiCharacterCount, 0);
      expect(empty.totalCharacterCount, 0);

      expect(_scan('\n\n').isEmpty, isTrue);
      expect(_service().highlight(Document.create('')).isEmpty, isTrue);
    });

    test(
      'plain ASCII, spaces, tabs and basic punctuation are not highlighted',
      () {
        final String allPrintable = String.fromCharCodes(
          List<int>.generate(0x7E - 0x20 + 1, (int i) => 0x20 + i),
        );
        expect(_scan(allPrintable).isEmpty, isTrue);
        expect(_scan('func main() {\n\tprint("hello");\n}').isEmpty, isTrue);
        expect(_scan('   \t  ').isEmpty, isTrue);
        expect(_scan('a\u0009b\u0020c').isEmpty, isTrue);
      },
    );
  });

  group('invisible characters', () {
    test(
      'zero-width space is highlighted as invisible with full result data',
      () {
        final UnicodeHighlightsResult result = _scan('a\u200Bb');
        expect(_positions(result), <String>['1:2-3']);
        expect(_kinds(result), <String>['invisible']);
        expect(result.invisibleCharacterCount, 1);
        expect(result.ambiguousCharacterCount, 0);
        expect(result.nonBasicAsciiCharacterCount, 0);

        final UnicodeHighlight highlight = result.highlights.single;
        expect(highlight.range, Range(1, 2, 1, 3));
        expect(highlight.character, '\u200B');
        expect(highlight.codePoint, 0x200B);
        expect(highlight.reason, isA<UnicodeInvisibleReason>());
        expect(highlight.reason.kind, UnicodeHighlightReasonKind.invisible);
        expect(highlight.severity, UnicodeHighlightSeverity.warning);
        expect(highlight.inComment, isFalse);
        expect(highlight.inString, isFalse);
        expect(highlight.startOffset, 1);
        expect(highlight.endOffset, 2);
        expect(highlight.length, 1);
      },
    );

    test('zero-width joiner and non-joiner are highlighted in ASCII words', () {
      final UnicodeHighlightsResult result = _scan('a\u200Cb\u200Dc');
      expect(_positions(result), <String>['1:2-3', '1:4-5']);
      expect(_kinds(result), <String>['invisible', 'invisible']);
      expect(result.invisibleCharacterCount, 2);
    });

    test('BOM, soft hyphen, NBSP and variation selector are invisible', () {
      expect(_positions(_scan('\uFEFFabc')), <String>['1:1-2']); // BOM
      expect(_positions(_scan('a\u00ADb')), <String>['1:2-3']); // soft hyphen
      expect(_positions(_scan('a\u00A0b')), <String>['1:2-3']); // NBSP
      expect(_positions(_scan('a\uFE0F')), <String>['1:2-3']); // VS16
      expect(_kinds(_scan('a\u00A0b')), <String>['invisible']);
    });

    test('bidirectional controls and isolates are highlighted', () {
      // RLO, LRI, RLM and ALM inside otherwise ASCII text.
      final UnicodeHighlightsResult result = _scan(
        'a\u202Eb\u2066c\u200Fd\u061Ce',
      );
      expect(_positions(result), <String>['1:2-3', '1:4-5', '1:6-7', '1:8-9']);
      expect(_kinds(result), everyElement('invisible'));
      expect(result.invisibleCharacterCount, 4);

      expect(_positions(_scan('\u202A\u202B\u202C\u202D\u202E')), <String>[
        '1:1-2',
        '1:2-3',
        '1:3-4',
        '1:4-5',
        '1:5-6',
      ]);
      expect(_positions(_scan('\u2066\u2067\u2068\u2069')), <String>[
        '1:1-2',
        '1:2-3',
        '1:3-4',
        '1:4-5',
      ]);
    });

    test('ordinary non-ASCII text is not highlighted by default', () {
      // Not ambiguous, not invisible, and nonBasicASCII is off by default.
      for (final String text in <String>[
        'é',
        'å',
        'naïve',
        'café',
        '中文',
        '😀',
        '—',
      ]) {
        expect(
          _scan(text).isEmpty,
          isTrue,
          reason: 'unexpected highlight in "$text"',
        );
      }
    });
  });

  group('nonBasicASCII option', () {
    const UnicodeHighlightOptions nonBasic = UnicodeHighlightOptions(
      nonBasicASCII: UnicodeHighlightToggle.enabled,
    );

    test('highlights every character outside basic ASCII', () {
      final UnicodeHighlightsResult cafe = _scan('café', options: nonBasic);
      expect(_positions(cafe), <String>['1:4-5']);
      expect(_kinds(cafe), <String>['nonBasicAscii']);
      expect(cafe.nonBasicAsciiCharacterCount, 1);
      expect(cafe.invisibleCharacterCount, 0);
      expect(cafe.ambiguousCharacterCount, 0);
      expect(cafe.highlights.single.character, 'é');
      expect(cafe.highlights.single.codePoint, 0xE9);

      final UnicodeHighlightsResult cjk = _scan('中文', options: nonBasic);
      expect(_positions(cjk), <String>['1:1-2', '1:2-3']);
      expect(_kinds(cjk), <String>['nonBasicAscii', 'nonBasicAscii']);
      expect(cjk.nonBasicAsciiCharacterCount, 2);
    });

    test('astral code points are one full surrogate-pair range', () {
      final UnicodeHighlightsResult result = _scan('a😀b', options: nonBasic);
      expect(_positions(result), <String>['1:2-4']);
      expect(result.nonBasicAsciiCharacterCount, 1);
      final UnicodeHighlight highlight = result.highlights.single;
      expect(highlight.character, '😀');
      expect(highlight.codePoint, 0x1F600);
      expect(highlight.range, Range(1, 2, 1, 4));
      expect(highlight.startOffset, 1);
      expect(highlight.endOffset, 3);
      expect(highlight.length, 2);
    });

    test('control characters outside the basic set are non-basic ASCII', () {
      // DEL (U+007F) and VT (U+000B) are not basic ASCII; upstream highlights
      // them from the non-basic regex.
      final UnicodeHighlightsResult result = _scan(
        'a\u007Fb\u000Bc',
        options: nonBasic,
      );
      expect(_positions(result), <String>['1:2-3', '1:4-5']);
      expect(_kinds(result), <String>['nonBasicAscii', 'nonBasicAscii']);
      expect(result.highlights[0].codePoint, 0x7F);
      expect(result.highlights[1].codePoint, 0x0B);
    });

    test('nonBasicASCII takes precedence over invisible/ambiguous reasons', () {
      final UnicodeHighlightsResult result = _scan(
        'a\u200Bb\u00A0\u0430',
        options: nonBasic,
      );
      expect(_positions(result), <String>['1:2-3', '1:4-5', '1:5-6']);
      expect(_kinds(result), <String>[
        'nonBasicAscii',
        'nonBasicAscii',
        'nonBasicAscii',
      ]);
      expect(result.invisibleCharacterCount, 0);
      expect(result.ambiguousCharacterCount, 0);
      expect(result.nonBasicAsciiCharacterCount, 3);
    });

    test('allowedCharacters exempts non-basic ASCII characters', () {
      expect(
        _positions(
          _scan(
            'café中',
            options: const UnicodeHighlightOptions(
              nonBasicASCII: UnicodeHighlightToggle.enabled,
              allowedCharacters: {'é'},
            ),
          ),
        ),
        <String>['1:5-6'],
      );
      expect(
        _scan(
          'a😀b',
          options: const UnicodeHighlightOptions(
            nonBasicASCII: UnicodeHighlightToggle.enabled,
            allowedCharacters: {'😀'},
          ),
        ).isEmpty,
        isTrue,
      );
    });

    test('only the first code point of an allowed entry is significant', () {
      // Upstream: Object.keys(allowedCharacters).map(c => c.codePointAt(0)).
      expect(
        _scan(
          'café',
          options: const UnicodeHighlightOptions(
            nonBasicASCII: UnicodeHighlightToggle.enabled,
            allowedCharacters: {'éx'},
          ),
        ).isEmpty,
        isTrue,
      );
      expect(
        _positions(
          _scan(
            'café',
            options: const UnicodeHighlightOptions(
              nonBasicASCII: UnicodeHighlightToggle.enabled,
              allowedCharacters: {'xé'},
            ),
          ),
        ),
        <String>['1:4-5'],
      );
    });
  });

  group('ambiguous characters', () {
    test('Cyrillic lookalike reports the ASCII confusable and locale list', () {
      final UnicodeHighlightsResult result = _scan('а');
      expect(_positions(result), <String>['1:1-2']);
      expect(_kinds(result), <String>['ambiguous']);
      expect(result.ambiguousCharacterCount, 1);
      expect(result.invisibleCharacterCount, 0);

      final UnicodeHighlight highlight = result.highlights.single;
      expect(highlight.character, 'а');
      expect(highlight.codePoint, 0x0430);
      expect(highlight.range, Range(1, 1, 1, 2));
      final UnicodeAmbiguousReason reason = _ambiguous(highlight);
      expect(reason.confusableWith, 'a');
      expect(reason.notAmbiguousInLocales, <String>['ru']);
    });

    test('ambiguity is highlighted when the word also contains ASCII', () {
      expect(_positions(_scan('aа')), <String>['1:2-3']);
      final UnicodeHighlightsResult mixed = _scan('pривет');
      expect(_positions(mixed), <String>['1:2-3', '1:5-6']);
      expect(_kinds(mixed), <String>['ambiguous', 'ambiguous']);
      expect(mixed.ambiguousCharacterCount, 2);
      final UnicodeAmbiguousReason first = _ambiguous(mixed.highlights[0]);
      final UnicodeAmbiguousReason second = _ambiguous(mixed.highlights[1]);
      expect(first.confusableWith, 'p'); // р U+0440
      expect(first.notAmbiguousInLocales, <String>['ru']);
      expect(second.confusableWith, 'e'); // е U+0435
      expect(mixed.highlights[0].codePoint, 0x0440);
      expect(mixed.highlights[1].codePoint, 0x0435);
    });

    test('pure non-ASCII words are not highlighted (native word rule)', () {
      // All letters are non-basic; the word contains non-confusable characters
      // and no ASCII, so upstream treats it as native text and reports nothing.
      expect(_scan('привет').isEmpty, isTrue);
      expect(_scan('aéа').highlights.length, 1); // ASCII in word re-enables
      expect(_positions(_scan('aéа')), <String>['1:3-4']);
      // é is non-confusable and non-basic, а is ambiguous: no ASCII -> suppress.
      expect(_scan('éа').isEmpty, isTrue);
    });

    test('quotation marks are ambiguous with their ASCII lookalikes', () {
      final UnicodeHighlightsResult left = _scan('a\u2018b');
      expect(_positions(left), <String>['1:2-3']);
      final UnicodeAmbiguousReason leftReason = _ambiguous(
        left.highlights.single,
      );
      expect(leftReason.confusableWith, '`');
      expect(leftReason.notAmbiguousInLocales, <String>[
        'de',
        'es',
        'it',
        'ko',
        'tr',
        'zh-hans',
        'zh-hant',
      ]);

      final UnicodeHighlightsResult right = _scan('a\u2019b');
      expect(_positions(right), <String>['1:2-3']);
      final UnicodeAmbiguousReason rightReason = _ambiguous(
        right.highlights.single,
      );
      expect(rightReason.confusableWith, '`');
      // U+2019 only exists in the `_default` bucket: every recognised locale
      // makes it unambiguous.
      expect(rightReason.notAmbiguousInLocales, _allAmbiguousLocales);
    });

    test('common-table characters stay ambiguous in every locale', () {
      // Fullwidth small a U+FF41 is in `_common` (always merged).
      final UnicodeHighlightsResult result = _scan('ａ');
      expect(_positions(result), <String>['1:1-2']);
      final UnicodeAmbiguousReason reason = _ambiguous(
        result.highlights.single,
      );
      expect(reason.confusableWith, 'a');
      expect(reason.notAmbiguousInLocales, isEmpty);

      final UnicodeHighlightsResult greek = _scan('α');
      expect(_positions(greek), <String>['1:1-2']);
      expect(_ambiguous(greek.highlights.single).confusableWith, 'a');
      expect(
        _ambiguous(greek.highlights.single).notAmbiguousInLocales,
        isEmpty,
      );
    });

    test('astral confusables cover the full surrogate pair once', () {
      final UnicodeHighlightsResult afterAscii = _scan('a𝐚');
      expect(_positions(afterAscii), <String>['1:2-4']);
      final UnicodeHighlight highlight = afterAscii.highlights.single;
      expect(highlight.character, '𝐚');
      expect(highlight.codePoint, 0x1D41A);
      expect(highlight.range, Range(1, 2, 1, 4));
      expect(highlight.startOffset, 1);
      expect(highlight.endOffset, 3);
      expect(highlight.length, 2);
      final UnicodeAmbiguousReason reason = _ambiguous(highlight);
      expect(reason.confusableWith, 'a');
      expect(reason.notAmbiguousInLocales, isEmpty);

      final UnicodeHighlightsResult alone = _scan('𝐚');
      expect(_positions(alone), <String>['1:1-3']);
      expect(alone.highlights.single.startOffset, 0);
      expect(alone.highlights.single.endOffset, 2);
    });

    test('invisible wins over ambiguous when both options are enabled', () {
      // NBSP is both invisible (flattened invisible data) and ambiguous
      // (confusable with space in `_default`).  Invisible is checked first.
      final UnicodeHighlightsResult both = _scan('a\u00A0b');
      expect(_positions(both), <String>['1:2-3']);
      expect(_kinds(both), <String>['invisible']);

      final UnicodeHighlightsResult ambiguousOnly = _scan(
        'a\u00A0b',
        options: const UnicodeHighlightOptions(invisibleCharacters: false),
      );
      expect(_positions(ambiguousOnly), <String>['1:2-3']);
      expect(_kinds(ambiguousOnly), <String>['ambiguous']);
      final UnicodeAmbiguousReason reason = _ambiguous(
        ambiguousOnly.highlights.single,
      );
      expect(reason.confusableWith, ' ');
      expect(reason.notAmbiguousInLocales, <String>[
        'cs',
        'de',
        'es',
        'fr',
        'ja',
        'ko',
        'pl',
        'pt-BR',
        'ru',
        'zh-hant',
      ]);
    });
  });

  group('word context (upstream getWordAtText integration)', () {
    test('word boundary: a word ending at the candidate gives no context', () {
      // NBSP is whitespace, so the word "é" ends exactly at the candidate and
      // is discarded; the invisible check still fires.
      expect(_positions(_scan('é\u00A0')), <String>['1:2-3']);
      expect(_kinds(_scan('é\u00A0')), <String>['invisible']);

      // ZWSP is a word character: "é\u200B" is one native word with a
      // non-confusable non-basic character and no ASCII -> suppressed.
      expect(_scan('é\u200B').isEmpty, isTrue);

      // Start of word behaves the same way.
      expect(_scan('\u200Bé').isEmpty, isTrue);
      expect(_positions(_scan('\u200Ba')), <String>['1:1-2']);
      expect(_positions(_scan('a\u200B')), <String>['1:2-3']);
    });

    test('separators and mixed words', () {
      // `-` is not part of the default word regex, so the ZWSP has no word.
      expect(_positions(_scan('-\u200B')), <String>['1:2-3']);
      expect(_positions(_scan('-a\u200B')), <String>['1:3-4']);
      expect(_scan('a\u200Bb').highlights.length, 1);
      expect(_scan('a\u200Db').highlights.length, 1);
    });

    test('emoji ZWJ sequences are suppressed by the native word rule', () {
      // Upstream's TODO: emojis are not special-cased; the ZWJ sits in a word
      // with non-confusable non-basic characters and no ASCII, so nothing is
      // highlighted under the default options.
      expect(_scan('👨\u200D👩').isEmpty, isTrue);
      expect(_scan('👩\u200D💻').isEmpty, isTrue);
    });

    test('word context is line-local', () {
      // The ASCII on line 1 does not rescue the Cyrillic word on line 2.
      expect(_positions(_scan('a\nа')), <String>['2:1-2']);
      // A separator breaks the word on the same line.
      expect(_positions(_scan('a а')), <String>['1:3-4']);
    });
  });

  group('allowedCharacters', () {
    test('exempts ambiguous, invisible and non-basic ASCII characters', () {
      expect(
        _scan(
          'aа',
          options: const UnicodeHighlightOptions(allowedCharacters: {'а'}),
        ).isEmpty,
        isTrue,
      );
      expect(
        _scan(
          'a\u200Bb',
          options: const UnicodeHighlightOptions(allowedCharacters: {'\u200B'}),
        ).isEmpty,
        isTrue,
      );
      expect(
        _scan(
          'a\u00A0b',
          options: const UnicodeHighlightOptions(allowedCharacters: {'\u00A0'}),
        ).isEmpty,
        isTrue,
      );
      expect(
        _scan(
          'a𝐚',
          options: const UnicodeHighlightOptions(allowedCharacters: {'𝐚'}),
        ).isEmpty,
        isTrue,
      );
    });

    test('allowed check happens before nonBasicASCII', () {
      expect(
        _positions(
          _scan(
            'café中',
            options: const UnicodeHighlightOptions(
              nonBasicASCII: UnicodeHighlightToggle.enabled,
              allowedCharacters: {'é'},
            ),
          ),
        ),
        <String>['1:5-6'],
      );
    });
  });

  group('allowedLocales', () {
    test('Cyrillic а is native only in ru; intersection across locales', () {
      expect(_positions(_scan('а')), <String>['1:1-2']);
      expect(
        _scan(
          'а',
          options: const UnicodeHighlightOptions(allowedLocales: {'ru'}),
        ).isEmpty,
        isTrue,
      );
      expect(
        _positions(
          _scan(
            'а',
            options: const UnicodeHighlightOptions(allowedLocales: {'de'}),
          ),
        ),
        <String>['1:1-2'],
      );
      expect(
        _scan(
          'а',
          options: const UnicodeHighlightOptions(allowedLocales: {'ru', 'de'}),
        ).isEmpty,
        isTrue,
      );
      // Unknown locale names are ignored; with no recognised locale upstream
      // falls back to `_default`, which still marks Cyrillic as ambiguous.
      expect(
        _positions(
          _scan(
            'а',
            options: const UnicodeHighlightOptions(allowedLocales: {'en-US'}),
          ),
        ),
        <String>['1:1-2'],
      );
    });

    test('left single quote is native in de/es/it/ko/tr/zh-hans/zh-hant', () {
      expect(_positions(_scan('a\u2018b')), <String>['1:2-3']);
      for (final String locale in <String>[
        'de',
        'es',
        'it',
        'ko',
        'tr',
        'zh-hans',
        'zh-hant',
      ]) {
        expect(
          _scan(
            'a\u2018b',
            options: UnicodeHighlightOptions(allowedLocales: {locale}),
          ).isEmpty,
          isTrue,
          reason: 'U+2018 should be allowed in $locale',
        );
      }
      for (final String locale in <String>[
        'cs',
        'fr',
        'ja',
        'pl',
        'pt-BR',
        'qps-ploc',
        'ru',
      ]) {
        expect(
          _positions(
            _scan(
              'a\u2018b',
              options: UnicodeHighlightOptions(allowedLocales: {locale}),
            ),
          ),
          <String>['1:2-3'],
          reason: 'U+2018 should stay ambiguous in $locale',
        );
      }
      // Intersection of ru (has U+2018) and de (lacks U+2018) clears it.
      expect(
        _scan(
          'a\u2018b',
          options: const UnicodeHighlightOptions(allowedLocales: {'ru', 'de'}),
        ).isEmpty,
        isTrue,
      );
    });

    test('right single quote is cleared by every recognised locale', () {
      expect(_positions(_scan('a\u2019b')), <String>['1:2-3']);
      for (final String locale in _allAmbiguousLocales) {
        expect(
          _scan(
            'a\u2019b',
            options: UnicodeHighlightOptions(allowedLocales: {locale}),
          ).isEmpty,
          isTrue,
          reason: 'U+2019 is `_default`-only and should be allowed in $locale',
        );
      }
      // Still ambiguous through the `_default` fallback.
      expect(
        _positions(
          _scan(
            'a\u2019b',
            options: const UnicodeHighlightOptions(allowedLocales: {'en-US'}),
          ),
        ),
        <String>['1:2-3'],
      );
    });

    test('common-table characters ignore allowedLocales', () {
      for (final Set<String> locales in <Set<String>>[
        <String>{},
        <String>{'ru'},
        <String>{'de'},
        <String>{'en-US'},
        <String>{'ru', 'de'},
      ]) {
        expect(
          _positions(
            _scan(
              'ａ',
              options: UnicodeHighlightOptions(allowedLocales: locales),
            ),
          ),
          <String>['1:1-2'],
          reason: 'common U+FF41 stays ambiguous for $locales',
        );
      }
    });

    test('_os and _vscode placeholders resolve through the service', () {
      // Defaults are allowedLocales {_os, _vscode}; without injected locales
      // they are dropped and the `_default` fallback applies.
      expect(_positions(_scan('a\u2018b')), <String>['1:2-3']);
      expect(_scan('a\u2018b', osLocale: 'de').isEmpty, isTrue);
      expect(_positions(_scan('a\u2018b', osLocale: 'ru')), <String>['1:2-3']);
      expect(_scan('a\u2018b', vscodeLocale: 'de').isEmpty, isTrue);
      expect(_positions(_scan('a\u2018b', vscodeLocale: 'ru')), <String>[
        '1:2-3',
      ]);
      // Both resolved: {ru, de} intersect to "unambiguous".
      expect(
        _scan('a\u2018b', osLocale: 'ru', vscodeLocale: 'de').isEmpty,
        isTrue,
      );
      // Only the selected placeholders are resolved.
      expect(
        _scan(
          'a\u2018b',
          options: const UnicodeHighlightOptions(allowedLocales: {'_os'}),
          osLocale: 'de',
        ).isEmpty,
        isTrue,
      );
      expect(
        _scan(
          'a\u2018b',
          options: const UnicodeHighlightOptions(allowedLocales: {'_os'}),
        ).highlights.length,
        1,
      );
      expect(
        _scan(
          'a\u2018b',
          options: const UnicodeHighlightOptions(allowedLocales: {'_vscode'}),
          vscodeLocale: 'de',
        ).isEmpty,
        isTrue,
      );

      final UnicodeHighlighter service = _service();
      expect(service.resolvedOptions.allowedLocales, isEmpty);
      service.osLocale = 'de';
      expect(service.resolvedOptions.allowedLocales, <String>['de']);
      expect(service.highlightTarget(_Lines('a\u2018b')).isEmpty, isTrue);
    });

    test('notAmbiguousInLocales mirrors upstream hover data', () {
      final UnicodeHighlighter service = _service();
      UnicodeAmbiguousReason reasonOf(String character) {
        final UnicodeHighlightReason? reason = service.highlightReason(
          character,
        );
        expect(reason, isA<UnicodeAmbiguousReason>());
        return reason! as UnicodeAmbiguousReason;
      }

      expect(reasonOf('а').notAmbiguousInLocales, <String>['ru']);
      expect(reasonOf('‘').notAmbiguousInLocales, <String>[
        'de',
        'es',
        'it',
        'ko',
        'tr',
        'zh-hans',
        'zh-hant',
      ]);
      expect(reasonOf('’').notAmbiguousInLocales, _allAmbiguousLocales);
      expect(reasonOf('ａ').notAmbiguousInLocales, isEmpty);
      expect(reasonOf('α').notAmbiguousInLocales, isEmpty);
      expect(reasonOf('，').notAmbiguousInLocales, <String>[
        'zh-hans',
        'zh-hant',
      ]);
    });
  });

  group('toggles and service configuration', () {
    test('default resolution matches upstream resolveOptions', () {
      final ResolvedUnicodeHighlightOptions trusted =
          const UnicodeHighlightOptions().resolve();
      expect(trusted.nonBasicASCII, isFalse);
      expect(trusted.invisibleCharacters, isTrue);
      expect(trusted.ambiguousCharacters, isTrue);
      expect(trusted.includeComments, isFalse);
      expect(trusted.includeStrings, isTrue);
      expect(trusted.isEnabled, isTrue);
      expect(trusted.isDisabled, isFalse);
      expect(trusted.allowedCodePoints, isEmpty);
      expect(trusted.allowedLocales, isEmpty);
      expect(trusted.severity, UnicodeHighlightSeverity.warning);

      // Untrusted workspace: `inUntrustedWorkspace` resolves to true for
      // nonBasicASCII and includeComments; includeStrings stays true.
      final ResolvedUnicodeHighlightOptions untrusted =
          const UnicodeHighlightOptions().resolve(workspaceTrusted: false);
      expect(untrusted.nonBasicASCII, isTrue);
      expect(untrusted.invisibleCharacters, isTrue);
      expect(untrusted.ambiguousCharacters, isTrue);
      expect(untrusted.includeComments, isTrue);
      expect(untrusted.includeStrings, isTrue);
    });

    test(
      'trusted workspace uses default highlighting; untrusted widens it',
      () {
        expect(_scan('café').isEmpty, isTrue);
        final UnicodeHighlightsResult untrusted = _scan(
          'café',
          workspaceTrusted: false,
        );
        expect(_positions(untrusted), <String>['1:4-5']);
        expect(_kinds(untrusted), <String>['nonBasicAscii']);

        // In untrusted workspaces every non-ASCII character is non-basic; the
        // ambiguous/invisible priority only applies when nonBasicASCII is off.
        final UnicodeHighlightsResult all = _scan(
          'a\u200Bа',
          workspaceTrusted: false,
        );
        expect(_positions(all), <String>['1:2-3', '1:3-4']);
        expect(_kinds(all), <String>['nonBasicAscii', 'nonBasicAscii']);
        expect(all.nonBasicAsciiCharacterCount, 2);
        expect(all.invisibleCharacterCount, 0);
        expect(all.ambiguousCharacterCount, 0);
      },
    );

    test('feature is disabled when all three highlight kinds are off', () {
      const UnicodeHighlightOptions disabled = UnicodeHighlightOptions(
        nonBasicASCII: UnicodeHighlightToggle.disabled,
        invisibleCharacters: false,
        ambiguousCharacters: false,
      );
      final UnicodeHighlighter service = _service(options: disabled);
      expect(service.isEnabled, isFalse);
      expect(service.isDisabled, isTrue);
      expect(service.resolvedOptions.isEnabled, isFalse);
      expect(_scan('a\u200Bа', options: disabled).isEmpty, isTrue);
      expect(
        _scan('café', options: disabled, workspaceTrusted: false).isEmpty,
        isTrue,
      );
      expect(service.highlightReason('а'), isNull);
      expect(
        _service(options: disabled, workspaceTrusted: false).isEnabled,
        isFalse,
      );

      // includeComments/includeStrings alone never enable the feature.
      const UnicodeHighlightOptions includeOnly = UnicodeHighlightOptions(
        nonBasicASCII: UnicodeHighlightToggle.disabled,
        invisibleCharacters: false,
        ambiguousCharacters: false,
        includeComments: UnicodeHighlightToggle.enabled,
        includeStrings: UnicodeHighlightToggle.enabled,
      );
      expect(_service(options: includeOnly).isEnabled, isFalse);
      expect(_scan('a\u200Bа', options: includeOnly).isEmpty, isTrue);
    });

    test('each highlight kind can be toggled independently', () {
      const UnicodeHighlightOptions onlyInvisible = UnicodeHighlightOptions(
        nonBasicASCII: UnicodeHighlightToggle.disabled,
        ambiguousCharacters: false,
      );
      expect(_positions(_scan('a\u200Bа', options: onlyInvisible)), <String>[
        '1:2-3',
      ]);
      expect(_kinds(_scan('a\u200Bа', options: onlyInvisible)), <String>[
        'invisible',
      ]);

      const UnicodeHighlightOptions onlyAmbiguous = UnicodeHighlightOptions(
        nonBasicASCII: UnicodeHighlightToggle.disabled,
        invisibleCharacters: false,
      );
      expect(_positions(_scan('a\u200Bа', options: onlyAmbiguous)), <String>[
        '1:3-4',
      ]);
      expect(_kinds(_scan('a\u200Bа', options: onlyAmbiguous)), <String>[
        'ambiguous',
      ]);

      const UnicodeHighlightOptions onlyNonBasic = UnicodeHighlightOptions(
        nonBasicASCII: UnicodeHighlightToggle.enabled,
        invisibleCharacters: false,
        ambiguousCharacters: false,
      );
      expect(_positions(_scan('a\u200Bа', options: onlyNonBasic)), <String>[
        '1:2-3',
        '1:3-4',
      ]);
      expect(_kinds(_scan('a\u200Bа', options: onlyNonBasic)), <String>[
        'nonBasicAscii',
        'nonBasicAscii',
      ]);
    });

    test(
      'disabling invisible or ambiguous falls through to the next check',
      () {
        // NBSP stays ambiguous when invisible highlighting is off.
        expect(
          _kinds(
            _scan(
              'a\u00A0b',
              options: const UnicodeHighlightOptions(
                invisibleCharacters: false,
              ),
            ),
          ),
          <String>['ambiguous'],
        );
        expect(
          _scan(
            'aа',
            options: const UnicodeHighlightOptions(ambiguousCharacters: false),
          ).isEmpty,
          isTrue,
        );
        expect(
          _scan(
            'a\u200Bb',
            options: const UnicodeHighlightOptions(invisibleCharacters: false),
          ).isEmpty,
          isTrue,
        );
      },
    );

    test('service options, trust and locale setters invalidate resolution', () {
      final UnicodeHighlighter service = UnicodeHighlighter();
      expect(service.isEnabled, isTrue);
      expect(service.highlightTarget(_Lines('a\u200Bа')).highlights.length, 2);

      service.options = const UnicodeHighlightOptions(
        nonBasicASCII: UnicodeHighlightToggle.disabled,
        invisibleCharacters: false,
        ambiguousCharacters: false,
      );
      expect(service.isEnabled, isFalse);
      expect(service.highlightTarget(_Lines('a\u200Bа')).isEmpty, isTrue);

      service.options = const UnicodeHighlightOptions();
      expect(service.isEnabled, isTrue);
      expect(service.highlightTarget(_Lines('café')).isEmpty, isTrue);

      service.workspaceTrusted = false;
      expect(service.resolvedOptions.nonBasicASCII, isTrue);
      expect(_positions(service.highlightTarget(_Lines('café'))), <String>[
        '1:4-5',
      ]);

      service.workspaceTrusted = true;
      expect(service.highlightTarget(_Lines('café')).isEmpty, isTrue);

      service.options = const UnicodeHighlightOptions(
        allowedLocales: {'_vscode'},
      );
      service.vscodeLocale = 'de';
      expect(service.highlightTarget(_Lines('a\u2018b')).isEmpty, isTrue);
    });

    test('fromConfig reads the options_registry default value shape', () {
      // Exactly the defaultValue of the `unicodeHighlight` option in
      // lib/src/monaco/controller/options_registry.dart.
      const Map<String, Object?> registryDefault = <String, Object?>{
        'nonBasicASCII': 'inUntrustedWorkspace',
        'invisibleCharacters': true,
        'ambiguousCharacters': true,
        'includeComments': 'inUntrustedWorkspace',
        'includeStrings': true,
        'allowedCharacters': <String, Object?>{},
        'allowedLocales': <String, Object?>{'_os': true, '_vscode': true},
      };
      final UnicodeHighlightOptions options =
          UnicodeHighlightOptions.fromConfig(registryDefault);
      expect(
        options.nonBasicASCII,
        UnicodeHighlightToggle.inUntrustedWorkspace,
      );
      expect(options.invisibleCharacters, isTrue);
      expect(options.ambiguousCharacters, isTrue);
      expect(
        options.includeComments,
        UnicodeHighlightToggle.inUntrustedWorkspace,
      );
      expect(options.includeStrings, UnicodeHighlightToggle.enabled);
      expect(options.allowedCharacters, isEmpty);
      expect(options.allowedLocales, <String>{'_os', '_vscode'});
      expect(options.severity, UnicodeHighlightSeverity.warning);

      final ResolvedUnicodeHighlightOptions trusted = options.resolve();
      expect(trusted.nonBasicASCII, isFalse);
      expect(trusted.includeComments, isFalse);
      expect(trusted.includeStrings, isTrue);

      final ResolvedUnicodeHighlightOptions untrusted = options.resolve(
        workspaceTrusted: false,
      );
      expect(untrusted.nonBasicASCII, isTrue);
      expect(untrusted.includeComments, isTrue);
      expect(untrusted.includeStrings, isTrue);

      // The parser is semantics-preserving: the raw config layer and the
      // default constructor resolve identically.
      final ResolvedUnicodeHighlightOptions ctorTrusted =
          const UnicodeHighlightOptions().resolve();
      expect(trusted.nonBasicASCII, ctorTrusted.nonBasicASCII);
      expect(trusted.invisibleCharacters, ctorTrusted.invisibleCharacters);
      expect(trusted.ambiguousCharacters, ctorTrusted.ambiguousCharacters);
      expect(trusted.includeComments, ctorTrusted.includeComments);
      expect(trusted.includeStrings, ctorTrusted.includeStrings);
    });

    test('fromConfig reads explicit values, keys and severity', () {
      final UnicodeHighlightOptions options =
          UnicodeHighlightOptions.fromConfig(const <String, Object?>{
            'nonBasicASCII': true,
            'invisibleCharacters': false,
            'ambiguousCharacters': false,
            'includeComments': false,
            'includeStrings': 'inUntrustedWorkspace',
            // Upstream validateBooleanMap (editorOptions.ts:4579-4589) keeps
            // only `value === true` entries before Object.keys is read.
            'allowedCharacters': <String, Object?>{'а': true, 'é': false},
            'allowedLocales': <String, Object?>{'ru': true, '_os': false},
            'severity': 'error',
          });
      expect(options.nonBasicASCII, UnicodeHighlightToggle.enabled);
      expect(options.invisibleCharacters, isFalse);
      expect(options.ambiguousCharacters, isFalse);
      expect(options.includeComments, UnicodeHighlightToggle.disabled);
      expect(
        options.includeStrings,
        UnicodeHighlightToggle.inUntrustedWorkspace,
      );
      expect(options.allowedCharacters, <String>{'а'});
      expect(options.allowedLocales, <String>{'ru'});
      expect(options.severity, UnicodeHighlightSeverity.error);

      expect(options.resolve().includeStrings, isFalse);
      expect(options.resolve(workspaceTrusted: false).includeStrings, isTrue);
      expect(options.resolve(osLocale: 'de').allowedLocales, <String>['ru']);
      expect(options.resolve().allowedCodePoints, <int>{0x0430});

      // The parsed options drive highlighting and severity: 'а' is allowed
      // while 'é' (value false) is not, so non-basic ASCII flags 'é'.
      final UnicodeHighlightsResult result = _scan('aа', options: options);
      expect(result.highlights, isEmpty);
      final UnicodeHighlightsResult rejectedFalse = _scan(
        'aé',
        options: options,
      );
      expect(
        rejectedFalse.highlights.map((UnicodeHighlight h) => h.codePoint),
        <int>[0xE9],
        reason: 'é has allowedCharacters value false, so it is highlighted',
      );

      final UnicodeHighlightsResult severity = _scan(
        'aа',
        options: UnicodeHighlightOptions.fromConfig(const <String, Object?>{
          'severity': 'info',
        }),
      );
      expect(
        severity.highlights.single.severity,
        UnicodeHighlightSeverity.info,
      );
      expect(severity.highlights.single.codePoint, 0x0430);
    });

    test(
      'fromConfig falls back to defaults for missing or malformed values',
      () {
        final UnicodeHighlightOptions options =
            UnicodeHighlightOptions.fromConfig(const <String, Object?>{
              'nonBasicASCII': 'bogus',
              'invisibleCharacters': 'yes',
              'ambiguousCharacters': null,
              'includeComments': 42,
              'includeStrings': null,
              'allowedCharacters': 'not-a-map',
              'allowedLocales': 42,
              'severity': 'catastrophic',
            });
        expect(
          options.nonBasicASCII,
          UnicodeHighlightToggle.inUntrustedWorkspace,
        );
        expect(options.invisibleCharacters, isTrue);
        expect(options.ambiguousCharacters, isTrue);
        expect(
          options.includeComments,
          UnicodeHighlightToggle.inUntrustedWorkspace,
        );
        expect(options.includeStrings, UnicodeHighlightToggle.enabled);
        expect(options.allowedCharacters, isEmpty);
        expect(options.allowedLocales, <String>{'_os', '_vscode'});
        expect(options.severity, UnicodeHighlightSeverity.warning);

        // An absent map keeps the empty allowedCharacters default.
        final UnicodeHighlightOptions partial =
            UnicodeHighlightOptions.fromConfig(const <String, Object?>{
              'nonBasicASCII': false,
            });
        expect(partial.nonBasicASCII, UnicodeHighlightToggle.disabled);
        expect(partial.allowedCharacters, isEmpty);
        expect(partial.allowedLocales, <String>{'_os', '_vscode'});
      },
    );
  });

  group('reasons, severity and result model', () {
    test('highlightReason mirrors computeUnicodeHighlightReason', () {
      final UnicodeHighlighter service = _service();
      expect(service.highlightReason('а'), isA<UnicodeAmbiguousReason>());
      expect(service.highlightReason('ａ'), isA<UnicodeAmbiguousReason>());
      expect(service.highlightReason('‘'), isA<UnicodeAmbiguousReason>());
      expect(service.highlightReason('’'), isA<UnicodeAmbiguousReason>());
      expect(service.highlightReason('\u200B'), isA<UnicodeInvisibleReason>());
      expect(service.highlightReason('\u00A0'), isA<UnicodeInvisibleReason>());
      expect(service.highlightReason('\u202E'), isA<UnicodeInvisibleReason>());
      expect(service.highlightReason('é'), isNull);
      expect(service.highlightReason('a'), isNull);
      expect(service.highlightReason('中'), isNull);
      expect(service.highlightReason('😀'), isNull);
      expect(service.highlightReason(''), isNull);
    });

    test('highlightReason respects options and trust', () {
      expect(
        _service(
          options: const UnicodeHighlightOptions(
            allowedCharacters: {'а', '\u200B'},
          ),
        ).highlightReason('а'),
        isNull,
      );
      expect(
        _service(
          options: const UnicodeHighlightOptions(allowedCharacters: {'\u200B'}),
        ).highlightReason('\u200B'),
        isNull,
      );
      expect(
        _service(options: const UnicodeHighlightOptions(allowedLocales: {'ru'}))
            .highlightReason('а'),
        isNull,
      );
      expect(
        _service(
          options: const UnicodeHighlightOptions(
            nonBasicASCII: UnicodeHighlightToggle.enabled,
          ),
        ).highlightReason('\u200B'),
        isA<UnicodeNonBasicAsciiReason>(),
      );
      expect(
        _service(workspaceTrusted: false).highlightReason('é'),
        isA<UnicodeNonBasicAsciiReason>(),
      );
      expect(
        _service(
          options: const UnicodeHighlightOptions(
            nonBasicASCII: UnicodeHighlightToggle.enabled,
            allowedCharacters: {'é'},
          ),
        ).highlightReason('é'),
        isNull,
      );
    });

    test('severity defaults to warning and is configurable', () {
      expect(
        _scan('a\u200Bb').highlights.single.severity,
        UnicodeHighlightSeverity.warning,
      );
      expect(
        _scan(
          'a\u200Bb',
          options: const UnicodeHighlightOptions(
            severity: UnicodeHighlightSeverity.error,
          ),
        ).highlights.single.severity,
        UnicodeHighlightSeverity.error,
      );
      expect(
        _scan(
          'aа',
          options: const UnicodeHighlightOptions(
            severity: UnicodeHighlightSeverity.hint,
          ),
        ).highlights.single.severity,
        UnicodeHighlightSeverity.hint,
      );
    });

    test('result exposes highlights, ranges and reason counters', () {
      final UnicodeHighlightsResult result = _scan('a\u200Bа');
      expect(result.highlights.length, 2);
      expect(result.ranges, <Range>[Range(1, 2, 1, 3), Range(1, 3, 1, 4)]);
      expect(result.hasHighlights, isTrue);
      expect(result.isEmpty, isFalse);
      expect(result.invisibleCharacterCount, 1);
      expect(result.ambiguousCharacterCount, 1);
      expect(result.nonBasicAsciiCharacterCount, 0);
      expect(result.totalCharacterCount, 2);
      expect(result.hasMore, isFalse);
      expect(_kinds(result), <String>['invisible', 'ambiguous']);
    });

    test(
      'upstream test #168068: NBSPs are invisible, å is not highlighted',
      () {
        final UnicodeHighlightsResult result = _scan(
          '\n\tFor\u00A0å\u00A0gi\u00A0et\u00A0eksempel\n',
        );
        expect(_positions(result), <String>[
          '2:5-6',
          '2:7-8',
          '2:10-11',
          '2:13-14',
        ]);
        expect(_kinds(result), everyElement('invisible'));
        expect(result.ambiguousCharacterCount, 0);
        expect(result.invisibleCharacterCount, 4);
        expect(result.nonBasicAsciiCharacterCount, 0);
        expect(result.hasMore, isFalse);
      },
    );
  });

  group('ranges, offsets and surrogate pairs', () {
    test('multi-line offsets on a target assume LF separators', () {
      final UnicodeHighlightsResult result = _scan('a\u200Bb\nc\u200Bd');
      expect(_positions(result), <String>['1:2-3', '2:2-3']);
      expect(
        result.highlights
            .map((UnicodeHighlight h) => '${h.startOffset}-${h.endOffset}')
            .toList(),
        <String>['1-2', '5-6'],
      );
    });

    test('range scans full lines and clamps lines outside the document', () {
      // Columns of the range are ignored, like upstream's line loop.
      final UnicodeHighlightsResult line2 = _scan(
        'a\u200Bb\nc\u200Bd',
        range: Range(2, 1, 2, 2),
      );
      expect(_positions(line2), <String>['2:2-3']);
      expect(line2.highlights.single.startOffset, 5);
      expect(line2.highlights.single.endOffset, 6);
      expect(line2.invisibleCharacterCount, 1);

      // endLine beyond the document is clamped to the last line.
      final UnicodeHighlightsResult clamped = _scan(
        'a\u200Bb\nc\u200Bd',
        range: Range(2, 1, 99, 1),
      );
      expect(_positions(clamped), <String>['2:2-3']);

      // A range starting past the document yields nothing.
      expect(
        _scan('a\u200Bb\nc\u200Bd', range: Range(5, 1, 6, 1)).isEmpty,
        isTrue,
      );
    });

    test('Document highlighting uses getOffsetAt (LF and CRLF)', () {
      final Document lf = Document.create('a\u200Bb\nc\u200Bd');
      final UnicodeHighlightsResult lfResult = _service().highlight(lf);
      expect(_positions(lfResult), <String>['1:2-3', '2:2-3']);
      expect(
        lfResult.highlights
            .map((UnicodeHighlight h) => '${h.startOffset}-${h.endOffset}')
            .toList(),
        <String>['1-2', '5-6'],
      );
      for (final UnicodeHighlight h in lfResult.highlights) {
        expect(
          h.startOffset,
          lf.getOffsetAt(h.range.startLineNumber, h.range.startColumn),
        );
        expect(
          h.endOffset,
          lf.getOffsetAt(h.range.endLineNumber, h.range.endColumn),
        );
      }

      final UnicodeHighlightsResult lfRange = _service().highlight(
        lf,
        range: Range(2, 1, 2, 2),
      );
      expect(_positions(lfRange), <String>['2:2-3']);
      expect(lfRange.highlights.single.startOffset, 5);
      expect(lfRange.highlights.single.endOffset, 6);

      final Document crlf = Document.create('a\u200Bb\r\nc\u200Bd');
      final UnicodeHighlightsResult crlfResult = _service().highlight(crlf);
      expect(_positions(crlfResult), <String>['1:2-3', '2:2-3']);
      expect(
        crlfResult.highlights
            .map((UnicodeHighlight h) => '${h.startOffset}-${h.endOffset}')
            .toList(),
        <String>['1-2', '6-7'],
      );
      for (final UnicodeHighlight h in crlfResult.highlights) {
        expect(
          h.startOffset,
          crlf.getOffsetAt(h.range.startLineNumber, h.range.startColumn),
        );
        expect(
          h.endOffset,
          crlf.getOffsetAt(h.range.endLineNumber, h.range.endColumn),
        );
      }
    });

    test('DocumentUnicodeCharacterSearcherTarget adapts a Document', () {
      final Document document = Document.create('a\u200Bb\nc\u200Bd');
      final DocumentUnicodeCharacterSearcherTarget target =
          DocumentUnicodeCharacterSearcherTarget(document);
      expect(target.getLineCount(), 2);
      expect(target.getLineContent(1), 'a\u200Bb');

      // Without offsetAt the static computation assumes LF separators.
      final UnicodeHighlightsResult result =
          UnicodeTextModelHighlighter.computeUnicodeHighlights(
            target,
            const UnicodeHighlightOptions().resolve(),
          );
      expect(_positions(result), <String>['1:2-3', '2:2-3']);
      expect(
        result.highlights
            .map((UnicodeHighlight h) => '${h.startOffset}-${h.endOffset}')
            .toList(),
        <String>['1-2', '5-6'],
      );

      // With Document.getOffsetAt passed through, CRLF is exact.
      final Document crlf = Document.create('a\u200Bb\r\nc\u200Bd');
      final UnicodeHighlightsResult crlfResult =
          UnicodeTextModelHighlighter.computeUnicodeHighlights(
            DocumentUnicodeCharacterSearcherTarget(crlf),
            const UnicodeHighlightOptions().resolve(),
            offsetAt: crlf.getOffsetAt,
          );
      expect(
        crlfResult.highlights
            .map((UnicodeHighlight h) => '${h.startOffset}-${h.endOffset}')
            .toList(),
        <String>['1-2', '6-7'],
      );
    });

    test('surrogate-pair offsets on a multi-line Document', () {
      const UnicodeHighlightOptions nonBasic = UnicodeHighlightOptions(
        nonBasicASCII: UnicodeHighlightToggle.enabled,
      );
      final Document document = Document.create('a😀b\nc😀d');
      final UnicodeHighlightsResult result = _service(options: nonBasic)
          .highlight(document);
      expect(_positions(result), <String>['1:2-4', '2:2-4']);
      expect(
        result.highlights
            .map((UnicodeHighlight h) => '${h.startOffset}-${h.endOffset}')
            .toList(),
        <String>['1-3', '6-8'],
      );
      for (final UnicodeHighlight h in result.highlights) {
        expect(h.character, '😀');
        expect(h.codePoint, 0x1F600);
        expect(h.length, 2);
        expect(
          h.startOffset,
          document.getOffsetAt(h.range.startLineNumber, h.range.startColumn),
        );
        expect(
          h.endOffset,
          document.getOffsetAt(h.range.endLineNumber, h.range.endColumn),
        );
      }

      // A range-limited scan still reports document-relative offsets.
      final UnicodeHighlightsResult line2 = _service(options: nonBasic)
          .highlight(document, range: Range(2, 1, 2, 4));
      expect(_positions(line2), <String>['2:2-4']);
      expect(line2.highlights.single.startOffset, 6);
      expect(line2.highlights.single.endOffset, 8);
    });
  });

  group('1000-result cap (upstream MAX_RESULT_LENGTH)', () {
    test('exactly 1000 highlights are reported without hasMore', () {
      final UnicodeHighlightsResult result = _scan('\u200B' * 1000);
      expect(result.hasMore, isFalse);
      expect(result.highlights.length, 1000);
      expect(result.ranges.length, 1000);
      expect(result.invisibleCharacterCount, 1000);
      expect(_positions(result).first, '1:1-2');
      expect(_positions(result).last, '1:1000-1001');
      expect(result.highlights.last.startOffset, 999);
      expect(result.highlights.last.endOffset, 1000);
    });

    test(
      'a 1001st highlight sets hasMore, increments the counter, is omitted',
      () {
        final UnicodeHighlightsResult result = _scan('\u200B' * 1001);
        expect(result.hasMore, isTrue);
        expect(result.highlights.length, 1000);
        expect(result.ranges.length, 1000);
        // The 1001st character is counted but not reported (upstream worker
        // increments the reason counter before the MAX_RESULT_LENGTH check).
        expect(result.invisibleCharacterCount, 1001);
        expect(result.totalCharacterCount, 1001);
        expect(_positions(result).last, '1:1000-1001');
      },
    );
  });
}
