// Upstream: `src/vs/editor/test/common/model/model.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart targets:
//  * `TextModel` (`lib/src/monaco/editor_view/text_model.dart`) — `getValue`,
//    `getLineCount`/`getLineContent`, `getValueInRange`,
//    `getValueLengthInRange`, `applyEdits`;
//  * `Document` / `PieceTreeTextBuffer` (`lib/src/monaco/textbuffer/`) — the
//    buffer the wrapper delegates to;
//  * `getWordAtPosition` (`lib/src/monaco/language/document_highlight.dart`) —
//    upstream `TextModel.getWordAtPosition` with the default word definition
//    (the Dart port exposes it as a free function taking the `Document`);
//  * edit operations are built as `ValidAnnotatedEditOperation`
//    (`lib/src/monaco/textbuffer/model_types.dart`), the Dart equivalent of
//    upstream `EditOperation.insert/delete` (`IIdentifiedSingleEditOperation`).
//
// Port scope (32 upstream `test(...)` cases):
//  * 21 ported: the 17 value/editing cases of `Editor Model - Model`, the 3
//    `Editor Model - Model Line Separators` cases, and
//    `Editor Model - Words › Get word at position`.
//  * 9 skipped: every `... eventing` case of `Editor Model - Model`. They assert
//    `ModelRawContentChangedEvent` (ModelRawLineChanged/ModelRawLinesInserted/
//    ModelRawLinesDeleted/ModelRawFlush) captured through
//    `TextModel.registerViewModel(spyViewModel)`. The Dart port has no
//    `IViewModel` registration and no raw change stream — it exposes only the
//    aggregated `onDidChangeContent` event — so the expected objects have no
//    equivalent observatory (README gap 11).
//  * 2 skipped: `Editor Model - Words › getWordAtPosition at embedded language
//    boundaries` and `Editor Model - Words › issue #61296` need multi-language
//    tokenization (`TokenizationRegistry`/`ILanguageService`) and per-token
//    language ids; the port has no embedded-language token stream (README gap 5).
//
// Adaptation notes (no expectation comes from the Dart implementation):
//  * upstream `createTextModel` normalizes the text through
//    `PieceTreeTextBufferBuilder`, including EOL detection (`_getEOL`: CRLF
//    only when CR-based endings are the strict majority). The Dart
//    `TextModel.createFromString` builder implements the same detection, so the
//    upstream `getValue()` literals (LF in the first two suites, CRLF in
//    `Bug 13333`) are asserted verbatim.
//  * upstream `EditOperation.insert(position, text)` / `delete(range)` /
//    `replace(range, text)` are `[]` ranges with the text, `delete` is a
//    replacement with empty text; all are spelled as
//    `ValidAnnotatedEditOperation` below.
//  * `issue #46342` asserts the `ISingleEditOperation` list returned by
//    `applyEdits(operations, true)`; the Dart `applyEdits(..., computeUndoEdits:
//    true)` returns the same inverse operations, whose `range` is the upstream
//    `Range` object compared with `deepStrictEqual`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/language/document_highlight.dart'
    show WordAtPosition, getWordAtPosition;
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart'
    show IValidEditOperation, ValidAnnotatedEditOperation;
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _line1 = 'My First Line';
const String _line2 = '\t\tMy Second Line';
const String _line3 = '    Third Line';
const String _line4 = '';
const String _line5 = '1';

/// Upstream `createTextModel(text)` for the shared mixed-EOL fixture.
TextModel _createModel() => TextModel.createFromString(
  '$_line1\r\n$_line2\n$_line3\n$_line4\r\n$_line5',
);

ValidAnnotatedEditOperation _insert(Position position, String text) =>
    ValidAnnotatedEditOperation(
      null,
      Range(
        position.lineNumber,
        position.column,
        position.lineNumber,
        position.column,
      ),
      text,
      false, // forceMoveMarkers
      false, // isAutoWhitespaceEdit
      false, // isTracked
    );

ValidAnnotatedEditOperation _delete(Range range) =>
    ValidAnnotatedEditOperation(null, range, '', false, false, false);

void main() {
  group('Editor Model - Model (upstream common/model/model.test.ts)', () {
    late TextModel model;

    setUp(() {
      model = _createModel();
    });

    tearDown(() {
      model.dispose();
    });

    // --------- insert text

    test('model getValue', () {
      expect(model.getValue(), '$_line1\n$_line2\n$_line3\n$_line4\n$_line5');
    });

    test('model insert empty text', () {
      model.applyEdits(<ValidAnnotatedEditOperation>[
        _insert(const Position(1, 1), ''),
      ]);
      expect(model.getLineCount(), 5);
      expect(model.getLineContent(1), 'My First Line');
    });

    test('model insert text without newline 1', () {
      model.applyEdits(<ValidAnnotatedEditOperation>[
        _insert(const Position(1, 1), 'foo '),
      ]);
      expect(model.getLineCount(), 5);
      expect(model.getLineContent(1), 'foo My First Line');
    });

    test('model insert text without newline 2', () {
      model.applyEdits(<ValidAnnotatedEditOperation>[
        _insert(const Position(1, 3), ' foo'),
      ]);
      expect(model.getLineCount(), 5);
      expect(model.getLineContent(1), 'My foo First Line');
    });

    test('model insert text with one newline', () {
      model.applyEdits(<ValidAnnotatedEditOperation>[
        _insert(const Position(1, 3), ' new line\nNo longer'),
      ]);
      expect(model.getLineCount(), 6);
      expect(model.getLineContent(1), 'My new line');
      expect(model.getLineContent(2), 'No longer First Line');
    });

    test('model insert text with two newlines', () {
      model.applyEdits(<ValidAnnotatedEditOperation>[
        _insert(
          const Position(1, 3),
          ' new line\nOne more line in the middle\nNo longer',
        ),
      ]);
      expect(model.getLineCount(), 7);
      expect(model.getLineContent(1), 'My new line');
      expect(model.getLineContent(2), 'One more line in the middle');
      expect(model.getLineContent(3), 'No longer First Line');
    });

    test('model insert text with many newlines', () {
      model.applyEdits(<ValidAnnotatedEditOperation>[
        _insert(const Position(1, 3), '\n\n\n\n'),
      ]);
      expect(model.getLineCount(), 9);
      expect(model.getLineContent(1), 'My');
      expect(model.getLineContent(2), '');
      expect(model.getLineContent(3), '');
      expect(model.getLineContent(4), '');
      expect(model.getLineContent(5), ' First Line');
    });

    // --------- insert text eventing

    test(
      'model insert empty text does not trigger eventing',
      () {
        model.applyEdits(<ValidAnnotatedEditOperation>[
          _insert(const Position(1, 1), ''),
        ]);
      },
      skip:
          'upstream asserts ModelRawContentChangedEvent through '
          'registerViewModel; the Dart port has no IViewModel registration / raw '
          'change stream (README gap 11)',
    );

    test(
      'model insert text without newline eventing',
      () {
        model.applyEdits(<ValidAnnotatedEditOperation>[
          _insert(const Position(1, 1), 'foo '),
        ]);
      },
      skip:
          'upstream asserts ModelRawContentChangedEvent through '
          'registerViewModel; the Dart port has no IViewModel registration / raw '
          'change stream (README gap 11)',
    );

    test(
      'model insert text with one newline eventing',
      () {
        model.applyEdits(<ValidAnnotatedEditOperation>[
          _insert(const Position(1, 3), ' new line\nNo longer'),
        ]);
      },
      skip:
          'upstream asserts ModelRawContentChangedEvent through '
          'registerViewModel; the Dart port has no IViewModel registration / raw '
          'change stream (README gap 11)',
    );

    // --------- delete text

    test('model delete empty text', () {
      model.applyEdits(<ValidAnnotatedEditOperation>[
        _delete(Range(1, 1, 1, 1)),
      ]);
      expect(model.getLineCount(), 5);
      expect(model.getLineContent(1), 'My First Line');
    });

    test('model delete text from one line', () {
      model.applyEdits(<ValidAnnotatedEditOperation>[
        _delete(Range(1, 1, 1, 2)),
      ]);
      expect(model.getLineCount(), 5);
      expect(model.getLineContent(1), 'y First Line');
    });

    test('model delete text from one line 2', () {
      model.applyEdits(<ValidAnnotatedEditOperation>[
        _insert(const Position(1, 1), 'a'),
      ]);
      expect(model.getLineContent(1), 'aMy First Line');

      model.applyEdits(<ValidAnnotatedEditOperation>[
        _delete(Range(1, 2, 1, 4)),
      ]);
      expect(model.getLineCount(), 5);
      expect(model.getLineContent(1), 'a First Line');
    });

    test('model delete all text from a line', () {
      model.applyEdits(<ValidAnnotatedEditOperation>[
        _delete(Range(1, 1, 1, 14)),
      ]);
      expect(model.getLineCount(), 5);
      expect(model.getLineContent(1), '');
    });

    test('model delete text from two lines', () {
      model.applyEdits(<ValidAnnotatedEditOperation>[
        _delete(Range(1, 4, 2, 6)),
      ]);
      expect(model.getLineCount(), 4);
      expect(model.getLineContent(1), 'My Second Line');
    });

    test('model delete text from many lines', () {
      model.applyEdits(<ValidAnnotatedEditOperation>[
        _delete(Range(1, 4, 3, 5)),
      ]);
      expect(model.getLineCount(), 3);
      expect(model.getLineContent(1), 'My Third Line');
    });

    test('model delete everything', () {
      model.applyEdits(<ValidAnnotatedEditOperation>[
        _delete(Range(1, 1, 5, 2)),
      ]);
      expect(model.getLineCount(), 1);
      expect(model.getLineContent(1), '');
    });

    // --------- delete text eventing

    test(
      'model delete empty text does not trigger eventing',
      () {
        model.applyEdits(<ValidAnnotatedEditOperation>[
          _delete(Range(1, 1, 1, 1)),
        ]);
      },
      skip:
          'upstream asserts ModelRawContentChangedEvent through '
          'registerViewModel; the Dart port has no IViewModel registration / raw '
          'change stream (README gap 11)',
    );

    test(
      'model delete text from one line eventing',
      () {
        model.applyEdits(<ValidAnnotatedEditOperation>[
          _delete(Range(1, 1, 1, 2)),
        ]);
      },
      skip:
          'upstream asserts ModelRawContentChangedEvent through '
          'registerViewModel; the Dart port has no IViewModel registration / raw '
          'change stream (README gap 11)',
    );

    test(
      'model delete all text from a line eventing',
      () {
        model.applyEdits(<ValidAnnotatedEditOperation>[
          _delete(Range(1, 1, 1, 14)),
        ]);
      },
      skip:
          'upstream asserts ModelRawContentChangedEvent through '
          'registerViewModel; the Dart port has no IViewModel registration / raw '
          'change stream (README gap 11)',
    );

    test(
      'model delete text from two lines eventing',
      () {
        model.applyEdits(<ValidAnnotatedEditOperation>[
          _delete(Range(1, 4, 2, 6)),
        ]);
      },
      skip:
          'upstream asserts ModelRawContentChangedEvent through '
          'registerViewModel; the Dart port has no IViewModel registration / raw '
          'change stream (README gap 11)',
    );

    test(
      'model delete text from many lines eventing',
      () {
        model.applyEdits(<ValidAnnotatedEditOperation>[
          _delete(Range(1, 4, 3, 5)),
        ]);
      },
      skip:
          'upstream asserts ModelRawContentChangedEvent through '
          'registerViewModel; the Dart port has no IViewModel registration / raw '
          'change stream (README gap 11)',
    );

    // --------- getValueInRange

    test('getValueInRange', () {
      expect(model.getValueInRange(Range(1, 1, 1, 1)), '');
      expect(model.getValueInRange(Range(1, 1, 1, 2)), 'M');
      expect(model.getValueInRange(Range(1, 2, 1, 3)), 'y');
      expect(model.getValueInRange(Range(1, 1, 1, 14)), 'My First Line');
      expect(model.getValueInRange(Range(1, 1, 2, 1)), 'My First Line\n');
      expect(model.getValueInRange(Range(1, 1, 2, 2)), 'My First Line\n\t');
      expect(model.getValueInRange(Range(1, 1, 2, 3)), 'My First Line\n\t\t');
      expect(
        model.getValueInRange(Range(1, 1, 2, 17)),
        'My First Line\n\t\tMy Second Line',
      );
      expect(
        model.getValueInRange(Range(1, 1, 3, 1)),
        'My First Line\n\t\tMy Second Line\n',
      );
      expect(
        model.getValueInRange(Range(1, 1, 4, 1)),
        'My First Line\n\t\tMy Second Line\n    Third Line\n',
      );
    });

    // --------- getValueLengthInRange

    test('getValueLengthInRange', () {
      expect(model.getValueLengthInRange(Range(1, 1, 1, 1)), ''.length);
      expect(model.getValueLengthInRange(Range(1, 1, 1, 2)), 'M'.length);
      expect(model.getValueLengthInRange(Range(1, 2, 1, 3)), 'y'.length);
      expect(
        model.getValueLengthInRange(Range(1, 1, 1, 14)),
        'My First Line'.length,
      );
      expect(
        model.getValueLengthInRange(Range(1, 1, 2, 1)),
        'My First Line\n'.length,
      );
      expect(
        model.getValueLengthInRange(Range(1, 1, 2, 2)),
        'My First Line\n\t'.length,
      );
      expect(
        model.getValueLengthInRange(Range(1, 1, 2, 3)),
        'My First Line\n\t\t'.length,
      );
      expect(
        model.getValueLengthInRange(Range(1, 1, 2, 17)),
        'My First Line\n\t\tMy Second Line'.length,
      );
      expect(
        model.getValueLengthInRange(Range(1, 1, 3, 1)),
        'My First Line\n\t\tMy Second Line\n'.length,
      );
      expect(
        model.getValueLengthInRange(Range(1, 1, 4, 1)),
        'My First Line\n\t\tMy Second Line\n    Third Line\n'.length,
      );
    });

    // --------- setValue

    test(
      'setValue eventing',
      () {
        model.setValue('new value');
      },
      skip:
          'upstream asserts a ModelRawFlush event through '
          'registerViewModel; the Dart port has no raw change stream (README '
          'gap 11)',
    );

    test('issue #46342: Maintain edit operation order in applyEdits', () {
      final List<IValidEditOperation> res = model.applyEdits(
        <ValidAnnotatedEditOperation>[
          ValidAnnotatedEditOperation(
            null,
            Range(2, 1, 2, 1),
            'a',
            false,
            false,
            false,
          ),
          ValidAnnotatedEditOperation(
            null,
            Range(1, 1, 1, 1),
            'b',
            false,
            false,
            false,
          ),
        ],
        computeUndoEdits: true,
      );

      expect(res[0].range, Range(2, 1, 2, 2));
      expect(res[1].range, Range(1, 1, 1, 2));
    });
  });

  // --------- Special Unicode LINE SEPARATOR character

  group('Editor Model - Model Line Separators', () {
    late TextModel model;

    setUp(() {
      model = TextModel.createFromString(
        '$_line1\u2028$_line2\n$_line3\u2028$_line4\r\n$_line5',
      );
    });

    tearDown(() {
      model.dispose();
    });

    test('model getValue', () {
      expect(model.getValue(), '$_line1\u2028$_line2\n$_line3\u2028\n$_line5');
    });

    test('model lines', () {
      expect(model.getLineCount(), 3);
    });

    test('Bug 13333:Model should line break on lonely CR too', () {
      final TextModel crModel = TextModel.createFromString(
        'Hello\rWorld!\r\nAnother line',
      );
      expect(crModel.getLineCount(), 3);
      expect(crModel.getValue(), 'Hello\r\nWorld!\r\nAnother line');
      crModel.dispose();
    });
  });

  // --------- Words

  group('Editor Model - Words', () {
    void expectWord(
      TextModel model,
      int column,
      String word,
      int startColumn,
      int endColumn,
    ) {
      final WordAtPosition? existing = getWordAtPosition(
        model.document,
        Position(1, column),
      );
      expect(existing, isNotNull);
      expect(existing!.word, word);
      expect(existing.startColumn, startColumn);
      expect(existing.endColumn, endColumn);
    }

    void expectNoWord(TextModel model, int column) {
      expect(getWordAtPosition(model.document, Position(1, column)), isNull);
    }

    test('Get word at position', () {
      final TextModel model = TextModel.createFromString(
        <String>['This text has some  words. '].join('\n'),
      );
      addTearDown(model.dispose);

      expectWord(model, 1, 'This', 1, 5);
      expectWord(model, 2, 'This', 1, 5);
      expectWord(model, 4, 'This', 1, 5);
      expectWord(model, 5, 'This', 1, 5);
      expectWord(model, 6, 'text', 6, 10);
      expectWord(model, 19, 'some', 15, 19);
      expectNoWord(model, 20);
      expectWord(model, 21, 'words', 21, 26);
      expectWord(model, 26, 'words', 21, 26);
      expectNoWord(model, 27);
      expectNoWord(model, 28);
    });

    test(
      'getWordAtPosition at embedded language boundaries',
      () {
        // Upstream registers an outer/inner language through
        // TokenizationRegistry and asserts per-token language ids drive the word
        // range; the Dart port has no embedded-language token stream.
      },
      skip:
          'needs multi-language TokenizationRegistry/ILanguageService '
          'embedded tokens; the Dart port tokens one language id per model '
          '(README gap 5)',
    );

    test(
      'issue #61296: VS code freezes when editing CSS file with emoji',
      () {
        // Upstream registers a language with a `wordPattern` and asserts
        // positions around a surrogate-pair emoji; the port has no
        // ILanguageConfigurationService wordPattern-by-language plumbing.
      },
      skip:
          'needs a registered language wordPattern through '
          'ILanguageConfigurationService; the Dart port has no per-language '
          'wordPattern registry (README gap 5)',
    );
  });
}
