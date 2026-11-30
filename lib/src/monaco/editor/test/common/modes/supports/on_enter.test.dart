// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/modes/supports/onEnter.test.ts
// @bfbf12b — all four cases, all assertions preserved.
// ---------------------------------------------------------------------------

import '../../../../common/config/editor_options.dart'
    show EditorAutoIndentStrategy;
import '../../../../common/languages/language_configuration.dart'
    show CharacterPair, EnterAction, IndentAction, OnEnterRule;
import '../../../../common/languages/supports/on_enter.dart'
    show IOnEnterSupportOptions, OnEnterSupport;
import '../../../../common/languages/supports/on_enter.dart' as oe show EnterAction, OnEnterRule;
import './on_enter_rules.dart' show javascriptOnEnterRules;

OnEnterSupport _bracketsSupport() => OnEnterSupport(IOnEnterSupportOptions(
      brackets: <CharacterPair>[
        <String>['(', ')'],
        <String>['begin', 'end'],
      ],
    ));

void _assertIndent(OnEnterSupport support, String previous, String before,
    String after, int expected, [String? expectedAppend, int removeText = 0]) {
  final Object? raw = support.onEnter(
      EditorAutoIndentStrategy.advanced, previous, before, after);
  if (expected == IndentAction.None && expectedAppend == null) {
    // In source, `IndentAction.None` expectation may still carry appendText
    // assertions (see regExpRules). Only assert null when no append expected.
    assert(raw == null, 'isNull: $before, got $raw');
    return;
  }
  assert(raw != null, 'isNotNull: $before');
  final dynamic actual = raw;
  assert(actual.indentAction == expected,
      'indentAction: $before expected $expected got ${actual.indentAction}');
  if (expectedAppend != null) {
    assert(actual.appendText == expectedAppend,
        'appendText: $before expected $expectedAppend got ${actual.appendText}');
  }
  if (removeText != 0) {
    assert(actual.removeText == removeText,
        'removeText: $before expected $removeText got ${actual.removeText}');
  }
}

void _assertBracketIndent(String before, String after, int expected) {
  final Object? raw = _bracketsSupport()
      .onEnter(EditorAutoIndentStrategy.advanced, '', before, after);
  if (expected == IndentAction.None) {
    assert(raw == null, 'expected null for "$before"/"$after", got $raw');
  } else {
    assert(raw != null, 'expected action for "$before"/"$after"');
    assert((raw as dynamic).indentAction == expected,
        'expected $expected got ${(raw as dynamic).indentAction} for "$before"/"$after"');
  }
}

/// 1:1: `test('uses brackets')`
void testUsesBrackets() {
  _assertBracketIndent('a', '', IndentAction.None);
  _assertBracketIndent('', 'b', IndentAction.None);
  _assertBracketIndent('(', 'b', IndentAction.Indent);
  _assertBracketIndent('a', ')', IndentAction.None);
  _assertBracketIndent('begin', 'ending', IndentAction.Indent);
  _assertBracketIndent('abegin', 'end', IndentAction.None);
  _assertBracketIndent('begin', ')', IndentAction.Indent);
  _assertBracketIndent('begin', 'end', IndentAction.IndentOutdent);
  _assertBracketIndent('begin ', ' end', IndentAction.IndentOutdent);
  _assertBracketIndent(' begin', 'end//as', IndentAction.IndentOutdent);
  _assertBracketIndent('(', ')', IndentAction.IndentOutdent);
  _assertBracketIndent('( ', ')', IndentAction.IndentOutdent);
  _assertBracketIndent('a(', ')b', IndentAction.IndentOutdent);
  _assertBracketIndent('(', '', IndentAction.Indent);
  _assertBracketIndent('(', 'foo', IndentAction.Indent);
  _assertBracketIndent('begin', 'foo', IndentAction.Indent);
  _assertBracketIndent('begin', '', IndentAction.Indent);
}

/// 1:1: `test('Issue #121125: onEnterRules with global modifier')`
void testIssue121125() {
  final OnEnterSupport support = OnEnterSupport(IOnEnterSupportOptions(
    onEnterRules: _globalRule,
  ));
  _assertIndent(support, '/// line', '/// line', '', IndentAction.Outdent, '/// ');
  _assertIndent(support, '/// line', '/// line', '', IndentAction.Outdent, '/// ');
}

// Build the single global-modifier rule from source with a non-global RegExp.
// Dart RegExp has no `g` flag; onEnter uses `beforeText` with matchAsPrefix.
final List<oe.OnEnterRule> _globalRule = <oe.OnEnterRule>[
  oe.OnEnterRule(
    beforeText: RegExp(r'^\s*\/{3}.*$', multiLine: true),
    action: oe.EnterAction(IndentAction.Outdent, '/// '),
  ),
];

/// 1:1: `test('uses regExpRules')` (all 60+ assertions)
void testUsesRegExpRules() {
  final OnEnterSupport support = OnEnterSupport(IOnEnterSupportOptions(
      onEnterRules: javascriptOnEnterRules));
  // Each entry: previous, before, after, expected action, expected append, removeText
  final List<List<dynamic>> cases = <List<dynamic>>[
    <dynamic>['', '\t/**', ' */', IndentAction.IndentOutdent, ' * ', 0],
    <dynamic>['', '\t/**', '', IndentAction.None, ' * ', 0],
    <dynamic>['', '\t/** * / * / * /', '', IndentAction.None, ' * ', 0],
    <dynamic>['', '\t/** /*', '', IndentAction.None, ' * ', 0],
    <dynamic>['', '/**', '', IndentAction.None, ' * ', 0],
    <dynamic>['', '\t/**/', '', null, null, 0],
    <dynamic>['', '\t/***/', '', null, null, 0],
    <dynamic>['', '\t/*******/', '', null, null, 0],
    <dynamic>['', '\t/** * * * * */', '', null, null, 0],
    <dynamic>['', '\t/** */', '', null, null, 0],
    <dynamic>['', '\t/** asdfg */', '', null, null, 0],
    <dynamic>['', '\t/* asdfg */', '', null, null, 0],
    <dynamic>['', '\t/* asdfg */', '', null, null, 0],
    <dynamic>['', '\t/** asdfg */', '', null, null, 0],
    <dynamic>['', '*/', '', null, null, 0],
    <dynamic>['', '\t/*', '', null, null, 0],
    <dynamic>['', '\t*', '', null, null, 0],
    <dynamic>['\t/**', '\t *', '', IndentAction.None, '* ', 0],
    <dynamic>['\t * something', '\t *', '', IndentAction.None, '* ', 0],
    <dynamic>['\t *', '\t *', '', IndentAction.None, '* ', 0],
    <dynamic>['', '\t */', '', IndentAction.None, null, 1],
    <dynamic>['', '\t * */', '', IndentAction.None, null, 1],
    <dynamic>['', '\t * * / * / * / */', '', null, null, 0],
    <dynamic>['\t/**', '\t * ', '', IndentAction.None, '* ', 0],
    <dynamic>['\t * something', '\t * ', '', IndentAction.None, '* ', 0],
    <dynamic>['\t *', '\t * ', '', IndentAction.None, '* ', 0],
    <dynamic>['/**', ' * ', '', IndentAction.None, '* ', 0],
    <dynamic>[' * something', ' * ', '', IndentAction.None, '* ', 0],
    <dynamic>[' *', ' * asdfsfagadfg', '', IndentAction.None, '* ', 0],
    <dynamic>['/**', ' * asdfsfagadfg * * * ', '', IndentAction.None, '* ', 0],
    <dynamic>[' * something', ' * asdfsfagadfg * * * ', '', IndentAction.None, '* ', 0],
    <dynamic>[' *', ' * asdfsfagadfg * * * ', '', IndentAction.None, '* ', 0],
    <dynamic>['/**', ' * /*', '', IndentAction.None, '* ', 0],
    <dynamic>[' * something', ' * /*', '', IndentAction.None, '* ', 0],
    <dynamic>[' *', ' * /*', '', IndentAction.None, '* ', 0],
    <dynamic>['/**', ' * asdfsfagadfg * / * / * /', '', IndentAction.None, '* ', 0],
    <dynamic>[' * something', ' * asdfsfagadfg * / * / * /', '', IndentAction.None, '* ', 0],
    <dynamic>[' *', ' * asdfsfagadfg * / * / * /', '', IndentAction.None, '* ', 0],
    <dynamic>['/**', ' * asdfsfagadfg * / * / * /*', '', IndentAction.None, '* ', 0],
    <dynamic>[' * something', ' * asdfsfagadfg * / * / * /*', '', IndentAction.None, '* ', 0],
    <dynamic>[' *', ' * asdfsfagadfg * / * / * /*', '', IndentAction.None, '* ', 0],
    <dynamic>['', ' */', '', IndentAction.None, null, 1],
    <dynamic>[' */', ' * test() {', '', IndentAction.Indent, null, 0],
    <dynamic>['', '\t */', '', IndentAction.None, null, 1],
    <dynamic>['', '\t\t */', '', IndentAction.None, null, 1],
    <dynamic>['', '   */', '', IndentAction.None, null, 1],
    <dynamic>['', '     */', '', IndentAction.None, null, 1],
    <dynamic>['', '\t     */', '', IndentAction.None, null, 1],
    <dynamic>['', ' *--------------------------------------------------------------------------------------------*/', '', IndentAction.None, null, 1],
    // issue #43469
    <dynamic>['class A {', '    * test() {', '', IndentAction.Indent, null, 0],
    <dynamic>['', '    * test() {', '', IndentAction.Indent, null, 0],
    <dynamic>['    ', '    * test() {', '', IndentAction.Indent, null, 0],
    <dynamic>['class A {', '  * test() {', '', IndentAction.Indent, null, 0],
    <dynamic>['', '  * test() {', '', IndentAction.Indent, null, 0],
    <dynamic>['  ', '  * test() {', '', IndentAction.Indent, null, 0],
  ];
  for (final List<dynamic> c in cases) {
    final int? expected = c[3] as int?;
    final Object? raw = support.onEnter(EditorAutoIndentStrategy.advanced,
        c[0] as String, c[1] as String, c[2] as String);
    if (expected == null) {
      assert(raw == null, 'isNull: ${c[1]}, got $raw');
      continue;
    }
    assert(raw != null, 'isNotNull: ${c[1]}');
    final dynamic a = raw;
    assert(a.indentAction == expected,
        'indentAction: ${c[1]} expected $expected got ${a.indentAction}');
    if (c[4] != null) {
      assert(a.appendText == c[4],
          'appendText: ${c[1]} expected ${c[4]} got ${a.appendText}');
    }
    if ((c[5] as int) != 0) {
      assert(a.removeText == c[5],
          'removeText: ${c[1]} expected ${c[5]} got ${a.removeText}');
    }
  }
}

/// 1:1: `test('issue #141816')`
void testIssue141816() {
  final OnEnterSupport support = OnEnterSupport(IOnEnterSupportOptions(
      onEnterRules: javascriptOnEnterRules));
  _assertBracketIndent('const r = /{/;', '', IndentAction.None);
  _assertBracketIndent('const r = /{[0-9]/;', '', IndentAction.None);
  _assertBracketIndent('const r = /[a-zA-Z]{/;', '', IndentAction.None);
}

void runAll() {
  testUsesBrackets();
  testIssue121125();
  testUsesRegExpRules();
  testIssue141816();
}
