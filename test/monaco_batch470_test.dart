// 1:1 replay of tokenization.ts + lineSelection.ts action run behavior.
// Truth: tool/ts2dart/_batch470_truth.cjs -> batch470_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/cursor_common.dart' show CursorState;
import '../lib/src/monaco/editor/contrib/line_selection/browser/line_selection.dart'
    show ExpandLineSelectionAction, ExpandLinesSelectionArgs;
import '../lib/src/monaco/editor/contrib/tokenization/browser/tokenization.dart'
    show ForceRetokenizeAction;
import '../lib/src/monaco/platform/instantiation/common/instantiation.dart'
    show ServiceIdentifier, ServicesAccessor;

class _Accessor implements ServicesAccessor {
  @override
  Object? get(ServiceIdentifier id) => null;
}

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch470_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

class _Tokenization {
  _Tokenization(this.calls);
  final List<String> calls;
  void resetTokenization() => calls.add('reset');
  void forceTokenization(int n) => calls.add('force:$n');
}

class _Model {
  _Model(this.calls);
  final List<String> calls;
  int getLineCount() => 7;
  Object get tokenization => _Tokenization(calls);
}

class _TokenEditor {
  _TokenEditor(this.has, this.calls);
  final bool has;
  final List<String> calls;
  bool hasModel() => has;
  Object getModel() => _Model(calls);
}

class _ViewModel {
  _ViewModel(this.calls);
  final List<String> calls;
  Object get model => this;
  void pushStackElement() => calls.add('push');
  List<CursorState> getCursorStates() => <CursorState>[];
  void setCursorStates(Object? src, int reason, Object states) =>
      calls.add('set:$src:$reason');
  void revealAllCursors(Object? src, bool b) =>
      calls.add('reveal:$src:$b');
}

class _LineEditor {
  _LineEditor(this.has, this.calls);
  final bool has;
  final List<String> calls;
  bool hasModel() => has;
  Object getViewModel() => _ViewModel(calls);
}

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };

  test('contrib action run behavior matches the real TS results', () {
    final Map<String, Object?> actual = <String, Object?>{};
    for (final bool hasModel in <bool>[true, false]) {
      final List<String> tokenCalls = <String>[];
      ForceRetokenizeAction()
          .run(Object(), _TokenEditor(hasModel, tokenCalls));
      actual['token_${hasModel ? 'withModel' : 'noModel'}'] =
          tokenCalls.where((String c) => !c.startsWith('force')).toList();

      final List<String> lineCalls = <String>[];
      ExpandLineSelectionAction().run(
          _Accessor(), _LineEditor(hasModel, lineCalls),
          ExpandLinesSelectionArgs(source: 'test'));
      actual['line_${hasModel ? 'withModel' : 'noModel'}'] = lineCalls;
    }

    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}
