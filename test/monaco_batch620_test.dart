// 1:1 replay of editor/test/browser/view_model/testViewModel.ts.
// Truth: tool/ts2dart/_batch620_truth.cjs -> batch620_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/test/browser/view_model/test_view_model.dart'
    show TestViewModelEnvironment, testViewModel;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch620_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Disposable {
  _Disposable(this.events, this.name);
  final List<Object?> events;
  final String name;
  Object get options => <String, Object?>{'k': 1};
  void dispose() => events.add('dispose$name');
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('testViewModel sequence matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    final _Disposable cfg = _Disposable(events, 'Cfg');
    final _Disposable model = _Disposable(events, 'Model');
    final _Disposable vm = _Disposable(events, 'Vm');
    final _Disposable lang = _Disposable(events, 'Lang');
    testViewModel(
      <String>['a', 'b'],
      <String, Object?>{'k': 1},
      (Object viewModel, Object model, Object configuration) =>
          events.add('callback'),
      TestViewModelEnvironment(
        createConfiguration: (Map<String, Object?> options) {
          events.add(<Object?>['cfg', options]);
          return cfg;
        },
        createTextModel: (String text) {
          events.add(<Object?>['model', text]);
          return model;
        },
        createLineBreaksFactory: (Object options) {
          events.add(<Object?>['factory', options]);
          return 'factory';
        },
        createViewModel: (int id, Object configuration, Object model,
            Object factory, Object lang, Object theme) {
          events.add(<Object?>['vm', id]);
          return vm;
        },
        createLanguageConfigurationService: () => lang,
        createThemeService: () => Object(),
      ),
    );
    expect(events, expected['sequence']);
  });
}
