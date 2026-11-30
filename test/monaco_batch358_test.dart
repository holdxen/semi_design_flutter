import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/diff_editor/components/diff_editor_view_zones/inline_diff_deleted_code_margin.dart'
    as margin;

final Map<String, dynamic> _truth =
    jsonDecode(File('tool/ts2dart/batch358_truth.json').readAsStringSync())
        as Map<String, dynamic>;

Map<String, dynamic> _truthMap(Object? value) =>
    (value as Map).cast<String, dynamic>();

List<Object?> _truthList(Object? value) => (value as List).cast<Object?>();

Map<String, dynamic> _diff(List<int> original, List<int> modified) =>
    <String, dynamic>{
      'original': original,
      'modified': modified,
    };

Map<String, dynamic> _step(
  String label, [
  Map<String, dynamic> extra = const <String, dynamic>{},
]) =>
    <String, dynamic>{'label': label, ...extra};

Map<String, dynamic> _menu(
  String label,
  int x,
  int y, [
  Map<String, dynamic> extra = const <String, dynamic>{},
]) =>
    _step(label, <String, dynamic>{
      'showMenu': <String, dynamic>{'anchor': <int>[x, y], ...extra},
    });

Map<String, dynamic> _run(String label) =>
    _step(label, <String, dynamic>{'runActions': true});

Map<String, dynamic> _mousedown(String label, bool leftButton, int posx) =>
    _step(label, <String, dynamic>{
      'mousedown': <String, dynamic>{
        'leftButton': leftButton,
        'posx': posx,
      },
    });

Map<String, dynamic> _mousemove(
  String label,
  int type,
  String viewZoneId,
  int y,
) =>
    _step(label, <String, dynamic>{
      'mousemove': <String, dynamic>{
        'type': type,
        'viewZoneId': viewZoneId,
        'y': y,
      },
    });

const int _contentViewZone = 8;
const int _gutterViewZone = 5;
const int _contentText = 6;

final Map<String, dynamic> _scenarios = <String, dynamic>{
  'construction': <String, dynamic>{
    'lineHeight': 18,
    'diff': _diff(<int>[4, 6], <int>[4, 5]),
    'steps': <Object?>[
      _step('visible', <String, dynamic>{'setVisibility': true}),
      _step('redundant-visible', <String, dynamic>{'setVisibility': true}),
      _step('hidden', <String, dynamic>{'setVisibility': false}),
      _step('redundant-hidden', <String, dynamic>{'setVisibility': false}),
      _step('dispose', <String, dynamic>{'dispose': true}),
    ],
  },
  'deletionMultiple': <String, dynamic>{
    'lineHeight': 20,
    'diff': _diff(<int>[4, 7], <int>[4, 4]),
    'steps': <Object?>[
      _menu('show', 12, 34),
      _run('run'),
      _mousedown('mousedown', true, 17),
      _run('run-mouse'),
    ],
  },
  'changedMultiple': <String, dynamic>{
    'lineHeight': 20,
    'diff': _diff(<int>[4, 7], <int>[4, 6]),
    'steps': <Object?>[_menu('show', 1, 2), _run('run')],
  },
  'deletionSingle': <String, dynamic>{
    'diff': _diff(<int>[4, 5], <int>[4, 4]),
    'steps': <Object?>[_menu('show', 0, 0), _run('run')],
  },
  'changedSingle': <String, dynamic>{
    'diff': _diff(<int>[4, 5], <int>[4, 6]),
    'steps': <Object?>[_menu('show', 0, 0), _run('run')],
  },
  'emptyLineLF': <String, dynamic>{
    'lineHeight': 20,
    'marginPosition': <int>[100, 0],
    'diff': _diff(<int>[10, 12], <int>[10, 10]),
    'lines': <String, dynamic>{'10': '', '11': ''},
    'eol': 'LF',
    'steps': <Object?>[
      _mousemove('move-to-11', _contentViewZone, 'vz-1', 125),
      _mousedown('mousedown', true, 5),
      _run('run'),
      _step('set-crlf', <String, dynamic>{'setEol': 'CRLF'}),
      _run('run-crlf'),
    ],
  },
  'emptyLineCRLF': <String, dynamic>{
    'lineHeight': 20,
    'marginPosition': <int>[100, 0],
    'diff': _diff(<int>[10, 13], <int>[10, 11]),
    'lines': <String, dynamic>{'10': '', '11': '', '12': 'text'},
    'eol': 'CRLF',
    'steps': <Object?>[
      _mousemove('move-to-12', _contentViewZone, 'vz-1', 145),
      _mousedown('mousedown', true, 5),
      _run('run'),
    ],
  },
  'nonEmptyLine': <String, dynamic>{
    'lineHeight': 20,
    'marginPosition': <int>[50, 0],
    'diff': _diff(<int>[3, 5], <int>[3, 4]),
    'lines': <String, dynamic>{'3': 'alpha', '4': 'beta'},
    'steps': <Object?>[
      _mousemove('move-to-4', _gutterViewZone, 'vz-1', 75),
      _mousedown('mousedown', true, 9),
      _run('run'),
    ],
  },
  'readOnly': <String, dynamic>{
    'readOnly': true,
    'diff': _diff(<int>[4, 6], <int>[4, 5]),
    'steps': <Object?>[_menu('show', 7, 8), _run('run')],
  },
  'shadowDOM': <String, dynamic>{
    'useShadowDOM': true,
    'modifiedDomNode': 'modDom',
    'diff': _diff(<int>[4, 5], <int>[4, 4]),
    'steps': <Object?>[_mousedown('mousedown', true, 3)],
  },
  'shadowDOMIOS': <String, dynamic>{
    'useShadowDOM': true,
    'isIOS': true,
    'modifiedDomNode': 'modDom',
    'diff': _diff(<int>[4, 5], <int>[4, 4]),
    'steps': <Object?>[_mousedown('mousedown', true, 3)],
  },
  'noShadowNode': <String, dynamic>{
    'useShadowDOM': true,
    'diff': _diff(<int>[4, 5], <int>[4, 4]),
    'steps': <Object?>[_mousedown('mousedown', true, 3)],
  },
  'mouseZones': <String, dynamic>{
    'lineHeight': 20,
    'marginPosition': <int>[100, 0],
    'diff': _diff(<int>[4, 6], <int>[4, 5]),
    'steps': <Object?>[
      _mousemove('content-zone', _contentViewZone, 'vz-1', 125),
      _mousemove('gutter-zone', _gutterViewZone, 'vz-1', 145),
      _mousemove('wrong-zone-id', _contentViewZone, 'other', 165),
      _mousemove('content-text', _contentText, 'vz-1', 185),
      _mousemove('gutter-wrong-id', _gutterViewZone, 'other', 205),
      _mousemove('back-to-zone', _contentViewZone, 'vz-1', 225),
    ],
  },
  'viewLineCounts': <String, dynamic>{
    'lineHeight': 20,
    'marginPosition': <int>[100, 0],
    'actionsPosition': <int>[30, 10],
    'viewLineCounts': <int>[2, 3],
    'diff': _diff(<int>[4, 10], <int>[4, 8]),
    'steps': <Object?>[
      _mousemove('offset-3', _contentViewZone, 'vz-1', 165),
      _mousedown('mousedown-offset-3', true, 11),
      _run('run-offset-3'),
      _mousemove('offset-4', _contentViewZone, 'vz-1', 185),
      _menu('show-offset-4', 1, 2),
      _run('run-offset-4'),
      _mousemove('offset-beyond', _contentViewZone, 'vz-1', 305),
      _menu('show-beyond', 1, 2),
      _run('run-beyond'),
    ],
  },
  'noViewLineCounts': <String, dynamic>{
    'lineHeight': 20,
    'marginPosition': <int>[100, 0],
    'diff': _diff(<int>[4, 10], <int>[4, 8]),
    'steps': <Object?>[
      _mousemove('offset-3', _contentViewZone, 'vz-1', 165),
      _menu('show', 1, 2),
      _run('run'),
    ],
  },
  'emptyViewLineCounts': <String, dynamic>{
    'lineHeight': 20,
    'marginPosition': <int>[100, 0],
    'viewLineCounts': <int>[],
    'diff': _diff(<int>[4, 8], <int>[4, 6]),
    'steps': <Object?>[
      _mousemove('offset-2', _contentViewZone, 'vz-1', 145),
      _menu('show', 1, 2),
      _run('run'),
    ],
  },
  'mousedownButtons': <String, dynamic>{
    'lineHeight': 20,
    'marginPosition': <int>[40, 10],
    'actionsPosition': <int>[25, 12],
    'diff': _diff(<int>[4, 5], <int>[4, 4]),
    'steps': <Object?>[
      _mousedown('non-left', false, 3),
      _mousedown('left', true, 27),
      _step('hide', <String, dynamic>{'hideMenu': true}),
    ],
  },
  'baseActionsAndHide': <String, dynamic>{
    'diff': _diff(<int>[4, 6], <int>[4, 5]),
    'steps': <Object?>[
      _menu('show-base', 6, 7, <String, dynamic>{
        'baseActions': <Object?>[
          <String, dynamic>{'id': 'base.a', 'label': 'Base A'},
          <String, dynamic>{'id': 'base.b', 'label': 'Base B'},
        ],
        'hide': true,
      }),
      _run('run-base'),
      _step('hide', <String, dynamic>{'hideMenu': true}),
      _step('hide-again', <String, dynamic>{'hideMenu': true}),
      _mousedown('mousedown-no-base', true, 4),
    ],
  },
  'copyRegistration': <String, dynamic>{
    'diff': _diff(<int>[7, 9], <int>[7, 8]),
    'steps': <Object?>[
      _step('noop'),
      _step('dispose', <String, dynamic>{'dispose': true}),
      _step('dispose-again', <String, dynamic>{'dispose': true}),
    ],
  },
};

void main() {
  group('inlineDiffDeletedCodeMargin.ts meta', () {
    test('exports match transpiled source', () {
      final Map<String, Object?> result =
          margin.replayScenario('meta', const <String, dynamic>{});
      expect(result['exports'], equals(_truthList(_truth['exports'])));
    });
  });

  group('inlineDiffDeletedCodeMargin.ts scenarios', () {
    final Map<String, dynamic> scenarios = _truthMap(_truth['scenarios']);
    for (final String name in scenarios.keys) {
      test('replay $name', () {
        final Map<String, dynamic> truth = _truthMap(scenarios[name]);
        final Map<String, Object?> result = margin.replayScenario(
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
