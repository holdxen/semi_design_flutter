// 1:1 replay of iPadShowKeyboard.ts.
// Truth: tool/ts2dart/_batch511b_truth.cjs -> batch511_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/browser/dom.dart' show DomElement, DomEvent;
import '../lib/src/monaco/editor/standalone/browser/i_pad_show_keyboard/i_pad_show_keyboard.dart'
    show IPadShowKeyboard;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch511_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Editor {
  _Editor(this.calls);
  final List<String> calls;

  Object getOption(int option) => false;
  Object onDidChangeConfiguration(void Function(Object) cb) =>
      (dynamic listener, [dynamic a, dynamic b]) => _Noop();

  void addOverlayWidget(Object widget) => calls.add('add:${(widget as dynamic).getId()}');
  void removeOverlayWidget(Object widget) =>
      calls.add('remove:${(widget as dynamic).getId()}');
  void focus() => calls.add('focus');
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

  test('IPadShowKeyboard matches real TS truth', () {
    final List<String> calls = <String>[];
    final _Editor editor = _Editor(calls);
    final IPadShowKeyboard contribution = IPadShowKeyboard(editor);
    expect(contribution.widget, (expected['notIOS'] as Map<String, Object?>)['widget'],
        reason: 'notIOS (non-iOS host)');

    contribution.update();
    final Map<String, Object?> widgetTruth =
        expected['notIOSUpdate'] as Map<String, Object?>;
    expect(contribution.widget != null,
        (widgetTruth['widget'] as Map<String, Object?>?) != null,
        reason: 'notIOSUpdate');

    final Object widget = contribution.widget!;
    final Map<String, Object?> snapshot = expected['widget'] as Map<String, Object?>;
    expect((widget as dynamic).getId(), snapshot['id'], reason: 'widget id');
    expect((widget as dynamic).getDomNode().tagName.toLowerCase(), (snapshot['tag'] as String).toLowerCase(),
        reason: 'widget tag');
    expect((widget as dynamic).getDomNode().className, snapshot['className'],
        reason: 'widget className');
    expect(((widget as dynamic).getPosition() as Map<String, Object?>)['preference'],
        snapshot['position'], reason: 'widget position');
    expect(calls, snapshot['calls'], reason: 'widget calls');

    final DomElement node = (widget as dynamic).getDomNode() as DomElement;
    node.dispatchEvent('touchstart', DomEvent('touchstart', target: node));
    node.dispatchEvent('focus', DomEvent('focus', target: node));
    expect(calls, expected['focus'], reason: 'focus');

    contribution.dispose();
    expect(calls, expected['dispose'], reason: 'dispose');
  });
}
