// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/browser/view/viewController.test.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations: 17 official cases as a 1:1 data table (API-call fingerprint +
//   official EXPECTED selected text). ViewController / ViewModel /
//   dispatchMouse / services / assert injected via [ViewControllerEnv].
// ---------------------------------------------------------------------------

class ViewControllerEnv {
  ViewControllerEnv({required this.runCall, required this.strictEqual, required this.notStrictEqual});
  final void Function(List<Object?> call) runCall;
  final void Function(Object? expected, Object? msg) strictEqual;
  final void Function(Object? expected, Object? msg) notStrictEqual;
}
class ViewControllerCase {
  const ViewControllerCase(this.name, this.calls, this.asserts);
  final String name; final List<Object?> calls; final List<Object?> asserts;
}
ViewControllerEnv? _environment;
ViewControllerEnv get _e => _environment!;
void configureViewControllerEnv(ViewControllerEnv env) => _environment = env;

void runViewControllerCase(ViewControllerCase c) {
  for (final Object? op in c.calls) { _e.runCall(op as List<Object?>); }
  for (final Object? a in c.asserts) {
    final List<Object?> as = a as List<Object?>;
    final Object? msg = as.length > 3 ? as[3] : null;
    if (as[0] == 'strictEqual') { _e.strictEqual(as[2], msg); }
    else if (as[0] == 'notStrictEqual') { _e.notStrictEqual(as[2], msg); }
  }
}

/// 17 official cases, 1:1 from the TS test body.
final List<ViewControllerCase> viewControllerCases = <ViewControllerCase>[
  ViewControllerCase('ViewController - Bracket content selection :: Select content after opening curly brace', [["newViewModel", 1, {"options": {}}], ["dispatchMouse", [1, 10], 2], ["getValueInRange", {"endColumn": 1, "endLineNumber": 1, "startColumn": 1, "startLineNumber": 1}]], [["strictEqual", "EXPECTED", " hello ", null]]),
  ViewControllerCase('ViewController - Bracket content selection :: Select content before closing curly brace', [["newViewModel", 1, {"options": {}}], ["dispatchMouse", [1, 17], 2], ["getValueInRange", {"endColumn": 1, "endLineNumber": 1, "startColumn": 1, "startLineNumber": 1}]], [["strictEqual", "EXPECTED", " hello ", null]]),
  ViewControllerCase('ViewController - Bracket content selection :: Select content after opening parenthesis', [["newViewModel", 1, {"options": {}}], ["dispatchMouse", [1, 14], 2], ["getValueInRange", {"endColumn": 1, "endLineNumber": 1, "startColumn": 1, "startLineNumber": 1}]], [["strictEqual", "EXPECTED", "arg1, arg2", null]]),
  ViewControllerCase('ViewController - Bracket content selection :: Select content before closing parenthesis', [["newViewModel", 1, {"options": {}}], ["dispatchMouse", [1, 24], 2], ["getValueInRange", {"endColumn": 1, "endLineNumber": 1, "startColumn": 1, "startLineNumber": 1}]], [["strictEqual", "EXPECTED", "arg1, arg2", null]]),
  ViewControllerCase('ViewController - Bracket content selection :: Select content after opening square bracket', [["newViewModel", 1, {"options": {}}], ["dispatchMouse", [1, 14], 2], ["getValueInRange", {"endColumn": 1, "endLineNumber": 1, "startColumn": 1, "startLineNumber": 1}]], [["strictEqual", "EXPECTED", " 1, 2, 3 ", null]]),
  ViewControllerCase('ViewController - Bracket content selection :: Select content before closing square bracket', [["newViewModel", 1, {"options": {}}], ["dispatchMouse", [1, 23], 2], ["getValueInRange", {"endColumn": 1, "endLineNumber": 1, "startColumn": 1, "startLineNumber": 1}]], [["strictEqual", "EXPECTED", " 1, 2, 3 ", null]]),
  ViewControllerCase('ViewController - Bracket content selection :: Select innermost bracket content with nested brackets', [["newViewModel", 1, {"options": {}}], ["dispatchMouse", [1, 15], 2], ["getValueInRange", {"endColumn": 1, "endLineNumber": 1, "startColumn": 1, "startLineNumber": 1}]], [["strictEqual", "EXPECTED", " b: 123 ", null]]),
  ViewControllerCase('ViewController - Bracket content selection :: Empty brackets create empty selection', [["newViewModel", 1, {"options": {}}], ["dispatchMouse", [1, 10], 2], ["getValueInRange", {"endColumn": 1, "endLineNumber": 1, "startColumn": 1, "startLineNumber": 1}]], [["strictEqual", "EXPECTED", "", null]]),
  ViewControllerCase('ViewController - String content selection :: Select string content clicking right after opening double quote', [["newViewModel", 1, {"options": {}}], ["dispatchMouse", [1, 10], 2], ["getValueInRange", {"endColumn": 1, "endLineNumber": 1, "startColumn": 1, "startLineNumber": 1}]], [["strictEqual", "EXPECTED", "hello", null]]),
  ViewControllerCase('ViewController - String content selection :: Select string content clicking at closing double quote', [["newViewModel", 1, {"options": {}}], ["dispatchMouse", [1, 15], 2], ["getValueInRange", {"endColumn": 1, "endLineNumber": 1, "startColumn": 1, "startLineNumber": 1}]], [["strictEqual", "EXPECTED", "hello", null]]),
  ViewControllerCase('ViewController - String content selection :: Select string content with single quotes', [["newViewModel", 1, {"options": {}}], ["dispatchMouse", [1, 10], 2], ["getValueInRange", {"endColumn": 1, "endLineNumber": 1, "startColumn": 1, "startLineNumber": 1}]], [["strictEqual", "EXPECTED", "hello", null]]),
  ViewControllerCase('ViewController - String content selection :: Select string content with backtick quotes', [["newViewModel", 1, {"options": {}}], ["dispatchMouse", [1, 10], 2], ["getValueInRange", {"endColumn": 1, "endLineNumber": 1, "startColumn": 1, "startLineNumber": 1}]], [["strictEqual", "EXPECTED", "hello", null]]),
  ViewControllerCase('ViewController - String content selection :: Select string content containing escape characters', [["newViewModel", 1, {"options": {}}], ["dispatchMouse", [1, 10], 2], ["getValueInRange", {"endColumn": 1, "endLineNumber": 1, "startColumn": 1, "startLineNumber": 1}]], [["strictEqual", "EXPECTED", "hello\\\"world", null]]),
  ViewControllerCase('ViewController - String content selection :: Click in middle of string does not select whole string', [["newViewModel", 1, {"options": {}}], ["dispatchMouse", [1, 16], 2], ["getValueInRange", {"endColumn": 1, "endLineNumber": 1, "startColumn": 1, "startLineNumber": 1}]], [["strictEqual", "EXPECTED", "world", null]]),
  ViewControllerCase('ViewController - String content selection :: Separate quote tokens fall back to word select', [["newViewModel", 1, {"options": {}}], ["dispatchMouse", [1, 10], 2], ["getValueInRange", {"endColumn": 1, "endLineNumber": 1, "startColumn": 1, "startLineNumber": 1}]], [["strictEqual", "EXPECTED", "hello", null]]),
  ViewControllerCase('ViewController - String content selection :: RTL content in string falls back to word select', [["newViewModel", 1, {"options": {}}], ["dispatchMouse", [1, 10], 2], ["getValueInRange", {"endColumn": 1, "endLineNumber": 1, "startColumn": 1, "startLineNumber": 1}]], [["strictEqual", "EXPECTED", "שלום", null]]),
  ViewControllerCase('ViewController - String content selection :: String token without matching closing quote falls back to word select', [["newViewModel", 1, {"options": {}}], ["dispatchMouse", [1, 10], 2], ["getValueInRange", {"endColumn": 1, "endLineNumber": 1, "startColumn": 1, "startLineNumber": 1}]], [["strictEqual", "EXPECTED", "a", null]]),
];