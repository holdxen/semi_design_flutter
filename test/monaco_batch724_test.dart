// 1:1 replay of goToCommands.ts action registry against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/contrib/goto_symbol/browser/go_to_commands.dart'
    as gotocommands;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch724_truth.json').readAsStringSync())
        as Map<String, Object?>;

Object? _norm(Object? value) {
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map((k, v) => MapEntry<String, Object?>('$k', _norm(v)));
  }
  if (value is num) return value.toDouble();
  return value;
}

Map<String, Object?> _snapshot(gotocommands.SymbolNavigationAction action) {
  final Map<String, Object?> d = action.desc;
  return <String, Object?>{
    'id': d['id'],
    'config': <Object?>[
      action.configuration.openToSide,
      action.configuration.openInPeek,
      action.configuration.muteMessage,
    ].join(','),
    'title': d['title'],
    'mnemonic': d['mnemonic'] ?? '',
    'f1': d['f1'] == true,
    'precondition': d['precondition'] ?? '',
    'menus': d['menus'] ?? const <Object?>[],
  };
}

class _Editor {
  Object getOption(String key) => const <String, Object?>{
    'alternativeDefinitionCommand': 'alt-def',
    'alternativeDeclarationCommand': 'alt-decl',
    'alternativeTypeDefinitionCommand': 'alt-type',
    'alternativeImplementationCommand': 'alt-impl',
    'multipleDefinitions': 'gotoAndPeek',
    'multipleDeclarations': 'goto',
    'multipleTypeDefinitions': 'peek',
    'multipleImplementations': 'goto',
  };

  bool hasModel() => false;
}

void main() {
  gotocommands.registerGoToCommands();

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

  final List<gotocommands.SymbolNavigationAction> actions =
      gotocommands.SymbolNavigationAction.all().toList();

  test('anchor detection', () {
    const Object model = <String, Object?>{};
    final Position position = Position(2, 3);
    record('anchors', <Object?>[
      <Object?>[
        'vals',
        jsonEncode(<String>[
          gotocommands.SymbolNavigationAnchor.isAnchor(null).toString(),
          gotocommands.SymbolNavigationAnchor.isAnchor(<Object?>{}).toString(),
          gotocommands.SymbolNavigationAnchor.isAnchor(<Object?, Object?>{
            'position': position,
            'model': model,
          }).toString(),
          gotocommands.SymbolNavigationAnchor.isAnchor(
                  gotocommands.SymbolNavigationAnchor(model, position))
              .toString(),
        ]),
      ],
    ]);
  });

  test('registered actions', () {
    record('registry', <Object?>[
      <Object?>[
        'json',
        jsonEncode(actions.map(_snapshot).toList()),
      ],
    ]);
  });

  test('aliases and menu items', () {
    record('aliases', <Object?>[
      <Object?>['json', jsonEncode(gotocommands.gotoCommandsAliases)],
      <Object?>['json', jsonEncode(gotocommands.gotoCommandsMenuItems)],
    ]);
  });

  test('no-result messages', () {
    record('messages', <Object?>[
      <Object?>[
        'json',
        jsonEncode(actions
            .map((gotocommands.SymbolNavigationAction a) => <Object?>[
                  a.desc['id'],
                  a.noResultMessage(<String, Object?>{'word': 'foo'}),
                  a.noResultMessage(null),
                ])
            .toList()),
      ],
    ]);
  });

  test('goto options', () {
    final _Editor editor = _Editor();
    record('options', <Object?>[
      <Object?>[
        'json',
        jsonEncode(actions
            .map((gotocommands.SymbolNavigationAction a) => <Object?>[
                  a.desc['id'],
                  a.alternativeCommand(editor) ?? 'undefined',
                  a.goToPreference(editor) ?? 'undefined',
                ])
            .toList()),
      ],
    ]);
  });

  test('no-model command resolves', () async {
    await actions.first.runEditorCommand(<String, Object?>{}, _Editor());
    record('noModel', <Object?>[<Object?>['val', 'resolved']]);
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
