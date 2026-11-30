import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/diff_editor/components/diff_editor_view_zones/copy_selection.dart'
    as cs;

final Map<String, dynamic> _truth =
    jsonDecode(File('tool/ts2dart/batch356_truth.json').readAsStringSync())
        as Map<String, dynamic>;

Map<String, dynamic> _truthMap(Object? value) =>
    (value as Map).cast<String, dynamic>();

List<Object?> _truthList(Object? value) => (value as List).cast<Object?>();

Map<String, dynamic> _element(String label) {
  return <String, dynamic>{'label': label, 'nodeType': 1};
}

Map<String, dynamic> _text(String label, String? parentLabel) {
  return <String, dynamic>{
    'label': label,
    'nodeType': 3,
    'parentElement': parentLabel == null ? null : _element(parentLabel),
  };
}

Map<String, dynamic> _range(
  Object startContainer,
  num startOffset,
  Object endContainer,
  num endOffset, {
  bool collapsed = false,
}) {
  return <String, dynamic>{
    'collapsed': collapsed,
    'startContainer': startContainer,
    'startOffset': startOffset,
    'endContainer': endContainer,
    'endOffset': endOffset,
  };
}

Map<String, dynamic> _selection({
  num rangeCount = 1,
  Object? range,
}) {
  return <String, dynamic>{'rangeCount': rangeCount, 'range': range};
}

Map<String, dynamic> _copy(String label) {
  return <String, dynamic>{'label': label};
}

Map<String, dynamic> _scenario({
  String? domNode,
  num? startLineNumber,
  Object? selection,
  Map<String, dynamic>? positions,
  List<Object?> steps = const <Object?>[],
}) {
  return <String, dynamic>{
    'domNode': domNode,
    'startLineNumber': startLineNumber,
    'selection': selection,
    'positions': positions,
    'steps': steps,
  };
}

final Map<String, dynamic> _scenarios = <String, dynamic>{
  'normalCopy': _scenario(
    selection: _selection(
      range: _range(_element('startEl'), 2, _element('endEl'), 5),
    ),
    positions: <String, dynamic>{'startEl': <num>[10, 3], 'endEl': <num>[12, 7]},
    steps: <Object?>[_copy('copy')],
  ),
  'textNodeContainers': _scenario(
    selection: _selection(
      range: _range(_text('startText', 'startEl'), 1, _text('endText', 'endEl'), 4),
    ),
    positions: <String, dynamic>{'startEl': <num>[4, 2], 'endEl': <num>[6, 9]},
    steps: <Object?>[_copy('copy')],
  ),
  'noSelection': _scenario(
    positions: <String, dynamic>{'startEl': <num>[1, 1], 'endEl': <num>[2, 1]},
    steps: <Object?>[_copy('copy')],
  ),
  'zeroRangeCount': _scenario(
    selection: _selection(
      rangeCount: 0,
      range: _range(_element('startEl'), 0, _element('endEl'), 1),
    ),
    positions: <String, dynamic>{'startEl': <num>[1, 1], 'endEl': <num>[2, 1]},
    steps: <Object?>[_copy('copy')],
  ),
  'missingRange': _scenario(
    selection: _selection(rangeCount: 1),
    positions: <String, dynamic>{'startEl': <num>[1, 1], 'endEl': <num>[2, 1]},
    steps: <Object?>[_copy('copy')],
  ),
  'collapsedRange': _scenario(
    selection: _selection(
      range: _range(_element('startEl'), 2, _element('endEl'), 5, collapsed: true),
    ),
    positions: <String, dynamic>{'startEl': <num>[10, 3], 'endEl': <num>[12, 7]},
    steps: <Object?>[_copy('copy')],
  ),
  'missingStartElement': _scenario(
    selection: _selection(
      range: _range(_text('startText', null), 1, _element('endEl'), 4),
    ),
    positions: <String, dynamic>{'endEl': <num>[12, 7]},
    steps: <Object?>[_copy('copy')],
  ),
  'missingEndElement': _scenario(
    selection: _selection(
      range: _range(_element('startEl'), 1, _text('endText', null), 4),
    ),
    positions: <String, dynamic>{'startEl': <num>[10, 3]},
    steps: <Object?>[_copy('copy')],
  ),
  'missingStartPosition': _scenario(
    selection: _selection(
      range: _range(_element('startEl'), 2, _element('endEl'), 5),
    ),
    positions: <String, dynamic>{'endEl': <num>[12, 7]},
    steps: <Object?>[_copy('copy')],
  ),
  'missingEndPosition': _scenario(
    selection: _selection(
      range: _range(_element('startEl'), 2, _element('endEl'), 5),
    ),
    positions: <String, dynamic>{'startEl': <num>[10, 3]},
    steps: <Object?>[_copy('copy')],
  ),
  'reversedPositions': _scenario(
    selection: _selection(
      range: _range(_element('startEl'), 2, _element('endEl'), 5),
    ),
    positions: <String, dynamic>{'startEl': <num>[20, 5], 'endEl': <num>[8, 2]},
    steps: <Object?>[_copy('copy')],
  ),
  'startLineNumberDelta': _scenario(
    startLineNumber: 10,
    selection: _selection(
      range: _range(_element('startEl'), 2, _element('endEl'), 5),
    ),
    positions: <String, dynamic>{'startEl': <num>[5, 2], 'endEl': <num>[7, 4]},
    steps: <Object?>[
      _copy('delta-9'),
      <String, dynamic>{
        'label': 'delta-clamp',
        'startLineNumber': 0,
        'positions': <String, dynamic>{
          'startEl': <num>[1, 2],
          'endEl': <num>[1, 9],
        },
      },
    ],
  ),
  'repeatedCopies': _scenario(
    selection: _selection(
      range: _range(_element('startEl'), 1, _element('endEl'), 2),
    ),
    positions: <String, dynamic>{'startEl': <num>[3, 1], 'endEl': <num>[3, 4]},
    steps: <Object?>[
      _copy('first'),
      <String, dynamic>{
        'label': 'second-after-selection-change',
        'selection': _selection(
          range: _range(_text('s', 'startEl'), 0, _text('e', 'endEl'), 3),
        ),
        'positions': <String, dynamic>{
          'startEl': <num>[9, 2],
          'endEl': <num>[11, 6],
        },
      },
    ],
  ),
};

void main() {
  group('copySelection.ts meta', () {
    test('exports match transpiled source', () {
      final Map<String, Object?> result =
          cs.replayScenario('meta', const <String, dynamic>{});
      expect(result['exports'], equals(_truthList(_truth['exports'])));
    });
  });

  group('copySelection.ts scenarios', () {
    final Map<String, dynamic> scenarios = _truthMap(_truth['scenarios']);
    for (final String name in scenarios.keys) {
      test('copy $name', () {
        final Map<String, dynamic> truth = _truthMap(scenarios[name]);
        final Map<String, Object?> result = cs.replayScenario(
            'scenario', _scenarios[name] as Map<String, dynamic>);
        expect(result['snapshots'], equals(_truthList(truth['snapshots'])),
            reason: name);
        expect(result['registrations'], equals(truth['registrations']),
            reason: '$name registrations');
        expect(result['disposed'], equals(truth['disposed']),
            reason: '$name disposed');
        expect(result['listenersAfterDispose'],
            equals(truth['listenersAfterDispose']),
            reason: '$name listenersAfterDispose');
      });
    }
  });
}
