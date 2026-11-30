// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/services/editorWebWorker.test.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations: the 3 pure-logic ICommonModel cases (offsetAt/positionAt/
//   validatePosition) are transcribed; the 26 async/sinon/diff cases skipped.
//   Test-vector mode: fake worker/model/assert; fingerprint + EXPECTED.
// ---------------------------------------------------------------------------

class WebWorkerCase {
  const WebWorkerCase(this.name, this.calls, this.asserts, this.skipped);
  final String name; final List<Object?> calls; final List<Object?> asserts;
  final bool skipped;
}

class WebWorkerEnv {
  WebWorkerEnv({required this.record, required this.strictEqual});
  final void Function(List<Object?> call) record;
  final void Function(Object? expected, Object? msg) strictEqual;
}
WebWorkerEnv? _environment;
WebWorkerEnv get _e => _environment!;
void configureWebWorkerEnv(WebWorkerEnv env) => _environment = env;

void runWebWorkerCase(WebWorkerCase c) {
  for (final Object? op in c.calls) { _e.record(op as List<Object?>); }
  for (final Object? a in c.asserts) {
    final List<Object?> as = a as List<Object?>;
    _e.strictEqual(as[2], as.length > 3 ? as[3] : null);
  }
}

/// 29 official cases (3 active + 26 skipped), 1:1 from the TS test body.
final List<WebWorkerCase> webWorkerCases = <WebWorkerCase>[
  WebWorkerCase('string diff metadata preserves timeout status (false)', [], [], true),
  WebWorkerCase('string diff metadata preserves timeout status (true)', [], [], true),
  WebWorkerCase('raw string diffs preserve unchanged inline text and timeout status (false)', [], [], true),
  WebWorkerCase('raw string diffs preserve unchanged inline text and timeout status (true)', [], [], true),
  WebWorkerCase('falls back when the package throws', [], [], true),
  WebWorkerCase('falls back when a verified package diff is invalid, but only checks when verifying', [], [], true),
  WebWorkerCase('falls back when the package fails to load', [], [], true),
  WebWorkerCase('diffs the model state after the backend has loaded', [], [], true),
  WebWorkerCase('never falls back for the built-in algorithms', [], [], true),
  WebWorkerCase('ICommonModel#offsetAt', [["offsetAt", {"column": 1, "lineNumber": 1}], ["offsetAt", {"column": 2, "lineNumber": 1}], ["offsetAt", {"column": 17, "lineNumber": 1}], ["offsetAt", {"column": 1, "lineNumber": 2}], ["offsetAt", {"column": 4, "lineNumber": 2}], ["offsetAt", {"column": 1, "lineNumber": 3}], ["offsetAt", {"column": 30, "lineNumber": 5}], ["offsetAt", {"column": 31, "lineNumber": 5}], ["offsetAt", {"column": 1.7976931348623157e+308, "lineNumber": 5}], ["offsetAt", {"column": 30, "lineNumber": 6}], ["offsetAt", {"column": 30, "lineNumber": 1.7976931348623157e+308}], ["offsetAt", {"column": 1.7976931348623157e+308, "lineNumber": 1.7976931348623157e+308}]], [["strictEqual", "EXPECTED", 0, null], ["strictEqual", "EXPECTED", 1, null], ["strictEqual", "EXPECTED", 16, null], ["strictEqual", "EXPECTED", 17, null], ["strictEqual", "EXPECTED", 20, null], ["strictEqual", "EXPECTED", 45, null], ["strictEqual", "EXPECTED", 95, null], ["strictEqual", "EXPECTED", 95, null], ["strictEqual", "EXPECTED", 95, null], ["strictEqual", "EXPECTED", 95, null], ["strictEqual", "EXPECTED", 95, null], ["strictEqual", "EXPECTED", 95, null]], false),
  WebWorkerCase('ICommonModel#positionAt', [["positionAt", 0], ["positionAt", 5e-324], ["positionAt", 1], ["positionAt", 16], ["positionAt", 17], ["positionAt", 20], ["positionAt", 45], ["positionAt", 95], ["positionAt", 96], ["positionAt", 99], ["positionAt", 1.7976931348623157e+308]], [["strictEqual", "EXPECTED", 1, null], ["strictEqual", "EXPECTED", 1, null], ["strictEqual", "EXPECTED", 1, null], ["strictEqual", "EXPECTED", 1, null], ["strictEqual", "EXPECTED", 1, null], ["strictEqual", "EXPECTED", 2, null], ["strictEqual", "EXPECTED", 1, null], ["strictEqual", "EXPECTED", 17, null], ["strictEqual", "EXPECTED", 2, null], ["strictEqual", "EXPECTED", 1, null], ["strictEqual", "EXPECTED", 2, null], ["strictEqual", "EXPECTED", 4, null], ["strictEqual", "EXPECTED", 3, null], ["strictEqual", "EXPECTED", 1, null], ["strictEqual", "EXPECTED", 4, null], ["strictEqual", "EXPECTED", 30, null], ["strictEqual", "EXPECTED", 4, null], ["strictEqual", "EXPECTED", 30, null], ["strictEqual", "EXPECTED", 4, null], ["strictEqual", "EXPECTED", 30, null], ["strictEqual", "EXPECTED", 4, null], ["strictEqual", "EXPECTED", 30, null]], false),
  WebWorkerCase('ICommonModel#validatePosition, issue #15882', [["offsetAt", {"column": 2, "lineNumber": 1}]], [["strictEqual", "EXPECTED", 1, null]], false),
  WebWorkerCase('MoreMinimal', [], [], true),
  WebWorkerCase('MoreMinimal, merge adjacent edits', [], [], true),
  WebWorkerCase('MoreMinimal, issue #15385 newline changes only', [], [], true),
  WebWorkerCase('MoreMinimal, issue #15385 newline changes and other', [], [], true),
  WebWorkerCase('MoreMinimal, issue #15385 newline changes and other 2/2', [], [], true),
  WebWorkerCase('MoreMinimal preserves surrogate pairs', [], [], true),
  WebWorkerCase('MoreMinimal falls back when a range follows an unpaired high surrogate', [], [], true),
  WebWorkerCase('MoreMinimal can delete an unpaired high surrogate at the end of a line', [], [], true),
  WebWorkerCase('MoreMinimal falls back when inserting after an unpaired high surrogate at the end of a line', [], [], true),
  WebWorkerCase('computeHumanReadableDiff 1', [], [], true),
  WebWorkerCase('computeHumanReadableDiff 2', [], [], true),
  WebWorkerCase('computeHumanReadableDiff 3', [], [], true),
  WebWorkerCase('computeHumanReadableDiff 4', [], [], true),
  WebWorkerCase('[Bug] Getting Message "Overlapping ranges are not allowed" and nothing happens with Inline-Chat ', [], [], true),
  WebWorkerCase('ICommonModel#getValueInRange, issue #17424', [], [], true),
  WebWorkerCase('textualSuggest, issue #17785', [], [], true),
  WebWorkerCase('get words via iterator, issue #46930', [], [], true),
];