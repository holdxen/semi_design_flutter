// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/quickAccess/test/browser/gotoLineQuickAccess.test.ts
// Truth: tool/ts2dart/_batch623_truth.cjs -> batch623_truth.json
// ---------------------------------------------------------------------------

import 'dart:convert';
import 'dart:io';

import '../../../../../base/common/event.dart' show Event;
import '../../../../../base/common/lifecycle.dart' show IDisposable;
import '../../../../common/core/position.dart' show Position;
import '../../../quickAccess/browser/goto_line_quick_access.dart'
    show AbstractGotoLineQuickAccessProvider;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch623_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Options {
  final int tabSize = 4;
}

class _Model {
  _Model(this.lines);
  final List<String> lines;
  String get value => lines.join('\n');
  int getValueLength() => value.length;
  int getLineCount() => lines.length;
  String getLineContent(int n) => n >= 1 && n <= lines.length ? lines[n - 1] : '';
  int getLineMaxColumn(int n) => getLineContent(n).length + 1;
  Object getOptions() => _Options();
  Position getPositionAt(int offset) {
    int left = offset;
    for (int i = 0; i < lines.length; i++) {
      final int len = lines[i].length;
      if (left <= len) return Position(i + 1, left + 1);
      left -= len + 1;
    }
    return Position(lines.length, lines.last.length + 1);
  }
}

class _Editor {
  _Editor(this.model);
  final _Model model;
  Object getModel() => model;
}

class _Storage {
  _Storage(this.zeroBased);
  final bool zeroBased;
  bool getBoolean(Object key, Object scope, bool fallback) => zeroBased;
  void store(Object key, Object value, Object scope, Object target) {}
}

class _Provider extends AbstractGotoLineQuickAccessProvider {
  _Provider(this.zeroBased);
  final bool zeroBased;
  @override
  Object get storageService => _Storage(zeroBased);
  @override
  Object? get activeTextEditorControl => null;
  @override
  final Event<Object> onDidActiveTextEditorControlChange =
      (dynamic listener, [dynamic a, dynamic b]) => _NoDisposable();
  Object? parseForTest(Object editor, String value) => parsePosition(editor, value);
}

class _NoDisposable implements IDisposable {
  @override
  void dispose() {}
}

Object? _norm(Object? value) {
  if (value is Map && value.containsKey('lineNumber')) {
    return <Object?>[value['lineNumber'], value['column']];
  }
  return value;
}

/// 1:1 replay of the official `AbstractGotoLineQuickAccessProvider` suite.
void runAll() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  final List<String> lines = <String>[
    'line 1', 'line 2', 'line 3', 'line 4', 'line 5'
  ];
  final List<String> tabLines = <String>[
    '\tline 1', '\t\tline 2', '\tline 3'
  ];

  void check(String input, Object? truthValue, bool zeroBased,
      List<String> modelLines) {
    final _Provider provider = _Provider(zeroBased);
    final Object editor = _Editor(_Model(modelLines));
    final Object? actual = _norm(provider.parseForTest(editor, input));
    if (actual.toString() != truthValue.toString()) {
      throw StateError(
          'gotoLineQuickAccess $input (zeroBased=$zeroBased): expected $truthValue, got $actual');
    }
  }

  for (final dynamic raw in (expected['parse'] as List<dynamic>)) {
    final List<dynamic> e = raw as List<dynamic>;
    check(e[0] as String, e[1], false, lines);
  }
  for (final dynamic raw in (expected['zero'] as List<dynamic>)) {
    final List<dynamic> e = raw as List<dynamic>;
    check(e[0] as String, e[1], true, lines);
  }
  for (final dynamic raw in (expected['tabs'] as List<dynamic>)) {
    final List<dynamic> e = raw as List<dynamic>;
    check(e[0] as String, e[1], false, tabLines);
  }
}
