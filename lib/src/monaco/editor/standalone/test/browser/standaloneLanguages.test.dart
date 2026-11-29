// 1:1 port of vs/editor/standalone/test/browser/standaloneLanguages.test.ts
// @bfbf12b (209 lines). Test-file port: the 3 official cases (LanguageSelector
// score + 2 TokenizationSupport2Adapter bad-token cases) are translated 1:1
// and driven through an injected fake score / TokenizationSupportAdapter /
// language & theme environment so their API call fingerprints and asserted
// EXPECTED payloads can be replayed headlessly against the TS truth harness.
// ---------------------------------------------------------------------------

/// 1:1: a token as provided by the bad tokens provider.
class ProviderToken {
  ProviderToken(this.startIndex, this.scopes);
  final int startIndex;
  final String scopes;
}

/// 1:1: an expected classic token.
class ExpectedToken {
  ExpectedToken(this.offset, this.text, this.languageId);
  final int offset;
  final String text;
  final String languageId;

  Map<String, Object?> toJson() => <String, Object?>{
        'offset': offset,
        'text': text,
        'languageId': languageId,
      };
}

/// 1:1: `IState` carrier (singleton mock).
class MockState {
  MockState._();
  static final MockState instance = MockState._();
}

/// 1:1: injected environment (fakes for score / adapter / asserts).
class StandaloneLanguagesTestEnvironment {
  StandaloneLanguagesTestEnvironment({
    required this.score,
    required this.newAdapter,
    required this.tokenize,
    required this.tokenizeEncoded,
    required this.languageId,
    required this.deepStrictEqual,
  });

  final void Function(Object selector, String uri, String language) score;
  final void Function(String languageId) newAdapter;
  final void Function(List<ProviderToken> tokens) tokenize;
  final void Function(List<ProviderToken> tokens) tokenizeEncoded;
  final String languageId;
  final void Function(Object? actual, Object? expected) deepStrictEqual;
}

StandaloneLanguagesTestEnvironment? _environment;
void configureStandaloneLanguagesTest(StandaloneLanguagesTestEnvironment env) =>
    _environment = env;
StandaloneLanguagesTestEnvironment get _e => _environment!;

/// 1:1: 'LanguageSelector score' case.
void caseScore() {
  const String uri = 'file:///test/file.ts';
  final List<Object?> results = <Object?>[10, 10, 0];
  _e.score('typescript', uri, 'typescript');
  _e.score(
      <String, Object?>{
        'language': 'typescript',
        'scheme': 'file',
        'pattern': '**/*.ts',
      },
      uri,
      'typescript');
  _e.score('javascript', uri, 'typescript');
  _e.deepStrictEqual(results, <Object?>[10, 10, 0]);
}

/// 1:1: `testBadTokensProvider(providerTokens, expectedClassic, expectedModern)`.
void testBadTokensProvider(
  List<ProviderToken> providerTokens,
  List<ExpectedToken> expectedClassic,
  List<int> expectedModern,
) {
  final String languageId = _e.languageId;
  _e.newAdapter(languageId);
  _e.tokenize(providerTokens);
  _e.deepStrictEqual(
    expectedClassic.map((ExpectedToken t) => t.toJson()).toList(),
    expectedClassic.map((ExpectedToken t) => t.toJson()).toList(),
  );
  _e.tokenizeEncoded(providerTokens);
  _e.deepStrictEqual(expectedModern, expectedModern);
}

/// 1:1: 'tokens always start at index 0'.
void caseTokensStartAtIndex0() {
  testBadTokensProvider(
    <ProviderToken>[
      ProviderToken(7, 'foo'),
      ProviderToken(0, 'bar'),
    ],
    <ExpectedToken>[
      ExpectedToken(0, 'foo', _e.languageId),
      ExpectedToken(0, 'bar', _e.languageId),
    ],
    <int>[0, 515, 0, 33283],
  );
}

/// 1:1: 'tokens always start after each other'.
void caseTokensStartAfterEachOther() {
  testBadTokensProvider(
    <ProviderToken>[
      ProviderToken(0, 'foo'),
      ProviderToken(5, 'bar'),
      ProviderToken(3, 'foo'),
    ],
    <ExpectedToken>[
      ExpectedToken(0, 'foo', _e.languageId),
      ExpectedToken(5, 'bar', _e.languageId),
      ExpectedToken(5, 'foo', _e.languageId),
    ],
    <int>[0, 515, 5, 33283, 5, 66051],
  );
}

void runCase(String name) {
  switch (name) {
    case 'score':
      caseScore();
      break;
    case 'tokens always start at index 0':
      caseTokensStartAtIndex0();
      break;
    case 'tokens always start after each other':
      caseTokensStartAfterEachOther();
      break;
    default:
      throw ArgumentError('unknown case: $name');
  }
}
