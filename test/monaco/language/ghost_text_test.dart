// Upstream-derived tests for `computeGhostText` / `GhostText` and
// `getSecondaryEdits` (VS Code `bfbf12b35b9`,
// `src/vs/editor/contrib/inlineCompletions/`):
//
// * `test/browser/computeGhostText.test.ts`: every case of the upstream unit
//   test is replayed against `computeGhostText(edit, model, mode)` and its
//   `render(text, debug: true)` output compared with the upstream expectation
//   (`prefix` / `subword` mode; an object expectation means `prefix` returns
//   `undefined`).
// * `test/browser/getSecondaryEdits.test.ts`: the four upstream cases
//   (common prefix containing a surrogate pair, basic mirror edit, and the two
//   "cursor not on the same line as primary edit" cases).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/diff/string_edit.dart';
import 'package:semi_design_flutter/src/monaco/language/ghost_text.dart';
import 'package:semi_design_flutter/src/monaco/language/inline_completion.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// 1:1: the upstream test helper `getOutput(text, suggestion)`: `[...]` marks
/// the replacement range in [text].
String? _getOutput(
  String text,
  String suggestion,
  MonacoInlineSuggestMode mode,
) {
  final int rangeStartOffset = text.indexOf('[');
  final int rangeEndOffset = text.indexOf(']') - 1;
  final String cleanedText = text.replaceAll('[', '').replaceAll(']', '');
  final Document tempModel = Document.create(cleanedText);
  final Range range = Range.fromPositions(
    tempModel.getPositionAt(rangeStartOffset),
    tempModel.getPositionAt(rangeEndOffset),
  );
  final GhostText? result = computeGhostText(
    edit: TextReplacement(range, suggestion),
    model: tempModel,
    mode: mode,
  );
  return result?.render(cleanedText, debug: true);
}

String _describe(String? value) => value ?? 'undefined';

void main() {
  group('computeGhostText (computeGhostText.test.ts)', () {
    // Each case: input, suggestion, prefix expectation, subword expectation.
    // `null` means upstream `undefined`.
    final List<(String, String, String?, String?)> cases =
        <(String, String, String?, String?)>[
          // Basic
          ('[foo]baz', 'foobar', 'foo[bar]baz', 'foo[bar]baz'),
          ('[aaa]aaa', 'aaaaaa', 'aaa[aaa]aaa', 'aaa[aaa]aaa'),
          ('[foo]baz', 'boobar', null, null),
          ('[foo]foo', 'foofoo', 'foo[foo]foo', 'foo[foo]foo'),
          ('foo[]', 'bar\nhello', 'foo[bar\nhello]', 'foo[bar\nhello]'),
          // Empty ghost text
          ('[foo]', 'foo', 'foo', 'foo'),
          // Whitespace (indentation)
          ('[ foo]', 'foobar', ' foo[bar]', ' foo[bar]'),
          ('[\tfoo]', 'foobar', '\tfoo[bar]', '\tfoo[bar]'),
          ('[\t foo]', '\tfoobar', '\t foo[bar]', '\t foo[bar]'),
          ('[\tfoo]', '\t\tfoobar', null, '\t[\t]foo[bar]'),
          ('[\t]', '\t\tfoobar', '\t[\tfoobar]', '\t[\tfoobar]'),
          ('\t[]', '\t', '\t[\t]', '\t[\t]'),
          ('\t[\t]', '', '\t\t', '\t\t'),
          ('[ ]', 'return 1', ' [return 1]', ' [return 1]'),
          // Whitespace (outside of indentation)
          ('bar[ foo]', 'foobar', null, null),
          ('bar[\tfoo]', 'foobar', null, null),
          // Unsupported case
          ('fo[o\n]', 'x\nbar', null, null),
          // New line
          ('fo[o\n]', 'o\nbar', 'foo\n[bar]', 'foo\n[bar]'),
          // Multi part diffing
          ('foo[()]', '(x);', null, 'foo([x])[;]'),
          ('[\tfoo]', '\t\tfoobar', null, '\t[\t]foo[bar]'),
          ('[(y ===)]', '(y === 1) { f(); }', null, '(y ===[ 1])[ { f(); }]'),
          ('[(y ==)]', '(y === 1) { f(); }', null, '(y ==[= 1])[ { f(); }]'),
          // Multi part diffing 1
          ('[if () ()]', 'if (1 == f()) ()', null, 'if ([1 == f()]) ()'),
          // Multi part diffing 2
          ('[)]', '())', null, '[(])[)]'),
          ('[))]', '(())', null, '[((]))'),
          // Parenthesis matching
          (
            '[console.log()]',
            'console.log({ label: "(" })',
            null,
            'console.log([{ label: "(" }])',
          ),
        ];

    for (final (
          String input,
          String suggestion,
          String? prefix,
          String? subword,
        )
        in cases) {
      test('${input.replaceAll('\n', r'\n').replaceAll('\t', r'\t')} + '
          '${suggestion.replaceAll('\n', r'\n').replaceAll('\t', r'\t')}', () {
        expect(
          _describe(
            _getOutput(input, suggestion, MonacoInlineSuggestMode.prefix),
          ),
          _describe(prefix),
          reason: 'prefix mode',
        );
        expect(
          _describe(
            _getOutput(input, suggestion, MonacoInlineSuggestMode.subword),
          ),
          _describe(subword),
          reason: 'subword mode',
        );
      });
    }

    test('a diff over 5000 characters yields no ghost text', () {
      // `smartDiff` returns undefined when either string exceeds 5000 chars
      // (`computeGhostText.ts:163`).
      final String longText = '${'a' * 5001}[]';
      expect(
        _getOutput(longText, 'a' * 5002, MonacoInlineSuggestMode.subword),
        isNull,
      );
    });

    test('subwordSmart suppresses ghost text before the cursor', () {
      // `computeGhostText.ts:91-94`: with `mode: 'subwordSmart'` and a cursor
      // on the edited line, an insert before the cursor returns undefined.
      final Document model = Document.create('foo');
      final TextReplacement edit = TextReplacement(Range(1, 1, 1, 4), 'foobar');
      final GhostText? before = computeGhostText(
        edit: edit,
        model: model,
        mode: MonacoInlineSuggestMode.subwordSmart,
        cursorPosition: const Position(1, 4),
      );
      expect(before, isNotNull);
      expect(before!.render('foo', debug: true), 'foo[bar]');
      final GhostText? suppressed = computeGhostText(
        edit: TextReplacement(Range(1, 1, 1, 1), 'xfoo'),
        model: model,
        mode: MonacoInlineSuggestMode.subwordSmart,
        cursorPosition: const Position(1, 4),
      );
      expect(suppressed, isNull);
    });

    test('GhostText renderForScreenReader and lineCount', () {
      // `GhostText.renderForScreenReader` / `lineCount`
      // (`ghostText.ts:42-58`).
      final GhostText ghost = GhostText(1, <GhostTextPart>[
        GhostTextPart(2, 'ab', false),
        GhostTextPart(4, 'cd\nef', false),
      ]);
      expect(ghost.isEmpty, isFalse);
      expect(ghost.lineCount, 2);
      expect(ghost.renderForScreenReader('a_X_cY'), 'ab_Xcd\nef');
    });
  });

  group('getSecondaryEdits (getSecondaryEdits.test.ts)', () {
    test('preserves a common prefix containing a surrogate pair', () {
      final Document textModel = Document.create('😀a\n😀a');
      final List<Position> positions = <Position>[
        const Position(1, 4),
        const Position(2, 4),
      ];
      final TextReplacement primaryEdit = TextReplacement(
        Range(1, 1, 1, 4),
        '😀ab',
      );
      final List<TextReplacement> secondaryEdits =
          inlineCompletionSecondaryEdits(textModel, positions, primaryEdit);
      final TextEdit edit = TextEdit.fromParallelReplacementsUnsorted(
        <TextReplacement>[primaryEdit, ...secondaryEdits],
      );
      expect(secondaryEdits, hasLength(1));
      expect(secondaryEdits.single.range, Range(2, 4, 2, 4));
      expect(secondaryEdits.single.text, 'b');
      expect(edit.applyToString(textModel.getValue()), '😀ab\n😀ab');
    });

    test('basic', () {
      final Document textModel = Document.create(
        'function fib(\nfunction fib(',
      );
      final List<Position> positions = <Position>[
        const Position(1, 14),
        const Position(2, 14),
      ];
      final TextReplacement primaryEdit = TextReplacement(
        Range(1, 1, 1, 14),
        'function fib() {',
      );
      final List<TextReplacement> secondaryEdits =
          inlineCompletionSecondaryEdits(textModel, positions, primaryEdit);
      expect(secondaryEdits, hasLength(1));
      expect(secondaryEdits.single.range, Range(2, 14, 2, 14));
      expect(secondaryEdits.single.text, ') {');
      textModel.dispose();
    });

    test('cursor not on same line as primary edit 1', () {
      final Document textModel = Document.create(
        'function fib(\n\nfunction fib(\n',
      );
      final List<Position> positions = <Position>[
        const Position(2, 1),
        const Position(4, 1),
      ];
      final TextReplacement primaryEdit = TextReplacement(
        Range(1, 1, 2, 1),
        'function fib() {\n\treturn 0;\n}',
      );
      final List<TextReplacement> secondaryEdits =
          inlineCompletionSecondaryEdits(textModel, positions, primaryEdit);
      // `'...ction fib(❰\n↦) {\n\t... 0;\n}❱'` in the upstream expectation:
      // the replaced `\n` at the end of line 3 turns into `) {\n\treturn 0;\n}`.
      expect(secondaryEdits, hasLength(1));
      expect(secondaryEdits.single.range, Range(3, 14, 4, 1));
      expect(secondaryEdits.single.text, ') {\n\treturn 0;\n}');
      textModel.dispose();
    });

    test('cursor not on same line as primary edit 2', () {
      final Document textModel = Document.create(
        'class A {\n\nclass B {\n\nfunction f() {}',
      );
      final List<Position> positions = <Position>[
        const Position(2, 1),
        const Position(4, 1),
      ];
      final TextReplacement primaryEdit = TextReplacement(
        Range(1, 1, 2, 1),
        'class A {\n\tpublic x: number = 0;\n   public y: number = 0;\n}',
      );
      final List<TextReplacement> secondaryEdits =
          inlineCompletionSecondaryEdits(textModel, positions, primaryEdit);
      expect(secondaryEdits, hasLength(1));
      expect(secondaryEdits.single.range, Range(4, 1, 4, 1));
      expect(
        secondaryEdits.single.text,
        '\tpublic x: number = 0;\n   public y: number = 0;\n}',
      );
      textModel.dispose();
    });

    test('a single cursor produces no secondary edits', () {
      final Document textModel = Document.create('foo');
      final List<TextReplacement> secondaryEdits =
          inlineCompletionSecondaryEdits(textModel, <Position>[
            const Position(1, 4),
          ], TextReplacement(Range(1, 1, 1, 4), 'foobar'));
      expect(secondaryEdits, isEmpty);
    });

    test(
      'a secondary cursor with different surrounding context is skipped',
      () {
        final Document textModel = Document.create('abc\nabz');
        final List<TextReplacement> secondaryEdits =
            inlineCompletionSecondaryEdits(textModel, <Position>[
              const Position(1, 4),
              const Position(2, 4),
            ], TextReplacement(Range(1, 1, 1, 4), 'abX'));
        expect(secondaryEdits, isEmpty);
      },
    );
  });
}
