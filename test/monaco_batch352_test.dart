import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/diff_editor/components/accessible_diff_viewer.dart'
    as adv;

final Map<String, dynamic> _truth =
    jsonDecode(File('tool/ts2dart/batch352_truth.json').readAsStringSync())
        as Map<String, dynamic>;

Map<String, dynamic> _truthMap(Object? value) =>
    (value as Map).cast<String, dynamic>();

Map<String, dynamic> _viewModelConfig(
  List<Object?> diffs, {
  required int originalLineCount,
  required int modifiedLineCount,
  List<Object?>? modifiedPosition,
  required bool canClose,
  int initialElementIndex = 0,
  List<Object?> ops = const <Object?>[],
}) =>
    <String, dynamic>{
      'diffs': diffs,
      'originalLineCount': originalLineCount,
      'modifiedLineCount': modifiedLineCount,
      'modifiedPosition': modifiedPosition,
      'canClose': canClose,
      'initialElementIndex': initialElementIndex,
      'ops': ops,
    };

final Map<String, Map<String, dynamic>> _viewModelConfigs =
    <String, Map<String, dynamic>>{
  'singleDelete': _viewModelConfig(
    <Object?>[<Object?>[5, 6, 5, 5]],
    originalLineCount: 20,
    modifiedLineCount: 20,
    modifiedPosition: <Object?>[5, 1],
    canClose: true,
    ops: <Object?>['nextGroup', 'nextLine', 'reveal', 'close'],
  ),
  'singleInsert': _viewModelConfig(
    <Object?>[<Object?>[5, 5, 5, 6]],
    originalLineCount: 20,
    modifiedLineCount: 20,
    canClose: true,
    ops: <Object?>['nextLine', 'previousLine', 'goToLine', 'reveal'],
  ),
  'twoGroups': _viewModelConfig(
    <Object?>[
      <Object?>[5, 7, 5, 6],
      <Object?>[20, 22, 19, 21],
    ],
    originalLineCount: 30,
    modifiedLineCount: 30,
    modifiedPosition: <Object?>[21, 3],
    canClose: true,
    ops: <Object?>[
      'nextGroup',
      'nextGroup',
      'nextGroup',
      'previousGroup',
      'reveal',
      'close',
    ],
  ),
  'groupedAdjacent': _viewModelConfig(
    <Object?>[
      <Object?>[5, 6, 5, 5],
      <Object?>[8, 9, 7, 8],
    ],
    originalLineCount: 20,
    modifiedLineCount: 20,
    modifiedPosition: <Object?>[8, 1],
    canClose: false,
    ops: <Object?>['nextGroup', 'reveal', 'close'],
  ),
  'noDiffs': _viewModelConfig(
    const <Object?>[],
    originalLineCount: 10,
    modifiedLineCount: 10,
    canClose: true,
    ops: <Object?>['nextGroup', 'nextLine', 'reveal', 'close'],
  ),
  'headerOnlyReveal': _viewModelConfig(
    <Object?>[<Object?>[5, 6, 5, 5]],
    originalLineCount: 6,
    modifiedLineCount: 6,
    modifiedPosition: <Object?>[1, 1],
    canClose: true,
    ops: <Object?>['reveal'],
  ),
  'audioDeleted': _viewModelConfig(
    <Object?>[<Object?>[5, 6, 5, 5]],
    originalLineCount: 20,
    modifiedLineCount: 20,
    canClose: true,
    initialElementIndex: 4,
    ops: <Object?>['nextLine', 'previousLine', 'reveal', 'close'],
  ),
  'audioAdded': _viewModelConfig(
    <Object?>[<Object?>[5, 5, 5, 6]],
    originalLineCount: 20,
    modifiedLineCount: 20,
    canClose: true,
    initialElementIndex: 4,
    ops: <Object?>['nextLine', 'previousLine', 'reveal'],
  ),
};

final Map<String, Map<String, dynamic>> _viewerConfigs =
    <String, Map<String, dynamic>>{
  'hidden': <String, dynamic>{
    'visible': false,
    'canClose': true,
    'ops': <Object?>['next', 'prev', 'close'],
  },
  'visibleNext': <String, dynamic>{
    'visible': true,
    'canClose': true,
    'ops': <Object?>['next', 'next', 'prev', 'close'],
  },
  'visiblePrev': <String, dynamic>{
    'visible': true,
    'canClose': false,
    'ops': <Object?>['prev', 'close'],
  },
  'toggle': <String, dynamic>{
    'visible': false,
    'canClose': false,
    'ops': <Object?>['next', 'close', 'next'],
  },
};

final Map<String, Map<String, dynamic>> _viewConfigs =
    <String, Map<String, dynamic>>{
  'closeAction': <String, dynamic>{
    'canClose': true,
    'keys': <Object?>['down', 'up', 'escape', 'space', 'enter'],
    'diffs': <Object?>[<Object?>[5, 6, 5, 5]],
  },
  'noCloseAction': <String, dynamic>{
    'canClose': false,
    'keys': <Object?>[
      'ctrlDown',
      'altDown',
      'ctrlUp',
      'altUp',
      'ctrlEscape',
      'altEscape',
      'shiftEscape',
      'other',
    ],
    'diffs': <Object?>[<Object?>[5, 5, 5, 6]],
  },
  'unchangedRow': <String, dynamic>{
    'canClose': true,
    'keys': const <Object?>[],
    'diffs': <Object?>[<Object?>[5, 6, 5, 6]],
  },
};

void main() {
  group('accessibleDiffViewer.ts icons and exports', () {
    test('icons match transpiled source', () {
      final Map<String, dynamic> result =
          adv.replayScenario('icons', const <String, dynamic>{});
      expect(result['exports'], equals(_truth['exports']));
      expect(result['icons'], equals(_truth['icons']));
      expect(result['iconsLocalize'], equals(_truth['iconsLocalize']));
    });
  });

  group('accessibleDiffViewer.ts ViewModel', () {
    final Map<String, dynamic> scenarios = _truthMap(_truth['viewModel']);
    for (final String name in scenarios.keys) {
      test('viewModel $name', () {
        final Map<String, dynamic> truth = _truthMap(scenarios[name]);
        final Map<String, dynamic> result =
            adv.replayScenario('viewModel', _viewModelConfigs[name]!);
        expect(result['trace'], equals(truth['trace']), reason: '$name trace');
        expect(result['snapshot'], equals(truth['snapshot']),
            reason: '$name snapshot');
      });
    }
  });

  group('accessibleDiffViewer.ts AccessibleDiffViewer', () {
    final Map<String, dynamic> scenarios = _truthMap(_truth['viewer']);
    for (final String name in scenarios.keys) {
      test('viewer $name', () {
        final Map<String, dynamic> truth = _truthMap(scenarios[name]);
        final Map<String, dynamic> result =
            adv.replayScenario('viewer', _viewerConfigs[name]!);
        expect(result['trace'], equals(truth['trace']), reason: name);
      });
    }
  });

  group('accessibleDiffViewer.ts View DOM and keyboard', () {
    final Map<String, dynamic> scenarios = _truthMap(_truth['view']);
    for (final String name in scenarios.keys) {
      test('view $name', () {
        final Map<String, dynamic> truth = _truthMap(scenarios[name]);
        final Map<String, dynamic> result =
            adv.replayScenario('view', _viewConfigs[name]!);
        expect(result['dom'], equals(truth['dom']), reason: '$name dom');
        expect(result['content'], equals(truth['content']),
            reason: '$name content');
        expect(result['actions'], equals(truth['actions']),
            reason: '$name actions');
        expect(result['keyTrace'], equals(truth['keyTrace']),
            reason: '$name keys');
      });
    }
  });

  group('accessibleDiffViewer.ts model from editors', () {
    test('delegation matches transpiled source', () {
      final Map<String, dynamic> truth = _truthMap(_truth['fromEditors']);
      final Map<String, dynamic> result =
          adv.replayScenario('fromEditors', const <String, dynamic>{});
      expect(result['calls'], equals(truth['calls']));
      expect(result['position'], equals(truth['position']));
    });
  });
}
