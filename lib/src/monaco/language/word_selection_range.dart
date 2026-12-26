// Word-based selection ranges for smart select.
//
// 1:1 reference: VS Code `bfbf12b35b9`
// `src/vs/editor/contrib/smartSelect/browser/wordSelections.ts` —
// `WordSelectionRangeProvider` (`provideSelectionRanges`,
// `_addInWordRanges`, `_addWordRanges`, `_addWhitespaceLine`) plus the
// `selectSubwords` switch (`defaults.smartSelect.selectSubwords` upstream).
//
// `model.getWordAtPosition(pos)` becomes this port's
// `getWordAtPosition(model, pos, wordPattern: ...)`. Upstream resolves the word
// with the language's `wordPattern` and falls back to `DEFAULT_WORD_REGEXP`
// (`common/core/wordHelper.ts:33-50`, built from
// `USUAL_WORD_SEPARATORS = '`~!@#$%^&*()-=+[{]}\\|;:\'",.<>/?'`); the port's
// shared default (`document_highlight.dart`'s `defaultWordPattern`) leaves
// `{`/`}` out of the separator set, which would make smart select differ from
// upstream, so [defaultSelectionWordPattern] spells the upstream definition out
// here and is used whenever the language declares no `wordPattern`.
//
// Dart difference: TS `word.charCodeAt(index)` yields NaN past the end of the
// string and every character test then compares false; `String.codeUnitAt`
// throws, so the read is guarded and out-of-range yields -1, which matches no
// lowercase letter, uppercase letter, `_` or `-`. The left anchor deliberately
// steps one character before the caret, so the guard is reached in normal use.

import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'document_highlight.dart' show WordAtPosition, getWordAtPosition;
import 'language_features.dart' show CancellationToken;
import 'selection_range.dart' show SelectionRange, SelectionRangeProvider;

/// Upstream `DEFAULT_WORD_REGEXP` (`wordHelper.ts:50`,
/// `createWordRegExp()`): the language-independent word definition smart select
/// uses when the language configuration declares no `wordPattern`.
const String defaultSelectionWordPattern =
    r'''(-?\d*\.\d\w*)|([^\`\~\!\@\#\$\%\^\&\*\(\)\-\=\+\[\{\]\}\\\|\;\:\'\"\,\.\<\>\/\?\s]+)''';

/// `_` (`CharCode.Underline`) and `-` (`CharCode.Dash`), the separators the
/// in-word scan stops at (upstream reads them from `base/common/charCode.ts`).
const int _underline = 0x5f;
const int _dash = 0x2d;

/// The word definition this provider resolves with: the language's
/// `wordPattern`, or the upstream default.
String? _resolvedWordPattern(String? wordPattern) =>
    wordPattern == null || wordPattern.isEmpty
    ? defaultSelectionWordPattern
    : wordPattern;

bool _isLowerAsciiLetter(int ch) => ch >= 0x61 && ch <= 0x7a;
bool _isUpperAsciiLetter(int ch) => ch >= 0x41 && ch <= 0x5a;

/// `word.charCodeAt(index)` with the TS "no such character" behaviour.
int _codeUnitAtOrNone(String word, int index) =>
    index >= 0 && index < word.length ? word.codeUnitAt(index) : -1;

/// 1:1: `export class WordSelectionRangeProvider implements
/// SelectionRangeProvider`.
class WordSelectionRangeProvider implements SelectionRangeProvider {
  WordSelectionRangeProvider({
    this.selectSubwords = true,
    this.wordPattern,
    this.wordPatternFlags = '',
  });

  /// Upstream constructor argument `selectSubwords = true`, wired from the
  /// `smartSelect.selectSubwords` option.
  final bool selectSubwords;

  /// The language's `wordPattern`, or `null` for the default word definition.
  final String? wordPattern;

  /// JavaScript `RegExp.prototype.flags` for [wordPattern]. Ignored when no
  /// language pattern is declared (the upstream default word definition is
  /// case-sensitive and has no flags beyond `g`).
  final String wordPatternFlags;

  /// Flags passed to [getWordAtPosition]: none for the default word
  /// definition, the configured pattern's flags otherwise.
  String get _resolvedWordPatternFlags {
    final String? pattern = wordPattern;
    return pattern == null || pattern.isEmpty ? '' : wordPatternFlags;
  }

  /// 1:1: `provideSelectionRanges(model, positions)`.
  @override
  Future<List<List<SelectionRange>>?> provideSelectionRanges(
    Document model,
    List<Position> positions,
    CancellationToken token,
  ) async {
    final List<List<SelectionRange>> result = <List<SelectionRange>>[];
    for (final Position position in positions) {
      final List<SelectionRange> bucket = <SelectionRange>[];
      result.add(bucket);
      if (selectSubwords) {
        _addInWordRanges(bucket, model, position);
      }
      _addWordRanges(bucket, model, position);
      _addWhitespaceLine(bucket, model, position);
      bucket.add(SelectionRange(range: model.getFullModelRange()));
    }
    return result;
  }

  /// 1:1: `_addInWordRanges` — the camelCase / snake_case / kebab-case hump
  /// under the position.
  void _addInWordRanges(
    List<SelectionRange> bucket,
    Document model,
    Position pos,
  ) {
    final WordAtPosition? obj = getWordAtPosition(
      model,
      pos,
      wordPattern: _resolvedWordPattern(wordPattern),
      wordPatternFlags: _resolvedWordPatternFlags,
    );
    if (obj == null) {
      return;
    }

    final String word = obj.word;
    final int startColumn = obj.startColumn;
    final int offset = pos.column - startColumn;
    int start = offset;
    int end = offset;
    int lastCh = 0;

    // LEFT anchor (start)
    for (; start >= 0; start--) {
      final int ch = _codeUnitAtOrNone(word, start);
      if ((start != offset) && (ch == _underline || ch == _dash)) {
        // foo-bar OR foo_bar
        break;
      } else if (_isLowerAsciiLetter(ch) && _isUpperAsciiLetter(lastCh)) {
        // fooBar
        break;
      }
      lastCh = ch;
    }
    start += 1;

    // RIGHT anchor (end)
    for (; end < word.length; end++) {
      final int ch = word.codeUnitAt(end);
      if (_isUpperAsciiLetter(ch) && _isLowerAsciiLetter(lastCh)) {
        // fooBar
        break;
      } else if (ch == _underline || ch == _dash) {
        // foo-bar OR foo_bar
        break;
      }
      lastCh = ch;
    }

    if (start < end) {
      bucket.add(
        SelectionRange(
          range: Range(
            pos.lineNumber,
            startColumn + start,
            pos.lineNumber,
            startColumn + end,
          ),
        ),
      );
    }
  }

  /// 1:1: `_addWordRanges` — the whole word under the position.
  void _addWordRanges(
    List<SelectionRange> bucket,
    Document model,
    Position pos,
  ) {
    final WordAtPosition? word = getWordAtPosition(
      model,
      pos,
      wordPattern: _resolvedWordPattern(wordPattern),
      wordPatternFlags: _resolvedWordPatternFlags,
    );
    if (word != null) {
      bucket.add(
        SelectionRange(
          range: Range(
            pos.lineNumber,
            word.startColumn,
            pos.lineNumber,
            word.endColumn,
          ),
        ),
      );
    }
  }

  /// 1:1: `_addWhitespaceLine` — a line made only of whitespace selects that
  /// whole line (its `getLineFirstNonWhitespaceColumn` and
  /// `getLineLastNonWhitespaceColumn` are both 0).
  void _addWhitespaceLine(
    List<SelectionRange> bucket,
    Document model,
    Position pos,
  ) {
    if (model.getLineLength(pos.lineNumber) > 0 &&
        model.getLineFirstNonWhitespaceColumn(pos.lineNumber) == 0 &&
        model.getLineLastNonWhitespaceColumn(pos.lineNumber) == 0) {
      bucket.add(
        SelectionRange(
          range: Range(
            pos.lineNumber,
            1,
            pos.lineNumber,
            model.getLineMaxColumn(pos.lineNumber),
          ),
        ),
      );
    }
  }
}
