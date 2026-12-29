// `ICodeEditor.getConfiguredWordAtPosition` — the option-driven word at a
// position (`codeEditorWidget.ts:465-470`):
//
//     WordOperations.getWordAtPosition(
//       model, options.get(wordSeparators), options.get(wordSegmenterLocales),
//       position)
//
// which is `cursorWordOperations.ts:728-739`: build the separator classifier
// with `getMapForWordSeparators`, take `_findPreviousWordOnLine` then
// `_findNextWordOnLine`, and return the first result that is `WordType.Regular`
// and *contains* the caret inclusively (`start <= column - 1 <= end`). This is
// word-navigation semantics, deliberately NOT the language `wordPattern`
// regex behind the model-level `getWordAtPosition`.
//
// Known limitation pinned here: the port's `WordCharacterClassifier` carries no
// `Intl.Segmenter` data (`word_character_classifier.dart`), so
// `wordSegmenterLocales` reaches the classifier only through the cache key and
// never changes the outcome — upstream would segment CJK text per locale.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/controller/word_part_operations.dart';
import 'package:semi_design_flutter/src/monaco/language/document_highlight.dart'
    show WordAtPosition;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/word_character_classifier.dart'
    show usualWordSeparators;

void _expectWord(
  WordAtPosition? word, {
  required String text,
  required int startColumn,
  required int endColumn,
  String reason = '',
}) {
  expect(word, isNotNull, reason: reason);
  expect(word!.word, text, reason: reason);
  expect(word.startColumn, startColumn, reason: reason);
  expect(word.endColumn, endColumn, reason: reason);
}

void main() {
  group('getConfiguredWordAtPosition (cursorWordOperations.ts:728-739)', () {
    late Document doc;

    setUp(() {
      doc = Document.create('foo bar baz');
    });

    tearDown(() => doc.dispose());

    test('the Regular word containing the caret, inclusive at both edges', () {
      // Columns 1..4 all belong to `foo` (`end` is exclusive, so
      // `column - 1 <= end` holds for the caret right after the `o`).
      for (int column = 1; column <= 4; column++) {
        _expectWord(
          getConfiguredWordAtPosition(
            doc,
            Position(1, column),
            wordSeparators: usualWordSeparators,
          ),
          text: 'foo',
          startColumn: 1,
          endColumn: 4,
          reason: 'column $column',
        );
      }
      // ...and the same for `bar` / `baz`.
      _expectWord(
        getConfiguredWordAtPosition(
          doc,
          const Position(1, 6),
          wordSeparators: usualWordSeparators,
        ),
        text: 'bar',
        startColumn: 5,
        endColumn: 8,
      );
      _expectWord(
        getConfiguredWordAtPosition(
          doc,
          const Position(1, 12),
          wordSeparators: usualWordSeparators,
        ),
        text: 'baz',
        startColumn: 9,
        endColumn: 12,
      );
    });

    test('the caret at the end of the line still belongs to the last word', () {
      final Document line = Document.create('foo');
      addTearDown(line.dispose);
      _expectWord(
        getConfiguredWordAtPosition(
          line,
          const Position(1, 4),
          wordSeparators: usualWordSeparators,
        ),
        text: 'foo',
        startColumn: 1,
        endColumn: 4,
      );
    });

    test('a separator or whitespace run away from any word edge is null', () {
      final Document run = Document.create('foo    bar');
      addTearDown(run.dispose);
      // Four spaces at columns 4-7: the caret on column 6 is 2 away from
      // `foo`'s end (3) and from `bar`'s start (7) → no containing word.
      expect(
        getConfiguredWordAtPosition(
          run,
          const Position(1, 6),
          wordSeparators: usualWordSeparators,
        ),
        isNull,
      );
      // `foo...bar`: the caret on the middle dot touches no Regular word.
      final Document dots = Document.create('foo...bar');
      addTearDown(dots.dispose);
      expect(
        getConfiguredWordAtPosition(
          dots,
          const Position(1, 6),
          wordSeparators: usualWordSeparators,
        ),
        isNull,
      );
      // ...while the first dot still belongs to `foo` (inclusive end edge).
      _expectWord(
        getConfiguredWordAtPosition(
          dots,
          const Position(1, 4),
          wordSeparators: usualWordSeparators,
        ),
        text: 'foo',
        startColumn: 1,
        endColumn: 4,
      );
      // An empty line has no word at all.
      final Document blank = Document.create('foo\n\nbar');
      addTearDown(blank.dispose);
      expect(
        getConfiguredWordAtPosition(
          blank,
          const Position(2, 1),
          wordSeparators: usualWordSeparators,
        ),
        isNull,
      );
    });

    test('the wordSeparators option decides what a word is', () {
      final Document underscore = Document.create('_foo bar');
      addTearDown(underscore.dispose);
      // Default separators: `_` is regular, `_foo` is one word.
      _expectWord(
        getConfiguredWordAtPosition(
          underscore,
          const Position(1, 3),
          wordSeparators: usualWordSeparators,
        ),
        text: '_foo',
        startColumn: 1,
        endColumn: 5,
      );
      // `_` as a separator: the word containing the `f` is `foo`, and the
      // caret on the separator itself touches no Regular word.
      const String separators = '${usualWordSeparators}_';
      _expectWord(
        getConfiguredWordAtPosition(
          underscore,
          const Position(1, 3),
          wordSeparators: separators,
        ),
        text: 'foo',
        startColumn: 2,
        endColumn: 5,
      );
      _expectWord(
        getConfiguredWordAtPosition(
          underscore,
          const Position(1, 4),
          wordSeparators: separators,
        ),
        text: 'foo',
        startColumn: 2,
        endColumn: 5,
      );
      expect(
        getConfiguredWordAtPosition(
          underscore,
          const Position(1, 1),
          wordSeparators: separators,
        ),
        isNull,
      );
    });

    test('wordSegmenterLocales is accepted (and currently inert)', () {
      final Document cjk = Document.create('日本語です');
      addTearDown(cjk.dispose);
      final WordAtPosition? withoutLocales = getConfiguredWordAtPosition(
        cjk,
        const Position(1, 2),
        wordSeparators: usualWordSeparators,
      );
      final WordAtPosition? withJa = getConfiguredWordAtPosition(
        cjk,
        const Position(1, 2),
        wordSeparators: usualWordSeparators,
        wordSegmenterLocales: const <String>['ja'],
      );
      // KNOWN GAP: upstream's `Intl.Segmenter` would split `日本語です` into
      // segments and return the one containing the caret (e.g. `日本`); the
      // port's classifier has no segmenter data, so the whole regular run
      // comes back as one word for every locale.
      _expectWord(withoutLocales, text: '日本語です', startColumn: 1, endColumn: 6);
      _expectWord(
        withJa,
        text: '日本語です',
        startColumn: 1,
        endColumn: 6,
        reason: 'the port ignores locales (word_character_classifier.dart)',
      );
    });
  });

  group('MonacoEditorController.getConfiguredWordAtPosition (codeEditorWidget.ts:465-470)', () {
    test('reads wordSeparators from the editor options', () {
      final MonacoEditorController defaultEditor = MonacoEditorController(
        text: '_foo bar',
      );
      addTearDown(defaultEditor.dispose);
      _expectWord(
        defaultEditor.getConfiguredWordAtPosition(const Position(1, 3)),
        text: '_foo',
        startColumn: 1,
        endColumn: 5,
      );

      final MonacoEditorController customEditor = MonacoEditorController(
        text: '_foo bar',
        options: MonacoEditorOptions(wordSeparators: '_'),
      );
      addTearDown(customEditor.dispose);
      _expectWord(
        customEditor.getConfiguredWordAtPosition(const Position(1, 3)),
        text: 'foo',
        startColumn: 2,
        endColumn: 5,
      );
    });

    test('reads wordSegmenterLocales from extraOptions without breaking', () {
      final MonacoEditorController editor = MonacoEditorController(
        text: '日本語です',
        options: MonacoEditorOptions(
          extraOptions: <String, Object?>{
            'wordSegmenterLocales': <String>['ja'],
          },
        ),
      );
      addTearDown(editor.dispose);
      expect(editor.cursorConfiguration.wordSegmenterLocales, <String>['ja']);
      _expectWord(
        editor.getConfiguredWordAtPosition(const Position(1, 2)),
        text: '日本語です',
        startColumn: 1,
        endColumn: 6,
      );
    });

    test('null when the position is on a blank line', () {
      final MonacoEditorController editor = MonacoEditorController(
        text: 'foo\n\nbar',
      );
      addTearDown(editor.dispose);
      expect(editor.getConfiguredWordAtPosition(const Position(2, 1)), isNull);
    });
  });
}
