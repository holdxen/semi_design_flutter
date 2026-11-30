// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/semantic_tokens/test/browser/
//   viewportSemanticTokens.test.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations: 1 official case as a 1:1 data table (provider/contribution
//   call fingerprint + official EXPECTED requestCount). Barrier / Emitter /
//   services / model / editor / contribution / assert injected via [ViewportSemanticEnv].
// ---------------------------------------------------------------------------

class ViewportSemanticEnv {
  ViewportSemanticEnv({required this.runCall, required this.strictEqual});
  final void Function(List<Object?> call) runCall;
  final void Function(Object? expected, Object? msg) strictEqual;
}
class ViewportSemanticCase {
  const ViewportSemanticCase(this.name, this.calls, this.asserts);
  final String name; final List<Object?> calls; final List<Object?> asserts;
}
ViewportSemanticEnv? _environment;
ViewportSemanticEnv get _e => _environment!;
void configureViewportSemanticEnv(ViewportSemanticEnv env) => _environment = env;
void runViewportSemanticCase(ViewportSemanticCase c) {
  for (final Object? op in c.calls) { _e.runCall(op as List<Object?>); }
  for (final Object? a in c.asserts) {
    final List<Object?> as = a as List<Object?>;
    _e.strictEqual(as[2], as.length > 3 ? as[3] : null);
  }
}
/// 1 official case, 1:1 from the TS test body.
final List<ViewportSemanticCase> viewportSemanticCases = <ViewportSemanticCase>[
  ViewportSemanticCase('DocumentRangeSemanticTokens provider onDidChange event should trigger refresh', [["registerProvider", "testMode"], ["newViewportSemanticTokensContribution"], ["barrier.open"], ["onBeforeAttached"], ["barrier.wait"], ["timeout", 1000], ["emitter.fire"], ["barrier.open"], ["barrier.wait"]], [["strictEqual", "EXPECTED", 1, "Initial request should have been made"], ["strictEqual", "EXPECTED", 1, "No additional requests should have been made"], ["strictEqual", "EXPECTED", 2, "Provider onDidChange should trigger a refresh of viewport semantic tokens"]]),
];