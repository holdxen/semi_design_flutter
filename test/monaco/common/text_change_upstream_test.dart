// Upstream: `src/vs/editor/test/common/model/textChange.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart target: `TextChange` / `compressConsecutiveTextChanges` /
// `TextChangeCompressor` (`lib/src/monaco/textbuffer/text_change.dart`, 1:1
// port of `src/vs/editor/common/core/textChange.ts`).
//
// The upstream test file builds its own `assertCompression` harness and asserts
// two invariants on the compressed change list:
//   1. applying the compressed changes to the initial text yields the final
//      text (redo direction), and
//   2. applying their inverse edits to the final text yields the initial text
//      (undo direction).
// Both invariants are ported verbatim, as are the `simple 1/2`, `complex1` and
// `gen1..gen6` literals. The generator code after `gen6` is dead upstream
// (`GENERATE_TESTS = false`) and is not ported (no assertion).
//
// The upstream `issue #118041` case for `TextChange.write` / `TextChange.read`
// is ported too (round-trip of a U+FEFF old text). The commented-out
// `issue #118041` compressor case is commented out upstream, so it is not
// ported (no expectation to copy).
//
// Also covered by upstream: nothing else. Note this file partially overlaps
// `test/monaco/textbuffer/text_change_eol_test.dart` (which exercises the
// compressor with its own, non-upstream-derived matrix); the cases here are the
// upstream literals and carry the upstream provenance.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/text_change.dart';

class _GeneratedEdit {
  const _GeneratedEdit({
    required this.offset,
    required this.length,
    required this.text,
  });

  final int offset;
  final int length;
  final String text;
}

String _substr(String s, int start, [int? length]) {
  if (start < 0) start = 0;
  if (start > s.length) start = s.length;
  final int end =
      length == null ? s.length : (start + length < s.length ? start + length : s.length);
  return s.substring(start, end);
}

String _getResultingContent(
    String initialContent, List<_GeneratedEdit> edits) {
  String content = initialContent;
  for (int i = edits.length - 1; i >= 0; i--) {
    content = _substr(content, 0, edits[i].offset) +
        edits[i].text +
        _substr(content, edits[i].offset + edits[i].length);
  }
  return content;
}

List<TextChange> _getTextChanges(
    String initialContent, List<_GeneratedEdit> edits) {
  String content = initialContent;
  final List<TextChange> changes = <TextChange>[];
  int deltaOffset = 0;

  for (final _GeneratedEdit edit in edits) {
    final int position = edit.offset + deltaOffset;
    final int length = edit.length;
    final String text = edit.text;

    final String oldText = _substr(content, position, length);

    content = _substr(content, 0, position) +
        text +
        _substr(content, position + length);

    changes.add(TextChange(edit.offset, oldText, position, text));

    deltaOffset += text.length - length;
  }

  return changes;
}

void _assertCompression(
  String initialText,
  List<_GeneratedEdit> edit1,
  List<_GeneratedEdit> edit2,
) {
  final String tmpText = _getResultingContent(initialText, edit1);
  final List<TextChange> chg1 = _getTextChanges(initialText, edit1);

  final String finalText = _getResultingContent(tmpText, edit2);
  final List<TextChange> chg2 = _getTextChanges(tmpText, edit2);

  final List<TextChange> compressedTextChanges =
      compressConsecutiveTextChanges(chg1, chg2);

  // Check that the compression was correct (redo direction).
  final List<_GeneratedEdit> compressedDoTextEdits = <_GeneratedEdit>[
    for (final TextChange change in compressedTextChanges)
      _GeneratedEdit(
        offset: change.oldPosition,
        length: change.oldLength,
        text: change.newText,
      ),
  ];
  final String actualDoResult =
      _getResultingContent(initialText, compressedDoTextEdits);
  expect(actualDoResult, finalText);

  // Undo direction.
  final List<_GeneratedEdit> compressedUndoTextEdits = <_GeneratedEdit>[
    for (final TextChange change in compressedTextChanges)
      _GeneratedEdit(
        offset: change.newPosition,
        length: change.newLength,
        text: change.oldText,
      ),
  ];
  final String actualUndoResult =
      _getResultingContent(finalText, compressedUndoTextEdits);
  expect(actualUndoResult, initialText);
}

void main() {
  group('TextChangeCompressor '
      '(upstream common/model/textChange.test.ts)', () {
    test('simple 1', () {
      _assertCompression(
        '',
        <_GeneratedEdit>[const _GeneratedEdit(offset: 0, length: 0, text: 'h')],
        <_GeneratedEdit>[const _GeneratedEdit(offset: 1, length: 0, text: 'e')],
      );
    });

    test('simple 2', () {
      _assertCompression(
        '|',
        <_GeneratedEdit>[const _GeneratedEdit(offset: 0, length: 0, text: 'h')],
        <_GeneratedEdit>[const _GeneratedEdit(offset: 2, length: 0, text: 'e')],
      );
    });

    test('complex1', () {
      _assertCompression(
        'abcdefghij',
        <_GeneratedEdit>[
          const _GeneratedEdit(offset: 0, length: 3, text: 'qh'),
          const _GeneratedEdit(offset: 5, length: 0, text: '1'),
          const _GeneratedEdit(offset: 8, length: 2, text: 'X'),
        ],
        <_GeneratedEdit>[
          const _GeneratedEdit(offset: 1, length: 0, text: 'Z'),
          const _GeneratedEdit(offset: 3, length: 3, text: 'Y'),
        ],
      );
    });

    test('gen1', () {
      _assertCompression(
        'kxm',
        <_GeneratedEdit>[const _GeneratedEdit(offset: 0, length: 1, text: 'tod_neu')],
        <_GeneratedEdit>[const _GeneratedEdit(offset: 1, length: 2, text: 'sag_e')],
      );
    });

    test('gen2', () {
      _assertCompression(
        'kpb_r_v',
        <_GeneratedEdit>[const _GeneratedEdit(offset: 5, length: 2, text: 'a_jvf_l')],
        <_GeneratedEdit>[const _GeneratedEdit(offset: 10, length: 2, text: 'w')],
      );
    });

    test('gen3', () {
      _assertCompression(
        'slu_w',
        <_GeneratedEdit>[const _GeneratedEdit(offset: 4, length: 1, text: '_wfw')],
        <_GeneratedEdit>[const _GeneratedEdit(offset: 3, length: 5, text: '')],
      );
    });

    test('gen4', () {
      _assertCompression(
        '_e',
        <_GeneratedEdit>[const _GeneratedEdit(offset: 2, length: 0, text: 'zo_b')],
        <_GeneratedEdit>[const _GeneratedEdit(offset: 1, length: 3, text: 'tra')],
      );
    });

    test('gen5', () {
      _assertCompression(
        'ssn_',
        <_GeneratedEdit>[const _GeneratedEdit(offset: 0, length: 2, text: 'tat_nwe')],
        <_GeneratedEdit>[const _GeneratedEdit(offset: 2, length: 6, text: 'jm')],
      );
    });

    test('gen6', () {
      _assertCompression(
        'kl_nru',
        <_GeneratedEdit>[const _GeneratedEdit(offset: 4, length: 1, text: '')],
        <_GeneratedEdit>[const _GeneratedEdit(offset: 1, length: 4, text: '__ut')],
      );
    });
  });

  group('TextChange (upstream common/model/textChange.test.ts)', () {
    test('issue #118041: unicode character undo bug', () {
      const TextChange textChange = TextChange(428, '\uFEFF', 428, '');
      final Uint8List buff = Uint8List(textChange.writeSize());
      textChange.write(buff, 0);
      final List<TextChange> actual = <TextChange>[];
      TextChange.read(buff, 0, actual);
      expect(actual, hasLength(1));
      expect(actual[0].oldPosition, textChange.oldPosition);
      expect(actual[0].oldText, textChange.oldText);
      expect(actual[0].newPosition, textChange.newPosition);
      expect(actual[0].newText, textChange.newText);
    });
  });
}
