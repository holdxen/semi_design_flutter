// 1:1 replay of editor/contrib/drop_or_paste_into/browser/dropIntoEditorContribution.ts.
// Truth: tool/ts2dart/_batch570_truth.cjs -> batch570_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/contrib/drop_or_paste_into/browser/drop_into_editor_contribution.dart'
    show
        DropIntoEditorContributionEnvironment,
        registerDropIntoEditorContribution;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch570_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Controller {
  _Controller(this.events);
  final List<Object?> events;
  void changeDropType() => events.add('changeDropType');
  void clearWidgets() => events.add('clearWidgets');
}

class _Editor {
  _Editor(this.controller);
  final _Controller controller;
  Object? getContribution(String id) => controller;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('registrations and commands match real TS truth', () {
    final List<Object?> events = <Object?>[];
    final List<Object? Function(Object)> handlers = <Object? Function(Object)>[];
    registerDropIntoEditorContribution(DropIntoEditorContributionEnvironment(
      registerContribution: (String id, int instantiation) =>
          events.add('contrib:$id:$instantiation'),
      registerFeature: (String name) => events.add('feature:$name'),
      registerCommand: (String id, int primary, int weight,
          Object? Function(Object editor) handler) {
        events.add('command:$id:$primary:$weight');
        handlers.add(handler);
      },
    ));
    expect(events, expected['registrations']);

    events.clear();
    final _Editor editor = _Editor(_Controller(events));
    for (final Object? Function(Object) handler in handlers) {
      handler(editor);
    }
    expect(events, expected['runs']);
  });
}
