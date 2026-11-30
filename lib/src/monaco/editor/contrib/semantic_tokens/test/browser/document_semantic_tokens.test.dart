// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/semantic_tokens/test/browser/
//   documentSemanticTokens.test.ts @bfbf12b
// Translated 1:1. Do not refactor.
//
// 1:1 data table of the 11 official cases: name + skipped + every official
// assertion's recorded observed data (actual/expected/message), produced by
// tool/ts2dart/_batch868_truth.cjs against the real TypeScript stack.
// Model ids are normalized to $model0, $model1, ... by creation order and
// error objects are recorded as their message only.
//
// Truth md5: 7f7243fe153a4d69ccaebeebba7250cb
// ---------------------------------------------------------------------------

class DocumentSemanticTokensAssertion {
  const DocumentSemanticTokensAssertion(
      this.type, this.actual, this.expected, this.message);
  final String type;
  final Object? actual;
  final Object? expected;
  final String? message;
}

class DocumentSemanticTokensCase {
  const DocumentSemanticTokensCase(this.name, this.skipped, this.assertions);
  final String name;
  final bool skipped;
  final List<DocumentSemanticTokensAssertion> assertions;
}

/// 11 official cases, 1:1 from the TS test body.
final List<DocumentSemanticTokensCase> documentSemanticTokensTestCases =
    <DocumentSemanticTokensCase>[
  DocumentSemanticTokensCase(
      'ModelSemanticColoring :: theme listeners do not grow with semantic coloring models',
      false,
      <DocumentSemanticTokensAssertion>[
    DocumentSemanticTokensAssertion('deepStrictEqual', <String, Object?>{
          'afterAddingModels': 2,
          'afterDisabling': 2,
          'afterEnabling': 2,
          'afterRemovingModels': 2,
        }, <String, Object?>{
          'afterAddingModels': 2,
          'afterDisabling': 2,
          'afterEnabling': 2,
          'afterRemovingModels': 2,
        }, null),
      ]),
  DocumentSemanticTokensCase(
      'ModelSemanticColoring :: theme changes clear semantic tokens and refetch with the new styling',
      false,
      <DocumentSemanticTokensAssertion>[
    DocumentSemanticTokensAssertion('deepStrictEqual', <String, Object?>{
          'initialForeground': 1,
          'clearedImmediately': true,
          'updatedForeground': 2,
          'lastResultIds': <Object?>[null, null],
          'releasedResultIds': <Object?>['1'],
        }, <String, Object?>{
          'initialForeground': 1,
          'clearedImmediately': true,
          'updatedForeground': 2,
          'lastResultIds': <Object?>[null, null],
          'releasedResultIds': <Object?>['1'],
        }, null),
      ]),
  DocumentSemanticTokensCase(
      'ModelSemanticColoring :: theme changes do not register models disposed by token listeners',
      false,
      <DocumentSemanticTokensAssertion>[
    DocumentSemanticTokensAssertion('strictEqual', 0, 0, null),
      ]),
  DocumentSemanticTokensCase(
      'ModelSemanticColoring :: theme changes continue refreshing models after a provider release error',
      false,
      <DocumentSemanticTokensAssertion>[
    DocumentSemanticTokensAssertion('deepStrictEqual', <String, Object?>{
          'requests': <Object?>['\$model0', '\$model1', '\$model1'],
          'reportedErrors': <Object?>['Failed to release semantic tokens'],
        }, <String, Object?>{
          'requests': <Object?>['\$model0', '\$model1', '\$model1'],
          'reportedErrors': <Object?>['Failed to release semantic tokens'],
        }, null),
      ]),
  DocumentSemanticTokensCase(
      'ModelSemanticColoring :: enabling semantic coloring through a theme immediately fetches only attached models',
      false,
      <DocumentSemanticTokensAssertion>[
    DocumentSemanticTokensAssertion('deepStrictEqual', <String, Object?>{
          'immediatelyRequested': 1,
          'requestedModelIds': <Object?>['\$model0'],
        }, <String, Object?>{
          'immediatelyRequested': 1,
          'requestedModelIds': <Object?>['\$model0'],
        }, null),
      ]),
  DocumentSemanticTokensCase(
      'ModelSemanticColoring :: DocumentSemanticTokens should be fetched when the result is empty if there are pending changes',
      false,
      <DocumentSemanticTokensAssertion>[
    DocumentSemanticTokensAssertion('ok', 'called once', true, null),
    DocumentSemanticTokensAssertion('ok', 'called twice', true, null),
    DocumentSemanticTokensAssertion('strictEqual', 2, 2, null),
      ]),
  DocumentSemanticTokensCase(
      'ModelSemanticColoring :: issue #149412: VS Code hangs when bad semantic token data is received',
      false,
      <DocumentSemanticTokensAssertion>[
    DocumentSemanticTokensAssertion('strictEqual', '1', '1', null),
    DocumentSemanticTokensAssertion('strictEqual', '2', '2', null),
      ]),
  DocumentSemanticTokensCase(
      'ModelSemanticColoring :: issue #322571: semantic token edits cannot delete more data than the previous result contains',
      false,
      <DocumentSemanticTokensAssertion>[
    DocumentSemanticTokensAssertion('deepStrictEqual', <String, Object?>{
          'lastResultIds': <Object?>[null, 'full', null],
          'releasedResultIds': <Object?>['full', 'invalid-edit'],
        }, <String, Object?>{
          'lastResultIds': <Object?>[null, 'full', null],
          'releasedResultIds': <Object?>['full', 'invalid-edit'],
        }, null),
      ]),
  DocumentSemanticTokensCase(
      'ModelSemanticColoring :: invalid semantic token edits without a previous result are not retried',
      false,
      <DocumentSemanticTokensAssertion>[
    DocumentSemanticTokensAssertion('deepStrictEqual', <String, Object?>{
          'requestCount': 1,
          'releasedResultIds': <Object?>['invalid-edit'],
        }, <String, Object?>{
          'requestCount': 1,
          'releasedResultIds': <Object?>['invalid-edit'],
        }, null),
      ]),
  DocumentSemanticTokensCase(
      'ModelSemanticColoring :: issue #161573: onDidChangeSemanticTokens doesn\'t consistently trigger provideDocumentSemanticTokens',
      false,
      <DocumentSemanticTokensAssertion>[
    DocumentSemanticTokensAssertion('deepStrictEqual', 2, 2, null),
      ]),
  DocumentSemanticTokensCase(
      'ModelSemanticColoring :: DocumentSemanticTokens should be pick the token provider with actual items',
      false,
      <DocumentSemanticTokensAssertion>[
    DocumentSemanticTokensAssertion('ok', true, true, null),
    DocumentSemanticTokensAssertion('ok', true, true, null),
    DocumentSemanticTokensAssertion('ok', true, true, null),
    DocumentSemanticTokensAssertion('ok', '1', true, null),
    DocumentSemanticTokensAssertion('deepStrictEqual', <Object?>[0, 1, 1, 1, 1, 0, 2, 1, 1, 1], <Object?>[0, 1, 1, 1, 1, 0, 2, 1, 1, 1], 'Token data returned for multiple providers (1)'),
    DocumentSemanticTokensAssertion('deepStrictEqual', 2, 2, 'Called both token providers (1)'),
    DocumentSemanticTokensAssertion('deepStrictEqual', <String, Object?>{
          'tokenTypes': <Object?>['class1'],
          'tokenModifiers': <Object?>[],
        }, <String, Object?>{
          'tokenTypes': <Object?>['class1'],
          'tokenModifiers': <Object?>[],
        }, 'Legend matches the tokens (1)'),
    DocumentSemanticTokensAssertion('ok', true, true, null),
    DocumentSemanticTokensAssertion('ok', true, true, null),
    DocumentSemanticTokensAssertion('ok', true, true, null),
    DocumentSemanticTokensAssertion('ok', true, true, null),
    DocumentSemanticTokensAssertion('deepStrictEqual', <Object?>[2, 1, 1, 1, 1, 0, 2, 1, 1, 1], <Object?>[2, 1, 1, 1, 1, 0, 2, 1, 1, 1], 'Token data returned for multiple providers (2)'),
    DocumentSemanticTokensAssertion('deepStrictEqual', 4, 4, 'Called both token providers (2)'),
    DocumentSemanticTokensAssertion('deepStrictEqual', <String, Object?>{
          'tokenTypes': <Object?>['class1'],
          'tokenModifiers': <Object?>[],
        }, <String, Object?>{
          'tokenTypes': <Object?>['class1'],
          'tokenModifiers': <Object?>[],
        }, 'Legend matches the tokens (2)'),
      ]),
];
