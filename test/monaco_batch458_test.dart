// 1:1 replay of `editor/contrib/lines_operations/test/browser/moveLinesCommand.test.ts`.
// Truth: tool/ts2dart/_batch458_truth.cjs -> batch458_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/event.dart' show Event;
import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/editor/common/config/editor_options.dart'
    show EditorAutoIndentStrategy;
import '../lib/src/monaco/editor/common/core/range.dart' show IRange;
import '../lib/src/monaco/editor/common/core/selection.dart' show Selection;
import '../lib/src/monaco/editor/common/languages/language_configuration_registry.dart'
    show ILanguageConfigurationServiceForRegistry, ResolvedLanguageConfiguration;
import '../lib/src/monaco/editor/common/languages/language_configuration.dart'
    show LanguageConfiguration;
import '../lib/src/monaco/editor/common/model.dart'
    show TextModelResolvedOptions, TextModelResolvedOptionsSource;
import '../lib/src/monaco/editor/contrib/lines_operations/browser/move_lines_command.dart'
    show
        IEditOperationBuilderForMoveLines,
        ICursorStateComputerDataForMoveLines,
        ITextModelForMoveLines,
        MoveLinesCommand;

class _NoopDisposable implements IDisposable {
  const _NoopDisposable();
  @override
  void dispose() {}
}

class _Service implements ILanguageConfigurationServiceForRegistry {
  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      ResolvedLanguageConfiguration(languageId, LanguageConfiguration());

  @override
  Event<Object> get onDidChange => (listener, [thisArgs, disposables]) =>
      const _NoopDisposable();

  @override
  IDisposable registerConfiguration(String languageId, Object configuration,
          [int? priority]) =>
      const _NoopDisposable();
}

class _Tokenization {
  bool isCheapToTokenize(int lineNumber) => true;

  Object getLineTokens(int lineNumber) =>
      throw UnsupportedError('unexpected getLineTokens');

  void forceTokenization(int lineNumber) {}
}

class _Model implements ITextModelForMoveLines {
  _Model(this.lines);

  final List<String> lines;

  @override
  int getLineCount() => lines.length;

  @override
  String getLineContent(int lineNumber) => lines[lineNumber - 1];

  @override
  int getLineMaxColumn(int lineNumber) => lines[lineNumber - 1].length + 1;

  @override
  TextModelResolvedOptions getOptions() => TextModelResolvedOptions(
        TextModelResolvedOptionsSource(
          tabSize: 4,
          indentSize: 4,
          insertSpaces: true,
          defaultEOL: 1,
          trimAutoWhitespace: false,
          bracketPairColorizationOptions: null,
        ),
      );

  @override
  Object get tokenization => _Tokenization();

  @override
  String getLanguageId() => 'test';

  @override
  String getLanguageIdAtPosition(int lineNumber, int column) => 'test';
}

class _Builder implements IEditOperationBuilderForMoveLines {
  final List<List<dynamic>> ops = <List<dynamic>>[];
  Selection? tracked;

  @override
  void addEditOperation(IRange range, String? text) {
    ops.add(<dynamic>[
      range.startLineNumber,
      range.startColumn,
      range.endLineNumber,
      range.endColumn,
      text,
    ]);
  }

  @override
  String trackSelection(Selection selection) {
    tracked = selection;
    return '0';
  }
}

class _Helper implements ICursorStateComputerDataForMoveLines {
  _Helper(this.selection);
  final Selection selection;

  @override
  Selection getTrackedSelection(String id) => selection;
}

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch458_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

Map<String, dynamic> _run(List<String> lines, List<int> sel, bool down,
    int autoIndent) {
  final model = _Model(lines);
  final command = MoveLinesCommand(
    Selection(sel[0], sel[1], sel[2], sel[3]),
    down,
    autoIndent,
    _Service(),
  );
  final builder = _Builder();
  command.getEditOperations(model, builder);
  final Selection cursor = command.computeCursorState(
      model, _Helper(builder.tracked!));
  return <String, dynamic>{
    'ops': builder.ops,
    'cursor': <dynamic>[
      cursor.selectionStartLineNumber,
      cursor.selectionStartColumn,
      cursor.positionLineNumber,
      cursor.positionColumn,
    ],
  };
}

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };
  final Map<String, dynamic> actual = <String, dynamic>{};
  void add(String name, Object? value) => actual[name] = value;

  const int adv = EditorAutoIndentStrategy.Advanced;
  const int full = EditorAutoIndentStrategy.Full;
  const List<String> lines = <String>[
    'first',
    'second line',
    'third line',
    'fourth line',
    'fifth',
  ];

  add('firstUpDisabled', _run(lines, <int>[1, 1, 1, 1], false, adv));
  add('lastDownDisabled', _run(lines, <int>[5, 1, 5, 1], true, adv));
  add('downMiddle', _run(lines, <int>[2, 1, 2, 1], true, adv));
  add('upMiddle', _run(lines, <int>[3, 1, 3, 1], false, adv));
  add('downEmpty', _run(<String>['a', '', 'c'], <int>[2, 1, 2, 1], true, adv));
  add('downBothEmpty', _run(<String>['a', '', ''], <int>[2, 1, 2, 1], true, adv));
  add('downMultiEndCol1', _run(lines, <int>[2, 1, 3, 1], true, adv));
  add('downMiddleFullNoRules', _run(lines, <int>[2, 1, 2, 1], true, full));

  test('MoveLinesCommand matches the real TS results', () {
    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}
