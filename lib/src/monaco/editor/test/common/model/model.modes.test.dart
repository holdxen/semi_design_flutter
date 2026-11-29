// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/model/model.modes.test.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations: 14 official cases as a 1:1 data table (model setup / tokenization
//   calls / official EXPECTED tokenization lines). TextModel / tokenization /
//   EditOperation / assert injected via [ModelModesEnvironment].
// ---------------------------------------------------------------------------

class ModelModesCase {
  const ModelModesCase(this.name, this.calls, this.asserts);
  final String name; final List<Object?> calls; final List<Object?> asserts;
}

class ModelModesEnvironment {
  ModelModesEnvironment({required this.runCall, required this.deepStrictEqual, required this.strictEqual});
  final void Function(List<Object?> call) runCall;
  final void Function(Object? expected) deepStrictEqual;
  final void Function(Object? expected) strictEqual;
}

ModelModesEnvironment? _environment;
ModelModesEnvironment get _e => _environment!;
void configureModelModesEnvironment(ModelModesEnvironment env) => _environment = env;

void runModelModesCase(ModelModesCase c) {
  for (final Object? op in c.calls) {
    _e.runCall(op as List<Object?>);
  }
  for (final Object? a in c.asserts) {
    final List<Object?> as = a as List<Object?>;
    if (as[0] == 'deepStrictEqual') { _e.deepStrictEqual(as[2]); }
    else if (as[0] == 'strictEqual') { _e.strictEqual(as[2]); }
  }
}

/// 14 official cases, 1:1 from the TS test body.
final List<ModelModesCase> modelModesCases = <ModelModesCase>[
  ModelModesCase('Editor Model - Model Modes 1 :: model calls syntax highlighter 1', [["register", "modelModeTest1"], ["createTextModel", "1\r\n2\n3\n4\r\n5", "modelModeTest1"], ["forceTokenization", 1], ["modelDispose"]], [["deepStrictEqual", "EXPECTED", ["1"]]]),
  ModelModesCase('Editor Model - Model Modes 1 :: model calls syntax highlighter 2', [["register", "modelModeTest1"], ["createTextModel", "1\r\n2\n3\n4\r\n5", "modelModeTest1"], ["forceTokenization", 2], ["forceTokenization", 2], ["modelDispose"]], [["deepStrictEqual", "EXPECTED", ["1", "2"]], ["deepStrictEqual", "EXPECTED", []]]),
  ModelModesCase('Editor Model - Model Modes 1 :: model caches states', [["register", "modelModeTest1"], ["createTextModel", "1\r\n2\n3\n4\r\n5", "modelModeTest1"], ["forceTokenization", 1], ["forceTokenization", 2], ["forceTokenization", 3], ["forceTokenization", 4], ["forceTokenization", 5], ["forceTokenization", 5], ["modelDispose"]], [["deepStrictEqual", "EXPECTED", ["1"]], ["deepStrictEqual", "EXPECTED", ["2"]], ["deepStrictEqual", "EXPECTED", ["3"]], ["deepStrictEqual", "EXPECTED", ["4"]], ["deepStrictEqual", "EXPECTED", ["5"]], ["deepStrictEqual", "EXPECTED", []]]),
  ModelModesCase('Editor Model - Model Modes 1 :: model invalidates states for one line insert', [["register", "modelModeTest1"], ["createTextModel", "1\r\n2\n3\n4\r\n5", "modelModeTest1"], ["forceTokenization", 5], ["applyEdits", [{"kind": "insert", "position": [1, 1], "text": "-"}]], ["forceTokenization", 5], ["forceTokenization", 5], ["modelDispose"]], [["deepStrictEqual", "EXPECTED", ["1", "2", "3", "4", "5"]], ["deepStrictEqual", "EXPECTED", ["-"]], ["deepStrictEqual", "EXPECTED", []]]),
  ModelModesCase('Editor Model - Model Modes 1 :: model invalidates states for many lines insert', [["register", "modelModeTest1"], ["createTextModel", "1\r\n2\n3\n4\r\n5", "modelModeTest1"], ["forceTokenization", 5], ["applyEdits", [{"kind": "insert", "position": [1, 1], "text": "0\n-\n+"}]], ["forceTokenization", 7], ["forceTokenization", 7], ["modelDispose"]], [["deepStrictEqual", "EXPECTED", ["1", "2", "3", "4", "5"]], ["strictEqual", "EXPECTED", 7], ["deepStrictEqual", "EXPECTED", ["0", "-", "+"]], ["deepStrictEqual", "EXPECTED", []]]),
  ModelModesCase('Editor Model - Model Modes 1 :: model invalidates states for one new line', [["register", "modelModeTest1"], ["createTextModel", "1\r\n2\n3\n4\r\n5", "modelModeTest1"], ["forceTokenization", 5], ["applyEdits", [{"kind": "insert", "position": [1, 2], "text": "\n"}]], ["applyEdits", [{"kind": "insert", "position": [2, 1], "text": "a"}]], ["forceTokenization", 6], ["modelDispose"]], [["deepStrictEqual", "EXPECTED", ["1", "2", "3", "4", "5"]], ["deepStrictEqual", "EXPECTED", ["1", "a"]]]),
  ModelModesCase('Editor Model - Model Modes 1 :: model invalidates states for one line delete', [["register", "modelModeTest1"], ["createTextModel", "1\r\n2\n3\n4\r\n5", "modelModeTest1"], ["forceTokenization", 5], ["applyEdits", [{"kind": "insert", "position": [1, 2], "text": "-"}]], ["forceTokenization", 5], ["applyEdits", [{"kind": "delete", "range": {}}]], ["forceTokenization", 5], ["forceTokenization", 5], ["modelDispose"]], [["deepStrictEqual", "EXPECTED", ["1", "2", "3", "4", "5"]], ["deepStrictEqual", "EXPECTED", ["1"]], ["deepStrictEqual", "EXPECTED", ["-"]], ["deepStrictEqual", "EXPECTED", []]]),
  ModelModesCase('Editor Model - Model Modes 1 :: model invalidates states for many lines delete', [["register", "modelModeTest1"], ["createTextModel", "1\r\n2\n3\n4\r\n5", "modelModeTest1"], ["forceTokenization", 5], ["applyEdits", [{"kind": "delete", "range": {}}]], ["forceTokenization", 3], ["forceTokenization", 3], ["modelDispose"]], [["deepStrictEqual", "EXPECTED", ["1", "2", "3", "4", "5"]], ["deepStrictEqual", "EXPECTED", ["3"]], ["deepStrictEqual", "EXPECTED", []]]),
  ModelModesCase('Editor Model - Model Modes 2 :: getTokensForInvalidLines one text insert', [["register", "modelModeTest2"], ["createTextModel", "Line1\r\nLine2\nLine3\nLine4\r\nLine5", "modelModeTest2"], ["forceTokenization", 5], ["applyEdits", [{"kind": "insert", "position": [1, 6], "text": "-"}]], ["forceTokenization", 5], ["modelDispose"]], [["deepStrictEqual", "EXPECTED", ["Line1", "Line2", "Line3", "Line4", "Line5"]], ["deepStrictEqual", "EXPECTED", ["Line1-", "Line2"]]]),
  ModelModesCase('Editor Model - Model Modes 2 :: getTokensForInvalidLines two text insert', [["register", "modelModeTest2"], ["createTextModel", "Line1\r\nLine2\nLine3\nLine4\r\nLine5", "modelModeTest2"], ["forceTokenization", 5], ["applyEdits", [{"kind": "insert", "position": [1, 6], "text": "-"}, {"kind": "insert", "position": [3, 6], "text": "-"}]], ["forceTokenization", 5], ["modelDispose"]], [["deepStrictEqual", "EXPECTED", ["Line1", "Line2", "Line3", "Line4", "Line5"]], ["deepStrictEqual", "EXPECTED", ["Line1-", "Line2", "Line3-", "Line4"]]]),
  ModelModesCase('Editor Model - Model Modes 2 :: getTokensForInvalidLines one multi-line text insert, one small text insert', [["register", "modelModeTest2"], ["createTextModel", "Line1\r\nLine2\nLine3\nLine4\r\nLine5", "modelModeTest2"], ["forceTokenization", 5], ["applyEdits", [{"kind": "insert", "position": [1, 6], "text": "\nNew line\nAnother new line"}]], ["applyEdits", [{"kind": "insert", "position": [5, 6], "text": "-"}]], ["forceTokenization", 7], ["modelDispose"]], [["deepStrictEqual", "EXPECTED", ["Line1", "Line2", "Line3", "Line4", "Line5"]], ["deepStrictEqual", "EXPECTED", ["Line1", "New line", "Another new line", "Line2", "Line3-", "Line4"]]]),
  ModelModesCase('Editor Model - Model Modes 2 :: getTokensForInvalidLines one delete text', [["register", "modelModeTest2"], ["createTextModel", "Line1\r\nLine2\nLine3\nLine4\r\nLine5", "modelModeTest2"], ["forceTokenization", 5], ["applyEdits", [{"kind": "delete", "range": {}}]], ["forceTokenization", 5], ["modelDispose"]], [["deepStrictEqual", "EXPECTED", ["Line1", "Line2", "Line3", "Line4", "Line5"]], ["deepStrictEqual", "EXPECTED", ["1", "Line2"]]]),
  ModelModesCase('Editor Model - Model Modes 2 :: getTokensForInvalidLines one line delete text', [["register", "modelModeTest2"], ["createTextModel", "Line1\r\nLine2\nLine3\nLine4\r\nLine5", "modelModeTest2"], ["forceTokenization", 5], ["applyEdits", [{"kind": "delete", "range": {}}]], ["forceTokenization", 4], ["modelDispose"]], [["deepStrictEqual", "EXPECTED", ["Line1", "Line2", "Line3", "Line4", "Line5"]], ["deepStrictEqual", "EXPECTED", ["Line2"]]]),
  ModelModesCase('Editor Model - Model Modes 2 :: getTokensForInvalidLines multiple lines delete text', [["register", "modelModeTest2"], ["createTextModel", "Line1\r\nLine2\nLine3\nLine4\r\nLine5", "modelModeTest2"], ["forceTokenization", 5], ["applyEdits", [{"kind": "delete", "range": {}}]], ["forceTokenization", 3], ["modelDispose"]], [["deepStrictEqual", "EXPECTED", ["Line1", "Line2", "Line3", "Line4", "Line5"]], ["deepStrictEqual", "EXPECTED", ["ne3", "Line4"]]]),
];