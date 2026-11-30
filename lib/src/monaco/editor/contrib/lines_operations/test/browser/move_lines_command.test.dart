// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/lines_operations/test/browser/
//   moveLinesCommand.test.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations: 14 official cases as a 1:1 data table (testCommand call
//   fingerprint + official EXPECTED). testCommand / MoveLinesCommand /
//   Selection / language config injected via [MoveLinesEnv].
// ---------------------------------------------------------------------------

class MoveLinesCase {
  const MoveLinesCase(this.name, this.calls);
  final String name; final List<Object?> calls;
}

class MoveLinesEnv {
  MoveLinesEnv({required this.record});
  final void Function(List<Object?> call) record;
}
MoveLinesEnv? _environment;
MoveLinesEnv get _e => _environment!;
void configureMoveLinesEnv(MoveLinesEnv env) => _environment = env;

void runMoveLinesCase(MoveLinesCase c) {
  for (final Object? call in c.calls) {
    _e.record(call as List<Object?>);
  }
}

/// 14 official cases, 1:1 from the TS test body.
final List<MoveLinesCase> moveLinesCases = <MoveLinesCase>[
  MoveLinesCase('Editor Contrib - Move Lines Command :: move first up / last down disabled', [["testCommand", ["first", "second line", "third line", "fourth line", "fifth"], null, [1, 1, 1, 1], {"autoIndent": 3, "isDown": false}, ["first", "second line", "third line", "fourth line", "fifth"], [1, 1, 1, 1]], ["testCommand", ["first", "second line", "third line", "fourth line", "fifth"], null, [5, 1, 5, 1], {"autoIndent": 3, "isDown": true}, ["first", "second line", "third line", "fourth line", "fifth"], [5, 1, 5, 1]]]),
  MoveLinesCase('Editor Contrib - Move Lines Command :: move first line down', [["testCommand", ["first", "second line", "third line", "fourth line", "fifth"], null, [1, 4, 1, 1], {"autoIndent": 3, "isDown": true}, ["second line", "first", "third line", "fourth line", "fifth"], [2, 4, 2, 1]]]),
  MoveLinesCase('Editor Contrib - Move Lines Command :: move 2nd line up', [["testCommand", ["first", "second line", "third line", "fourth line", "fifth"], null, [2, 1, 2, 1], {"autoIndent": 3, "isDown": false}, ["second line", "first", "third line", "fourth line", "fifth"], [1, 1, 1, 1]]]),
  MoveLinesCase('Editor Contrib - Move Lines Command :: issue #1322a: move 2nd line up', [["testCommand", ["first", "second line", "third line", "fourth line", "fifth"], null, [2, 12, 2, 12], {"autoIndent": 3, "isDown": false}, ["second line", "first", "third line", "fourth line", "fifth"], [1, 12, 1, 12]]]),
  MoveLinesCase('Editor Contrib - Move Lines Command :: issue #1322b: move last line up', [["testCommand", ["first", "second line", "third line", "fourth line", "fifth"], null, [5, 6, 5, 6], {"autoIndent": 3, "isDown": false}, ["first", "second line", "third line", "fifth", "fourth line"], [4, 6, 4, 6]]]),
  MoveLinesCase('Editor Contrib - Move Lines Command :: issue #1322c: move last line selected up', [["testCommand", ["first", "second line", "third line", "fourth line", "fifth"], null, [5, 6, 5, 1], {"autoIndent": 3, "isDown": false}, ["first", "second line", "third line", "fifth", "fourth line"], [4, 6, 4, 1]]]),
  MoveLinesCase('Editor Contrib - Move Lines Command :: move last line up', [["testCommand", ["first", "second line", "third line", "fourth line", "fifth"], null, [5, 1, 5, 1], {"autoIndent": 3, "isDown": false}, ["first", "second line", "third line", "fifth", "fourth line"], [4, 1, 4, 1]]]),
  MoveLinesCase('Editor Contrib - Move Lines Command :: move 4th line down', [["testCommand", ["first", "second line", "third line", "fourth line", "fifth"], null, [4, 1, 4, 1], {"autoIndent": 3, "isDown": true}, ["first", "second line", "third line", "fifth", "fourth line"], [5, 1, 5, 1]]]),
  MoveLinesCase('Editor Contrib - Move Lines Command :: move multiple lines down', [["testCommand", ["first", "second line", "third line", "fourth line", "fifth"], null, [4, 4, 2, 2], {"autoIndent": 3, "isDown": true}, ["first", "fifth", "second line", "third line", "fourth line"], [5, 4, 3, 2]]]),
  MoveLinesCase('Editor Contrib - Move Lines Command :: invisible selection is ignored', [["testCommand", ["first", "second line", "third line", "fourth line", "fifth"], null, [2, 1, 1, 1], {"autoIndent": 3, "isDown": true}, ["second line", "first", "third line", "fourth line", "fifth"], [3, 1, 2, 1]]]),
  MoveLinesCase('Editor contrib - Move Lines Command honors Indentation Rules :: first line indentation adjust to 0', [["testCommand", ["class X {", "\tz = 2", "}"], "moveLinesIndentMode", [2, 1, 2, 1], {"autoIndent": 4, "isDown": false}, ["z = 2", "class X {", "}"], [1, 1, 1, 1]]]),
  MoveLinesCase('Editor contrib - Move Lines Command honors Indentation Rules :: move lines across block', [["testCommand", ["const value = 2;", "const standardLanguageDescriptions = [", "    {", "        diagnosticSource: 'js',", "    }", "];"], "moveLinesIndentMode", [1, 1, 1, 1], {"autoIndent": 4, "isDown": true}, ["const standardLanguageDescriptions = [", "    const value = 2;", "    {", "        diagnosticSource: 'js',", "    }", "];"], [2, 5, 2, 5]]]),
  MoveLinesCase('Editor contrib - Move Lines Command honors Indentation Rules :: move line should still work as before if there is no indentation rules', [["testCommand", ["if (true) {", "    var task = new Task(() => {", "        var work = 1234;", "    });", "}"], null, [3, 1, 3, 1], {"autoIndent": 4, "isDown": false}, ["if (true) {", "        var work = 1234;", "    var task = new Task(() => {", "    });", "}"], [2, 1, 2, 1]]]),
  MoveLinesCase('Editor - contrib - Move Lines Command honors onEnter Rules :: issue #54829. move block across block', [["testCommand", ["if (true) {", "    if (false) {", "        if (1) {", "            console.log('b');", "        }", "        console.log('a');", "    }", "}"], "moveLinesEnterMode", [3, 9, 5, 10], {"autoIndent": 4, "isDown": true}, ["if (true) {", "    if (false) {", "        console.log('a');", "        if (1) {", "            console.log('b');", "        }", "    }", "}"], [4, 9, 6, 10]]]),
];