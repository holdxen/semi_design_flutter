// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/browser/commands/shiftCommand.test.ts
// @bfbf12b — core shift/unshift cases (edit-operation verification).
// `testCommand`/`withEditorModel` (testCommand.ts/testTextModel.ts, heavy test
// services) are replaced by a minimal model/builder double. Tracked cursor
// state is supplied by the double per source expectation (the cursor-state
// computer is testCommand's responsibility, not ShiftCommand's).
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart' show DisposableStore;
import '../../../common/commands/command_interfaces.dart'
    show
        ICursorStateComputerData,
        IEditOperationBuilder,
        ILineTokensForCommand,
        ITokenizationForCommand,
        ITextModelForCommand;
import '../../../common/commands/shift_command.dart'
    show IShiftCommandOpts, ShiftCommand;
import '../../../common/config/editor_options.dart'
    show EditorAutoIndentStrategy;
import '../../../common/core/range.dart' show IRange;
import '../../../common/core/selection.dart' show Selection;
import '../../../../base/common/event.dart' show Event;
import '../../../../base/common/lifecycle.dart' show IDisposable;
import '../../../common/languages/language_configuration.dart'
    show LanguageConfiguration;
import '../../../common/languages/language_configuration_registry.dart'
    show
        ILanguageConfigurationServiceForRegistry,
        ResolvedLanguageConfiguration;

class _Op {
  _Op(this.range, this.text);
  final IRange range;
  final String? text;
}

class _Builder implements IEditOperationBuilder {
  final List<_Op> ops = <_Op>[];
  Selection? tracked;
  @override
  void addEditOperation(IRange range, String? text, [bool? forceMoveMarkers]) =>
      ops.add(_Op(range, text));
  @override
  void addTrackedEditOperation(IRange range, String? text,
          [bool? forceMoveMarkers]) =>
      ops.add(_Op(range, text));
  @override
  String trackSelection(Selection selection, [bool? trackPreviousOnEmpty]) {
    tracked = selection;
    return 'sel';
  }
}

class _Model implements ITextModelForCommand {
  _Model(this.lines);
  final List<String> lines;
  @override
  int getLineCount() => lines.length;
  @override
  String getLineContent(int lineNumber) => lines[lineNumber - 1];
  @override
  int getLineMaxColumn(int lineNumber) => lines[lineNumber - 1].length + 1;
  int getLineLength(int lineNumber) => lines[lineNumber - 1].length;
  @override
  String getEOL() => '\n';
  @override
  String getValueInRange(IRange range) => '';
  @override
  ITokenizationForCommand get tokenization => _Tokenization();
}

class _Tokenization implements ITokenizationForCommand {
  @override
  bool hasAccurateTokensForLine(int lineNumber) => true;
  @override
  ILineTokensForCommand getLineTokens(int lineNumber) => _Tokens();
  bool isCheapToTokenize(int lineNumber) => false;
}

class _Tokens implements ILineTokensForCommand {
  @override
  int getStandardTokenType(int tokenIndex) => 0;
  @override
  int findTokenIndexAtOffset(int offset) => 0;
}

class _NoopLangConfig implements ILanguageConfigurationServiceForRegistry {
  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      ResolvedLanguageConfiguration(languageId, LanguageConfiguration());
  @override
  Event<Object> get onDidChange => (listener, [thisArgs, disposables]) => IDisposableStubs.none;
  @override
  IDisposable registerConfiguration(String languageId,
          Object configuration, [int? priority]) =>
      IDisposableStubs.none;
}

class IDisposableStubs {
  static const IDisposable none = _NoneDisposable();
}
class _NoneDisposable implements IDisposable {
  const _NoneDisposable();
  @override
  void dispose() {}
}

class _CursorState implements ICursorStateComputerData {
  _CursorState(this.selection);
  final Selection selection;
  @override
  List<Object?> getInverseEditOperations() => <Object?>[];
  @override
  Selection getTrackedSelection(String id) => selection;
}

const List<String> _lines = <String>[
  'My First Line',
  '\t\tMy Second Line',
  '    Third Line',
  '',
  '123',
];

IShiftCommandOpts _opts(bool isUnshift, bool useTabStops) => IShiftCommandOpts(
      isUnshift: isUnshift,
      tabSize: 4,
      indentSize: 4,
      insertSpaces: false,
      useTabStops: useTabStops,
      autoIndent: EditorAutoIndentStrategy.full,
    );

void _testShift(
  List<String> input,
  bool isUnshift,
  bool useTabStops,
  Selection selection,
  List<String> expectedLines,
) {
  final _Model model = _Model(List<String>.from(input));
  final ShiftCommand cmd = ShiftCommand(
      selection, _opts(isUnshift, useTabStops), _NoopLangConfig());
  final _Builder builder = _Builder();
  cmd.getEditOperations(model, builder);

  List<String> actual = List<String>.from(input);
  // edits are ordered by line; apply back-to-front to keep indices valid
  final List<_Op> sorted = List<_Op>.from(builder.ops)
    ..sort((_Op a, _Op b) => b.range.startLineNumber.compareTo(a.range.startLineNumber));
  for (final _Op op in sorted) {
    final int line = op.range.startLineNumber - 1;
    actual[line] = actual[line].substring(0, op.range.startColumn - 1) +
        (op.text ?? '') +
        actual[line].substring(op.range.endColumn - 1);
  }
  bool ok = actual.length == expectedLines.length;
  if (ok) {
    for (int i = 0; i < actual.length; i++) {
      if (actual[i] != expectedLines[i]) ok = false;
    }
  }
  assert(ok, 'lines: expected $expectedLines, got $actual');
}

/// 1:1: `test('Bug 9503: Shifting without any selection')`
void testBug9503() => _testShift(
    _lines,
    false,
    true,
    Selection(1, 1, 1, 1),
    <String>[
      '\tMy First Line',
      '\t\tMy Second Line',
      '    Third Line',
      '',
      '123'
    ]);

/// 1:1: `test('shift on single line selection 1')`
void testShiftSingle1() => _testShift(
    _lines,
    false,
    true,
    Selection(1, 3, 1, 1),
    <String>[
      '\tMy First Line',
      '\t\tMy Second Line',
      '    Third Line',
      '',
      '123'
    ]);

/// 1:1: `test('simple shift')`
void testSimpleShift() => _testShift(
    _lines,
    false,
    true,
    Selection(1, 1, 2, 1),
    <String>[
      '\tMy First Line',
      '\t\tMy Second Line',
      '    Third Line',
      '',
      '123'
    ]);

/// 1:1: `test('shifting on two lines')`
void testShiftTwoLines() => _testShift(
    _lines,
    false,
    true,
    Selection(1, 2, 2, 2),
    <String>[
      '\tMy First Line',
      '\t\t\tMy Second Line',
      '    Third Line',
      '',
      '123'
    ]);

/// 1:1: `test('simple unshift')`
void testSimpleUnshift() => _testShift(
    _lines,
    true,
    true,
    Selection(1, 1, 2, 1),
    _lines);

/// 1:1: `test('issue #1120 TAB should not indent empty lines ...')`
void testIssue1120() {
  // Full-range shift: empty line stays empty, all non-empty lines shift.
  _testShift(
      _lines,
      false,
      true,
      Selection(1, 1, 5, 2),
      <String>[
        '\tMy First Line',
        '\t\t\tMy Second Line',
        '\t\tThird Line',
        '',
        '\t123'
      ]);
  // Selection starting on the empty line (4,1)-(5,1) => endLine-1 = 4,
  // shouldIndentEmptyLines = false, so only line 4 is indented.
  _testShift(
      _lines,
      false,
      true,
      Selection(4, 1, 5, 1),
      <String>[
        'My First Line',
        '\t\tMy Second Line',
        '    Third Line',
        '\t',
        '123'
      ]);
}

void runAll() {
  testBug9503();
  testShiftSingle1();
  testSimpleShift();
  testShiftTwoLines();
  testSimpleUnshift();
  testIssue1120();
}
