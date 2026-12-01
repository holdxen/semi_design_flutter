// Port of vscode-textbuffer `pieceTreeTextBufferBuilder.ts`.
//
// Streams text chunks in and decides the document's EOL, BOM, RTL and
// `isBasicASCII` flags before handing the buffer to [PieceTreeTextBuffer].
//
// The only subtlety is at chunk boundaries: a trailing `\r` (or a high surrogate)
// must be held back, because a `\r\n` split across two chunks would otherwise be
// counted as two line breaks.
//
// Dart differences:
//  * `IModel`-style factory interface → a plain class returned from [finish].
//  * `IDisposable` in `create()` → the buffer itself (`PieceTreeTextBuffer`).

import 'model_types.dart';
import 'piece_tree_base.dart'
    show LineStarts, createLineStarts, createLineStartsFast;
import 'piece_tree_text_buffer.dart';
import 'piece_tree_types.dart';

/// 1:1: `class PieceTreeTextBufferFactory`.
class PieceTreeTextBufferFactory {
  PieceTreeTextBufferFactory(
    this._chunks,
    this._bom,
    this._cr,
    this._lf,
    this._crlf,
    this._containsRTL,
    this._containsUnusualLineTerminators,
    this._isBasicASCII,
    this._normalizeEOL,
  );

  final List<StringBufferHolder> _chunks;
  final String _bom;
  final int _cr;
  final int _lf;
  final int _crlf;
  final bool _containsRTL;
  final bool _containsUnusualLineTerminators;
  final bool _isBasicASCII;
  final bool _normalizeEOL;

  /// 1:1: `private _getEOL(defaultEOL)` — majority vote, with a default for
  /// documents that have no line breaks at all.
  String _getEOL(int defaultEOL) {
    final int totalEOLCount = _cr + _lf + _crlf;
    final int totalCRCount = _cr + _crlf;
    if (totalEOLCount == 0) {
      // Empty file, or a file with precisely one line.
      return defaultEOL == DefaultEndOfLine.lf ? '\n' : '\r\n';
    }
    if (totalCRCount > totalEOLCount / 2) {
      // More than half the file ends its lines with \r\n.
      return '\r\n';
    }
    // At least one line more ends in \n.
    return '\n';
  }

  /// 1:1: `create(defaultEOL)`.
  ({PieceTreeTextBuffer textBuffer}) create(int defaultEOL) {
    final String eol = _getEOL(defaultEOL);
    List<StringBufferHolder> chunks = _chunks;

    if (_normalizeEOL &&
        ((eol == '\r\n' && (_cr > 0 || _lf > 0)) ||
            (eol == '\n' && (_cr > 0 || _crlf > 0)))) {
      // Normalize the chunks in place (the builder owns them).
      chunks = <StringBufferHolder>[
        for (final StringBufferHolder chunk in chunks)
          () {
            final String str =
                chunk.buffer.replaceAll(RegExp(r'\r\n|\r|\n'), eol);
            return StringBufferHolder(str, createLineStartsFast(str));
          }(),
      ];
    }

    final PieceTreeTextBuffer textBuffer = PieceTreeTextBuffer(
      chunks,
      _bom,
      eol,
      _containsRTL,
      _containsUnusualLineTerminators,
      _isBasicASCII,
      _normalizeEOL,
    );
    return (textBuffer: textBuffer);
  }

  /// 1:1: `getFirstLineText(lengthLimit)`.
  String getFirstLineText(int lengthLimit) {
    final String head = _chunks[0].buffer.length <= lengthLimit
        ? _chunks[0].buffer
        : _chunks[0].buffer.substring(0, lengthLimit);
    return head.split(RegExp(r'\r\n|\r|\n'))[0];
  }
}

/// 1:1: `export class PieceTreeTextBufferBuilder`.
class PieceTreeTextBufferBuilder {
  PieceTreeTextBufferBuilder();

  final List<StringBufferHolder> _chunks = <StringBufferHolder>[];
  String _BOM = '';

  bool _hasPreviousChar = false;
  int _previousChar = 0;
  final List<int> _tmpLineStarts = <int>[];

  int _cr = 0;
  int _lf = 0;
  int _crlf = 0;
  bool _containsRTL = false;
  bool _containsUnusualLineTerminators = false;
  bool _isBasicASCII = true;

  /// 1:1: `acceptChunk(chunk)`.
  void acceptChunk(String chunk) {
    if (chunk.isEmpty) return;

    String text = chunk;
    if (_chunks.isEmpty) {
      if (startsWithUTF8BOM(text)) {
        _BOM = utf8BomCharacter;
        text = text.substring(1);
      }
    }

    if (text.isEmpty) return;

    final int lastChar = text.codeUnitAt(text.length - 1);
    if (lastChar == 0x0D || (lastChar >= 0xD800 && lastChar <= 0xDBFF)) {
      // Keep a trailing \r or high surrogate back: it may pair with the next
      // chunk's first character.
      _acceptChunk1(text.substring(0, text.length - 1), false);
      _hasPreviousChar = true;
      _previousChar = lastChar;
    } else {
      _acceptChunk1(text, false);
      _hasPreviousChar = false;
      _previousChar = lastChar;
    }
  }

  void _acceptChunk1(String chunk, bool allowEmptyStrings) {
    if (!allowEmptyStrings && chunk.isEmpty) return;

    if (_hasPreviousChar) {
      _acceptChunk2(String.fromCharCode(_previousChar) + chunk);
    } else {
      _acceptChunk2(chunk);
    }
  }

  void _acceptChunk2(String chunk) {
    final LineStarts lineStarts = createLineStarts(_tmpLineStarts, chunk);

    _chunks.add(StringBufferHolder(chunk, lineStarts.lineStarts));
    _cr = _cr + lineStarts.cr;
    _lf = _lf + lineStarts.lf;
    _crlf = _crlf + lineStarts.crlf;

    if (!lineStarts.isBasicASCII) {
      // This chunk contains non-basic-ASCII characters.
      _isBasicASCII = false;
      if (!_containsRTL) {
        _containsRTL = containsRTL(chunk);
      }
      if (!_containsUnusualLineTerminators) {
        _containsUnusualLineTerminators = containsUnusualLineTerminators(chunk);
      }
    }
  }

  /// 1:1: `finish(normalizeEOL = true)`.
  PieceTreeTextBufferFactory finish([bool normalizeEOL = true]) {
    _finish();
    return PieceTreeTextBufferFactory(
      _chunks,
      _BOM,
      _cr,
      _lf,
      _crlf,
      _containsRTL,
      _containsUnusualLineTerminators,
      _isBasicASCII,
      normalizeEOL,
    );
  }

  void _finish() {
    if (_chunks.isEmpty) {
      _acceptChunk1('', true);
    }

    if (_hasPreviousChar) {
      _hasPreviousChar = false;
      // Recreate the last chunk with the held-back character appended.
      final StringBufferHolder lastChunk = _chunks[_chunks.length - 1];
      final String buffer = lastChunk.buffer + String.fromCharCode(_previousChar);
      _chunks[_chunks.length - 1] =
          StringBufferHolder(buffer, createLineStartsFast(buffer));
      if (_previousChar == 0x0D) {
        _cr++;
      }
    }
  }
}
