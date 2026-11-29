// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/hover/test/browser/contentHover.test.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations: the 2 pure-logic computeHoverPositions cases are transcribed;
//   the 4 DOM/clipboard async cases are skipped. Test-vector mode:
//   RenderedContentHover / withTestCodeEditor / Range / Position / assert
//   injected via [ContentHoverEnv].
// ---------------------------------------------------------------------------

class ContentHoverEnv {
  ContentHoverEnv({required this.runCall, required this.deepStrictEqual});
  final void Function(List<Object?> call) runCall;
  final void Function(Object? expected, Object? msg) deepStrictEqual;
}
class ContentHoverCase {
  const ContentHoverCase(this.name, this.calls, this.asserts, this.skipped);
  final String name; final List<Object?> calls; final List<Object?> asserts; final bool skipped;
}
ContentHoverEnv? _environment;
ContentHoverEnv get _e => _environment!;
void configureContentHoverEnv(ContentHoverEnv env) => _environment = env;

void runContentHoverCase(ContentHoverCase c) {
  for (final Object? op in c.calls) { _e.runCall(op as List<Object?>); }
  for (final Object? a in c.asserts) {
    final List<Object?> as = a as List<Object?>;
    _e.deepStrictEqual(as[2], as.length > 3 ? as[3] : null);
  }
}

/// 6 official cases (2 active + 4 skipped), 1:1 from the TS test body.
final List<ContentHoverCase> contentHoverCases = <ContentHoverCase>[
  ContentHoverCase('issue #151235: Gitlens hover shows up in the wrong place', [["computeHoverPositions", [5, 5, 5, 5], [{"range": [4, 1, 5, 6]}]]], [["deepStrictEqual", "EXPECTED", {"showAtPosition": [5, 5], "showAtSecondaryPosition": [5, 5]}, null]], false),
  ContentHoverCase('issue #95328: Hover placement with word-wrap', [["computeHoverPositions", [1, 8, 1, 8], [{"range": [1, 1, 1, 15]}]]], [["deepStrictEqual", "EXPECTED", {"showAtPosition": [1, 8], "showAtSecondaryPosition": [1, 6]}, null]], false),
  ContentHoverCase('copies the link destination instead of the follow-link label', [], [], true),
  ContentHoverCase('copies a URI link destination with the keyboard', [], [], true),
  ContentHoverCase('copies displayed text for unresolved links without resolving them', [], [], true),
  ContentHoverCase('copies ordinary markdown hover text rather than its link destination', [], [], true),
];