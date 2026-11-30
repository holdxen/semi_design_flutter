// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/model/bracket_pair_colorizer/
//   getBracketPairsInRange.test.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations: 10 official cases as a 1:1 data table (API-call fingerprint +
//   official EXPECTED bracket-pair JSON). AnnotatedDocument / model.bracketPairs
//   / tokenization / assert injected via [BracketPairsEnv].
// ---------------------------------------------------------------------------

class BracketPairsEnv {
  BracketPairsEnv({required this.runCall, required this.deepStrictEqual, required this.strictEqual, required this.assertOk});
  final void Function(List<Object?> call) runCall;
  final void Function(Object? expected, Object? msg) deepStrictEqual;
  final void Function(Object? expected, Object? msg) strictEqual;
  final void Function(Object? expected, Object? msg) assertOk;
}
class BracketPairsCase {
  const BracketPairsCase(this.name, this.calls, this.asserts);
  final String name; final List<Object?> calls; final List<Object?> asserts;
}
BracketPairsEnv? _environment;
BracketPairsEnv get _e => _environment!;
void configureBracketPairsEnv(BracketPairsEnv env) => _environment = env;

void runBracketPairsCase(BracketPairsCase c) {
  for (final Object? op in c.calls) { _e.runCall(op as List<Object?>); }
  for (final Object? a in c.asserts) {
    final List<Object?> as = a as List<Object?>;
    final Object? msg = as.length > 3 ? as[3] : null;
    if (as[0] == 'deepStrictEqual') { _e.deepStrictEqual(as[2], msg); }
    else if (as[0] == 'strictEqual') { _e.strictEqual(as[2], msg); }
    else if (as[0] == 'ok') { _e.assertOk(as[2], msg); }
  }
}

/// 10 official cases, 1:1 from the TS test body.
final List<BracketPairsCase> bracketPairsCases = <BracketPairsCase>[
  BracketPairsCase('Basic 1', [["createTextModelWithBrackets", "{ ( []  ) [  { } ] () } []"], ["getLineTokens", 1], ["getLanguageId", 0], ["getBracketPairsInRange", [1, 8, 1, 13]]], [["deepStrictEqual", "EXPECTED", [{"closeRange": "[1,23 -> 1,24]", "level": 0, "openRange": "[1,1 -> 1,2]", "range": "[1,1 -> 1,2]"}, {"closeRange": "[1,9 -> 1,10]", "level": 1, "openRange": "[1,3 -> 1,4]", "range": "[1,3 -> 1,4]"}, {"closeRange": "[1,18 -> 1,19]", "level": 1, "openRange": "[1,11 -> 1,12]", "range": "[1,11 -> 1,12]"}], null]]),
  BracketPairsCase('Basic 2', [["createTextModelWithBrackets", "{ ( []  ) [  { } ] () } []"], ["getBracketPairsInRange", [1, 8, 1, 9]]], [["deepStrictEqual", "EXPECTED", [{"closeRange": "[1,23 -> 1,24]", "level": 0, "openRange": "[1,1 -> 1,2]", "range": "[1,1 -> 1,2]"}, {"closeRange": "[1,9 -> 1,10]", "level": 1, "openRange": "[1,3 -> 1,4]", "range": "[1,3 -> 1,4]"}], null]]),
  BracketPairsCase('Basic Empty', [["createTextModelWithBrackets", "  { ( [] ) [  { } ] () } []"], ["getBracketPairsInRange", [1, 1, 1, 2]]], [["deepStrictEqual", "EXPECTED", [], null]]),
  BracketPairsCase('unmatched closing brackets after position', [["createTextModelWithBrackets", "} text }"], ["hasUnmatchedClosingBracketAfter", [1, 1]], ["hasUnmatchedClosingBracketAfter", [1, 2]], ["hasUnmatchedClosingBracketAfter", [1, 9]], ["hasUnmatchedClosingBracketAfter", [1, 1]]], [["deepStrictEqual", "EXPECTED", [true, true, false, false], null]]),
  BracketPairsCase('unmatched closing bracket query waits for background tokenization', [["createTextModelWithBrackets", ""], ["getFullModelRange"], ["getBracketsInRange", [1, 1, 1, 1]], ["hasUnmatchedClosingBracketAfter", [1, 1]], ["forceTokenization", 1], ["hasUnmatchedClosingBracketAfter", [1, 1]], ["setValue", "x"], ["hasUnmatchedClosingBracketAfter", [1, 1]]], [["deepStrictEqual", "EXPECTED", [false, true, false], null]]),
  BracketPairsCase('unmatched closing brackets are language scoped', [["createTextModelWithBrackets", ""], ["forceTokenization", 1], ["getFullModelRange"], ["getBracketsInRange", [1, 1, 1, 1]], ["hasUnmatchedClosingBracketAfter", [1, 1]], ["hasUnmatchedClosingBracketAfter", [1, 2]]], [["deepStrictEqual", "EXPECTED", [false, true], null]]),
  BracketPairsCase('Basic All', [["createTextModelWithBrackets", " { ( [] ) [  { } ] () } [] "], ["getBracketPairsInRange", [1, 1, 1, 28]]], [["deepStrictEqual", "EXPECTED", [{"closeRange": "[1,23 -> 1,24]", "level": 0, "openRange": "[1,2 -> 1,3]", "range": "[1,2 -> 1,3]"}, {"closeRange": "[1,9 -> 1,10]", "level": 1, "openRange": "[1,4 -> 1,5]", "range": "[1,4 -> 1,5]"}, {"closeRange": "[1,7 -> 1,8]", "level": 2, "openRange": "[1,6 -> 1,7]", "range": "[1,6 -> 1,7]"}, {"closeRange": "[1,18 -> 1,19]", "level": 1, "openRange": "[1,11 -> 1,12]", "range": "[1,11 -> 1,12]"}, {"closeRange": "[1,16 -> 1,17]", "level": 2, "openRange": "[1,14 -> 1,15]", "range": "[1,14 -> 1,15]"}, {"closeRange": "[1,21 -> 1,22]", "level": 1, "openRange": "[1,20 -> 1,21]", "range": "[1,20 -> 1,21]"}, {"closeRange": "[1,26 -> 1,27]", "level": 0, "openRange": "[1,25 -> 1,26]", "range": "[1,25 -> 1,26]"}], null]]),
  BracketPairsCase('getBracketsInRange', [["createTextModelWithBrackets", " { [ ( [ [ (  ) ] ] ) ] } { } "], ["getBracketsInRange", [1, 1, 1, 31]]], [["deepStrictEqual", "EXPECTED", [{"level": 0, "levelEqualBracketType": 0, "range": "[1,2 -> 1,3]"}, {"level": 1, "levelEqualBracketType": 0, "range": "[1,4 -> 1,5]"}, {"level": 2, "levelEqualBracketType": 0, "range": "[1,6 -> 1,7]"}, {"level": 3, "levelEqualBracketType": 1, "range": "[1,8 -> 1,9]"}, {"level": 4, "levelEqualBracketType": 2, "range": "[1,10 -> 1,11]"}, {"level": 5, "levelEqualBracketType": 1, "range": "[1,12 -> 1,13]"}, {"level": 5, "levelEqualBracketType": 1, "range": "[1,15 -> 1,16]"}, {"level": 4, "levelEqualBracketType": 2, "range": "[1,17 -> 1,18]"}, {"level": 3, "levelEqualBracketType": 1, "range": "[1,19 -> 1,20]"}, {"level": 2, "levelEqualBracketType": 0, "range": "[1,21 -> 1,22]"}, {"level": 1, "levelEqualBracketType": 0, "range": "[1,23 -> 1,24]"}, {"level": 0, "levelEqualBracketType": 0, "range": "[1,25 -> 1,26]"}, {"level": 0, "levelEqualBracketType": 0, "range": "[1,27 -> 1,28]"}, {"level": 0, "levelEqualBracketType": 0, "range": "[1,29 -> 1,30]"}], null]]),
  BracketPairsCase('Test Error Brackets', [["createTextModelWithBrackets", " { () ]  "], ["getBracketsInRange", [1, 1, 1, 9]]], [["deepStrictEqual", "EXPECTED", [{"isInvalid": true, "level": 0, "range": "[1,2 -> 1,3]"}, {"isInvalid": false, "level": 1, "range": "[1,4 -> 1,5]"}, {"isInvalid": false, "level": 1, "range": "[1,5 -> 1,6]"}, {"isInvalid": true, "level": 0, "range": "[1,7 -> 1,8]"}], null]]),
  BracketPairsCase('colorizedBracketsVSBrackets', [["createTextModelWithBrackets", " {} [<()>] <{>} "], ["getBracketsInRange", [1, 1, 1, 17]], ["getBracketsInRange", [1, 1, 1, 17]]], [["deepStrictEqual", "EXPECTED", [{"level": 0, "levelEqualBracketType": 0, "range": "[1,2 -> 1,3]"}, {"level": 0, "levelEqualBracketType": 0, "range": "[1,3 -> 1,4]"}, {"level": 0, "levelEqualBracketType": 0, "range": "[1,5 -> 1,6]"}, {"level": 1, "levelEqualBracketType": 0, "range": "[1,7 -> 1,8]"}, {"level": 1, "levelEqualBracketType": 0, "range": "[1,8 -> 1,9]"}, {"level": 0, "levelEqualBracketType": 0, "range": "[1,10 -> 1,11]"}, {"level": 0, "levelEqualBracketType": 0, "range": "[1,13 -> 1,14]"}, {"level": -1, "levelEqualBracketType": 0, "range": "[1,15 -> 1,16]"}], null], ["deepStrictEqual", "EXPECTED", [{"level": 0, "levelEqualBracketType": 0, "range": "[1,2 -> 1,3]"}, {"level": 0, "levelEqualBracketType": 0, "range": "[1,3 -> 1,4]"}, {"level": 0, "levelEqualBracketType": 0, "range": "[1,5 -> 1,6]"}, {"level": 1, "levelEqualBracketType": 0, "range": "[1,6 -> 1,7]"}, {"level": 2, "levelEqualBracketType": 0, "range": "[1,7 -> 1,8]"}, {"level": 2, "levelEqualBracketType": 0, "range": "[1,8 -> 1,9]"}, {"level": 1, "levelEqualBracketType": 0, "range": "[1,9 -> 1,10]"}, {"level": 0, "levelEqualBracketType": 0, "range": "[1,10 -> 1,11]"}, {"level": 0, "levelEqualBracketType": 0, "range": "[1,12 -> 1,13]"}, {"level": 1, "levelEqualBracketType": 0, "range": "[1,13 -> 1,14]"}, {"level": 0, "levelEqualBracketType": 0, "range": "[1,14 -> 1,15]"}, {"level": -1, "levelEqualBracketType": 0, "range": "[1,15 -> 1,16]"}], null]]),
];