// 1:1 replay of gotoError.ts marker navigation actions against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/goto_error/browser/goto_error.dart'
    as gotoError;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch722_truth.json').readAsStringSync())
        as Map<String, Object?>;

class _RecordingController {
  final List<String> calls;

  _RecordingController(this.calls);

  Future<void> navigate(bool next, bool multiFile) async {
    calls.add('navigate,$next,$multiFile');
  }
}

class _Editor {
  final Object controller;

  _Editor(this.controller);

  bool hasModel() => true;
  Object getContribution(String id) => controller;
}

void main() {
  final Map<String, Object?> expected = <String, Object?>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    expected[entry[0] as String] = entry[1];
  }

  final List<gotoError.MarkerNavigationAction> actions =
      <gotoError.MarkerNavigationAction>[
    gotoError.NextMarkerAction(),
    gotoError.PrevMarkerAction(),
    gotoError.NextMarkerInFilesAction(),
    gotoError.PrevMarkerInFilesAction(),
  ];

  test('descriptors match TS truth', () {
    final List<Object?> ts =
        ((expected['descriptors'] as Map<String, Object?>)['asserts']
            as List<Object?>);
    expect(actions.length, equals(ts.length));
    for (int i = 0; i < ts.length; i++) {
      final String name = (ts[i] as List<Object?>)[1] as String;
      final String expectedId = name.split(':')[1];
      expect(actions[i].desc['id'], equals(expectedId), reason: name);
    }
  });

  test('run navigates with (next, multiFile) in registration order', () async {
    final List<String> recorded = <String>[];
    final _Editor editor = _Editor(_RecordingController(recorded));
    for (final gotoError.MarkerNavigationAction action in actions) {
      await action.run(<String, Object?>{}, editor);
    }

    final List<Object?> ts =
        ((expected['run'] as Map<String, Object?>)['asserts'] as List<Object?>);
    final List<Object?> expectedValues = (ts.single as List<Object?>)[1] as List<Object?>;
    expect(recorded, equals(expectedValues));
  });
}
