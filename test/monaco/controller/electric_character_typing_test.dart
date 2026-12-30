// Upstream-derived typing tests for the electric-character interceptor
// (`InterceptorElectricCharOperation`).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/test/browser/controller/cursor.test.ts:1173,1205-1213`
//     — the `electricCharLanguage` fixture: `__electricCharacterSupport.
//     docComment` (`/**` / ` */`) plus `brackets` `{} [] ()`; `:4278-4334`
//     — `testElectricCharacter` and every `electricCharacterCases` /
//     `moreElectricCharacterCases` row mirrored below; `:4306-4323` — the
//     same-line no-op; `:4336-4350` — issue #23711 (a selection is replaced
//     without re-indenting).
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:487-545` —
//     `InterceptorElectricCharOperation` (guards and the edit it builds).
//   * `src/vs/editor/common/cursor/cursorTypeOperations.ts:165-187` —
//     `typeWithInterceptors` chain position (after auto-indent, before the
//     simple character type).
//   * `src/vs/editor/common/languages/supports/electricCharacter.ts` — the
//     action itself (`ignoreBracketsInToken`, whitespace-only prefix).
//
// The port drives typing through `MonacoEditorController.applyTextInput`,
// the platform text-input seam the input bridge calls; the bridge-level
// chain (auto-closing before electric) is covered by
// `test/monaco/input/text_input_bridge_electric_test.dart`.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_registry.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

/// Upstream `electricCharLanguage` fixture (`cursor.test.ts:1206-1213`):
/// the legacy doc-comment pair next to the three bracket pairs.
const LanguageConfiguration _electricCharConfiguration = LanguageConfiguration(
  brackets: <CharacterPair>[
    CharacterPair('{', '}'),
    CharacterPair('[', ']'),
    CharacterPair('(', ')'),
  ],
  electricCharacterSupport: ElectricCharacterSupport(
    docComment: DocComment(open: '/**', close: ' */'),
  ),
);

MonacoEditorController _controller({
  required String text,
  String languageId = 'electricCharLanguage',
  LanguageConfiguration? configuration,
  LanguageTokenizationRegistry? tokenizationRegistry,
}) {
  final LanguageConfigurationRegistry registry =
      LanguageConfigurationRegistry()
        ..register(
          languageId,
          configuration ?? _electricCharConfiguration,
        );
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    languageConfigurations: registry,
    options: MonacoEditorOptions(detectIndentation: false),
  );
  if (tokenizationRegistry != null) {
    controller.tokenizationRegistry = tokenizationRegistry;
  }
  addTearDown(controller.dispose);
  return controller;
}

/// Types [ch] at the primary caret the way the platform would: the whole
/// text with the character inserted at the collapsed selection, caret after
/// it. A non-empty selection replaces it (upstream types at
/// `selection.getPosition()`).
void _type(MonacoEditorController controller, String ch) {
  final Selection selection = controller.primarySelection;
  // The normalized range (start <= end) is what the platform replaces.
  final int start = controller.model.getOffsetAt(
    selection.startLineNumber,
    selection.startColumn,
  );
  final int end = controller.model.getOffsetAt(
    selection.endLineNumber,
    selection.endColumn,
  );
  final String text = controller.value;
  final String newText = text.substring(0, start) + ch + text.substring(end);
  final int caretOffset = start + ch.length;
  controller.applyTextInput(
    newText,
    selectionAnchorOffset: caretOffset,
    selectionExtentOffset: caretOffset,
  );
}

/// Upstream `testElectricCharacter` (`cursor.test.ts:4278-4287`): move the
/// caret, type [ch], assert the caret line's content.
void _typeAt(
  MonacoEditorController controller,
  List<String> text,
  int lineNumber,
  int column,
  String ch,
  String expected,
) {
  controller.value = text.join('\n');
  controller.setSelections(<Selection>[caret(lineNumber, column)]);
  _type(controller, ch);
  expect(controller.model.getLineContent(lineNumber), expected);
}

/// A block-comment tokenizer for the token-type gate: everything from an
/// unterminated `/*` to its `*/` (or the end of input) is a `comment` token,
/// so a whitespace-only line *inside* a comment is a comment token line.
class _BlockCommentState extends TokenizerState {
  const _BlockCommentState({this.inComment = false});

  final bool inComment;

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) =>
      other is _BlockCommentState && other.inComment == inComment;
}

class _BlockCommentTokenizer
    extends StatefulTokenizationSupport<_BlockCommentState> {
  const _BlockCommentTokenizer();

  @override
  String get languageId => 'electricComment';

  @override
  String get tokenPostfix => 'ec';

  @override
  _BlockCommentState get initialState => const _BlockCommentState();

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    _BlockCommentState state,
  ) {
    final TokenLineBuilder builder = TokenLineBuilder(
      line: line,
      defaultPostfix: 'ec',
    );
    int offset = 0;
    bool inComment = state.inComment;
    while (offset < line.length) {
      if (inComment) {
        final int end = line.indexOf('*/', offset);
        if (end < 0) {
          builder.add(offset, line.length, 'comment');
          offset = line.length;
          break;
        }
        builder.add(offset, end + 2, 'comment');
        offset = end + 2;
        inComment = false;
        continue;
      }
      final int start = line.indexOf('/*', offset);
      if (start < 0) break;
      builder.add(offset, start, 'other');
      builder.add(start, start + 2, 'comment');
      offset = start + 2;
      inComment = true;
    }
    // `builder` fills the trailing gap with `text` tokens.
    return TokenizationLineResult(
      tokens: builder.build(),
      endState: _BlockCommentState(inComment: inComment),
    );
  }
}

void main() {
  group('ElectricCharacter typing (cursor.test.ts electricCharacterCases)', () {
    test('does nothing if no electric char', () {
      final MonacoEditorController controller = _controller(text: '');
      _typeAt(
        controller,
        const <String>['  if (a) {', ''],
        2,
        1,
        '*',
        '*',
      );
    });

    test('indents in order to match bracket', () {
      final MonacoEditorController controller = _controller(text: '');
      _typeAt(
        controller,
        const <String>['  if (a) {', ''],
        2,
        1,
        '}',
        '  }',
      );
      expect(controller.primarySelection.getPosition(), const Position(2, 4));
    });

    test('unindents in order to match bracket', () {
      final MonacoEditorController controller = _controller(text: '');
      _typeAt(
        controller,
        const <String>['  if (a) {', '    '],
        2,
        5,
        '}',
        '  }',
      );
      expect(controller.primarySelection.getPosition(), const Position(2, 4));
    });

    test('matches with correct bracket', () {
      final MonacoEditorController controller = _controller(text: '');
      _typeAt(
        controller,
        const <String>['  if (a) {', '    if (b) {', '    }', '    '],
        4,
        1,
        '}',
        '  }    ',
      );
    });

    test('does nothing if bracket does not match', () {
      final MonacoEditorController controller = _controller(text: '');
      _typeAt(
        controller,
        const <String>['  if (a) {', '    if (b) {', '    }', '  }  '],
        4,
        6,
        '}',
        '  }  }',
      );
    });

    test('matches bracket even in line with content', () {
      final MonacoEditorController controller = _controller(text: '');
      _typeAt(
        controller,
        const <String>['  if (a) {', '// hello'],
        2,
        1,
        '}',
        '  }// hello',
      );
    });

    test('is no-op if bracket is lined up', () {
      final MonacoEditorController controller = _controller(text: '');
      _typeAt(
        controller,
        const <String>['  if (a) {', '  '],
        2,
        3,
        '}',
        '  }',
      );
    });

    test('is no-op if there is non-whitespace text before', () {
      final MonacoEditorController controller = _controller(text: '');
      _typeAt(
        controller,
        const <String>['  if (a) {', 'a'],
        2,
        2,
        '}',
        'a}',
      );
    });

    test('is no-op if pairs are all matched before', () {
      final MonacoEditorController controller = _controller(text: '');
      _typeAt(
        controller,
        const <String>['foo(() => {', '  ( 1 + 2 ) ', '})'],
        2,
        13,
        '*',
        '  ( 1 + 2 ) *',
      );
    });

    test('is no-op if matching bracket is on the same line', () {
      final MonacoEditorController controller = _controller(text: '(div');
      controller.setSelections(<Selection>[caret(1, 5)]);
      // The upstream test asserts the *edit* is the plain `)` insert
      // (`cursor.test.ts:4314-4321`): a same-line match must not rewrite the
      // line even though the rewritten text would be identical.
      final List<String> edits = <String>[];
      void listener(DocumentContentChangedEvent event) {
        for (final DocumentContentChange change in event.changes) {
          edits.add(change.text);
        }
      }

      controller.model.addContentListener(listener);
      _type(controller, ')');
      controller.model.removeContentListener(listener);

      expect(controller.value, '(div)');
      expect(edits, <String>[')']);
    });
  });

  group('more electric character cases (cursor.test.ts:4325-4333)', () {
    test('is no-op if the line has other content', () {
      final MonacoEditorController controller = _controller(text: '');
      _typeAt(
        controller,
        const <String>['Math.max(', '\t2', '\t3'],
        3,
        3,
        ')',
        '\t3)',
      );
    });
  });

  group('interceptor guards (cursorTypeEditOperations.ts:487-545)', () {
    test(
      'issue #23711: a selection is replaced without re-indenting',
      () {
        // `cursor.test.ts:4336-4350`: select `word` backwards from column 5
        // to column 1 and type `}` — the selection becomes `}` and the line
        // is not re-indented to the `{` above it.
        final MonacoEditorController controller = _controller(
          text: '{\nword',
        );
        controller.setSelections(<Selection>[Selection(2, 5, 2, 1)]);
        _type(controller, '}');
        expect(controller.model.getLineContent(2), '}');
        expect(controller.primarySelection.getPosition(), const Position(2, 2));
      },
    );

    test('multiple cursors do not run the interceptor', () {
      // `_isTypeInterceptorElectricChar` requires `selections.length === 1`
      // (`cursorTypeEditOperations.ts:501-504`), so multi-cursor typing must
      // insert at every caret without re-indenting any of them.
      final MonacoEditorController controller = _controller(
        text: '  if (a) {\n\n',
      );
      controller.setSelections(<Selection>[
        caret(2, 1),
        caret(3, 1),
      ]);
      _type(controller, '}');
      expect(controller.value, '  if (a) {\n}\n}');
      expect(controller.selections, <Selection>[caret(2, 2), caret(3, 2)]);
    });

    test('a language without brackets has no electric characters', () {
      final MonacoEditorController controller = _controller(
        text: '  if (a) {\n',
        languageId: 'noBracketsLanguage',
        configuration: const LanguageConfiguration(
          comments: CommentRule(lineComment: '//'),
        ),
      );
      // Upstream `CursorConfiguration.electricChars` is empty when the
      // configuration declares no `brackets` (`cursorCommon.ts:171-181`).
      expect(controller.cursorConfiguration.electricChars, isEmpty);
      controller.setSelections(<Selection>[caret(2, 1)]);
      _type(controller, '}');
      // Without an electric action the plain insert keeps the caret column:
      // no re-indent of the whitespace-only line.
      expect(controller.model.getLineContent(2), '}');
    });

    test('a comment token before the caret suppresses the action', () {
      // A whitespace-only line *inside* a block comment is a `comment`
      // token line, so `ignoreBracketsInToken` (`supports.ts:98-100`)
      // rejects the action and the `}` is inserted plainly — without the
      // gate the whitespace-only prefix would re-indent to the `{` on line 1.
      final MonacoEditorController controller = _controller(
        text: '{ /*\n   \n*/',
        languageId: 'electricComment',
        configuration: const LanguageConfiguration(
          brackets: <CharacterPair>[
            CharacterPair('{', '}'),
            CharacterPair('[', ']'),
            CharacterPair('(', ')'),
          ],
        ),
        tokenizationRegistry: LanguageTokenizationRegistry()
          ..register('electricComment', const _BlockCommentTokenizer()),
      );
      controller.setSelections(<Selection>[caret(2, 4)]);
      _type(controller, '}');
      expect(controller.model.getLineContent(2), '   }');
    });

    test('a code line of the same tokenizer still re-indents', () {
      // The counterpart to the gate test: outside the comment the tokens are
      // `Other` and the interceptor runs, proving the tokenizer wiring does
      // not disable electric typing wholesale. Line 4 is after `*/`, and the
      // matching `{` sits on the indented line 1, so a plain insert (`}`)
      // and the re-indent (`  }`) differ.
      final MonacoEditorController controller = _controller(
        text: '  { /*\n   \n*/\n',
        languageId: 'electricComment',
        configuration: const LanguageConfiguration(
          brackets: <CharacterPair>[
            CharacterPair('{', '}'),
            CharacterPair('[', ']'),
            CharacterPair('(', ')'),
          ],
        ),
        tokenizationRegistry: LanguageTokenizationRegistry()
          ..register('electricComment', const _BlockCommentTokenizer()),
      );
      controller.setSelections(<Selection>[caret(4, 1)]);
      _type(controller, '}');
      expect(controller.model.getLineContent(4), '  }');
    });
  });

  group('electricChars come only from brackets (electricCharacter.ts:22-27)', () {
    test('the docComment auto-closing pair contributes no electric char', () {
      final MonacoEditorController controller = _controller(text: '');
      expect(
        controller.cursorConfiguration.electricChars,
        <String>{'}', ']', ')'},
      );
      // `*` (the last character of no closing bracket) is a plain insert
      // even though `/**` is an auto-closing pair of this language.
      _typeAt(
        controller,
        const <String>['  if (a) {', '  /*'],
        2,
        5,
        '*',
        '  /**',
      );
    });
  });
}
