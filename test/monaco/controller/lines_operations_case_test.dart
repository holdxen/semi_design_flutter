// Upstream-derived case-transform tests for `linesOperations` (MON-F-37).
//
// Transcribed from VS Code's
// `src/vs/editor/contrib/linesOperations/test/browser/linesOperations.test.ts`
// ("toggle case" test) at HEAD bfbf12b35b9.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection s(int sl, int sc, int pl, int pc) => Selection(sl, sc, pl, pc);
Selection caret(int line, int column) => s(line, column, line, column);

void expectSelection(
  MonacoEditorController controller,
  Selection expected, {
  String? reason,
}) {
  final Selection actual = controller.selections.single;
  expect(
    actual.equalsSelection(expected),
    isTrue,
    reason:
        '${reason ?? ''} expected '
        '[${expected.selectionStartLineNumber},${expected.selectionStartColumn}'
        ' -> ${expected.positionLineNumber},${expected.positionColumn}] '
        'got [${actual.selectionStartLineNumber},${actual.selectionStartColumn}'
        ' -> ${actual.positionLineNumber},${actual.positionColumn}]',
  );
}

MonacoEditorController editor(
  String text, {
  List<Selection>? selections,
}) {
  final MonacoEditorController controller = MonacoEditorController(text: text);
  if (selections != null) controller.setSelections(selections);
  return controller;
}

void main() {
  const String firstBlock = '''
hello world
öçşğü
parseHTMLString
getElementById
insertHTML
PascalCase
CSSSelectorsList
iD
tEST
öçşÖÇŞğüĞÜ
audioConverter.convertM4AToMP3();
snake_case
Capital_Snake_Case
function helloWorld() {
\treturn someGlobalObject.printHelloWorld("en", "utf-8");
}
helloWorld();
'JavaScript'
parseHTML4String
_accessor: ServicesAccessor''';

  test('toggle case: uppercase/lowercase/titlecase/snakecase (first block)',
      () {
    final MonacoEditorController c = editor(firstBlock);

    c.setSelections(<Selection>[s(1, 1, 1, 12)]);
    c.executeCommand('editor.action.transformToUppercase');
    expect(c.model.getLineContent(1), 'HELLO WORLD');
    expectSelection(c, s(1, 1, 1, 12));

    c.setSelections(<Selection>[s(1, 1, 1, 12)]);
    c.executeCommand('editor.action.transformToLowercase');
    expect(c.model.getLineContent(1), 'hello world');
    expectSelection(c, s(1, 1, 1, 12));

    c.setSelections(<Selection>[caret(1, 3)]);
    c.executeCommand('editor.action.transformToUppercase');
    expect(c.model.getLineContent(1), 'HELLO world');
    expectSelection(c, caret(1, 3));

    c.setSelections(<Selection>[caret(1, 4)]);
    c.executeCommand('editor.action.transformToLowercase');
    expect(c.model.getLineContent(1), 'hello world');
    expectSelection(c, caret(1, 4));

    c.setSelections(<Selection>[s(1, 1, 1, 12)]);
    c.executeCommand('editor.action.transformToTitlecase');
    expect(c.model.getLineContent(1), 'Hello World');
    expectSelection(c, s(1, 1, 1, 12));

    c.setSelections(<Selection>[s(2, 1, 2, 6)]);
    c.executeCommand('editor.action.transformToUppercase');
    expect(c.model.getLineContent(2), 'ÖÇŞĞÜ');
    expectSelection(c, s(2, 1, 2, 6));

    c.setSelections(<Selection>[s(2, 1, 2, 6)]);
    c.executeCommand('editor.action.transformToLowercase');
    expect(c.model.getLineContent(2), 'öçşğü');
    expectSelection(c, s(2, 1, 2, 6));

    c.setSelections(<Selection>[s(2, 1, 2, 6)]);
    c.executeCommand('editor.action.transformToTitlecase');
    expect(c.model.getLineContent(2), 'Öçşğü');
    expectSelection(c, s(2, 1, 2, 6));

    c.setSelections(<Selection>[s(3, 1, 3, 16)]);
    c.executeCommand('editor.action.transformToSnakecase');
    expect(c.model.getLineContent(3), 'parse_html_string');
    expectSelection(c, s(3, 1, 3, 18));

    c.setSelections(<Selection>[s(4, 1, 4, 15)]);
    c.executeCommand('editor.action.transformToSnakecase');
    expect(c.model.getLineContent(4), 'get_element_by_id');
    expectSelection(c, s(4, 1, 4, 18));

    c.setSelections(<Selection>[s(5, 1, 5, 11)]);
    c.executeCommand('editor.action.transformToSnakecase');
    expect(c.model.getLineContent(5), 'insert_html');
    expectSelection(c, s(5, 1, 5, 12));

    c.setSelections(<Selection>[s(6, 1, 6, 11)]);
    c.executeCommand('editor.action.transformToSnakecase');
    expect(c.model.getLineContent(6), 'pascal_case');
    expectSelection(c, s(6, 1, 6, 12));

    c.setSelections(<Selection>[s(7, 1, 7, 17)]);
    c.executeCommand('editor.action.transformToSnakecase');
    expect(c.model.getLineContent(7), 'css_selectors_list');
    expectSelection(c, s(7, 1, 7, 19));

    c.setSelections(<Selection>[s(8, 1, 8, 3)]);
    c.executeCommand('editor.action.transformToSnakecase');
    expect(c.model.getLineContent(8), 'i_d');
    expectSelection(c, s(8, 1, 8, 4));

    c.setSelections(<Selection>[s(9, 1, 9, 5)]);
    c.executeCommand('editor.action.transformToSnakecase');
    expect(c.model.getLineContent(9), 't_est');
    expectSelection(c, s(9, 1, 9, 6));

    c.setSelections(<Selection>[s(10, 1, 10, 11)]);
    c.executeCommand('editor.action.transformToSnakecase');
    expect(c.model.getLineContent(10), 'öçş_öç_şğü_ğü');
    expectSelection(c, s(10, 1, 10, 14));

    c.setSelections(<Selection>[s(11, 1, 11, 34)]);
    c.executeCommand('editor.action.transformToSnakecase');
    expect(
      c.model.getLineContent(11),
      'audio_converter.convert_m4a_to_mp3();',
    );
    expectSelection(c, s(11, 1, 11, 38));

    c.setSelections(<Selection>[s(12, 1, 12, 11)]);
    c.executeCommand('editor.action.transformToSnakecase');
    expect(c.model.getLineContent(12), 'snake_case');
    expectSelection(c, s(12, 1, 12, 11));

    c.setSelections(<Selection>[s(13, 1, 13, 19)]);
    c.executeCommand('editor.action.transformToSnakecase');
    expect(c.model.getLineContent(13), 'capital_snake_case');
    expectSelection(c, s(13, 1, 13, 19));

    c.setSelections(<Selection>[s(14, 1, 17, 14)]);
    c.executeCommand('editor.action.transformToSnakecase');
    expect(
      c.model.getValueInRange(Range(14, 1, 17, 15)),
      'function hello_world() {\n'
      '\treturn some_global_object.print_hello_world("en", "utf-8");\n'
      '}\n'
      'hello_world();',
    );
    expectSelection(c, s(14, 1, 17, 15));

    c.setSelections(<Selection>[s(18, 1, 18, 13)]);
    c.executeCommand('editor.action.transformToSnakecase');
    expect(c.model.getLineContent(18), "'java_script'");
    expectSelection(c, s(18, 1, 18, 14));

    c.setSelections(<Selection>[s(19, 1, 19, 17)]);
    c.executeCommand('editor.action.transformToSnakecase');
    expect(c.model.getLineContent(19), 'parse_html4_string');
    expectSelection(c, s(19, 1, 19, 19));

    c.setSelections(<Selection>[s(20, 1, 20, 28)]);
    c.executeCommand('editor.action.transformToSnakecase');
    expect(c.model.getLineContent(20), '_accessor: services_accessor');
    expectSelection(c, s(20, 1, 20, 29));

    c.dispose();
  });

  test('toggle case: titlecase punctuation and apostrophe boundaries', () {
    final MonacoEditorController c = editor(<String>[
      'foO baR BaZ',
      "foO'baR'BaZ",
      'foO[baR]BaZ',
      'foO`baR~BaZ',
      'foO^baR%BaZ',
      'foO\$baR!BaZ',
      "'physician's assistant'",
    ].join('\n'));

    c.setSelections(<Selection>[s(1, 1, 1, 12)]);
    c.executeCommand('editor.action.transformToTitlecase');
    expect(c.model.getLineContent(1), 'Foo Bar Baz');

    c.setSelections(<Selection>[s(2, 1, 2, 12)]);
    c.executeCommand('editor.action.transformToTitlecase');
    expect(c.model.getLineContent(2), "Foo'bar'baz");

    c.setSelections(<Selection>[s(3, 1, 3, 12)]);
    c.executeCommand('editor.action.transformToTitlecase');
    expect(c.model.getLineContent(3), 'Foo[Bar]Baz');

    c.setSelections(<Selection>[s(4, 1, 4, 12)]);
    c.executeCommand('editor.action.transformToTitlecase');
    expect(c.model.getLineContent(4), 'Foo`Bar~Baz');

    c.setSelections(<Selection>[s(5, 1, 5, 12)]);
    c.executeCommand('editor.action.transformToTitlecase');
    expect(c.model.getLineContent(5), 'Foo^Bar%Baz');

    c.setSelections(<Selection>[s(6, 1, 6, 12)]);
    c.executeCommand('editor.action.transformToTitlecase');
    expect(c.model.getLineContent(6), 'Foo\$Bar!Baz');

    c.setSelections(<Selection>[s(7, 1, 7, 23)]);
    c.executeCommand('editor.action.transformToTitlecase');
    expect(c.model.getLineContent(7), "'Physician's Assistant'");
    c.dispose();
  });

  test('toggle case: camelcase', () {
    final MonacoEditorController c = editor(<String>[
      'camel from words',
      'from_snake_case',
      'from-kebab-case',
      'alreadyCamel',
      'ReTain_some_CAPitalization',
      'my_var.test_function()',
      'öçş_öç_şğü_ğü',
      'XMLHttpRequest',
      '\tfunction hello_world() {',
      '\t\treturn some_global_object;',
      '\t}',
    ].join('\n'));

    c.setSelections(<Selection>[s(1, 1, 1, 18)]);
    c.executeCommand('editor.action.transformToCamelcase');
    expect(c.model.getLineContent(1), 'camelFromWords');

    c.setSelections(<Selection>[s(2, 1, 2, 15)]);
    c.executeCommand('editor.action.transformToCamelcase');
    expect(c.model.getLineContent(2), 'fromSnakeCase');

    c.setSelections(<Selection>[s(3, 1, 3, 15)]);
    c.executeCommand('editor.action.transformToCamelcase');
    expect(c.model.getLineContent(3), 'fromKebabCase');

    c.setSelections(<Selection>[s(4, 1, 4, 12)]);
    c.executeCommand('editor.action.transformToCamelcase');
    expect(c.model.getLineContent(4), 'alreadyCamel');

    c.setSelections(<Selection>[s(5, 1, 5, 26)]);
    c.executeCommand('editor.action.transformToCamelcase');
    expect(c.model.getLineContent(5), 'reTainSomeCAPitalization');

    c.setSelections(<Selection>[s(6, 1, 6, 23)]);
    c.executeCommand('editor.action.transformToCamelcase');
    expect(c.model.getLineContent(6), 'myVar.testFunction()');

    c.setSelections(<Selection>[s(7, 1, 7, 14)]);
    c.executeCommand('editor.action.transformToCamelcase');
    expect(c.model.getLineContent(7), 'öçşÖçŞğüĞü');

    c.setSelections(<Selection>[s(8, 1, 8, 14)]);
    c.executeCommand('editor.action.transformToCamelcase');
    expect(c.model.getLineContent(8), 'XMLHttpRequest');

    c.setSelections(<Selection>[s(9, 1, 11, 2)]);
    c.executeCommand('editor.action.transformToCamelcase');
    expect(
      c.model.getValueInRange(Range(9, 1, 11, 3)),
      '\tfunction helloWorld() {\n'
      '\t\treturn someGlobalObject;\n'
      '\t}',
    );
    c.dispose();
  });

  test('toggle case: empty lines are stably handled', () {
    final MonacoEditorController c = editor('\n   ');
    c.setSelections(<Selection>[caret(1, 1)]);
    c.executeCommand('editor.action.transformToUppercase');
    expect(c.model.getLineContent(1), '');
    expectSelection(c, caret(1, 1));

    c.setSelections(<Selection>[caret(1, 1)]);
    c.executeCommand('editor.action.transformToLowercase');
    expect(c.model.getLineContent(1), '');
    expectSelection(c, caret(1, 1));

    c.setSelections(<Selection>[caret(2, 2)]);
    c.executeCommand('editor.action.transformToUppercase');
    expect(c.model.getLineContent(2), '   ');
    expectSelection(c, caret(2, 2));

    c.setSelections(<Selection>[caret(2, 2)]);
    c.executeCommand('editor.action.transformToLowercase');
    expect(c.model.getLineContent(2), '   ');
    expectSelection(c, caret(2, 2));
    c.dispose();
  });

  test('toggle case: kebabcase', () {
    final MonacoEditorController c = editor(<String>[
      'hello world',
      'öçşğü',
      'parseHTMLString',
      'getElementById',
      'PascalCase',
      'öçşÖÇŞğüĞÜ',
      'audioConverter.convertM4AToMP3();',
      'Capital_Snake_Case',
      'parseHTML4String',
      '_accessor: ServicesAccessor',
      'Kebab-Case',
    ].join('\n'));

    c.setSelections(<Selection>[s(1, 1, 1, 12)]);
    c.executeCommand('editor.action.transformToKebabcase');
    expect(c.model.getLineContent(1), 'hello world');
    expectSelection(c, s(1, 1, 1, 12));

    c.setSelections(<Selection>[s(2, 1, 2, 6)]);
    c.executeCommand('editor.action.transformToKebabcase');
    expect(c.model.getLineContent(2), 'öçşğü');
    expectSelection(c, s(2, 1, 2, 6));

    c.setSelections(<Selection>[s(3, 1, 3, 16)]);
    c.executeCommand('editor.action.transformToKebabcase');
    expect(c.model.getLineContent(3), 'parse-html-string');
    expectSelection(c, s(3, 1, 3, 18));

    c.setSelections(<Selection>[s(4, 1, 4, 15)]);
    c.executeCommand('editor.action.transformToKebabcase');
    expect(c.model.getLineContent(4), 'get-element-by-id');
    expectSelection(c, s(4, 1, 4, 18));

    c.setSelections(<Selection>[s(5, 1, 5, 11)]);
    c.executeCommand('editor.action.transformToKebabcase');
    expect(c.model.getLineContent(5), 'pascal-case');
    expectSelection(c, s(5, 1, 5, 12));

    c.setSelections(<Selection>[s(6, 1, 6, 11)]);
    c.executeCommand('editor.action.transformToKebabcase');
    expect(c.model.getLineContent(6), 'öçş-öç-şğü-ğü');
    expectSelection(c, s(6, 1, 6, 14));

    c.setSelections(<Selection>[s(7, 1, 7, 34)]);
    c.executeCommand('editor.action.transformToKebabcase');
    expect(
      c.model.getLineContent(7),
      'audio-converter.convert-m4a-to-mp3();',
    );
    expectSelection(c, s(7, 1, 7, 38));

    c.setSelections(<Selection>[s(8, 1, 8, 19)]);
    c.executeCommand('editor.action.transformToKebabcase');
    expect(c.model.getLineContent(8), 'capital-snake-case');
    expectSelection(c, s(8, 1, 8, 19));

    c.setSelections(<Selection>[s(9, 1, 9, 17)]);
    c.executeCommand('editor.action.transformToKebabcase');
    expect(c.model.getLineContent(9), 'parse-html4-string');
    expectSelection(c, s(9, 1, 9, 19));

    c.setSelections(<Selection>[s(10, 1, 10, 28)]);
    c.executeCommand('editor.action.transformToKebabcase');
    expect(c.model.getLineContent(10), '_accessor: services-accessor');
    expectSelection(c, s(10, 1, 10, 29));

    c.setSelections(<Selection>[s(11, 1, 11, 11)]);
    c.executeCommand('editor.action.transformToKebabcase');
    expect(c.model.getLineContent(11), 'kebab-case');
    expectSelection(c, s(11, 1, 11, 11));
    c.dispose();
  });

  test('toggle case: pascalcase', () {
    final MonacoEditorController c = editor(<String>[
      'hello world',
      'öçşğü',
      'parseHTMLString',
      'getElementById',
      'PascalCase',
      'öçşÖÇŞğüĞÜ',
      'audioConverter.convertM4AToMP3();',
      'Capital_Snake_Case',
      'parseHTML4String',
      'Kebab-Case',
      'FOO_BAR',
      'FOO BAR A',
      'xML_HTTP-reQUEsT',
      'ÉCOLE',
      'ΩMEGA_CASE',
      'ДОМ_ТЕСТ',
    ].join('\n'));

    c.setSelections(<Selection>[s(1, 1, 1, 12)]);
    c.executeCommand('editor.action.transformToPascalcase');
    expect(c.model.getLineContent(1), 'HelloWorld');
    expectSelection(c, s(1, 1, 1, 11));

    c.setSelections(<Selection>[s(2, 1, 2, 6)]);
    c.executeCommand('editor.action.transformToPascalcase');
    expect(c.model.getLineContent(2), 'Öçşğü');
    expectSelection(c, s(2, 1, 2, 6));

    c.setSelections(<Selection>[s(3, 1, 3, 16)]);
    c.executeCommand('editor.action.transformToPascalcase');
    expect(c.model.getLineContent(3), 'ParseHTMLString');
    expectSelection(c, s(3, 1, 3, 16));

    c.setSelections(<Selection>[s(4, 1, 4, 15)]);
    c.executeCommand('editor.action.transformToPascalcase');
    expect(c.model.getLineContent(4), 'GetElementById');
    expectSelection(c, s(4, 1, 4, 15));

    c.setSelections(<Selection>[s(5, 1, 5, 11)]);
    c.executeCommand('editor.action.transformToPascalcase');
    expect(c.model.getLineContent(5), 'PascalCase');
    expectSelection(c, s(5, 1, 5, 11));

    c.setSelections(<Selection>[s(6, 1, 6, 11)]);
    c.executeCommand('editor.action.transformToPascalcase');
    expect(c.model.getLineContent(6), 'ÖçşÖÇŞğüĞÜ');
    expectSelection(c, s(6, 1, 6, 11));

    c.setSelections(<Selection>[s(7, 1, 7, 34)]);
    c.executeCommand('editor.action.transformToPascalcase');
    expect(
      c.model.getLineContent(7),
      'AudioConverter.ConvertM4AToMP3();',
    );
    expectSelection(c, s(7, 1, 7, 34));

    c.setSelections(<Selection>[s(8, 1, 8, 19)]);
    c.executeCommand('editor.action.transformToPascalcase');
    expect(c.model.getLineContent(8), 'CapitalSnakeCase');
    expectSelection(c, s(8, 1, 8, 17));

    c.setSelections(<Selection>[s(9, 1, 9, 17)]);
    c.executeCommand('editor.action.transformToPascalcase');
    expect(c.model.getLineContent(9), 'ParseHTML4String');
    expectSelection(c, s(9, 1, 9, 17));

    c.setSelections(<Selection>[s(10, 1, 10, 11)]);
    c.executeCommand('editor.action.transformToPascalcase');
    expect(c.model.getLineContent(10), 'KebabCase');
    expectSelection(c, s(10, 1, 10, 10));

    c.setSelections(<Selection>[s(9, 1, 10, 11)]);
    c.executeCommand('editor.action.transformToPascalcase');
    expect(
      c.model.getValueInRange(Range(9, 1, 10, 10)),
      'ParseHTML4String\nKebabCase',
    );
    expectSelection(c, s(9, 1, 10, 10));

    c.setSelections(<Selection>[s(11, 1, 11, 8)]);
    c.executeCommand('editor.action.transformToPascalcase');
    expect(c.model.getLineContent(11), 'FooBar');
    expectSelection(c, s(11, 1, 11, 7));

    c.setSelections(<Selection>[s(12, 1, 12, 10)]);
    c.executeCommand('editor.action.transformToPascalcase');
    expect(c.model.getLineContent(12), 'FooBarA');
    expectSelection(c, s(12, 1, 12, 8));

    c.setSelections(<Selection>[s(13, 1, 13, 17)]);
    c.executeCommand('editor.action.transformToPascalcase');
    expect(c.model.getLineContent(13), 'XmlHttpReQUEsT');
    expectSelection(c, s(13, 1, 13, 15));

    c.setSelections(<Selection>[s(14, 1, 14, 6)]);
    c.executeCommand('editor.action.transformToPascalcase');
    expect(c.model.getLineContent(14), 'École');
    expectSelection(c, s(14, 1, 14, 6));

    c.setSelections(<Selection>[s(15, 1, 15, 11)]);
    c.executeCommand('editor.action.transformToPascalcase');
    expect(c.model.getLineContent(15), 'ΩmegaCase');
    expectSelection(c, s(15, 1, 15, 10));

    c.setSelections(<Selection>[s(16, 1, 16, 9)]);
    c.executeCommand('editor.action.transformToPascalcase');
    expect(c.model.getLineContent(16), 'ДомТест');
    expectSelection(c, s(16, 1, 16, 8));
    c.dispose();
  });
}
