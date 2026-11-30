import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/diff_editor/components/diff_editor_view_zones/diff_editor_view_zones.dart'
    as dvz;

final Map<String, dynamic> _truth =
    jsonDecode(File('tool/ts2dart/batch357_truth.json').readAsStringSync())
        as Map<String, dynamic>;

Map<String, dynamic> _truthMap(Object? value) =>
    (value as Map).cast<String, dynamic>();

List<Object?> _truthList(Object? value) => (value as List).cast<Object?>();

Map<String, Object?> _mapping(
  List<int> original,
  List<int> modified, [
  List<Object?> innerChanges = const <Object?>[],
]) {
  return <String, Object?>{
    'original': original,
    'modified': modified,
    'innerChanges': innerChanges,
  };
}

Map<String, Object?> _inner(List<int> originalRange, List<int> modifiedRange) =>
    <String, Object?>{
      'originalRange': originalRange,
      'modifiedRange': modifiedRange,
    };

Map<String, Object?> _diff(List<Object?> mappings) =>
    <String, Object?>{'mappings': mappings};

Map<String, Object?> _whitespace(String id, int afterLineNumber, int height) =>
    <String, Object?>{
      'id': id,
      'afterLineNumber': afterLineNumber,
      'height': height,
    };

Map<String, Object?> _step(String label, [Map<String, Object?> extra = const <String, Object?>{}]) =>
    <String, Object?>{'label': label, ...extra};

final Map<String, Object?> _diffTwoMappings = _diff(<Object?>[
  _mapping(<int>[3, 5], <int>[3, 6], <Object?>[
    _inner(<int>[3, 2, 3, 5], <int>[3, 2, 4, 3]),
  ]),
  _mapping(<int>[8, 9], <int>[9, 10]),
]);

final Map<String, Object?> _inlineDiff = _diff(<Object?>[
  _mapping(<int>[4, 6], <int>[4, 5], <Object?>[
    _inner(<int>[4, 2, 5, 3], <int>[4, 2, 4, 4]),
  ]),
]);

final Map<String, Object?> _movedText = <String, Object?>{
  'changes': <Object?>[
    _mapping(<int>[6, 8], <int>[3, 5], <Object?>[
      _inner(<int>[6, 1, 6, 4], <int>[3, 1, 3, 4]),
    ]),
  ],
  'lineRangeMapping': _mapping(<int>[6, 8], <int>[3, 5]),
};

final Map<String, dynamic> _scenarios = <String, dynamic>{
  'noDiff': <String, Object?>{
    'steps': <Object?>[
      _step('ignored-viewzones', <String, Object?>{
        'setCanIgnore': true,
        'fireViewZonesOrig': true,
        'fireViewZonesMod': true,
      }),
      _step('flush-ignored', <String, Object?>{'flush': true}),
      _step('enable-and-fire', <String, Object?>{
        'setCanIgnore': false,
        'fireViewZonesOrig': true,
      }),
      _step('flush', <String, Object?>{'flush': true}),
      _step('other-config', <String, Object?>{
        'fireConfigOrig': <Object?>['readOnly'],
      }),
      _step('flush-other', <String, Object?>{'flush': true}),
      _step('line-height-config', <String, Object?>{
        'fireConfigMod': <Object?>['lineHeight'],
      }),
      _step('flush-line-height', <String, Object?>{'flush': true}),
    ],
  },
  'sideBySide': <String, Object?>{
    'diff': _diffTwoMappings,
    'originalEditor': <String, Object?>{
      'whitespaces': <Object?>[_whitespace('w-orig', 4, 30)],
    },
    'modifiedEditor': <String, Object?>{
      'whitespaces': <Object?>[_whitespace('w-mod', 5, 10)],
    },
    'steps': <Object?>[
      _step('init-state', <String, Object?>{'flush': true}),
      _step('ignore-orig', <String, Object?>{
        'ignoreOrig': 'w-orig',
        'fireViewZonesOrig': true,
        'flush': true,
      }),
      _step('inline-mode', <String, Object?>{'setSideBySide': false}),
      _step('back-to-side-by-side', <String, Object?>{'setSideBySide': true}),
      _step('new-diff', <String, Object?>{
        'setDiff': _diff(<Object?>[_mapping(<int>[2, 3], <int>[2, 4])]),
      }),
      _step('flush-new', <String, Object?>{'flush': true}),
    ],
  },
  'inlineDeleted': <String, Object?>{
    'sideBySide': false,
    'diff': _inlineDiff,
    'renderIndicators': true,
    'originalEditor': <String, Object?>{
      'nonBasicASCII': true,
      'rtl': false,
      'viewLineCounts': <int, int>{4: 2, 5: 3},
    },
    'steps': <Object?>[
      _step('init-state', <String, Object?>{'flush': true}),
      _step('zone-ids', <String, Object?>{
        'applyZoneIds': true,
        'readMarginZoneIds': true,
      }),
      _step('no-indicators', <String, Object?>{
        'setRenderIndicators': false,
        'flush': true,
      }),
      _step('tokenization-complete', <String, Object?>{
        'setTokenization': true,
        'flush': true,
      }),
      _step('true-inline', <String, Object?>{
        'setUseTrueInline': true,
        'flush': true,
      }),
      _step('empty-diff', <String, Object?>{'setDiff': null, 'flush': true}),
    ],
  },
  'wrappingFakeZones': <String, Object?>{
    'sideBySide': false,
    'diff': _inlineDiff,
    'wrappingColumn': 40,
    'lineCount': 12,
    'originalEditor': <String, Object?>{
      'viewLineCounts': <int, int>{4: 3, 5: 2},
    },
    'modifiedEditor': <String, Object?>{
      'whitespaces': <Object?>[_whitespace('mod-w', 4, 12)],
    },
    'steps': <Object?>[
      _step('init-state', <String, Object?>{'flush': true}),
      _step('whitespace-change', <String, Object?>{
        'setWhitespacesMod': <Object?>[_whitespace('mod-w2', 6, 8)],
        'fireViewZonesMod': true,
        'flush': true,
      }),
      _step('ignore-white', <String, Object?>{
        'setIgnoreMod': 'mod-w2',
        'fireViewZonesMod': true,
        'flush': true,
      }),
    ],
  },
  'topPaddings': <String, Object?>{
    'diff': _diffTwoMappings,
    'movedText': _movedText,
    'originalEditor': <String, Object?>{
      'tops': <String, Object?>{'6': 120, '3': 60},
    },
    'modifiedEditor': <String, Object?>{
      'tops': <String, Object?>{'3': 40, '9': 180},
    },
    'steps': <Object?>[
      _step('init-state', <String, Object?>{'flush': true}),
      _step('focus-modified', <String, Object?>{
        'setFocusModified': true,
        'flush': true,
      }),
      _step('clear-moved', <String, Object?>{'setMovedText': null, 'flush': true}),
      _step('set-moved', <String, Object?>{'setMovedText': _movedText, 'flush': true}),
      _step('zero-delta', <String, Object?>{'setZeroDeltaTops': true, 'flush': true}),
      _step('timers', <String, Object?>{'advanceTimers': true}),
    ],
  },
  'revertArrows': <String, Object?>{
    'diff': _diff(<Object?>[_mapping(<int>[2, 5], <int>[3, 3])]),
    'revertArrows': true,
    'steps': <Object?>[
      _step('init-state', <String, Object?>{'flush': true}),
      _step('mousedown', <String, Object?>{'mousedownArrow': true}),
      _step('click', <String, Object?>{'clickArrow': true}),
      _step('disable-arrows', <String, Object?>{
        'setRevertArrows': false,
        'flush': true,
      }),
    ],
  },
  'movedTextFiltering': <String, Object?>{
    'diff': _diffTwoMappings,
    'movedText': _movedText,
    'steps': <Object?>[
      _step('init-state', <String, Object?>{'flush': true}),
      _step('change-moved', <String, Object?>{
        'setMovedText': <String, Object?>{
          'changes': <Object?>[_mapping(<int>[9, 10], <int>[11, 12])],
          'lineRangeMapping': _mapping(<int>[9, 10], <int>[11, 12]),
        },
        'flush': true,
      }),
      _step('no-moved', <String, Object?>{'setMovedText': null, 'flush': true}),
    ],
  },
  'scrollSync': <String, Object?>{
    'sideBySide': true,
    'diff': _diffTwoMappings,
    'originalEditor': <String, Object?>{'echoScroll': true, 'scrollTop': 30},
    'modifiedEditor': <String, Object?>{'scrollTop': 20},
    'steps': <Object?>[
      _step('orig-left', <String, Object?>{
        'setScrollOrig': <String, Object?>{
          'scrollLeftChanged': true,
          'scrollLeft': 50,
        },
        'flush': true,
      }),
      _step('mod-left', <String, Object?>{
        'setScrollMod': <String, Object?>{
          'scrollLeftChanged': true,
          'scrollLeft': 70,
        },
        'flush': true,
      }),
      _step('orig-no-left', <String, Object?>{
        'setScrollOrig': <String, Object?>{
          'scrollLeftChanged': false,
          'scrollLeft': 90,
        },
        'flush': true,
      }),
      _step('orig-top', <String, Object?>{
        'setScrollOrig': <String, Object?>{
          'scrollTopChanged': true,
          'scrollTop': 80,
          'scrollLeftChanged': false,
        },
        'flush': true,
      }),
      _step('mod-top', <String, Object?>{
        'setScrollMod': <String, Object?>{
          'scrollTopChanged': true,
          'scrollTop': 100,
          'scrollLeftChanged': false,
        },
        'flush': true,
      }),
      _step('focus-mod-scroll', <String, Object?>{
        'setFocusModified': true,
        'setScrollMod': <String, Object?>{
          'scrollTopChanged': true,
          'scrollTop': 40,
          'scrollLeftChanged': false,
        },
        'flush': true,
      }),
      _step('animated-sync', <String, Object?>{
        'syncAnimated': true,
        'setPaddingOrig': 25,
        'flush': true,
      }),
    ],
  },
  'configInvalidation': <String, Object?>{
    'diff': _diffTwoMappings,
    'steps': <Object?>[
      _step('ignored', <String, Object?>{
        'setCanIgnore': true,
        'fireViewZonesOrig': true,
        'fireViewZonesMod': true,
      }),
      _step('flush-ignored', <String, Object?>{'flush': true}),
      _step('wrapping', <String, Object?>{
        'fireConfigOrig': <Object?>['wrappingInfo'],
      }),
      _step('flush-wrapping', <String, Object?>{'flush': true}),
      _step('line-height', <String, Object?>{
        'fireConfigMod': <Object?>['lineHeight'],
      }),
      _step('flush-height', <String, Object?>{'flush': true}),
      _step('other', <String, Object?>{
        'fireConfigMod': <Object?>['fontInfo'],
      }),
      _step('flush-other', <String, Object?>{'flush': true}),
      _step('many', <String, Object?>{
        'fireViewZonesOrig': true,
        'fireViewZonesMod': true,
        'fireConfigOrig': <Object?>['wrappingInfo', 'lineHeight'],
      }),
      _step('flush-many', <String, Object?>{'flush': true}),
    ],
  },
  'outOfBounds': <String, Object?>{
    'sideBySide': false,
    'lineCount': 5,
    'diff': _diff(<Object?>[_mapping(<int>[7, 9], <int>[4, 6])]),
    'steps': <Object?>[
      _step('init-state', <String, Object?>{'flush': true}),
      _step('padding', <String, Object?>{
        'setPaddingOrig': 35,
        'setPaddingMod': 15,
        'flush': true,
      }),
    ],
  },
};

final List<Object?> _helperCases = <Object?>[
  <String, Object?>{'name': 'no-inner', 'ranges': null},
  <String, Object?>{
    'name': 'single-line-both',
    'ranges': <Object?>[_inner(<int>[3, 2, 3, 5], <int>[4, 2, 4, 6])],
  },
  <String, Object?>{
    'name': 'insertion-at-1-1',
    'ranges': <Object?>[_inner(<int>[1, 1, 1, 1], <int>[5, 3, 7, 2])],
  },
  <String, Object?>{
    'name': 'multiline-both',
    'ranges': <Object?>[_inner(<int>[3, 1, 5, 2], <int>[4, 1, 6, 2])],
  },
  <String, Object?>{
    'name': 'mixed',
    'ranges': <Object?>[
      _inner(<int>[2, 1, 2, 4], <int>[2, 1, 2, 8]),
      _inner(<int>[1, 1, 1, 1], <int>[5, 1, 5, 3]),
    ],
  },
];

void main() {
  group('diffEditorViewZones.ts meta', () {
    test('exports match transpiled source', () {
      final Map<String, Object?> result =
          dvz.replayScenario('meta', const <String, dynamic>{});
      expect(result['exports'], equals(_truthList(_truth['exports'])));
    });

    test('helpers match transpiled source', () {
      final Map<String, Object?> result = dvz.replayScenario(
          'helpers', <String, dynamic>{'cases': _helperCases});
      expect(result['helpers'], equals(_truthList(_truth['helpers'])));
    });
  });

  group('diffEditorViewZones.ts scenarios', () {
    final Map<String, dynamic> scenarios = _truthMap(_truth['scenarios']);
    for (final String name in scenarios.keys) {
      test('replay $name', () {
        final Map<String, dynamic> truth = _truthMap(scenarios[name]);
        final Map<String, Object?> result = dvz.replayScenario(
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
