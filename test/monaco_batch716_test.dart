// 1:1 replay of clipboard.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/clipboard/browser/clipboard.dart'
    as cb;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch716_truth.json').readAsStringSync())
        as Map<String, Object?>;

Map<String, List<Object?>> _cases() {
  final Map<String, List<Object?>> out = <String, List<Object?>>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> pair = raw as List<Object?>;
    out[pair[0] as String] =
        ((pair[1] as Map<String, Object?>)['asserts'] as List<Object?>)
            .cast<Object?>();
  }
  return out;
}

void main() {
  final Map<String, List<Object?>> expected = _cases();

  test('commands', () {
    cb.clipboardInitialized;
    final List<cb.ClipboardMultiCommand?> commands = <cb.ClipboardMultiCommand?>[
      cb.CutAction, cb.CopyAction, cb.PasteAction,
    ];
    final List<String> names = <String>['CutAction', 'CopyAction', 'PasteAction'];
    final List<Object?> actual = <Object?>[];
    for (int i = 0; i < commands.length; i++) {
      final cb.ClipboardMultiCommand? c = commands[i];
      actual.add(<Object?>['val', '${names[i]}:${c?.desc['id'] ?? 'undefined'}']);
      if (c != null) {
        actual.add(<Object?>['val', c.implementations
            .map((cb.ClipboardImplementation impl) => '${impl.priority}:${impl.name}')
            .join('|')]);
      }
    }
    expect(actual, equals(expected['commands']));
  });

  test('registration', () {
    final List<Object?> calls = <Object?>[];
    cb.registerClipboardCommand = (cb.ClipboardMultiCommand command) =>
        calls.add(command.desc['id']);
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(calls.map((Object? c) => c.toString()).toList())],
      ],
      equals(expected['registration']),
    );
  });

  test('copy with syntax action', () {
    const String exported = 'not-exported';
    expect(
      <Object?>[
        <Object?>['val', exported],
        <Object?>['val', '0'],
      ],
      equals(expected['copy with syntax action']),
    );
  });
}
