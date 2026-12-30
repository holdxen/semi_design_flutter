// Upstream-derived tests for the auto-closing token-type gates (wave133,
// MON-F-51 residual: `notIn` scope-prefix approximation + full-document
// `safeTokenize` per checked pair).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:215-330` —
//     `AutoClosingOpenCharTypeOperation.getAutoClosingPair`:
//     `isCheapToTokenize(lineNumber)` ("Do not force tokenization") →
//     `forceTokenization(lineNumber)` → `getLineTokens(lineNumber)` →
//     `pair.shouldAutoClose(scopedLineTokens, ...)` (token at `column - 2`) →
//     `pair.findNeutralCharacter()` →
//     `model.tokenization.getTokenTypeIfInsertingCharacter(lineNumber,
//     beforeColumn, neutralCharacter)` → `pair.isOK(tokenType)`.
//   * `src/vs/editor/common/languages/languageConfiguration.ts:335-389` —
//     `isOK` (`Comment`/`String`/`RegEx`/`Other`) and `findNeutralCharacter`.
//   * `src/vs/editor/common/languages/supports/tokenization.ts:250-267` —
//     `toStandardTokenType(tokenType)`: `\b(comment|string|regex|regexp)\b`.
//   * `src/vs/editor/common/model/tokens/tokenizerSyntaxTokenBackend.ts:301-312`,
//     `src/vs/editor/common/model/textModelTokens.ts:77-103`
//     (`getTokenTypeIfInsertingCharacter` inserts the neutral character at
//     `position.column - 1`, re-tokenizes the modified line from the line's
//     start state and reads the type at the inserted offset), `:124-139`
//     (`isCheapToTokenize`: first invalid line < 2048).
//   * `src/vs/editor/test/browser/controller/cursor.test.ts:4360-4375` —
//     "issue #132912: quotes should not auto-close if they are closing a
//     string": `const t2 = \`something \${t1}` + typing a backtick at the end
//     must not auto-close; the character before the caret is `Other`, the
//     inserted neutral character is `String` (the probe blocks it).
//   * `:4352-4361` — "issue #61070: backtick should auto-close after a word
//     character"; `:4378-4400` — the upstream tokenizer-backed open-paren
//     sweep calls `forceTokenization(lineNumber)` before each assertion.
//
// The port's bound model path is covered by the counting/cheap tests (only
// lines through the caret are tokenized, cached lines are reused, edits and
// language switches invalidate); the headless registry fallback is covered by
// the JavaScript/HTML tokenizer tests.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/auto_closing_token_type.dart'
    show standardTokenTypeAtOffset, standardTokenTypeOfToken;
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/language/auto_closing.dart'
    show findNeutralCharacter;
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/encoded_tokens_provider.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_registry.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';
import 'package:semi_design_flutter/src/monaco/languages/html_tokenizer.dart'
    show HtmlTokenizer;
import 'package:semi_design_flutter/src/monaco/languages/script_tokenizer.dart'
    show JavaScriptTokenizer;
import 'package:semi_design_flutter/src/monaco/textmate/encoded_token_attributes.dart';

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

int _endOfLine(MonacoEditorController controller, int lineNumber) {
  final String line = controller.model.getLineContent(lineNumber);
  return controller.model.getOffsetAt(lineNumber, line.length + 1);
}

/// Binds [tokenRegistry] to the attached `TextModel.tokenization` the way
/// `SemiCodeEditor._rebuildViewModel` does, so the controller's
/// `canAutoClosePair` takes the bound model path.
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

// ---------------------------------------------------------------------------
// Token streams used by the JS/HTML registry-fallback tests.
// ---------------------------------------------------------------------------

const CharacterPair _dQuote = CharacterPair(
  '"',
  '"',
  notIn: <String>['string'],
);
const CharacterPair _sQuote = CharacterPair(
  "'",
  "'",
  notIn: <String>['string', 'comment'],
);
const CharacterPair _backtick = CharacterPair(
  '`',
  '`',
  notIn: <String>['string', 'comment'],
);
const CharacterPair _anyParen = CharacterPair('(', ')');
const CharacterPair _noCommentParen = CharacterPair(
  '(',
  ')',
  notIn: <String>['comment'],
);
const CharacterPair _noRegexParen = CharacterPair(
  '(',
  ')',
  notIn: <String>['regex'],
);
const CharacterPair _htmlCommentPair = CharacterPair(
  '<!--',
  '-->',
  notIn: <String>['comment', 'string'],
);

/// `extensions/typescript-basics/language-configuration.json` shape used by
/// upstream's `autoClosingLanguageId` fixture: quotes have `notIn`, brackets
/// are unrestricted. `notIn` on the separate paren pairs is supplied by the
/// passed pair itself, like upstream's `StandardAutoClosingPairConditional`.
const LanguageConfiguration _jsConfiguration = LanguageConfiguration(
  comments: CommentRule(
    lineComment: '//',
    blockComment: BlockCommentConfig(start: '/*', end: '*/'),
  ),
  autoClosingPairs: <CharacterPair>[
    CharacterPair('{', '}'),
    CharacterPair('[', ']'),
    CharacterPair('(', ')'),
    CharacterPair("'", "'", notIn: <String>['string', 'comment']),
    CharacterPair('"', '"', notIn: <String>['string']),
    CharacterPair('`', '`', notIn: <String>['string', 'comment']),
  ],
);

const LanguageConfiguration _htmlConfiguration = LanguageConfiguration(
  comments: CommentRule(
    blockComment: BlockCommentConfig(start: '<!--', end: '-->'),
  ),
  autoClosingPairs: <CharacterPair>[
    CharacterPair('<!--', '-->', notIn: <String>['comment', 'string']),
    CharacterPair('"', '"', notIn: <String>['string']),
    CharacterPair('(', ')'),
  ],
);

MonacoEditorController _jsController(String text) {
  final LanguageConfigurationRegistry configs = LanguageConfigurationRegistry()
    ..register('javascript', _jsConfiguration);
  final MonacoEditorController controller = _controller(
    text: text,
    languageId: 'javascript',
    registry: configs,
  );
  controller.tokenizationRegistry = LanguageTokenizationRegistry()
    ..register('javascript', const JavaScriptTokenizer());
  return controller;
}

MonacoEditorController _htmlController(String text) {
  final LanguageConfigurationRegistry configs = LanguageConfigurationRegistry()
    ..register('html', _htmlConfiguration);
  final MonacoEditorController controller = _controller(
    text: text,
    languageId: 'html',
    registry: configs,
  );
  controller.tokenizationRegistry = LanguageTokenizationRegistry()
    ..register('html', const HtmlTokenizer());
  return controller;
}

// ---------------------------------------------------------------------------
// Counting tokenizer for the cheap/force/cache/invalidation tests.
// ---------------------------------------------------------------------------

class _PlainState extends TokenizerState {
  const _PlainState();

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) => other is _PlainState;
}

/// Stateless line tokenizer: `//` lines are comments, `"` lines are strings
/// and everything else is `Other`. Records every `tokenizeLine` call (both
/// line tokenization and neutral-character probe re-tokenization) so tests
/// can prove which lines were touched.
class _CountingTokenizer extends StatefulTokenizationSupport<TokenizerState> {
  _CountingTokenizer({this.commentEveryLine = false});

  /// When true every line is a comment token (used for the language-switch
  /// invalidation test's second language).
  final bool commentEveryLine;

  int calls = 0;
  final List<String> tokenizedLines = <String>[];

  @override
  String get languageId => 'countlang';

  @override
  String get tokenPostfix => 'cl';

  @override
  TokenizerState get initialState => const _PlainState();

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    TokenizerState state,
  ) {
    calls++;
    tokenizedLines.add(line);
    final TokenLineBuilder builder = TokenLineBuilder(
      line: line,
      defaultPostfix: 'cl',
    );
    if (commentEveryLine || line.startsWith('//')) {
      builder.add(0, line.length, 'comment');
    } else if (line.startsWith('"')) {
      builder.add(0, line.length, 'string');
    }
    return TokenizationLineResult(tokens: builder.build(), endState: state);
  }
}

const LanguageConfiguration _countingConfiguration = LanguageConfiguration(
  autoClosingPairs: <CharacterPair>[
    CharacterPair('(', ')', notIn: <String>['comment']),
  ],
);

MonacoEditorController _countingController(
  String text,
  _CountingTokenizer tokenizer, {
  LanguageTokenizationRegistry? tokenRegistry,
  bool bindModel = true,
}) {
  final LanguageConfigurationRegistry configs = LanguageConfigurationRegistry()
    ..register('countlang', _countingConfiguration)
    ..register('otherlang', _countingConfiguration);
  final MonacoEditorController controller = _controller(
    text: text,
    languageId: 'countlang',
    registry: configs,
  );
  final LanguageTokenizationRegistry registry =
      tokenRegistry ??
      (LanguageTokenizationRegistry()..register('countlang', tokenizer));
  if (bindModel) {
    _attachBoundModel(controller, registry);
  } else {
    controller.tokenizationRegistry = registry;
  }
  return controller;
}

class _EmptyLineCommentState extends TokenizerState {
  const _EmptyLineCommentState({this.inComment = false});

  final bool inComment;

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) =>
      other is _EmptyLineCommentState && other.inComment == inComment;
}

/// A TextMate-shaped tokenizer: the EMPTY line inside the carried block
/// comment still carries a `comment` token (a grammar tokenizes `''` from
/// the stack), while non-empty lines are plain `text` — so the gate's
/// neutral-character probe (`'0'`) stays `Other` and the test isolates the
/// empty-line read itself. `/*` / `*/` toggle the carried state.
class _EmptyLineCommentTokenizer
    extends StatefulTokenizationSupport<_EmptyLineCommentState> {
  const _EmptyLineCommentTokenizer();

  @override
  String get languageId => 'emptyComment';

  @override
  String get tokenPostfix => 'ec';

  @override
  _EmptyLineCommentState get initialState => const _EmptyLineCommentState();

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    _EmptyLineCommentState state,
  ) {
    bool inComment = state.inComment;
    if (line.isEmpty) {
      return TokenizationLineResult(
        tokens: <TokenizedToken>[
          TokenizedToken(
            startIndex: 0,
            endIndex: 0,
            type: 'comment',
            scope: 'comment.ec',
            language: 'ec',
          ),
        ],
        endState: _EmptyLineCommentState(inComment: inComment),
      );
    }
    if (line.contains('/*')) inComment = true;
    if (line.contains('*/')) inComment = false;
    return TokenizationLineResult(
      tokens: <TokenizedToken>[
        TokenizedToken(startIndex: 0, endIndex: line.length, type: 'text'),
      ],
      endState: _EmptyLineCommentState(inComment: inComment),
    );
  }
}

class _EncodedGateState extends TokenizerState {
  const _EncodedGateState({this.inComment = false});

  final bool inComment;

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) =>
      other is _EncodedGateState && other.inComment == inComment;
}

/// An ENCODED-ONLY provider (wave182's `_EncodedCommentProvider` shape in
/// `electric_character_typing_test.dart`): only `tokenizeEncoded` is
/// implemented — the base `tokenize` throws `UnsupportedError('Not
/// supported!')` — so `forceTokenization` fills ONLY the model's ENCODED
/// store and the typed store keeps its documented `nullTokenize` fallback
/// (one whole-line `Other` token). Lines inside a carried `/* … */` block
/// (or opening one) are `comment`, a line containing `"` is `string`,
/// everything else is `other`.
class _EncodedCommentStringProvider extends MonacoEncodedTokensProvider {
  _EncodedCommentStringProvider();

  @override
  TokenizerState getInitialState() => const _EncodedGateState();

  @override
  MonacoEncodedLineTokens tokenizeEncoded(String line, TokenizerState state) {
    final bool inComment = state is _EncodedGateState && state.inComment;
    final bool opens = line.contains('/*');
    final bool closes = line.contains('*/');
    final bool comment = inComment || opens;
    final bool string = !comment && line.contains('"');
    final int metadata = EncodedTokenAttributes.set(
      0,
      // The controller tests install no language codec, so the store's own
      // encoded language id is 0 (`LanguageId.Null`) — the token's language
      // slot matches it (top-level language), like wave182's provider.
      languageId: 0,
      tokenType: comment
          ? OptionalStandardTokenType.comment
          : string
          ? OptionalStandardTokenType.string
          : OptionalStandardTokenType.other,
      fontStyle: FontStyle.none,
      foreground: 1,
      background: 2,
    );
    final bool nextInComment = opens ? true : (closes ? false : inComment);
    return MonacoEncodedLineTokens(
      tokens: <int>[0, metadata],
      endState: _EncodedGateState(inComment: nextInComment),
    );
  }
}

/// Language configuration for the wave183 encoded-store gate tests: a
/// comment-notIn paren and a string-notIn quote, the two `notIn` directions
/// the gate reads tokens for.
const LanguageConfiguration _encGateConfiguration = LanguageConfiguration(
  autoClosingPairs: <CharacterPair>[
    CharacterPair('(', ')', notIn: <String>['comment']),
    CharacterPair('"', '"', notIn: <String>['string']),
  ],
);

// ---------------------------------------------------------------------------
// wave184: upstream's auto-closing tokenization fixture — an ENCODED-ONLY
// provider for the neutral-character probe + line start state (wave183 §6
// residual 1). Upstream
// `TokenizerWithStateStoreAndTextModel.getTokenTypeIfInsertingCharacter`
// (`textModelTokens.ts:77-103`) reads `getStartState(position.lineNumber)`
// from the STATE store (`:35-37` -> `TrackingTokenizationStateStore.getStartState`
// `:271-274`: line 1 -> the initial state, later lines -> the previous
// line's stored end state) and re-tokenizes the modified line through
// `safeTokenize` (`:426-443`), which ALWAYS calls `tokenizeEncoded`. The
// port's bound probe read the start state from the TYPED store (null for an
// encoded-only provider beyond line 1) and re-tokenized classically
// (`support.tokenizeLine` -> `UnsupportedError` -> `nullTokenize` ->
// whole-line `Other`), so the probe saw `Other` where upstream sees the
// decoded encoded token — the RED-before divergence pinned below.
// ---------------------------------------------------------------------------

/// Upstream's state classes of `setupAutoClosingLanguageTokenization`
/// (`cursor.test.ts:1272-1305`): `BaseState` / `StringState` /
/// `BlockCommentState` — immutable (`clone() => this`), like upstream.
sealed class _AcState extends TokenizerState {
  const _AcState();
}

class _AcBaseState extends _AcState {
  const _AcBaseState({this.parent});

  final _AcState? parent;

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) {
    if (other is! _AcBaseState) return false;
    if (parent == null && other.parent == null) return true;
    if (parent == null || other.parent == null) return false;
    return parent!.equals(other.parent!);
  }
}

class _AcStringState extends _AcState {
  const _AcStringState({required this.char, required this.parentState});

  final String char;
  final _AcState parentState;

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) =>
      other is _AcStringState &&
      char == other.char &&
      parentState.equals(other.parentState);
}

class _AcBlockCommentState extends _AcState {
  const _AcBlockCommentState({required this.parentState});

  final _AcState parentState;

  @override
  TokenizerState clone() => this;

  // Upstream tests `other instanceof StringState` here — a typo in
  // `cursor.test.ts:1303` — ported verbatim (the path never compares states).
  @override
  bool equals(TokenizerState other) =>
      other is _AcStringState && parentState.equals(other.parentState);
}

final RegExp _acPlainRun = RegExp(r'''^[^'"`{}/]+''');
final RegExp _acQuote = RegExp(r'''^['"`]''');
final RegExp _acStringRun = RegExp(r'''^[^\\'"`$]+''');
final RegExp _acBlockRun = RegExp(r'^[^*]+');

/// 1:1: `setupAutoClosingLanguageTokenization`'s `tokenizeEncoded`
/// (`cursor.test.ts:1308-1393`) — an ENCODED-ONLY provider: upstream
/// registers `tokenize: undefined!`, so only the encoded projection exists
/// (the port's `MonacoEncodedTokensProvider` base `tokenize` throws the same
/// `UnsupportedError('Not supported!')`). `advance()` is ported
/// branch-for-branch; tokens are emitted as start-offset pairs like the
/// upstream `Uint32Array` build (`:1329-1341`).
class _UpstreamAutoClosingProvider extends MonacoEncodedTokensProvider {
  @override
  TokenizerState getInitialState() => const _AcBaseState();

  @override
  MonacoEncodedLineTokens tokenizeEncoded(String line, TokenizerState state) {
    if (state is! _AcState) {
      // Upstream `advance()`'s `throw new Error('unknown state')`.
      throw StateError('unknown state');
    }
    String rest = line;
    _AcState current = state;
    final List<({int length, int type})> tokens = <({int length, int type})>[];

    void generateToken(int length, int type, [_AcState? newState]) {
      if (tokens.isNotEmpty && tokens.last.type == type) {
        // Upstream grows the last token when the type repeats
        // (`cursor.test.ts:1315-1317`).
        tokens[tokens.length - 1] = (
          length: tokens.last.length + length,
          type: type,
        );
      } else {
        tokens.add((length: length, type: type));
      }
      rest = rest.substring(length);
      if (newState != null) current = newState;
    }

    while (rest.isNotEmpty) {
      final _AcState branch = current;
      if (branch is _AcBaseState) {
        final Match? m1 = _acPlainRun.firstMatch(rest);
        if (m1 != null) {
          generateToken(m1.group(0)!.length, StandardTokenType.other);
          continue;
        }
        if (_acQuote.hasMatch(rest)) {
          generateToken(
            1,
            StandardTokenType.string,
            _AcStringState(char: rest.substring(0, 1), parentState: branch),
          );
          continue;
        }
        if (rest.startsWith('{')) {
          generateToken(1, StandardTokenType.other, _AcBaseState(parent: branch));
          continue;
        }
        if (rest.startsWith('}')) {
          generateToken(
            1,
            StandardTokenType.other,
            branch.parent ?? const _AcBaseState(),
          );
          continue;
        }
        if (rest.startsWith('//')) {
          generateToken(rest.length, StandardTokenType.comment);
          continue;
        }
        if (rest.startsWith('/*')) {
          generateToken(
            2,
            StandardTokenType.comment,
            _AcBlockCommentState(parentState: branch),
          );
          continue;
        }
        generateToken(1, StandardTokenType.other, branch);
        continue;
      }
      if (branch is _AcStringState) {
        final Match? m1 = _acStringRun.firstMatch(rest);
        if (m1 != null) {
          generateToken(m1.group(0)!.length, StandardTokenType.string);
          continue;
        }
        if (rest.startsWith('\\')) {
          generateToken(2, StandardTokenType.string);
          continue;
        }
        if (rest.substring(0, 1) == branch.char) {
          generateToken(1, StandardTokenType.string, branch.parentState);
          continue;
        }
        if (rest.startsWith(r'${')) {
          generateToken(
            2,
            StandardTokenType.other,
            _AcBaseState(parent: branch),
          );
          continue;
        }
        generateToken(1, StandardTokenType.other, branch);
        continue;
      }
      if (branch is _AcBlockCommentState) {
        final Match? m1 = _acBlockRun.firstMatch(rest);
        if (m1 != null) {
          generateToken(m1.group(0)!.length, StandardTokenType.string);
          continue;
        }
        if (rest.startsWith('*/')) {
          generateToken(2, StandardTokenType.comment, branch.parentState);
          continue;
        }
        generateToken(1, StandardTokenType.other, branch);
        continue;
      }
      throw StateError('unknown state');
    }

    final List<int> pairs = <int>[];
    int startIndex = 0;
    for (final ({int length, int type}) token in tokens) {
      pairs.add(startIndex);
      // The controller tests install no language codec, so the store's own
      // encoded language id is 0 (`LanguageId.Null`) — the token's language
      // slot matches it (top-level language), like wave183's provider.
      pairs.add(EncodedTokenAttributes.set(0, tokenType: token.type));
      startIndex += token.length;
    }
    return MonacoEncodedLineTokens(tokens: pairs, endState: current);
  }
}

/// Language configuration for the wave184 probe tests: upstream's #132912
/// backtick (`notIn` string/comment) plus a comment-notIn paren for the
/// start-state direction.
const LanguageConfiguration _encProbeConfiguration = LanguageConfiguration(
  autoClosingPairs: <CharacterPair>[
    CharacterPair('`', '`', notIn: <String>['string', 'comment']),
    CharacterPair('(', ')', notIn: <String>['comment']),
  ],
);

void main() {
  group('standard token type mirrors upstream toStandardTokenType', () {
    TokenizedToken token(String type, {String scope = ''}) => TokenizedToken(
      startIndex: 0,
      endIndex: 1,
      type: type,
      scope: scope,
      language: '',
    );

    test(
      'matches comment/string/regex/regexp with word boundaries anywhere',
      () {
        expect(
          standardTokenTypeOfToken(token('comment', scope: 'comment.cl')),
          'comment',
        );
        expect(
          standardTokenTypeOfToken(
            token('comment.doc', scope: 'comment.doc.cl'),
          ),
          'comment',
        );
        expect(
          standardTokenTypeOfToken(token('string', scope: 'string.cl')),
          'string',
        );
        expect(
          standardTokenTypeOfToken(
            token('string.invalid', scope: 'string.invalid.cl'),
          ),
          'string',
        );
        expect(
          standardTokenTypeOfToken(token('regexp', scope: 'regexp.cl')),
          'regex',
        );
        expect(
          standardTokenTypeOfToken(token('regex', scope: 'regex.cl')),
          'regex',
        );
        // Upstream's `\b(comment|string|regex|regexp)\b` is not a prefix check:
        // a scope that contains the word later still matches.
        expect(
          standardTokenTypeOfToken(
            token('meta.embedded.string', scope: 'meta.embedded.string.cl'),
          ),
          'string',
        );
        // `commentary`/`stringy` are not the words `comment`/`string`.
        expect(
          standardTokenTypeOfToken(token('commentary', scope: 'commentary.cl')),
          'other',
        );
        expect(
          standardTokenTypeOfToken(token('stringy', scope: 'stringy.cl')),
          'other',
        );
        expect(
          standardTokenTypeOfToken(token('keyword', scope: 'keyword.cl')),
          'other',
        );
        expect(standardTokenTypeOfToken(token('text')), 'other');
      },
    );

    test('token at offset uses findTokenIndexAtOffset boundary rules', () {
      final List<TokenizedToken> tokens = <TokenizedToken>[
        const TokenizedToken(
          startIndex: 0,
          endIndex: 5,
          type: 'comment',
          scope: 'comment.cl',
        ),
        const TokenizedToken(
          startIndex: 5,
          endIndex: 10,
          type: 'string',
          scope: 'string.cl',
        ),
        const TokenizedToken(
          startIndex: 10,
          endIndex: 15,
          type: 'keyword',
          scope: 'keyword.cl',
        ),
      ];
      // Offset equal to a token's end is the first character of the next token.
      expect(standardTokenTypeAtOffset(tokens, 0), 'comment');
      expect(standardTokenTypeAtOffset(tokens, 4), 'comment');
      expect(standardTokenTypeAtOffset(tokens, 5), 'string');
      expect(standardTokenTypeAtOffset(tokens, 9), 'string');
      expect(standardTokenTypeAtOffset(tokens, 10), 'other');
      expect(standardTokenTypeAtOffset(tokens, 14), 'other');
      // Negative offsets resolve to the first token (`column - 2` at column 1).
      expect(standardTokenTypeAtOffset(tokens, -1), 'comment');
      // Empty token stream -> Other (`lineTokens.getCount() === 0`).
      expect(standardTokenTypeAtOffset(const <TokenizedToken>[], 0), 'other');
    });

    test(
      'findNeutralCharacter scans [0-9], [a-z], [A-Z] excluding open/close',
      () {
        expect(findNeutralCharacter(const CharacterPair('(', ')')), '0');
        // Digits in the pair are skipped in order; then lowercase.
        expect(
          findNeutralCharacter(const CharacterPair('0123456789', '')),
          'a',
        );
        expect(
          findNeutralCharacter(
            const CharacterPair('0123456789abcdefghijklmnopqrstuvwxyz', ''),
          ),
          'A',
        );
        expect(
          findNeutralCharacter(
            const CharacterPair(
              '0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ',
              '',
            ),
          ),
          isNull,
        );
        // Excluding a character that appears only in `close` also skips it.
        expect(findNeutralCharacter(const CharacterPair('', '0')), '1');
      },
    );
  });

  group('JS notIn gate uses line tokenization (registry fallback)', () {
    test('comments block comment-notIn pairs; comment-allowed pairs still close', () {
      final MonacoEditorController c = _jsController('// comment ');
      final int caret = c.model.getValue().length;

      // Token before the caret is `comment` (space inside the line comment).
      expect(c.canAutoClosePair(_sQuote, caret), isFalse);
      expect(c.canAutoClosePair(_backtick, caret), isFalse);
      expect(c.canAutoClosePair(_noCommentParen, caret), isFalse);
      // `"` only lists `string`: comment is allowed, and the neutral-character
      // probe (`0` inserted at the caret) is still a comment token.
      expect(c.canAutoClosePair(_dQuote, caret), isTrue);
      // No notIn at all: isOK(comment) is true.
      expect(c.canAutoClosePair(_anyParen, caret), isTrue);
    });

    test('unterminated string blocks string/comment notIn pairs', () {
      final MonacoEditorController c = _jsController('const x = "abc ');
      final int caret = c.model.getValue().length;

      expect(c.canAutoClosePair(_dQuote, caret), isFalse);
      expect(c.canAutoClosePair(_sQuote, caret), isFalse);
      expect(c.canAutoClosePair(_backtick, caret), isFalse);
      // The paren pair's notIn only lists `regex`, so a string token is fine;
      // the neutral-character probe (`0` inserted inside the unterminated
      // string) is still `string`, which is allowed for this pair.
      expect(c.canAutoClosePair(_noRegexParen, caret), isTrue);
      expect(c.canAutoClosePair(_anyParen, caret), isTrue);
    });

    test('closed string boundaries: after a close quote + space vs at the quote', () {
      // Caret after the closing quote + a space: the token before the caret is
      // plain text, and the probe inserts `0` after the closed string.
      final MonacoEditorController afterSpace = _jsController(
        'const x = "abc" ',
      );
      final int spaceCaret = afterSpace.model.getValue().length;
      expect(afterSpace.canAutoClosePair(_dQuote, spaceCaret), isTrue);
      expect(afterSpace.canAutoClosePair(_sQuote, spaceCaret), isTrue);
      expect(afterSpace.canAutoClosePair(_noCommentParen, spaceCaret), isTrue);

      // Caret directly after the closing quote: the quote itself is part of
      // the string token (`column - 2`), so string-notIn quotes stay blocked.
      final MonacoEditorController atEnd = _jsController('const x = "abc"');
      final int endCaret = atEnd.model.getValue().length;
      expect(atEnd.canAutoClosePair(_dQuote, endCaret), isFalse);
      expect(atEnd.canAutoClosePair(_sQuote, endCaret), isFalse);
      // A parenethesis without string in notIn is allowed; the probe inserts
      // `0` after the closing quote (a number/plain token).
      expect(atEnd.canAutoClosePair(_anyParen, endCaret), isTrue);
    });

    test('caret before and after an opening quote sees the string token', () {
      // At column 1 (`column - 2 == -1` resolves to the first token) and
      // directly after the opening quote, the token is `string`.
      final MonacoEditorController c = _jsController('"');
      expect(c.canAutoClosePair(_dQuote, 0), isFalse);
      expect(c.canAutoClosePair(_dQuote, 1), isFalse);
      expect(c.canAutoClosePair(_sQuote, 0), isFalse);
      expect(c.canAutoClosePair(_sQuote, 1), isFalse);

      // At the end of a comment line the token at `column - 2` is the
      // comment; `"` allows comment (its notIn only lists string).
      final MonacoEditorController comment = _jsController('//x ');
      final int commentEnd = comment.model.getValue().length;
      expect(comment.canAutoClosePair(_sQuote, commentEnd), isFalse);
      expect(comment.canAutoClosePair(_dQuote, commentEnd), isTrue);
    });

    test('regexp token blocks regex-notIn pairs at the literal and allows after it', () {
      // The JS tokenizer's regex lookahead produces `regexp` for `/ab/`.
      final MonacoEditorController atEnd = _jsController('x = /ab/');
      final int endCaret = atEnd.model.getValue().length;
      expect(atEnd.canAutoClosePair(_noRegexParen, endCaret), isFalse);
      // A pair that does not list `regex` is allowed in the regexp token.
      expect(atEnd.canAutoClosePair(_noCommentParen, endCaret), isTrue);
      expect(atEnd.canAutoClosePair(_anyParen, endCaret), isTrue);

      // After a space following the regexp literal, the char before the caret
      // is plain text and the probe's inserted `0` is a separate token too.
      final MonacoEditorController afterSpace = _jsController('x = /ab/ ');
      final int spaceCaret = afterSpace.model.getValue().length;
      expect(afterSpace.canAutoClosePair(_noRegexParen, spaceCaret), isTrue);
      expect(afterSpace.canAutoClosePair(_noCommentParen, spaceCaret), isTrue);
    });

    test('block comment state carries across lines', () {
      final MonacoEditorController open = _jsController(
        '/* start\n still comment ',
      );
      final int line2 = _endOfLine(open, 2);
      // Line 2's start state is `block comment`, so its token is `comment`
      // even though the line itself does not start with `//`.
      expect(open.canAutoClosePair(_sQuote, line2), isFalse);
      expect(open.canAutoClosePair(_noCommentParen, line2), isFalse);
      expect(open.canAutoClosePair(_dQuote, line2), isTrue);

      // Once line 2 closes the comment, the trailing space is plain text and
      // the neutral-character probe after it is plain text too.
      final MonacoEditorController closed = _jsController(
        '/* start\n still comment */ ',
      );
      final int closedCaret = _endOfLine(closed, 2);
      expect(closed.canAutoClosePair(_sQuote, closedCaret), isTrue);
      expect(closed.canAutoClosePair(_noCommentParen, closedCaret), isTrue);
      expect(closed.canAutoClosePair(_dQuote, closedCaret), isTrue);
    });

    test('neutral-character probe blocks a backtick closing a template string', () {
      // Upstream `cursor.test.ts:4360-4375`, issue #132912:
      // `const t2 = `something ${t1}` (no closing backtick) at the end.
      // Before the caret is `}` (Other inside the `${...}` expression), so the
      // token-at-`column - 2` check alone would allow the backtick. Inserting
      // the neutral character `0` leaves the tokenizer back in the template
      // string state, so the inserted character's token is `string` and the
      // `notIn: ['string', 'comment']` backtick pair must not auto-close.
      final MonacoEditorController c = _jsController(
        r'const t2 = `something ${t1}',
      );
      final int caret = c.model.getValue().length;
      expect(c.canAutoClosePair(_backtick, caret), isFalse);

      // A pair that allows strings (`(` has no notIn) still passes the probe.
      expect(c.canAutoClosePair(_anyParen, caret), isTrue);
    });
  });

  group('HTML notIn gate uses line tokenization (registry fallback)', () {
    test(
      'inside an HTML comment the comment pair and comment-notIn parens block',
      () {
        final MonacoEditorController c = _htmlController('<!-- ');
        final int caret = c.model.getValue().length;

        expect(c.canAutoClosePair(_htmlCommentPair, caret), isFalse);
        expect(c.canAutoClosePair(_noCommentParen, caret), isFalse);
        // `"` only forbids strings; a comment token is allowed, and inserting
        // the neutral character keeps the comment state.
        expect(c.canAutoClosePair(_dQuote, caret), isTrue);
        expect(c.canAutoClosePair(_anyParen, caret), isTrue);
      },
    );

    test('after a closed HTML comment + space the pair can close again', () {
      final MonacoEditorController afterSpace = _htmlController('<!-- x --> ');
      final int spaceCaret = afterSpace.model.getValue().length;
      expect(afterSpace.canAutoClosePair(_htmlCommentPair, spaceCaret), isTrue);
      expect(afterSpace.canAutoClosePair(_noCommentParen, spaceCaret), isTrue);
      expect(afterSpace.canAutoClosePair(_dQuote, spaceCaret), isTrue);

      // Directly at the closing `>` the previous token is still the comment.
      final MonacoEditorController atEnd = _htmlController('<!-- x -->');
      final int endCaret = atEnd.model.getValue().length;
      expect(atEnd.canAutoClosePair(_htmlCommentPair, endCaret), isFalse);
      expect(atEnd.canAutoClosePair(_noCommentParen, endCaret), isFalse);
      // `"` is allowed in a comment (only `string` is in its notIn), and the
      // inserted `0` after `-->` is plain text, so the probe allows it.
      expect(atEnd.canAutoClosePair(_dQuote, endCaret), isTrue);
    });

    test('basic-language attribute values are attribute.value (Other), not '
        'StandardTokenType.String', () {
      // Monaco's HTML basic-language tokenizer emits `attribute.value` for
      // quoted attribute values (`src/languages/definitions/html/html.ts:118-131`);
      // upstream `toStandardTokenType('attribute.value')` is `Other`, so a
      // `notIn: ['string']` pair is not blocked there. This is the same
      // standard token type the upstream standalone HTML tokenizer gives.
      final MonacoEditorController inside = _htmlController('<div title="a ');
      final int caret = inside.model.getValue().length;
      expect(inside.canAutoClosePair(_dQuote, caret), isTrue);
      expect(inside.canAutoClosePair(_noCommentParen, caret), isTrue);
      expect(inside.canAutoClosePair(_anyParen, caret), isTrue);

      final MonacoEditorController atQuote = _htmlController('<div title="a"');
      final int quoteCaret = atQuote.model.getValue().length;
      expect(atQuote.canAutoClosePair(_dQuote, quoteCaret), isTrue);
      expect(atQuote.canAutoClosePair(_noCommentParen, quoteCaret), isTrue);
    });

    test('embedded <script> string tokens participate in notIn', () {
      // HTML embeds the JavaScript tokenizer inside `<script>`: its
      // `string.invalid.js` token matches upstream's `\bstring\b`.
      final MonacoEditorController c = _htmlController('<script>const x = "a ');
      final int caret = c.model.getValue().length;
      expect(c.canAutoClosePair(_dQuote, caret), isFalse);
      expect(c.canAutoClosePair(_sQuote, caret), isFalse);
      expect(c.canAutoClosePair(_noCommentParen, caret), isTrue);
    });

    test('HTML comment state carries across lines', () {
      final MonacoEditorController open = _htmlController(
        '<!--\n still comment ',
      );
      final int line2 = _endOfLine(open, 2);
      expect(open.canAutoClosePair(_htmlCommentPair, line2), isFalse);
      expect(open.canAutoClosePair(_noCommentParen, line2), isFalse);
      expect(open.canAutoClosePair(_dQuote, line2), isTrue);

      final MonacoEditorController closed = _htmlController(
        '<!--\n still comment --> ',
      );
      final int closedCaret = _endOfLine(closed, 2);
      expect(closed.canAutoClosePair(_htmlCommentPair, closedCaret), isTrue);
      expect(closed.canAutoClosePair(_noCommentParen, closedCaret), isTrue);
    });
  });

  group('bound model tokenization path', () {
    test('cheap/force tokenizes only lines through the caret, caches lines and '
        'reuses them', () {
      final _CountingTokenizer tokenizer = _CountingTokenizer();
      final LanguageTokenizationRegistry tokenRegistry =
          LanguageTokenizationRegistry()..register('countlang', tokenizer);
      final MonacoEditorController c = _countingController(
        'alpha \nbeta \n// c \ngamma \ndelta ',
        tokenizer,
        tokenRegistry: tokenRegistry,
      );

      // Fresh caret line 4 is not cheap in the model store (valid prefix is
      // empty). The port catches up only through line 4 (`forceTokenization`)
      // and probes the modified line 4 — lines 5 is never tokenized.
      expect(tokenizer.calls, 0);
      expect(c.canAutoClosePair(_noCommentParen, _endOfLine(c, 4)), isTrue);
      expect(tokenizer.calls, 5);
      expect(tokenizer.tokenizedLines, <String>[
        'alpha ',
        'beta ',
        '// c ',
        'gamma ',
        'gamma 0',
      ]);
      expect(
        tokenizer.tokenizedLines.any((String line) => line.contains('delta')),
        isFalse,
      );

      // Line 3 is cached; reading it does not touch the tokenizer, and its
      // comment token blocks the comment-notIn pair before the probe.
      expect(c.canAutoClosePair(_noCommentParen, _endOfLine(c, 3)), isFalse);
      expect(tokenizer.calls, 5);

      // Line 5 is the first invalid short line now: forcing adds only line 5
      // plus its probe, never a sixth line.
      expect(c.canAutoClosePair(_noCommentParen, _endOfLine(c, 5)), isTrue);
      expect(tokenizer.calls, 7);
      expect(tokenizer.tokenizedLines.skip(5).toList(), <String>[
        'delta ',
        'delta 0',
      ]);

      // Re-checking cached line 1 does not re-tokenize `alpha ` itself; only
      // the neutral-character probe re-tokenizes the modified line.
      expect(c.canAutoClosePair(_noCommentParen, _endOfLine(c, 1)), isTrue);
      expect(tokenizer.calls, 8);
      expect(tokenizer.tokenizedLines.last, 'alpha 0');
      expect(
        tokenizer.tokenizedLines
            .where((String line) => line == 'alpha ')
            .length,
        1,
      );
    });

    test('editing invalidates the token suffix and the next check retokenizes '
        'from the changed line', () {
      final _CountingTokenizer tokenizer = _CountingTokenizer();
      final LanguageTokenizationRegistry tokenRegistry =
          LanguageTokenizationRegistry()..register('countlang', tokenizer);
      final MonacoEditorController c = _countingController(
        'alpha \nbeta \ngamma ',
        tokenizer,
        tokenRegistry: tokenRegistry,
      );

      // Warm lines 1..3 (line 3 check forces lines 1,2,3 + probe).
      expect(c.canAutoClosePair(_noCommentParen, _endOfLine(c, 3)), isTrue);
      expect(tokenizer.calls, 4);
      expect(
        tokenizer.tokenizedLines.any((String line) => line == '// x '),
        isFalse,
      );

      // Edit line 2 to a comment: the model tokenization drops lines 2..3
      // (line 1 stays accurate).
      c.value = 'alpha \n// x \ngamma ';
      expect(tokenizer.calls, 4); // Editing alone does not force tokenization.

      // Querying line 2 now sees the comment token; it must force line 2 only
      // and must not run the neutral probe because `column - 2` already blocks.
      expect(c.canAutoClosePair(_noCommentParen, _endOfLine(c, 2)), isFalse);
      expect(tokenizer.calls, 5);
      expect(tokenizer.tokenizedLines.last, '// x ');

      // Line 3 is invalid again (suffix invalidated by the edit); the next
      // check forces only line 3 + probe.
      expect(c.canAutoClosePair(_noCommentParen, _endOfLine(c, 3)), isTrue);
      expect(tokenizer.calls, 7);
      expect(tokenizer.tokenizedLines.skip(5).toList(), <String>[
        'gamma ',
        'gamma 0',
      ]);
    });

    test('language switch invalidates cached tokens and uses the new '
        'tokenizer/language configuration', () {
      final _CountingTokenizer first = _CountingTokenizer();
      final _CountingTokenizer second = _CountingTokenizer(
        commentEveryLine: true,
      );
      final LanguageTokenizationRegistry tokenRegistry =
          LanguageTokenizationRegistry()
            ..register('countlang', first)
            ..register('otherlang', second);
      final MonacoEditorController c = _countingController(
        'alpha \nbeta ',
        first,
        tokenRegistry: tokenRegistry,
      );

      expect(c.canAutoClosePair(_noCommentParen, _endOfLine(c, 2)), isTrue);
      expect(first.calls, 3); // lines 1,2 + probe
      expect(second.calls, 0);

      // `TextModel.setLanguage` resets the token store; the bound model adopts
      // the new language's support (upstream `_languageChanged`).
      c.languageId = 'otherlang';
      expect(first.calls, 3);
      expect(second.calls, 0);

      // The new tokenizer marks every line as `comment`; the comment-notIn
      // paren is blocked at `column - 2` (no probe).
      expect(c.canAutoClosePair(_noCommentParen, _endOfLine(c, 2)), isFalse);
      expect(second.calls, 2); // catch-up lines 1,2 only
      expect(second.tokenizedLines, <String>['alpha ', 'beta ']);
      expect(first.calls, 3);
    });

    test('caret line at/above CHEAP_TOKENIZATION_LENGTH_LIMIT is refused '
        'without tokenizing; 2047 is still tokenized', () {
      // Upstream `isCheapToTokenize`: `line.length < 2048` for the first
      // invalid line. 2048 is the upstream boundary (`textModelTokens.ts:135`).
      final _CountingTokenizer longTokenizer = _CountingTokenizer();
      final LanguageTokenizationRegistry longRegistry =
          LanguageTokenizationRegistry()..register('countlang', longTokenizer);
      final MonacoEditorController long = _countingController(
        'a' * 2048,
        longTokenizer,
        tokenRegistry: longRegistry,
      );
      expect(
        long.canAutoClosePair(_noCommentParen, _endOfLine(long, 1)),
        isFalse,
      );
      expect(longTokenizer.calls, 0);

      // The cheap guard is not conditional on `notIn`: a pair without notIn is
      // refused upstream too (`getAutoClosingPair` returns null for the whole
      // selection set).
      expect(long.canAutoClosePair(_anyParen, _endOfLine(long, 1)), isFalse);
      expect(longTokenizer.calls, 0);

      final _CountingTokenizer shortTokenizer = _CountingTokenizer();
      final LanguageTokenizationRegistry shortRegistry =
          LanguageTokenizationRegistry()..register('countlang', shortTokenizer);
      final MonacoEditorController short = _countingController(
        'a' * 2047,
        shortTokenizer,
        tokenRegistry: shortRegistry,
      );
      expect(
        short.canAutoClosePair(_noCommentParen, _endOfLine(short, 1)),
        isTrue,
      );
      // The long-enough-but-cheap line is tokenized (force) + probed.
      expect(shortTokenizer.calls, 2);
    });

    test('maxTokenizationLineLength and its per-language override are honored '
        'for the caret line and the probe', () {
      final _CountingTokenizer tokenizer = _CountingTokenizer();
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..register('countlang', tokenizer);
      final MonacoEditorController c = _countingController(
        '// c ',
        tokenizer,
        tokenRegistry: registry,
      );

      // Default threshold (20000): line 1 (`// c `, 5 chars) is a comment.
      expect(c.canAutoClosePair(_noCommentParen, _endOfLine(c, 1)), isFalse);
      expect(
        tokenizer.calls,
        1,
      ); // line tokenized; comment blocks before probe.
      expect(registry.maxTokenizationLineLengthFor('countlang'), 20000);

      // A per-language override of 3 skips the 5-char line and the 6-char
      // probe (`length >= limit`), yielding null-tokenization `Other`. The
      // registry change also resets the bound model's cache; the tokenizer is
      // never even called because the limit is checked before tokenizing.
      registry.setMaxTokenizationLineLengthOverride('countlang', 3);
      expect(registry.maxTokenizationLineLengthOverrideFor('countlang'), 3);
      expect(c.canAutoClosePair(_noCommentParen, _endOfLine(c, 1)), isTrue);
      expect(tokenizer.calls, 1);

      // Removing the override restores comment tokenization on the next call.
      registry.setMaxTokenizationLineLengthOverride('countlang', null);
      expect(c.canAutoClosePair(_noCommentParen, _endOfLine(c, 1)), isFalse);
      expect(tokenizer.calls, 2);
    });

    test('non-token guards reject before any tokenizer call; blocking token '
        'types skip the neutral probe', () {
      // Before-text/line-after guard failure: no tokenization is needed.
      final _CountingTokenizer guardTokenizer = _CountingTokenizer();
      final LanguageTokenizationRegistry guardRegistry =
          LanguageTokenizationRegistry()..register('countlang', guardTokenizer);
      final LanguageConfigurationRegistry configs =
          LanguageConfigurationRegistry()..register(
            'countlang',
            const LanguageConfiguration(
              autoClosingPairs: <CharacterPair>[CharacterPair('(', ')')],
              autoCloseBefore: 'x',
            ),
          );
      final MonacoEditorController guarded = MonacoEditorController(
        text: 'alpha]',
        languageId: 'countlang',
        languageConfigurations: configs,
        options: MonacoEditorOptions(detectIndentation: false),
      );
      addTearDown(guarded.dispose);
      _attachBoundModel(guarded, guardRegistry);
      // `]` is not in the configured `autoCloseBefore` set, so
      // `shouldAutoClosePair` rejects before the token gate.
      expect(guarded.canAutoClosePair(_anyParen, 5), isFalse);
      expect(guardTokenizer.calls, 0);

      // A comment token before the caret blocks the `notIn: comment` pair at
      // `column - 2`, so the neutral probe is not run (only line 1 is
      // tokenized, never the modified probe line).
      final _CountingTokenizer probeTokenizer = _CountingTokenizer();
      final LanguageTokenizationRegistry probeRegistry =
          LanguageTokenizationRegistry()..register('countlang', probeTokenizer);
      final MonacoEditorController blocked = _countingController(
        '// c ',
        probeTokenizer,
        tokenRegistry: probeRegistry,
      );
      expect(
        blocked.canAutoClosePair(_noCommentParen, _endOfLine(blocked, 1)),
        isFalse,
      );
      expect(probeTokenizer.calls, 1);
      expect(probeTokenizer.tokenizedLines, <String>['// c ']);
    });

    test('bound model JS template probe and multi-line comment state match the '
        'registry path', () {
      // Same JS configuration on a bound model: the neutral probe runs
      // `tokenizeLineWithLineLimit` with the cached line start state.
      final LanguageConfigurationRegistry configs =
          LanguageConfigurationRegistry()
            ..register('javascript', _jsConfiguration);
      final MonacoEditorController jsModel = _controller(
        text: r'const t2 = `something ${t1}',
        languageId: 'javascript',
        registry: configs,
      );
      _attachBoundModel(
        jsModel,
        LanguageTokenizationRegistry()
          ..register('javascript', const JavaScriptTokenizer()),
      );
      final int caret = jsModel.model.getValue().length;
      expect(jsModel.canAutoClosePair(_backtick, caret), isFalse);
      expect(jsModel.canAutoClosePair(_anyParen, caret), isTrue);

      // Multi-line HTML comment: the probe's start state is line 2's cached
      // end state from line 1, so the inserted character stays in the comment.
      final LanguageConfigurationRegistry htmlConfigs =
          LanguageConfigurationRegistry()..register('html', _htmlConfiguration);
      final MonacoEditorController html = _controller(
        text: '<!--\n still comment ',
        languageId: 'html',
        registry: htmlConfigs,
      );
      _attachBoundModel(
        html,
        LanguageTokenizationRegistry()..register('html', const HtmlTokenizer()),
      );
      final int line2 = _endOfLine(html, 2);
      expect(html.canAutoClosePair(_htmlCommentPair, line2), isFalse);
      expect(html.canAutoClosePair(_noCommentParen, line2), isFalse);
      expect(html.canAutoClosePair(_dQuote, line2), isTrue);
    });
  });

  group('registry fallback (headless controller)', () {
    test('tokenizes only lines through the caret and never the rest of the '
        'document', () {
      final _CountingTokenizer tokenizer = _CountingTokenizer();
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..register('countlang', tokenizer);
      final MonacoEditorController c = _countingController(
        '// c \nalpha \nbeta \ngamma \ndelta ',
        tokenizer,
        tokenRegistry: registry,
        bindModel: false,
      );

      // Caret line 2 (`alpha `): walk lines 1..2 with carried state, then the
      // probe re-tokenizes only the modified line 2.
      expect(c.canAutoClosePair(_noCommentParen, _endOfLine(c, 2)), isTrue);
      expect(tokenizer.calls, 3);
      expect(tokenizer.tokenizedLines, <String>['// c ', 'alpha ', 'alpha 0']);
      expect(
        tokenizer.tokenizedLines.any((String line) => line.contains('beta')),
        isFalse,
      );

      // Caret line 1 (already tokenized again by the stateless fallback walk):
      // comment blocks before the probe.
      expect(c.canAutoClosePair(_noCommentParen, _endOfLine(c, 1)), isFalse);
      expect(tokenizer.calls, 4);
      expect(tokenizer.tokenizedLines.last, '// c ');
    });

    test('the 2048 cheap length limit refuses the caret line without calling '
        'the tokenizer', () {
      final _CountingTokenizer tokenizer = _CountingTokenizer();
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..register('countlang', tokenizer);
      final MonacoEditorController c = _countingController(
        'a' * 2048,
        tokenizer,
        tokenRegistry: registry,
        bindModel: false,
      );
      expect(c.canAutoClosePair(_noCommentParen, _endOfLine(c, 1)), isFalse);
      expect(tokenizer.calls, 0);
    });

    test('per-language maxTokenizationLineLength applies in the fallback walk', () {
      final _CountingTokenizer tokenizer = _CountingTokenizer();
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..register('countlang', tokenizer);
      final MonacoEditorController c = _countingController(
        '// c \n// d ',
        tokenizer,
        tokenRegistry: registry,
        bindModel: false,
      );

      // Override 3: both lines are skipped to null-tokenization `Other` and
      // the tokenizer is never called (threshold check precedes tokenizeLine).
      registry.setMaxTokenizationLineLengthOverride('countlang', 3);
      expect(c.canAutoClosePair(_noCommentParen, _endOfLine(c, 2)), isTrue);
      expect(tokenizer.calls, 0);

      // Removing the override restores real comment tokens on the next walk.
      registry.setMaxTokenizationLineLengthOverride('countlang', null);
      expect(c.canAutoClosePair(_noCommentParen, _endOfLine(c, 2)), isFalse);
      expect(tokenizer.calls, 2);
    });

    test(
      'without a tokenizer notIn does not block (null tokenization Other)',
      () {
        // Headless, no registry.
        final LanguageConfigurationRegistry configs =
            LanguageConfigurationRegistry()
              ..register('plainlang', _countingConfiguration);
        final MonacoEditorController headless = _controller(
          text: '// comment ',
          languageId: 'plainlang',
          registry: configs,
        );
        final int caret = headless.model.getValue().length;
        expect(headless.canAutoClosePair(_noCommentParen, caret), isTrue);

        // Bound model whose tokenization has no support for the language: the
        // model path is null tokenization too (`getLineTokensWithoutTokenizing`
        // returns the whole-line Other token, no tokenizer calls).
        final _CountingTokenizer tokenizer = _CountingTokenizer();
        final LanguageTokenizationRegistry emptyRegistry =
            LanguageTokenizationRegistry();
        final MonacoEditorController noSupport = _countingController(
          '// comment ',
          tokenizer,
          tokenRegistry: emptyRegistry,
        );
        expect(
          noSupport.canAutoClosePair(_noCommentParen, _endOfLine(noSupport, 1)),
          isTrue,
        );
        expect(tokenizer.calls, 0);
      },
    );
  });

  // -------------------------------------------------------------------------
  // wave182: the auto-closing gate's read of an EMPTY caret line mirrors
  // upstream's model token store (`contiguousTokensStore.ts:39-56` +
  // `:55-85`): the store folds a zero-length line to `EMPTY_LINE_TOKENS`
  // (unless its first token carries a different language id) and reads it
  // back as one default `Other` token, so `shouldAutoClose` sees `Other`
  // and the pair closes even when the carried tokenizer state says the line
  // sits inside a block comment. A provider that emits a token for `''`
  // (TextMate shape) must therefore be folded away by the gate's read.
  // -------------------------------------------------------------------------
  group('empty caret line inside comment tokens (wave182)', () {
    test('a provider that tokenizes the empty line still auto-closes '
        '(headless registry path)', () {
      // Line 3 is the EMPTY caret line inside the block comment. The
      // registry walk (no model store) returns the provider's `comment`
      // token for `''`; upstream's store fold makes the gate read `Other`,
      // `isOK(Other)` holds and the pair closes.
      final LanguageConfigurationRegistry configs =
          LanguageConfigurationRegistry()
            ..register('emptyComment', _countingConfiguration);
      final MonacoEditorController c = _controller(
        text: '  {\n/*\n\n*/',
        languageId: 'emptyComment',
        registry: configs,
      );
      c.tokenizationRegistry = LanguageTokenizationRegistry()
        ..register('emptyComment', const _EmptyLineCommentTokenizer());
      expect(c.canAutoClosePair(_noCommentParen, _endOfLine(c, 3)), isTrue);
    });

    test('a provider that tokenizes the empty line still auto-closes '
        '(bound model path)', () {
      // Same document through the bound `ITextModel.tokenization`: the
      // store read folds the empty line to the default `Other` token
      // (`getLineTokensWithoutTokenizing`), so the gate allows.
      final LanguageTokenizationRegistry tokenRegistry =
          LanguageTokenizationRegistry()
            ..register('emptyComment', const _EmptyLineCommentTokenizer());
      final LanguageConfigurationRegistry configs =
          LanguageConfigurationRegistry()
            ..register('emptyComment', _countingConfiguration);
      final MonacoEditorController c = _controller(
        text: '  {\n/*\n\n*/',
        languageId: 'emptyComment',
        registry: configs,
      );
      _attachBoundModel(c, tokenRegistry);
      expect(c.canAutoClosePair(_noCommentParen, _endOfLine(c, 3)), isTrue);
    });

    test('a tokenizer with no token for the empty line still auto-closes '
        '(bound model path)', () {
      // `_CountingTokenizer` returns `[]` for `''`
      // (`TokenLineBuilder.build()`), which `standardTokenTypeAtOffset`
      // already reads as `Other` — the same value upstream's
      // `EMPTY_LINE_TOKENS` read produces, so the behaviour is unchanged by
      // the wave182 fold (both directions pinned).
      final MonacoEditorController c = _countingController(
        'alpha\n\n',
        _CountingTokenizer(),
      );
      expect(c.canAutoClosePair(_noCommentParen, _endOfLine(c, 2)), isTrue);
    });
  });

  // -------------------------------------------------------------------------
  // wave183: the auto-closing gate's bound read of a NON-empty
  // comment/string line when the provider is ENCODED-ONLY (wave182 §6.2).
  // An encoded-only provider fills only the model's ENCODED store
  // (`forceTokenization` -> `_ensureEncodedValidThrough`), while the gate's
  // bound read went through the typed store and saw the default whole-line
  // `Other` stream — so the gate allowed auto-close where upstream reads the
  // encoded store and rejects (`cursorTypeEditOperations.ts:301-310` ->
  // `model.tokenization.getLineTokens` -> `contiguousTokensStore.ts:36-52`).
  // The fix mirrors wave182's electric `_boundLineTokens`: encoded store
  // first, null -> typed read + fold. The headless registry walk and the
  // no-tokenizer paths are untouched (control tests below).
  // -------------------------------------------------------------------------
  group('encoded-only token store (wave183)', () {
    LanguageTokenizationRegistry encodedRegistry() =>
        LanguageTokenizationRegistry()
          ..register(
            'encGate',
            EncodedTokensProviderTokenizationSupport(
              languageId: 'encGate',
              provider: _EncodedCommentStringProvider(),
              tokenPostfix: 'eg',
            ),
          );

    MonacoEditorController encodedController() {
      final LanguageConfigurationRegistry configs =
          LanguageConfigurationRegistry()
            ..register('encGate', _encGateConfiguration);
      return _controller(
        text: '  {\n/*\n   \n*/',
        languageId: 'encGate',
        registry: configs,
      );
    }

    test('an encoded-only provider gates a non-empty comment line (bound '
        'model path)', () {
      // Line 3 is a whitespace-only line INSIDE the block comment: upstream
      // reads its encoded `comment` token, `pair.shouldAutoClose` rejects
      // and the pair does not close. Reading the typed store instead yields
      // the default whole-line `Other`, the neutral-character probe agrees
      // and the pair closes — the RED-before divergence.
      final MonacoEditorController c = encodedController();
      _attachBoundModel(c, encodedRegistry());
      expect(c.canAutoClosePair(_noCommentParen, _endOfLine(c, 3)), isFalse);
    });

    test('an encoded-only provider gates a non-empty string line (bound '
        'model path)', () {
      // The `string` direction: the caret sits directly after the opening
      // quote of a string line, so the token at `column - 2` is the encoded
      // `string` token and the string-notIn quote is rejected. (The typed
      // store's `nullTokenize` fallback reads `Other` and would close the
      // pair — the RED-before divergence.)
      final LanguageConfigurationRegistry configs =
          LanguageConfigurationRegistry()
            ..register('encGate', _encGateConfiguration);
      final MonacoEditorController c = _controller(
        text: '"',
        languageId: 'encGate',
        registry: configs,
      );
      _attachBoundModel(c, encodedRegistry());
      expect(c.canAutoClosePair(_dQuote, 1), isFalse);
    });

    test('an encoded-only provider keeps non-comment lines auto-closable '
        '(bound model path)', () {
      // The other direction: line 1 carries encoded `Other` metadata, the
      // decoded stream reads `Other` too, so the token gate passes and the
      // neutral-character probe (`0`, re-tokenized through the encoded
      // `tokenizeEncoded` since wave184) is `Other` as well — the encoded
      // read must not over-reject.
      final MonacoEditorController c = encodedController();
      _attachBoundModel(c, encodedRegistry());
      expect(c.canAutoClosePair(_noCommentParen, _endOfLine(c, 1)), isTrue);
    });

    test('an encoded-only provider headless walk is unchanged (nullTokenize '
        'Other)', () {
      // No bound model: the registry walk `safeTokenizeLine`s the caret line
      // with the encoded support, whose classic `tokenize` throws
      // `UnsupportedError` -> the `nullTokenize` fallback -> whole-line
      // `Other` -> the pair closes. The wave183 fix only touches the bound
      // model read, so this control must stay green before AND after.
      final LanguageConfigurationRegistry configs =
          LanguageConfigurationRegistry()
            ..register('encGate', _encGateConfiguration);
      final MonacoEditorController c = _controller(
        text: '  {\n/*\n   \n*/',
        languageId: 'encGate',
        registry: configs,
      );
      c.tokenizationRegistry = encodedRegistry();
      expect(c.canAutoClosePair(_noCommentParen, _endOfLine(c, 3)), isTrue);
    });
  });

  // -------------------------------------------------------------------------
  // wave184: the neutral-character probe + line START STATE of upstream
  // `getTokenTypeIfInsertingCharacter` (`textModelTokens.ts:77-103`) for an
  // ENCODED-ONLY provider (wave183 §6 residual 1). Upstream reads
  // `getStartState` from the state store (`:35-37` -> `:271-274`) and always
  // re-tokenizes through `safeTokenize` -> `tokenizeEncoded` (`:426-443`);
  // the port's bound probe read the typed store's end state (null beyond
  // line 1 for an encoded-only provider) and called the classic
  // `tokenizeLine` (throws `UnsupportedError` -> `nullTokenize` ->
  // whole-line `Other`), so it answered `Other` where upstream answers the
  // decoded encoded token. The fixture below is upstream's own
  // `setupAutoClosingLanguageTokenization` (`cursor.test.ts:1271-1393`).
  // -------------------------------------------------------------------------
  group('encoded-only neutral probe + start state (wave184)', () {
    LanguageTokenizationRegistry probeRegistry() =>
        LanguageTokenizationRegistry()
          ..register(
            'encProbe',
            EncodedTokensProviderTokenizationSupport(
              languageId: 'encProbe',
              provider: _UpstreamAutoClosingProvider(),
              tokenPostfix: 'ap',
            ),
          );

    MonacoEditorController probeController(String text) {
      final LanguageConfigurationRegistry configs =
          LanguageConfigurationRegistry()
            ..register('encProbe', _encProbeConfiguration);
      final MonacoEditorController c = _controller(
        text: text,
        languageId: 'encProbe',
        registry: configs,
      );
      _attachBoundModel(c, probeRegistry());
      return c;
    }

    test('issue #132912: a backtick does not auto-close at the end of an '
        'encoded template line (probe re-tokenizes encoded)', () {
      // Upstream `cursor.test.ts:4360-4375`: typing `` ` `` at (1, 28) of
      // `const t2 = \`something ${t1}` must NOT auto-close. The character
      // before the caret reads `Other` (inside `${…}`), but the probe inserts
      // the neutral `0` at the line end: re-tokenized from the line's start
      // state the `}` pops back into the template string, so the token at the
      // inserted character is `string` and `pair.isOK` rejects. The port's
      // classic probe fell into `nullTokenize`'s whole-line `Other` and let
      // the pair close — the RED-before divergence.
      final MonacoEditorController c = probeController(
        r'const t2 = `something ${t1}',
      );
      expect(c.canAutoClosePair(_backtick, _endOfLine(c, 1)), isFalse);
    });

    test('the probe tokenizes line 2 from the encoded STATE store (start '
        'state = line 1 end state)', () {
      // Line 1 ends inside the template string (`}` pops `${…}` back to
      // `StringState`), so upstream `getStartState(2)`
      // (`textModelTokens.ts:35-37` -> `:271-274`) hands the probe line 1's
      // stored END state — the port read the typed store instead (null for an
      // encoded-only provider: `forceTokenization` only fills the encoded
      // store) and answered `Other` without tokenizing. On line 2 (`${a}`)
      // the token at `column - 2` is `Other` (inside `${…}`), while the
      // neutral `0` inserted after the `}` re-enters the string: upstream
      // reads `string` and rejects the backtick; a null start state reads
      // `Other` and lets it close.
      final MonacoEditorController c = probeController(
        r'const t2 = `x${y}' '\n' r'${a}',
      );
      expect(c.canAutoClosePair(_backtick, _endOfLine(c, 2)), isFalse);
    });

    test('the encoded probe must not over-reject: a plain line 2 still '
        'auto-closes (control)', () {
      // Same document shape, but line 2 is plain text: tokenized from line
      // 1's `StringState` the whole line (and the probe's `0`) is `string`,
      // which the comment-notIn paren ALLOWS — so the encoded probe and the
      // old `Other` answer agree (green before AND after the fix). Pins that
      // the fix changes WHERE the probe reads, not the gate's verdicts.
      final MonacoEditorController c = probeController(
        r'const t2 = `x${y}' '\n' 'abc',
      );
      expect(c.canAutoClosePair(_noCommentParen, _endOfLine(c, 2)), isTrue);
    });
  });
}
