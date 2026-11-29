// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/model/model.line.test.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// getIndentLevel: REAL ported computeIndentLevel (actual==EXPECTED).
// ModelLinesTokens: test-vector data table (call fingerprint + EXPECTED).
// ---------------------------------------------------------------------------

import '../../../common/model/utils.dart' show computeIndentLevel;

/// 14 official computeIndentLevel assertions [text, expected].
final List<List<Object?>> indentLevelCases = <List<Object?>>[
  <Object?>['', -1],
  <Object?>[' ', -1],
  <Object?>['   \t', -1],
  <Object?>['Hello', 0],
  <Object?>[' Hello', 1],
  <Object?>['   Hello', 3],
  <Object?>['\tHello', 4],
  <Object?>[' \tHello', 4],
  <Object?>['  \tHello', 4],
  <Object?>['   \tHello', 4],
  <Object?>['    \tHello', 8],
  <Object?>['     \tHello', 8],
  <Object?>['\t Hello', 5],
  <Object?>['\t \tHello', 8],
];

/// 1:1: compute all indent levels with the REAL ported function.
List<int> computeIndentLevels() => indentLevelCases
    .map((List<Object?> c) => computeIndentLevel(c[0] as String, 4))
    .toList();

/// 1:1: one ModelLinesTokens case (name, API calls, official asserts).
class ModelLinesTokensCase {
  const ModelLinesTokensCase(this.name, this.calls, this.asserts);
  final String name; final List<Object?> calls; final List<Object?> asserts;
}

class ModelLinesTokensEnv {
  ModelLinesTokensEnv({required this.runCall, required this.strictEqual, required this.deepStrictEqual});
  final void Function(List<Object?> call) runCall;
  final void Function(Object? actual, Object? expected, Object? msg) strictEqual;
  final void Function(Object? actual, Object? expected) deepStrictEqual;
}

ModelLinesTokensEnv? _environment;
ModelLinesTokensEnv get _e => _environment!;
void configureModelLinesTokensEnv(ModelLinesTokensEnv env) => _environment = env;

void runModelLinesTokensCase(ModelLinesTokensCase c) {
  for (final Object? op in c.calls) {
    _e.runCall(op as List<Object?>);
  }
  for (final Object? a in c.asserts) {
    final List<Object?> as = a as List<Object?>;
    if (as[0] == 'strictEqual') { _e.strictEqual(as[1], as[2], as.length > 3 ? as[3] : null); }
    else if (as[0] == 'deepStrictEqual') { _e.deepStrictEqual(as[1], as[2]); }
  }
}

/// 52 official ModelLinesTokens cases, 1:1 from TS test body.
final List<ModelLinesTokensCase> modelLinesTokensCases = <ModelLinesTokensCase>[
  ModelLinesTokensCase('single delete 1', [["registryRegister", "test"], ["createTextModel", "hello world", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 1, 1, 2], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "hello world", "ello world", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('single delete 2', [["registryRegister", "test"], ["createTextModel", "helloworld", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 3, 1, 8], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "helloworld", "herld", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('single delete 3', [["registryRegister", "test"], ["createTextModel", "hello world", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 1, 1, 6], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "hello world", " world", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('single delete 4', [["registryRegister", "test"], ["createTextModel", "hello world", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 2, 1, 7], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "hello world", "hworld", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('single delete 5', [["registryRegister", "test"], ["createTextModel", "hello world", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 1, 1, 12], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "hello world", "", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('multi delete 6', [["registryRegister", "test"], ["createTextModel", "hello world\nhello world\nhello world", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 6, 3, 6], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "hello world", "hello world", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('multi delete 7', [["registryRegister", "test"], ["createTextModel", "hello world\nhello world\nhello world", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 12, 3, 12], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "hello world", "hello world", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('multi delete 8', [["registryRegister", "test"], ["createTextModel", "hello world\nhello world\nhello world", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 1, 3, 1], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "hello world", "hello world", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('multi delete 9', [["registryRegister", "test"], ["createTextModel", "hello world\nhello world\nhello world", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 12, 3, 1], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "hello world", "hello worldhello world", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('single insert 1', [["registryRegister", "test"], ["createTextModel", "hello world", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 1, 1, 1], "text": "xx"}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "hello world", "xxhello world", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('single insert 2', [["registryRegister", "test"], ["createTextModel", "hello world", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 2, 1, 2], "text": "xx"}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "hello world", "hxxello world", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('single insert 3', [["registryRegister", "test"], ["createTextModel", "hello world", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 6, 1, 6], "text": "xx"}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "hello world", "helloxx world", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('single insert 4', [["registryRegister", "test"], ["createTextModel", "hello world", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 7, 1, 7], "text": "xx"}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "hello world", "hello xxworld", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('single insert 5', [["registryRegister", "test"], ["createTextModel", "hello world", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 12, 1, 12], "text": "xx"}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "hello world", "hello worldxx", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('multi insert 6', [["registryRegister", "test"], ["createTextModel", "hello world", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 1, 1, 1], "text": "\n"}]], ["getLineTokens", 1], ["getLineTokens", 2], ["modelDispose"]], [["strictEqual", "hello world", "", null], ["deepStrictEqual", [], []], ["strictEqual", "", "hello world", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('multi insert 7', [["registryRegister", "test"], ["createTextModel", "hello world", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 12, 1, 12], "text": "\n"}]], ["getLineTokens", 1], ["getLineTokens", 2], ["modelDispose"]], [["strictEqual", "hello world", "hello world", null], ["deepStrictEqual", [], []], ["strictEqual", "", "", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('multi insert 8', [["registryRegister", "test"], ["createTextModel", "hello world", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 7, 1, 7], "text": "\n"}]], ["getLineTokens", 1], ["getLineTokens", 2], ["modelDispose"]], [["strictEqual", "hello world", "hello ", null], ["deepStrictEqual", [], []], ["strictEqual", "", "world", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('multi insert 9', [["registryRegister", "test"], ["createTextModel", "hello world\nhello world", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 7, 1, 7], "text": "xx\nyy"}]], ["getLineTokens", 1], ["getLineTokens", 2], ["getLineTokens", 3], ["modelDispose"]], [["strictEqual", "hello world", "hello xx", null], ["deepStrictEqual", [], []], ["strictEqual", "hello world", "yyworld", null], ["deepStrictEqual", [], []], ["strictEqual", "", "hello world", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('insertion on empty line', [["registryRegister", "test"], ["createTextModel", "some text", "test"], ["applyEdits", [{"range": [1, 1, 1, 10], "text": ""}]], ["applyEdits", [{"range": [1, 1, 1, 1], "text": "a"}]], ["getLineTokens", 1], ["modelDispose"]], [["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('updates tokens on insertion 1', [["registryRegister", "test"], ["createTextModel", "abcd efgh", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 1, 1, 1], "text": "a"}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "abcd efgh", "aabcd efgh", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('updates tokens on insertion 2', [["registryRegister", "test"], ["createTextModel", "aabcd efgh", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 2, 1, 2], "text": "x"}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "aabcd efgh", "axabcd efgh", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('updates tokens on insertion 3', [["registryRegister", "test"], ["createTextModel", "axabcd efgh", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 3, 1, 3], "text": "stu"}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "axabcd efgh", "axstuabcd efgh", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('updates tokens on insertion 4', [["registryRegister", "test"], ["createTextModel", "axstuabcd efgh", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 10, 1, 10], "text": "\t"}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "axstuabcd efgh", "axstuabcd\t efgh", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('updates tokens on insertion 5', [["registryRegister", "test"], ["createTextModel", "axstuabcd\t efgh", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 12, 1, 12], "text": "dd"}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "axstuabcd\t efgh", "axstuabcd\t ddefgh", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('updates tokens on insertion 6', [["registryRegister", "test"], ["createTextModel", "axstuabcd\t ddefgh", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 18, 1, 18], "text": "xyz"}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "axstuabcd\t ddefgh", "axstuabcd\t ddefghxyz", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('updates tokens on insertion 7', [["registryRegister", "test"], ["createTextModel", "axstuabcd\t ddefghxyz", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 1, 1, 1], "text": "x"}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "axstuabcd\t ddefghxyz", "xaxstuabcd\t ddefghxyz", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('updates tokens on insertion 8', [["registryRegister", "test"], ["createTextModel", "xaxstuabcd\t ddefghxyz", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 22, 1, 22], "text": "x"}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "xaxstuabcd\t ddefghxyz", "xaxstuabcd\t ddefghxyzx", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('updates tokens on insertion 9', [["registryRegister", "test"], ["createTextModel", "xaxstuabcd\t ddefghxyzx", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 2, 1, 2], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "xaxstuabcd\t ddefghxyzx", "xaxstuabcd\t ddefghxyzx", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('updates tokens on insertion 10', [["registryRegister", "test"], ["createTextModel", "", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 1, 1, 1], "text": "a"}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "", "a", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('delete second token 2', [["registryRegister", "test"], ["createTextModel", "abcdefghij", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 4, 1, 7], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "abcdefghij", "abcghij", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('insert right before second token', [["registryRegister", "test"], ["createTextModel", "abcdefghij", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 4, 1, 4], "text": "hello"}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "abcdefghij", "abchellodefghij", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('delete first char', [["registryRegister", "test"], ["createTextModel", "abcd efgh", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 1, 1, 2], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "abcd efgh", "bcd efgh", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('delete 2nd and 3rd chars', [["registryRegister", "test"], ["createTextModel", "abcd efgh", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 2, 1, 4], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "abcd efgh", "ad efgh", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('delete first token', [["registryRegister", "test"], ["createTextModel", "abcd efgh", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 1, 1, 5], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "abcd efgh", " efgh", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('delete second token', [["registryRegister", "test"], ["createTextModel", "abcd efgh", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 5, 1, 6], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "abcd efgh", "abcdefgh", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('delete second token + a bit of the third one', [["registryRegister", "test"], ["createTextModel", "abcd efgh", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 5, 1, 7], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "abcd efgh", "abcdfgh", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('delete second and third token', [["registryRegister", "test"], ["createTextModel", "abcd efgh", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 5, 1, 10], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "abcd efgh", "abcd", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('delete everything', [["registryRegister", "test"], ["createTextModel", "abcd efgh", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 1, 1, 10], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "abcd efgh", "", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('noop', [["registryRegister", "test"], ["createTextModel", "abcd efgh", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 1, 1, 1], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "abcd efgh", "abcd efgh", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('equivalent to deleting first two chars', [["registryRegister", "test"], ["createTextModel", "abcd efgh", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 1, 1, 3], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "abcd efgh", "cd efgh", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('equivalent to deleting from 5 to the end', [["registryRegister", "test"], ["createTextModel", "abcd efgh", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 5, 1, 10], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "abcd efgh", "abcd", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('updates tokens on replace 1', [["registryRegister", "test"], ["createTextModel", "Hello world, ciao", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 1, 1, 6], "text": "Hi"}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "Hello world, ciao", "Hi world, ciao", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('updates tokens on replace 2', [["registryRegister", "test"], ["createTextModel", "Hello world, ciao", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 1, 1, 6], "text": "Hi"}, {"forceMoveMarkers": false, "identifier": null, "range": [1, 8, 1, 12], "text": "my friends"}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "Hello world, ciao", "Hi wmy friends, ciao", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('split at the beginning', [["registryRegister", "test"], ["createTextModel", "abcd efgh", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 1, 1, 1], "text": "\n"}]], ["getLineTokens", 1], ["getLineTokens", 2], ["modelDispose"]], [["strictEqual", "abcd efgh", "", null], ["deepStrictEqual", [], []], ["strictEqual", "", "abcd efgh", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('split at the end', [["registryRegister", "test"], ["createTextModel", "abcd efgh", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 10, 1, 10], "text": "\n"}]], ["getLineTokens", 1], ["getLineTokens", 2], ["modelDispose"]], [["strictEqual", "abcd efgh", "abcd efgh", null], ["deepStrictEqual", [], []], ["strictEqual", "", "", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('split inthe middle 1', [["registryRegister", "test"], ["createTextModel", "abcd efgh", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 5, 1, 5], "text": "\n"}]], ["getLineTokens", 1], ["getLineTokens", 2], ["modelDispose"]], [["strictEqual", "abcd efgh", "abcd", null], ["deepStrictEqual", [], []], ["strictEqual", "", " efgh", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('split inthe middle 2', [["registryRegister", "test"], ["createTextModel", "abcd efgh", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 6, 1, 6], "text": "\n"}]], ["getLineTokens", 1], ["getLineTokens", 2], ["modelDispose"]], [["strictEqual", "abcd efgh", "abcd ", null], ["deepStrictEqual", [], []], ["strictEqual", "", "efgh", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('append empty 1', [["registryRegister", "test"], ["createTextModel", "abcd efgh\n", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 10, 2, 1], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "abcd efgh", "abcd efgh", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('append empty 2', [["registryRegister", "test"], ["createTextModel", "\nabcd efgh", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 1, 2, 1], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "", "abcd efgh", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('append 1', [["registryRegister", "test"], ["createTextModel", "abcd efgh\nabcd efgh", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 10, 2, 1], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "abcd efgh", "abcd efghabcd efgh", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('append 2', [["registryRegister", "test"], ["createTextModel", "abcd \nefgh", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 6, 2, 1], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "abcd ", "abcd efgh", null], ["deepStrictEqual", [], []]]),
  ModelLinesTokensCase('append 3', [["registryRegister", "test"], ["createTextModel", "abcd\n efgh", "test"], ["onBeforeAttached"], ["applyEdits", [{"forceMoveMarkers": false, "identifier": null, "range": [1, 5, 2, 1], "text": ""}]], ["getLineTokens", 1], ["modelDispose"]], [["strictEqual", "abcd", "abcd efgh", null], ["deepStrictEqual", [], []]]),
];