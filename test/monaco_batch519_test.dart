// 1:1 replay of diffEditor/features/overviewRulerFeature.ts.
// Truth: tool/ts2dart/_batch519_truth.cjs -> batch519_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/browser/dom.dart' as dom show DomElement, document;
import '../lib/src/monaco/editor/browser/widget/diff_editor/features/overview_ruler_feature.dart'
    show OverviewRulerFeature;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch519_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Value {
  _Value(this.value);
  final Object? value;
  Object? read([Object? reader]) => value;
}

class _Editor {
  Object get original => this;
  Object get modified => this;
  Object get onDidChangeViewZones => (dynamic l, [dynamic a, dynamic b]) => _Noop();
  Object get onDidChangeHiddenAreas => (dynamic l, [dynamic a, dynamic b]) => _Noop();
  Object createOverviewRuler(String name) => _Noop();
  void delegateVerticalScrollbarPointerDown(Object e) {}
  void delegateScrollFromMouseWheelEvent(Object e) {}
}

class _Noop {
  void dispose() {}
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  test('OverviewRulerFeature matches real TS truth', () {
    final dom.DomElement root = dom.document.createElement('div');
    final OverviewRulerFeature feature = OverviewRulerFeature(
      _Editor(), root, _Value(null), _Value(100), _Value(200), _Value(null), Object(),
    );
    final Map<String, Object?> truthCase =
        expected['constructor'] as Map<String, Object?>;
    expect(feature.width, truthCase['width'], reason: 'width');
    expect(root.classList.contains('has-diff-overview'), true, reason: 'class');
    expect(root.childNodes.length, truthCase['children'], reason: 'children');
    feature.dispose();
    expect(root.classList.contains('has-diff-overview'), false,
        reason: 'class removed');
  });
}
