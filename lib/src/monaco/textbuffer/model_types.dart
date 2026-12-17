// Port of the edit-operation carriers from vscode `src/vs/editor/common/model.ts`
// that the text buffer consumes, plus the handful of `strings` helpers it uses.
//
// Only the members the buffer actually reads are ported (v2 rule: no speculative
// porting). The `strings` subset lives here rather than in a separate file
// because these five functions are the buffer's entire dependency on it.

import 'range.dart';
import 'text_change.dart';

/// 1:1: `export interface ISingleEditOperationIdentifier`.
class ISingleEditOperationIdentifier {
  const ISingleEditOperationIdentifier(this.major, this.minor);

  final int major;
  final int minor;
}

/// 1:1: `export class ValidAnnotatedEditOperation`.
///
/// The name is long because it is long upstream: a validated edit whose range
/// has already been clamped to the document and whose annotations (`identifier`,
/// tracker flag) are preserved for the undo stack.
class ValidAnnotatedEditOperation {
  const ValidAnnotatedEditOperation(
    this.identifier,
    this.range,
    this.text,
    this.forceMoveMarkers,
    this.isAutoWhitespaceEdit,
    this.isTracked,
  );

  final ISingleEditOperationIdentifier? identifier;
  final Range range;

  /// Null means "delete without inserting" in TS; the port keeps the nullable
  /// form so callers do not have to normalise.
  final String? text;

  final bool forceMoveMarkers;
  final bool isAutoWhitespaceEdit;
  final bool isTracked;
}

/// 1:1: `export interface IValidEditOperation`.
class IValidEditOperation {
  const IValidEditOperation(
      this.identifier, this.range, this.text, this.textChange);

  final ISingleEditOperationIdentifier? identifier;
  final Range range;
  final String text;
  final TextChange textChange;
}

/// 1:1: `export class ApplyEditsResult`.
class ApplyEditsResult {
  const ApplyEditsResult(
      this.reverseEdits, this.changes, this.trimAutoWhitespaceLineNumbers);

  /// Inverse operations, or null when `computeUndoEdits` was false.
  final List<IValidEditOperation>? reverseEdits;

  /// One entry per changed line span.
  final List<InternalModelContentChange> changes;

  /// Lines that became auto-whitespace-removal candidates, descending.
  final List<int>? trimAutoWhitespaceLineNumbers;
}

/// 1:1: `IInternalModelContentChange` — the buffer-level change record.
class InternalModelContentChange {
  const InternalModelContentChange({
    required this.range,
    required this.rangeOffset,
    required this.rangeLength,
    required this.text,
  });

  final Range range;
  final int rangeOffset;
  final int rangeLength;
  final String text;
}

/// A validated operation, pre-computed with the offsets the buffer needs.
///
/// 1:1: `interface IValidatedEditOperation` (local to pieceTreeTextBuffer.ts).
class ValidatedEditOperation {
  ValidatedEditOperation({
    required this.sortIndex,
    required this.identifier,
    required this.range,
    required this.rangeOffset,
    required this.rangeLength,
    required this.text,
    required this.forceMoveMarkers,
    required this.isAutoWhitespaceEdit,
    required this.isTracked,
  });

  final int sortIndex;
  final ISingleEditOperationIdentifier? identifier;
  final Range range;
  final int rangeOffset;
  final int rangeLength;
  final String text;
  final bool forceMoveMarkers;
  final bool isAutoWhitespaceEdit;
  final bool isTracked;
}

// ---------------------------------------------------------------------------
// The `strings` subset the buffer reads.
// ---------------------------------------------------------------------------

/// 1:1: `strings.firstNonWhitespaceIndex`.
///
/// Returns the index of the first non-whitespace character, or -1 when the
/// string is empty or all whitespace.
int firstNonWhitespaceIndex(String str) {
  for (int i = 0; i < str.length; i++) {
    final int code = str.codeUnitAt(i);
    // 0x20 is space; everything <= 0x20 is a control char or space.
    if (code != 0x20 && code != 0x09) return i;
    if (code > 0x20) return i;
  }
  return -1;
}

/// 1:1: `strings.lastNonWhitespaceIndex`.
int lastNonWhitespaceIndex(String str) {
  for (int i = str.length - 1; i >= 0; i--) {
    final int code = str.codeUnitAt(i);
    if (code != 0x20 && code != 0x09) return i;
    if (code > 0x20) return i;
  }
  return -1;
}

/// Bidi "R"/"AL" code-point ranges, generated from upstream
/// `makeContainsRtl()` in `src/vs/base/common/strings.ts`
/// (https://github.com/alexdima/unicode-utils/blob/main/rtl-test.js).
const List<List<int>> _rtlRanges = <List<int>>[
  <int>[0x5BE, 0x5BE],
  <int>[0x5C0, 0x5C0],
  <int>[0x5C3, 0x5C3],
  <int>[0x5C6, 0x5C6],
  <int>[0x5D0, 0x5F4],
  <int>[0x608, 0x608],
  <int>[0x60B, 0x60B],
  <int>[0x60D, 0x60D],
  <int>[0x61B, 0x64A],
  <int>[0x66D, 0x66F],
  <int>[0x671, 0x6D5],
  <int>[0x6E5, 0x6E6],
  <int>[0x6EE, 0x6EF],
  <int>[0x6FA, 0x710],
  <int>[0x712, 0x72F],
  <int>[0x74D, 0x7A5],
  <int>[0x7B1, 0x7EA],
  <int>[0x7F4, 0x7F5],
  <int>[0x7FA, 0x7FA],
  <int>[0x7FE, 0x815],
  <int>[0x81A, 0x81A],
  <int>[0x824, 0x824],
  <int>[0x828, 0x828],
  <int>[0x830, 0x858],
  <int>[0x85E, 0x88E],
  <int>[0x8A0, 0x8C9],
  <int>[0x200F, 0x200F],
  <int>[0xFB1D, 0xFB1D],
  <int>[0xFB1F, 0xFB28],
  <int>[0xFB2A, 0xFD3D],
  <int>[0xFD50, 0xFDC7],
  <int>[0xFDF0, 0xFDFC],
  <int>[0xFE70, 0xFEFC],
  <int>[0x10800, 0x1091B],
  <int>[0x10920, 0x10A00],
  <int>[0x10A10, 0x10A35],
  <int>[0x10A40, 0x10AE4],
  <int>[0x10AEB, 0x10B35],
  <int>[0x10B40, 0x10D23],
  <int>[0x10E80, 0x10EA9],
  <int>[0x10EAD, 0x10F45],
  <int>[0x10F51, 0x10F81],
  <int>[0x10F86, 0x10FF6],
  <int>[0x1E800, 0x1E8CF],
  <int>[0x1E900, 0x1E943],
  <int>[0x1E94B, 0x1EEBB],
];

bool _isRtlCodePoint(int codePoint) {
  if (codePoint >= 1289 && codePoint <= 0x1EEBB) {
    // Quick reject for the vast majority of characters (ASCII included).
  }
  for (final List<int> range in _rtlRanges) {
    if (codePoint >= range[0] && codePoint <= range[1]) return true;
    if (codePoint < range[0]) return false;
  }
  return false;
}

/// 1:1: `strings.containsRTL` — true if any bidi-RTL character is present.
bool containsRTL(String str) {
  for (int i = 0; i < str.length; i++) {
    int codePoint = str.codeUnitAt(i);
    if (codePoint >= 0xD800 && codePoint <= 0xDBFF && i + 1 < str.length) {
      final int low = str.codeUnitAt(i + 1);
      if (low >= 0xDC00 && low <= 0xDFFF) {
        codePoint = 0x10000 + ((codePoint - 0xD800) << 10) + (low - 0xDC00);
        i++;
      }
    }
    if (_isRtlCodePoint(codePoint)) return true;
  }
  return false;
}

/// 1:1: `strings.containsUnusualLineTerminators`.
bool containsUnusualLineTerminators(String str) {
  for (int i = 0; i < str.length; i++) {
    final int code = str.codeUnitAt(i);
    if (code == 0x2028 || code == 0x2029) return true;
  }
  return false;
}

/// 1:1: `strings.UTF8_BOM_CHARACTER`.
const String utf8BomCharacter = '\uFEFF';

/// 1:1: `strings.startsWithUTF8BOM`.
bool startsWithUTF8BOM(String str) =>
    str.isNotEmpty && str.codeUnitAt(0) == 0xFEFF;

/// 1:1: `strings.getLeadingWhitespace` — the run of spaces/tabs at the start.
///
/// `start` is clamped into the string (upstream relies on JS
/// `String.prototype.substring`, which clamps out-of-range indices).
String getLeadingWhitespace(String str, [int start = 0, int? end]) {
  int i = start < 0 ? 0 : (start > str.length ? str.length : start);
  final int limit = end == null
      ? str.length
      : (end < i ? i : (end > str.length ? str.length : end));
  final int from = i;
  while (i < limit) {
    final int code = str.codeUnitAt(i);
    if (code != 0x20 && code != 0x09) break;
    i++;
  }
  return str.substring(from, i);
}
