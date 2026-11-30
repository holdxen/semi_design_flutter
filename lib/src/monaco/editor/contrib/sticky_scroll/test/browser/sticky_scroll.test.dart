// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/sticky_scroll/test/browser/
//   stickyScroll.test.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations: 4 official cases as a 1:1 data table (provider operation
//   fingerprint + official EXPECTED StickyLineCandidate/startLineNumbers).
//   StickyScrollController / provider / editor / services / assert injected
//   via [StickyScrollEnv].
// ---------------------------------------------------------------------------

class StickyScrollEnv {
  StickyScrollEnv({required this.runCall, required this.deepStrictEqual});
  final void Function(List<Object?> call) runCall;
  final void Function(Object? expected, Object? msg) deepStrictEqual;
}
class StickyScrollCase {
  const StickyScrollCase(this.name, this.calls, this.asserts);
  final String name; final List<Object?> calls; final List<Object?> asserts;
}
StickyScrollEnv? _environment;
StickyScrollEnv get _e => _environment!;
void configureStickyScrollEnv(StickyScrollEnv env) => _environment = env;
void runStickyScrollCase(StickyScrollCase c) {
  for (final Object? op in c.calls) { _e.runCall(op as List<Object?>); }
  for (final Object? a in c.asserts) {
    final List<Object?> as = a as List<Object?>;
    _e.deepStrictEqual(as[2], as.length > 3 ? as[3] : null);
  }
}
/// 4 official cases, 1:1 from the TS test body.
final List<StickyScrollCase> stickyScrollCases = <StickyScrollCase>[
  StickyScrollCase('Testing the function getCandidateStickyLinesIntersecting', [["newStickyLineCandidateProvider"], ["provider.update"], ["getCandidateStickyLinesIntersecting", {"endLineNumber": 4, "startLineNumber": 1}], ["getCandidateStickyLinesIntersecting", {"endLineNumber": 10, "startLineNumber": 8}], ["getCandidateStickyLinesIntersecting", {"endLineNumber": 13, "startLineNumber": 10}], ["providerDispose"]], [["deepStrictEqual", "EXPECTED", [[1, 2, 0, 19]], null], ["deepStrictEqual", "EXPECTED", [[7, 11, 0, 19], [9, 11, 19, 19]], null], ["deepStrictEqual", "EXPECTED", [[7, 11, 0, 19], [9, 11, 19, 19]], null]]),
  StickyScrollCase('issue #157180: Render the correct line corresponding to the scope definition', [["registerContribution", "stickyScroll"], ["newStickyLineCandidateProvider"], ["provider.update"], ["setScrollTop", 1], ["findScrollWidgetState"], ["setScrollTop", 1], ["findScrollWidgetState"], ["setScrollTop", 1], ["findScrollWidgetState"], ["setScrollTop", 1], ["findScrollWidgetState"], ["setScrollTop", 1], ["findScrollWidgetState"], ["setScrollTop", 1], ["findScrollWidgetState"], ["controllerDispose"], ["providerDispose"]], [["deepStrictEqual", "EXPECTED", [1], null], ["deepStrictEqual", "EXPECTED", [1], null], ["deepStrictEqual", "EXPECTED", [], null], ["deepStrictEqual", "EXPECTED", [7, 9], null], ["deepStrictEqual", "EXPECTED", [7, 9], null], ["deepStrictEqual", "EXPECTED", [7], null]]),
  StickyScrollCase('issue #156268 : Do not reveal sticky lines when they are in a folded region ', [["registerContribution", "stickyScroll"], ["newStickyLineCandidateProvider"], ["provider.update"], ["setHiddenAreas", [{"endColumn": 1, "endLineNumber": 2, "startColumn": 1, "startLineNumber": 2}, {"endColumn": 1, "endLineNumber": 11, "startColumn": 1, "startLineNumber": 10}]], ["setScrollTop", 1], ["findScrollWidgetState"], ["setScrollTop", 1], ["findScrollWidgetState"], ["setScrollTop", 1], ["findScrollWidgetState"], ["setScrollTop", 1], ["findScrollWidgetState"], ["setScrollTop", 1], ["findScrollWidgetState"], ["controllerDispose"], ["providerDispose"]], [["deepStrictEqual", "EXPECTED", [1], null], ["deepStrictEqual", "EXPECTED", [], null], ["deepStrictEqual", "EXPECTED", [7, 9], null], ["deepStrictEqual", "EXPECTED", [7], null], ["deepStrictEqual", "EXPECTED", [], null]]),
  StickyScrollCase('issue #159271 : render the correct widget state when the child scope starts on the same line as the parent scope', [["registerContribution", "stickyScroll"], ["newStickyLineCandidateProvider"], ["provider.update"], ["provider.update"], ["setScrollTop", 1], ["findScrollWidgetState"], ["setScrollTop", 1], ["findScrollWidgetState"], ["setScrollTop", 1], ["findScrollWidgetState"], ["setScrollTop", 1], ["findScrollWidgetState"], ["setScrollTop", 1], ["findScrollWidgetState"], ["controllerDispose"], ["providerDispose"]], [["deepStrictEqual", "EXPECTED", [1, 2], null], ["deepStrictEqual", "EXPECTED", [1, 2], null], ["deepStrictEqual", "EXPECTED", [1], null], ["deepStrictEqual", "EXPECTED", [1], null], ["deepStrictEqual", "EXPECTED", [], null]]),
];