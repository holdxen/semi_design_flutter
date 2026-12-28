// Upstream-derived behavior tests for `comments.lineComment` object form
// `{ comment, noIndent }` (VS Code 1.148.0, HEAD `bfbf12b35b9`).
//
// Upstream sources:
//   * `src/vs/editor/common/languages/languageConfiguration.ts:14-40`:
//     `LineCommentConfig { comment: string; noIndent?: boolean }` ("Whether
//     the comment token should not be indented and placed at the first
//     column. Defaults to false.") and `CommentRule.lineComment?: string |
//     LineCommentConfig | null`.
//   * `src/vs/editor/common/languages/languageConfigurationRegistry.ts:28-33,
//     452-480`: `ICommentsConfiguration { lineCommentToken?,
//     lineCommentNoIndent?, blockCommentStartToken?, blockCommentEndToken? }`;
//     `_handleComments` reads `lineComment.comment` / `lineComment.noIndent`
//     for the object form (`:466-467`).
//   * `src/vs/editor/contrib/comment/browser/lineCommentCommand.ts:115-190`:
//     `_analyzeLines` reads `config?.lineCommentNoIndent ?? false` (`:119`),
//     whitespace-only lines use `commentStrOffset = lineCommentNoIndent ? 0 :
//     lineContent.length` (`:146`), normal lines use `offset =
//     lineCommentNoIndent ? 0 : lineContentStartOffset` (`:151`); the token
//     haystack test (`:155`) and the following-space removal (`:166-171`)
//     keep using `lineContentStartOffset`.
//   * `src/vs/editor/contrib/comment/test/browser/lineCommentCommand.test.ts:51-56,
//     89-100`: `testLineCommentCommandTokenFirstColumn` registers
//     `{ lineComment: { comment: '!@#', noIndent: true }, blockComment:
//     ['<!@#', '#@!>'] }` and the upstream case "comment with token column
//     fixed" expects `\tsome more text` -> `!@# \tsome more text`.
//   * `src/vs/workbench/contrib/codeEditor/common/languageConfigurationExtensionPoint.ts:167-186`:
//     the JSON `language-configuration.json` shape accepts the object form
//     and copies `comment` + `noIndent` (`:176-179`).
//
// The custom language (`commentMode`) uses the same tokens as the upstream
// line comment tests (`!@#` line comment, `<!@#` / `#@!>` block comment).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));
Selection sel(int sl, int sc, int el, int ec) => Selection(sl, sc, el, ec);

const BlockCommentConfig _blockComment = BlockCommentConfig(
  start: '<!@#',
  end: '#@!>',
);

MonacoEditorController _controller({
  required List<String> lines,
  required CommentRule rule,
  List<Selection> selections = const <Selection>[],
  bool insertSpace = true,
  bool ignoreEmptyLines = true,
}) {
  final LanguageConfigurationRegistry registry = LanguageConfigurationRegistry()
    ..register('commentMode', LanguageConfiguration(comments: rule));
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

/// Runs one line comment command and checks text + selection.
void _expectCommand({
  required List<String> lines,
  required CommentRule rule,
  required String command,
  required List<String> expected,
  required Selection expectedSelection,
  Selection? selection,
  bool insertSpace = true,
  bool ignoreEmptyLines = true,
  bool expectExecuted = true,
}) {
  final MonacoEditorController controller = _controller(
    lines: lines,
    rule: rule,
    selections: selection == null
        ? const <Selection>[]
        : <Selection>[selection],
    insertSpace: insertSpace,
    ignoreEmptyLines: ignoreEmptyLines,
  );
  addTearDown(controller.dispose);
  expect(controller.executeCommand(command), expectExecuted);
  expect(controller.value, expected.join('\n'));
  expect(controller.primarySelection, expectedSelection);
}

void main() {
  group('comments.lineComment object form parsing', () {
    test('fromJson maps { comment, noIndent } to CommentRule fields', () {
      // Upstream `languageConfiguration.ts:14-40`: `lineComment` object form;
      // `languageConfigurationRegistry.ts:466-467` copies `comment` and
      // `noIndent`.
      final MonacoLanguageConfiguration parsed =
          MonacoLanguageConfiguration.fromJson(<String, Object?>{
            'comments': <String, Object?>{
              'lineComment': <String, Object?>{
                'comment': '!@#',
                'noIndent': true,
              },
              'blockComment': <Object?>['<!@#', '#@!>'],
            },
          });
      expect(parsed.comments!.lineComment, '!@#');
      expect(parsed.comments!.lineCommentNoIndent, isTrue);
      expect(parsed.comments!.blockComment!.start, '<!@#');
      expect(parsed.comments!.blockComment!.end, '#@!>');

      final LanguageConfiguration port = parsed.toLanguageConfiguration();
      expect(port.comments!.lineComment, '!@#');
      expect(port.comments!.lineCommentNoIndent, isTrue);
    });

    test('fromJson object form without noIndent defaults to false', () {
      // `languageConfiguration.ts:20-24`: `noIndent?: boolean` "Defaults to
      // false"; `lineCommentCommand.ts:119` `config?.lineCommentNoIndent ??
      // false`.
      final MonacoLanguageConfiguration parsed =
          MonacoLanguageConfiguration.fromJson(<String, Object?>{
            'comments': <String, Object?>{
              'lineComment': <String, Object?>{'comment': '//'},
            },
          });
      expect(parsed.comments!.lineComment, '//');
      expect(parsed.comments!.lineCommentNoIndent, isFalse);
    });

    test('fromJson string form keeps the default noIndent false', () {
      // `languageConfigurationRegistry.ts:463-464`: the string form sets only
      // `lineCommentToken` (no `lineCommentNoIndent`).
      final MonacoLanguageConfiguration parsed =
          MonacoLanguageConfiguration.fromJson(<String, Object?>{
            'comments': <String, Object?>{'lineComment': '//'},
          });
      expect(parsed.comments!.lineComment, '//');
      expect(parsed.comments!.lineCommentNoIndent, isFalse);
    });

    test('CommentRule constructor defaults lineCommentNoIndent to false', () {
      expect(const CommentRule(lineComment: '//').lineCommentNoIndent, isFalse);
      expect(
        const CommentRule(
          lineComment: '//',
          lineCommentNoIndent: true,
        ).lineCommentNoIndent,
        isTrue,
      );
    });
  });

  group('LineCommentCommand lineCommentNoIndent (upstream tests)', () {
    test('comment with token column fixed', () {
      // `lineCommentCommand.test.ts:89-100` "comment with token column
      // fixed" (helper at `:51-56`): the indent is left in place and the
      // token is placed at the first column.
      _expectCommand(
        lines: <String>['some text', '\tsome more text'],
        rule: const CommentRule(
          lineComment: '!@#',
          lineCommentNoIndent: true,
          blockComment: _blockComment,
        ),
        command: 'editor.action.commentLine',
        selection: caret(2, 1),
        expected: <String>['some text', '!@# \tsome more text'],
        expectedSelection: caret(2, 5),
      );
    });

    test('indented single line gets the token at column 0', () {
      // `lineCommentCommand.ts:151`: `offset = lineCommentNoIndent ? 0 :
      // lineContentStartOffset`.
      _expectCommand(
        lines: <String>['    some text'],
        rule: const CommentRule(lineComment: '!@#', lineCommentNoIndent: true),
        command: 'editor.action.commentLine',
        selection: caret(1, 1),
        expected: <String>['!@#     some text'],
        expectedSelection: caret(1, 5),
      );
    });

    test('toggle removes the column-0 token and keeps the indent', () {
      // A second toggle tests the token at the first column:
      // `lineCommentCommand.ts:155` checks the haystack at
      // `lineContentStartOffset` (for `!@# \t!@# text` that is offset 4, the
      // indented token), so the column-0 token is removed
      // (`:398-401` `commentStrOffset + 1 .. + commentStrLength + 1` with
      // `commentStrOffset = 0`, `commentStrLength = 4` for `!@# `).
      _expectCommand(
        lines: <String>['!@# \t!@# text'],
        rule: const CommentRule(lineComment: '!@#', lineCommentNoIndent: true),
        command: 'editor.action.commentLine',
        selection: caret(1, 1),
        expected: <String>['\t!@# text'],
        expectedSelection: caret(1, 1),
      );
    });

    test('multi-line selection puts every token in the first column', () {
      // `lineCommentCommand.ts:146,151`: whitespace-only and normal lines
      // both get offset 0 when `lineCommentNoIndent` is true (and the
      // alignment pass `:438-480` has nothing to align for offset-0 lines).
      // A selection ending at column 1 excludes the last line (`:347-350`
      // `_moveEndPositionDown`), and `_normalizeInsertionPoint` is skipped
      // for offset-0 lines; the caret (`1,1`) moves after the token inserted
      // at its line end (`:225-230`).
      _expectCommand(
        lines: <String>['    one', '        two', '  three'],
        rule: const CommentRule(lineComment: '!@#', lineCommentNoIndent: true),
        command: 'editor.action.commentLine',
        selection: sel(1, 1, 3, 1),
        expected: <String>['!@#     one', '!@#         two', '  three'],
        expectedSelection: sel(1, 5, 3, 1),
      );
    });

    test('whitespace-only line with ignoreEmptyLines false', () {
      // `lineCommentCommand.ts:143-147`: `commentStrOffset = lineCommentNoIndent
      // ? 0 : lineContent.length`; the selection ends at column 1 on line 3,
      // so line 3 is the moved end position (`:347-350`) and is not commented.
      _expectCommand(
        lines: <String>['    ', '\t', '  text'],
        rule: const CommentRule(lineComment: '!@#', lineCommentNoIndent: true),
        command: 'editor.action.commentLine',
        selection: sel(1, 1, 3, 1),
        ignoreEmptyLines: false,
        expected: <String>['!@#     ', '!@# \t', '  text'],
        expectedSelection: sel(1, 5, 3, 1),
      );
    });

    test('force add and force remove use the first column', () {
      // `lineCommentCommand.ts:122-128,155-163`: ForceAdd always inserts at
      // `commentStrOffset` (0); ForceRemove ignores a line whose haystack at
      // `lineContentStartOffset` (`:155`) lacks the token, so an indented
      // `!@#` is not removed (its range would be `!@# ` at offset 0, which
      // contains text without the token).
      _expectCommand(
        lines: <String>['  text'],
        rule: const CommentRule(lineComment: '!@#', lineCommentNoIndent: true),
        command: 'editor.action.addCommentLine',
        selection: caret(1, 3),
        expected: <String>['!@#   text'],
        expectedSelection: caret(1, 7),
      );
      _expectCommand(
        lines: <String>['  !@# text'],
        rule: const CommentRule(lineComment: '!@#', lineCommentNoIndent: true),
        command: 'editor.action.removeCommentLine',
        selection: caret(1, 1),
        expected: <String>['# text'],
        expectedSelection: caret(1, 1),
      );
    });

    test('insertSpace false places the token without the following space', () {
      // `lineCommentCommand.ts:410-426` `_createAddLineCommentsOperations`
      // (`afterCommentStr = insertSpace ? ' ' : ''`).
      _expectCommand(
        lines: <String>['  text'],
        rule: const CommentRule(lineComment: '!@#', lineCommentNoIndent: true),
        command: 'editor.action.commentLine',
        selection: caret(1, 1),
        insertSpace: false,
        expected: <String>['!@#  text'],
        expectedSelection: caret(1, 4),
      );
    });

    test('insertSpace removes a space after the haystack offset only', () {
      // `lineCommentCommand.ts:155,166-171`: the haystack check at
      // `lineContentStartOffset` (2) finds `!@#`, so the initial default
      // "remove" stays, and the following-space probe is
      // `lineContentStartOffset + commentStrLength` = 5 (the space after the
      // indented token), so `commentStrLength` becomes 4 and the removal
      // deletes `  !@# ` (offset 0..5) from the low-indent line.
      _expectCommand(
        lines: <String>['  !@# text'],
        rule: const CommentRule(lineComment: '!@#', lineCommentNoIndent: true),
        command: 'editor.action.commentLine',
        selection: caret(1, 1),
        expected: <String>['# text'],
        expectedSelection: caret(1, 1),
      );
    });

    test('string form lineComment and explicit noIndent false match', () {
      // `languageConfigurationRegistry.ts:463-464`: the string form never
      // sets `lineCommentNoIndent`; `lineCommentCommand.ts:119` defaults it to
      // false. The object form with `noIndent: false` behaves the same.
      for (final CommentRule rule in <CommentRule>[
        const CommentRule(lineComment: '!@#'),
        const CommentRule(lineComment: '!@#', lineCommentNoIndent: false),
      ]) {
        _expectCommand(
          lines: <String>['some text', '\tsome more text'],
          rule: rule,
          command: 'editor.action.commentLine',
          selection: caret(1, 1),
          expected: <String>['!@# some text', '\tsome more text'],
          expectedSelection: caret(1, 5),
        );
      }
    });
  });

  group('lineCommentNoIndent through the standalone API', () {
    test('setLanguageConfiguration object form reaches the controller', () {
      // `languageConfigurationExtensionPoint.ts:172-179` copies `comment` and
      // `noIndent`; the standalone registration goes through
      // `languageConfigurationRegistry.ts:452-480`.
      const String id = 'wave165-standalone-no-indent';
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoSubscription registration = monaco.languages.register(
        MonacoLanguageMetadata(id: id),
      );
      addTearDown(registration.dispose);
      final MonacoSubscription configuration = monaco.languages
          .setLanguageConfiguration(id, <String, Object?>{
            'comments': <String, Object?>{
              'lineComment': <String, Object?>{
                'comment': '!@#',
                'noIndent': true,
              },
            },
          });
      addTearDown(configuration.dispose);

      final MonacoEditorController controller = MonacoEditorController(
        text: '    first\n    second',
        languageId: id,
        languageConfigurations: monaco.languages.languageConfigurations,
        options: MonacoEditorOptions(detectIndentation: false, tabSize: 4),
      );
      addTearDown(controller.dispose);
      expect(controller.executeCommand('editor.action.commentLine'), isTrue);
      expect(controller.value, '!@#     first\n    second');
    });
  });
}
