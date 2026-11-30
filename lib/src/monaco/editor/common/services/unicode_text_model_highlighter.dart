// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/services/unicodeTextModelHighlighter.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
// `IUnicodeHighlightsResult` (editorWorker.ts, pending) is carried locally.
// ---------------------------------------------------------------------------

import '../../../base/common/strings.dart' as strings;
import '../core/range.dart' show IRange, Range;
import '../core/word_helper.dart'
    show DEFAULT_WORD_REGEXP, IWordAtPosition, getWordAtText;
import '../model/text_model_search.dart' show Searcher;

/// Local carrier of `IUnicodeHighlightsResult` (source: ./editorWorker.ts).
class IUnicodeHighlightsResult {
  IUnicodeHighlightsResult(
    this.ranges,
    this.hasMore,
    this.ambiguousCharacterCount,
    this.invisibleCharacterCount,
    this.nonBasicAsciiCharacterCount,
  );

  final List<Range> ranges;
  final bool hasMore;
  final int ambiguousCharacterCount;
  final int invisibleCharacterCount;
  final int nonBasicAsciiCharacterCount;
}

/// 1:1: `const enum UnicodeHighlighterReasonKind`
class UnicodeHighlighterReasonKind {
  static const int Ambiguous = 0;
  static const int Invisible = 1;
  static const int NonBasicAscii = 2;
}

/// 1:1: `const enum SimpleHighlightReason`
class SimpleHighlightReason {
  static const int None = 0;
  static const int NonBasicASCII = 1;
  static const int Invisible = 2;
  static const int Ambiguous = 3;
}

/// 1:1: `interface IUnicodeCharacterSearcherTarget`
abstract class IUnicodeCharacterSearcherTarget {
  int getLineCount();
  String getLineContent(int lineNumber);
}

/// 1:1: `interface UnicodeHighlighterOptions`
class UnicodeHighlighterOptions {
  UnicodeHighlighterOptions({
    required this.nonBasicASCII,
    required this.ambiguousCharacters,
    required this.invisibleCharacters,
    required this.includeComments,
    required this.includeStrings,
    required this.allowedCodePoints,
    required this.allowedLocales,
  });

  final bool nonBasicASCII;
  final bool ambiguousCharacters;
  final bool invisibleCharacters;
  final bool includeComments;
  final bool includeStrings;
  final List<int> allowedCodePoints;
  final List<String> allowedLocales;
}

/// 1:1: `export class UnicodeTextModelHighlighter`
class UnicodeTextModelHighlighter {
  static IUnicodeHighlightsResult computeUnicodeHighlights(
      IUnicodeCharacterSearcherTarget model, UnicodeHighlighterOptions options,
      [IRange? range]) {
    final int startLine = range != null ? range.startLineNumber : 1;
    final int endLine = range != null ? range.endLineNumber : model.getLineCount();

    final CodePointHighlighter codePointHighlighter =
        CodePointHighlighter(options);
    final Object candidates = codePointHighlighter.getCandidateCodePoints();
    final RegExp regex;
    if (identical(candidates, 'allNonBasicAscii')) {
      regex = RegExp(r'[^\t\n\r\x20-\x7E]');
    } else {
      regex = RegExp(buildRegExpCharClassExpr(
          (candidates as Set<int>).toList()));
    }

    final Searcher searcher = Searcher(null, regex);
    final List<Range> ranges = <Range>[];
    bool hasMore = false;

    int ambiguousCharacterCount = 0;
    int invisibleCharacterCount = 0;
    int nonBasicAsciiCharacterCount = 0;

    for (int lineNumber = startLine;
        lineNumber <= endLine;
        lineNumber++) {
      final String lineContent = model.getLineContent(lineNumber);
      final int lineLength = lineContent.length;

      searcher.reset(0); // reset regex to search from the beginning
      Match? m;
      do {
        m = searcher.next(lineContent);
        if (m != null) {
          int startIndex = m.start;
          int endIndex = m.start + m.group(0)!.length;

          // Extend range to entire code point
          if (startIndex > 0) {
            final int charCodeBefore = lineContent.codeUnitAt(startIndex - 1);
            if (strings.isHighSurrogate(charCodeBefore)) {
              startIndex--;
            }
          }
          if (endIndex + 1 < lineLength) {
            final int charCodeBefore = lineContent.codeUnitAt(endIndex - 1);
            if (strings.isHighSurrogate(charCodeBefore)) {
              endIndex++;
            }
          }
          final String str = lineContent.substring(startIndex, endIndex);
          IWordAtPosition? word = getWordAtText(
              startIndex + 1, DEFAULT_WORD_REGEXP, lineContent, 0);
          if (word != null && word.endColumn <= startIndex + 1) {
            word = null; // the word does not include the problematic character
          }
          final int highlightReason = codePointHighlighter
              .shouldHighlightNonBasicASCII(str, word?.word);

          if (highlightReason != SimpleHighlightReason.None) {
            if (highlightReason == SimpleHighlightReason.Ambiguous) {
              ambiguousCharacterCount++;
            } else if (highlightReason == SimpleHighlightReason.Invisible) {
              invisibleCharacterCount++;
            } else if (highlightReason ==
                SimpleHighlightReason.NonBasicASCII) {
              nonBasicAsciiCharacterCount++;
            }

            const int MAX_RESULT_LENGTH = 1000;
            if (ranges.length >= MAX_RESULT_LENGTH) {
              hasMore = true;
              break; // break forLoop
            }
            ranges.add(
                Range(lineNumber, startIndex + 1, lineNumber, endIndex + 1));
          }
        }
      } while (m != null);
      if (hasMore) break;
    }
    return IUnicodeHighlightsResult(ranges, hasMore, ambiguousCharacterCount,
        invisibleCharacterCount, nonBasicAsciiCharacterCount);
  }

  static Object? computeUnicodeHighlightReason(
      String char, UnicodeHighlighterOptions options) {
    final CodePointHighlighter codePointHighlighter =
        CodePointHighlighter(options);
    final int reason =
        codePointHighlighter.shouldHighlightNonBasicASCII(char, null);
    switch (reason) {
      case SimpleHighlightReason.None:
        return null;
      case SimpleHighlightReason.Invisible:
        return <String, dynamic>{
          'kind': UnicodeHighlighterReasonKind.Invisible
        };
      case SimpleHighlightReason.Ambiguous:
        {
          final int codePoint = char.runes.first;
          final int primaryConfusable =
              codePointHighlighter.ambiguousCharacters
                  .getPrimaryConfusable(codePoint)!;
          final List<String> notAmbiguousInLocales = strings.AmbiguousCharacters
              .getLocales()
              .where((String l) =>
                  !strings.AmbiguousCharacters.getInstance(<String>{
                    ...options.allowedLocales,
                    l
                  }).isAmbiguous(codePoint))
              .toList();
          return <String, dynamic>{
            'kind': UnicodeHighlighterReasonKind.Ambiguous,
            'confusableWith': String.fromCharCode(primaryConfusable),
            'notAmbiguousInLocales': notAmbiguousInLocales,
          };
        }
      case SimpleHighlightReason.NonBasicASCII:
        return <String, dynamic>{
          'kind': UnicodeHighlighterReasonKind.NonBasicAscii
        };
      default:
        return null;
    }
  }
}

/// 1:1: `buildRegExpCharClassExpr`
String buildRegExpCharClassExpr(List<int> codePoints, [String? flags]) =>
    '[${strings.escapeRegExpCharacters(
        codePoints.map((int i) => String.fromCharCode(i)).join(''))}]';

/// 1:1: `class CodePointHighlighter`
class CodePointHighlighter {
  CodePointHighlighter(this.options)
      : allowedCodePoints = options.allowedCodePoints.toSet(),
        ambiguousCharacters = strings.AmbiguousCharacters.getInstance(
            options.allowedLocales.toSet());

  final UnicodeHighlighterOptions options;
  final Set<int> allowedCodePoints;
  final strings.AmbiguousCharacters ambiguousCharacters;

  /// 1:1: `getCandidateCodePoints()`
  Object getCandidateCodePoints() {
    if (options.nonBasicASCII) return 'allNonBasicAscii';
    final Set<int> set = <int>{};
    if (options.invisibleCharacters) {
      for (final int cp in strings.InvisibleCharacters.codePoints) {
        if (!_isAllowedInvisibleCharacter(String.fromCharCode(cp))) {
          set.add(cp);
        }
      }
    }
    if (options.ambiguousCharacters) {
      set.addAll(ambiguousCharacters.getConfusableCodePoints());
    }
    for (final int cp in allowedCodePoints) {
      set.remove(cp);
    }
    return set;
  }

  /// 1:1: `shouldHighlightNonBasicASCII(character, wordContext)`
  int shouldHighlightNonBasicASCII(String character, String? wordContext) {
    final int codePoint = character.runes.first;
    if (allowedCodePoints.contains(codePoint)) {
      return SimpleHighlightReason.None;
    }
    if (options.nonBasicASCII) {
      return SimpleHighlightReason.NonBasicASCII;
    }

    bool hasBasicASCIICharacters = false;
    bool hasNonConfusableNonBasicAsciiCharacter = false;
    if (wordContext != null) {
      for (int i = 0; i < wordContext.length; i++) {
        final int codePoint = wordContext.codeUnitAt(i);
        final bool isBasicASCII = strings.isBasicASCII(wordContext[i]);
        hasBasicASCIICharacters = hasBasicASCIICharacters || isBasicASCII;
        if (!isBasicASCII &&
            !ambiguousCharacters.isAmbiguous(codePoint) &&
            !strings.InvisibleCharacters.isInvisibleCharacter(codePoint)) {
          hasNonConfusableNonBasicAsciiCharacter = true;
        }
      }
    }

    if (!hasBasicASCIICharacters && hasNonConfusableNonBasicAsciiCharacter) {
      return SimpleHighlightReason.None;
    }
    if (options.invisibleCharacters) {
      if (!_isAllowedInvisibleCharacter(character) &&
          strings.InvisibleCharacters.isInvisibleCharacter(codePoint)) {
        return SimpleHighlightReason.Invisible;
      }
    }
    if (options.ambiguousCharacters) {
      if (ambiguousCharacters.isAmbiguous(codePoint)) {
        return SimpleHighlightReason.Ambiguous;
      }
    }
    return SimpleHighlightReason.None;
  }
}

/// 1:1: `isAllowedInvisibleCharacter`
bool _isAllowedInvisibleCharacter(String character) =>
    character == ' ' || character == '\n' || character == '\t';
