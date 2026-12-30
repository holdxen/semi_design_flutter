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
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';
import 'package:semi_design_flutter/src/monaco/textmate/encoded_token_attributes.dart';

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

/// Binds [tokenRegistry] to the attached `TextModel.tokenization` the way
/// `SemiCodeEditor._rebuildViewModel` does, so the interceptor takes the
/// bound-model path (`_viewModel.model.tokenization` instead of the headless
/// `LanguageTokenizationRegistry` walk).
void _attachBoundModel(
  MonacoEditorController controller,
  LanguageTokenizationRegistry tokenRegistry,
) {
  controller.tokenizationRegistry = tokenRegistry;
  final TextModel model = TextModel.wrap(controller.model);
  final ViewModel viewModel = ViewModel(model);
  addTearDown(viewModel.dispose);
  model.tokenization.bindTokenizationRegistry(tokenRegistry);
  controller.attachViewModel(viewModel);
}

/// State of [_EmptyLineCommentProvider]: the block comment opened on an
/// earlier line is still open.
class _ProviderCommentState extends TokenizerState {
  const _ProviderCommentState({this.inComment = false});

  final bool inComment;

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) =>
      other is _ProviderCommentState && other.inComment == inComment;
}

/// A manual classic provider (`monaco.languages.setTokensProvider`) in the
/// TextMate shape: every line inside the block comment — **including the
/// empty one** — still carries a `comment` token (a grammar tokenizes `''`
/// from the carried stack), while lines outside carry plain `text` tokens so
/// the bracket search can see the `{` above the comment.
///
/// This is the tokenizer shape upstream's model store normalizes away: the
/// stream of a zero-length line collapses to `EMPTY_LINE_TOKENS` and is read
/// back as one default `Other` token
/// (`contiguousTokensStore.ts:57-84` + `:39-56` + `:247-257`), so the
/// electric gate still sees `Other` and the re-indent fires.
class _EmptyLineCommentProvider extends MonacoTokensProvider {
  _EmptyLineCommentProvider();

  @override
  TokenizerState getInitialState() => const _ProviderCommentState();

  @override
  MonacoLineTokens tokenize(String line, TokenizerState state) {
    bool inComment = state is _ProviderCommentState && state.inComment;
    final List<MonacoProviderToken> tokens = <MonacoProviderToken>[];
    if (line.isEmpty) {
      tokens.add(
        MonacoProviderToken(
          startIndex: 0,
          scopes: inComment ? 'comment.block' : 'text',
        ),
      );
      return MonacoLineTokens(
        tokens: tokens,
        endState: _ProviderCommentState(inComment: inComment),
      );
    }
    int offset = 0;
    while (offset < line.length) {
      if (inComment) {
        final int end = line.indexOf('*/', offset);
        if (end < 0) {
          tokens.add(
            MonacoProviderToken(startIndex: offset, scopes: 'comment.block'),
          );
          offset = line.length;
          break;
        }
        tokens.add(
          MonacoProviderToken(startIndex: offset, scopes: 'comment.block'),
        );
        offset = end + 2;
        inComment = false;
        continue;
      }
      final int start = line.indexOf('/*', offset);
      if (start < 0) break;
      if (start > offset) {
        tokens.add(MonacoProviderToken(startIndex: offset, scopes: 'text'));
      }
      tokens.add(
        MonacoProviderToken(startIndex: start, scopes: 'comment.block'),
      );
      offset = start + 2;
      inComment = true;
    }
    if (offset < line.length) {
      tokens.add(MonacoProviderToken(startIndex: offset, scopes: 'text'));
    }
    return MonacoLineTokens(
      tokens: tokens,
      endState: _ProviderCommentState(inComment: inComment),
    );
  }
}

/// An encoded-only provider: `tokenize` is absent, exactly like upstream's
/// `EncodedTokensProvider` without the optional `tokenize?`
/// (`standaloneLanguages.ts:343-356`), whose classic path throws
/// `'Not supported!'`.
class _EncodedOnlyProvider extends MonacoEncodedTokensProvider {
  _EncodedOnlyProvider();

  @override
  TokenizerState getInitialState() => const _ProviderCommentState();

  @override
  MonacoEncodedLineTokens tokenizeEncoded(String line, TokenizerState state) {
    // One `Other` token at offset 0 for every line; the model store's
    // empty-line collapse (`contiguousTokensStore.ts:57-84`) is what the
    // electric gate reads on an empty line.
    return MonacoEncodedLineTokens(
      tokens: <int>[0, nullTokenizeEncodedMetadata(0)],
      endState: state,
    );
  }
}

/// An encoded-only provider whose block-comment lines carry a `comment`
/// metadata token — the stream upstream's single (encoded) token store
/// holds for an `EncodedTokensProvider`. The bound model's TYPED store
/// never sees these tokens (only `nullTokenize` fallbacks), so a typed-store
/// read classifies the comment line as `Other` and the electric gate never
/// rejects; upstream reads the encoded store and rejects
/// (`cursorTypeEditOperations.ts:513-517` -> `getLineTokens`).
class _EncodedCommentProvider extends MonacoEncodedTokensProvider {
  _EncodedCommentProvider();

  @override
  TokenizerState getInitialState() => const _ProviderCommentState();

  @override
  MonacoEncodedLineTokens tokenizeEncoded(String line, TokenizerState state) {
    final bool inComment = state is _ProviderCommentState && state.inComment;
    final bool opens = line.contains('/*');
    final bool closes = line.contains('*/');
    final bool comment = inComment || opens;
    final int metadata = EncodedTokenAttributes.set(
      0,
      // The standalone facade's codec is not installed in these controller
      // tests, so the store's own encoded language id is 0 (`LanguageId.Null`)
      // — the token's language slot matches it (top-level language).
      languageId: 0,
      tokenType: comment
          ? OptionalStandardTokenType.comment
          : OptionalStandardTokenType.other,
      fontStyle: FontStyle.none,
      foreground: 1,
      background: 2,
    );
    final bool nextInComment = opens ? true : (closes ? false : inComment);
    return MonacoEncodedLineTokens(
      tokens: <int>[0, metadata],
      endState: _ProviderCommentState(inComment: nextInComment),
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

  // -------------------------------------------------------------------------
  // Wave181 — empty lines inside comment/string tokens (wave180 residual (6)).
  //
  // Upstream evidence (VS Code `bfbf12b35b9`):
  //   * `src/vs/editor/common/model/tokens/contiguousTokensStore.ts:57-84`
  //     (`_massageTokens`): a line whose text length is 0 collapses to
  //     `EMPTY_LINE_TOKENS` unless its first token carries a *different*
  //     language id (an embedded region);
  //   * `:39-56` (`getTokens`) and `:247-257` (`getDefaultMetadata`): that
  //     marker — and any line not in the store — reads back as ONE token
  //     `[lineLength, defaultMetadata]` whose standard token type is
  //     `Other`, carrying the "If there is no grammar, we just take a guess
  //     and try to match brackets" bit;
  //   * `src/vs/editor/standalone/common/monarch/monarchLexer.ts:863-866`
  //     only emits when `pos0 < lineWithoutLFLength`, so a Monarch tokenizer
  //     produces ZERO tokens for `''` in the first place;
  //   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:513-517` ->
  //     `src/vs/editor/common/cursor/cursorCommon.ts:190-196` ->
  //     `src/vs/editor/common/languages/supports.ts:10-33,85-87,98-100` read
  //     that `Other` token: `ignoreBracketsInToken(Other)` is false, so the
  //     re-indent FIRES on an empty line even inside a block comment/string.
  //
  // Consequences pinned here (both tokenizer shapes of the port):
  //   * a tokenizer that emits nothing for `''`
  //     (`tokenization_types.dart:361-362`, `TokenLineBuilder.build()`)
  //     already reaches `standardTokenTypeAtOffset` as `Other` → fires;
  //   * a provider that DOES emit a token for `''` (TextMate-shaped) is
  //     normalized by `_ElectricLineTokensReader` to the same default `Other`
  //     token upstream's store reports → fires too;
  //   * the non-empty comment/string line keeps gating (wave180).
  // -------------------------------------------------------------------------
  group('empty lines inside comment tokens (wave181)', () {
    test('a provider that tokenizes the empty line still re-indents '
        '(headless registry path)', () {
      // Document: line 1 holds the `{`, line 2 opens the block comment,
      // line 3 is the EMPTY caret line inside it, line 4 closes it.
      // Upstream reads the empty line as one default `Other` token
      // (`contiguousTokensStore.ts:39-56`), passes the gate and re-indents
      // to the `{` on line 1 — the upward search skips line 2's comment
      // token and still finds it.
      final MonacoEditorController controller = _controller(
        text: '',
        languageId: 'electricComment',
        configuration: const LanguageConfiguration(
          brackets: <CharacterPair>[
            CharacterPair('{', '}'),
            CharacterPair('[', ']'),
            CharacterPair('(', ')'),
          ],
        ),
        tokenizationRegistry: LanguageTokenizationRegistry()
          ..register(
            'electricComment',
            TokensProviderTokenizationSupport(
              languageId: 'electricComment',
              provider: _EmptyLineCommentProvider(),
              tokenPostfix: 'ec',
            ),
          ),
      );
      _typeAt(
        controller,
        const <String>['  {', '/*', '', '*/'],
        3,
        1,
        '}',
        '  }',
      );
    });

    test('a provider that tokenizes the empty line still re-indents '
        '(bound model path)', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register(
              'electricComment',
              TokensProviderTokenizationSupport(
                languageId: 'electricComment',
                provider: _EmptyLineCommentProvider(),
                tokenPostfix: 'ec',
              ),
            );
      final MonacoEditorController controller = _controller(
        text: '  { /*\n\n*/',
        languageId: 'electricComment',
        configuration: const LanguageConfiguration(
          brackets: <CharacterPair>[
            CharacterPair('{', '}'),
            CharacterPair('[', ']'),
            CharacterPair('(', ')'),
          ],
        ),
      );
      _attachBoundModel(controller, registry);
      controller.setSelections(<Selection>[caret(2, 1)]);
      _type(controller, '}');
      expect(controller.model.getLineContent(2), '  }');
    });

    test('a tokenizer with no token for the empty line re-indents '
        '(wave180 residual (6), headless)', () {
      // `_BlockCommentTokenizer` returns `[]` for `''`
      // (`TokenLineBuilder.build()`), which `standardTokenTypeAtOffset`
      // reads as `Other` — the same read upstream's `EMPTY_LINE_TOKENS`
      // collapse produces, so the action fires.
      final MonacoEditorController controller = _controller(
        text: '',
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
      _typeAt(
        controller,
        const <String>['  { /*', '', '*/'],
        2,
        1,
        '}',
        '  }',
      );
    });

    test('a tokenizer with no token for the empty line re-indents '
        '(bound model path)', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register('electricComment', const _BlockCommentTokenizer());
      final MonacoEditorController controller = _controller(
        text: '  { /*\n\n*/',
        languageId: 'electricComment',
        configuration: const LanguageConfiguration(
          brackets: <CharacterPair>[
            CharacterPair('{', '}'),
            CharacterPair('[', ']'),
            CharacterPair('(', ')'),
          ],
        ),
      );
      _attachBoundModel(controller, registry);
      controller.setSelections(<Selection>[caret(2, 1)]);
      _type(controller, '}');
      expect(controller.model.getLineContent(2), '  }');
    });

    test('both directions in one comment: the whitespace-only line is gated, '
        'the empty line re-indents', () {
      // Line 2 is `   ` (a comment token line → `ignoreBracketsInToken`
      // rejects, wave180), line 3 is EMPTY inside the same comment (upstream
      // reads `Other` → the action fires).
      final MonacoEditorController controller = _controller(
        text: '',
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
      final List<String> text = <String>['  { /*', '   ', '', '*/'];

      _typeAt(controller, text, 2, 4, '}', '   }');
      // `_typeAt` rewrites the document, so the second typing starts from
      // the original text again.
      _typeAt(controller, text, 3, 1, '}', '  }');
    });

    test('state carry: the empty line before the closing */ re-indents, the '
        'empty line after it re-indents too', () {
      // The comment opens on line 1, line 3 is EMPTY while it is open and
      // line 5 is EMPTY after `*/` closed it; both must re-indent (upstream
      // reads `Other` on both), which also proves the carried state does not
      // leak into the gate.
      final MonacoEditorController controller = _controller(
        text: '',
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
      final List<String> text = <String>['  { /*', '/*', '', '*/', ''];

      _typeAt(controller, text, 3, 1, '}', '  }');
      _typeAt(controller, text, 5, 1, '}', '  }');
    });

    test('a language without a tokenizer keeps the empty-line Other behavior',
        () {
      // No tokenizer at all: `lineTokens` is null, the gate sees `Other`
      // and the bracket search treats every line as searchable — upstream's
      // `nullTokenize` read (`nullTokenize.ts:18-19`).
      final MonacoEditorController controller = _controller(
        text: '',
        languageId: 'electricCharLanguage',
      );
      _typeAt(
        controller,
        const <String>['  { /*', '', '*/'],
        2,
        1,
        '}',
        '  }',
      );
    });

    test('an encoded-only provider keeps the empty-line Other behavior', () {
      // The encoded variant: the headless reader can only run the classic
      // `tokenizeLine`, which an encoded-only provider does not implement
      // (`UnsupportedError('Not supported!')`), so `safeTokenizeLine` falls
      // back to `nullTokenize` — one `Other` token — exactly like upstream's
      // `safeTokenize` catch (`textModelTokens.ts:426-443`) on an empty
      // line, which the store collapses to `EMPTY_LINE_TOKENS` anyway.
      final MonacoEditorController controller = _controller(
        text: '',
        languageId: 'electricComment',
        configuration: const LanguageConfiguration(
          brackets: <CharacterPair>[
            CharacterPair('{', '}'),
            CharacterPair('[', ']'),
            CharacterPair('(', ')'),
          ],
        ),
        tokenizationRegistry: LanguageTokenizationRegistry()
          ..register(
            'electricComment',
            EncodedTokensProviderTokenizationSupport(
              languageId: 'electricComment',
              provider: _EncodedOnlyProvider(),
              tokenPostfix: 'ec',
            ),
          ),
      );
      _typeAt(
        controller,
        const <String>['  { /*', '', '*/'],
        2,
        1,
        '}',
        '  }',
      );
    });

    test('a non-empty comment line is still gated after the change', () {
      // Regression anchor for wave180's gate test: a whitespace-only line
      // inside the comment keeps its `comment` token (it is not a
      // zero-length line, so upstream's collapse does not apply) and the
      // action stays rejected.
      final MonacoEditorController controller = _controller(
        text: '',
        languageId: 'electricComment',
        configuration: const LanguageConfiguration(
          brackets: <CharacterPair>[
            CharacterPair('{', '}'),
            CharacterPair('[', ']'),
            CharacterPair('(', ')'),
          ],
        ),
        tokenizationRegistry: LanguageTokenizationRegistry()
          ..register(
            'electricComment',
            TokensProviderTokenizationSupport(
              languageId: 'electricComment',
              provider: _EmptyLineCommentProvider(),
              tokenPostfix: 'ec',
            ),
          ),
      );
      _typeAt(
        controller,
        const <String>['  {', '/*', '   ', '*/'],
        3,
        4,
        '}',
        '   }',
      );
    });
  });

  // -------------------------------------------------------------------------
  // wave182: an encoded-only provider fills only the model's ENCODED token
  // store (`forceTokenization` -> `_ensureEncodedValidThrough`), while the
  // gate's bound-model read went through the typed store and saw the default
  // whole-line `Other` stream — so the gate never rejected a comment/string
  // line where upstream reads the encoded store and rejects
  // (`cursorTypeEditOperations.ts:513-517` -> `getLineTokens` ->
  // `contiguousTokensStore.ts:39-56`). The headless path is unchanged
  // (wave181 test above): `safeTokenizeLine` -> `UnsupportedError` ->
  // `nullTokenize`.
  // -------------------------------------------------------------------------
  group('encoded-only token store (wave182)', () {
    test('an encoded-only provider gates a non-empty comment line '
        '(bound model path)', () {
      // Line 3 is a whitespace-only line INSIDE the block comment: upstream
      // reads its encoded `comment` token, `ignoreBracketsInToken` rejects
      // and the `}` is inserted plainly (`'   }'`). Reading the typed store
      // instead yields `Other`, the action fires and re-indents to the `{`
      // on line 1 (`'  }'`) — the RED-before divergence.
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register(
              'electricComment',
              EncodedTokensProviderTokenizationSupport(
                languageId: 'electricComment',
                provider: _EncodedCommentProvider(),
                tokenPostfix: 'ec',
              ),
            );
      final MonacoEditorController controller = _controller(
        text: '  {\n/*\n   \n*/',
        languageId: 'electricComment',
        configuration: const LanguageConfiguration(
          brackets: <CharacterPair>[
            CharacterPair('{', '}'),
            CharacterPair('[', ']'),
            CharacterPair('(', ')'),
          ],
        ),
      );
      _attachBoundModel(controller, registry);
      controller.setSelections(<Selection>[caret(3, 4)]);
      _type(controller, '}');
      expect(controller.model.getLineContent(3), '   }');
    });

    test('an encoded-only provider keeps non-comment lines electric '
        '(bound model path)', () {
      // The other direction: line 1 carries encoded `Other` metadata, the
      // decoded stream reads `Other` too, so the gate still passes; the `{`
      // on the caret line is not matched by the upward search (it sits at
      // the caret), so the plain insert happens either way — the decoded
      // stream must not over-reject.
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register(
              'electricComment',
              EncodedTokensProviderTokenizationSupport(
                languageId: 'electricComment',
                provider: _EncodedCommentProvider(),
                tokenPostfix: 'ec',
              ),
            );
      final MonacoEditorController controller = _controller(
        text: '  {\n/*\n   \n*/',
        languageId: 'electricComment',
        configuration: const LanguageConfiguration(
          brackets: <CharacterPair>[
            CharacterPair('{', '}'),
            CharacterPair('[', ']'),
            CharacterPair('(', ')'),
          ],
        ),
      );
      _attachBoundModel(controller, registry);
      controller.setSelections(<Selection>[caret(1, 4)]);
      _type(controller, '}');
      expect(controller.model.getLineContent(1), '  {}');
    });
  });
}
