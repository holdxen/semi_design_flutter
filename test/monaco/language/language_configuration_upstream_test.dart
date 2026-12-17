// Upstream-derived checks for the JavaScript/TypeScript language
// configuration (MON-F-02-adjacent editing behaviour).
//
// Source: VS Code `extensions/typescript-basics/language-configuration.json`
// (shared with the JavaScript configuration), commit `bfbf12b35b9`:
//   * `"decreaseIndentPattern": "^\\s*[\\}\\]\\)].*$"`
//   * `"brackets": [["${", "}"], ["{", "}"], ["[", "]"], ["(", ")"]]`
//   * `"autoClosingPairs"` starts with the same four pairs, then quotes and
//     the backtick.
//
// These assertions pin the configuration the editing commands consume; a
// regression here silently breaks auto-indent/reindent for JS/TS (`_matchesPattern`
// silently ignores an invalid regex, so the test checks the pattern compiles
// and matches the upstream examples).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';

void main() {
  final LanguageConfiguration? js = defaultLanguageConfigurations.get(
    'javascript',
  );
  final LanguageConfiguration? ts = defaultLanguageConfigurations.get(
    'typescript',
  );

  test('javascript/typescript resolve to the same upstream configuration', () {
    expect(js, isNotNull);
    expect(ts, isNotNull);
    expect(identical(js, ts), isTrue);
  });

  test('brackets match the upstream template + brace + bracket + paren list', () {
    final List<String> opens = js!
        .brackets
        .map((CharacterPair pair) => pair.open)
        .toList();
    expect(opens, <String>[r'${', '{', '[', '(']);
    expect(
      js.brackets.map((CharacterPair pair) => pair.close).toList(),
      <String>['}', '}', ']', ')'],
    );
  });

  test('autoClosingPairs start with the bracket pairs, then quotes', () {
    final List<String> opens = js!
        .autoClosingPairs
        .map((CharacterPair pair) => pair.open)
        .toList();
    expect(opens, <String>[r'${', '{', '[', '(', "'", '"', '`']);
  });

  test('decreaseIndentPattern equals the upstream pattern and compiles', () {
    final String pattern = js!.indentationRules!.decreaseIndentPattern;
    expect(pattern, r'^\s*[}\]\)].*$');
    final RegExp regex = RegExp(pattern);
    // Upstream semantics: a closing `}`, `]` or `)` (with trailing content,
    // e.g. `});`, `] as Foo`, `.map(() => {`) decreases indentation.
    expect(regex.hasMatch('}'), isTrue);
    expect(regex.hasMatch('  ];'), isTrue);
    expect(regex.hasMatch('    ),'), isTrue);
    expect(regex.hasMatch('} else {'), isTrue);
    expect(regex.hasMatch('x }'), isFalse);
    expect(regex.hasMatch('function f() {'), isFalse);
  });

  test('increaseIndentPattern matches upstream opening examples', () {
    final RegExp regex =
        RegExp(js!.indentationRules!.increaseIndentPattern);
    expect(regex.hasMatch('function f() {'), isTrue);
    expect(regex.hasMatch('if (x) ('), isTrue);
    expect(regex.hasMatch('const a = ['), isTrue);
    expect(regex.hasMatch('done;'), isFalse);
  });

  test('comments and unIndentedLinePattern follow the upstream JSON', () {
    expect(js!.comments!.lineComment, '//');
    expect(js.comments!.blockComment!.start, '/*');
    expect(js.comments!.blockComment!.end, '*/');
    final String unIndentedPattern =
        js.indentationRules!.unIndentedLinePattern!;
    final RegExp unIndented = RegExp(unIndentedPattern);
    expect(unIndented.hasMatch(' * comment'), isTrue);
    expect(unIndented.hasMatch(' */'), isTrue);
    expect(unIndented.hasMatch('code'), isFalse);
  });
}
