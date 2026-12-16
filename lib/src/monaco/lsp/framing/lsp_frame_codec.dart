// Base-protocol framing for LSP: `Content-Length` headers plus a UTF-8 body.
//
// The decoder is incremental: bytes may arrive split at arbitrary boundaries
// (a header split mid-name, a body split mid-UTF-8 sequence, multiple frames in
// one chunk). Malformed headers/bodies raise [LspProtocolError] rather than
// being skipped, so the connection can terminate instead of desynchronising.

import 'dart:convert';

import '../lsp_errors.dart';

/// Encodes and decodes LSP base-protocol frames.
class LspFrameCodec {
  LspFrameCodec({
    this.maxMessageBytes = defaultMaxMessageBytes,
    this.maxHeaderBytes = defaultMaxHeaderBytes,
  });

  /// Default maximum body size (64 MiB), matching the design document.
  static const int defaultMaxMessageBytes = 64 * 1024 * 1024;

  /// Maximum bytes accepted for the header block before a terminator appears.
  static const int defaultMaxHeaderBytes = 16 * 1024;

  final int maxMessageBytes;
  final int maxHeaderBytes;

  final List<int> _buffer = <int>[];
  int? _contentLength;

  /// Encodes [message] into a complete LSP frame (`Content-Length` + body).
  ///
  /// `Content-Length` counts UTF-8 bytes, not UTF-16 code units, so non-ASCII
  /// payloads are framed correctly.
  static List<int> encodeFrame(Map<String, Object?> message) {
    final List<int> body = utf8.encode(jsonEncode(message));
    final List<int> header = ascii.encode(
      'Content-Length: ${body.length}\r\n\r\n',
    );
    return <int>[...header, ...body];
  }

  /// Feeds [chunk] into the decoder and returns every complete JSON message.
  ///
  /// Throws [LspProtocolError] for a bad header, an oversized message, invalid
  /// UTF-8/JSON, or a body that is not a JSON object.
  List<Map<String, Object?>> add(List<int> chunk) {
    final List<Map<String, Object?>> messages = <Map<String, Object?>>[];
    if (chunk.isNotEmpty) _buffer.addAll(chunk);

    while (true) {
      if (_contentLength == null) {
        final int headerEnd = _indexOfHeaderEnd();
        if (headerEnd < 0) {
          if (_buffer.length > maxHeaderBytes) {
            throw LspProtocolError(
              'LSP header exceeds $maxHeaderBytes bytes without a terminator',
            );
          }
          break;
        }
        final List<int> headerBytes = _buffer.sublist(0, headerEnd);
        _buffer.removeRange(0, headerEnd + 4);
        final int length = _parseContentLength(headerBytes);
        if (length > maxMessageBytes) {
          throw LspProtocolError(
            'LSP message of $length bytes exceeds the $maxMessageBytes byte '
            'limit',
          );
        }
        _contentLength = length;
      }

      final int length = _contentLength!;
      if (_buffer.length < length) break;

      final List<int> bodyBytes = _buffer.sublist(0, length);
      _buffer.removeRange(0, length);
      _contentLength = null;

      final String body;
      try {
        body = utf8.decode(bodyBytes);
      } on FormatException catch (error) {
        throw LspProtocolError(
          'Invalid UTF-8 in LSP message body: ${error.message}',
        );
      }

      final Object? decoded;
      try {
        decoded = jsonDecode(body);
      } on FormatException catch (error) {
        throw LspProtocolError(
          'Invalid JSON in LSP message body: ${error.message}',
        );
      }
      if (decoded is! Map) {
        throw LspProtocolError(
          'LSP message body must be a JSON object, got ${decoded.runtimeType}',
        );
      }
      messages.add(Map<String, Object?>.from(decoded));
    }

    return messages;
  }

  /// Drops any partial frame. Used when a connection is torn down.
  void reset() {
    _buffer.clear();
    _contentLength = null;
  }

  int _indexOfHeaderEnd() {
    for (int i = 0; i + 3 < _buffer.length; i++) {
      if (_buffer[i] == 0x0D &&
          _buffer[i + 1] == 0x0A &&
          _buffer[i + 2] == 0x0D &&
          _buffer[i + 3] == 0x0A) {
        return i;
      }
    }
    return -1;
  }

  int _parseContentLength(List<int> headerBytes) {
    if (headerBytes.isEmpty) {
      throw const LspProtocolError('Empty LSP message header');
    }
    final String header = latin1.decode(headerBytes);
    int? contentLength;
    for (final String line in header.split('\r\n')) {
      if (line.isEmpty) continue;
      final int colon = line.indexOf(':');
      if (colon <= 0) {
        throw LspProtocolError('Malformed LSP header line: "$line"');
      }
      final String name = line.substring(0, colon).trim().toLowerCase();
      final String value = line.substring(colon + 1).trim();
      if (name == 'content-length') {
        final int? parsed = int.tryParse(value);
        if (parsed == null || parsed < 0) {
          throw LspProtocolError(
            'Invalid Content-Length header value: "$value"',
          );
        }
        if (contentLength != null && contentLength != parsed) {
          throw const LspProtocolError('Conflicting Content-Length headers');
        }
        contentLength = parsed;
      }
      // `Content-Type` and unknown headers are ignored, as required by LSP.
    }
    if (contentLength == null) {
      throw const LspProtocolError('Missing Content-Length header');
    }
    return contentLength;
  }
}
