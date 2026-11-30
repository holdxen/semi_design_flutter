// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/pieceTreeTextBuffer/pieceTreeTextBufferBuilder.ts
// (188 lines). Translated 1:1. Do not refactor.
//
// Adaptations: `ITextBufferFactory` / `ITextBufferBuilder` (model.ts
// interfaces) are narrowed to local abstract markers. model.dart's erased
// ITextBuffer rides along. `substr` -> `substring`.
// ---------------------------------------------------------------------------

import '../../../../base/common/char_code.dart' show CharCode;
import '../../../../base/common/lifecycle.dart' show IDisposable;
import '../../../../base/common/strings.dart' as strings
    show
        UTF8_BOM_CHARACTER,
        containsRTL,
        containsUnusualLineTerminators,
        startsWithUTF8BOM;
import '../../model.dart' show DefaultEndOfLine;
import '../pieceTreeTextBuffer/piece_tree_base.dart'
    show LineStarts, StringBuffer, createLineStarts, createLineStartsFast;
import '../pieceTreeTextBuffer/piece_tree_text_buffer.dart' show ITextBuffer, PieceTreeTextBuffer;

/// 1:1: `interface ITextBufferFactory` — narrow local marker.
abstract class ITextBufferFactory {
  ITextBufferFactoryCreateResult create(int defaultEOL);
  String getFirstLineText(int lengthLimit);
}

/// 1:1: the `{ textBuffer, disposable }` shape `create` returns.
class ITextBufferFactoryCreateResult {
  final ITextBuffer textBuffer;
  final IDisposable disposable;
  ITextBufferFactoryCreateResult(this.textBuffer, this.disposable);
}

/// 1:1: `interface ITextBufferBuilder` — narrow local marker.
abstract class ITextBufferBuilder {
  void acceptChunk(String chunk);
  PieceTreeTextBufferFactory finish([bool normalizeEOL = true]);
}

class PieceTreeTextBufferFactory implements ITextBufferFactory {
  final List<StringBuffer> _chunks;
  final String _bom;
  final int _cr;
  final int _lf;
  final int _crlf;
  final bool _containsRTL;
  final bool _containsUnusualLineTerminators;
  final bool _isBasicASCII;
  final bool _normalizeEOL;

  PieceTreeTextBufferFactory(
      this._chunks,
      this._bom,
      this._cr,
      this._lf,
      this._crlf,
      this._containsRTL,
      this._containsUnusualLineTerminators,
      this._isBasicASCII,
      this._normalizeEOL);

  String _getEOL(int defaultEOL) {
    final int totalEOLCount = _cr + _lf + _crlf;
    final int totalCRCount = _cr + _crlf;
    if (totalEOLCount == 0) {
      // This is an empty file or a file with precisely one line
      return (defaultEOL == DefaultEndOfLine.LF ? '\n' : '\r\n');
    }
    if (totalCRCount > totalEOLCount / 2) {
      // More than half of the file contains \r\n ending lines
      return '\r\n';
    }
    // At least one line more ends in \n
    return '\n';
  }

  @override
  ITextBufferFactoryCreateResult create(int defaultEOL) {
    final String eol = _getEOL(defaultEOL);
    final List<StringBuffer> chunks = _chunks;

    if (_normalizeEOL &&
        ((eol == '\r\n' && (_cr > 0 || _lf > 0)) ||
            (eol == '\n' && (_cr > 0 || _crlf > 0)))) {
      // Normalize pieces
      for (int i = 0, len = chunks.length; i < len; i++) {
        final String str =
            chunks[i].buffer.replaceAll(RegExp(r'\r\n|\r|\n'), eol);
        final List<int> newLineStart = createLineStartsFast(str);
        chunks[i] = StringBuffer(str, newLineStart);
      }
    }

    final PieceTreeTextBuffer textBuffer = PieceTreeTextBuffer(chunks, _bom,
        eol, _containsRTL, _containsUnusualLineTerminators, _isBasicASCII,
        _normalizeEOL);
    return ITextBufferFactoryCreateResult(textBuffer, textBuffer);
  }

  @override
  String getFirstLineText(int lengthLimit) {
    // 1:1: TS `.substr(0, lengthLimit).split(/\r\n|\r|\n/)[0]` — substr
    // clamps the end index; Dart needs the explicit min.
    return _chunks[0].buffer.substring(0, lengthLimit.clamp(0, _chunks[0].buffer.length)).split(RegExp(r'\r\n|\r|\n'))[0];
  }
}

/// 1:1: `export class PieceTreeTextBufferBuilder implements ITextBufferBuilder`.
class PieceTreeTextBufferBuilder implements ITextBufferBuilder {
  final List<StringBuffer> chunks = <StringBuffer>[];
  String BOM = '';

  bool _hasPreviousChar = false;
  int _previousChar = 0;
  final List<int> _tmpLineStarts = <int>[];

  int cr = 0;
  int lf = 0;
  int crlf = 0;
  bool containsRTL = false;
  bool containsUnusualLineTerminators = false;
  bool isBasicASCII = true;

  @override
  void acceptChunk(String chunk) {
    if (chunk.isEmpty) {
      return;
    }

    if (chunks.isEmpty) {
      if (strings.startsWithUTF8BOM(chunk)) {
        BOM = strings.UTF8_BOM_CHARACTER;
        chunk = chunk.substring(1);
      }
    }

    final int lastChar = chunk.codeUnitAt(chunk.length - 1);
    if (lastChar == CharCode.CarriageReturn ||
        (lastChar >= 0xD800 && lastChar <= 0xDBFF)) {
      // last character is \r or a high surrogate => keep it back
      _acceptChunk1(chunk.substring(0, chunk.length - 1), false);
      _hasPreviousChar = true;
      _previousChar = lastChar;
    } else {
      _acceptChunk1(chunk, false);
      _hasPreviousChar = false;
      _previousChar = lastChar;
    }
  }

  void _acceptChunk1(String chunk, bool allowEmptyStrings) {
    if (!allowEmptyStrings && chunk.isEmpty) {
      // Nothing to do
      return;
    }

    if (_hasPreviousChar) {
      _acceptChunk2(String.fromCharCode(_previousChar) + chunk);
    } else {
      _acceptChunk2(chunk);
    }
  }

  void _acceptChunk2(String chunk) {
    final LineStarts lineStarts = createLineStarts(_tmpLineStarts, chunk);

    chunks.add(StringBuffer(chunk, lineStarts.lineStarts));
    cr += lineStarts.cr;
    lf += lineStarts.lf;
    crlf += lineStarts.crlf;

    if (!lineStarts.isBasicASCII) {
      // this chunk contains non basic ASCII characters
      isBasicASCII = false;
      if (!containsRTL) {
        containsRTL = strings.containsRTL(chunk);
      }
      if (!containsUnusualLineTerminators) {
        containsUnusualLineTerminators =
            strings.containsUnusualLineTerminators(chunk);
      }
    }
  }

  @override
  PieceTreeTextBufferFactory finish([bool normalizeEOL = true]) {
    _finish();
    return PieceTreeTextBufferFactory(
        chunks,
        BOM,
        cr,
        lf,
        crlf,
        containsRTL,
        containsUnusualLineTerminators,
        isBasicASCII,
        normalizeEOL);
  }

  void _finish() {
    if (chunks.isEmpty) {
      _acceptChunk1('', true);
    }

    if (_hasPreviousChar) {
      _hasPreviousChar = false;
      // recreate last chunk
      final StringBuffer lastChunk = chunks[chunks.length - 1];
      lastChunk.buffer += String.fromCharCode(_previousChar);
      final List<int> newLineStarts = createLineStartsFast(lastChunk.buffer);
      lastChunk.lineStarts = newLineStarts;
      if (_previousChar == CharCode.CarriageReturn) {
        cr++;
      }
    }
  }
}
