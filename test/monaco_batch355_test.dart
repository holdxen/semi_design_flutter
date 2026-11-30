import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/diff_editor/components/diff_editor_sash.dart'
    as ds;

final Map<String, dynamic> _truth =
    jsonDecode(File('tool/ts2dart/batch355_truth.json').readAsStringSync())
        as Map<String, dynamic>;

Map<String, dynamic> _truthMap(Object? value) =>
    (value as Map).cast<String, dynamic>();

List<Object?> _truthList(Object? value) => (value as List).cast<Object?>();

Map<String, dynamic> _scenario({
  num? width,
  num? height,
  num? splitViewDefaultRatio,
  bool? enableSplitViewResizing,
  bool? enabled,
  Object? boundarySashes,
  String? domNode,
  List<Object?> steps = const <Object?>[],
}) {
  return <String, dynamic>{
    'width': width,
    'height': height,
    'splitViewDefaultRatio': splitViewDefaultRatio,
    'enableSplitViewResizing': enableSplitViewResizing,
    'enabled': enabled,
    'boundarySashes': boundarySashes,
    'domNode': domNode,
    'steps': steps,
  };
}

final Map<String, dynamic> _scenarios = <String, dynamic>{
  'defaultRatio': _scenario(
    width: 300,
    height: 200,
    steps: <Object?>[
      <String, dynamic>{'label': 'ratio-0.7', 'setRatio': 0.7},
      <String, dynamic>{'label': 'ratio-0.1', 'setRatio': 0.1},
    ],
  ),
  'customRatio': _scenario(
    width: 400,
    height: 200,
    splitViewDefaultRatio: 0.3,
    steps: <Object?>[
      <String, dynamic>{'label': 'set-left-200', 'setSashLeft': 200},
      <String, dynamic>{'label': 'ratio-0.8', 'setRatio': 0.8},
      <String, dynamic>{'label': 'reset', 'reset': true},
      <String, dynamic>{'label': 'width-2000', 'setWidth': 2000},
    ],
  ),
  'resizingDisabled': _scenario(
    width: 400,
    height: 200,
    splitViewDefaultRatio: 0.6,
    enableSplitViewResizing: false,
    steps: <Object?>[
      <String, dynamic>{'label': 'set-left-100', 'setSashLeft': 100},
      <String, dynamic>{'label': 'enable', 'setEnableResizing': true},
      <String, dynamic>{'label': 'ratio-0.9', 'setRatio': 0.9},
    ],
  ),
  'narrowWidth': _scenario(
    width: 200,
    height: 100,
    splitViewDefaultRatio: 0.9,
    steps: <Object?>[
      <String, dynamic>{'label': 'width-199', 'setWidth': 199},
      <String, dynamic>{'label': 'width-201', 'setWidth': 201},
      <String, dynamic>{'label': 'width-0', 'setWidth': 0},
    ],
  ),
  'sashInteractions': _scenario(
    width: 1000,
    height: 300,
    steps: <Object?>[
      <String, dynamic>{'label': 'start', 'start': 100},
      <String, dynamic>{
        'label': 'change-plus-80',
        'change': <String, dynamic>{'startX': 100, 'currentX': 180},
      },
      <String, dynamic>{
        'label': 'change-minus-50',
        'change': <String, dynamic>{'startX': 100, 'currentX': 50},
      },
      <String, dynamic>{'label': 'end', 'end': true},
      <String, dynamic>{'label': 'sash-reset', 'sashReset': true},
      <String, dynamic>{'label': 'start-again', 'start': 0},
      <String, dynamic>{
        'label': 'change-big',
        'change': <String, dynamic>{'startX': 0, 'currentX': 2000},
      },
      <String, dynamic>{'label': 'end-again', 'end': true},
    ],
  ),
  'boundarySashes': _scenario(
    width: 600,
    height: 200,
    boundarySashes: 'bottom-a',
    steps: <Object?>[
      <String, dynamic>{'label': 'disable', 'setEnabled': false},
      <String, dynamic>{'label': 'clear', 'setBoundarySashes': null},
      <String, dynamic>{
        'label': 'new-bottom',
        'setBoundarySashes': 'bottom-b',
      },
    ],
  ),
  'layoutAutorun': _scenario(
    width: 800,
    height: 300,
    steps: <Object?>[
      <String, dynamic>{'label': 'disable', 'setEnabled': false},
      <String, dynamic>{'label': 'height-500', 'setHeight': 500},
      <String, dynamic>{'label': 'width-600', 'setWidth': 600},
      <String, dynamic>{'label': 'ratio-0.25', 'setRatio': 0.25},
      <String, dynamic>{'label': 'enable', 'setEnabled': true},
    ],
  ),
  'directSet': _scenario(
    width: 500,
    height: 100,
    steps: <Object?>[
      <String, dynamic>{'label': 'set-left-100', 'setSashLeft': 100},
      <String, dynamic>{'label': 'width-1000', 'setWidth': 1000},
      <String, dynamic>{'label': 'reset', 'reset': true},
    ],
  ),
};

void main() {
  group('diffEditorSash.ts meta', () {
    test('exports match transpiled source', () {
      final Map<String, Object?> result =
          ds.replayScenario('meta', const <String, dynamic>{});
      expect(result['exports'], equals(_truthList(_truth['exports'])));
    });
  });

  group('diffEditorSash.ts scenarios', () {
    final Map<String, dynamic> scenarios = _truthMap(_truth['scenarios']);
    for (final String name in scenarios.keys) {
      test('sash $name', () {
        final Map<String, dynamic> truth = _truthMap(scenarios[name]);
        final Map<String, Object?> result = ds.replayScenario(
            'scenario', _scenarios[name] as Map<String, dynamic>);
        expect(result['snapshots'], equals(_truthList(truth['snapshots'])),
            reason: name);
        expect(result['registrations'], equals(truth['registrations']),
            reason: '$name registrations');
        expect(result['disposed'], equals(truth['disposed']),
            reason: '$name disposed');
      });
    }
  });
}
