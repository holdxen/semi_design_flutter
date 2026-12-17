// Port of the `Piece` / `BufferCursor` / `NodePosition` / `StringBuffer` data
// carriers from vscode-textbuffer `pieceTreeBase.ts`, plus the small model-side
// contract the tree depends on.
//
// These live in their own file (the TS source keeps them next to the tree) so
// `rbTreeBase.dart` can import them without pulling in the whole tree. That is
// the only structural deviation; field names and semantics are 1:1.

import 'range.dart';

/// 1:1: `interface BufferCursor` — a position inside one buffer chunk.
class BufferCursor {
  const BufferCursor(this.line, this.column);

  /// Line number in current buffer.
  final int line;

  /// Column number in current buffer.
  final int column;

  BufferCursor clone() => BufferCursor(line, column);

  @override
  String toString() => '$line:$column';
}

/// 1:1: `export class Piece`.
class Piece {
  const Piece(this.bufferIndex, this.start, this.end, this.lineFeedCnt,
      this.length);

  /// The placeholder piece the sentinel node holds.
  ///
  /// TS passes `null!`; Dart needs a value, and a zero-length piece at buffer 0
  /// is inert (nothing ever reads it because the sentinel is never visited).
  factory Piece.empty() =>
      const Piece(0, BufferCursor(0, 0), BufferCursor(0, 0), 0, 0);

  final int bufferIndex;
  final BufferCursor start;
  final BufferCursor end;
  final int lineFeedCnt;
  final int length;

  @override
  String toString() =>
      'Piece(buffer:$bufferIndex, start:$start, length:$length, '
      'LF:$lineFeedCnt)';
}

/// 1:1: `export class StringBuffer`.
class StringBufferHolder {
  const StringBufferHolder(this.buffer, this.lineStarts);

  final String buffer;

  /// Offsets of every line start inside [buffer].
  ///
  /// TS deliberately allows three backing array types (`Uint32Array`,
  /// `Uint16Array`, `number[]`); Dart's `List<int>` covers all of them.
  final List<int> lineStarts;
}

/// 1:1: `interface NodePosition` — where an offset landed in the tree.
class NodePosition {
  const NodePosition(this.node, this.remainder, this.nodeStartOffset);

  /// Piece index (a tree node).
  final Object node;

  /// Remainder in the current piece.
  final int remainder;

  /// Node start offset in the document.
  final int nodeStartOffset;
}

/// 1:1: `export interface ITextSnapshot` — pull-based document reader.
abstract class ITextSnapshot {
  /// Returns the next chunk (roughly 64KB), or null when finished.
  String? read();
}

/// 1:1: `export function isITextSnapshot(obj)`.
bool isITextSnapshot(Object? obj) => obj is ITextSnapshot;

/// 1:1: `export enum DefaultEndOfLine`.
abstract final class DefaultEndOfLine {
  static const int lf = 1;
  static const int crlf = 2;
}

/// 1:1: `export enum EndOfLineSequence`.
///
/// Unlike [DefaultEndOfLine] (a creation-option default, LF=1/CRLF=2), the
/// EOL sequence is the model's *current* EOL: LF=0/CRLF=1. The two enums are
/// kept separate because Upstream keeps them separate; the edit stack stores
/// `EndOfLineSequence` values.
abstract final class EndOfLineSequence {
  static const int lf = 0;
  static const int crlf = 1;
}

/// 1:1: `export enum EndOfLinePreference`.
abstract final class EndOfLinePreference {
  static const int textDefined = 0;
  static const int lf = 1;
  static const int crlf = 2;

  static String toEol(int preference, String textDefinedEol) {
    final String eol =
        preference == lf ? '\n' : preference == crlf ? '\r\n' : textDefinedEol;
    return eol;
  }
}

/// 1:1: `export interface FindMatch`.
class FindMatch {
  const FindMatch(this.range, this.matches);

  final Range range;

  /// Capture groups; null when the search was not a regex capture search.
  final List<String>? matches;
}

/// 1:1: `export class SearchData` — the compiled form of a search request.
///
/// The port keeps `RegExp` for the regex case and the plain string for the
/// fast path, matching the TS design.
class SearchData {
  const SearchData(this.regex, this.wordSeparators, this.simpleSearch);

  /// The regex to search for. Always defined.
  final RegExp regex;

  /// The word-separator classifier, or null.
  ///
  /// The TS type is `WordCharacterClassifier | null`; the port carries it as an
  /// opaque object because the search code only calls `classify` on it.
  final Object? wordSeparators;

  /// The simple string to search for, when the pattern allows one.
  final String? simpleSearch;
}

/// The two members of `RunnableSearchData` the tree reads.
abstract class ISearcher {
  @override
  String toString();

  /// All matches of the pattern in [text] (capture groups included).
  List<RegExpMatch>? search(String text);
}

/// 1:1: `createFindMatch(range, captures, captureMatches)`.
FindMatch createFindMatch(Range range, List<String>? captures,
    bool captureMatches) {
  if (!captureMatches) return FindMatch(range, null);
  return FindMatch(range, captures);
}

/// 1:1: `ITextBuffer`'s disposable half, without importing a DI framework.
abstract class IDisposableLike {
  void dispose();
}
