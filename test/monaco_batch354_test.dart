import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/diff_editor/components/diff_editor_editors.dart'
    as de;

final Map<String, dynamic> _truth =
    jsonDecode(File('tool/ts2dart/batch354_truth.json').readAsStringSync())
        as Map<String, dynamic>;

Map<String, dynamic> _truthMap(Object? value) =>
    (value as Map).cast<String, dynamic>();

const Object _absent = Object();

Map<String, dynamic> _scenario({
  bool? sideBySide,
  bool? originalEditable,
  Object? diffWordWrap,
  bool? diffCodeLens,
  bool? hideUnchangedRegions,
  bool? accessibilityVerbose,
  Object? unicodeHighlight,
  Object? stickyScroll,
  Object? originalAriaLabel,
  Object? modifiedAriaLabel,
  Object? keybindingAriaLabel = _absent,
  Map<String, Object?>? widgetOptions,
  Map<String, dynamic>? editors,
  List<Object?> steps = const <Object?>[],
}) {
  final Map<String, dynamic> config = <String, dynamic>{
    'sideBySide': sideBySide,
    'originalEditable': originalEditable,
    'diffWordWrap': diffWordWrap,
    'diffCodeLens': diffCodeLens,
    'hideUnchangedRegions': hideUnchangedRegions,
    'accessibilityVerbose': accessibilityVerbose,
    'unicodeHighlight': unicodeHighlight,
    'stickyScroll': stickyScroll,
    'originalAriaLabel': originalAriaLabel,
    'modifiedAriaLabel': modifiedAriaLabel,
    'widgetOptions': widgetOptions,
    'editors': editors,
    'steps': steps,
  };
  if (!identical(keybindingAriaLabel, _absent)) {
    config['keybindingAriaLabel'] = keybindingAriaLabel;
  }
  return config;
}

final Map<String, dynamic> _defaultHighlight = <String, dynamic>{
  'nonBasicASCII': true,
  'ambiguousCharacters': true,
  'invisibleCharacters': true,
};

final Map<String, dynamic> _defaultStickyScroll = <String, dynamic>{
  'enabled': true,
  'maxLineCount': 5,
};

final Map<String, dynamic> _scenarios = <String, dynamic>{
  'sideBySideBasic': _scenario(
    sideBySide: true,
    originalEditable: true,
    diffWordWrap: 'on',
    unicodeHighlight: _defaultHighlight,
    stickyScroll: _defaultStickyScroll,
    widgetOptions: <String, Object?>{
      'originalEditor': <String, Object?>{'ariaLabel': 'widget-original'},
      'modifiedEditor': <String, Object?>{'wordWrap': 'on'},
    },
  ),
  'inlineMode': _scenario(
    sideBySide: false,
    originalEditable: false,
    diffWordWrap: 'off',
    unicodeHighlight: <String, dynamic>{'nonBasicASCII': true},
    stickyScroll: <String, dynamic>{'enabled': true},
    widgetOptions: <String, Object?>{},
  ),
  'hideUnchanged': _scenario(
    sideBySide: true,
    hideUnchangedRegions: true,
    diffCodeLens: false,
    editors: <String, dynamic>{
      'original': <String, dynamic>{
        'scrollbar': <String, dynamic>{
          'verticalHasArrows': true,
          'verticalScrollbarSize': 8,
        },
      },
      'modified': <String, dynamic>{
        'scrollbar': <String, dynamic>{'verticalHasArrows': true},
      },
    },
  ),
  'ariaVerbose': _scenario(
    sideBySide: true,
    accessibilityVerbose: true,
    originalAriaLabel: 'Original diff',
    modifiedAriaLabel: 'Modified diff',
  ),
  'ariaNonVerbose': _scenario(
    sideBySide: true,
    accessibilityVerbose: false,
    originalAriaLabel: ' use Alt+F1 to open the accessibility help. Original diff',
    modifiedAriaLabel: 'Modified diff use Alt+F1 to open the accessibility help.',
  ),
  'ariaNoKeybinding': _scenario(
    sideBySide: true,
    accessibilityVerbose: true,
    keybindingAriaLabel: null,
    originalAriaLabel: 'Original diff',
  ),
  'updateOptions': _scenario(
    sideBySide: true,
    diffWordWrap: 'on',
    originalEditable: true,
    steps: <Object?>[
      <String, dynamic>{
        'label': 'base-label',
        'setEditorOptions': <String, dynamic>{
          'changedOptions': <String, dynamic>{'originalAriaLabel': 'New original'},
        },
      },
      <String, dynamic>{
        'label': 'inline',
        'setRenderSideBySide': false,
        'setEditorOptions': <String, dynamic>{
          'value': <String, dynamic>{
            'unicodeHighlight': <String, dynamic>{'nonBasicASCII': false},
            'stickyScroll': <String, dynamic>{'enabled': false},
          },
          'changedOptions': <String, dynamic>{'modifiedAriaLabel': 'New modified'},
        },
      },
      <String, dynamic>{
        'label': 'side-again',
        'setRenderSideBySide': true,
        'setDiffWordWrap': 'off',
        'setHideUnchangedRegions': true,
        'setOriginalEditable': false,
        'setAccessibilityVerbose': true,
      },
    ],
  ),
  'contentSize': _scenario(
    sideBySide: true,
    editors: <String, dynamic>{
      'original': <String, dynamic>{
        'contentHeight': 30,
        'contentWidth': 70,
      },
      'modified': <String, dynamic>{
        'contentHeight': 55,
        'contentWidth': 90,
      },
    },
    steps: <Object?>[
      <String, dynamic>{
        'label': 'from-modified',
        'contentSize': <String, dynamic>{
          'side': 'modified',
          'contentHeightChanged': true,
          'contentWidthChanged': false,
        },
      },
      <String, dynamic>{
        'label': 'from-original',
        'contentSize': <String, dynamic>{
          'side': 'original',
          'contentHeight': 80,
          'contentWidth': 110,
          'contentHeightChanged': false,
          'contentWidthChanged': true,
        },
      },
      <String, dynamic>{
        'label': 'scroll',
        'setScroll': <String, dynamic>{
          'side': 'modified',
          'scrollTop': 60,
          'scrollHeight': 240,
        },
      },
    ],
  ),
  'focusAndCursors': _scenario(
    sideBySide: true,
    editors: <String, dynamic>{
      'original': <String, dynamic>{
        'focused': false,
        'position': <Object?>[2, 3],
        'model': 'original-model',
      },
      'modified': <String, dynamic>{
        'focused': false,
        'selections': <Object?>[
          <Object?>[4, 5],
          <Object?>[6, 7],
        ],
        'model': 'modified-model',
      },
    },
    steps: <Object?>[
      <String, dynamic>{'label': 'focus-original', 'focus': 'original'},
      <String, dynamic>{
        'label': 'focus-modified',
        'focus': 'modified',
        'blur': 'original',
      },
      <String, dynamic>{
        'label': 'cursors',
        'setSelections': <String, dynamic>{
          'side': 'modified',
          'selections': <Object?>[<Object?>[8, 9]],
        },
        'setPosition': <String, dynamic>{
          'side': 'original',
          'position': <Object?>[3, 4],
        },
      },
      <String, dynamic>{
        'label': 'model',
        'setModel': <String, dynamic>{
          'side': 'modified',
          'model': 'new-modified-model',
        },
      },
      <String, dynamic>{'label': 'blur-modified', 'blur': 'modified'},
    ],
  ),
};

void main() {
  group('diffEditorEditors.ts meta', () {
    test('exports match transpiled source', () {
      final Map<String, Object?> result =
          de.replayScenario('meta', const <String, dynamic>{});
      expect(result['exports'], equals(_truth['exports']));
    });
  });

  group('diffEditorEditors.ts scenarios', () {
    final Map<String, dynamic> scenarios = _truthMap(_truth['scenarios']);
    for (final String name in scenarios.keys) {
      test('editors $name', () {
        final Map<String, dynamic> truth = _truthMap(scenarios[name]);
        final Map<String, Object?> result =
            de.replayScenario('scenario', _scenarios[name] as Map<String, dynamic>);
        expect(result['snapshots'], equals(truth['snapshots']), reason: name);
        expect(result['registrations'], equals(truth['registrations']),
            reason: '$name registrations');
        expect(result['disposed'], equals(truth['disposed']),
            reason: '$name disposed');
      });
    }
  });
}
