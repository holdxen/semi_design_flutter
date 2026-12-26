// In-place value replacement for `contrib/inPlaceReplace`.
//
// 1:1 port of the value-set navigation logic upstream:
//   * `common/languages/supports/inplaceReplaceSupport.ts` (`BasicInplaceReplace`)
//     — number increment/decrement and the default value sets
//     (`true`/`false`, `True`/`False`, the C#-style access modifiers and
//     `public`/`protected`/`private`).
//   * `common/services/editorWebWorker.ts` `$navigateValueSet` — the word-range
//     resolution around the selection: a collapsed selection is first extended
//     by one character to form `selectionText`, then the word at the selection
//     start (using the language's `wordPattern` or the default word definition)
//     is tried as a second candidate. This is what makes the command work both
//     when the whole word is selected and when the caret merely sits in it.
//
// The command layer (`MonacoEditorController._inPlaceReplace`) adds the
// undo stops, the selection adjustment ported from
// `contrib/inPlaceReplace/browser/inPlaceReplace.ts`, the tracked edit
// (`InPlaceReplaceCommand`) and the 350 ms `valueSetReplacement` highlight.
//
// Like upstream, this file is pure Dart: it only needs the document model and
// the language word pattern, so every value-set/number rule can be tested
// without a widget or a controller. The JavaScript coercion quirks that the
// upstream implementation relies on (`Number(value)` + `parseFloat(value)`
// accepting whitespace, exponents and trailing garbage differently) are
// reproduced explicitly in [_jsNumber] / [_jsParseFloat].

import 'dart:math' as math;

import '../language/document_highlight.dart'
    show WordAtPosition, getWordAtPosition;
import '../textbuffer/document.dart';
import '../textbuffer/range.dart';

/// Upstream `IInplaceReplaceSupportResult`: the range to replace and its new
/// value.
class InplaceReplaceSupportResult {
  const InplaceReplaceSupportResult({required this.range, required this.value});

  /// Range that receives [value] (the selection range or the word range).
  final Range range;

  /// The replacement text (a number string or a value from a value set).
  final String value;

  @override
  String toString() => 'InplaceReplaceSupportResult($range -> "$value")';
}

/// Port of `BasicInplaceReplace` (`inplaceReplaceSupport.ts` at VS Code
/// `bfbf12b35b9`).
///
/// The default value sets and their order are part of the observable
/// behaviour: `true`/`false` cycles first, then `True`/`False`, then the
/// `Private`/`Public`/`Friend`/... set, then `public`/`protected`/`private`.
/// Values are matched case-sensitively, exactly like `Array.indexOf`.
class BasicInplaceReplace {
  const BasicInplaceReplace._();

  /// The single stateless instance (upstream `BasicInplaceReplace.INSTANCE`).
  static const BasicInplaceReplace instance = BasicInplaceReplace._();

  /// Upstream `_defaultValueSet`, in the same order.
  static const List<List<String>> defaultValueSet = <List<String>>[
    <String>['true', 'false'],
    <String>['True', 'False'],
    <String>[
      'Private',
      'Public',
      'Friend',
      'ReadOnly',
      'Partial',
      'Protected',
      'WriteOnly',
    ],
    <String>['public', 'protected', 'private'],
  ];

  /// Upstream `navigateValueSet(range1, text1, range2, text2, up)`.
  ///
  /// [up] is `true` for the next value (`editor.action.inPlaceReplace.down`)
  /// and `false` for the previous value (`editor.action.inPlaceReplace.up`) —
  /// the action names describe the direction in the value list, not the
  /// argument name upstream uses.
  ///
  /// `range1`/`text1` is the selection (or the caret's one-character
  /// extension); `range2`/`text2` is the word at the selection start. The
  /// first candidate that yields a replacement wins, matching the upstream
  /// order.
  InplaceReplaceSupportResult? navigateValueSet(
    Range? range1,
    String? text1,
    Range? range2,
    String? text2,
    bool up,
  ) {
    if (range1 != null && text1 != null && text1.isNotEmpty) {
      final String? result = _doNavigateValueSet(text1, up);
      if (result != null && result.isNotEmpty) {
        return InplaceReplaceSupportResult(range: range1, value: result);
      }
    }
    if (range2 != null && text2 != null && text2.isNotEmpty) {
      final String? result = _doNavigateValueSet(text2, up);
      if (result != null && result.isNotEmpty) {
        return InplaceReplaceSupportResult(range: range2, value: result);
      }
    }
    return null;
  }

  String? _doNavigateValueSet(String text, bool up) {
    final String? numberResult = _numberReplace(text, up);
    if (numberResult != null) return numberResult;
    return _textReplace(text, up);
  }

  /// Upstream `numberReplace(value, up)`.
  ///
  /// The JS implementation computes the decimal precision from the string
  /// length, requires `Number(value) === parseFloat(value)` and refuses to
  /// decrement zero (`0` -> `-1` is not produced; `-0` counts as zero).
  String? _numberReplace(String value, bool up) {
    final int lastDot = value.lastIndexOf('.');
    final num precision = math.pow(10, value.length - (lastDot + 1));
    num? n1 = _jsNumber(value);
    final num? n2 = _jsParseFloat(value);
    if (n1 == null || n2 == null) return null;
    if (n1 is double && n1.isNaN) return null;
    if (n2 is double && n2.isNaN) return null;
    if (n1 != n2) return null;

    // `n1 === 0 && !up` — upstream JS treats -0 as 0.
    if (n1 == 0 && !up) return null;

    // `n1 = Math.floor(n1 * precision); n1 += up ? precision : -precision;`
    final double scaled = (n1 * precision).floorToDouble();
    n1 = scaled + (up ? precision : -precision);
    // `String(n1 / precision)` — JS number formatting, not Dart's `double`
    // formatting (which would render integral results as `2.0`).
    return _jsNumberToString(n1 / precision);
  }

  String? _textReplace(String value, bool up) =>
      _valueSetsReplace(defaultValueSet, value, up);

  String? _valueSetsReplace(
    List<List<String>> valueSets,
    String value,
    bool up,
  ) {
    String? result;
    for (int i = 0; i < valueSets.length && result == null; i++) {
      result = _valueSetReplace(valueSets[i], value, up);
    }
    return result;
  }

  String? _valueSetReplace(List<String> valueSet, String value, bool up) {
    int idx = valueSet.indexOf(value);
    if (idx < 0) return null;
    idx += up ? 1 : -1;
    if (idx < 0) {
      idx = valueSet.length - 1;
    } else {
      idx %= valueSet.length;
    }
    return valueSet[idx];
  }
}

/// Port of `$navigateValueSet`'s model-side logic
/// (`common/services/editorWebWorker.ts:511-537`).
///
/// Upstream runs this in the editor worker; the Dart port is synchronous, so
/// the controller can call it directly and no editor-state revalidation is
/// needed after the result arrives.
///
/// Differences from the upstream worker:
///   * upstream `model.getValueInRange` validates (clamps) its range; Dart's
///     `Document.getValueInRange` does not, so the selection extension and the
///     selection end are clamped to the line here before reading text;
///   * `wordPattern` comes from `LanguageConfiguration.wordPattern` in both
///     implementations (with the language configuration's `wordPatternFlags`);
///     Dart's `getWordAtPosition` uses the same inclusive trailing-edge rule
///     as upstream `getWordAtText`.
InplaceReplaceSupportResult? navigateValueSetAtPosition({
  required Document model,
  required Range range,
  required bool up,
  String? wordPattern,
  String wordPatternFlags = '',
}) {
  if (model.getLineCount() <= 0) return null;
  final int lineNumber = range.startLineNumber.clamp(1, model.getLineCount());
  final int lineMaxColumn = model.getLineMaxColumn(lineNumber);

  // Upstream: a collapsed selection is expanded by one character before
  // reading `selectionText`. If the caret is at the end of the line the
  // validated range stays empty, which falls through to the word candidate.
  int startColumn = range.startColumn.clamp(1, lineMaxColumn);
  int endColumn = range.endColumn.clamp(1, lineMaxColumn);
  if (startColumn == endColumn) {
    endColumn = math.min(startColumn + 1, lineMaxColumn);
  }
  final Range selectionRange = Range(
    lineNumber,
    startColumn,
    lineNumber,
    endColumn,
  );
  final String selectionText = model.getValueInRange(selectionRange);

  final WordAtPosition? word = getWordAtPosition(
    model,
    selectionRange.getStartPosition(),
    wordPattern: wordPattern,
    wordPatternFlags: wordPatternFlags,
  );
  if (word == null) return null;
  final Range wordRange = Range(
    lineNumber,
    word.startColumn,
    lineNumber,
    word.endColumn,
  );
  final String wordText = model.getValueInRange(wordRange);

  return BasicInplaceReplace.instance.navigateValueSet(
    selectionRange,
    selectionText,
    wordRange,
    wordText,
    up,
  );
}

// ---------------------------------------------------------------------------
// JavaScript number coercion helpers (upstream runs on JavaScript)
// ---------------------------------------------------------------------------

/// `Number(value)` for the string shapes the in-place replacement can see.
///
/// Returns `null` for `NaN` (Dart has no NaN `num` sentinel worth carrying
/// through `null`-checks; callers treat `null` as NaN).
num? _jsNumber(String value) {
  final String trimmed = _jsTrim(value);
  if (trimmed.isEmpty) return 0; // Number('') === 0
  switch (trimmed) {
    case 'Infinity':
    case '+Infinity':
      return double.infinity;
    case '-Infinity':
      return double.negativeInfinity;
  }
  // Binary/octal/hex literals are accepted by `Number` but not `parseFloat`;
  // the equality check in `_numberReplace` then rejects them, exactly like
  // upstream.
  if (trimmed.startsWith('0x') ||
      trimmed.startsWith('0X') ||
      trimmed.startsWith('0b') ||
      trimmed.startsWith('0B') ||
      trimmed.startsWith('0o') ||
      trimmed.startsWith('0O')) {
    try {
      return int.parse(trimmed.substring(2), radix: _radixOf(trimmed));
    } on FormatException {
      return null;
    }
  }
  return num.tryParse(trimmed);
}

/// `parseFloat(value)`: parses the longest numeric prefix (JS accepts leading
/// whitespace and stops at the first invalid character). Returns `null` for
/// `NaN`.
num? _jsParseFloat(String value) {
  final String trimmed = _jsTrimLeft(value);
  final RegExpMatch? match = RegExp(
    r'^[+-]?(?:Infinity|(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)',
  ).firstMatch(trimmed);
  if (match == null) return null;
  final String token = match.group(0)!;
  if (token == 'Infinity' || token == '+Infinity') return double.infinity;
  if (token == '-Infinity') return double.negativeInfinity;
  return num.tryParse(token);
}

int _radixOf(String literal) {
  switch (literal[1]) {
    case 'x':
    case 'X':
      return 16;
    case 'b':
    case 'B':
      return 2;
    default:
      return 8;
  }
}

/// JS `String.prototype.trim` for the whitespace that can appear around a
/// number token in source text (ASCII whitespace + NBSP + BOM).
String _jsTrim(String value) {
  int start = 0;
  int end = value.length;
  while (start < end && _isJsWhitespace(value.codeUnitAt(start))) {
    start++;
  }
  while (end > start && _isJsWhitespace(value.codeUnitAt(end - 1))) {
    end--;
  }
  return value.substring(start, end);
}

String _jsTrimLeft(String value) {
  int start = 0;
  while (start < value.length && _isJsWhitespace(value.codeUnitAt(start))) {
    start++;
  }
  return value.substring(start);
}

bool _isJsWhitespace(int codeUnit) =>
    codeUnit == 0x20 ||
    codeUnit == 0x09 ||
    codeUnit == 0x0A ||
    codeUnit == 0x0B ||
    codeUnit == 0x0C ||
    codeUnit == 0x0D ||
    codeUnit == 0xA0 ||
    codeUnit == 0xFEFF;

/// JS `String(number)` for the finite values `numberReplace` can produce.
///
/// Integral values have no `.0` suffix and numbers in `[1e-6, 1e21)` print in
/// decimal notation, matching ECMAScript's `Number::toString`.
String _jsNumberToString(num value) {
  if (value is int) return value.toString();
  final double d = value.toDouble();
  if (d.isNaN) return 'NaN';
  if (d.isInfinite) return d.isNegative ? '-Infinity' : 'Infinity';
  if (d == 0) return '0';
  final double abs = d.abs();
  if (d == d.truncateToDouble() && abs < 1e21) {
    return BigInt.from(d).toString();
  }
  return d.toString();
}
