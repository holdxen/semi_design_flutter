// Upstream-derived tests for the wave130 migration of the auto-closing
// consumers onto the cached `CursorConfiguration`.
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/cursorCommon.ts:151-155,203-219` —
//     `CursorConfiguration.shouldAutoCloseBefore` / `_getShouldAutoClose`:
//     the strategy (`always` / `never` / `beforeWhitespace` /
//     `languageDefined`) selects the predicate; `languageDefined` uses
//     `getLanguageConfiguration(languageId).getAutoCloseBeforeSet(forQuotes)`.
//   * `src/vs/editor/common/languages/supports/characterPair.ts:10-12,34-46` —
//     the built-in quote / bracket sets and the `autoCloseBefore` override.
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:215-315` —
//     `AutoClosingOpenCharTypeOperation.getAutoClosingPair`: quote / bracket /
//     comment classification via `blockCommentStartToken`, `shouldAutoCloseBefore`,
//     the bracket-balance guard, the word-character quote guard.
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:366-402` —
//     `_findAutoClosingPairOpen`: longest opening token ending in the typed
//     character, with `beforeText` tested against the line prefix + typed char
//     (`StandardAutoClosingPairConditional.shouldAutoCloseBefore`,
//     `languageConfiguration.ts:327-333`).
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:430-487` —
//     `SurroundSelectionOperation._isSurroundSelectionType` (surroundingPairs
//     map + autoSurround).
//
// Token gate: `CharacterPair.notIn` (`string` / `comment` / `regex`) is
// consumed from the standard token type at the caret
// (`languageConfiguration.ts:335-357`), with upstream's neutral-character
// `getTokenTypeIfInsertingCharacter` probe (`:317-324`). Wave133 replaced the
// scope-prefix approximation and full-document `safeTokenize` with the bound
// model tokenization / registry line walk; see
// `auto_closing_token_type_test.dart` for the detailed upstream-derived
// coverage (`isOK`, neutral probe offsets, cheap guard, invalidation, cost).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/auto_closing.dart'
    show isAutoCloseAllowedInTokenType;
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show MonacoDisposable;
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_registry.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

MonacoEditorController _controller({
  required String text,
  required String languageId,
  required LanguageConfigurationRegistry registry,
  MonacoEditorOptions? options,
}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    languageConfigurations: registry,
    options: options ?? MonacoEditorOptions(detectIndentation: false),
  );
  addTearDown(controller.dispose);
  return controller;
}

/// Tokenizer for the `notIn` tests: a line starting with `//` is a comment
/// token and a line starting with `"` is a string token; everything else is
/// plain text (`Other`). The gate maps the scope with upstream's
/// `toStandardTokenType` (`\b(comment|string|regex|regexp)\b`).
class _ScopeTokenizer extends StatefulTokenizationSupport<TokenizerState> {
  const _ScopeTokenizer();

  @override
  String get languageId => 'notinlang';

  @override
  String get tokenPostfix => 'ni';

  @override
  TokenizerState get initialState => const _PlainTokenizerState();

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    TokenizerState state,
  ) {
    final TokenLineBuilder builder = TokenLineBuilder(
      line: line,
      defaultPostfix: 'ni',
    );
    if (line.startsWith('//')) {
      builder.add(0, line.length, 'comment');
    } else if (line.startsWith('"')) {
      builder.add(0, line.length, 'string');
    }
    return TokenizationLineResult(tokens: builder.build(), endState: state);
  }
}

class _PlainTokenizerState extends TokenizerState {
  const _PlainTokenizerState();

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) => other is _PlainTokenizerState;
}

void main() {
  group('canAutoClosePair reads CursorConfiguration', () {
    test('language autoCloseBefore overrides the built-in default sets', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register(
            'custom',
            const LanguageConfiguration(
              autoClosingPairs: <CharacterPair>[
                CharacterPair('(', ')'),
                CharacterPair("'", "'"),
              ],
              autoCloseBefore: 'xy',
            ),
          );
      final MonacoEditorController controller = _controller(
        text: 'a]',
        languageId: 'custom',
        registry: registry,
      );
      const CharacterPair paren = CharacterPair('(', ')');
      const CharacterPair quote = CharacterPair("'", "'");

      // Built-in bracket default set includes `]`; the configured `xy` set
      // does not (`characterPair.ts:34-35,44-46`).
      expect(controller.canAutoClosePair(paren, 1), isFalse);
      controller.value = 'ax';
      expect(controller.canAutoClosePair(paren, 1), isTrue);

      controller.value = "']'";
      expect(controller.canAutoClosePair(quote, 0), isFalse);
      controller.value = 'x';
      expect(controller.canAutoClosePair(quote, 0), isTrue);

      // A default (`dart`) language still accepts `]` before the bracket.
      final MonacoEditorController defaultController = _controller(
        text: 'a]',
        languageId: 'dart',
        registry: createDefaultLanguageConfigurations(),
      );
      expect(defaultController.canAutoClosePair(paren, 1), isTrue);
    });

    test('always / never / beforeWhitespace strategies are honored', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register(
            'custom',
            const LanguageConfiguration(
              autoClosingPairs: <CharacterPair>[
                CharacterPair('(', ')'),
                CharacterPair("'", "'"),
              ],
              autoCloseBefore: 'xy',
            ),
          );
      final MonacoEditorController controller = _controller(
        text: 'a]',
        languageId: 'custom',
        registry: registry,
      );
      const CharacterPair paren = CharacterPair('(', ')');
      const CharacterPair quote = CharacterPair("'", "'");

      // `languageDefined` obeys the configured set.
      expect(controller.canAutoClosePair(paren, 1), isFalse);

      // `always` ignores the allowed-character predicate and, like upstream
      // `getAutoClosingPair` (`:283-288`), the bracket-balance check.
      controller.options = controller.options.copyWith(
        autoClosingBrackets: MonacoAutoClosingBehavior.always,
        autoClosingQuotes: MonacoAutoClosingBehavior.always,
      );
      expect(controller.canAutoClosePair(paren, 1), isTrue);
      controller.value = 'a)';
      expect(controller.canAutoClosePair(paren, 1), isTrue);

      // `never` rejects unconditionally.
      controller.options = controller.options.copyWith(
        autoClosingBrackets: MonacoAutoClosingBehavior.never,
        autoClosingQuotes: MonacoAutoClosingBehavior.never,
      );
      controller.value = 'ax';
      expect(controller.canAutoClosePair(paren, 1), isFalse);
      controller.value = 'x';
      expect(controller.canAutoClosePair(quote, 0), isFalse);

      // `beforeWhitespace` is the `' '` / `'\t'` predicate, independent of
      // the language `autoCloseBefore` set.
      controller.options = controller.options.copyWith(
        autoClosingBrackets: MonacoAutoClosingBehavior.beforeWhitespace,
        autoClosingQuotes: MonacoAutoClosingBehavior.beforeWhitespace,
      );
      controller.value = 'a ';
      expect(controller.canAutoClosePair(paren, 1), isTrue);
      controller.value = 'ax';
      expect(controller.canAutoClosePair(paren, 1), isFalse);
      controller.value = '\t';
      expect(controller.canAutoClosePair(quote, 0), isTrue);
    });

    test('autoClosingBrackets and autoClosingQuotes are independent', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register(
            'custom',
            const LanguageConfiguration(
              autoClosingPairs: <CharacterPair>[
                CharacterPair('(', ')'),
                CharacterPair("'", "'"),
              ],
              autoCloseBefore: 'x',
            ),
          );
      final MonacoEditorController controller = _controller(
        text: 'a]',
        languageId: 'custom',
        registry: registry,
      );
      const CharacterPair paren = CharacterPair('(', ')');
      const CharacterPair quote = CharacterPair("'", "'");

      controller.options = controller.options.copyWith(
        autoClosingBrackets: MonacoAutoClosingBehavior.never,
        autoClosingQuotes: MonacoAutoClosingBehavior.always,
      );
      expect(controller.canAutoClosePair(paren, 1), isFalse);
      // The always quote strategy bypasses the word-character guard too.
      expect(controller.canAutoClosePair(quote, 1), isTrue);

      controller.options = controller.options.copyWith(
        autoClosingBrackets: MonacoAutoClosingBehavior.always,
        autoClosingQuotes: MonacoAutoClosingBehavior.never,
      );
      expect(controller.canAutoClosePair(paren, 1), isTrue);
      expect(controller.canAutoClosePair(quote, 1), isFalse);
    });

    test('block-comment pairs use autoClosingComments and skip the '
        'bracket-balance guard', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register(
            'custom',
            const LanguageConfiguration(
              comments: CommentRule(
                blockComment: BlockCommentConfig(start: '/*', end: '*/'),
              ),
              autoClosingPairs: <CharacterPair>[
                CharacterPair('/*', '*/'),
                CharacterPair('(', ')'),
              ],
              autoCloseBefore: 'x',
            ),
          );
      final MonacoEditorController controller = _controller(
        text: '/x',
        languageId: 'custom',
        registry: registry,
        options: MonacoEditorOptions(
          detectIndentation: false,
          autoClosingBrackets: MonacoAutoClosingBehavior.never,
          extraOptions: const <String, Object?>{
            'autoClosingComments': 'always',
          },
        ),
      );
      const CharacterPair comment = CharacterPair('/*', '*/');
      const CharacterPair paren = CharacterPair('(', ')');

      // Identified as a comment pair through `blockCommentStartToken`; the
      // brackets strategy does not apply to it.
      expect(controller.canAutoClosePair(comment, 1), isTrue);
      // The plain bracket pair follows `autoClosingBrackets: never`.
      expect(controller.canAutoClosePair(paren, 1), isFalse);

      // `autoClosingComments: languageDefined` uses the language's
      // `autoCloseBefore` set for the comment predicate.
      controller.options = controller.options.copyWith(
        autoClosingBrackets: MonacoAutoClosingBehavior.never,
        extraOptions: const <String, Object?>{
          'autoClosingComments': 'languageDefined',
        },
      );
      controller.value = '/q';
      expect(controller.canAutoClosePair(comment, 1), isFalse);
      controller.value = '/x';
      expect(controller.canAutoClosePair(comment, 1), isTrue);

      // `autoClosingComments: never` disables the pair outright.
      controller.options = controller.options.copyWith(
        autoClosingBrackets: MonacoAutoClosingBehavior.always,
        extraOptions: const <String, Object?>{'autoClosingComments': 'never'},
      );
      expect(controller.canAutoClosePair(comment, 1), isFalse);
      expect(controller.canAutoClosePair(paren, 1), isTrue);

      // Comment pairs are not bracket pairs: an unmatched `*/` after the
      // caret does not veto auto-closing (`shouldCheckBracketBalance: false`).
      controller.options = controller.options.copyWith(
        autoClosingBrackets: MonacoAutoClosingBehavior.never,
        extraOptions: const <String, Object?>{
          'autoClosingComments': 'languageDefined',
        },
      );
      controller.value = '/x*/';
      expect(controller.canAutoClosePair(comment, 1), isTrue);
    });

    test('beforeText is consumed by canAutoClosePair', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register(
            'custom',
            const LanguageConfiguration(
              autoClosingPairs: <CharacterPair>[
                CharacterPair('(', ')', beforeText: r'^foo\('),
              ],
            ),
          );
      final MonacoEditorController controller = _controller(
        text: 'foo',
        languageId: 'custom',
        registry: registry,
      );
      const CharacterPair paren = CharacterPair(
        '(',
        ')',
        beforeText: r'^foo\(',
      );

      expect(controller.canAutoClosePair(paren, 3), isTrue);
      controller.value = 'bar';
      expect(controller.canAutoClosePair(paren, 3), isFalse);
      controller.value = 'xfoo';
      expect(controller.canAutoClosePair(paren, 4), isFalse);
    });

    test('wordSeparators option updates refresh the cached snapshot', () {
      final MonacoEditorController controller = _controller(
        text: 'don',
        languageId: 'dart',
        registry: LanguageConfigurationRegistry(),
      );
      const CharacterPair quote = CharacterPair("'", "'");

      // `n` is a word character with the default separators, so the quote
      // guard declines (`cursorTypeEditOperations.ts:289-297`).
      expect(controller.canAutoClosePair(quote, 3), isFalse);
      controller.options = controller.options.copyWith(wordSeparators: 'n');
      expect(controller.canAutoClosePair(quote, 3), isTrue);
    });

    test(
      'language-configuration changes invalidate the cached autoCloseBefore',
      () {
        final LanguageConfigurationRegistry registry =
            LanguageConfigurationRegistry()..register(
              'custom',
              const LanguageConfiguration(
                autoClosingPairs: <CharacterPair>[CharacterPair('(', ')')],
                autoCloseBefore: 'q',
              ),
            );
        final MonacoEditorController controller = _controller(
          text: 'ax',
          languageId: 'custom',
          registry: registry,
        );
        const CharacterPair paren = CharacterPair('(', ')');
        expect(controller.canAutoClosePair(paren, 1), isFalse);

        // A later registration replaces the `autoCloseBefore` field; the
        // controller refreshes `cursorConfiguration` before forwarding the
        // service change (`viewModelImpl.ts:528-536`).
        final MonacoDisposable registration = registry.register(
          'custom',
          const LanguageConfiguration(autoCloseBefore: 'x'),
        );
        addTearDown(registration);
        expect(controller.canAutoClosePair(paren, 1), isTrue);
      },
    );
  });

  group('multi-cursor typing consumes the cached auto-closing data', () {
    test('configured autoClosingPairs drive which characters close', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register(
            'custom',
            const LanguageConfiguration(
              autoClosingPairs: <CharacterPair>[CharacterPair('(', ')')],
            ),
          );
      final MonacoEditorController controller = _controller(
        text: 'a\nb',
        languageId: 'custom',
        registry: registry,
      );
      controller.setSelections(<Selection>[caret(1, 2), caret(2, 2)]);
      controller.applyTextInput(
        'a[\nb',
        selectionAnchorOffset: 2,
        selectionExtentOffset: 2,
      );
      // `[` is not in the configured auto-closing pairs.
      expect(controller.value, 'a[\nb[');
      expect(controller.selections, <Selection>[caret(1, 3), caret(2, 3)]);

      controller.value = 'a\nb';
      controller.setSelections(<Selection>[caret(1, 2), caret(2, 2)]);
      controller.applyTextInput(
        'a(\nb',
        selectionAnchorOffset: 2,
        selectionExtentOffset: 2,
      );
      expect(controller.value, 'a()\nb()');
      expect(controller.selections, <Selection>[caret(1, 3), caret(2, 3)]);
    });

    test('beforeText gates auto-closing per cursor', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register(
            'custom',
            const LanguageConfiguration(
              autoClosingPairs: <CharacterPair>[
                CharacterPair('(', ')', beforeText: r'^foo\('),
              ],
            ),
          );
      final MonacoEditorController controller = _controller(
        text: 'foo\nbar',
        languageId: 'custom',
        registry: registry,
      );
      controller.setSelections(<Selection>[caret(1, 4), caret(2, 4)]);
      controller.applyTextInput(
        'foo(\nbar',
        selectionAnchorOffset: 4,
        selectionExtentOffset: 4,
      );
      // Only the line whose prefix + typed `(` matches `beforeText` closes.
      expect(controller.value, 'foo()\nbar(');
      expect(controller.selections, <Selection>[caret(1, 5), caret(2, 5)]);
    });

    test('multi-character opening tokens match on their full token '
        '(HTML comment pairs via blockCommentStartToken)', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register(
            'htmlish',
            const LanguageConfiguration(
              comments: CommentRule(
                blockComment: BlockCommentConfig(start: '<!--', end: '-->'),
              ),
              autoClosingPairs: <CharacterPair>[CharacterPair('<!--', '-->')],
            ),
          );
      final MonacoEditorController controller = _controller(
        text: '<!-\n<!-',
        languageId: 'htmlish',
        registry: registry,
      );
      // Typing the final `-` completes the `<!--` open pair and inserts `-->`
      // as the comment pair close (`_findAutoClosingPairOpen`).
      controller.setSelections(<Selection>[caret(1, 4), caret(2, 4)]);
      controller.applyTextInput(
        '<!--\n<!-',
        selectionAnchorOffset: 4,
        selectionExtentOffset: 4,
      );
      expect(controller.value, '<!---->\n<!---->');
      expect(controller.selections, <Selection>[caret(1, 5), caret(2, 5)]);

      // `autoClosingComments: never` keeps the comment pair from closing.
      final MonacoEditorController disabled = _controller(
        text: '<!-\n<!-',
        languageId: 'htmlish',
        registry: registry,
        options: MonacoEditorOptions(
          detectIndentation: false,
          extraOptions: const <String, Object?>{'autoClosingComments': 'never'},
        ),
      );
      disabled.setSelections(<Selection>[caret(1, 4), caret(2, 4)]);
      disabled.applyTextInput(
        '<!--\n<!-',
        selectionAnchorOffset: 4,
        selectionExtentOffset: 4,
      );
      expect(disabled.value, '<!--\n<!--');
      expect(disabled.selections, <Selection>[caret(1, 5), caret(2, 5)]);
    });
  });

  group('autoClosingPairs notIn token gate', () {
    // `StandardAutoClosingPairConditional.shouldAutoClose`
    // (`languageConfiguration.ts:348-357`): a pair with `notIn` does not
    // auto-close when the token before the caret has one of the listed
    // standard token types. Wave133 reads the token at `column - 2` and the
    // inserted neutral character's token (`getTokenTypeIfInsertingCharacter`)
    // from line tokenization; a language without a tokenizer behaves like
    // upstream's null tokenization (everything `Other`).
    const LanguageConfiguration configuration = LanguageConfiguration(
      autoClosingPairs: <CharacterPair>[
        CharacterPair('"', '"', notIn: <String>['string', 'comment']),
        CharacterPair("'", "'", notIn: <String>['string']),
        CharacterPair('(', ')', notIn: <String>['comment']),
      ],
    );
    const CharacterPair doubleQuote = CharacterPair(
      '"',
      '"',
      notIn: <String>['string', 'comment'],
    );
    const CharacterPair singleQuote = CharacterPair(
      "'",
      "'",
      notIn: <String>['string'],
    );
    const CharacterPair paren = CharacterPair(
      '(',
      ')',
      notIn: <String>['comment'],
    );

    MonacoEditorController tokenizedController(
      String text,
      LanguageConfigurationRegistry registry,
    ) {
      final MonacoEditorController controller = _controller(
        text: text,
        languageId: 'notinlang',
        registry: registry,
      );
      controller.tokenizationRegistry = LanguageTokenizationRegistry()
        ..register('notinlang', const _ScopeTokenizer());
      return controller;
    }

    test('notIn blocks quotes/pairs inside string and comment tokens', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register('notinlang', configuration);

      // `// ` is a comment token; the char before the caret is the space, so
      // the word-character quote guard does not interfere.
      final MonacoEditorController comment = tokenizedController(
        '// ',
        registry,
      );
      expect(comment.canAutoClosePair(doubleQuote, 3), isFalse);
      expect(comment.canAutoClosePair(singleQuote, 3), isTrue);
      expect(comment.canAutoClosePair(paren, 3), isFalse);

      // `" ` is a string token.
      final MonacoEditorController string = tokenizedController('" ', registry);
      expect(string.canAutoClosePair(doubleQuote, 2), isFalse);
      expect(string.canAutoClosePair(singleQuote, 2), isFalse);
      // `comment` is not in the paren pair's notIn list.
      expect(string.canAutoClosePair(paren, 2), isTrue);

      // `Other` tokens allow every pair.
      final MonacoEditorController plain = tokenizedController(
        'abc ',
        registry,
      );
      expect(plain.canAutoClosePair(doubleQuote, 4), isTrue);
      expect(plain.canAutoClosePair(paren, 4), isTrue);
    });

    test(
      'without a tokenizer every token is Other and notIn does not block',
      () {
        final LanguageConfigurationRegistry registry =
            LanguageConfigurationRegistry()
              ..register('notinlang', configuration);
        final MonacoEditorController controller = _controller(
          text: '// ',
          languageId: 'notinlang',
          registry: registry,
        );
        expect(controller.canAutoClosePair(doubleQuote, 3), isTrue);
        expect(controller.canAutoClosePair(paren, 3), isTrue);
      },
    );

    test('isAutoCloseAllowedInTokenType mirrors isOK', () {
      expect(isAutoCloseAllowedInTokenType(doubleQuote, 'string'), isFalse);
      expect(isAutoCloseAllowedInTokenType(doubleQuote, 'comment'), isFalse);
      expect(isAutoCloseAllowedInTokenType(doubleQuote, 'regex'), isTrue);
      expect(isAutoCloseAllowedInTokenType(doubleQuote, 'other'), isTrue);
      expect(isAutoCloseAllowedInTokenType(singleQuote, 'string'), isFalse);
      expect(isAutoCloseAllowedInTokenType(singleQuote, 'comment'), isTrue);
      expect(isAutoCloseAllowedInTokenType(paren, 'comment'), isFalse);
      expect(isAutoCloseAllowedInTokenType(paren, 'string'), isTrue);
    });
  });

  group('surroundingPairs / autoSurround read CursorConfiguration', () {
    test('surrounding pairs and autoSurround modes follow the snapshot', () {
      const CharacterPair paren = CharacterPair('(', ')');
      const CharacterPair angle = CharacterPair('<', '>');
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register(
            'custom',
            const LanguageConfiguration(
              autoClosingPairs: <CharacterPair>[paren],
              surroundingPairs: <CharacterPair>[angle],
            ),
          );
      final MonacoEditorController controller = _controller(
        text: 'abc',
        languageId: 'custom',
        registry: registry,
      );

      expect(controller.surroundingPairs, <CharacterPair>[angle]);
      expect(controller.canSurroundSelection(angle, 0, 3), isTrue);
      // `(` is in autoClosingPairs but not in surroundingPairs.
      expect(controller.canSurroundSelection(paren, 0, 3), isFalse);

      // `autoSurround: quotes` only surrounds quotes; `<` is a bracket.
      controller.options = controller.options.copyWith(
        autoSurround: MonacoAutoSurround.quotes,
      );
      expect(controller.canSurroundSelection(angle, 0, 3), isFalse);
      controller.options = controller.options.copyWith(
        autoSurround: MonacoAutoSurround.brackets,
      );
      expect(controller.canSurroundSelection(angle, 0, 3), isTrue);
      controller.options = controller.options.copyWith(
        autoSurround: MonacoAutoSurround.never,
      );
      expect(controller.canSurroundSelection(angle, 0, 3), isFalse);
    });

    test('language-configuration changes refresh surroundingPairs', () {
      const CharacterPair brace = CharacterPair('{', '}');
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register(
            'custom',
            const LanguageConfiguration(
              autoClosingPairs: <CharacterPair>[CharacterPair('(', ')')],
              surroundingPairs: <CharacterPair>[CharacterPair('<', '>')],
            ),
          );
      final MonacoEditorController controller = _controller(
        text: 'abc',
        languageId: 'custom',
        registry: registry,
      );
      expect(controller.surroundingPairs, <CharacterPair>[
        const CharacterPair('<', '>'),
      ]);

      final MonacoDisposable registration = registry.register(
        'custom',
        const LanguageConfiguration(surroundingPairs: <CharacterPair>[brace]),
      );
      addTearDown(registration);
      expect(controller.surroundingPairs, <CharacterPair>[brace]);
      expect(controller.canSurroundSelection(brace, 0, 3), isTrue);
      expect(
        controller.canSurroundSelection(const CharacterPair('<', '>'), 0, 3),
        isFalse,
      );
    });
  });

  group('autoClosingPairs / findAutoClosingPairOpen public bridge helper', () {
    test('autoClosingPairs exposes the cached CursorConfiguration snapshot', () {
      const CharacterPair comment = CharacterPair('<!--', '-->');
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register(
            'htmlish',
            const LanguageConfiguration(
              comments: CommentRule(
                blockComment: BlockCommentConfig(start: '<!--', end: '-->'),
              ),
              autoClosingPairs: <CharacterPair>[comment],
            ),
          );
      final MonacoEditorController controller = _controller(
        text: '<!-\n<!-',
        languageId: 'htmlish',
        registry: registry,
      );
      expect(controller.autoClosingPairs, <CharacterPair>[comment]);
      expect(controller.autoClosingPairs[0], same(comment));

      // `findAutoClosingPairOpen(caretOffset, ch)` takes the caret position
      // before the typed character (`_findAutoClosingPairOpen` upstream).
      expect(controller.findAutoClosingPairOpen(3, '-'), same(comment));
      // `<!` on line 2 does not end in the `<!-` prefix.
      expect(controller.findAutoClosingPairOpen(2, '-'), isNull);
      // Only the last character of a multi-character opening token matches.
      expect(controller.findAutoClosingPairOpen(3, '!'), isNull);
    });

    test('picks the longest opening token ending in the typed character', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register(
            'jsish',
            const LanguageConfiguration(
              autoClosingPairs: <CharacterPair>[
                CharacterPair('\${', '}'),
                CharacterPair('{', '}'),
              ],
            ),
          );
      final MonacoEditorController controller = _controller(
        text: r'$x',
        languageId: 'jsish',
        registry: registry,
      );
      // `$` directly before the caret makes `\${` the longest matching token.
      expect(controller.findAutoClosingPairOpen(1, '{')?.open, r'${');
      // Without the prefix only `{` matches.
      controller.value = 'x';
      expect(controller.findAutoClosingPairOpen(1, '{')?.open, '{');
    });

    test('beforeText gates candidate selection per line', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register(
            'bt',
            const LanguageConfiguration(
              autoClosingPairs: <CharacterPair>[
                CharacterPair('(', ')', beforeText: r'^foo\('),
              ],
            ),
          );
      final MonacoEditorController controller = _controller(
        text: 'foo\nbar',
        languageId: 'bt',
        registry: registry,
      );
      // Line 1 `foo` + typed `(` matches `^foo\(`.
      expect(controller.findAutoClosingPairOpen(3, '(')?.close, ')');
      // Line 2 `bar` + typed `(` does not.
      expect(controller.findAutoClosingPairOpen(7, '('), isNull);
    });
  });
}
