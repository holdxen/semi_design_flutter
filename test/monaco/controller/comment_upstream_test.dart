// Upstream-derived behavior tests for `contrib/comment`.
//
// Every expectation below is ported from VS Code:
//   * src/vs/editor/contrib/comment/test/browser/lineCommentCommand.test.ts
//   * src/vs/editor/contrib/comment/test/browser/blockCommentCommand.test.ts
//   * src/vs/editor/contrib/comment/browser/{comment,lineCommentCommand,
//     blockCommentCommand}.ts
//
// The custom language (`commentMode`) uses the same tokens as the upstream
// tests (`!@#` line comment, `<!@#` / `#@!>` block comment, and `<0` / `0>`
// for the direct block comment command) so the cases can be compared 1:1.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));
Selection sel(int sl, int sc, int el, int ec) => Selection(sl, sc, el, ec);

MonacoEditorController _controller({
  required List<String> lines,
  String? lineComment,
  BlockCommentConfig? blockComment,
  List<Selection> selections = const <Selection>[],
  bool insertSpace = true,
  bool ignoreEmptyLines = true,
}) {
  final LanguageConfigurationRegistry registry = LanguageConfigurationRegistry()
    ..register(
      'commentMode',
      LanguageConfiguration(
        comments: CommentRule(
          lineComment: lineComment,
          blockComment: blockComment,
        ),
      ),
    );
  final MonacoEditorController controller = MonacoEditorController(
    text: lines.join('\n'),
    languageId: 'commentMode',
    languageConfigurations: registry,
    options: MonacoEditorOptions(
      detectIndentation: false,
      tabSize: 4,
      insertSpaces: true,
      extraOptions: <String, Object?>{
        'comments': <String, Object?>{
          'insertSpace': insertSpace,
          'ignoreEmptyLines': ignoreEmptyLines,
        },
      },
    ),
  );
  controller.setSelections(
    selections.isEmpty ? <Selection>[caret(1, 1)] : selections,
  );
  return controller;
}

/// Runs one upstream `testLineCommentCommand` case and checks text + selection.
void _expectLineComment({
  required List<String> lines,
  required List<String> expected,
  required Selection selection,
  required Selection expectedSelection,
  bool insertSpace = true,
  bool ignoreEmptyLines = true,
  String command = 'editor.action.commentLine',
  String? lineComment = '!@#',
  BlockCommentConfig blockComment = const BlockCommentConfig(
    start: '<!@#',
    end: '#@!>',
  ),
}) {
  final MonacoEditorController controller = _controller(
    lines: lines,
    lineComment: lineComment,
    blockComment: blockComment,
    selections: <Selection>[selection],
    insertSpace: insertSpace,
    ignoreEmptyLines: ignoreEmptyLines,
  );
  addTearDown(controller.dispose);
  expect(controller.executeCommand(command), isTrue);
  expect(controller.value, expected.join('\n'));
  expect(controller.primarySelection, expectedSelection);
}

void _expectBlockComment({
  required List<String> lines,
  required List<String> expected,
  required Selection selection,
  required Selection expectedSelection,
  bool insertSpace = true,
}) {
  final MonacoEditorController controller = _controller(
    lines: lines,
    lineComment: '!@#',
    blockComment: const BlockCommentConfig(start: '<0', end: '0>'),
    selections: <Selection>[selection],
    insertSpace: insertSpace,
  );
  addTearDown(controller.dispose);
  expect(controller.executeCommand('editor.action.blockComment'), isTrue);
  expect(controller.value, expected.join('\n'));
  expect(controller.primarySelection, expectedSelection);
}

void main() {
  group('LineCommentCommand (upstream lineCommentCommand.test.ts)', () {
    test('comment single line', () {
      _expectLineComment(
        lines: <String>['some text', '\tsome more text'],
        selection: caret(1, 1),
        expected: <String>['!@# some text', '\tsome more text'],
        expectedSelection: caret(1, 5),
      );
    });

    test('case insensitive', () {
      _expectLineComment(
        lines: <String>['REM some text'],
        selection: caret(1, 1),
        lineComment: 'rem',
        expected: <String>['some text'],
        expectedSelection: caret(1, 1),
      );
    });

    test('detects indentation', () {
      _expectLineComment(
        lines: <String>['\tsome text', '\tsome more text'],
        selection: sel(2, 2, 1, 1),
        expected: <String>['\t!@# some text', '\t!@# some more text'],
        expectedSelection: sel(2, 2, 1, 1),
      );
    });

    test('detects mixed indentation', () {
      _expectLineComment(
        lines: <String>['\tsome text', '    some more text'],
        selection: sel(2, 2, 1, 1),
        expected: <String>['\t!@# some text', '    !@# some more text'],
        expectedSelection: sel(2, 2, 1, 1),
      );
    });

    test('ignores whitespace lines', () {
      _expectLineComment(
        lines: <String>['\tsome text', '\t   ', '', '\tsome more text'],
        selection: sel(4, 2, 1, 1),
        expected: <String>[
          '\t!@# some text',
          '\t   ',
          '',
          '\t!@# some more text',
        ],
        expectedSelection: sel(4, 2, 1, 1),
      );
    });

    test('removes its own', () {
      _expectLineComment(
        lines: <String>['\t!@# some text', '\t   ', '\t\t!@# some more text'],
        selection: sel(3, 2, 1, 1),
        expected: <String>['\tsome text', '\t   ', '\t\tsome more text'],
        expectedSelection: sel(3, 2, 1, 1),
      );
    });

    test('works in only whitespace', () {
      _expectLineComment(
        lines: <String>['\t    ', '\t', '\t\tsome more text'],
        selection: sel(3, 1, 1, 1),
        expected: <String>['\t!@#     ', '\t!@# ', '\t\tsome more text'],
        expectedSelection: sel(3, 1, 1, 1),
      );
    });

    test('bug 9697 - whitespace before comment token', () {
      _expectLineComment(
        lines: <String>['\t !@#first', '\tsecond line'],
        selection: caret(1, 1),
        expected: <String>['\t first', '\tsecond line'],
        expectedSelection: caret(1, 1),
      );
    });

    test('bug 10162 - line comment before caret', () {
      _expectLineComment(
        lines: <String>['first!@#', '\tsecond line'],
        selection: caret(1, 1),
        expected: <String>['!@# first!@#', '\tsecond line'],
        expectedSelection: caret(1, 5),
      );
    });

    test('comment single line - leading whitespace', () {
      _expectLineComment(
        lines: <String>['first!@#', '\tsecond line'],
        selection: sel(2, 3, 2, 1),
        expected: <String>['first!@#', '\t!@# second line'],
        expectedSelection: sel(2, 7, 2, 1),
      );
    });

    test('ignores invisible selection', () {
      _expectLineComment(
        lines: <String>[
          'first',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        selection: sel(2, 1, 1, 1),
        expected: <String>[
          '!@# first',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        expectedSelection: sel(2, 1, 1, 5),
      );
    });

    test('multiple lines', () {
      _expectLineComment(
        lines: <String>[
          'first',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        selection: sel(2, 4, 1, 1),
        expected: <String>[
          '!@# first',
          '!@# \tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        expectedSelection: sel(2, 8, 1, 5),
      );
    });

    test('toggle multiple lines', () {
      _expectLineComment(
        lines: <String>[
          '!@# first',
          '!@# \tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        selection: sel(2, 7, 1, 4),
        expected: <String>[
          'first',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        expectedSelection: sel(2, 3, 1, 1),
      );
    });

    test('issue #35673 - blank line toggle keeps the caret after the token', () {
      _expectLineComment(
        lines: <String>[
          'first',
          '',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        selection: caret(2, 1),
        expected: <String>[
          'first',
          '!@# ',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        expectedSelection: caret(2, 5),
      );
    });

    test('issue #35673 - whitespace-only line toggle', () {
      _expectLineComment(
        lines: <String>[
          'first',
          '\t',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        selection: caret(2, 2),
        expected: <String>[
          'first',
          '\t!@# ',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        expectedSelection: caret(2, 6),
      );
    });

    test('issue #2837 - Add Line Comment with blank lines involved', () {
      _expectLineComment(
        command: 'editor.action.addCommentLine',
        lines: <String>[
          '    if displayName == "":',
          '        displayName = groupName',
          '    description = getAttr(attributes, "description")',
          '    mailAddress = getAttr(attributes, "mail")',
          '',
          '    print "||Group name|%s|" % displayName',
          '    print "||Description|%s|" % description',
          '    print "||Email address|[mailto:%s]|" % mailAddress`',
        ],
        selection: sel(1, 1, 8, 56),
        expected: <String>[
          '    !@# if displayName == "":',
          '    !@#     displayName = groupName',
          '    !@# description = getAttr(attributes, "description")',
          '    !@# mailAddress = getAttr(attributes, "mail")',
          '',
          '    !@# print "||Group name|%s|" % displayName',
          '    !@# print "||Description|%s|" % description',
          '    !@# print "||Email address|[mailto:%s]|" % mailAddress`',
        ],
        expectedSelection: sel(1, 1, 8, 60),
      );
    });

    test('issue #47004 - toggle comments should not move the cursor', () {
      _expectLineComment(
        command: 'editor.action.addCommentLine',
        lines: <String>['    A line', '    Another line'],
        selection: sel(2, 7, 1, 1),
        expected: <String>['    !@# A line', '    !@# Another line'],
        expectedSelection: sel(2, 11, 1, 1),
      );
    });

    test('insertSpace false', () {
      _expectLineComment(
        lines: <String>['some text'],
        selection: caret(1, 1),
        insertSpace: false,
        expected: <String>['!@#some text'],
        expectedSelection: caret(1, 4),
      );
    });

    test('insertSpace false does not remove space', () {
      _expectLineComment(
        lines: <String>['!@#    some text'],
        selection: caret(1, 1),
        insertSpace: false,
        expected: <String>['    some text'],
        expectedSelection: caret(1, 1),
      );
    });
  });

  group('LineCommentCommand ignoreEmptyLines false', () {
    test('does not ignore whitespace lines', () {
      _expectLineComment(
        lines: <String>['\tsome text', '\t   ', '', '\tsome more text'],
        selection: sel(4, 2, 1, 1),
        ignoreEmptyLines: false,
        expected: <String>[
          '!@# \tsome text',
          '!@# \t   ',
          '!@# ',
          '!@# \tsome more text',
        ],
        expectedSelection: sel(4, 6, 1, 5),
      );
    });

    test('removes its own', () {
      _expectLineComment(
        lines: <String>['\t!@# some text', '\t   ', '\t\t!@# some more text'],
        selection: sel(3, 2, 1, 1),
        ignoreEmptyLines: false,
        expected: <String>['\tsome text', '\t   ', '\t\tsome more text'],
        expectedSelection: sel(3, 2, 1, 1),
      );
    });

    test('works in only whitespace', () {
      _expectLineComment(
        lines: <String>['\t    ', '\t', '\t\tsome more text'],
        selection: sel(3, 1, 1, 1),
        ignoreEmptyLines: false,
        expected: <String>['\t!@#     ', '\t!@# ', '\t\tsome more text'],
        expectedSelection: sel(3, 1, 1, 1),
      );
    });
  });

  group('LineCommentCommand as block comment (fallback)', () {
    test('fall back to block comment command', () {
      _expectLineComment(
        lines: <String>[
          'first',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        selection: caret(1, 1),
        lineComment: '',
        blockComment: const BlockCommentConfig(start: '(', end: ')'),
        expected: <String>[
          '( first )',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        expectedSelection: caret(1, 3),
      );
    });

    test('fall back to block comment command - toggle', () {
      _expectLineComment(
        lines: <String>[
          '(first)',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        selection: sel(1, 7, 1, 2),
        lineComment: '',
        blockComment: const BlockCommentConfig(start: '(', end: ')'),
        expected: <String>[
          'first',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        expectedSelection: sel(1, 6, 1, 1),
      );
    });

    test('bug 9513 - expand single line to uncomment auto block', () {
      _expectLineComment(
        lines: <String>[
          'first',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        selection: caret(1, 1),
        lineComment: '',
        blockComment: const BlockCommentConfig(start: '(', end: ')'),
        expected: <String>[
          '( first )',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        expectedSelection: caret(1, 3),
      );
    });

    test('bug 9691 - always expand selection to line boundaries', () {
      _expectLineComment(
        lines: <String>[
          'first',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        selection: sel(3, 2, 1, 3),
        lineComment: '',
        blockComment: const BlockCommentConfig(start: '(', end: ')'),
        expected: <String>[
          '( first',
          '\tsecond line',
          'third line )',
          'fourth line',
          'fifth',
        ],
        expectedSelection: sel(3, 2, 1, 5),
      );
    });

    test('no selection => uses indentation', () {
      _expectLineComment(
        lines: <String>[
          '\t\tfirst\t    ',
          '\t\tsecond line',
          '\tthird line',
          'fourth line',
          '\t\t<!@#fifth#@!>\t\t',
        ],
        selection: caret(1, 1),
        lineComment: null,
        expected: <String>[
          '\t\t<!@# first\t     #@!>',
          '\t\tsecond line',
          '\tthird line',
          'fourth line',
          '\t\t<!@#fifth#@!>\t\t',
        ],
        expectedSelection: caret(1, 1),
      );
    });
  });

  group('BlockCommentCommand (upstream blockCommentCommand.test.ts)', () {
    test('empty selection wraps itself', () {
      _expectBlockComment(
        lines: <String>[
          'first',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        selection: caret(1, 3),
        expected: <String>[
          'fi<0  0>rst',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        expectedSelection: caret(1, 6),
      );
    });

    test('invisible selection ignored', () {
      _expectBlockComment(
        lines: <String>[
          'first',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        selection: sel(2, 1, 1, 1),
        expected: <String>[
          '<0 first',
          ' 0>\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        expectedSelection: sel(1, 4, 2, 1),
      );
    });

    test('bug9511', () {
      _expectBlockComment(
        lines: <String>[
          'first',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        selection: sel(1, 6, 1, 1),
        expected: <String>[
          '<0 first 0>',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        expectedSelection: sel(1, 4, 1, 9),
      );

      _expectBlockComment(
        lines: <String>[
          '<0first0>',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        selection: sel(1, 8, 1, 3),
        expected: <String>[
          'first',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        expectedSelection: sel(1, 1, 1, 6),
      );
    });

    test('one line selection', () {
      _expectBlockComment(
        lines: <String>[
          'first',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        selection: sel(1, 6, 1, 3),
        expected: <String>[
          'fi<0 rst 0>',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        expectedSelection: sel(1, 6, 1, 9),
      );
    });

    test('one line selection toggle', () {
      _expectBlockComment(
        lines: <String>[
          'fi<0rst0>',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        selection: sel(1, 8, 1, 5),
        expected: <String>[
          'first',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        expectedSelection: sel(1, 3, 1, 6),
      );

      _expectBlockComment(
        lines: <String>[
          '<0 first 0>',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        selection: sel(1, 10, 1, 1),
        expected: <String>[
          'first',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        expectedSelection: sel(1, 1, 1, 6),
      );

      _expectBlockComment(
        lines: <String>[
          '<0first0>',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        selection: sel(1, 8, 1, 3),
        expected: <String>[
          'first',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        expectedSelection: sel(1, 1, 1, 6),
      );
    });

    test('multi line selection', () {
      _expectBlockComment(
        lines: <String>[
          'first',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        selection: sel(2, 4, 1, 1),
        expected: <String>[
          '<0 first',
          '\tse 0>cond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        expectedSelection: sel(1, 4, 2, 4),
      );
    });

    test('multi line selection toggle', () {
      _expectBlockComment(
        lines: <String>[
          '<0first',
          '\tse0>cond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        selection: sel(2, 4, 1, 3),
        expected: <String>[
          'first',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        expectedSelection: sel(1, 1, 2, 4),
      );
    });

    test('fuzzy removes', () {
      for (final Selection selection in <Selection>[
        sel(2, 5, 1, 7),
        sel(2, 5, 1, 6),
        sel(2, 5, 1, 5),
        sel(2, 5, 1, 11),
        sel(2, 1, 1, 11),
        sel(2, 7, 1, 11),
      ]) {
        _expectBlockComment(
          lines: <String>['asd <0 qwe', 'asd 0> qwe'],
          selection: selection,
          expected: <String>['asd qwe', 'asd qwe'],
          expectedSelection: sel(1, 5, 2, 4),
        );
      }
    });

    test('bug #30358 - nested blocks are wrapped again', () {
      _expectBlockComment(
        lines: <String>['<0 start 0> middle end'],
        selection: sel(1, 20, 1, 23),
        expected: <String>['<0 start 0> middle <0 end 0>'],
        expectedSelection: sel(1, 23, 1, 26),
      );

      _expectBlockComment(
        lines: <String>['<0 start 0> middle <0 end 0>'],
        selection: sel(1, 13, 1, 19),
        expected: <String>['<0 start 0> <0 middle 0> <0 end 0>'],
        expectedSelection: sel(1, 16, 1, 22),
      );
    });

    test('issue #34618 - caret inside an empty block removes it', () {
      _expectBlockComment(
        lines: <String>['<0  0> middle end'],
        selection: caret(1, 4),
        expected: <String>[' middle end'],
        expectedSelection: caret(1, 1),
      );
    });

    test('insertSpace false', () {
      _expectBlockComment(
        lines: <String>['some text'],
        selection: sel(1, 1, 1, 5),
        insertSpace: false,
        expected: <String>['<0some0> text'],
        expectedSelection: sel(1, 3, 1, 7),
      );
    });

    test('insertSpace false does not remove space', () {
      _expectBlockComment(
        lines: <String>['<0 some 0> text'],
        selection: sel(1, 4, 1, 8),
        insertSpace: false,
        expected: <String>[' some  text'],
        expectedSelection: sel(1, 1, 1, 7),
      );
    });
  });

  group('comment.ts action wiring', () {
    test('multi-cursor comments every cursor and keeps the cursor count', () {
      final MonacoEditorController controller = _controller(
        lines: <String>['a', 'b', 'c'],
        lineComment: '//',
        selections: <Selection>[caret(1, 1), caret(3, 1)],
      );
      addTearDown(controller.dispose);
      expect(controller.executeCommand('editor.action.commentLine'), isTrue);
      expect(controller.value, '// a\nb\n// c');
      expect(controller.selections, <Selection>[caret(1, 4), caret(3, 4)]);
    });

    test('multi-line selection keeps one cursor instead of one per line', () {
      final MonacoEditorController controller = _controller(
        lines: <String>['a', 'b', 'c'],
        lineComment: '//',
        selections: <Selection>[sel(1, 1, 2, 2)],
      );
      addTearDown(controller.dispose);
      expect(controller.executeCommand('editor.action.commentLine'), isTrue);
      expect(controller.value, '// a\n// b\nc');
      expect(controller.selections, hasLength(1));
      // Selection end tracks the second line; the comment tokens shift the
      // start past the insertion.
      expect(controller.primarySelection, sel(1, 4, 2, 5));
    });

    test('comment commands are separate undo steps', () {
      final MonacoEditorController controller = _controller(
        lines: <String>['a', 'b'],
        lineComment: '//',
        selections: <Selection>[caret(1, 1)],
      );
      addTearDown(controller.dispose);
      controller.executeCommand('editor.action.commentLine');
      expect(controller.value, '// a\nb');
      controller.executeCommand('editor.action.commentLine');
      expect(controller.value, 'a\nb');
      controller.executeCommand('undo');
      expect(controller.value, '// a\nb');
      controller.executeCommand('undo');
      expect(controller.value, 'a\nb');
    });

    test('read-only blocks the four comment commands', () {
      final MonacoEditorController controller = _controller(
        lines: <String>['a'],
        lineComment: '//',
        selections: <Selection>[caret(1, 1)],
      );
      addTearDown(controller.dispose);
      controller.options = controller.options.copyWith(readOnly: true);
      for (final String command in <String>[
        'editor.action.commentLine',
        'editor.action.addCommentLine',
        'editor.action.removeCommentLine',
        'editor.action.blockComment',
      ]) {
        expect(controller.executeCommand(command), isFalse, reason: command);
      }
      expect(controller.value, 'a');
    });
  });
}
