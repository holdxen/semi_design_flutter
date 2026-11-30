// 1:1 replay of editor/browser/editorDom.ts: page/client coordinate
// conversions, scaled editor coordinates and DynamicCssRules refcounting.
// Truth: _batch679_truth.cjs -> batch679_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/themables.dart'
    show ThemeColor;
import 'package:semi_design_flutter/src/monaco/editor/browser/editor_dom.dart'
    show
        ClientCoordinates,
        CoordinatesRelativeToEditor,
        DynamicCssRules,
        EditorPagePosition,
        PageCoordinates,
        createCoordinatesRelativeToEditor,
        createEditorPagePosition;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch679_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = _loadTruth();

Map<String, Object?> _loadTruth() {
  final Map<String, Object?> t = <String, Object?>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    t[entry[0] as String] = entry[1];
  }
  return t;
}

void expectTruth(String name, Object? actual) {
  expect(actual, equals(_t[name]), reason: name);
}

class _Window {
  _Window(this.scrollX, this.scrollY);
  final num scrollX;
  final num scrollY;
}

class _PageRect {
  _PageRect(this.left, this.top, this.width, this.height);
  final num left;
  final num top;
  final num width;
  final num height;
}

class _Node {
  _Node(this.offsetWidth, this.offsetHeight);
  final num offsetWidth;
  final num offsetHeight;
}

class _Editor {
  _Editor(this.container);
  final Object container;
  Object getContainerDomNode() => container;
}

void main() {
  test('page/client coordinate conversions', () {
    final _Window window = _Window(10, 20);
    final ClientCoordinates c = PageCoordinates(100, 200).toClientCoordinates(window);
    expectTruth('pageToClient', <String, Object?>{'x': c.clientX, 'y': c.clientY});
    final PageCoordinates back = c.toPageCoordinates(window);
    expectTruth('clientToPage', <String, Object?>{'x': back.x, 'y': back.y});
  });

  test('editor page position and transform scaling', () {
    final _Node node = _Node(100, 50);
    final EditorPagePosition pagePos = createEditorPagePosition(node,
        (dynamic n) => _PageRect(30, 40, 200, 100));
    expectTruth('editorPagePosition', <String, Object?>{
      'x': pagePos.x,
      'y': pagePos.y,
      'width': pagePos.width,
      'height': pagePos.height,
    });
    final CoordinatesRelativeToEditor rel = createCoordinatesRelativeToEditor(
        node, pagePos, PageCoordinates(130, 90));
    expectTruth('scaledCoordinates', <String, Object?>{'x': rel.x, 'y': rel.y});
    final CoordinatesRelativeToEditor rel2 = createCoordinatesRelativeToEditor(
        _Node(200, 100), pagePos, PageCoordinates(130, 90));
    expectTruth('unscaledCoordinates', <String, Object?>{'x': rel2.x, 'y': rel2.y});
  });

  test('dynamic CSS rule refcounting', () {
    final List<String> inserted = <String>[];
    final DynamicCssRules rules = DynamicCssRules(
      _Editor(<String, Object?>{'shadow': false}),
      onStyleCreated: (String css) => inserted.add(css),
    );
    final Object ref1 = rules.createClassNameRef(<String, Object?>{
      'border': '1px solid red',
      'fontWeight': 'bold',
    });
    final Object ref2 = rules.createClassNameRef(<String, Object?>{
      'border': '1px solid red',
      'fontWeight': 'bold',
    });
    final Object ref3 = rules.createClassNameRef(<String, Object?>{
      'borderColor': ThemeColor('red'),
    });
    String className(Object ref) => (ref as dynamic).className as String;
    expectTruth('cssRefs', <String, Object?>{
      'sameClass': className(ref1) == className(ref2),
      'differentClass': className(ref1) != className(ref3),
      'inserted': inserted.toList(),
    });
    (ref1 as dynamic).dispose();
    (ref2 as dynamic).dispose();
    expectTruth('cssAfterDispose', <String, Object?>{'count': inserted.length});
    rules.dispose();
    expectTruth('cssAfterRulesDispose', <String, Object?>{'inserted': inserted.length});
  });
}
