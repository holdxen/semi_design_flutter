// `contrib/inPlaceReplace`: value-set navigation (`BasicInplaceReplace`), the
// editor-worker word-range resolution and the two editor commands.
//
// Reference (VS Code @ bfbf12b35b9):
//   * `src/vs/editor/common/languages/supports/inplaceReplaceSupport.ts` —
//     number/qvalue-set navigation and the default value sets;
//   * `src/vs/editor/common/services/editorWebWorker.ts` `$navigateValueSet` —
//     the collapsed-selection extension and word-range fallback;
//   * `src/vs/editor/contrib/inPlaceReplace/browser/inPlaceReplace.ts` —
//     single-line primary selection only, selection adjustment, undo stops and
//     the 350 ms `valueSetReplacement` highlight;
//   * `src/vs/editor/contrib/inPlaceReplace/browser/inPlaceReplaceCommand.ts` —
//     the cursor-state computer (non-empty selection selects the inserted
//     text, empty selection keeps the caret at
//     `min(originalPositionColumn, insertedEndColumn)`).
//
// Upstream `.up` is "Replace with Previous Value" (`run(source, false)` —
// decrement / previous value set entry) and `.down` is "Replace with Next
// Value" (`run(source, true)` — increment / next entry). The value-set wraparound
// and the "caret inside a multi-digit number only replaces the digit under the
// caret unless the whole number is selected" behaviour are both upstream
// quirks pinned here.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/in_place_replace.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));
Selection sel(int sl, int sc, int el, int ec) => Selection(sl, sc, el, ec);

MonacoEditorController _controller(
  String text, {
  bool readOnly = false,
  LanguageConfigurationRegistry? languageConfigurations,
  String languageId = 'plaintext',
}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    languageConfigurations: languageConfigurations,
    options: readOnly ? MonacoEditorOptions(readOnly: true) : null,
  );
  addTearDown(controller.dispose);
  return controller;
}

void main() {
  group('BasicInplaceReplace value sets', () {
    test('true/false cycles in both directions', () {
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(Range(1, 1, 1, 5), 'true', null, null, true)!
            .value,
        'false',
      );
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(Range(1, 1, 1, 5), 'true', null, null, false)!
            .value,
        'false',
      );
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(Range(1, 1, 1, 6), 'false', null, null, true)!
            .value,
        'true',
      );
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(Range(1, 1, 1, 6), 'false', null, null, false)!
            .value,
        'true',
      );
    });

    test('True/False cycles independently of true/false', () {
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(Range(1, 1, 1, 5), 'True', null, null, true)!
            .value,
        'False',
      );
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(Range(1, 1, 1, 6), 'False', null, null, false)!
            .value,
        'True',
      );
    });

    test('C#-style access modifiers cycle in declaration order and wrap', () {
      const List<String> values = <String>[
        'Private',
        'Public',
        'Friend',
        'ReadOnly',
        'Partial',
        'Protected',
        'WriteOnly',
      ];
      for (int i = 0; i < values.length; i++) {
        final String next = values[(i + 1) % values.length];
        final String previous = values[(i - 1 + values.length) % values.length];
        expect(
          BasicInplaceReplace.instance
              .navigateValueSet(Range(1, 1, 1, 2), values[i], null, null, true)!
              .value,
          next,
          reason: 'next of ${values[i]}',
        );
        expect(
          BasicInplaceReplace.instance
              .navigateValueSet(
                Range(1, 1, 1, 2),
                values[i],
                null,
                null,
                false,
              )!
              .value,
          previous,
          reason: 'previous of ${values[i]}',
        );
      }
    });

    test('lowercase public/protected/private cycle and wrap', () {
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(Range(1, 1, 1, 7), 'public', null, null, true)!
            .value,
        'protected',
      );
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(Range(1, 1, 1, 8), 'protected', null, null, true)!
            .value,
        'private',
      );
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(Range(1, 1, 1, 8), 'private', null, null, true)!
            .value,
        'public',
      );
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(Range(1, 1, 1, 7), 'public', null, null, false)!
            .value,
        'private',
      );
    });

    test('matching is case-sensitive and unknown text yields null', () {
      expect(
        BasicInplaceReplace.instance.navigateValueSet(
          Range(1, 1, 1, 5),
          'TRUE',
          null,
          null,
          true,
        ),
        isNull,
      );
      expect(
        BasicInplaceReplace.instance.navigateValueSet(
          Range(1, 1, 1, 6),
          'echo',
          null,
          null,
          true,
        ),
        isNull,
      );
    });
  });

  group('BasicInplaceReplace numbers', () {
    test('increments and decrements integers', () {
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(Range(1, 1, 1, 1), '1', null, null, true)!
            .value,
        '2',
      );
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(Range(1, 1, 1, 1), '1', null, null, false)!
            .value,
        '0',
      );
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(Range(1, 1, 1, 3), '10', null, null, true)!
            .value,
        '11',
      );
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(Range(1, 1, 1, 3), '10', null, null, false)!
            .value,
        '9',
      );
    });

    test('never decrements zero (but increments it)', () {
      expect(
        BasicInplaceReplace.instance.navigateValueSet(
          Range(1, 1, 1, 1),
          '0',
          null,
          null,
          false,
        ),
        isNull,
      );
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(Range(1, 1, 1, 1), '0', null, null, true)!
            .value,
        '1',
      );
    });

    test('handles negative numbers', () {
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(Range(1, 1, 1, 2), '-1', null, null, true)!
            .value,
        '0',
      );
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(Range(1, 1, 1, 2), '-1', null, null, false)!
            .value,
        '-2',
      );
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(Range(1, 1, 1, 4), '-1.5', null, null, true)!
            .value,
        '-0.5',
      );
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(Range(1, 1, 1, 4), '-1.5', null, null, false)!
            .value,
        '-2.5',
      );
    });

    test('keeps the decimal precision rule for fractions', () {
      // precision = 10^(length - (lastDot + 1)); the step is one whole unit.
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(Range(1, 1, 1, 4), '3.14', null, null, true)!
            .value,
        '4.14',
      );
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(Range(1, 1, 1, 4), '3.14', null, null, false)!
            .value,
        '2.14',
      );
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(Range(1, 1, 1, 3), '0.5', null, null, true)!
            .value,
        '1.5',
      );
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(Range(1, 1, 1, 3), '1.5', null, null, false)!
            .value,
        '0.5',
      );
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(Range(1, 1, 1, 4), '1.99', null, null, true)!
            .value,
        '2.99',
      );
    });

    test(
      'accepts exponent notation and whitespace like JS Number/parseFloat',
      () {
        expect(
          BasicInplaceReplace.instance
              .navigateValueSet(Range(1, 1, 1, 3), '1e3', null, null, true)!
              .value,
          '1001',
        );
        expect(
          BasicInplaceReplace.instance
              .navigateValueSet(Range(1, 1, 1, 3), '1e3', null, null, false)!
              .value,
          '999',
        );
        expect(
          BasicInplaceReplace.instance
              .navigateValueSet(Range(1, 1, 1, 4), ' 12 ', null, null, true)!
              .value,
          '13',
        );
      },
    );

    test('rejects strings Number and parseFloat disagree on', () {
      // Number('0x10') = 16 but parseFloat('0x10') = 0 → upstream returns null.
      expect(
        BasicInplaceReplace.instance.navigateValueSet(
          Range(1, 1, 1, 4),
          '0x10',
          null,
          null,
          true,
        ),
        isNull,
      );
      expect(
        BasicInplaceReplace.instance.navigateValueSet(
          Range(1, 1, 1, 4),
          '12ab',
          null,
          null,
          true,
        ),
        isNull,
      );
      expect(
        BasicInplaceReplace.instance.navigateValueSet(
          Range(1, 1, 1, 2),
          '1e',
          null,
          null,
          true,
        ),
        isNull,
      );
    });
  });

  group('navigateValueSet candidates', () {
    test('tries the selection candidate before the word candidate', () {
      final InplaceReplaceSupportResult? result = BasicInplaceReplace.instance
          .navigateValueSet(
            Range(1, 1, 1, 5),
            'true',
            Range(1, 1, 1, 5),
            'true',
            true,
          );
      expect(result!.range, Range(1, 1, 1, 5));
      expect(result.value, 'false');
    });

    test(
      'falls back to the word range when the selection text has no mapping',
      () {
        final InplaceReplaceSupportResult? result = BasicInplaceReplace.instance
            .navigateValueSet(
              Range(1, 1, 1, 2),
              't',
              Range(1, 1, 1, 5),
              'true',
              true,
            );
        expect(result!.range, Range(1, 1, 1, 5));
        expect(result.value, 'false');
      },
    );

    test('returns null when neither candidate maps', () {
      expect(
        BasicInplaceReplace.instance.navigateValueSet(
          Range(1, 1, 1, 2),
          't',
          Range(1, 1, 1, 5),
          'echo',
          true,
        ),
        isNull,
      );
    });

    test('null/empty candidates are skipped', () {
      expect(
        BasicInplaceReplace.instance
            .navigateValueSet(null, null, Range(1, 1, 1, 5), 'true', true)!
            .value,
        'false',
      );
      expect(
        BasicInplaceReplace.instance.navigateValueSet(
          Range(1, 1, 1, 1),
          '',
          Range(1, 1, 1, 1),
          '',
          true,
        ),
        isNull,
      );
    });
  });

  group('navigateValueSetAtPosition (editor worker)', () {
    test('a collapsed caret falls back to the word at the start position', () {
      final Document model = Document.create('const x = true;');
      addTearDown(model.dispose);
      final InplaceReplaceSupportResult? result = navigateValueSetAtPosition(
        model: model,
        range: Range(1, 12, 1, 12),
        up: true,
      );
      expect(result!.range, Range(1, 11, 1, 15));
      expect(result.value, 'false');
    });

    test('a whole-word selection replaces the selection range', () {
      final Document model = Document.create('x true y');
      addTearDown(model.dispose);
      final InplaceReplaceSupportResult? result = navigateValueSetAtPosition(
        model: model,
        range: Range(1, 3, 1, 7),
        up: true,
      );
      expect(result!.range, Range(1, 3, 1, 7));
      expect(result.value, 'false');
    });

    test('a caret at the end of a value still resolves the word', () {
      final Document model = Document.create('true');
      addTearDown(model.dispose);
      final InplaceReplaceSupportResult? result = navigateValueSetAtPosition(
        model: model,
        range: Range(1, 5, 1, 5),
        up: true,
      );
      expect(result!.range, Range(1, 1, 1, 5));
      expect(result.value, 'false');
    });

    test('a number under the caret only replaces the caret digit', () {
      final Document model = Document.create('10');
      addTearDown(model.dispose);
      final InplaceReplaceSupportResult? result = navigateValueSetAtPosition(
        model: model,
        range: Range(1, 1, 1, 1),
        up: true,
      );
      expect(result!.range, Range(1, 1, 1, 2));
      expect(result.value, '2');
    });

    test('a selected number is incremented as a whole', () {
      final Document model = Document.create('10');
      addTearDown(model.dispose);
      final InplaceReplaceSupportResult? result = navigateValueSetAtPosition(
        model: model,
        range: Range(1, 1, 1, 3),
        up: true,
      );
      expect(result!.range, Range(1, 1, 1, 3));
      expect(result.value, '11');
    });

    test('honours the language wordPattern', () {
      final Document model = Document.create('x-true');
      addTearDown(model.dispose);
      // Default word definition: the caret at column 4 is inside "true".
      final InplaceReplaceSupportResult? defaultResult =
          navigateValueSetAtPosition(
            model: model,
            range: Range(1, 4, 1, 4),
            up: true,
          );
      expect(defaultResult!.range, Range(1, 3, 1, 7));
      expect(defaultResult.value, 'false');
      // A pattern that keeps hyphenated identifiers together treats "x-true"
      // as the word, which is not in any value set.
      expect(
        navigateValueSetAtPosition(
          model: model,
          range: Range(1, 4, 1, 4),
          up: true,
          wordPattern: r'[A-Za-z-]+',
        ),
        isNull,
      );
    });

    test('returns null when the caret is not on a word', () {
      final Document model = Document.create('a  b');
      addTearDown(model.dispose);
      expect(
        navigateValueSetAtPosition(
          model: model,
          range: Range(1, 2, 1, 2),
          up: true,
        ),
        isNull,
      );
      final Document punctuation = Document.create('...');
      addTearDown(punctuation.dispose);
      expect(
        navigateValueSetAtPosition(
          model: punctuation,
          range: Range(1, 2, 1, 2),
          up: true,
        ),
        isNull,
      );
    });
  });

  group('in-place replace commands', () {
    test('.up replaces with the previous value and .down with the next', () {
      final MonacoEditorController previous = _controller('Private');
      previous.setSelections(<Selection>[caret(1, 1)]);
      expect(
        previous.executeCommand('editor.action.inPlaceReplace.up'),
        isTrue,
      );
      expect(previous.value, 'WriteOnly');

      final MonacoEditorController next = _controller('Private');
      next.setSelections(<Selection>[caret(1, 1)]);
      expect(next.executeCommand('editor.action.inPlaceReplace.down'), isTrue);
      expect(next.value, 'Public');
    });

    test('numbers increment for .down and decrement for .up', () {
      final MonacoEditorController down = _controller('5');
      down.setSelections(<Selection>[caret(1, 1)]);
      expect(down.executeCommand('editor.action.inPlaceReplace.down'), isTrue);
      expect(down.value, '6');

      final MonacoEditorController up = _controller('5');
      up.setSelections(<Selection>[caret(1, 1)]);
      expect(up.executeCommand('editor.action.inPlaceReplace.up'), isTrue);
      expect(up.value, '4');
    });

    test('a collapsed caret in a word replaces the whole word and selects it', () {
      final MonacoEditorController controller = _controller('const x = true;');
      controller.setSelections(<Selection>[caret(1, 13)]);
      expect(
        controller.executeCommand('editor.action.inPlaceReplace.down'),
        isTrue,
      );
      expect(controller.value, 'const x = false;');
      // The inserted value "false" is selected: columns 11..16 (end exclusive).
      expect(controller.primarySelection, sel(1, 11, 1, 16));
    });

    test('a whole-word selection selects the inserted value', () {
      final MonacoEditorController controller = _controller('true');
      controller.setSelections(<Selection>[sel(1, 1, 1, 5)]);
      expect(
        controller.executeCommand('editor.action.inPlaceReplace.down'),
        isTrue,
      );
      expect(controller.value, 'false');
      expect(controller.primarySelection, sel(1, 1, 1, 6));
    });

    test('a selected number keeps the whole new value selected', () {
      final MonacoEditorController controller = _controller('10');
      controller.setSelections(<Selection>[sel(1, 1, 1, 3)]);
      expect(
        controller.executeCommand('editor.action.inPlaceReplace.down'),
        isTrue,
      );
      expect(controller.value, '11');
      expect(controller.primarySelection, sel(1, 1, 1, 3));
    });

    test('a collapsed caret in a multi-digit number only replaces the digit '
        'under the caret (upstream quirk)', () {
      final MonacoEditorController controller = _controller('10');
      controller.setSelections(<Selection>[caret(1, 1)]);
      expect(
        controller.executeCommand('editor.action.inPlaceReplace.down'),
        isTrue,
      );
      expect(controller.value, '20');
      // A one-character replacement keeps the collapsed caret where it was.
      expect(controller.primarySelection, caret(1, 1));
    });

    test('a collapsed caret after a single-char number stays after it', () {
      final MonacoEditorController controller = _controller('5');
      controller.setSelections(<Selection>[caret(1, 2)]);
      expect(
        controller.executeCommand('editor.action.inPlaceReplace.down'),
        isTrue,
      );
      expect(controller.value, '6');
      expect(controller.primarySelection, caret(1, 2));
    });

    test('decrementing zero is a no-op', () {
      final MonacoEditorController controller = _controller('0');
      controller.setSelections(<Selection>[caret(1, 1)]);
      final List<MonacoEditorChange> changes = <MonacoEditorChange>[];
      controller.addListener(changes.add);
      expect(
        controller.executeCommand('editor.action.inPlaceReplace.up'),
        isTrue,
      );
      expect(controller.value, '0');
      expect(controller.inPlaceReplaceHighlight, isNull);
      expect(controller.canUndo, isFalse);
      expect(changes, isEmpty);
    });

    test('no mapping is a no-op without undo or highlight', () {
      final MonacoEditorController controller = _controller('echo');
      controller.setSelections(<Selection>[caret(1, 2)]);
      expect(
        controller.executeCommand('editor.action.inPlaceReplace.down'),
        isTrue,
      );
      expect(controller.value, 'echo');
      expect(controller.inPlaceReplaceHighlight, isNull);
      expect(controller.canUndo, isFalse);
    });

    test(
      'a multi-line selection is rejected and leaves the document alone',
      () {
        final MonacoEditorController controller = _controller('true\nfalse');
        controller.setSelections(<Selection>[sel(1, 1, 2, 6)]);
        expect(
          controller.executeCommand('editor.action.inPlaceReplace.down'),
          isTrue,
        );
        expect(controller.value, 'true\nfalse');
        expect(controller.primarySelection, sel(1, 1, 2, 6));
        expect(controller.inPlaceReplaceHighlight, isNull);
        expect(controller.canUndo, isFalse);
      },
    );

    test('read-only models reject the command and the API', () {
      final MonacoEditorController controller = _controller(
        'true',
        readOnly: true,
      );
      controller.setSelections(<Selection>[caret(1, 1)]);
      expect(
        controller.executeCommand('editor.action.inPlaceReplace.down'),
        isFalse,
      );
      expect(controller.replaceWithNextValue(), isFalse);
      expect(controller.replaceWithPreviousValue(), isFalse);
      expect(controller.value, 'true');
      expect(controller.inPlaceReplaceHighlight, isNull);
    });

    test('uses the registered language wordPattern', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register(
            'custom',
            const LanguageConfiguration(wordPattern: r'[A-Za-z-]+'),
          );
      final MonacoEditorController controller = _controller(
        'x-true',
        languageId: 'custom',
        languageConfigurations: registry,
      );
      controller.setSelections(<Selection>[caret(1, 4)]);
      expect(
        controller.executeCommand('editor.action.inPlaceReplace.down'),
        isTrue,
      );
      // "x-true" is one word under the custom pattern and has no mapping.
      expect(controller.value, 'x-true');
      expect(controller.canUndo, isFalse);
    });

    test('sets a valueSetReplacement highlight for 350 ms', () async {
      final MonacoEditorController controller = _controller('true');
      controller.setSelections(<Selection>[caret(1, 1)]);
      final List<MonacoEditorChange> changes = <MonacoEditorChange>[];
      controller.addListener(changes.add);
      expect(
        controller.executeCommand('editor.action.inPlaceReplace.down'),
        isTrue,
      );
      expect(controller.inPlaceReplaceHighlight, Range(1, 1, 1, 6));
      expect(changes.any((MonacoEditorChange c) => c.decorations), isTrue);
      // The highlight has not expired before 350 ms.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(controller.inPlaceReplaceHighlight, Range(1, 1, 1, 6));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(controller.inPlaceReplaceHighlight, isNull);
      expect(changes.last.decorations, isTrue);
    });

    test('a new replacement restarts the highlight timer', () async {
      final MonacoEditorController controller = _controller('1');
      controller.setSelections(<Selection>[caret(1, 1)]);
      expect(
        controller.executeCommand('editor.action.inPlaceReplace.down'),
        isTrue,
      );
      expect(controller.inPlaceReplaceHighlight, Range(1, 1, 1, 2));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(
        controller.executeCommand('editor.action.inPlaceReplace.down'),
        isTrue,
      );
      expect(controller.value, '3');
      expect(controller.inPlaceReplaceHighlight, Range(1, 1, 1, 2));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      // 400 ms after the first replace, but only 200 ms after the second.
      expect(controller.inPlaceReplaceHighlight, Range(1, 1, 1, 2));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(controller.inPlaceReplaceHighlight, isNull);
    });

    test('each replacement is its own undo step', () {
      final MonacoEditorController controller = _controller('1');
      controller.setSelections(<Selection>[caret(1, 1)]);
      expect(
        controller.executeCommand('editor.action.inPlaceReplace.down'),
        isTrue,
      );
      expect(controller.value, '2');
      expect(
        controller.executeCommand('editor.action.inPlaceReplace.down'),
        isTrue,
      );
      expect(controller.value, '3');
      expect(controller.canUndo, isTrue);
      controller.undo();
      expect(controller.value, '2');
      expect(controller.canUndo, isTrue);
      controller.undo();
      expect(controller.value, '1');
      expect(controller.canUndo, isFalse);
    });

    test('the cursor collection collapses to the primary cursor', () {
      final MonacoEditorController controller = _controller('true\nfalse');
      controller.setSelections(<Selection>[sel(1, 1, 1, 5), sel(2, 1, 2, 6)]);
      // The first selection is the primary cursor (`editor.getSelection()`
      // upstream), so the replacement lands on the first word only.
      expect(controller.primarySelection, sel(1, 1, 1, 5));
      expect(
        controller.executeCommand('editor.action.inPlaceReplace.down'),
        isTrue,
      );
      expect(controller.value, 'false\nfalse');
      expect(controller.selections.length, 1);
      expect(controller.primarySelection, sel(1, 1, 1, 6));
    });

    test('reports a content+selection+decoration change', () {
      final MonacoEditorController controller = _controller('true');
      controller.setSelections(<Selection>[caret(1, 1)]);
      final List<MonacoEditorChange> changes = <MonacoEditorChange>[];
      controller.addListener(changes.add);
      expect(
        controller.executeCommand('editor.action.inPlaceReplace.down'),
        isTrue,
      );
      expect(changes.length, 1);
      expect(changes.single.content, isTrue);
      expect(changes.single.selection, isTrue);
      expect(changes.single.decorations, isTrue);
      expect(changes.single.userInitiated, isTrue);
    });
  });
}
