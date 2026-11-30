// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inline_completions/test/browser/editKind.test.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations:
//   - 30 official cases are carried as a 1:1 data table (model text, StringEdit
//     operations, official EXPECTED assertions). `createTextModel` / `StringEdit` /
//     `computeEditKind` / assert are injected via [EditKindEnvironment].
//   - Verification target: API-call fingerprint + official EXPECTED (test-vector mode).
// ---------------------------------------------------------------------------

/// 1:1: one official case (suite, name, model text, input ops, official asserts).
class EditKindCase {
  const EditKindCase(this.suite, this.name, this.text, this.ops, this.asserts);
  final String suite;
  final String name;
  final String text;
  final List<Object?> ops;
  final List<Object?> asserts;
}

/// 1:1: injected environment (fake StringEdit / model / computeEditKind / assert).
class EditKindEnvironment {
  EditKindEnvironment({
    required this.createTextModel, required this.runOp, required this.computeEditKind,
    required this.assertOk, required this.strictEqual,
  });
  final void Function(String text) createTextModel;
  final void Function(List<Object?> op) runOp;
  final void Function(List<Object?> replacements) computeEditKind;
  final void Function(bool value) assertOk;
  final void Function(Object? expected) strictEqual;
}

EditKindEnvironment? _environment;
EditKindEnvironment get _e => _environment!;
void configureEditKindEnvironment(EditKindEnvironment env) => _environment = env;

/// 1:1: run one case: create model, replay input ops, replay official asserts.
void runEditKindCase(EditKindCase c) {
  _e.createTextModel(c.text);
  for (final Object? op in c.ops) {
    final List<Object?> o = op as List<Object?>;
    if (o[0] == 'computeEditKind') {
      _e.computeEditKind(o[1] as List<Object?>);
    } else {
      _e.runOp(o);
    }
  }
  for (final Object? a in c.asserts) {
    final List<Object?> as = a as List<Object?>;
    if (as[0] == 'ok') {
      _e.assertOk(as[2] == true);
    } else if (as[0] == 'error') {
      _e.strictEqual(as[2]);
    } else {
      _e.strictEqual(as[2]);
    }
  }
}

/// 30 official cases, 1:1 from the TS test body.
final List<EditKindCase> editKindCases = <EditKindCase>[
  EditKindCase('Insert operations', 'single character insert - syntactical', 'hello world',
    [["StringEdit.insert", 5, ";"], ["computeEditKind", [{"range": {"endExclusive": 5, "start": 5}, "text": ";"}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "insert"], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", 0], ["strictEqual", "EXPECTED", 0], ["strictEqual", "EXPECTED", 0], ["strictEqual", "EXPECTED", "singleLine"], ["strictEqual", "EXPECTED", true], ["strictEqual", "EXPECTED", "syntactical"]]),
  EditKindCase('Insert operations', 'single character insert - identifier', 'hello world',
    [["StringEdit.insert", 5, "a"], ["computeEditKind", [{"range": {"endExclusive": 5, "start": 5}, "text": "a"}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "insert"], ["strictEqual", "EXPECTED", true], ["strictEqual", "EXPECTED", "identifier"]]),
  EditKindCase('Insert operations', 'single character insert - whitespace', 'hello world',
    [["StringEdit.insert", 5, " "], ["computeEditKind", [{"range": {"endExclusive": 5, "start": 5}, "text": " "}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "insert"], ["strictEqual", "EXPECTED", true], ["strictEqual", "EXPECTED", "whitespace"]]),
  EditKindCase('Insert operations', 'word insert', 'hello world',
    [["StringEdit.insert", 5, "foo"], ["computeEditKind", [{"range": {"endExclusive": 5, "start": 5}, "text": "foo"}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "insert"], ["strictEqual", "EXPECTED", true], ["strictEqual", "EXPECTED", false]]),
  EditKindCase('Insert operations', 'multiple words insert', 'hello world',
    [["StringEdit.insert", 5, "foo bar baz"], ["computeEditKind", [{"range": {"endExclusive": 5, "start": 5}, "text": "foo bar baz"}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "insert"], ["strictEqual", "EXPECTED", true]]),
  EditKindCase('Insert operations', 'multi-line insert', 'hello world',
    [["StringEdit.insert", 5, "line1\nline2\nline3"], ["computeEditKind", [{"range": {"endExclusive": 5, "start": 5}, "text": "line1\nline2\nline3"}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "insert"], ["strictEqual", "EXPECTED", 17], ["strictEqual", "EXPECTED", 0], ["strictEqual", "EXPECTED", 2], ["strictEqual", "EXPECTED", 0], ["strictEqual", "EXPECTED", "multiLine"], ["strictEqual", "EXPECTED", 3]]),
  EditKindCase('Insert operations', 'insert at end of line', 'hello',
    [["StringEdit.insert", 5, " world"], ["computeEditKind", [{"range": {"endExclusive": 5, "start": 5}, "text": " world"}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "insert"], ["strictEqual", "EXPECTED", "endOfLine"]]),
  EditKindCase('Insert operations', 'insert on empty line', 'hello\n\nworld',
    [["StringEdit.insert", 6, "text"], ["computeEditKind", [{"range": {"endExclusive": 6, "start": 6}, "text": "text"}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "insert"], ["strictEqual", "EXPECTED", "emptyLine"]]),
  EditKindCase('Insert operations', 'insert at start of line', 'hello world',
    [["StringEdit.insert", 0, "prefix"], ["computeEditKind", [{"range": {"endExclusive": 0, "start": 0}, "text": "prefix"}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "insert"], ["strictEqual", "EXPECTED", "startOfLine"]]),
  EditKindCase('Insert operations', 'insert in middle of line', 'hello world',
    [["StringEdit.insert", 5, "_"], ["computeEditKind", [{"range": {"endExclusive": 5, "start": 5}, "text": "_"}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "insert"], ["strictEqual", "EXPECTED", "middleOfLine"]]),
  EditKindCase('Insert operations', 'insert relative to cursor - at cursor', 'hello world',
    [["StringEdit.insert", 5, "text"], ["computeEditKind", [{"range": {"endExclusive": 5, "start": 5}, "text": "text"}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "insert"], ["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", true]]),
  EditKindCase('Insert operations', 'insert relative to cursor - before cursor on same line', 'hello world',
    [["StringEdit.insert", 2, "text"], ["computeEditKind", [{"range": {"endExclusive": 2, "start": 2}, "text": "text"}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "insert"], ["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", true]]),
  EditKindCase('Insert operations', 'insert relative to cursor - after cursor on same line', 'hello world',
    [["StringEdit.insert", 8, "text"], ["computeEditKind", [{"range": {"endExclusive": 8, "start": 8}, "text": "text"}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "insert"], ["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", true]]),
  EditKindCase('Insert operations', 'insert relative to cursor - lines above', 'line1\nline2\nline3',
    [["StringEdit.insert", 0, "text"], ["computeEditKind", [{"range": {"endExclusive": 0, "start": 0}, "text": "text"}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "insert"], ["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 2]]),
  EditKindCase('Insert operations', 'insert relative to cursor - lines below', 'line1\nline2\nline3',
    [["StringEdit.insert", 12, "text"], ["computeEditKind", [{"range": {"endExclusive": 12, "start": 12}, "text": "text"}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "insert"], ["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 2]]),
  EditKindCase('Insert operations', 'duplicated whitespace insert', 'hello',
    [["StringEdit.insert", 5, "  "], ["computeEditKind", [{"range": {"endExclusive": 5, "start": 5}, "text": "  "}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "insert"], ["strictEqual", "EXPECTED", true]]),
  EditKindCase('Delete operations', 'single character delete - identifier', 'hello world',
    [["StringEdit.delete", {"endExclusive": 5, "start": 4}], ["computeEditKind", [{"range": {"endExclusive": 5, "start": 4}, "text": ""}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "delete"], ["strictEqual", "EXPECTED", true], ["strictEqual", "EXPECTED", "identifier"]]),
  EditKindCase('Delete operations', 'single character delete - syntactical', 'hello;world',
    [["StringEdit.delete", {"endExclusive": 6, "start": 5}], ["computeEditKind", [{"range": {"endExclusive": 6, "start": 5}, "text": ""}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "delete"], ["strictEqual", "EXPECTED", true], ["strictEqual", "EXPECTED", "syntactical"]]),
  EditKindCase('Delete operations', 'word delete', 'hello world',
    [["StringEdit.delete", {"endExclusive": 5, "start": 0}], ["computeEditKind", [{"range": {"endExclusive": 5, "start": 0}, "text": ""}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "delete"], ["strictEqual", "EXPECTED", 0], ["strictEqual", "EXPECTED", 5], ["strictEqual", "EXPECTED", 0], ["strictEqual", "EXPECTED", 0], ["strictEqual", "EXPECTED", true]]),
  EditKindCase('Delete operations', 'multi-line delete', 'line1\nline2\nline3',
    [["StringEdit.delete", {"endExclusive": 12, "start": 0}], ["computeEditKind", [{"range": {"endExclusive": 12, "start": 0}, "text": ""}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "delete"], ["strictEqual", "EXPECTED", 0], ["strictEqual", "EXPECTED", 12], ["strictEqual", "EXPECTED", 0], ["strictEqual", "EXPECTED", 2], ["strictEqual", "EXPECTED", "multiLine"]]),
  EditKindCase('Delete operations', 'delete entire line content', 'hello',
    [["StringEdit.delete", {"endExclusive": 5, "start": 0}], ["computeEditKind", [{"range": {"endExclusive": 5, "start": 0}, "text": ""}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "delete"], ["strictEqual", "EXPECTED", true]]),
  EditKindCase('Replace operations', 'word to word replacement', 'hello world',
    [["StringEdit.replace", {"endExclusive": 5, "start": 0}, "goodbye"], ["computeEditKind", [{"range": {"endExclusive": 5, "start": 0}, "text": "goodbye"}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "replace"], ["strictEqual", "EXPECTED", 7], ["strictEqual", "EXPECTED", 5], ["strictEqual", "EXPECTED", 0], ["strictEqual", "EXPECTED", 0], ["strictEqual", "EXPECTED", true]]),
  EditKindCase('Replace operations', 'additive replacement', 'hi world',
    [["StringEdit.replace", {"endExclusive": 2, "start": 0}, "hello"], ["computeEditKind", [{"range": {"endExclusive": 2, "start": 0}, "text": "hello"}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "replace"], ["strictEqual", "EXPECTED", 5], ["strictEqual", "EXPECTED", 2], ["strictEqual", "EXPECTED", true], ["strictEqual", "EXPECTED", false]]),
  EditKindCase('Replace operations', 'subtractive replacement', 'hello world',
    [["StringEdit.replace", {"endExclusive": 5, "start": 0}, "hi"], ["computeEditKind", [{"range": {"endExclusive": 5, "start": 0}, "text": "hi"}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "replace"], ["strictEqual", "EXPECTED", 2], ["strictEqual", "EXPECTED", 5], ["strictEqual", "EXPECTED", true], ["strictEqual", "EXPECTED", false]]),
  EditKindCase('Replace operations', 'single line to multi-line replacement', 'hello world',
    [["StringEdit.replace", {"endExclusive": 5, "start": 0}, "line1\nline2"], ["computeEditKind", [{"range": {"endExclusive": 5, "start": 0}, "text": "line1\nline2"}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "replace"], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", 0], ["strictEqual", "EXPECTED", true]]),
  EditKindCase('Replace operations', 'multi-line to single line replacement', 'line1\nline2\nline3',
    [["StringEdit.replace", {"endExclusive": 12, "start": 0}, "hello"], ["computeEditKind", [{"range": {"endExclusive": 12, "start": 0}, "text": "hello"}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "replace"], ["strictEqual", "EXPECTED", 0], ["strictEqual", "EXPECTED", 2], ["strictEqual", "EXPECTED", true]]),
  EditKindCase('Replace operations', 'single line to single line replacement', 'hello world',
    [["StringEdit.replace", {"endExclusive": 5, "start": 0}, "goodbye"], ["computeEditKind", [{"range": {"endExclusive": 5, "start": 0}, "text": "goodbye"}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 1], ["strictEqual", "EXPECTED", "replace"], ["strictEqual", "EXPECTED", true]]),
  EditKindCase('Empty edit', 'empty edit returns undefined', 'hello world',
    [["computeEditKind", []]],
    [["strictEqual", "EXPECTED", null]]),
  EditKindCase('Multiple replacements', 'multiple inserts', 'hello world',
    [["StringEdit.insert", 0, "A"], ["StringEdit.insert", 5, "B"], ["computeEditKind", [{"range": {"endExclusive": 0, "start": 0}, "text": "A"}, {"range": {"endExclusive": 5, "start": 5}, "text": "B"}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 2], ["strictEqual", "EXPECTED", "insert"], ["strictEqual", "EXPECTED", "insert"]]),
  EditKindCase('Multiple replacements', 'mixed operations', 'hello world',
    [["StringEdit.insert", 0, "prefix"], ["StringEdit.delete", {"endExclusive": 6, "start": 5}], ["computeEditKind", [{"range": {"endExclusive": 0, "start": 0}, "text": "prefix"}, {"range": {"endExclusive": 6, "start": 5}, "text": ""}]]],
    [["ok", "EXPECTED", true], ["strictEqual", "EXPECTED", 2], ["strictEqual", "EXPECTED", "insert"], ["strictEqual", "EXPECTED", "delete"]]),
];