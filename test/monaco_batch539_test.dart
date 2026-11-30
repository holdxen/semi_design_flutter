// 1:1 replay of editor/contrib/suggest/browser/suggestOvertypingCapturer.ts.
// Truth: tool/ts2dart/_batch539_truth.cjs -> batch539_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/event.dart' show Emitter;
import '../lib/src/monaco/editor/contrib/suggest/browser/suggest_overtyping_capturer.dart'
    show OvertypingCapturer, OvertypedInfo;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch539_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Selection {
  _Selection(this.startLineNumber, this.startColumn, this.endLineNumber,
      this.endColumn);
  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;
  bool isEmpty() => startLineNumber == endLineNumber && startColumn == endColumn;
}

_Selection sel(int sl, int sc, int el, int ec) => _Selection(sl, sc, el, ec);

class _Model {
  _Model({this.length = 4});
  final int length;
  int getValueLengthInRange(Object range) => length;
  String getValueInRange(_Selection range) =>
      'v${range.startLineNumber}:${range.startColumn}';
}

class _Editor {
  _Editor({bool hasModel = true, this.selections, this.length = 4})
      : _hasModel = hasModel,
        model = _Model(length: length);
  final bool _hasModel;
  final int length;
  List<_Selection>? selections;
  final _Model model;
  final Emitter<Object> willType = Emitter<Object>();
  Object get onWillType => willType.event;
  bool hasModel() => _hasModel;
  List<_Selection> getSelections() =>
      selections ?? <_Selection>[sel(1, 1, 1, 1)];
  Object getModel() => model;
}

class _SuggestModel {
  final Emitter<Object> trigger = Emitter<Object>();
  final Emitter<Object> cancel = Emitter<Object>();
  Object get onDidTrigger => trigger.event;
  Object get onDidCancel => cancel.event;
}

Object? _encode(OvertypedInfo? info) => info == null
    ? null
    : <String, Object?>{'value': info.value, 'multiline': info.multiline};

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  for (final MapEntry<String, Object?> entry in expected.entries) {
    test('OvertypingCapturer ${entry.key} matches real TS truth', () {
      final String name = entry.key;
      late _Editor editor;
      if (name == 'capture') {
        editor = _Editor(selections: <_Selection>[sel(1, 1, 1, 4), sel(2, 1, 3, 2)]);
      } else if (name == 'tooLong') {
        editor = _Editor(
            selections: <_Selection>[sel(1, 1, 1, 4)], length: 51201);
      } else if (name != 'empty') {
        editor = _Editor(
            hasModel: name != 'noModel',
            selections: <_Selection>[sel(1, 1, 1, 4)]);
      } else {
        editor = _Editor();
      }
      final _SuggestModel suggest = _SuggestModel();
      final OvertypingCapturer capturer =
          OvertypingCapturer(editor, suggest);

      if (name == 'locked') suggest.trigger.fire(<String, Object?>{});
      editor.willType.fire(<String, Object?>{});
      if (name == 'clear') {
        editor.selections = <_Selection>[sel(1, 1, 1, 1)];
        editor.willType.fire(<String, Object?>{});
      }
      final int count = (entry.value as List<dynamic>).length;
      final List<Object?> actual = <Object?>[
        for (int i = 0; i < count; i++) _encode(capturer.getLastOvertypedInfo(i)),
      ];
      expect(actual, entry.value, reason: name);
      capturer.dispose();
    });
  }
}
