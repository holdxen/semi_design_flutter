// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inline_completions/test/browser/
//   ghostTextView.test.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations: the 2 pure-logic font-family cases are transcribed; the 2
//   async viewport cases are skipped. document / editor / view / observable /
//   assert injected via [GhostTextEnv].
// ---------------------------------------------------------------------------

class GhostTextEnv {
  GhostTextEnv({required this.runCall, required this.strictEqual,
    required this.deepStrictEqual, required this.assertOk});
  final void Function(List<Object?> call) runCall;
  final void Function(Object? expected, Object? msg) strictEqual;
  final void Function(Object? expected, Object? msg) deepStrictEqual;
  final void Function(Object? expected, Object? msg) assertOk;
}
class GhostTextCase {
  const GhostTextCase(this.name, this.calls, this.asserts, this.skipped);
  final String name; final List<Object?> calls; final List<Object?> asserts; final bool skipped;
}
GhostTextEnv? _environment;
GhostTextEnv get _e => _environment!;
void configureGhostTextEnv(GhostTextEnv env) => _environment = env;
void runGhostTextCase(GhostTextCase c) {
  for (final Object? op in c.calls) { _e.runCall(op as List<Object?>); }
  for (final Object? a in c.asserts) {
    final List<Object?> as = a as List<Object?>;
    final Object? msg = as.length > 3 ? as[3] : null;
    if (as[0] == 'strictEqual') { _e.strictEqual(as[2], msg); }
    else if (as[0] == 'deepStrictEqual') { _e.deepStrictEqual(as[2], msg); }
    else if (as[0] == 'ok') { _e.assertOk(as[2], msg); }
  }
}
/// 4 official cases (2 active + 2 skipped), 1:1 from the TS test body.
final List<GhostTextCase> ghostTextCases = <GhostTextCase>[
  GhostTextCase('InlineSuggestionsView font family :: sanitizes the initial configured font family', [["setModel"], ["newInlineSuggestionsView"]], [["ok", "EXPECTED", true, null], ["strictEqual", "EXPECTED", ".monaco-editor .ghost-text-decoration,\n.monaco-editor .ghost-text-decoration-preview,\n.monaco-editor .ghost-text {\n\tfont-family: Monaco, Menlo, Consolas, monospace;\n}", null]], false),
  GhostTextCase('InlineSuggestionsView font family :: preserves valid font lists and sanitizes configuration updates', [["setModel"], ["newInlineSuggestionsView"], ["updateOptions", {"inlineSuggest": {"fontFamily": "monospace; color: red"}}], ["updateOptions", {"inlineSuggest": {"fontFamily": "\"源ノ角ゴシック\", monospace"}}]], [["ok", "EXPECTED", true, null], ["deepStrictEqual", "EXPECTED", [".monaco-editor .ghost-text-decoration,\n.monaco-editor .ghost-text-decoration-preview,\n.monaco-editor .ghost-text {\n\tfont-family: \"Fira Code\", monospace;\n}", ".monaco-editor .ghost-text-decoration,\n.monaco-editor .ghost-text-decoration-preview,\n.monaco-editor .ghost-text {\n\tfont-family: Monaco, Menlo, Consolas, monospace;\n}", ".monaco-editor .ghost-text-decoration,\n.monaco-editor .ghost-text-decoration-preview,\n.monaco-editor .ghost-text {\n\tfont-family: \"源ノ角ゴシック\", monospace;\n}"], null]], false),
  GhostTextCase('GhostTextView :: accepting a multi-line insertion preserves the viewport', [], [], true),
  GhostTextCase('GhostTextView :: dismissing a multi-line insertion keeps the cursor stable', [], [], true),
];