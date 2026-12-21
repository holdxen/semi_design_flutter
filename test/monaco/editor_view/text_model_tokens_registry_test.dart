// Upstream-derived tests for the tokenization-registry subscription of the
// model-level tokenization part.
//
// Reference (`src/vs/editor/common/model/tokens/tokenizerSyntaxTokenBackend.ts`
// at VS Code `bfbf12b35b9`, the file that now owns the registry listener that
// used to live in `textModelTokens.ts`):
//
//   this._register(TokenizationRegistry.onDidChange((e) => {
//     const languageId = this.getLanguageId();
//     if (e.changedLanguages.indexOf(languageId) === -1) return;
//     this.todo_resetTokenization();
//   }));
//   this.todo_resetTokenization();
//
// and `todo_resetTokenization(fireTokenChangeEvent = true)` flushes the token
// store and fires `onDidChangeTokens` with one range covering the whole model.
// `initializeTokenization` resolves the support from the registry
// (`TokenizationRegistry.get(languageId)`).
//
// The port mirrors that through `TextModelTokenization.bindTokenizationRegistry`
// (`model.tokenization`): the part adopts the registered support for the
// model's language and re-tokenizes when the registry announces a change for
// that language.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_registry.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';

/// Stamps every line with a single token of [tag], so a re-tokenization is
/// visible in `getLineTokens`.
class _TagTokenizer extends TokenizationSupport {
  const _TagTokenizer(this.tag);

  final String tag;

  @override
  String get languageId => 'mylang';

  @override
  String get tokenPostfix => 'my';

  @override
  TokenizerState get initialState => const _TagState();

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) {
    return TokenizationLineResult(
      tokens: <TokenizedToken>[
        TokenizedToken(startIndex: 0, endIndex: line.length, type: tag),
      ],
      endState: state,
    );
  }
}

class _TagState extends TokenizerState {
  const _TagState();

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) => other is _TagState;

  @override
  bool operator ==(Object other) => other is _TagState;

  @override
  int get hashCode => (_TagState).hashCode;
}

/// Whole-line tokenizer that counts `tokenizeLine` invocations, so a dropped
/// cache is observable independently of the token text (colour-map
/// retokenization keeps the same support and token types; only the cached
/// lines are flushed).
class _CountingTokenizer extends TokenizationSupport {
  _CountingTokenizer(this.tag, {this.languageId = 'mylang'});

  final String tag;

  @override
  final String languageId;

  int calls = 0;

  @override
  String get tokenPostfix => 'my';

  @override
  TokenizerState get initialState => const _TagState();

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) {
    calls++;
    return TokenizationLineResult(
      tokens: <TokenizedToken>[
        TokenizedToken(startIndex: 0, endIndex: line.length, type: tag),
      ],
      endState: state,
    );
  }
}

TextModel _model(String text, {String languageId = 'mylang'}) {
  final TextModel model = TextModel.createFromString(
    text,
    languageId: languageId,
  )..attach();
  return model;
}

void main() {
  test('binding adopts the registered support for the model language', () {
    final LanguageTokenizationRegistry registry =
        LanguageTokenizationRegistry()
          ..register('mylang', const _TagTokenizer('first'));
    final TextModel model = _model('ab\ncd');
    addTearDown(model.dispose);

    expect(model.tokenization.tokenizationSupport, isNull);
    model.tokenization.bindTokenizationRegistry(registry);
    expect(
      model.tokenization.tokenizationSupport,
      isA<_TagTokenizer>(),
    );
    expect(model.getLineTokens(2).tokens.single.type, 'first');
  });

  test('a replacement support invalidates cached lines and retokenizes', () {
    final LanguageTokenizationRegistry registry =
        LanguageTokenizationRegistry()
          ..register('mylang', const _TagTokenizer('first'));
    final TextModel model = _model('ab\ncd');
    addTearDown(model.dispose);

    final List<ModelTokensChangedEvent> events = <ModelTokensChangedEvent>[];
    model.tokenization.bindTokenizationRegistry(registry);
    // Warm the cache through the last line with the first support.
    expect(model.getLineTokens(2).tokens.single.type, 'first');
    model.addTokenChangeListener(events.add);

    // Upstream `register` → `onDidChange(changedLanguages: ['mylang'])` →
    // `todo_resetTokenization()`: flush the store and fire one full-range event.
    registry.register('mylang', const _TagTokenizer('second'));
    expect(events, hasLength(1));
    expect(events.single.ranges, hasLength(1));
    expect(events.single.ranges.single.startLineNumber, 1);
    expect(events.single.ranges.single.endLineNumber, 2);
    expect(events.single.versionId, model.getVersionId());

    // Every previously cached line is recomputed with the new support: the
    // support is not merely swapped under a stale cache.
    expect(
      model.tokenization.tokenizationSupport,
      isA<_TagTokenizer>(),
    );
    expect(
      (model.tokenization.tokenizationSupport! as _TagTokenizer).tag,
      'second',
    );
    expect(model.getLineTokens(1).tokens.single.type, 'second');
    expect(model.getLineTokens(2).tokens.single.type, 'second');
  });

  test('a change for another language leaves the cache and tokens untouched', () {
    final LanguageTokenizationRegistry registry =
        LanguageTokenizationRegistry()
          ..register('mylang', const _TagTokenizer('first'));
    final TextModel model = _model('ab\ncd');
    addTearDown(model.dispose);

    final List<ModelTokensChangedEvent> events = <ModelTokensChangedEvent>[];
    model.tokenization.bindTokenizationRegistry(registry);
    final List<TokenizedToken> originalTokens = model.getLineTokens(2).tokens;
    model.addTokenChangeListener(events.add);

    // `e.changedLanguages.indexOf(this.getLanguageId()) === -1` → early return:
    // nothing is flushed and no token-change event fires.
    registry.register('other', const _TagTokenizer('other'));
    expect(events, isEmpty);
    expect(model.getLineTokens(2).tokens, same(originalTokens));
  });

  test('removing the support falls back to null tokenization and fires', () {
    final LanguageTokenizationRegistry registry =
        LanguageTokenizationRegistry()
          ..register('mylang', const _TagTokenizer('first'));
    final TextModel model = _model('ab\ncd');
    addTearDown(model.dispose);

    final List<ModelTokensChangedEvent> events = <ModelTokensChangedEvent>[];
    model.tokenization.bindTokenizationRegistry(registry);
    expect(model.getLineTokens(1).tokens.single.type, 'first');
    model.addTokenChangeListener(events.add);

    // Upstream's registration disposable deletes the support and calls
    // `handleChange([languageId])`; the model re-tokenizes and falls back to
    // `safeTokenize`'s null tokenization.
    registry.unregister('mylang');
    expect(events, hasLength(1));
    expect(model.tokenization.tokenizationSupport, isNull);
    final ModelLineTokens line = model.getLineTokens(1);
    expect(line.tokens, hasLength(1));
    expect(line.tokens.single.startIndex, 0);
    expect(line.tokens.single.endIndex, 2);
    expect(line.tokens.single.type, 'text');
  });

  test('a language change re-resolves the support from the registry', () {
    final LanguageTokenizationRegistry registry =
        LanguageTokenizationRegistry()
          ..register('mylang', const _TagTokenizer('first'));
    final TextModel model = _model('ab');
    addTearDown(model.dispose);

    model.tokenization.bindTokenizationRegistry(registry);
    expect(model.getLineTokens(1).tokens.single.type, 'first');

    // Upstream recreates the backend on a language change
    // (`TextModel._tokenizationChanged`), resolving the new language's support
    // from the registry; `setLanguage` itself resets the store.
    final List<ModelTokensChangedEvent> events = <ModelTokensChangedEvent>[];
    model.addTokenChangeListener(events.add);
    model.setLanguage('plainlang');
    expect(events, isNotEmpty);
    expect(model.tokenization.tokenizationSupport, isNull);
    expect(model.getLineTokens(1).tokens.single.type, 'text');
  });

  test(
    'setColorMap (changedColorMap: true) flushes cached lines and retokenizes '
    'the whole model with a full-range event',
    () {
      final _CountingTokenizer tokenizer = _CountingTokenizer('first');
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..register('mylang', tokenizer);
      final TextModel model = _model('ab\ncd');
      addTearDown(model.dispose);

      final List<ModelTokensChangedEvent> events = <ModelTokensChangedEvent>[];
      model.tokenization.bindTokenizationRegistry(registry);
      // Warm both lines: the first request tokenizes lines 1..2.
      expect(model.getLineTokens(2).tokens.single.type, 'first');
      expect(tokenizer.calls, 2);
      final List<TokenizedToken> staleLine1Tokens =
          model.getLineTokens(1).tokens;
      expect(tokenizer.calls, 2);
      model.addTokenChangeListener(events.add);

      // Upstream `TokenizationRegistry.setColorMap` stores the map and fires
      // `{ changedLanguages: Array.from(supports.keys()), changedColorMap: true }`
      // (`tokenizationRegistry.ts:95-101`). The backend listener only checks
      // `e.changedLanguages.indexOf(languageId) === -1`
      // (`tokenizerSyntaxTokenBackend.ts:51-57`) — it does not inspect the
      // flag — and calls `todo_resetTokenization()` (`:75-90`): flush the
      // token store and fire one full-range `onDidChangeTokens`.
      registry.setColorMap(<String?>[null, '#112233', '#ffffff', '#ff0000']);

      expect(events, hasLength(1));
      expect(events.single.ranges, hasLength(1));
      expect(events.single.ranges.single.startLineNumber, 1);
      expect(events.single.ranges.single.endLineNumber, 2);
      expect(events.single.versionId, model.getVersionId());

      // The same support still tokenizes the model, but no cached line
      // survives the colour-map event: reading line 1 calls tokenizeLine
      // again and returns a fresh token list, not the stale cached one.
      expect(model.tokenization.tokenizationSupport, same(tokenizer));
      expect(tokenizer.calls, 2);
      final ModelLineTokens line1 = model.getLineTokens(1);
      expect(tokenizer.calls, 3);
      expect(identical(line1.tokens, staleLine1Tokens), isFalse);
      expect(line1.tokens.single.type, 'first');
      // Line 2 was flushed as well, so it re-tokenizes too.
      expect(model.getLineTokens(2).tokens.single.type, 'first');
      expect(tokenizer.calls, 4);
    },
  );

  test(
    'setColorMap resets every model whose language has a registered support '
    '(upstream lists all registered languages)',
    () {
      final _CountingTokenizer first = _CountingTokenizer('first');
      final _CountingTokenizer second =
          _CountingTokenizer('second', languageId: 'other');
      final LanguageTokenizationRegistry registry = LanguageTokenizationRegistry()
        ..register('mylang', first)
        ..register('other', second);
      final TextModel modelA = _model('ab\ncd');
      final TextModel modelB = _model('ef\ngh', languageId: 'other');
      addTearDown(modelA.dispose);
      addTearDown(modelB.dispose);

      final List<ModelTokensChangedEvent> eventsA =
          <ModelTokensChangedEvent>[];
      final List<ModelTokensChangedEvent> eventsB =
          <ModelTokensChangedEvent>[];
      modelA.tokenization.bindTokenizationRegistry(registry);
      modelB.tokenization.bindTokenizationRegistry(registry);
      expect(modelA.getLineTokens(2).tokens.single.type, 'first');
      expect(modelB.getLineTokens(2).tokens.single.type, 'second');
      expect(first.calls, 2);
      expect(second.calls, 2);
      modelA.addTokenChangeListener(eventsA.add);
      modelB.addTokenChangeListener(eventsB.add);

      registry.setColorMap(<String?>[null, '#112233', '#ffffff']);

      // `changedLanguages` names both registered languages, so both bound
      // token stores call todo_resetTokenization().
      expect(eventsA, hasLength(1));
      expect(eventsA.single.ranges.single.startLineNumber, 1);
      expect(eventsA.single.ranges.single.endLineNumber, 2);
      expect(eventsB, hasLength(1));
      expect(eventsB.single.ranges.single.startLineNumber, 1);
      expect(eventsB.single.ranges.single.endLineNumber, 2);
      expect(modelA.getLineTokens(2).tokens.single.type, 'first');
      expect(modelB.getLineTokens(2).tokens.single.type, 'second');
      expect(first.calls, 4);
      expect(second.calls, 4);
    },
  );

  test(
    'setColorMap does not reset a model whose language is not registered: '
    'upstream lists only registered supports and the listener checks '
    'changedLanguages',
    () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register('mylang', const _TagTokenizer('first'));
      final TextModel model = _model('ab\ncd', languageId: 'plainlang');
      addTearDown(model.dispose);

      final List<ModelTokensChangedEvent> events = <ModelTokensChangedEvent>[];
      model.tokenization.bindTokenizationRegistry(registry);
      model.addTokenChangeListener(events.add);
      expect(model.getLineTokens(2).tokens.single.type, 'text');

      // `setColorMap` fires changedColorMap: true, but changedLanguages is
      // just ['mylang']; `plainlang` is absent, so the backend's early return
      // leaves the store untouched and fires no onDidChangeTokens.
      registry.setColorMap(<String?>[null, '#112233', '#ffffff']);
      expect(events, isEmpty);
      expect(model.tokenization.tokenizationSupport, isNull);
      expect(model.getLineTokens(1).tokens.single.type, 'text');
    },
  );

  test(
    'setColorMap with the same map again still flushes and retokenizes '
    '(upstream has no equality guard)',
    () {
      final _CountingTokenizer tokenizer = _CountingTokenizer('first');
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..register('mylang', tokenizer);
      final TextModel model = _model('ab\ncd');
      addTearDown(model.dispose);

      final List<ModelTokensChangedEvent> events = <ModelTokensChangedEvent>[];
      model.tokenization.bindTokenizationRegistry(registry);
      expect(model.getLineTokens(2).tokens.single.type, 'first');
      expect(tokenizer.calls, 2);
      model.addTokenChangeListener(events.add);

      const List<String?> colorMap = <String?>[
        null,
        '#112233',
        '#ffffff',
      ];
      registry.setColorMap(colorMap);
      expect(events, hasLength(1));
      expect(events.single.ranges.single.endLineNumber, 2);
      expect(model.getLineTokens(2).tokens.single.type, 'first');
      expect(tokenizer.calls, 4);

      // A second `setColorMap` with an equal map still fires and resets.
      registry.setColorMap(List<String?>.of(colorMap));
      expect(events, hasLength(2));
      expect(events.last.ranges.single.endLineNumber, 2);
      expect(model.getLineTokens(2).tokens.single.type, 'first');
      expect(tokenizer.calls, 6);
    },
  );

  test(
    'unbinding or disposing the tokenization part stops colour-map resets '
    '(registry listener is removed)',
    () {
      final _CountingTokenizer tokenizer = _CountingTokenizer('first');
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..register('mylang', tokenizer);
      final TextModel model = _model('ab\ncd');
      addTearDown(model.dispose);

      final List<ModelTokensChangedEvent> events = <ModelTokensChangedEvent>[];
      model.tokenization.bindTokenizationRegistry(registry);
      expect(model.getLineTokens(2).tokens.single.type, 'first');
      expect(tokenizer.calls, 2);
      model.addTokenChangeListener(events.add);

      model.tokenization.unbindTokenizationRegistry();
      expect(registry.hasChangeListeners, isFalse);
      registry.setColorMap(<String?>[null, '#112233', '#ffffff']);
      expect(events, isEmpty);
      // No reset happened: the cached lines are still served without a new
      // tokenizer call.
      expect(model.getLineTokens(2).tokens.single.type, 'first');
      expect(tokenizer.calls, 2);

      // Disposal also detaches: a disposed model neither receives the event
      // nor keeps a registry subscription behind.
      final _CountingTokenizer disposedTokenizer =
          _CountingTokenizer('disposed');
      final LanguageTokenizationRegistry secondRegistry =
          LanguageTokenizationRegistry()
            ..register('mylang', disposedTokenizer);
      final TextModel disposedModel = _model('ab');
      disposedModel.tokenization.bindTokenizationRegistry(secondRegistry);
      expect(disposedModel.getLineTokens(1).tokens.single.type, 'disposed');
      disposedModel.dispose();
      expect(secondRegistry.hasChangeListeners, isFalse);
      expect(
        () => secondRegistry
            .setColorMap(<String?>[null, '#112233', '#ffffff']),
        returnsNormally,
      );
    },
  );
}
