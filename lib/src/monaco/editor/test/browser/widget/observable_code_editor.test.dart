// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/browser/widget/observableCodeEditor.test.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations: 5 official cases as a 1:1 data table (editor operation
//   fingerprint + official EXPECTED log entries). withTestCodeEditor /
//   observableCodeEditor / derivedHandleChanges / assert injected via [ObsEditorEnv].
// ---------------------------------------------------------------------------

class ObsEditorEnv {
  ObsEditorEnv({required this.runCall, required this.deepStrictEqual});
  final void Function(List<Object?> call) runCall;
  final void Function(Object? expected, Object? msg) deepStrictEqual;
}
class ObsEditorCase {
  const ObsEditorCase(this.name, this.calls, this.asserts);
  final String name; final List<Object?> calls; final List<Object?> asserts;
}
ObsEditorEnv? _environment;
ObsEditorEnv get _e => _environment!;
void configureObsEditorEnv(ObsEditorEnv env) => _environment = env;

void runObsEditorCase(ObsEditorCase c) {
  for (final Object? op in c.calls) { _e.runCall(op as List<Object?>); }
  for (final Object? a in c.asserts) {
    final List<Object?> as = a as List<Object?>;
    _e.deepStrictEqual(as[2], as.length > 3 ? as[3] : null);
  }
}

/// 5 official cases, 1:1 from the TS test body.
final List<ObsEditorCase> obsEditorCases = <ObsEditorCase>[
  ObsEditorCase('setPosition', [["recomputeInitially"], ["setPosition", [1, 2], null]], [["deepStrictEqual", "EXPECTED", ["running derived: selection: [1,1 -> 1,1], value: 1"], null], ["deepStrictEqual", "EXPECTED", ["handle change: editor.selections {\"selection\":\"[1,2 -> 1,2]\",\"modelVersionId\":1,\"oldSelections\":[\"[1,1 -> 1,1]\"],\"oldModelVersionId\":1,\"source\":\"api\",\"reason\":0}", "running derived: selection: [1,2 -> 1,2], value: 1"], null]]),
  ObsEditorCase('keyboard.type', [["recomputeInitially"], ["trigger", "keyboard", "type", {"text": "abc"}]], [["deepStrictEqual", "EXPECTED", ["running derived: selection: [1,1 -> 1,1], value: 1"], null], ["deepStrictEqual", "EXPECTED", ["handle change: editor.onDidType \"abc\"", "handle change: editor.versionId {\"changes\":[{\"range\":\"[1,1 -> 1,1]\",\"rangeLength\":0,\"text\":\"a\",\"rangeOffset\":0}],\"eol\":\"\\n\",\"versionId\":2,\"detailedReasons\":[{\"metadata\":{\"source\":\"cursor\",\"kind\":\"type\",\"detailedSource\":\"keyboard\"}}],\"detailedReasonsChangeLengths\":[1]}", "handle change: editor.versionId {\"changes\":[{\"range\":\"[1,2 -> 1,2]\",\"rangeLength\":0,\"text\":\"b\",\"rangeOffset\":1}],\"eol\":\"\\n\",\"versionId\":3,\"detailedReasons\":[{\"metadata\":{\"source\":\"cursor\",\"kind\":\"type\",\"detailedSource\":\"keyboard\"}}],\"detailedReasonsChangeLengths\":[1]}", "handle change: editor.versionId {\"changes\":[{\"range\":\"[1,3 -> 1,3]\",\"rangeLength\":0,\"text\":\"c\",\"rangeOffset\":2}],\"eol\":\"\\n\",\"versionId\":4,\"detailedReasons\":[{\"metadata\":{\"source\":\"cursor\",\"kind\":\"type\",\"detailedSource\":\"keyboard\"}}],\"detailedReasonsChangeLengths\":[1]}", "handle change: editor.selections {\"selection\":\"[1,4 -> 1,4]\",\"modelVersionId\":4,\"oldSelections\":[\"[1,1 -> 1,1]\"],\"oldModelVersionId\":1,\"source\":\"keyboard\",\"reason\":0}", "running derived: selection: [1,4 -> 1,4], value: 4"], null]]),
  ObsEditorCase('keyboard.type and set position', [["recomputeInitially"], ["trigger", "keyboard", "type", {"text": "abc"}], ["setPosition", [1, 5], "test"]], [["deepStrictEqual", "EXPECTED", ["running derived: selection: [1,1 -> 1,1], value: 1"], null], ["deepStrictEqual", "EXPECTED", ["handle change: editor.onDidType \"abc\"", "handle change: editor.versionId {\"changes\":[{\"range\":\"[1,1 -> 1,1]\",\"rangeLength\":0,\"text\":\"a\",\"rangeOffset\":0}],\"eol\":\"\\n\",\"versionId\":2,\"detailedReasons\":[{\"metadata\":{\"source\":\"cursor\",\"kind\":\"type\",\"detailedSource\":\"keyboard\"}}],\"detailedReasonsChangeLengths\":[1]}", "handle change: editor.versionId {\"changes\":[{\"range\":\"[1,2 -> 1,2]\",\"rangeLength\":0,\"text\":\"b\",\"rangeOffset\":1}],\"eol\":\"\\n\",\"versionId\":3,\"detailedReasons\":[{\"metadata\":{\"source\":\"cursor\",\"kind\":\"type\",\"detailedSource\":\"keyboard\"}}],\"detailedReasonsChangeLengths\":[1]}", "handle change: editor.versionId {\"changes\":[{\"range\":\"[1,3 -> 1,3]\",\"rangeLength\":0,\"text\":\"c\",\"rangeOffset\":2}],\"eol\":\"\\n\",\"versionId\":4,\"detailedReasons\":[{\"metadata\":{\"source\":\"cursor\",\"kind\":\"type\",\"detailedSource\":\"keyboard\"}}],\"detailedReasonsChangeLengths\":[1]}", "handle change: editor.selections {\"selection\":\"[1,4 -> 1,4]\",\"modelVersionId\":4,\"oldSelections\":[\"[1,1 -> 1,1]\"],\"oldModelVersionId\":1,\"source\":\"keyboard\",\"reason\":0}", "running derived: selection: [1,4 -> 1,4], value: 4"], null], ["deepStrictEqual", "EXPECTED", ["handle change: editor.selections {\"selection\":\"[1,5 -> 1,5]\",\"modelVersionId\":4,\"oldSelections\":[\"[1,4 -> 1,4]\"],\"oldModelVersionId\":4,\"source\":\"test\",\"reason\":0}", "running derived: selection: [1,5 -> 1,5], value: 4"], null]]),
  ObsEditorCase('listener interaction (unforced)', [["recomputeInitially"], ["trigger", "keyboard", "type", {"text": "a"}]], [["deepStrictEqual", "EXPECTED", ["running derived: selection: [1,1 -> 1,1], value: 1"], null], ["deepStrictEqual", "EXPECTED", [">>> before get", "<<< after get", "handle change: editor.onDidType \"a\"", "handle change: editor.versionId {\"changes\":[{\"range\":\"[1,1 -> 1,1]\",\"rangeLength\":0,\"text\":\"a\",\"rangeOffset\":0}],\"eol\":\"\\n\",\"versionId\":2,\"detailedReasons\":[{\"metadata\":{\"source\":\"cursor\",\"kind\":\"type\",\"detailedSource\":\"keyboard\"}}],\"detailedReasonsChangeLengths\":[1]}", "handle change: editor.selections {\"selection\":\"[1,2 -> 1,2]\",\"modelVersionId\":2,\"oldSelections\":[\"[1,1 -> 1,1]\"],\"oldModelVersionId\":1,\"source\":\"keyboard\",\"reason\":0}", "running derived: selection: [1,2 -> 1,2], value: 2"], null]]),
  ObsEditorCase('listener interaction ()', [["recomputeInitially"], ["trigger", "keyboard", "type", {"text": "a"}]], [["deepStrictEqual", "EXPECTED", ["running derived: selection: [1,1 -> 1,1], value: 1"], null], ["deepStrictEqual", "EXPECTED", [">>> before forceUpdate", ">>> before get", "handle change: editor.versionId undefined", "running derived: selection: [1,2 -> 1,2], value: 2", "<<< after get", "handle change: editor.onDidType \"a\"", "handle change: editor.versionId {\"changes\":[{\"range\":\"[1,1 -> 1,1]\",\"rangeLength\":0,\"text\":\"a\",\"rangeOffset\":0}],\"eol\":\"\\n\",\"versionId\":2,\"detailedReasons\":[{\"metadata\":{\"source\":\"cursor\",\"kind\":\"type\",\"detailedSource\":\"keyboard\"}}],\"detailedReasonsChangeLengths\":[1]}", "handle change: editor.selections {\"selection\":\"[1,2 -> 1,2]\",\"modelVersionId\":2,\"oldSelections\":[\"[1,1 -> 1,1]\"],\"oldModelVersionId\":1,\"source\":\"keyboard\",\"reason\":0}", "running derived: selection: [1,2 -> 1,2], value: 2"], null]]),
];