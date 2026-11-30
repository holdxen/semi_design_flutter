// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/browser/commands/trimTrailingWhitespaceCommand.test.ts
// @bfbf12b — the `remove trailing whitespace` case (all assertions).
// The `skips strings and regex if configured` case needs tokenization services
// (createModelServices/withEditorModel, still pending) and is left for a later
// batch.
// ---------------------------------------------------------------------------

import '../../../common/commands/command_interfaces.dart'
    show ILineTokensForCommand, ITokenizationForCommand, ITextModelForCommand;
import '../../../common/commands/trim_trailing_whitespace_command.dart'
    show trimTrailingWhitespace;
import '../../../common/core/position.dart' show Position;

class _Model implements ITextModelForCommand {
  _Model(this.lines);
  final List<String> lines;
  @override
  int getLineCount() => lines.length;
  @override
  String getLineContent(int lineNumber) => lines[lineNumber - 1];
  @override
  int getLineMaxColumn(int lineNumber) => lines[lineNumber - 1].length + 1;
  @override
  String getEOL() => '\n';
  @override
  String getValueInRange(dynamic range) => '';
  @override
  ITokenizationForCommand get tokenization => _Tokenization();
}

class _Tokenization implements ITokenizationForCommand {
  @override
  bool hasAccurateTokensForLine(int lineNumber) => true;
  @override
  ILineTokensForCommand getLineTokens(int lineNumber) => _Tokens();
}

class _Tokens implements ILineTokensForCommand {
  @override
  int getStandardTokenType(int tokenIndex) => 0;
  @override
  int findTokenIndexAtOffset(int offset) => 0;
}

class _Expected {
  _Expected(this.sl, this.sc, this.el, this.ec);
  final int sl, sc, el, ec;
  @override
  String toString() => '($sl,$sc,$el,$ec)';
}

bool _sameExpected(List<_Expected> a, List<_Expected> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i].sl != b[i].sl || a[i].sc != b[i].sc ||
        a[i].el != b[i].el || a[i].ec != b[i].ec) return false;
  }
  return true;
}

_Expected _del(int sl, int sc, int el, int ec) => _Expected(sl, sc, el, ec);

void _assertTrim(List<String> text, List<Position> cursors,
    List<_Expected> expected) {
  final List<dynamic> actual = trimTrailingWhitespace(_Model(text), cursors, true);
  final List<_Expected> ranges = actual
      .map((dynamic op) => _Expected(op.range.startLineNumber,
          op.range.startColumn, op.range.endLineNumber, op.range.endColumn))
      .toList();
  assert(_sameExpected(ranges, expected),
      'text=$text: expected $expected, got $ranges');
}

/// 1:1: command wrapper `assertTrimTrailingWhitespaceCommand` (empty cursors)
void _assertCommand(List<String> text, List<_Expected> expected) =>
    _assertTrim(text, <Position>[], expected);

/// 1:1: `test('remove trailing whitespace')`
void testRemoveTrailingWhitespace() {
  _assertCommand(<String>[''], <_Expected>[]);
  _assertCommand(<String>['text'], <_Expected>[]);
  _assertCommand(<String>['text   '], <_Expected>[_del(1, 5, 1, 8)]);
  _assertCommand(<String>['text\t   '], <_Expected>[_del(1, 5, 1, 9)]);
  _assertCommand(<String>['\t   '], <_Expected>[_del(1, 1, 1, 5)]);
  _assertCommand(<String>['text\t'], <_Expected>[_del(1, 5, 1, 6)]);
  final List<String> mixed = <String>[
    'some text\t',
    'some more text',
    '\t  ',
    'even more text  ',
    'and some mixed\t   \t',
  ];
  _assertCommand(mixed, <_Expected>[
    _del(1, 10, 1, 11),
    _del(3, 1, 3, 4),
    _del(4, 15, 4, 17),
    _del(5, 15, 5, 20),
  ]);

  // trimTrailingWhitespace with cursors
  _assertTrim(<String>['text   '],
      <Position>[Position(1, 1), Position(1, 2), Position(1, 3)],
      <_Expected>[_del(1, 5, 1, 8)]);
  _assertTrim(<String>['text   '],
      <Position>[Position(1, 1), Position(1, 5)],
      <_Expected>[_del(1, 5, 1, 8)]);
  _assertTrim(<String>['text   '],
      <Position>[Position(1, 1), Position(1, 5), Position(1, 6)],
      <_Expected>[_del(1, 6, 1, 8)]);
  _assertTrim(mixed, <Position>[], <_Expected>[
    _del(1, 10, 1, 11),
    _del(3, 1, 3, 4),
    _del(4, 15, 4, 17),
    _del(5, 15, 5, 20),
  ]);
  _assertTrim(mixed, <Position>[
    Position(1, 11),
    Position(3, 2),
    Position(5, 1),
    Position(4, 1),
    Position(5, 10),
  ], <_Expected>[
    _del(3, 2, 3, 4),
    _del(4, 15, 4, 17),
    _del(5, 15, 5, 20),
  ]);
}

void runAll() => testRemoveTrailingWhitespace();
