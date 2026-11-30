// 1:1 replay of diffEditor/utils/editorGutter.ts.
// Truth: tool/ts2dart/_batch517_truth.cjs -> batch517_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/browser/dom.dart' as dom show DomElement, document;
import '../lib/src/monaco/base/common/event.dart' show Emitter;
import '../lib/src/monaco/editor/browser/widget/diff_editor/utils/editor_gutter.dart'
    show EditorGutter, IGutterItemProvider, IGutterItemView;
import '../lib/src/monaco/editor/common/core/ranges/line_range.dart'
    show LineRange;
import '../lib/src/monaco/editor/common/core/ranges/offset_range.dart'
    show OffsetRange;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch517_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Range {
  _Range(this.startLineNumber, this.endLineNumber);
  final int startLineNumber;
  final int endLineNumber;
}

class _Model {
  int getLineCount() => 30;
}

class _Editor {
  final Emitter<Object> _scroll = Emitter<Object>();
  final Emitter<Object> _model = Emitter<Object>();
  final Emitter<Object> _zones = Emitter<Object>();
  final Emitter<Object> _content = Emitter<Object>();
  final _Model _m = _Model();

  Object get onDidScrollChange => _scroll.event;
  Object get onDidChangeModel => _model.event;
  Object get onDidChangeViewZones => _zones.event;
  Object get onDidContentSizeChange => _content.event;
  int getScrollTop() => 30;
  bool hasModel() => true;
  List<_Range> getVisibleRanges() => <_Range>[_Range(1, 20)];
  Object getModel() => _m;
  int getTopForLineNumber(int lineNumber, [bool? includeWhitespace]) => lineNumber * 10;
  int getBottomForLineNumber(int lineNumber, [bool? includeWhitespace]) =>
      lineNumber * 10 + 5;
}

class _Item {
  _Item(this.id, this.range);
  final String id;
  final LineRange range;
}

class _View implements IGutterItemView {
  @override
  void layout(OffsetRange itemRange, OffsetRange viewRange) {}
  @override
  void dispose() {}
}

class _Provider implements IGutterItemProvider {
  @override
  List<Object> getIntersectingGutterItems(LineRange range, Object reader) =>
      <Object>[
        _Item('a', LineRange(2, 5)),
        _Item('b', LineRange(10, 15)),
      ];

  @override
  IGutterItemView createView(Object item, Object target) => _View();
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('EditorGutter matches real TS truth', () {
    final dom.DomElement node = dom.document.createElement('div');
    node.clientHeight = 200;
    final EditorGutter gutter = EditorGutter(_Editor(), node, _Provider());
    final Map<String, Object?> truthCase =
        expected['render'] as Map<String, Object?>;
    final List<dynamic> expectedChildren =
        (truthCase['children'] as List<dynamic>);
    expect(node.childNodes.length, expectedChildren.length, reason: 'children');
    for (int i = 0; i < expectedChildren.length; i++) {
      final Map<String, Object?> exp =
          expectedChildren[i] as Map<String, Object?>;
      final dynamic actual = node.childNodes[i];
      expect(Map<String, String>.from(actual.style), exp['style'], reason: 'child $i');
    }
    gutter.dispose();
  });
}
