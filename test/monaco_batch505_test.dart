// 1:1 replay of gotoLineQuickAccess.ts.
// Truth: tool/ts2dart/_batch505_truth.cjs -> batch505_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/contrib/quick_access/browser/goto_line_quick_access.dart'
    show AbstractGotoLineQuickAccessProvider;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch505_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Pos {
  _Pos(this.lineNumber, this.column);
  final int lineNumber;
  final int column;
}

class _Options {
  final int tabSize = 4;
}

class _Model {
  _Model(this.lines);

  final List<String> lines;

  int getLineCount() => lines.length;
  int getValueLength() => lines.join('\n').length;
  String getLineContent(int n) => lines[n - 1];
  int getLineMaxColumn(int n) => lines[n - 1].length + 1;
  _Options getOptions() => _Options();

  _Pos getPositionAt(int offset) {
    int rest = offset;
    for (int i = 0; i < lines.length; i++) {
      if (rest <= lines[i].length) return _Pos(i + 1, rest + 1);
      rest -= lines[i].length + 1;
    }
    return _Pos(lines.length, lines.last.length + 1);
  }
}

class _Storage {
  _Storage(this.zero);
  final bool zero;
  void store(Object key, Object value, Object scope, Object target) {}
  bool getBoolean(Object key, Object scope, bool defaultValue) => zero;
}

class _Editor {
  _Editor(this.model);
  final _Model model;
  _Model getModel() => model;
}

class _Provider extends AbstractGotoLineQuickAccessProvider {
  _Provider(this.storageService);
  @override
  final Object storageService;

  @override
  dynamic noSuchMethod(Invocation inv) => null;
}

Map<String, Object?> _scenario(String value, bool zero) {
  final _Model model = _Model(<String>['first line', 'second\tline', 'third']);
  final _Provider provider = _Provider(_Storage(zero));
  return provider.parsePosition(_Editor(model), value);
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  final Map<String, List<Object>> inputs = <String, List<Object>>{
    'line': <Object>['2', false],
    'lineCol': <Object>['2:3', false],
    'lineHash': <Object>['2#4', false],
    'lineComma': <Object>['2,5', false],
    'invalid': <Object>['abc', false],
    'negativeLine': <Object>['-1', false],
    'negativeCol': <Object>['2:-2', false],
    'offset': <Object>[':3', false],
    'offsetZero': <Object>[':3', true],
    'offsetNeg': <Object>[':-2', false],
    'offsetPrompt': <Object>[':abc', false],
  };

  test('GotoLineQuickAccess parsePosition matches real TS truth', () {
    for (final MapEntry<String, List<Object>> entry in inputs.entries) {
      expect(
        _scenario(entry.value[0] as String, entry.value[1] as bool),
        expected[entry.key],
        reason: entry.key,
      );
    }
  });
}
