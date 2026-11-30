// 1:1 replay of `editor/test/browser/controller/cursorMoveCommand.test.ts`.
// Truth: tool/ts2dart/_batch454_truth.cjs -> batch454_truth.json (real TS with
// a fake identity viewModel matching the source test's non-wrapping editor).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/event.dart' show Event;
import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/editor/common/config/editor_configuration.dart'
    show IEditorConfiguration;
import '../lib/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption, IComputedEditorOptions;
import '../lib/src/monaco/editor/common/coordinates_converter.dart'
    show ICoordinatesConverter, ITextModelForCoordinatesConverter, IdentityCoordinatesConverter;
import '../lib/src/monaco/editor/common/core/position.dart' show Position;
import '../lib/src/monaco/editor/common/core/range.dart' show Range;
import '../lib/src/monaco/editor/common/core/selection.dart' show Selection;
import '../lib/src/monaco/editor/common/cursor/cursor_move_commands.dart'
    show
        CursorMove,
        CursorMoveCommands,
        ITextModelForCursorMoveCommands,
        IViewModelForCursorMoveCommands,
        RawArguments;
import '../lib/src/monaco/editor/common/cursor_common.dart'
    show
        CursorConfiguration,
        CursorState,
        SelectionStartKind,
        SingleCursorState;
import '../lib/src/monaco/editor/common/languages/language_configuration.dart'
    show
        AutoClosingPairs,
        LanguageConfiguration,
        StandardAutoClosingPairConditional;
import '../lib/src/monaco/editor/common/languages/language_configuration_registry.dart'
    show
        ILanguageConfigurationServiceForRegistry,
        LanguageConfigurationServiceChangeEvent,
        ResolvedLanguageConfiguration;
import '../lib/src/monaco/editor/common/model.dart'
    show
        EndOfLinePreference,
        TextDirection,
        TextModelResolvedOptions,
        TextModelResolvedOptionsSource;
import '../lib/src/monaco/editor/common/view_model.dart';

class _LayoutInfo {
  const _LayoutInfo(this.height);
  final int height;
}

class _FontInfo {
  const _FontInfo();
  int get lineHeight => 20;
  num get typicalHalfwidthCharacterWidth => 10;
}

class _ComputedOptionsMock implements IComputedEditorOptions {
  static final Map<Object, Object?> defaults = <Object, Object?>{
    EditorOption.layoutInfo: const _LayoutInfo(1000),
    EditorOption.fontInfo: const _FontInfo(),
    EditorOption.readOnly: false,
    EditorOption.stickyTabStops: false,
    EditorOption.useTabStops: false,
    EditorOption.trimWhitespaceOnDelete: true,
    EditorOption.wordSeparators: r'[](){}<>/\,~*+-=#>^|',
    EditorOption.emptySelectionClipboard: true,
    EditorOption.copyWithSyntaxHighlighting: true,
    EditorOption.multiCursorMergeOverlapping: true,
    EditorOption.multiCursorPaste: 'spread',
    EditorOption.multiCursorLimit: 1000,
    EditorOption.autoClosingBrackets: 'languageDefined',
    EditorOption.autoClosingComments: 'languageDefined',
    EditorOption.autoClosingQuotes: 'languageDefined',
    EditorOption.autoClosingDelete: 'always',
    EditorOption.autoClosingOvertype: 'auto',
    EditorOption.autoSurround: 'languageDefined',
    EditorOption.autoIndent: 0,
    EditorOption.wordSegmenterLocales: <String>[],
    EditorOption.overtypeOnPaste: false,
  };

  @override
  Object? get(Object id) => defaults[id];
}

class _ConfigMock implements IEditorConfiguration {
  @override
  IComputedEditorOptions get options => _ComputedOptionsMock();

  @override
  bool get isSimpleWidget => false;

  @override
  void dispose() {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('unexpected member: ${invocation.memberName}');
}

/// Overrides the auto-closing pair accessor so the cross-library
/// `StandardAutoClosingPairConditional` identity mismatch (characterPair.dart
/// vs languageConfiguration.dart) cannot surface for an empty configuration.
class _EmptyResolvedConfig extends ResolvedLanguageConfiguration {
  _EmptyResolvedConfig(String id) : super(id, LanguageConfiguration());

  @override
  AutoClosingPairs getAutoClosingPairs() =>
      AutoClosingPairs(<StandardAutoClosingPairConditional>[]);
}

class _NoopLangConfig implements ILanguageConfigurationServiceForRegistry {
  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      _EmptyResolvedConfig(languageId);

  @override
  Event<Object> get onDidChange => (listener, [thisArgs, disposables]) =>
      _NoopDisposable();

  @override
  IDisposable registerConfiguration(String languageId, Object configuration,
          [int? priority]) =>
      _NoopDisposable();
}

class _NoopDisposable implements IDisposable {
  const _NoopDisposable();
  @override
  void dispose() {}
}

const List<String> _text = <String>[
  '    \tMy First Line\t ',
  '\tMy Second Line',
  '    Third Line🐶',
  '',
  '1',
];

class _Model
    implements
        ITextModelForCursorMoveCommands,
        ITextModelForCoordinatesConverter {
  @override
  int getLineCount() => _text.length;

  @override
  String getLineContent(int lineNumber) => _text[lineNumber - 1];

  @override
  int getLineMinColumn(int lineNumber) => 1;

  @override
  int getLineMaxColumn(int lineNumber) => _text[lineNumber - 1].length + 1;

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) {
    final String line = _text[lineNumber - 1];
    int i = 0;
    while (i < line.length &&
        (line.codeUnitAt(i) == 32 || line.codeUnitAt(i) == 9)) {
      i++;
    }
    return i + 1;
  }

  @override
  int getLineLastNonWhitespaceColumn(int lineNumber) {
    final String line = _text[lineNumber - 1];
    int i = line.length;
    while (i > 0 &&
        (line.codeUnitAt(i - 1) == 32 || line.codeUnitAt(i - 1) == 9)) {
      i--;
    }
    return i;
  }

  @override
  int getLineLength(int lineNumber) => _text[lineNumber - 1].length;

  @override
  int getTextDirection(int lineNumber) => TextDirection.LTR;

  @override
  Position validatePosition(Position pos) => pos;

  @override
  Range validateRange(Range range) => range;

  @override
  Position normalizePosition(Position position, int affinity) => position;

  @override
  int getLineIndentColumn(int lineNumber) => 1;
}

class _ViewModel implements IViewModelForCursorMoveCommands {
  _ViewModel(this.cursorConfig)
      : model = _Model(),
        coordinatesConverter = IdentityCoordinatesConverter(_Model());

  @override
  final CursorConfiguration cursorConfig;

  @override
  final ITextModelForCursorMoveCommands model;

  @override
  final ICoordinatesConverter coordinatesConverter;

  @override
  int getLineCount() => model.getLineCount();

  @override
  String getLineContent(int lineNumber) => model.getLineContent(lineNumber);

  @override
  int getLineMinColumn(int lineNumber) => model.getLineMinColumn(lineNumber);

  @override
  int getLineMaxColumn(int lineNumber) => model.getLineMaxColumn(lineNumber);

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) =>
      model.getLineFirstNonWhitespaceColumn(lineNumber);

  @override
  int getLineLastNonWhitespaceColumn(int lineNumber) =>
      model.getLineLastNonWhitespaceColumn(lineNumber);

  @override
  int getLineLength(int lineNumber) => _text[lineNumber - 1].length;

  @override
  int getTextDirection(int lineNumber) => TextDirection.LTR;

  @override
  List<Range> getHiddenAreas() => <Range>[];

  @override
  Range getCompletelyVisibleViewRange() => Range(1, 1, 5, 1);

  @override
  Position normalizePosition(Position position, int affinity) => position;

  @override
  int getLineIndentColumn(int lineNumber) => 1;
}

CursorConfiguration _makeConfig() => CursorConfiguration(
      'plaintext',
      TextModelResolvedOptions(TextModelResolvedOptionsSource(
        tabSize: 4,
        indentSize: 4,
        insertSpaces: true,
        defaultEOL: EndOfLinePreference.LF,
        trimAutoWhitespace: false,
        bracketPairColorizationOptions: null,
      )),
      _ConfigMock(),
      _NoopLangConfig(),
    );

CursorState _cursorAt(int line, int column) {
  final SingleCursorState state = SingleCursorState(
    Range(line, column, line, column),
    SelectionStartKind.Simple,
    0,
    Position(line, column),
    0,
  );
  return CursorState(state, state);
}

List<dynamic> _stateTuple(dynamic partial) {
  final SingleCursorState s =
      (partial as dynamic).modelState ?? (partial as dynamic).viewState as SingleCursorState;
  final Selection sel = s.selection;
  return <dynamic>[
    s.position.lineNumber,
    s.position.column,
    sel.selectionStartLineNumber,
    sel.selectionStartColumn,
    sel.positionLineNumber,
    sel.positionColumn,
  ];
}

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch454_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };
  final Map<String, dynamic> actual = <String, dynamic>{};
  void add(String name, Object? value) => actual[name] = value;

  final vm = _ViewModel(_makeConfig());

  List<dynamic>? move(int line, int column, int dir, int value, int unit) {
    final r = CursorMoveCommands.simpleMove(
        vm, <CursorState>[_cursorAt(line, column)], dir, false, value, unit);
    return r == null ? null : _stateTuple(r[0]);
  }

  List<dynamic>? viewport(int line, int column, int dir, int value) {
    final r = CursorMoveCommands.viewportMove(
        vm, <CursorState>[_cursorAt(line, column)], dir, false, value);
    return r == null ? null : _stateTuple(r[0]);
  }

  add('left_char', move(1, 8, CursorMove.Left, 1, CursorMove.Character));
  add('left_3chars', move(1, 8, CursorMove.Left, 3, CursorMove.Character));
  add('left_halfLine', move(1, 8, CursorMove.Left, 1, CursorMove.HalfLine));
  add('left_prevLine', move(2, 3, CursorMove.Left, 10, CursorMove.Character));
  add('right_char', move(1, 5, CursorMove.Right, 1, CursorMove.Character));
  add('right_6chars', move(1, 2, CursorMove.Right, 6, CursorMove.Character));
  add('right_halfLine', move(1, 4, CursorMove.Right, 1, CursorMove.HalfLine));
  add('right_nextLine', move(1, 8, CursorMove.Right, 100, CursorMove.Character));
  add('up_byView', move(3, 5, CursorMove.Up, 2, CursorMove.WrappedLine));
  add('up_byModel', move(3, 5, CursorMove.Up, 2, CursorMove.Line));
  add('down_byModel', move(3, 5, CursorMove.Down, 2, CursorMove.Line));
  add('wrappedLineStart', move(1, 8, CursorMove.WrappedLineStart, 1, CursorMove.None));
  add('wrappedLineFirstNonWhitespace',
      move(1, 8, CursorMove.WrappedLineFirstNonWhitespaceCharacter, 1, CursorMove.None));
  add('wrappedLineEnd', move(1, 8, CursorMove.WrappedLineEnd, 1, CursorMove.None));
  add('wrappedLineLastNonWhitespace',
      move(1, 8, CursorMove.WrappedLineLastNonWhitespaceCharacter, 1, CursorMove.None));
  add('wrappedLineCenter', move(1, 8, CursorMove.WrappedLineColumnCenter, 1, CursorMove.None));
  add('viewPortTop', viewport(3, 5, CursorMove.ViewPortTop, 1));
  add('viewPortTop3', viewport(3, 5, CursorMove.ViewPortTop, 3));
  add('viewPortBottom', viewport(3, 5, CursorMove.ViewPortBottom, 1));
  add('viewPortBottom3', viewport(3, 5, CursorMove.ViewPortBottom, 3));
  add('viewPortCenter', viewport(3, 5, CursorMove.ViewPortCenter, 1));

  List<dynamic>? parse(String to,
      {String? by, int? value, bool? select, bool? noHistory}) {
    final r = CursorMove.parse(RawArguments(
        to: to, by: by, value: value, select: select, noHistory: noHistory));
    return r == null
        ? null
        : <dynamic>[r.direction, r.unit, r.select, r.value, r.noHistory];
  }

  add('parse_left', parse('left'));
  add('parse_up_folded',
      parse('up', by: 'foldedLine', value: 3, select: true, noHistory: true));
  add('parse_badTo', parse('nonsense'));
  add('parse_empty', parse(''));
  add('parse_zeroValue', parse('down', by: 'line', value: 0));

  test('CursorMoveCommands / CursorMove match the real TS results', () {
    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}
