// 1:1 replay of formattingEdit.ts.
// Truth: tool/ts2dart/_batch496_truth.cjs -> batch496_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/core/edit_operation.dart'
    show ISingleEditOperation;
import '../lib/src/monaco/editor/common/core/range.dart' show IRange, Range;
import '../lib/src/monaco/editor/contrib/format/browser/formatting_edit.dart'
    show FormattingEdit;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch496_truth.json').readAsStringSync())
        as Map<String, dynamic>);

List<int> _r(IRange r) =>
    <int>[r.startLineNumber, r.startColumn, r.endLineNumber, r.endColumn];

class _Edit implements ISingleEditOperation {
  _Edit(this.range, this.text, [this.eol]);

  @override
  IRange range;

  @override
  String? text;

  int? eol;

  @override
  bool? forceMoveMarkers;
}

class _Model {
  _Model(this.calls);
  final List<Object?> calls;

  void pushEOL(int eol) => calls.add('eol:$eol');
  IRange validateRange(IRange range) => range;
  IRange getFullModelRange() => Range(1, 1, 3, 1);
}

class _Editor {
  _Editor(this.calls);

  final List<Object?> calls;

  bool hasModel() => true;
  _Model getModel() => _Model(calls);
  int getScrollTop() => 0;
  int getContentHeight() => 100;
  bool hasPendingScrollAnimation() => false;
  List<IRange> getVisibleRanges() => <IRange>[];
  Object? getPosition() => null;

  void pushUndoStop() => calls.add('undoStop');

  void executeEdits(String source, List<ISingleEditOperation> edits) {
    calls.add(<String, Object?>{
      'src': source,
      'edits': edits
          .map((ISingleEditOperation e) => <String, Object?>{
                'range': _r(e.range),
                'text': e.text,
                if (e.forceMoveMarkers != null) 'force': e.forceMoveMarkers,
              })
          .toList(),
    });
  }
}

List<Object?> _scenario(List<_Edit> edits, bool undo) {
  final List<Object?> calls = <Object?>[];
  FormattingEdit.execute(_Editor(calls), edits, undo);
  return calls;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      (raw as List<dynamic>)[0] as String: raw[1],
  };

  test('FormattingEdit matches real TS truth', () {
    expect(
      _scenario(<_Edit>[
        _Edit(Range(1, 2, 1, 5), 'abc', 1),
        _Edit(Range(2, 1, 2, 3), 'de'),
      ], true),
      expected['eolAndText'],
      reason: 'eolAndText',
    );
    expect(
      _scenario(<_Edit>[_Edit(Range(1, 1, 3, 1), 'all')], true),
      expected['fullModelReplace'],
      reason: 'fullModelReplace',
    );
    expect(
      _scenario(<_Edit>[_Edit(Range(1, 2, 1, 5), 'abc')], false),
      expected['noUndoStops'],
      reason: 'noUndoStops',
    );
    expect(
      _scenario(<_Edit>[
        _Edit(Range(1, 1, 1, 1), null),
        _Edit(Range(1, 2, 1, 5), null),
      ], true),
      expected['skipMissingText'],
      reason: 'skipMissingText',
    );
  });
}
