// 1:1 replay of editor/browser/view_parts/minimap/minimapDirtyRows.ts.
// Truth: tool/ts2dart/_batch612_truth.cjs -> batch612_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/browser/view_parts/minimap/minimap_dirty_rows.dart'
    show ICanvasTarget, IDirtyRows, RecordedFrame, RowSignatures;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch612_truth.json').readAsStringSync())
        as Map<String, dynamic>);

Object? _normRows(Object? value) => (value as List<dynamic>).cast<Object?>();

Object? _normDirty(Object? value) {
  if (value == null) return null;
  if (value is IDirtyRows) {
    return <String, Object?>{'start': value.start, 'end': value.end};
  }
  final Map<String, dynamic> m = value as Map<String, dynamic>;
  return <String, Object?>{'start': m['start'], 'end': m['end']};
}

class _Target implements ICanvasTarget {
  _Target(this.events);
  final List<Object?> events;
  @override
  String _fillStyle = '';
  @override
  set fillStyle(String value) => _fillStyle = value;
  @override
  void fillRect(num x, num y, num width, num height) =>
      events.add(<Object?>['fillRect', x, y, width, height]);
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('RowSignatures diff matches real TS truth', () {
    final RowSignatures a = RowSignatures(5)..add(0, 5, 'rect:red:0:10', true);
    final RowSignatures b = RowSignatures(5)..add(0, 5, 'rect:red:0:10', true);
    final RowSignatures c = RowSignatures(5)..add(2, 2, 'text', false);
    expect(_normDirty(RowSignatures.diff(a, b)), expected['same']);
    expect(_normDirty(RowSignatures.diff(a, c)), expected['changed']);
    expect(_normDirty(RowSignatures.diff(null, c)), expected['noPrevious']);
    expect(_normDirty(RowSignatures.diff(a, RowSignatures(3))),
        expected['differentHeight']);
    expect(_normDirty(RowSignatures.diff(null, RowSignatures(0))),
        expected['empty']);
    final RowSignatures partial = RowSignatures(4)..add(0.5, 2, 'p', true);
    expect(_normRows(partial.rowsForTest), expected['partialCoverage']);
  });

  test('RecordedFrame replay matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    final RecordedFrame frame = RecordedFrame(5);
    frame.fillRect('red', 0, 0, 10, 2);
    frame.fillRect('blue', 0, 2, 10, 2);
    frame.add(4, 1, 'custom', true, (ICanvasTarget target) => events.add('custom'));
    final _Target target = _Target(events);
    frame.replay(target, const IDirtyRows(1, 2));
    expect(events, expected['replayPartial']);
    events.clear();
    frame.replay(target, const IDirtyRows(4, 5));
    expect(events, expected['replayCustom']);
  });
}
