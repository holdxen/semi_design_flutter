// Upstream-derived tests for binding the tokenization part's language
// configuration notification to `LanguageConfigurationService` (wave127).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/model/textModel.ts:408-411`:
//       this._register(this._languageConfigurationService.onDidChange(e => {
//         this._bracketPairs.handleLanguageConfigurationServiceChange(e);
//         this._tokenizationTextModelPart.handleLanguageConfigurationServiceChange(e);
//       }));
//   * `src/vs/editor/common/model/tokens/tokenizationTextModelPart.ts:127-131`:
//       public handleLanguageConfigurationServiceChange(e): void {
//         if (e.affects(this._languageId)) {
//           this._onDidChangeLanguageConfiguration.fire({});
//         }
//       }
//   * `src/vs/editor/common/languages/languageConfigurationRegistry.ts:49-55`:
//       affects(languageId) { return !this.languageId ? true : this.languageId === languageId; }
//
// `bindLanguageConfigurationRegistry` (wave121) subscribes to the raw registry
// event, which cannot represent a service-level global change (null/empty
// language id, e.g. an `editor.language.brackets` override). The
// `TextModel`-level subscription is to the service stream, so
// `bindLanguageConfigurationService` is the upstream-faithful binding and
// `MonacoEditorController.attachViewModel` uses it.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_registry.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';

const LanguageConfiguration _configA = LanguageConfiguration(
  brackets: <CharacterPair>[CharacterPair('(', ')')],
);

const LanguageConfiguration _configB = LanguageConfiguration(
  brackets: <CharacterPair>[CharacterPair('{', '}')],
);

const List<CharacterPair> _angleBrackets = <CharacterPair>[
  CharacterPair('<', '>'),
];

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

class _TagTokenizer extends TokenizationSupport {
  const _TagTokenizer();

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
        TokenizedToken(startIndex: 0, endIndex: line.length, type: 'tag'),
      ],
      endState: state,
    );
  }
}

TextModel _model(String text, {String languageId = 'mylang'}) {
  return TextModel.createFromString(text, languageId: languageId)..attach();
}

void main() {
  test(
    'a registry change for the model language relays through the service',
    () {
      final LanguageConfigurationRegistry configurations =
          LanguageConfigurationRegistry();
      final LanguageConfigurationService service = LanguageConfigurationService(
        registry: configurations,
      );
      addTearDown(service.dispose);
      final TextModel model = _model('ab\ncd');
      addTearDown(model.dispose);

      int configEvents = 0;
      model.tokenization.addLanguageConfigurationChangeListener(
        () => configEvents++,
      );
      model.tokenization.bindLanguageConfigurationService(service);

      // Binding itself is not a change.
      expect(configEvents, 0);

      configurations.register('mylang', _configA);
      expect(configEvents, 1);

      // `e.affects(this._languageId)`: another language's change is filtered.
      configurations.register('other', _configA);
      expect(configEvents, 1);

      configurations.register('mylang', _configB);
      expect(configEvents, 2);
    },
  );

  test('a service-level global change (null language id) affects every model '
      'and does not invalidate tokens', () {
    final LanguageConfigurationRegistry configurations =
        LanguageConfigurationRegistry()
          ..register('mylang', _configA)
          ..register('other', _configB);
    final LanguageConfigurationService service = LanguageConfigurationService(
      registry: configurations,
    );
    addTearDown(service.dispose);
    final TextModel model = _model('ab\ncd');
    addTearDown(model.dispose);
    final LanguageTokenizationRegistry tokenizers =
        LanguageTokenizationRegistry()
          ..register('mylang', const _TagTokenizer());
    model.tokenization.bindTokenizationRegistry(tokenizers);
    final ModelLineTokens before = model.getLineTokens(2);
    expect(before.tokens.single.type, 'tag');

    int configEvents = 0;
    model.tokenization.addLanguageConfigurationChangeListener(
      () => configEvents++,
    );
    final List<ModelTokensChangedEvent> tokenEvents =
        <ModelTokensChangedEvent>[];
    model.addTokenChangeListener(tokenEvents.add);
    model.tokenization.bindLanguageConfigurationService(service);

    // `editor.language.brackets` global override: the service clears its cache
    // and fires `LanguageConfigurationServiceChangeEvent(null)` which
    // `affects()` every language (`languageConfigurationRegistry.ts:80-92`).
    service.setGlobalBracketsOverride(_angleBrackets);
    expect(configEvents, 1);
    // Language-configuration changes never reset the token store upstream:
    // tokens come from the TokenizationRegistry support.
    expect(tokenEvents, isEmpty);
    expect(identical(model.getLineTokens(2), before), isTrue);
    expect(
      service
          .getLanguageConfiguration('mylang')
          .underlyingConfig
          .brackets
          .single
          .open,
      '<',
    );

    // The model's language still matches for a language-scoped change.
    service.setBracketsOverride('mylang', _angleBrackets);
    expect(configEvents, 2);

    // A scoped change to another language is filtered by `affects`.
    service.setBracketsOverride('other', <CharacterPair>[
      CharacterPair('[', ']'),
    ]);
    expect(configEvents, 2);
  });

  test('the current language is checked at event time for service events', () {
    final LanguageConfigurationRegistry configurations =
        LanguageConfigurationRegistry()
          ..register('mylang', _configA)
          ..register('other', _configB);
    final LanguageConfigurationService service = LanguageConfigurationService(
      registry: configurations,
    );
    addTearDown(service.dispose);
    final TextModel model = _model('ab');
    addTearDown(model.dispose);

    int configEvents = 0;
    model.tokenization.addLanguageConfigurationChangeListener(
      () => configEvents++,
    );
    model.tokenization.bindLanguageConfigurationService(service);

    // The model starts on 'mylang'.
    configurations.register('other', _configA);
    expect(configEvents, 0);
    configurations.register('mylang', _configB);
    expect(configEvents, 1);

    model.setLanguage('other');
    // The old language no longer affects the model.
    configurations.register('mylang', _configA);
    expect(configEvents, 1);
    // A global event reaches the new language too (`affects` is consulted with
    // the current language at event time).
    service.setGlobalBracketsOverride(_angleBrackets);
    expect(configEvents, 2);
    // A language-scoped event for the current language reaches it.
    service.setBracketsOverride('other', _angleBrackets);
    expect(configEvents, 3);
    service.setBracketsOverride('mylang', _angleBrackets);
    expect(configEvents, 3);
  });

  test('binding a service replaces a registry binding and unbinding stops '
      'notifications', () {
    final LanguageConfigurationRegistry configurations =
        LanguageConfigurationRegistry()..register('mylang', _configA);
    final LanguageConfigurationService service = LanguageConfigurationService(
      registry: configurations,
    );
    addTearDown(service.dispose);
    final TextModel model = _model('ab');
    addTearDown(model.dispose);

    int configEvents = 0;
    model.tokenization.addLanguageConfigurationChangeListener(
      () => configEvents++,
    );
    model.tokenization.bindLanguageConfigurationRegistry(configurations);
    configurations.register('mylang', _configB);
    expect(configEvents, 1);

    // Switching to the service binding detaches the direct registry
    // subscription: the change now arrives once, through the service.
    model.tokenization.bindLanguageConfigurationService(service);
    expect(configEvents, 1, reason: 'binding does not fire');
    configurations.register('mylang', _configA);
    expect(configEvents, 2);

    // Binding the same service again is a no-op.
    model.tokenization.bindLanguageConfigurationService(service);
    configurations.register('mylang', _configB);
    expect(configEvents, 3);

    model.tokenization.unbindLanguageConfigurationRegistry();
    configurations.register('mylang', _configA);
    expect(configEvents, 3);
    service.setGlobalBracketsOverride(_angleBrackets);
    expect(configEvents, 3);

    // Rebinding after unbind works (and binding does not fire).
    model.tokenization.bindLanguageConfigurationService(service);
    expect(configEvents, 3);
    configurations.register('mylang', _configB);
    expect(configEvents, 4);
  });

  test('disposing the model detaches its service binding', () {
    final LanguageConfigurationRegistry configurations =
        LanguageConfigurationRegistry()..register('mylang', _configA);
    final LanguageConfigurationService service = LanguageConfigurationService(
      registry: configurations,
    );
    addTearDown(service.dispose);
    final TextModel model = _model('ab');

    int configEvents = 0;
    model.tokenization.addLanguageConfigurationChangeListener(
      () => configEvents++,
    );
    model.tokenization.bindLanguageConfigurationService(service);
    service.setGlobalBracketsOverride(_angleBrackets);
    expect(configEvents, 1);

    model.dispose();
    configurations.register('mylang', _configB);
    service.setGlobalBracketsOverride(null);
    expect(configEvents, 1);
  });
}
