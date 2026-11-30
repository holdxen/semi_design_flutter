import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/diff_editor/components/diff_editor_decorations.dart'
    as dd;

final Map<String, dynamic> _truth =
    jsonDecode(File('tool/ts2dart/batch353_truth.json').readAsStringSync())
        as Map<String, dynamic>;

Map<String, dynamic> _truthMap(Object? value) =>
    (value as Map).cast<String, dynamic>();

List<Object?> _lr(int start, int end) => <Object?>[start, end];

List<Object?> _r(int sl, int sc, int el, int ec) =>
    <Object?>[sl, sc, el, ec];

Map<String, dynamic> _mapping(
  List<Object?> original,
  List<Object?> modified,
  Object? inner,
) =>
    <String, dynamic>{
      'original': original,
      'modified': modified,
      'inner': inner,
    };

Map<String, dynamic> _change(
  List<Object?> original,
  List<Object?> modified,
  Object? inner,
) =>
    <String, dynamic>{
      'original': original,
      'modified': modified,
      'inner': inner,
    };

Map<String, dynamic> _scenario({
  bool hasModel = true,
  required bool hasDiff,
  List<Object?> mappings = const <Object?>[],
  List<Object?> movedTexts = const <Object?>[],
  Object? activeMovedText,
  Object? movedTextToCompare,
  required bool renderIndicators,
  required bool showEmptyDecorations,
  required bool useTrueInlineDiffRendering,
  required bool inlineAllowed,
  Object? deletedText,
  List<Object?> steps = const <Object?>[],
}) =>
    <String, dynamic>{
      'hasModel': hasModel,
      'hasDiff': hasDiff,
      'mappings': mappings,
      'movedTexts': movedTexts,
      'activeMovedText': activeMovedText,
      'movedTextToCompare': movedTextToCompare,
      'renderIndicators': renderIndicators,
      'showEmptyDecorations': showEmptyDecorations,
      'useTrueInlineDiffRendering': useTrueInlineDiffRendering,
      'inlineAllowed': inlineAllowed,
      'deletedText': deletedText,
      'steps': steps,
    };

final List<Object?> _normalInner = <Object?>[
  <Object?>[_r(5, 3, 5, 7), _r(5, 3, 5, 9)],
  <Object?>[_r(7, 1, 7, 4), _r(7, 1, 7, 6)],
];

final Map<String, dynamic> _normalMapping = _mapping(
  _lr(5, 8),
  _lr(5, 8),
  _normalInner,
);

final Map<String, dynamic> _inlineMapping = _mapping(
  _lr(5, 8),
  _lr(5, 8),
  <Object?>[<Object?>[_r(5, 3, 5, 7), _r(5, 3, 5, 9)]],
);

final Map<String, dynamic> _emptyMapping = _mapping(
  _lr(5, 8),
  _lr(5, 8),
  <Object?>[<Object?>[_r(5, 3, 5, 3), _r(5, 3, 5, 3)]],
);

final Map<String, dynamic> _movedTexts = <String, dynamic>{
  'original': _lr(10, 13),
  'modified': _lr(20, 23),
};

final Map<String, dynamic> _secondMovedText = <String, dynamic>{
  'original': _lr(30, 33),
  'modified': _lr(40, 43),
};

final Map<String, Map<String, dynamic>> _scenarios =
    <String, Map<String, dynamic>>{
  'noModel': _scenario(
    hasModel: false,
    hasDiff: true,
    renderIndicators: true,
    showEmptyDecorations: false,
    useTrueInlineDiffRendering: false,
    inlineAllowed: false,
  ),
  'noDiff': _scenario(
    hasDiff: false,
    renderIndicators: true,
    showEmptyDecorations: false,
    useTrueInlineDiffRendering: false,
    inlineAllowed: false,
  ),
  'normalIndicators': _scenario(
    hasDiff: true,
    mappings: <Object?>[_normalMapping],
    renderIndicators: true,
    showEmptyDecorations: false,
    useTrueInlineDiffRendering: false,
    inlineAllowed: false,
  ),
  'normalNoIndicators': _scenario(
    hasDiff: true,
    mappings: <Object?>[_normalMapping],
    renderIndicators: false,
    showEmptyDecorations: false,
    useTrueInlineDiffRendering: false,
    inlineAllowed: false,
  ),
  'deleteWholeLine': _scenario(
    hasDiff: true,
    mappings: <Object?>[
      _mapping(
        _lr(5, 8),
        _lr(9, 9),
        <Object?>[<Object?>[_r(5, 1, 5, 4), _r(9, 1, 9, 4)]],
      ),
    ],
    renderIndicators: true,
    showEmptyDecorations: false,
    useTrueInlineDiffRendering: false,
    inlineAllowed: false,
  ),
  'addWholeLine': _scenario(
    hasDiff: true,
    mappings: <Object?>[
      _mapping(
        _lr(5, 5),
        _lr(5, 8),
        <Object?>[<Object?>[_r(5, 1, 5, 1), _r(5, 1, 5, 4)]],
      ),
    ],
    renderIndicators: false,
    showEmptyDecorations: false,
    useTrueInlineDiffRendering: false,
    inlineAllowed: false,
  ),
  'emptyMarkers': _scenario(
    hasDiff: true,
    mappings: <Object?>[_emptyMapping],
    renderIndicators: true,
    showEmptyDecorations: true,
    useTrueInlineDiffRendering: false,
    inlineAllowed: false,
  ),
  'emptyMarkersHidden': _scenario(
    hasDiff: true,
    mappings: <Object?>[_emptyMapping],
    renderIndicators: true,
    showEmptyDecorations: false,
    useTrueInlineDiffRendering: false,
    inlineAllowed: false,
  ),
  'inlineDiff': _scenario(
    hasDiff: true,
    mappings: <Object?>[_inlineMapping],
    renderIndicators: true,
    showEmptyDecorations: true,
    useTrueInlineDiffRendering: true,
    inlineAllowed: true,
    deletedText: 'OLD',
  ),
  'inlineBlocked': _scenario(
    hasDiff: true,
    mappings: <Object?>[_inlineMapping],
    renderIndicators: true,
    showEmptyDecorations: true,
    useTrueInlineDiffRendering: true,
    inlineAllowed: false,
  ),
  'innerOutsideRange': _scenario(
    hasDiff: true,
    mappings: <Object?>[
      _mapping(
        _lr(5, 8),
        _lr(10, 13),
        <Object?>[<Object?>[_r(20, 1, 20, 4), _r(10, 1, 10, 4)]],
      ),
    ],
    renderIndicators: false,
    showEmptyDecorations: false,
    useTrueInlineDiffRendering: false,
    inlineAllowed: false,
  ),
  'movedCompare': _scenario(
    hasDiff: true,
    movedTextToCompare: <String, dynamic>{
      'changes': <Object?>[
        _change(
          _lr(2, 6),
          _lr(10, 14),
          <Object?>[<Object?>[_r(3, 1, 3, 5), _r(11, 1, 11, 7)]],
        ),
        _change(_lr(5, 5), _lr(20, 21), <Object?>[]),
      ],
    },
    renderIndicators: true,
    showEmptyDecorations: false,
    useTrueInlineDiffRendering: false,
    inlineAllowed: false,
  ),
  'movedTextsActive': _scenario(
    hasDiff: true,
    mappings: <Object?>[_normalMapping],
    movedTexts: <Object?>[_movedTexts, _secondMovedText],
    activeMovedText: 1,
    renderIndicators: false,
    showEmptyDecorations: false,
    useTrueInlineDiffRendering: false,
    inlineAllowed: false,
  ),
  'movedTextsInactive': _scenario(
    hasDiff: true,
    mappings: <Object?>[_normalMapping],
    movedTexts: <Object?>[_movedTexts, _secondMovedText],
    renderIndicators: false,
    showEmptyDecorations: false,
    useTrueInlineDiffRendering: false,
    inlineAllowed: false,
  ),
  'toggleIndicators': _scenario(
    hasDiff: true,
    mappings: <Object?>[_normalMapping],
    renderIndicators: false,
    showEmptyDecorations: false,
    useTrueInlineDiffRendering: false,
    inlineAllowed: false,
    steps: <Object?>[
      <String, dynamic>{'label': 'on', 'renderIndicators': true},
      <String, dynamic>{'label': 'off', 'renderIndicators': false},
    ],
  ),
  'toggleInline': _scenario(
    hasDiff: true,
    mappings: <Object?>[_inlineMapping],
    renderIndicators: false,
    showEmptyDecorations: false,
    useTrueInlineDiffRendering: false,
    inlineAllowed: true,
    deletedText: 'OLD',
    steps: <Object?>[
      <String, dynamic>{'label': 'inline', 'useTrueInlineDiffRendering': true},
      <String, dynamic>{'label': 'empty', 'showEmptyDecorations': true},
      <String, dynamic>{'label': 'noDiff', 'hasDiff': false},
    ],
  ),
};

void main() {
  group('diffEditorDecorations.ts meta', () {
    test('exports match transpiled source', () {
      final Map<String, Object?> result =
          dd.replayScenario('meta', const <String, dynamic>{});
      expect(result['exports'], equals(_truth['exports']));
    });
  });

  group('diffEditorDecorations.ts scenarios', () {
    final Map<String, dynamic> scenarios = _truthMap(_truth['scenarios']);
    for (final String name in scenarios.keys) {
      test('decorations $name', () {
        final Map<String, dynamic> truth = _truthMap(scenarios[name]);
        final Map<String, Object?> result =
            dd.replayScenario('scenario', _scenarios[name]!);
        expect(result['snapshots'], equals(truth['snapshots']), reason: name);
        expect(result['registrations'], equals(truth['registrations']),
            reason: '$name registrations');
        expect(result['applyCalls'], equals(truth['applyCalls']),
            reason: '$name applyCalls');
        expect(result['disposeCalls'], equals(truth['disposeCalls']),
            reason: '$name disposeCalls');
      });
    }
  });
}
