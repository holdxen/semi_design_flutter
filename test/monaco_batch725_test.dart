// 1:1 replay of goToDefinitionAtPosition.ts contribution against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/contrib/goto_symbol/browser/link/go_to_definition_at_position.dart'
    as link;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch725_truth.json').readAsStringSync())
        as Map<String, Object?>;

Object? _norm(Object? value) {
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map((k, v) => MapEntry<String, Object?>('$k', _norm(v)));
  }
  if (value is num) return value.toDouble();
  return value;
}

class _TargetModel {
  final List<String> lines = <String>[
    '    class Foo {',
    '      int x;',
    '      int y;',
    '    }',
    '    // tail',
  ];

  int getLineCount() => lines.length;

  int getLineFirstNonWhitespaceColumn(int lineNumber) =>
      (lines[lineNumber - 1].indexOf(RegExp(r'\S')) + 1);

  Object validateRange(Object range) => range;

  String getValueInRange(Object range) {
    final dynamic r = range;
    final int start = r.startLineNumber as int;
    final int end = r.endLineNumber as int;
    return lines.sublist(start - 1, end - 1).join('\n');
  }
}

class _Decorations extends link.GotoDefinitionDecorations {}

class _Gesture implements link.GotoDefinitionGesture {
  @override
  Object onMouseMoveOrRelevantKeyDown(void Function(Object event) listener) =>
      Object();

  @override
  Object onExecute(void Function(Object event) listener) => Object();

  @override
  Object onCancel(void Function() listener) => Object();

  @override
  void dispose() {}
}

class _Editor {
  _Editor({this.hasModelValue = true});

  bool hasModelValue;
  Object? model;
  final List<String> calls = <String>[];
  final _Decorations decorations = _Decorations();

  bool hasModel() => hasModelValue;

  Object getModel() => model ??= <String, Object?>{
    'word': 'foo',
    'startColumn': 1,
    'endColumn': 4,
  };

  Object createDecorationsCollection() => decorations;
  Object onDidChangeCursorPosition(void Function(Object e) cb) => Object();
  Object onKeyDown(void Function(Object e) cb) => Object();

  void setPosition(Position position) => calls.add('setPosition:$position');

  Object? getOption(String key) => key == 'definitionLinkOpensInPeek' ? true : null;

  Object? invokeWithinContext(Object? Function(Object accessor) fn) =>
      fn(<String, Object?>{});

  Object? getContribution(String id) => null;
}

class _Ref {
  _Ref(this.object);

  final Object object;
  bool disposed = false;

  void dispose() => disposed = true;
}

Map<String, Object?> _mouse([
  Map<String, Object?> overrides = const <String, Object?>{},
]) =>
    <String, Object?>{
      'target': <String, Object?>{
        'type': link.mouseTargetTypeContentText,
        'detail': <String, Object?>{},
      },
      'isLeftClick': true,
      'isNoneOrSingleMouseDown': true,
      'hasTriggerModifier': true,
      ...overrides,
    };

Map<String, int> _range(int sl, int sc, int el, int ec) =>
    <String, int>{
      'startLineNumber': sl,
      'startColumn': sc,
      'endLineNumber': el,
      'endColumn': ec,
    };

List<Object?> _decorationSnapshot(
  link.GotoDefinitionDecorations decorations, [
  bool includeInline = true,
]) =>
    decorations.get().map((Object? raw) {
      final Map<String, Object?> d = (raw as Map).cast<String, Object?>();
      final Map<String, Object?> options = (d['options'] as Map).cast<String, Object?>();
      final Object? hover = options['hoverMessage'];
      final List<Object?> row = <Object?>[
        '${d['range']}',
        options['description'],
      ];
      if (includeInline) row.add(options['inlineClassName'] ?? '');
      row.add(hover is link.GotoDefinitionMarkdownString ? hover.value : '');
      return row;
    }).toList();

void main() {
  final Map<String, Object?> expected = <String, Object?>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    expected[entry[0] as String] = entry[1];
  }
  final Map<String, List<List<Object?>>> actual =
      <String, List<List<Object?>>>{};

  void record(String name, List<Object?> asserts) {
    actual[name] = asserts.map((Object? a) => (a as List<Object?>).toList()).toList();
  }

  final _TargetModel target = _TargetModel();
  List<Object?> definitions = <Object?>[];
  final List<Object?> loadedRefs = <Object?>[];
  final List<Map<String, Object?>> actionConfigs = <Map<String, Object?>>[];
  bool inPeek = false;

  link.gotoDefinitionGestureFactory = (Object editor) => _Gesture();
  link.gotoDefinitionValidateState = () => true;
  link.gotoDefinitionProviderHas = (Object model) => true;
  link.gotoDefinitionFindDefinitions = (Position position) async => definitions;
  link.gotoDefinitionCreateModelReference = (Object uri) async {
    loadedRefs.add(uri);
    return _Ref(<String, Object?>{'textEditorModel': target});
  };
  link.gotoDefinitionGuessLanguageId = (Object uri) => 'dart';
  link.gotoDefinitionInPeekEditor = () => inPeek;
  link.gotoDefinitionRunAction = (
    Map<String, Object?> config,
    Map<String, Object?> desc,
  ) =>
      actionConfigs.add(config);

  link.GotoDefinitionAtPositionEditorContribution makeContribution([
    _Editor? editor,
  ]) =>
      link.GotoDefinitionAtPositionEditorContribution(
        editor ?? _Editor(),
        Object(),
        Object(),
        Object(),
      );

  test('constants and registration', () {
    link.registerGotoDefinitionAtPosition();
    record('constants', <Object?>[
      <Object?>['val', link.GotoDefinitionAtPositionEditorContribution.ID],
      <Object?>[
        'val',
        '${link.GotoDefinitionAtPositionEditorContribution.MAX_SOURCE_PREVIEW_LINES}'
      ],
      <Object?>['json', jsonEncode(link.gotoDefinitionRegisteredContributions)],
    ]);
  });

  test('isEnabled conditions', () {
    final link.GotoDefinitionAtPositionEditorContribution c =
        makeContribution();
    final List<bool> checks = <bool>[
      c.isEnabled(_mouse()),
      c.isEnabled(_mouse(<String, Object?>{'isLeftClick': false})),
      c.isEnabled(_mouse(<String, Object?>{'isNoneOrSingleMouseDown': false})),
      c.isEnabled(_mouse(<String, Object?>{'target': <String, Object?>{
        'type': link.mouseTargetTypeContentWidget,
        'detail': <String, Object?>{},
      }})),
      c.isEnabled(_mouse(<String, Object?>{'target': <String, Object?>{
        'type': link.mouseTargetTypeContentText,
        'detail': <String, Object?>{
          'injectedText': <String, Object?>{
            'options': link.ModelDecorationInjectedTextOptions(),
          },
        },
      }})),
      c.isEnabled(_mouse(<String, Object?>{'hasTriggerModifier': false})),
      c.isEnabled(
        _mouse(<String, Object?>{'hasTriggerModifier': false}),
        <String, Object?>{'keyCodeIsTriggerKey': true},
      ),
    ];
    link.gotoDefinitionProviderHas = (Object model) => false;
    checks.add(c.isEnabled(_mouse()));
    link.gotoDefinitionProviderHas = (Object model) => true;
    final link.GotoDefinitionAtPositionEditorContribution c2 =
        makeContribution(_Editor(hasModelValue: false));
    checks.add(c2.isEnabled(_mouse()));
    record('isEnabled', <Object?>[
      <Object?>['vals', jsonEncode(checks.map((bool b) => '$b').toList())],
    ]);
  });

  test('preview range and indentation stripping', () {
    final link.GotoDefinitionAtPositionEditorContribution c =
        makeContribution();
    record('preview', <Object?>[
      <Object?>[
        'val',
        '${c.getPreviewRangeBasedOnIndentation(target, 1)}'
      ],
      <Object?>[
        'val',
        c.getPreviewValue(target, 1, <String, Object?>{
          'range': _range(1, 1, 10, 1),
        }),
      ],
    ]);
  });

  test('multiple results decoration', () async {
    definitions = <Object?>[
      <String, Object?>{
        'uri': 'file:///target.dart',
        'range': _range(1, 1, 2, 1),
        'originSelectionRange': _range(1, 1, 1, 4),
      },
      <String, Object?>{
        'uri': 'file:///target.dart',
        'range': _range(4, 1, 5, 1),
        'originSelectionRange': _range(1, 2, 1, 4),
      },
    ];
    loadedRefs.clear();
    final _Editor editor = _Editor();
    final link.GotoDefinitionAtPositionEditorContribution c =
        makeContribution(editor);
    await c.startFindDefinition(Position(1, 1));
    record('multipleResults', <Object?>[
      <Object?>['json', jsonEncode(_decorationSnapshot(c.linkDecorations))],
      <Object?>['vals', jsonEncode(<String>['${loadedRefs.length}'])],
    ]);
  });

  test('single result preview decoration', () async {
    definitions = <Object?>[
      <String, Object?>{
        'uri': 'file:///target.dart',
        'range': _range(1, 1, 10, 1),
        'originSelectionRange': _range(1, 1, 1, 4),
      },
    ];
    loadedRefs.clear();
    final _Editor editor = _Editor();
    final link.GotoDefinitionAtPositionEditorContribution c =
        makeContribution(editor);
    await c.startFindDefinition(Position(1, 1));
    record('singleResult', <Object?>[
      <Object?>['json', jsonEncode(_decorationSnapshot(c.linkDecorations, false))],
      <Object?>['vals', jsonEncode(<String>['${loadedRefs.length}'])],
    ]);
  });

  test('gotoDefinition action configuration', () async {
    actionConfigs.clear();
    final _Editor editor = _Editor();
    final link.GotoDefinitionAtPositionEditorContribution c =
        makeContribution(editor);
    await c.gotoDefinition(Position(1, 1), false);
    await c.gotoDefinition(Position(1, 1), true);
    inPeek = true;
    await c.gotoDefinition(Position(1, 1), false);
    inPeek = false;
    record('gotoDefinition', <Object?>[
      <Object?>[
        'json',
        jsonEncode(actionConfigs
            .map((Map<String, Object?> config) => <Object?>[
                  config['openToSide'],
                  config['openInPeek'],
                  config['muteMessage'],
                ])
            .toList()),
      ],
      <Object?>[
        'vals',
        jsonEncode(<String>[
          '${actionConfigs.length}',
          editor.calls.join(','),
        ]),
      ],
    ]);
  });

  test('all cases match TS truth', () {
    expect(actual.keys.length, equals(expected.length));
    for (final MapEntry<String, Object?> entry in expected.entries) {
      final List<Object?> ts =
          ((entry.value as Map<String, Object?>)['asserts'] as List<Object?>);
      final List<Object?> dartAsserts = actual[entry.key]!;
      expect(dartAsserts.length, equals(ts.length), reason: entry.key);
      for (int i = 0; i < ts.length; i++) {
        final List<Object?> t = ts[i] as List<Object?>;
        final List<Object?> d = dartAsserts[i] as List<Object?>;
        expect(d[0], equals(t[0]), reason: '${entry.key}#$i kind');
        if (t[0] == 'json' || t[0] == 'vals') {
          expect(_norm(jsonDecode(d[1] as String)),
              equals(_norm(jsonDecode(t[1] as String))),
              reason: '${entry.key}#$i payload');
        } else {
          expect('${d[1]}', equals('${t[1]}'), reason: '${entry.key}#$i value');
        }
      }
    }
  });
}
