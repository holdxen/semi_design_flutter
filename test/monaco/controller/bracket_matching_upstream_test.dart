// Upstream-derived tests for `contrib/bracketMatching`
// (`src/vs/editor/contrib/bracketMatching/browser/bracketMatching.ts`).
//
// The cases and expected positions/selections are taken from VS Code
// `src/vs/editor/contrib/bracketMatching/test/browser/bracketMatching.test.ts`
// (issue #183, issue #1772, issue #43371, issue #45369 and the jump/select/
// remove cases). The Dart port runs the same commands through
// `MonacoEditorController.executeCommand` instead of a test code editor.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

MonacoEditorController _editor(String text) => MonacoEditorController(text: text);

Selection _caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

void _expectCaret(MonacoEditorController controller, int line, int column) {
  final Selection selection = controller.primarySelection;
  expect(
    <int>[
      selection.positionLineNumber,
      selection.positionColumn,
    ],
    <int>[line, column],
  );
}

void _expectSelection(
  MonacoEditorController controller,
  int anchorLine,
  int anchorColumn,
  int activeLine,
  int activeColumn,
) {
  final Selection selection = controller.primarySelection;
  expect(
    <int>[
      selection.selectionStartLineNumber,
      selection.selectionStartColumn,
      selection.positionLineNumber,
      selection.positionColumn,
    ],
    <int>[anchorLine, anchorColumn, activeLine, activeColumn],
  );
}

void main() {
  group('upstream bracketMatching.test.ts', () {
    test('issue #183: jump to matching bracket position', () {
      final MonacoEditorController controller =
          _editor('var x = (3 + (5-7)) + ((5+3)+5);');
      addTearDown(controller.dispose);
      void jump() => expect(
            controller.executeCommand('editor.action.jumpToBracket'),
            isTrue,
          );

      // Start on a closing bracket: jumps to the matching open bracket.
      controller.setSelections(<Selection>[_caret(1, 20)]);
      jump();
      _expectCaret(controller, 1, 9);
      jump();
      _expectCaret(controller, 1, 19);
      jump();
      _expectCaret(controller, 1, 9);

      // Start on an opening bracket: jumps to the matching close bracket.
      controller.setSelections(<Selection>[_caret(1, 23)]);
      jump();
      _expectCaret(controller, 1, 31);
      jump();
      _expectCaret(controller, 1, 23);
      jump();
      _expectCaret(controller, 1, 31);
    });

    test('Jump to next bracket', () {
      final MonacoEditorController controller =
          _editor('var x = (3 + (5-7)); y();');
      addTearDown(controller.dispose);
      void jump() => controller.executeCommand('editor.action.jumpToBracket');

      // Positions between brackets jump to the enclosing / next bracket.
      controller.setSelections(<Selection>[_caret(1, 16)]);
      jump();
      _expectCaret(controller, 1, 18);
      jump();
      _expectCaret(controller, 1, 14);
      jump();
      _expectCaret(controller, 1, 18);

      // Outside all brackets: jumps to the very next bracket.
      controller.setSelections(<Selection>[_caret(1, 21)]);
      jump();
      _expectCaret(controller, 1, 23);
      jump();
      _expectCaret(controller, 1, 24);
      jump();
      _expectCaret(controller, 1, 23);

      // Do not break if no brackets are available.
      controller.setSelections(<Selection>[_caret(1, 26)]);
      jump();
      _expectCaret(controller, 1, 26);
    });

    test('Select to next bracket', () {
      final MonacoEditorController controller =
          _editor('var x = (3 + (5-7)); y();');
      addTearDown(controller.dispose);
      void select([bool selectBrackets = true]) => expect(
            controller.executeCommand(
              'editor.action.selectToBracket',
              <String, Object?>{'selectBrackets': selectBrackets},
            ),
            isTrue,
          );

      // Start position in open brackets.
      controller.setSelections(<Selection>[_caret(1, 9)]);
      select();
      _expectSelection(controller, 1, 9, 1, 20);

      // Start position in close brackets: selects backwards.
      controller.setSelections(<Selection>[_caret(1, 20)]);
      select();
      _expectSelection(controller, 1, 20, 1, 9);

      // Start position between brackets.
      controller.setSelections(<Selection>[_caret(1, 16)]);
      select();
      _expectSelection(controller, 1, 14, 1, 19);

      // Start position outside brackets.
      controller.setSelections(<Selection>[_caret(1, 21)]);
      select();
      _expectSelection(controller, 1, 23, 1, 25);

      // Do not break if no brackets are available.
      controller.setSelections(<Selection>[_caret(1, 26)]);
      select();
      _expectSelection(controller, 1, 26, 1, 26);
    });

    test('issue #1772: jump to enclosing brackets', () {
      final String text = <String>[
        'const x = {',
        '    something: [0, 1, 2],',
        '    another: true,',
        '    somethingmore: [0, 2, 4]',
        '};',
      ].join('\n');
      final MonacoEditorController controller = _editor(text);
      addTearDown(controller.dispose);

      controller.setSelections(<Selection>[_caret(3, 5)]);
      controller.executeCommand('editor.action.jumpToBracket');
      _expectCaret(controller, 5, 1);
    });

    test('issue #43371: argument to not select brackets', () {
      final String text = <String>[
        'const x = {',
        '    something: [0, 1, 2],',
        '    another: true,',
        '    somethingmore: [0, 2, 4]',
        '};',
      ].join('\n');
      final MonacoEditorController controller = _editor(text);
      addTearDown(controller.dispose);

      controller.setSelections(<Selection>[_caret(3, 5)]);
      controller.executeCommand(
        'editor.action.selectToBracket',
        <String, Object?>{'selectBrackets': false},
      );
      _expectSelection(controller, 1, 12, 5, 1);
    });

    test('issue #45369: Select to Bracket with multicursor', () {
      final MonacoEditorController controller = _editor('{  }   {   }   { }');
      addTearDown(controller.dispose);
      void select() => controller.executeCommand('editor.action.selectToBracket');

      // Cursors inside brackets become selections of the entire bracket pair.
      controller.setSelections(<Selection>[
        _caret(1, 3),
        _caret(1, 10),
        _caret(1, 17),
      ]);
      select();
      expect(
        controller.selections
            .map((Selection s) => <int>[
                  s.selectionStartLineNumber,
                  s.selectionStartColumn,
                  s.positionLineNumber,
                  s.positionColumn,
                ])
            .toList(),
        <List<int>>[
          <int>[1, 1, 1, 5],
          <int>[1, 8, 1, 13],
          <int>[1, 16, 1, 19],
        ],
      );

      // Cursors to the left of bracket pairs become selections of the pair.
      controller.setSelections(<Selection>[
        _caret(1, 1),
        _caret(1, 6),
        _caret(1, 14),
      ]);
      select();
      expect(
        controller.selections
            .map((Selection s) => <int>[
                  s.selectionStartLineNumber,
                  s.selectionStartColumn,
                  s.positionLineNumber,
                  s.positionColumn,
                ])
            .toList(),
        <List<int>>[
          <int>[1, 1, 1, 5],
          <int>[1, 8, 1, 13],
          <int>[1, 16, 1, 19],
        ],
      );

      // Cursors just right of a bracket pair select backwards.
      controller.setSelections(<Selection>[
        _caret(1, 5),
        _caret(1, 13),
        _caret(1, 19),
      ]);
      select();
      expect(
        controller.selections
            .map((Selection s) => <int>[
                  s.selectionStartLineNumber,
                  s.selectionStartColumn,
                  s.positionLineNumber,
                  s.positionColumn,
                ])
            .toList(),
        <List<int>>[
          <int>[1, 5, 1, 1],
          <int>[1, 13, 1, 8],
          <int>[1, 19, 1, 16],
        ],
      );
    });

    test('Removes brackets', () {
      final MonacoEditorController controller =
          _editor('var x = (3 + (5-7)); y();');
      addTearDown(controller.dispose);

      // Position before the bracket.
      controller.setSelections(<Selection>[_caret(1, 9)]);
      expect(
        controller.executeCommand('editor.action.removeBrackets'),
        isTrue,
      );
      expect(controller.value, 'var x = 3 + (5-7); y();');

      controller.value = 'var x = (3 + (5-7)); y();';

      // Position between brackets: removes the inner, then the outer pair.
      controller.setSelections(<Selection>[_caret(1, 16)]);
      controller.executeCommand('editor.action.removeBrackets');
      expect(controller.value, 'var x = (3 + 5-7); y();');
      controller.executeCommand('editor.action.removeBrackets');
      expect(controller.value, 'var x = 3 + 5-7; y();');
      controller.executeCommand('editor.action.removeBrackets');
      expect(controller.value, 'var x = 3 + 5-7; y();');
    });

    test('Select to Bracket accepts a plain boolean argument', () {
      final MonacoEditorController controller =
          _editor('var x = (3 + (5-7)); y();');
      addTearDown(controller.dispose);

      controller.setSelections(<Selection>[_caret(1, 16)]);
      controller.executeCommand('editor.action.selectToBracket', false);
      // Inside-only selection: after the open bracket (1,15) through the
      // close bracket start (1,18).
      _expectSelection(controller, 1, 15, 1, 18);
    });
  });
}
