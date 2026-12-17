// Port of vscode `src/vs/editor/contrib/find/browser/replacePattern.ts`.
//
// Regex replacements support both capture references and the Boost-style
// escapes that upstream parses:
//
//   \n  => LF            \t  => TAB             \\  => a literal backslash
//   \u  => upper-case one character of a match
//   \U  => upper-case all remaining characters of a match
//   \l  => lower-case one character of a match
//   \L  => lower-case all remaining characters of a match
//   $$  => a literal "$"
//   $& and $0 => the whole match
//   $n  => the nth parenthesized submatch; `$nn` up to two digits
//
// With `preserveCase`, a *static* replacement is re-cased from the matched
// text (upstream `buildReplaceStringWithCasePreserved` in
// `src/vs/base/common/search.ts`); dynamic patterns are never re-cased.
//
// Anything else is copied through unchanged, including a trailing backslash
// or dollar sign. The parser is deliberately a 1:1 port so the odd edge cases
// (for example a missing `$9` staying literal) behave like Monaco.
//
// Static (non-regex) replacements do not go through this parser at all; the
// find controller uses [ReplacePattern.fromStaticValue] for them.

/// 1:1: `export class ReplacePattern`.
class ReplacePattern {
  ReplacePattern._(this._staticValue, this._pieces);

  /// A pattern whose output is plain text, independent of the match.
  factory ReplacePattern.fromStaticValue(String value) =>
      ReplacePattern._(value, null);

  /// 1:1: `new ReplacePattern(pieces)`.
  factory ReplacePattern.fromPieces(List<ReplacePiece> pieces) {
    if (pieces.isEmpty) {
      return ReplacePattern._('', null);
    }
    if (pieces.length == 1 && pieces.first.staticValue != null) {
      return ReplacePattern._(pieces.first.staticValue, null);
    }
    return ReplacePattern._(null, List<ReplacePiece>.unmodifiable(pieces));
  }

  final String? _staticValue;
  final List<ReplacePiece>? _pieces;

  /// Whether the pattern can produce different output per match.
  bool get hasReplacementPatterns => _staticValue == null;

  /// 1:1: `buildReplaceString(matches)`.
  ///
  /// [matches] is the capture list of one match (`matches[0]` is the whole
  /// match); null means no capture information is available.
  ///
  /// [preserveCase] is upstream's optional `preserveCase` argument: only the
  /// static-value case can be re-cased.
  String buildReplaceString(
    List<String>? matches, [
    bool preserveCase = false,
  ]) {
    final String? staticValue = _staticValue;
    if (staticValue != null) {
      if (preserveCase) {
        return buildReplaceStringWithCasePreserved(matches, staticValue);
      }
      return staticValue;
    }

    final StringBuffer result = StringBuffer();
    for (final ReplacePiece piece in _pieces!) {
      final String? pieceStatic = piece.staticValue;
      if (pieceStatic != null) {
        result.write(pieceStatic);
        continue;
      }

      String match = _substitute(piece.matchIndex, matches);
      final List<String>? caseOps = piece.caseOps;
      if (caseOps != null && caseOps.isNotEmpty) {
        final List<String> repl = <String>[];
        int opIdx = 0;
        for (int idx = 0; idx < match.length; idx++) {
          if (opIdx >= caseOps.length) {
            repl.add(match.substring(idx));
            break;
          }
          // Upstream indexes the JS string by UTF-16 code unit, so `match[idx]`
          // (a single code unit in Dart) is the matching granularity here.
          final String ch = match[idx];
          switch (caseOps[opIdx]) {
            case 'U':
              repl.add(ch.toUpperCase());
              break;
            case 'u':
              repl.add(ch.toUpperCase());
              opIdx++;
              break;
            case 'L':
              repl.add(ch.toLowerCase());
              break;
            case 'l':
              repl.add(ch.toLowerCase());
              opIdx++;
              break;
            default:
              repl.add(ch);
          }
        }
        match = repl.join();
      }
      result.write(match);
    }
    return result.toString();
  }

  /// 1:1: `buildReplaceStringWithCasePreserved(matches, pattern)` from
  /// `src/vs/base/common/search.ts`.
  ///
  /// Only a *static* replacement can preserve case: the replacement text is
  /// cased from `matches[0]`, the matched text. Hyphen- and underscore-
  /// separated words are handled segment by segment.
  static String buildReplaceStringWithCasePreserved(
    List<String>? matches,
    String pattern,
  ) {
    if (matches != null && matches[0] != '') {
      final bool containsHyphens = _validateSpecificSpecialCharacter(
        matches,
        pattern,
        '-',
      );
      final bool containsUnderscores = _validateSpecificSpecialCharacter(
        matches,
        pattern,
        '_',
      );
      if (containsHyphens && !containsUnderscores) {
        return _buildReplaceStringForSpecificSpecialCharacter(
          matches,
          pattern,
          '-',
        );
      } else if (!containsHyphens && containsUnderscores) {
        return _buildReplaceStringForSpecificSpecialCharacter(
          matches,
          pattern,
          '_',
        );
      }
      if (matches[0].toUpperCase() == matches[0]) {
        return pattern.toUpperCase();
      } else if (matches[0].toLowerCase() == matches[0]) {
        return pattern.toLowerCase();
      } else if (_containsUppercaseCharacter(matches[0][0]) &&
          pattern.isNotEmpty) {
        return pattern[0].toUpperCase() + pattern.substring(1);
      } else if (matches[0][0].toUpperCase() != matches[0][0] &&
          pattern.isNotEmpty) {
        return pattern[0].toLowerCase() + pattern.substring(1);
      } else {
        // we don't understand its pattern yet.
        return pattern;
      }
    } else {
      return pattern;
    }
  }

  /// 1:1: `validateSpecificSpecialCharacter`.
  static bool _validateSpecificSpecialCharacter(
    List<String> matches,
    String pattern,
    String specialCharacter,
  ) {
    final bool doesContainSpecialCharacter =
        matches[0].contains(specialCharacter) &&
        pattern.contains(specialCharacter);
    return doesContainSpecialCharacter &&
        matches[0].split(specialCharacter).length ==
            pattern.split(specialCharacter).length;
  }

  /// 1:1: `buildReplaceStringForSpecificSpecialCharacter`.
  static String _buildReplaceStringForSpecificSpecialCharacter(
    List<String> matches,
    String pattern,
    String specialCharacter,
  ) {
    final List<String> splitPatternAtSpecialCharacter = pattern.split(
      specialCharacter,
    );
    final List<String> splitMatchAtSpecialCharacter = matches[0].split(
      specialCharacter,
    );
    String replaceString = '';
    for (
      int index = 0;
      index < splitPatternAtSpecialCharacter.length;
      index++
    ) {
      replaceString +=
          buildReplaceStringWithCasePreserved(<String>[
            splitMatchAtSpecialCharacter[index],
          ], splitPatternAtSpecialCharacter[index]) +
          specialCharacter;
    }
    return replaceString.substring(0, replaceString.length - 1);
  }

  /// 1:1: `strings.containsUppercaseCharacter`.
  static bool _containsUppercaseCharacter(String target) {
    if (target.isEmpty) return false;
    return target.toLowerCase() != target;
  }

  /// 1:1: `_substitute(matchIndex, matches)`.
  ///
  /// A reference past the available captures is not an error: its digits are
  /// re-emitted as a literal `$n`, exactly like upstream.
  static String _substitute(int matchIndex, List<String>? matches) {
    if (matches == null) return '';
    if (matchIndex == 0) return matches[0];

    String remainder = '';
    int index = matchIndex;
    while (index > 0) {
      if (index < matches.length) {
        return (matches[index]) + remainder;
      }
      remainder = '${index % 10}$remainder';
      index = index ~/ 10;
    }
    return '\$$remainder';
  }
}

/// 1:1: `export class ReplacePiece`.
class ReplacePiece {
  ReplacePiece._(this.staticValue, this.matchIndex, this.caseOps);

  factory ReplacePiece.staticValue(String value) =>
      ReplacePiece._(value, -1, null);

  factory ReplacePiece.matchIndex(int index) =>
      ReplacePiece._(null, index, null);

  factory ReplacePiece.caseOps(int index, List<String> caseOps) =>
      ReplacePiece._(
        null,
        index,
        caseOps.isEmpty ? null : List<String>.of(caseOps),
      );

  final String? staticValue;
  final int matchIndex;
  final List<String>? caseOps;
}

class _ReplacePieceBuilder {
  _ReplacePieceBuilder(this._source);

  final String _source;
  int _lastCharIndex = 0;
  final List<ReplacePiece> _result = <ReplacePiece>[];
  String _currentStaticPiece = '';

  void emitUnchanged(int toCharIndex) {
    _emitStatic(_source.substring(_lastCharIndex, toCharIndex));
    _lastCharIndex = toCharIndex;
  }

  void emitStatic(String value, int toCharIndex) {
    _emitStatic(value);
    _lastCharIndex = toCharIndex;
  }

  void _emitStatic(String value) {
    if (value.isEmpty) return;
    _currentStaticPiece += value;
  }

  void emitMatchIndex(int index, int toCharIndex, List<String> caseOps) {
    if (_currentStaticPiece.isNotEmpty) {
      _result.add(ReplacePiece.staticValue(_currentStaticPiece));
      _currentStaticPiece = '';
    }
    _result.add(ReplacePiece.caseOps(index, caseOps));
    _lastCharIndex = toCharIndex;
  }

  ReplacePattern finalize() {
    emitUnchanged(_source.length);
    if (_currentStaticPiece.isNotEmpty) {
      _result.add(ReplacePiece.staticValue(_currentStaticPiece));
      _currentStaticPiece = '';
    }
    return ReplacePattern.fromPieces(_result);
  }
}

/// 1:1: `parseReplaceString(replaceString)`.
ReplacePattern parseReplaceString(String replaceString) {
  if (replaceString.isEmpty) {
    return ReplacePattern.fromPieces(const <ReplacePiece>[]);
  }

  final List<String> caseOps = <String>[];
  final _ReplacePieceBuilder result = _ReplacePieceBuilder(replaceString);
  final int len = replaceString.length;

  for (int i = 0; i < len; i++) {
    final int chCode = replaceString.codeUnitAt(i);

    if (chCode == 0x5C /* \ */ ) {
      // Move to the next char.
      i++;
      if (i >= len) {
        // String ends with a backslash; it stays untouched.
        break;
      }

      final int nextChCode = replaceString.codeUnitAt(i);
      switch (nextChCode) {
        case 0x5C /* \ */ :
          // \\ => inserts a "\"
          result.emitUnchanged(i - 1);
          result.emitStatic('\\', i + 1);
          break;
        case 0x6E /* n */ :
          // \n => inserts a LF
          result.emitUnchanged(i - 1);
          result.emitStatic('\n', i + 1);
          break;
        case 0x74 /* t */ :
          // \t => inserts a TAB
          result.emitUnchanged(i - 1);
          result.emitStatic('\t', i + 1);
          break;
        // Case modification, patterned after Boost, but only applied to the
        // replacement text, not subsequent content.
        case 0x75 /* u */ :
        case 0x55 /* U */ :
        case 0x6C /* l */ :
        case 0x4C /* L */ :
          result.emitUnchanged(i - 1);
          result.emitStatic('', i + 1);
          caseOps.add(String.fromCharCode(nextChCode));
          break;
      }
      continue;
    }

    if (chCode == 0x24 /* $ */ ) {
      // Move to the next char.
      i++;
      if (i >= len) {
        // String ends with a "$"; it stays untouched.
        break;
      }

      final int nextChCode = replaceString.codeUnitAt(i);

      if (nextChCode == 0x24 /* $ */ ) {
        // $$ => inserts a "$"
        result.emitUnchanged(i - 1);
        result.emitStatic('\$', i + 1);
        continue;
      }

      if (nextChCode == 0x30 /* 0 */ || nextChCode == 0x26 /* & */ ) {
        // $& and $0 => inserts the matched substring.
        result.emitUnchanged(i - 1);
        result.emitMatchIndex(0, i + 1, caseOps);
        caseOps.clear();
        continue;
      }

      if (nextChCode >= 0x31 /* 1 */ && nextChCode <= 0x39 /* 9 */ ) {
        // $n
        int matchIndex = nextChCode - 0x30;

        // Peek at the next char to probe for $nn.
        if (i + 1 < len) {
          final int nextNextChCode = replaceString.codeUnitAt(i + 1);
          if (nextNextChCode >= 0x30 && nextNextChCode <= 0x39) {
            // $nn
            i++;
            matchIndex = matchIndex * 10 + (nextNextChCode - 0x30);
            result.emitUnchanged(i - 2);
            result.emitMatchIndex(matchIndex, i + 1, caseOps);
            caseOps.clear();
            continue;
          }
        }

        result.emitUnchanged(i - 1);
        result.emitMatchIndex(matchIndex, i + 1, caseOps);
        caseOps.clear();
        continue;
      }
    }
  }

  return result.finalize();
}
