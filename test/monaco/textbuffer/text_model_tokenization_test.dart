// Upstream-derived tests for model-level tokenization
// (`ITokenizationTextModelPart`, MON-CORE-03).
//
// Upstream `textModelTokens.ts` contract:
//   * `getLineTokens(lineNumber)` returns the tokens covering the line plus the
//     tokenizer state at its end (the next line's start state);
//   * state is carried from line to line (`tokenizeLine(line, state)`);
//   * a content edit invalidates the token store from the first changed line
//     onward and fires `onDidChangeTokens` with the affected ranges;
//   * `setTokens`/`setTokensProvider` are the test/host seams; a model without
//     a provider behaves like `nullTokenize` (no tokens);
//   * `setLanguage` changes `getLanguageId()` and restarts tokenization.
//
// Expectations are derived from the upstream tokenizer contract (the concrete
// token lists come from the same `TokensProvider` this port mirrors), not from
// the model implementation under test.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/null_tokenize.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_registry.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';
import 'package:semi_design_flutter/src/monaco/languages/builtin_tokenizers.dart';
import 'package:semi_design_flutter/src/monaco/languages/script_tokenizer.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart'
    show ValidAnnotatedEditOperation;
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

LanguageTokenizationRegistry _registry() {
  final LanguageTokenizationRegistry registry = LanguageTokenizationRegistry();
  registerBuiltinTokenizers(registry);
  return registry;
}

/// Tokenizes [text] directly through the support, like upstream's
/// `TokensProvider.tokenize` loop, to provide the expected per-line tokens.
/// Creates an attached model (models only forward content events after
/// [TextModel.attach], like the upstream emitter that exists from birth).
TextModel _model(String text, {String languageId = 'plaintext'}) {
  final TextModel model =
      TextModel.createFromString(text, languageId: languageId)..attach();
  return model;
}

List<ModelLineTokens> _tokenizeDirectly(TokenizationSupport support, String text) {
  final List<String> lines = text.split('\n');
  TokenizerState state = support.initialState;
  final List<ModelLineTokens> result = <ModelLineTokens>[];
  for (final String line in lines) {
    final TokenizationLineResult tokens = support.tokenizeLine(line, state);
    result.add(ModelLineTokens(tokens: tokens.tokens, endState: tokens.endState));
    state = tokens.endState;
  }
  return result;
}

void main() {
  final LanguageTokenizationRegistry registry = _registry();
  final TokenizationSupport javascript =
      registry.supportFor('javascript') as JavaScriptTokenizer;

  test('no provider behaves like nullTokenize', () {
    final TextModel model = _model('const x = 1;');
    addTearDown(model.dispose);
    expect(model.tokenization.tokenizationSupport, isNull);
    // Upstream `safeTokenize` (`textModelTokens.ts`): without a registered
    // tokenizer the model still yields tokens — `nullTokenizeEncoded` produces
    // one `Other` token per line, converted to the line's end offset. The
    // former port returned an empty token list + null state, which no upstream
    // consumer ever sees.
    final ModelLineTokens line = model.getLineTokens(1);
    expect(line.tokens, hasLength(1));
    expect(line.tokens.single.startIndex, 0);
    expect(line.tokens.single.endIndex, 'const x = 1;'.length);
    expect(line.tokens.single.type, 'text');
    expect(line.endState, isA<NullTokenizeState>());
  });

  test('nullTokenize matches upstream for an empty line and a multi-line doc', () {
    final TextModel model = _model('\n\nconst y = 2;');
    addTearDown(model.dispose);
    // `nullTokenize` also emits one (zero-length) token for an empty line.
    expect(model.getLineTokens(1).tokens, hasLength(1));
    expect(model.getLineTokens(1).tokens.single.startIndex, 0);
    expect(model.getLineTokens(1).tokens.single.endIndex, 0);
    expect(model.getLineTokens(3).tokens, hasLength(1));
    expect(model.getLineTokens(3).tokens.single.endIndex, 'const y = 2;'.length);
  });

  test('getLineTokens matches the upstream tokenizer for every line', () {
    const String text = 'const x = 1;\nfunction f() {\n  return x;\n}';
    final TextModel model = _model(text, languageId: 'javascript');
    addTearDown(model.dispose);
    model.setTokensProvider(javascript);
    expect(model.languageId, 'javascript');

    final List<ModelLineTokens> expected = _tokenizeDirectly(javascript, text);
    for (int line = 1; line <= expected.length; line++) {
      final ModelLineTokens actual = model.getLineTokens(line);
      expect(actual.tokens, expected[line - 1].tokens, reason: 'line $line');
      expect(
        actual.endState?.equals(expected[line - 1].endState!),
        isTrue,
        reason: 'end state of line $line',
      );
    }
  });

  test('state carries across lines (multi-line comment)', () {
    const String text = '/* start\n still comment */\nconst y = 2;';
    final TextModel model = _model(text, languageId: 'javascript');
    addTearDown(model.dispose);
    model.setTokensProvider(javascript);

    final List<ModelLineTokens> expected = _tokenizeDirectly(javascript, text);
    // Line 2 starts inside a block comment: its tokens are comment tokens,
    // matching the direct tokenizer's state carryover.
    expect(model.getLineTokens(2).tokens, expected[1].tokens);
    expect(
      model.getLineTokens(2).tokens.map((TokenizedToken t) => t.scope),
      contains('comment.js'),
    );
  });

  test('tokens cover the line left to right with valid indices', () {
    const String text = r'let value = `tpl ${x}`;';
    final TextModel model = _model(text, languageId: 'javascript');
    addTearDown(model.dispose);
    model.setTokensProvider(javascript);

    final List<TokenizedToken> tokens = model.getLineTokens(1).tokens;
    expect(tokens, isNotEmpty);
    int previousEnd = 0;
    for (final TokenizedToken token in tokens) {
      expect(token.startIndex, greaterThanOrEqualTo(previousEnd));
      expect(token.endIndex, greaterThan(token.startIndex));
      expect(token.endIndex, lessThanOrEqualTo(text.length));
      previousEnd = token.endIndex;
    }
  });

  test('a content edit invalidates the suffix and fires onDidChangeTokens', () {
    const String text = 'const a = 1;\nconst b = 2;\nconst c = 3;';
    final TextModel model = _model(text, languageId: 'javascript');
    addTearDown(model.dispose);
    model.setTokensProvider(javascript);

    final List<ModelTokensChangedEvent> events = <ModelTokensChangedEvent>[];
    model.addTokenChangeListener(events.add);

    // Warm the cache through line 3.
    model.getLineTokens(3);

    model.pushEditOperations(
      null,
      <ValidAnnotatedEditOperation>[
        ValidAnnotatedEditOperation(
          null,
          Range(2, 1, 2, 1),
          '/* x */ ',
          false,
          false,
          false,
        ),
      ],
      null,
    );

    expect(events, isNotEmpty);
    final ModelTokensChangedEvent last = events.last;
    expect(last.ranges.single.startLineNumber, 2);
    expect(last.ranges.single.endLineNumber, model.getLineCount());

    // Line 3 is retokenized after the edit and matches the new text.
    final String edited = model.getValue();
    final List<ModelLineTokens> expected = _tokenizeDirectly(javascript, edited);
    expect(model.getLineTokens(3).tokens, expected[2].tokens);
  });

  test('setTokensForTesting replaces one line like upstream setTokens', () {
    final TextModel model = _model('aaa\nbbb', languageId: 'javascript');
    addTearDown(model.dispose);
    model.setTokensProvider(javascript);

    final List<TokenizedToken> injected = <TokenizedToken>[
      const TokenizedToken(startIndex: 0, endIndex: 3, type: 'keyword'),
    ];
    model.setTokensForTesting(2, injected);
    expect(model.getLineTokens(2).tokens, injected);
  });

  test('setTokensProvider(null) disables tokenization again', () {
    final TextModel model = _model('const a = 1;', languageId: 'javascript');
    addTearDown(model.dispose);
    model.setTokensProvider(javascript);
    expect(model.getLineTokens(1).tokens, isNotEmpty);

    model.setTokensProvider(null);
    // Back to `nullTokenize`'s single whole-line `Other` token.
    expect(model.getLineTokens(1).tokens, hasLength(1));
    expect(model.getLineTokens(1).tokens.single.type, 'text');
  });

  test('setLanguage updates getLanguageId and invalidates tokens', () {
    final TextModel model = _model('const a = 1;', languageId: 'javascript');
    addTearDown(model.dispose);
    model.setTokensProvider(javascript);
    model.getLineTokens(1);

    final List<String> languages = <String>[];
    model.addLanguageListener(languages.add);
    final List<ModelTokensChangedEvent> events = <ModelTokensChangedEvent>[];
    model.addTokenChangeListener(events.add);

    model.setLanguage('typescript');
    expect(model.languageId, 'typescript');
    expect(languages, <String>['typescript']);
    expect(events, isNotEmpty);
  });

  test('line numbers are clamped into the model', () {
    final TextModel model = _model('a\nb');
    addTearDown(model.dispose);
    model.setTokensProvider(const PlaintextTokenizerView());
    expect(model.getLineTokens(0).tokens, model.getLineTokens(1).tokens);
    expect(model.getLineTokens(99).tokens, model.getLineTokens(2).tokens);
  });
}

/// A tiny provider used by the clamping test: it emits one token per line.
class PlaintextTokenizerView extends TokenizationSupport {
  const PlaintextTokenizerView();

  @override
  String get languageId => 'plaintext';

  @override
  String get tokenPostfix => '';

  @override
  TokenizerState get initialState => const _PlainState();

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) {
    return TokenizationLineResult(
      tokens: <TokenizedToken>[
        TokenizedToken(
          startIndex: 0,
          endIndex: line.length == 0 ? 0 : line.length,
          type: 'text',
        ),
      ],
      endState: state,
    );
  }
}

class _PlainState extends TokenizerState {
  const _PlainState();

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) => other is _PlainState;
}
