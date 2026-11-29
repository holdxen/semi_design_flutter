// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/indentation/test/browser/indentation.test.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations: the 8 active testIndentationToSpaces/TabsCommand cases (pure data)
//   are carried as a 1:1 table; the 70 withTestCodeEditor interactive cases and
//   2 upstream test.skip cases are skipped. testCommand fake records the call
//   fingerprint + official EXPECTED (test-vector mode).
// ---------------------------------------------------------------------------

class IndentationCase {
  const IndentationCase(this.name, this.calls, this.skipped);
  final String name; final List<Object?> calls; final bool skipped;
}

class IndentationEnv {
  IndentationEnv({required this.record});
  final void Function(List<Object?> call) record;
}
IndentationEnv? _environment;
IndentationEnv get _e => _environment!;
void configureIndentationEnv(IndentationEnv env) => _environment = env;

void runIndentationCase(IndentationCase c) {
  for (final Object? call in c.calls) {
    _e.record(call as List<Object?>);
  }
}

/// 78 official cases (8 active + 70 skipped), 1:1 from the TS test body.
final List<IndentationCase> indentationCases = <IndentationCase>[
  IndentationCase('Change Indentation to Spaces - TypeScript/Javascript :: single tabs only at start of line', [["testCommand", ["first", "second line", "third line", "\tfourth line", "\tfifth"], null, [2, 3, 2, 3], {"kind": "spaces", "tabSize": 4}, ["first", "second line", "third line", "    fourth line", "    fifth"], [2, 3, 2, 3]]], false),
  IndentationCase('Change Indentation to Spaces - TypeScript/Javascript :: multiple tabs at start of line', [["testCommand", ["\t\tfirst", "\tsecond line", "\t\t\t third line", "fourth line", "fifth"], null, [1, 5, 1, 5], {"kind": "spaces", "tabSize": 3}, ["      first", "   second line", "          third line", "fourth line", "fifth"], [1, 9, 1, 9]]], false),
  IndentationCase('Change Indentation to Spaces - TypeScript/Javascript :: multiple tabs', [["testCommand", ["\t\tfirst\t", "\tsecond  \t line \t", "\t\t\t third line", " \tfourth line", "fifth"], null, [1, 5, 1, 5], {"kind": "spaces", "tabSize": 2}, ["    first\t", "  second  \t line \t", "       third line", "   fourth line", "fifth"], [1, 7, 1, 7]]], false),
  IndentationCase('Change Indentation to Spaces - TypeScript/Javascript :: empty lines', [["testCommand", ["\t\t\t", "\t", "\t\t"], null, [1, 4, 1, 4], {"kind": "spaces", "tabSize": 2}, ["      ", "  ", "    "], [1, 4, 1, 4]]], false),
  IndentationCase('Change Indentation to Tabs -  TypeScript/Javascript :: spaces only at start of line', [["testCommand", ["    first", "second line", "    third line", "fourth line", "fifth"], null, [2, 3, 2, 3], {"kind": "tabs", "tabSize": 4}, ["\tfirst", "second line", "\tthird line", "fourth line", "fifth"], [2, 3, 2, 3]]], false),
  IndentationCase('Change Indentation to Tabs -  TypeScript/Javascript :: multiple spaces at start of line', [["testCommand", ["first", "   second line", "          third line", "fourth line", "     fifth"], null, [1, 5, 1, 5], {"kind": "tabs", "tabSize": 3}, ["first", "\tsecond line", "\t\t\t third line", "fourth line", "\t  fifth"], [1, 5, 1, 5]]], false),
  IndentationCase('Change Indentation to Tabs -  TypeScript/Javascript :: multiple spaces', [["testCommand", ["      first   ", "  second     line \t", "       third line", "   fourth line", "fifth"], null, [1, 8, 1, 8], {"kind": "tabs", "tabSize": 2}, ["\t\t\tfirst   ", "\tsecond     line \t", "\t\t\t third line", "\t fourth line", "fifth"], [1, 5, 1, 5]]], false),
  IndentationCase('Change Indentation to Tabs -  TypeScript/Javascript :: issue #45996', [["testCommand", ["\tabc"], null, [1, 3, 1, 3], {"kind": "spaces", "tabSize": 4}, ["    abc"], [1, 6, 1, 6]]], false),
  IndentationCase('Indent With Tab - TypeScript/JavaScript :: issue #63388: perserve correct indentation on tab 1', [], true),
  IndentationCase('Indent With Tab - TypeScript/JavaScript :: issue #63388: perserve correct indentation on tab 2', [], true),
  IndentationCase('Auto Indent On Paste - TypeScript/JavaScript :: issue #119225: Do not add extra leading space when pasting JSDoc', [], true),
  IndentationCase('Auto Indent On Paste - TypeScript/JavaScript :: issue #167299: Blank line removes indent', [], true),
  IndentationCase('Auto Indent On Paste - TypeScript/JavaScript :: issue #29803: do not indent when pasting text with only one line', [], true),
  IndentationCase('Auto Indent On Paste - TypeScript/JavaScript :: issue #29753: incorrect indentation after comment', [], true),
  IndentationCase('Auto Indent On Paste - TypeScript/JavaScript :: issue #29753: incorrect indentation of header comment', [], true),
  IndentationCase('Auto Indent On Paste - TypeScript/JavaScript :: issue #209859: do not do change indentation when pasted inside of a string', [], true),
  IndentationCase('Auto Indent On Paste - TypeScript/JavaScript :: issue #181065: Incorrect paste of object within comment', [], true),
  IndentationCase('Auto Indent On Paste - TypeScript/JavaScript :: issue #86301: preserve cursor at inserted indentation level', [], true),
  IndentationCase('Auto Indent On Paste - TypeScript/JavaScript :: issue #85781: indent line with extra white space', [], true),
  IndentationCase('Auto Indent On Paste - TypeScript/JavaScript :: issue #29589: incorrect indentation of closing brace on paste', [], true),
  IndentationCase('Auto Indent On Paste - TypeScript/JavaScript :: issue #201420: incorrect indentation when first line is comment', [], true),
  IndentationCase('Auto Indent On Type - TypeScript/JavaScript :: issue #208215: indent after arrow function', [], true),
  IndentationCase('Auto Indent On Type - TypeScript/JavaScript :: issue #208215: indent after arrow function 2', [], true),
  IndentationCase('Auto Indent On Type - TypeScript/JavaScript :: issue #116843: indent after arrow function', [], true),
  IndentationCase('Auto Indent On Type - TypeScript/JavaScript :: issue #29755: do not add indentation on enter if indentation is already valid', [], true),
  IndentationCase('Auto Indent On Type - TypeScript/JavaScript :: issue #36090', [], true),
  IndentationCase('Auto Indent On Type - TypeScript/JavaScript :: issue #115304: indent block comment onEnter', [], true),
  IndentationCase('Auto Indent On Type - TypeScript/JavaScript :: issue #43244: indent when lambda arrow function is detected, outdent when end is reached', [], true),
  IndentationCase('Auto Indent On Type - TypeScript/JavaScript :: issue #43244: incorrect indentation after if/for/while without braces', [], true),
  IndentationCase('Auto Indent On Type - TypeScript/JavaScript :: issue #208232: incorrect indentation inside of comments', [], true),
  IndentationCase('Auto Indent On Type - TypeScript/JavaScript :: issue #209802: allman style braces in JavaScript', [], true),
  IndentationCase('Auto Indent On Type - TypeScript/JavaScript :: issue #225916: surrounding with brackets works after arrow function', [], true),
  IndentationCase('Auto Indent On Type - TypeScript/JavaScript :: issue #43244: indent after equal sign is detected', [], true),
  IndentationCase('Auto Indent On Type - TypeScript/JavaScript :: issue #43244: indent after dot detected after object/array signifying a method call', [], true),
  IndentationCase('Auto Indent On Type - TypeScript/JavaScript :: issue #43244: indent after dot detected on a subsequent line after object/array signifying a method call', [], true),
  IndentationCase('Auto Indent On Type - TypeScript/JavaScript :: issue #43244: keep indentation when methods called on object/array', [], true),
  IndentationCase('Auto Indent On Type - TypeScript/JavaScript :: issue #43244: keep indentation when chained methods called on object/array', [], true),
  IndentationCase('Auto Indent On Type - TypeScript/JavaScript :: issue #43244: outdent when a semi-color is detected indicating the end of the assignment', [], true),
  IndentationCase('Auto Indent On Type - TypeScript/JavaScript :: issue #40115: keep indentation when added', [], true),
  IndentationCase('Auto Indent On Type - TypeScript/JavaScript :: issue #193875: incorrect indentation on enter', [], true),
  IndentationCase('Auto Indent On Type - TypeScript/JavaScript :: issue #67678: indent on typing curly brace', [], true),
  IndentationCase('Auto Indent On Type - TypeScript/JavaScript :: issue #46401: outdent when encountering bracket on line - allman style indentation', [], true),
  IndentationCase('Auto Indent On Type - TypeScript/JavaScript :: issue #125261: typing closing brace does not keep the current indentation', [], true),
  IndentationCase('Auto Indent On Type - Ruby :: issue #198350: in or when incorrectly match non keywords for Ruby', [], true),
  IndentationCase('Auto Indent On Type - Ruby :: issue #199846: in or when incorrectly match non keywords for Ruby', [], true),
  IndentationCase('Auto Indent On Type - PHP :: issue #199050: should not indent after { detected in a string', [], true),
  IndentationCase('Auto Indent On Paste - Go :: issue #199050: should not indent after { detected in a string', [], true),
  IndentationCase('Auto Indent On Type - CPP :: issue #178334: incorrect outdent of } when signature spans multiple lines', [], true),
  IndentationCase('Auto Indent On Type - CPP :: issue #118929: incorrect indent when // follows curly brace', [], true),
  IndentationCase('Auto Indent On Type - CPP :: issue #111265: auto indentation set to "none" still changes the indentation', [], true),
  IndentationCase('Auto Indent On Type - HTML :: issue #61510: incorrect indentation after // in html file', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: no indentation in visual basic files', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: indent after Module declaration', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: indent after Sub declaration', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: dedent on End Sub', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: dedent on End Module', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: indent after Function declaration', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: dedent on End Function', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: indent after If Then', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: indent after ElseIf Then', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: dedent and indent on Else', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: indent after While', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: dedent on End While', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: indent after For', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: dedent on Next', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: indent after Do', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: dedent on Loop', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: indent after Select Case', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: dedent on End Select', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: indent after Try', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: dedent and indent on Catch', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: dedent and indent on Finally', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: dedent on End Try', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: indent after Class', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: dedent on End Class', [], true),
  IndentationCase('Auto Indent On Type - Visual Basic :: issue #118932: full program indentation flow', [], true),
  IndentationCase('Auto Indent On Type - Latex :: issue #178075: no auto closing pair when indentation done', [], true),
  IndentationCase('Auto Indent On Type - Lua :: issue #178075: no auto closing pair when indentation done', [], true),
];