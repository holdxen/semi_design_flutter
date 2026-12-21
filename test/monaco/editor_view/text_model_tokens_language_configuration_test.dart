// Upstream-derived tests for the model-level language-configuration change
// event on the tokenization part.
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/model/textModel.ts:408-411`:
//       this._register(this._languageConfigurationService.onDidChange(e => {
//         this._bracketPairs.handleLanguageConfigurationServiceChange(e);
//         this._tokenizationTextModelPart.handleLanguageConfigurationServiceChange(e);
//       }));
//   * `src/vs/editor/common/model/tokens/tokenizationTextModelPart.ts:37-38,
//     111-112`: `onDidChangeLanguageConfiguration: Event<...>`; `:127-131`:
//       public handleLanguageConfigurationServiceChange(e): void {
//         if (e.affects(this._languageId)) {
//           this._onDidChangeLanguageConfiguration.fire({});
//         }
//       }
//   * The event payload `IModelLanguageConfigurationChangedEvent`
//     (`common/textModelEvents.ts:36`) is empty; the port's listener is
//     `void Function()`.
//   * Language-configuration changes do not reset the token store: tokens are
//     produced by the `TokenizationRegistry` support
//     (`tokenizerSyntaxTokenBackend.ts`), which only reacts to
//     `TokenizationRegistry.onDidChange`. The port's
//     `LanguageConfigurationRegistry` event only emits the configuration
//     change.
//
// The port models the `TextModel` subscription with
// `TextModelTokenization.bindLanguageConfigurationRegistry`; the callback runs
// against the model's current language at event time, like `e.affects`.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_registry.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';

const LanguageConfiguration _configA = LanguageConfiguration(
  wordPattern: r'[a-z]+',
);

const LanguageConfiguration _configB = LanguageConfiguration(
  wordPattern: r'[A-Z]+',
);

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
  test('a configuration change for the model language fires the listener', () {
    final LanguageConfigurationRegistry configurations =
        LanguageConfigurationRegistry();
    final TextModel model = _model('ab\ncd');
    addTearDown(model.dispose);

    int configEvents = 0;
    model.tokenization.addLanguageConfigurationChangeListener(
      () => configEvents++,
    );
    model.tokenization.bindLanguageConfigurationRegistry(configurations);

    // Binding itself is not a change (upstream's listener only runs on
    // `LanguageConfigurationService.onDidChange`).
    expect(configEvents, 0);

    configurations.register('mylang', _configA);
    expect(configEvents, 1);

    // `e.affects(this._languageId)`: another language's configuration change
    // must not fire this model's event.
    configurations.register('other', _configA);
    expect(configEvents, 1);

    configurations.register('mylang', _configB);
    expect(configEvents, 2);
  });

  test('a configuration change does not invalidate cached tokens', () {
    final LanguageConfigurationRegistry configurations =
        LanguageConfigurationRegistry();
    final LanguageTokenizationRegistry tokenizers =
        LanguageTokenizationRegistry()..register('mylang', const _TagTokenizer());
    final TextModel model = _model('ab\ncd');
    addTearDown(model.dispose);

    model.tokenization.bindTokenizationRegistry(tokenizers);
    final ModelLineTokens before = model.getLineTokens(2);
    expect(before.tokens.single.type, 'tag');

    final List<ModelTokensChangedEvent> tokenEvents = <ModelTokensChangedEvent>[];
    model.addTokenChangeListener(tokenEvents.add);
    int configEvents = 0;
    model.tokenization.addLanguageConfigurationChangeListener(
      () => configEvents++,
    );
    model.tokenization.bindLanguageConfigurationRegistry(configurations);

    // Upstream `handleLanguageConfigurationServiceChange` only fires
    // `onDidChangeLanguageConfiguration`; the token store belongs to the
    // tokenizer registry and is left valid.
    configurations.register('mylang', _configA);
    expect(configEvents, 1);
    expect(tokenEvents, isEmpty);
    expect(identical(model.getLineTokens(2), before), isTrue);

    // A real tokenizer-registry change still resets the store as before.
    tokenizers.register('mylang', const _TagTokenizer());
    expect(tokenEvents, hasLength(1));
  });

  test('the current language is checked at event time after setLanguage', () {
    final LanguageConfigurationRegistry configurations =
        LanguageConfigurationRegistry();
    final TextModel model = _model('ab');
    addTearDown(model.dispose);

    int configEvents = 0;
    model.tokenization.addLanguageConfigurationChangeListener(
      () => configEvents++,
    );
    model.tokenization.bindLanguageConfigurationRegistry(configurations);

    configurations.register('other', _configA);
    expect(configEvents, 0);

    model.setLanguage('other');
    configurations.register('other', _configB);
    expect(configEvents, 1);

    // The old language no longer affects the model.
    configurations.register('mylang', _configA);
    expect(configEvents, 1);
  });

  test('binding is idempotent and rebinding detaches the old registry', () {
    final LanguageConfigurationRegistry first =
        LanguageConfigurationRegistry();
    final LanguageConfigurationRegistry second =
        LanguageConfigurationRegistry();
    final TextModel model = _model('ab');
    addTearDown(model.dispose);

    int configEvents = 0;
    model.tokenization.addLanguageConfigurationChangeListener(
      () => configEvents++,
    );
    model.tokenization.bindLanguageConfigurationRegistry(first);
    model.tokenization.bindLanguageConfigurationRegistry(first);
    first.register('mylang', _configA);
    expect(configEvents, 1);

    model.tokenization.bindLanguageConfigurationRegistry(second);
    expect(configEvents, 1, reason: 'binding does not fire');

    // The first registry was unsubscribed.
    first.register('mylang', _configB);
    expect(configEvents, 1);

    second.register('mylang', _configA);
    expect(configEvents, 2);
  });

  test('unbinding and listener removal stop notifications', () {
    final LanguageConfigurationRegistry configurations =
        LanguageConfigurationRegistry();
    final TextModel model = _model('ab');
    addTearDown(model.dispose);

    int configEvents = 0;
    void listener() => configEvents++;
    model.tokenization.addLanguageConfigurationChangeListener(listener);
    model.tokenization.bindLanguageConfigurationRegistry(configurations);

    configurations.register('mylang', _configA);
    expect(configEvents, 1);

    model.tokenization.unbindLanguageConfigurationRegistry();
    configurations.register('mylang', _configB);
    expect(configEvents, 1);

    model.tokenization.bindLanguageConfigurationRegistry(configurations);
    model.tokenization.removeLanguageConfigurationChangeListener(listener);
    configurations.register('mylang', _configA);
    expect(configEvents, 1);
  });

  test('disposing the model detaches it from the registry', () {
    final LanguageConfigurationRegistry configurations =
        LanguageConfigurationRegistry();
    final TextModel model = _model('ab');

    int configEvents = 0;
    model.tokenization.addLanguageConfigurationChangeListener(
      () => configEvents++,
    );
    model.tokenization.bindLanguageConfigurationRegistry(configurations);

    configurations.register('mylang', _configA);
    expect(configEvents, 1);

    model.dispose();
    configurations.register('mylang', _configB);
    expect(configEvents, 1);
  });

  test('a listener removed during notification is handled safely', () {
    final LanguageConfigurationRegistry configurations =
        LanguageConfigurationRegistry();
    final TextModel model = _model('ab');
    addTearDown(model.dispose);

    int firstCalls = 0;
    int secondCalls = 0;
    void Function()? secondListener;
    void firstListener() {
      firstCalls++;
      if (secondListener != null) {
        model.tokenization
            .removeLanguageConfigurationChangeListener(secondListener);
      }
    }

    secondListener = () => secondCalls++;
    model.tokenization.addLanguageConfigurationChangeListener(firstListener);
    model.tokenization.addLanguageConfigurationChangeListener(secondListener);
    model.tokenization.bindLanguageConfigurationRegistry(configurations);

    // Snapshot iteration: the listener registered at notification time still
    // sees this event once, then no later events.
    configurations.register('mylang', _configA);
    expect(firstCalls, 1);
    expect(secondCalls, 1);

    configurations.register('mylang', _configB);
    expect(firstCalls, 2);
    expect(secondCalls, 1);
  });
}
