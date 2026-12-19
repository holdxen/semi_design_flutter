// `editor.action.indentationToSpaces` / `editor.action.indentationToTabs` /
// `editor.action.detectIndentation`
// (`contrib/indentation/browser/indentation.ts`).
//
// Expectations come from upstream, not from this port:
//
//  * `src/vs/editor/contrib/indentation/test/browser/indentation.test.ts`
//    suites "Change Indentation to Spaces" / "Change Indentation to Tabs":
//    the same line arrays, `tabSize` and tracked selections as
//    `testIndentationToSpacesCommand` / `testIndentationToTabsCommand`.
//  * The action bodies (`IndentationToSpacesAction.run`,
//    `IndentationToTabsAction.run`, `DetectIndentation.run`): every line's
//    leading whitespace is rewritten, the selection is tracked through the
//    edits, and the *model* options are updated (`insertSpaces` for the two
//    conversions; `tabSize` + `insertSpaces` from `guessIndentation` for
//    `DetectIndentation`, whose action has no precondition and therefore runs
//    on a read-only editor too).
//
// The three remaining actions in the file (`editor.action.indentUsingTabs`,
// `editor.action.indentUsingSpaces`, `editor.action.changeTabDisplaySize`)
// need an `IQuickInputService` tab-size picker that this port does not have;
// the last test pins that they stay unregistered (honest gap, not a claim the
// upstream behavior is reproduced).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection _caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

MonacoEditorController _controller(
  List<String> lines, {
  int tabSize = 4,
  bool insertSpaces = true,
  bool detectIndentation = false,
}) {
  return MonacoEditorController(
    text: lines.join('\n'),
    languageId: 'plaintext',
    options: MonacoEditorOptions(
      detectIndentation: detectIndentation,
      tabSize: tabSize,
      insertSpaces: insertSpaces,
    ),
  );
}

void main() {
  group('editor.action.indentationToSpaces', () {
    test('multiple tabs (upstream indentation.test.ts tabSize 2)', () {
      // Upstream "Change Indentation to Spaces - TypeScript/Javascript"
      // > "multiple tabs": tabs become `tabSize` spaces in the leading run
      // only (a tab after the first non-whitespace character is kept), and the
      // tracked selection moves by the length delta of the replaced run.
      final MonacoEditorController controller = _controller(<String>[
        '\t\tfirst\t',
        '\tsecond  \t line \t',
        '\t\t\t third line',
        ' \tfourth line',
        'fifth',
      ], tabSize: 2);
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[_caret(1, 5)]);
      expect(
        controller.executeCommand('editor.action.indentationToSpaces'),
        isTrue,
      );
      expect(
        controller.value,
        <String>[
          '    first\t',
          '  second  \t line \t',
          '       third line',
          '   fourth line',
          'fifth',
        ].join('\n'),
      );
      expect(controller.primarySelection, _caret(1, 7));
    });

    test('single tabs (upstream indentation.test.ts tabSize 4)', () {
      final MonacoEditorController controller = _controller(<String>[
        'first',
        'second line',
        'third line',
        '\tfourth line',
        '\tfifth',
      ]);
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[_caret(2, 3)]);
      expect(
        controller.executeCommand('editor.action.indentationToSpaces'),
        isTrue,
      );
      expect(
        controller.value,
        <String>[
          'first',
          'second line',
          'third line',
          '    fourth line',
          '    fifth',
        ].join('\n'),
      );
      // Line 2 has no indentation to convert, so the selection is unchanged.
      expect(controller.primarySelection, _caret(2, 3));
    });

    test('whitespace-only lines convert to the line end', () {
      // `getIndentationEditOperations`: a whitespace-only line has
      // `getLineFirstNonWhitespaceColumn === 0`, so the edit runs to
      // `getLineMaxColumn`.
      final MonacoEditorController controller = _controller(<String>[
        '\t\t\t',
        '\t',
        '\t\t',
      ], tabSize: 2);
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[_caret(1, 4)]);
      expect(
        controller.executeCommand('editor.action.indentationToSpaces'),
        isTrue,
      );
      expect(controller.value, <String>['      ', '  ', '    '].join('\n'));
      expect(controller.primarySelection, _caret(1, 7));
    });
  });

  group('editor.action.indentationToTabs', () {
    test('multiple spaces (upstream indentation.test.ts tabSize 2)', () {
      // Upstream "Change Indentation to Tabs - TypeScript/Javascript"
      // > "multiple spaces": a global `spaces`-run replace turns every
      // complete `tabSize` run into a tab and leaves the remainder as spaces.
      final MonacoEditorController controller = _controller(
        <String>[
          '      first   ',
          '  second     line \t',
          '       third line',
          '   fourth line',
          'fifth',
        ],
        tabSize: 2,
        insertSpaces: true,
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[_caret(1, 8)]);
      expect(
        controller.executeCommand('editor.action.indentationToTabs'),
        isTrue,
      );
      expect(
        controller.value,
        <String>[
          '\t\t\tfirst   ',
          '\tsecond     line \t',
          '\t\t\t third line',
          '\t fourth line',
          'fifth',
        ].join('\n'),
      );
      expect(controller.primarySelection, _caret(1, 5));
    });

    test('updates the model insertSpaces option, not the editor option', () {
      // `IndentationToTabsAction.run` ends with
      // `model.updateOptions({ insertSpaces: false })`; the editor option
      // (`MonacoEditorOptions.insertSpaces`) is untouched.
      final MonacoEditorController controller = _controller(<String>[
        '    first',
      ]);
      addTearDown(controller.dispose);
      expect(controller.insertSpaces, isTrue);
      expect(
        controller.executeCommand('editor.action.indentationToTabs'),
        isTrue,
      );
      expect(controller.value, '\tfirst');
      expect(controller.insertSpaces, isFalse);
      expect(controller.tabSize, 4);
      expect(controller.options.insertSpaces, isTrue);
    });
  });

  group('editor.action.detectIndentation', () {
    test('re-guesses the content indentation regardless of the option', () {
      // `DetectIndentation.run` calls `model.detectIndentation(insertSpaces,
      // tabSize)` with the *creation* options as defaults; it does not read the
      // model's `detectIndentation` flag. The lines below vote for 2 spaces.
      final MonacoEditorController controller = _controller(
        <String>['  a', '    b', '  c'],
        tabSize: 8,
        insertSpaces: false,
        detectIndentation: false,
      );
      addTearDown(controller.dispose);
      expect(controller.tabSize, 8);
      expect(controller.insertSpaces, isFalse);
      expect(
        controller.executeCommand('editor.action.detectIndentation'),
        isTrue,
      );
      expect(controller.tabSize, 2);
      expect(controller.insertSpaces, isTrue);
      expect(controller.value, '  a\n    b\n  c');
    });

    test('has no writable precondition (runs on a read-only editor)', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '  a\n    b',
        languageId: 'plaintext',
        options: MonacoEditorOptions(
          detectIndentation: false,
          tabSize: 8,
          readOnly: true,
        ),
      );
      addTearDown(controller.dispose);
      expect(
        controller.executeCommand('editor.action.detectIndentation'),
        isTrue,
      );
      expect(controller.tabSize, 2);
    });
  });

  group('remaining indentation actions (quick-input picker gap)', () {
    test('the three tab-size picker actions are not registered', () {
      // `IndentUsingTabs`, `IndentUsingSpaces` and `ChangeTabDisplaySize`
      // delegate to `IQuickInputService.pick([1..8])`; the port has no
      // quick-input service, so `executeCommand` reports them as missing
      // instead of silently doing nothing.
      final MonacoEditorController controller = _controller(<String>['abc']);
      addTearDown(controller.dispose);
      for (final String id in <String>[
        'editor.action.indentUsingTabs',
        'editor.action.indentUsingSpaces',
        'editor.action.changeTabDisplaySize',
      ]) {
        expect(controller.executeCommand(id), isFalse, reason: id);
        expect(
          controller.registeredCommandIds,
          isNot(contains(id)),
          reason: id,
        );
      }
      // The implemented ids are both registered and discoverable.
      for (final String id in <String>[
        'editor.action.indentationToSpaces',
        'editor.action.indentationToTabs',
        'editor.action.detectIndentation',
      ]) {
        expect(controller.registeredCommandIds, contains(id), reason: id);
        expect(
          MonacoCommandCatalog.builtIn.metadataFor(id),
          isNotNull,
          reason: id,
        );
      }
    });
  });
}
