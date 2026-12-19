// Upstream: `src/vs/editor/test/common/modes/supports/onEnter.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart target: `lib/src/monaco/controller/move_lines_indent.dart`
// (`MoveLinesIndentSupport.onEnterSupport`, the port of
// `src/vs/editor/common/languages/supports/onEnter.ts` — the file header names
// that upstream source: "`common/languages/supports/onEnter.ts`
// (`OnEnterSupport`)").
//
// Every case below is copied verbatim from the upstream `testIndentAction(...)`
// argument lists; upstream's two-branch helper (`IndentAction.None` =>
// `assert.strictEqual(actual, null)`, otherwise
// `assert.strictEqual(actual!.indentAction, expected)`) is mirrored by the
// three helpers at the bottom of this file.
//
// Observation-surface mapping (documented, because it is not 1:1):
//  * Upstream `new OnEnterSupport({ brackets })` -> the Dart support object plus
//    its `onEnterSupport(brackets: ...)` argument (null = "key not supplied", so
//    the `(`/`{`/`[` defaults apply exactly like upstream's
//    `opts.brackets = opts.brackets || [...]`).
//  * Upstream `support.onEnter(EditorAutoIndentStrategy.Advanced, ...)` ->
//    the `autoIndent: MonacoAutoIndent.advanced` constructor argument (same
//    position in the same ladder).
//  * Upstream returns `EnterAction | null` (`{ indentAction, appendText,
//    removeText }`); lib returns `(action, appendText, removeText)`. The
//    observable mapping is 1:1:
//      null                                   <-> null
//      { indentAction: IndentAction.None }     <-> action == OnEnterAction.none
//      { indentAction: IndentAction.Indent }   <-> action == OnEnterAction.indent
//      { indentAction: IndentAction.IndentOutdent }
//                                              <-> action == OnEnterAction.indentOutdent
//      { indentAction: IndentAction.Outdent }  <-> action == OnEnterAction.outdent
//  * Upstream `CharacterPair` is the tuple `['(', ')']`; lib is
//    `CharacterPair('(', ')')`.
//
// Ported: 2 of the 4 upstream `test(...)` cases (`uses brackets`,
// `Issue #121125: onEnterRules with global modifier`). The other two
// (`uses regExpRules`, `issue #141816`) are `skip:`ped: both construct
// `new OnEnterSupport({ onEnterRules: javascriptOnEnterRules })` from the
// upstream fixture `common/modes/supports/onEnterRules.js`, which does not
// exist in this port (README documented gap), and their rows assert
// `removeText` / `appendText` inside those JS block-comment rules.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/move_lines_indent.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';

import 'on_enter_rules_fixture.dart';

/// Upstream `const sup = new OnEnterSupport({ brackets })` plus
/// `sup.onEnter(EditorAutoIndentStrategy.Advanced, '', beforeText, afterText)`.
///
/// `previousLineText` is `''` for the `uses brackets` suite, matching upstream.
({OnEnterAction action, String? appendText, int? removeText})? _onEnter(
  String beforeText,
  String afterText, {
  List<CharacterPair>? brackets,
  List<OnEnterRule> onEnterRules = const <OnEnterRule>[],
  String previousLineText = '',
}) {
  final MoveLinesIndentSupport support = MoveLinesIndentSupport(
    configuration: LanguageConfiguration(onEnterRules: onEnterRules),
    autoIndent: MonacoAutoIndent.advanced,
    tabSize: 4,
    insertSpaces: true,
    lineCount: 1,
    lineContent: (int lineNumber) => '',
  );
  return support.onEnterSupport(
    previousLineText: previousLineText,
    beforeEnterText: beforeText,
    afterEnterText: afterText,
    brackets: brackets,
  );
}

/// Upstream `testIndentAction(before, after, IndentAction.None)`:
/// `assert.strictEqual(actual, null)`.
void _expectNone(String before, String after) => expect(
      _onEnter(before, after, brackets: _brackets),
      isNull,
      reason: 'isNull:$before',
    );

/// Upstream `testIndentAction(before, after, IndentAction.Indent)`:
/// `assert.strictEqual(actual!.indentAction, IndentAction.Indent)`.
void _expectIndent(String before, String after) {
  final ({OnEnterAction action, String? appendText, int? removeText})? actual =
      _onEnter(before, after, brackets: _brackets);
  expect(actual != null, isTrue, reason: 'isNotNull:$before');
  expect(actual!.action, OnEnterAction.indent, reason: 'indentAction:$before');
}

/// Upstream `testIndentAction(before, after, IndentAction.IndentOutdent)`:
/// `assert.strictEqual(actual!.indentAction, IndentAction.IndentOutdent)`.
void _expectIndentOutdent(String before, String after) {
  final ({OnEnterAction action, String? appendText, int? removeText})? actual =
      _onEnter(before, after, brackets: _brackets);
  expect(actual != null, isTrue, reason: 'isNotNull:$before');
  expect(actual!.action, OnEnterAction.indentOutdent,
      reason: 'indentAction:$before');
}

/// Upstream `const brackets: CharacterPair[] = [['(', ')'], ['begin', 'end']]`.
const List<CharacterPair> _brackets = <CharacterPair>[
  CharacterPair('(', ')'),
  CharacterPair('begin', 'end'),
];

/// Upstream `testIndentAction(previousLineText, beforeText, afterText, expected
/// IndentAction | null, expectedAppendText | null, removeText = 0)`: the
/// `javascriptOnEnterRules` rows (`onEnterRules.ts`) driven through the port's
/// `OnEnterSupport`.
void _expectRule(
  String previousLineText,
  String beforeText,
  String afterText,
  OnEnterAction? action, {
  String? appendText,
  int removeText = 0,
}) {
  final ({OnEnterAction action, String? appendText, int? removeText})? actual =
      _onEnter(
    beforeText,
    afterText,
    previousLineText: previousLineText,
    onEnterRules: javascriptOnEnterRules,
  );
  if (action == null) {
    expect(actual, isNull, reason: 'isNull:$beforeText');
    return;
  }
  expect(actual != null, isTrue, reason: 'isNotNull:$beforeText');
  expect(actual!.action, action, reason: 'indentAction:$beforeText');
  if (appendText != null) {
    expect(actual.appendText, appendText, reason: 'appendText:$beforeText');
  }
  if (removeText != 0) {
    expect(actual.removeText, removeText, reason: 'removeText:$beforeText');
  }
}

void main() {
  // ---------------------------------------------------------------------------
  // Upstream: suite('OnEnter')
  // ---------------------------------------------------------------------------

  test('uses brackets', () {
    _expectNone('a', '');
    _expectNone('', 'b');
    _expectIndent('(', 'b');
    _expectNone('a', ')');
    _expectIndent('begin', 'ending');
    _expectNone('abegin', 'end');
    _expectIndent('begin', ')');
    _expectIndentOutdent('begin', 'end');
    _expectIndentOutdent('begin ', ' end');
    _expectIndentOutdent(' begin', 'end//as');
    _expectIndentOutdent('(', ')');
    _expectIndentOutdent('( ', ')');
    _expectIndentOutdent('a(', ')b');

    _expectIndent('(', '');
    _expectIndent('(', 'foo');
    _expectIndent('begin', 'foo');
    _expectIndent('begin', '');
  });

  test('Issue #121125: onEnterRules with global modifier', () {
    // Upstream:
    //   new OnEnterSupport({
    //     onEnterRules: [{
    //       action: { appendText: '/// ', indentAction: IndentAction.Outdent },
    //       beforeText: /^\s*\/{3}.*$/gm
    //     }]
    //   });
    // lib `OnEnterRule.afterPattern` is upstream `OnEnterRule.beforeText` (per
    // the field's doc comment) and `beforePattern: ''` is "no pattern" (always
    // matches), matching the absent `afterText`/`previousLineText`.
    const List<OnEnterRule> onEnterRules = <OnEnterRule>[
      OnEnterRule(
        action: OnEnterAction.outdent,
        appendText: '/// ',
        removeText: 0,
        afterPattern: r'^\s*\/{3}.*$',
        beforePattern: '',
      ),
    ];

    // testIndentAction(previousLineText, beforeText, afterText, expected...):
    //   ('/// line', '/// line', '', IndentAction.Outdent, '/// ')
    for (int i = 0; i < 2; i++) {
      final ({OnEnterAction action, String? appendText, int? removeText})? actual =
          _onEnter(
        '/// line',
        '',
        brackets: null,
        previousLineText: '/// line',
        onEnterRules: onEnterRules,
      );
      expect(actual != null, isTrue, reason: 'isNotNull: /// line');
      expect(actual!.action, OnEnterAction.outdent,
          reason: 'indentAction: /// line');
      expect(actual.appendText, '/// ', reason: 'appendText: /// line');
    }
  });

  test('uses regExpRules', () {
    _expectRule('', '\t/**', ' */', OnEnterAction.indentOutdent, appendText: ' * ');
    _expectRule('', '\t/**', '', OnEnterAction.none, appendText: ' * ');
    _expectRule('', '\t/** * / * / * /', '', OnEnterAction.none, appendText: ' * ');
    _expectRule('', '\t/** /*', '', OnEnterAction.none, appendText: ' * ');
    _expectRule('', '/**', '', OnEnterAction.none, appendText: ' * ');
    _expectRule('', '\t/**/', '', null);
    _expectRule('', '\t/***/', '', null);
    _expectRule('', '\t/*******/', '', null);
    _expectRule('', '\t/** * * * * */', '', null);
    _expectRule('', '\t/** */', '', null);
    _expectRule('', '\t/** asdfg */', '', null);
    _expectRule('', '\t/* asdfg */', '', null);
    _expectRule('', '\t/* asdfg */', '', null);
    _expectRule('', '\t/** asdfg */', '', null);
    _expectRule('', '*/', '', null);
    _expectRule('', '\t/*', '', null);
    _expectRule('', '\t*', '', null);
    _expectRule('\t/**', '\t *', '', OnEnterAction.none, appendText: '* ');
    _expectRule('\t * something', '\t *', '', OnEnterAction.none, appendText: '* ');
    _expectRule('\t *', '\t *', '', OnEnterAction.none, appendText: '* ');
    _expectRule('', '\t */', '', OnEnterAction.none, removeText: 1);
    _expectRule('', '\t * */', '', OnEnterAction.none, removeText: 1);
    _expectRule('', '\t * * / * / * / */', '', null);
    _expectRule('\t/**', '\t * ', '', OnEnterAction.none, appendText: '* ');
    _expectRule('\t * something', '\t * ', '', OnEnterAction.none, appendText: '* ');
    _expectRule('\t *', '\t * ', '', OnEnterAction.none, appendText: '* ');
    _expectRule('/**', ' * ', '', OnEnterAction.none, appendText: '* ');
    _expectRule(' * something', ' * ', '', OnEnterAction.none, appendText: '* ');
    _expectRule(' *', ' * asdfsfagadfg', '', OnEnterAction.none, appendText: '* ');
    _expectRule('/**', ' * asdfsfagadfg * * * ', '', OnEnterAction.none, appendText: '* ');
    _expectRule(' * something', ' * asdfsfagadfg * * * ', '', OnEnterAction.none, appendText: '* ');
    _expectRule(' *', ' * asdfsfagadfg * * * ', '', OnEnterAction.none, appendText: '* ');
    _expectRule('/**', ' * /*', '', OnEnterAction.none, appendText: '* ');
    _expectRule(' * something', ' * /*', '', OnEnterAction.none, appendText: '* ');
    _expectRule(' *', ' * /*', '', OnEnterAction.none, appendText: '* ');
    _expectRule('/**', ' * asdfsfagadfg * / * / * /', '', OnEnterAction.none, appendText: '* ');
    _expectRule(' * something', ' * asdfsfagadfg * / * / * /', '', OnEnterAction.none, appendText: '* ');
    _expectRule(' *', ' * asdfsfagadfg * / * / * /', '', OnEnterAction.none, appendText: '* ');
    _expectRule('/**', ' * asdfsfagadfg * / * / * /*', '', OnEnterAction.none, appendText: '* ');
    _expectRule(' * something', ' * asdfsfagadfg * / * / * /*', '', OnEnterAction.none, appendText: '* ');
    _expectRule(' *', ' * asdfsfagadfg * / * / * /*', '', OnEnterAction.none, appendText: '* ');
    _expectRule('', ' */', '', OnEnterAction.none, removeText: 1);
    _expectRule(' */', ' * test() {', '', OnEnterAction.indent);
    _expectRule('', '\t */', '', OnEnterAction.none, removeText: 1);
    _expectRule('', '\t\t */', '', OnEnterAction.none, removeText: 1);
    _expectRule('', '   */', '', OnEnterAction.none, removeText: 1);
    _expectRule('', '     */', '', OnEnterAction.none, removeText: 1);
    _expectRule('', '\t     */', '', OnEnterAction.none, removeText: 1);
    _expectRule('', ' *--------------------------------------------------------------------------------------------*/', '', OnEnterAction.none, removeText: 1);
    _expectRule('class A {', '    * test() {', '', OnEnterAction.indent);
    _expectRule('', '    * test() {', '', OnEnterAction.indent);
    _expectRule('    ', '    * test() {', '', OnEnterAction.indent);
    _expectRule('class A {', '  * test() {', '', OnEnterAction.indent);
    _expectRule('', '  * test() {', '', OnEnterAction.indent);
    _expectRule('  ', '  * test() {', '', OnEnterAction.indent);
  });

  test('issue #141816', () {
    // Upstream's `testIndentAction` in *this* case maps the expected
    // `IndentAction.None` to `assert.strictEqual(actual, null)`: a regex
    // literal holding `{` must not trigger the `{`-block rule, so "no action"
    // here means "no rule matched" (`null`), unlike the `uses regExpRules`
    // helper where `IndentAction.None` asserts a matching rule with no indent.
    _expectRule('', 'const r = /{/;', '', null);
    _expectRule('', 'const r = /{[0-9]/;', '', null);
    _expectRule('', 'const r = /[a-zA-Z]{/;', '', null);
  });
}
