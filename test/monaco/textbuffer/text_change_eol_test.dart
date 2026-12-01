// Behaviour matrix for `countEOL` and `compressConsecutiveTextChanges`.
//
// `countEOL` is the input to line-index maintenance; `compress` is what makes
// consecutive typing undo as one step. Both are pure, so the whole matrix runs
// without any widget or buffer setup.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/eol_counter.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/text_change.dart';

void main() {
  group('countEOL', () {
    test('no EOL means the whole text is the first line', () {
      final ({int eolCount, int firstLineLength, int lastLineLength, int eol}) r =
          countEOL('abc');
      expect(r.eolCount, 0);
      expect(r.firstLineLength, 3);
      expect(r.lastLineLength, 3);
      expect(r.eol, StringEOL.unknown);
    });

    test('empty string', () {
      final r = countEOL('');
      expect(r.eolCount, 0);
      expect(r.firstLineLength, 0);
      expect(r.lastLineLength, 0);
      expect(r.eol, StringEOL.unknown);
    });

    test('single LF', () {
      final r = countEOL('ab\ncd');
      expect(r.eolCount, 1);
      expect(r.firstLineLength, 2);
      expect(r.lastLineLength, 2);
      expect(r.eol, StringEOL.lf);
    });

    test('single CRLF counts as one EOL and sets the CRLF bit', () {
      final r = countEOL('ab\r\ncd');
      expect(r.eolCount, 1);
      expect(r.firstLineLength, 2);
      expect(r.lastLineLength, 2);
      expect(r.eol, StringEOL.crlf);
    });

    test('a lone CR is flagged invalid', () {
      final r = countEOL('ab\rcd');
      expect(r.eolCount, 1);
      expect(r.firstLineLength, 2);
      expect(r.eol, StringEOL.invalid);
    });

    test('mixed EOLs OR their bits together', () {
      // \r\n sets CRLF, the later \n sets LF → 2 | 1 == 3.
      final r = countEOL('a\r\nb\nc');
      expect(r.eolCount, 2);
      expect(r.eol, StringEOL.crlf | StringEOL.lf);
    });

    test('trailing EOL leaves an empty last line', () {
      final r = countEOL('ab\n');
      expect(r.eolCount, 1);
      expect(r.firstLineLength, 2);
      expect(r.lastLineLength, 0);
    });

    test('only EOLs', () {
      final r = countEOL('\n\n\n');
      expect(r.eolCount, 3);
      expect(r.firstLineLength, 0);
      expect(r.lastLineLength, 0);
    });

    test('CRLF at the very end', () {
      final r = countEOL('ab\r\n');
      expect(r.eolCount, 1);
      expect(r.eol, StringEOL.crlf);
      expect(r.lastLineLength, 0);
    });

    test('a CR followed by CR is two EOLs, first one invalid', () {
      final r = countEOL('a\r\rb');
      expect(r.eolCount, 2);
      expect(r.eol & StringEOL.invalid, StringEOL.invalid);
    });
  });

  group('compressConsecutiveTextChanges', () {
    test('null previous edits returns the current batch unchanged', () {
      final List<TextChange> curr = <TextChange>[
        const TextChange(0, '', 0, 'a'),
      ];
      expect(compressConsecutiveTextChanges(null, curr), same(curr));
    });

    test('empty previous edits returns the current batch unchanged', () {
      final List<TextChange> curr = <TextChange>[
        const TextChange(0, '', 0, 'a'),
      ];
      expect(compressConsecutiveTextChanges(<TextChange>[], curr), same(curr));
    });

    test('two consecutive inserts merge into one', () {
      // Type 'a' at 0, then 'b' at 1.
      final List<TextChange> prev = <TextChange>[
        const TextChange(0, '', 0, 'a'),
      ];
      final List<TextChange> curr = <TextChange>[
        const TextChange(1, '', 1, 'b'),
      ];
      final List<TextChange> out = compressConsecutiveTextChanges(prev, curr);
      expect(out, hasLength(1));
      expect(out.single.oldPosition, 0);
      expect(out.single.oldText, '');
      expect(out.single.newText, 'ab');
    });

    test('disjoint edits keep their order', () {
      final List<TextChange> prev = <TextChange>[
        const TextChange(0, '', 0, 'a'),
      ];
      final List<TextChange> curr = <TextChange>[
        const TextChange(10, '', 10, 'z'),
      ];
      final List<TextChange> out = compressConsecutiveTextChanges(prev, curr);
      expect(out, hasLength(2));
      expect(out[0].newText, 'a');
      expect(out[1].newText, 'z');
    });

    test('an insert followed by a delete of that text is a no-op', () {
      final List<TextChange> prev = <TextChange>[
        const TextChange(0, '', 0, 'ab'),
      ];
      final List<TextChange> curr = <TextChange>[
        const TextChange(0, 'ab', 0, ''),
      ];
      expect(compressConsecutiveTextChanges(prev, curr), isEmpty,
          reason: 'insert then delete cancels out');
    });

    test('a partial delete leaves a shorter insert', () {
      // Insert 'abc', then delete 'c' (at offset 2 in the new text).
      final List<TextChange> prev = <TextChange>[
        const TextChange(0, '', 0, 'abc'),
      ];
      final List<TextChange> curr = <TextChange>[
        const TextChange(2, 'c', 2, ''),
      ];
      final List<TextChange> out = compressConsecutiveTextChanges(prev, curr);
      expect(out, hasLength(1));
      expect(out.single.oldText, '');
      expect(out.single.newText, 'ab');
    });

    test('a replacement over the same span collapses', () {
      final List<TextChange> prev = <TextChange>[
        const TextChange(2, 'x', 2, 'X'),
      ];
      final List<TextChange> curr = <TextChange>[
        const TextChange(2, 'X', 2, 'Y'),
      ];
      final List<TextChange> out = compressConsecutiveTextChanges(prev, curr);
      expect(out, hasLength(1));
      expect(out.single.oldText, 'x');
      expect(out.single.newText, 'Y');
    });

    test('overlapping deletes split correctly', () {
      // Delete 'abc' then delete 'b' (which no longer exists) — the compressor
      // must rebase the second batch against the original document.
      final List<TextChange> prev = <TextChange>[
        const TextChange(0, 'abc', 0, ''),
      ];
      final List<TextChange> curr = <TextChange>[
        const TextChange(0, 'b', 0, ''),
      ];
      final List<TextChange> out = compressConsecutiveTextChanges(prev, curr);
      // Everything already deleted; the result is the original deletion.
      expect(out, hasLength(1));
      expect(out.single.oldText, contains('b'));
    });

    test('three successive inserts merge into one edit', () {
      List<TextChange> batch = <TextChange>[const TextChange(0, '', 0, 'a')];
      batch = compressConsecutiveTextChanges(batch, <TextChange>[
        const TextChange(1, '', 1, 'b'),
      ]);
      batch = compressConsecutiveTextChanges(batch, <TextChange>[
        const TextChange(2, '', 2, 'c'),
      ]);
      expect(batch, hasLength(1));
      expect(batch.single.newText, 'abc');
    });
  });

  group('TextChange serialization', () {
    test('write / read round-trips', () {
      final TextChange original = const TextChange(3, 'old', 5, 'newer');
      final int size = original.writeSize();
      final Uint8List bytes = Uint8List(size);
      final int end = original.write(bytes, 0);
      expect(end, size);

      final List<TextChange> out = <TextChange>[];
      final int readEnd = TextChange.read(bytes, 0, out);
      expect(readEnd, size);
      expect(out, hasLength(1));
      expect(out.single.oldPosition, 3);
      expect(out.single.oldText, 'old');
      expect(out.single.newPosition, 5);
      expect(out.single.newText, 'newer');
    });

    test('write / read round-trips an empty side', () {
      final TextChange original = const TextChange(0, '', 7, 'x');
      final Uint8List bytes = Uint8List(original.writeSize());
      original.write(bytes, 0);
      final List<TextChange> out = <TextChange>[];
      TextChange.read(bytes, 0, out);
      expect(out.single.oldText, '');
      expect(out.single.newText, 'x');
    });

    test('toString names the operation', () {
      expect(const TextChange(0, '', 0, 'a').toString(), contains('insert'));
      expect(const TextChange(0, 'a', 0, '').toString(), contains('delete'));
      expect(const TextChange(0, 'a', 0, 'b').toString(), contains('replace'));
    });

    test('toString escapes newlines', () {
      expect(const TextChange(0, '', 0, 'a\nb').toString(), contains(r'a\nb'));
    });
  });
}
