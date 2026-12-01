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

/// 1:1: `strings.containsRTL` — true if any bidi-RTL character is present.
bool containsRTL(String str) {
  for (int i = 0; i < str.length; i++) {
    if (_isBasicASCII(str.codeUnitAt(i))) continue;
    final bool isRtl =
        _inRange(str.codeUnitAt(i), 0x0590, 0x05FF) || // Hebrew
        _inRange(str.codeUnitAt(i), 0x0600, 0x06FF) || // Arabic
        _inRange(str.codeUnitAt(i), 0x0750, 0x077F) ||
        _inRange(str.codeUnitAt(i), 0x08A0, 0x08FF) ||
        _inRange(str.codeUnitAt(i), 0xFB50, 0xFDFF) ||
        _inRange(str.codeUnitAt(i), 0xFE70, 0xFEFF) ||
        _inRange(str.codeUnitAt(i), 0x10800, 0x10FFF) ||
        _inRange(str.codeUnitAt(i), 0x1E800, 0x1EFFF);
    if (isRtl) return true;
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

bool _isBasicASCII(int code) => code >= 0 && code <= 127;

bool _inRange(int value, int min, int max) => value >= min && value <= max;

/// 1:1: `strings.getLeadingWhitespace` — the run of spaces/tabs at the start.
String getLeadingWhitespace(String str, [int start = 0]) {
  int i = start;
  while (i < str.length) {
    final int code = str.codeUnitAt(i);
    if (code != 0x20 && code != 0x09) break;
    i++;
  }
  return str.substring(start, i);
}
