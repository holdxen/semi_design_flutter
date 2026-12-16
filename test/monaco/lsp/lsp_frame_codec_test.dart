import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';

List<int> frame(String body, {String headerSuffix = ''}) {
  final List<int> bodyBytes = utf8.encode(body);
  final String headers = headerSuffix.isEmpty
      ? 'Content-Length: ${bodyBytes.length}\r\n'
      : 'Content-Length: ${bodyBytes.length}\r\n$headerSuffix\r\n';
  return <int>[...ascii.encode('$headers\r\n'), ...bodyBytes];
}

void main() {
  group('LspFrameCodec.encodeFrame', () {
    test('writes Content-Length in UTF-8 bytes followed by the JSON body', () {
      final Map<String, Object?> message = <String, Object?>{
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'test/echo',
        'params': <String, Object?>{'text': 'héllo 😀'},
      };
      final List<int> bytes = LspFrameCodec.encodeFrame(message);
      final String text = latin1.decode(bytes);
      expect(text, startsWith('Content-Length: '));
      final int separator = text.indexOf('\r\n\r\n');
      expect(separator, greaterThan(0));
      final String header = text.substring(0, separator);
      final List<int> body = bytes.sublist(separator + 4);
      expect(header, 'Content-Length: ${body.length}');
      // Byte length, not UTF-16 code-unit length: the emoji is 4 UTF-8 bytes.
      expect(body.length, utf8.encode(jsonEncode(message)).length);
      expect(jsonDecode(utf8.decode(body)), message);
    });
  });

  group('LspFrameCodec.add', () {
    test('decodes a complete frame', () {
      final LspFrameCodec codec = LspFrameCodec();
      final List<Map<String, Object?>> messages = codec.add(
        frame('{"jsonrpc":"2.0","id":7,"method":"m"}'),
      );
      expect(messages, hasLength(1));
      expect(messages.single['id'], 7);
      expect(messages.single['method'], 'm');
    });

    test('decodes a frame split across chunks at every boundary', () {
      // Byte-by-byte is the worst case for header and multi-byte body splits.
      final List<int> bytes = frame(
        '{"jsonrpc":"2.0","method":"test/emoji","params":{"text":"😀é"}}',
      );
      final LspFrameCodec codec = LspFrameCodec();
      final List<Map<String, Object?>> messages = <Map<String, Object?>>[];
      for (final int byte in bytes) {
        messages.addAll(codec.add(<int>[byte]));
      }
      expect(messages, hasLength(1));
      expect(messages.single['method'], 'test/emoji');
      expect(
        (messages.single['params'] as Map<String, Object?>)['text'],
        '😀é',
      );
    });

    test('decodes two frames delivered in one chunk (粘包)', () {
      final LspFrameCodec codec = LspFrameCodec();
      final List<int> bytes = <int>[
        ...frame('{"jsonrpc":"2.0","method":"a"}'),
        ...frame('{"jsonrpc":"2.0","method":"b"}'),
      ];
      final List<Map<String, Object?>> messages = codec.add(bytes);
      expect(messages.map((Map<String, Object?> m) => m['method']), <String>[
        'a',
        'b',
      ]);
    });

    test('decodes a frame after a partial header from a previous chunk', () {
      final LspFrameCodec codec = LspFrameCodec();
      final List<int> bytes = frame('{"jsonrpc":"2.0","method":"x"}');
      final int split = bytes.indexOf(0x0D) + 2;
      expect(codec.add(bytes.sublist(0, split)), isEmpty);
      final List<Map<String, Object?>> messages = codec.add(
        bytes.sublist(split),
      );
      expect(messages.single['method'], 'x');
    });

    test('accepts lowercase headers, Content-Type and unknown headers', () {
      final LspFrameCodec codec = LspFrameCodec();
      final List<int> bytes = frame(
        '{"jsonrpc":"2.0","method":"ok"}',
        headerSuffix:
            'content-type: application/vscode-jsonrpc; charset=utf-8\r\n'
            'X-Custom: ignored',
      );
      final List<Map<String, Object?>> messages = codec.add(bytes);
      expect(messages.single['method'], 'ok');
    });

    test('rejects a malformed header line', () {
      final LspFrameCodec codec = LspFrameCodec();
      expect(
        () => codec.add(latin1.encode('NotAHeader\r\n\r\n{}')),
        throwsA(
          isA<LspProtocolError>().having(
            (LspProtocolError e) => e.message,
            'message',
            contains('Malformed LSP header'),
          ),
        ),
      );
    });

    test('rejects a missing Content-Length header', () {
      final LspFrameCodec codec = LspFrameCodec();
      expect(
        () => codec.add(latin1.encode('Content-Type: x\r\n\r\n{}')),
        throwsA(
          isA<LspProtocolError>().having(
            (LspProtocolError e) => e.message,
            'message',
            contains('Missing Content-Length'),
          ),
        ),
      );
    });

    test('rejects an invalid Content-Length value', () {
      final LspFrameCodec codec = LspFrameCodec();
      expect(
        () => codec.add(latin1.encode('Content-Length: nope\r\n\r\n{}')),
        throwsA(isA<LspProtocolError>()),
      );
      expect(
        () => codec.add(latin1.encode('Content-Length: -3\r\n\r\n{}')),
        throwsA(isA<LspProtocolError>()),
      );
    });

    test('rejects conflicting duplicate Content-Length headers', () {
      final LspFrameCodec codec = LspFrameCodec();
      expect(
        () => codec.add(
          latin1.encode('Content-Length: 2\r\nContent-Length: 3\r\n\r\n{}'),
        ),
        throwsA(
          isA<LspProtocolError>().having(
            (LspProtocolError e) => e.message,
            'message',
            contains('Conflicting Content-Length'),
          ),
        ),
      );
    });

    test('rejects a body that is not valid JSON', () {
      final LspFrameCodec codec = LspFrameCodec();
      expect(
        () => codec.add(frame('{not json')),
        throwsA(
          isA<LspProtocolError>().having(
            (LspProtocolError e) => e.message,
            'message',
            contains('Invalid JSON'),
          ),
        ),
      );
    });

    test('rejects a JSON body that is not an object', () {
      final LspFrameCodec codec = LspFrameCodec();
      expect(
        () => codec.add(frame('[1,2,3]')),
        throwsA(
          isA<LspProtocolError>().having(
            (LspProtocolError e) => e.message,
            'message',
            contains('must be a JSON object'),
          ),
        ),
      );
    });

    test('rejects invalid UTF-8 in the body', () {
      final LspFrameCodec codec = LspFrameCodec();
      final List<int> bytes = <int>[
        ...ascii.encode('Content-Length: 2\r\n\r\n'),
        0xFF,
        0xFE,
      ];
      expect(
        () => codec.add(bytes),
        throwsA(
          isA<LspProtocolError>().having(
            (LspProtocolError e) => e.message,
            'message',
            contains('Invalid UTF-8'),
          ),
        ),
      );
    });

    test(
      'rejects a message larger than maxMessageBytes before buffering it',
      () {
        final LspFrameCodec codec = LspFrameCodec(maxMessageBytes: 16);
        final List<int> bytes =
            ascii.encode('Content-Length: 17\r\n\r\n') +
            List<int>.filled(17, 0x20);
        expect(
          () => codec.add(bytes),
          throwsA(
            isA<LspProtocolError>().having(
              (LspProtocolError e) => e.message,
              'message',
              contains('exceeds the 16 byte limit'),
            ),
          ),
        );
      },
    );

    test('rejects an unterminated header larger than maxHeaderBytes', () {
      final LspFrameCodec codec = LspFrameCodec(maxHeaderBytes: 32);
      expect(
        () => codec.add(ascii.encode('X-Long: ${'a' * 64}')),
        throwsA(
          isA<LspProtocolError>().having(
            (LspProtocolError e) => e.message,
            'message',
            contains('without a terminator'),
          ),
        ),
      );
    });

    test('reset drops a partial frame', () {
      final LspFrameCodec codec = LspFrameCodec();
      final List<int> bytes = frame('{"jsonrpc":"2.0","method":"x"}');
      expect(codec.add(bytes.sublist(0, 10)), isEmpty);
      codec.reset();
      final List<Map<String, Object?>> messages = codec.add(bytes);
      expect(messages.single['method'], 'x');
    });
  });
}
