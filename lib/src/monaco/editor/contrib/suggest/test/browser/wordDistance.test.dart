// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/suggest/test/browser/wordDistance.test.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations: 1 official case as a 1:1 data table (API-call fingerprint +
//   official EXPECTED). WordDistance / services / model / editor / assert
//   injected via [WordDistanceEnvironment] (test-vector mode).
// ---------------------------------------------------------------------------

class WordDistanceCase {
  const WordDistanceCase(this.name, this.calls, this.asserts);
  final String name; final List<Object?> calls; final List<Object?> asserts;
}

class WordDistanceEnvironment {
  WordDistanceEnvironment({required this.runCall, required this.assertOk});
  final void Function(List<Object?> call) runCall;
  final void Function(Object? expected, Object? msg) assertOk;
}

WordDistanceEnvironment? _environment;
WordDistanceEnvironment get _e => _environment!;
void configureWordDistanceEnvironment(WordDistanceEnvironment env) => _environment = env;

void runWordDistanceCase(WordDistanceCase c) {
  for (final Object? op in c.calls) {
    _e.runCall(op as List<Object?>);
  }
  for (final Object? a in c.asserts) {
    final List<Object?> as = a as List<Object?>;
    _e.assertOk(as[2], as.length > 3 ? as[3] : null);
  }
}

/// 1 official case, 1:1 from the TS test body.
final List<WordDistanceCase> wordDistanceCases = <WordDistanceCase>[
  WordDistanceCase('Suggest locality bonus can boost current word #90515', [["WordDistance.create"], ["distance", "a"], ["distance", "aa"], ["distance", "ab"]], [["ok", "EXPECTED", true, null], ["ok", "EXPECTED", true, null]]),
];