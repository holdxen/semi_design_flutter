// 1:1 replay of snippetVariables.ts resolvers.
// Truth: tool/ts2dart/_batch644_truth.cjs -> batch644_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/snippet/browser/snippet_variables.dart'
    show
        ClipboardBasedVariableResolver,
        CompositeSnippetVariableResolver,
        KnownSnippetVariableNames,
        TimeBasedVariableResolver;
import 'package:semi_design_flutter/src/monaco/editor/contrib/snippet/browser/snippet_parser.dart'
    show Variable, VariableResolver;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch644_truth.json').readAsStringSync())
        as Map<String, Object?>;
final List<List<Object?>> _cases = (_truth['cases'] as List)
    .map((Object? c) => (c as List).cast<Object?>())
    .toList();
Map<String, Object?> get _byName => <String, Object?>{
      for (final List<Object?> c in _cases) c[0] as String: c[1],
    };

class _Delegate implements VariableResolver {
  final String match;
  final String value;
  _Delegate(this.match, this.value);
  @override
  String? resolve(Variable variable) => variable.name == match ? value : null;
}

String? _s(Object? v) => v == null ? null : v.toString();

void main() {
  final Map<String, Object?> t = _byName;

  group('snippetVariables.ts (1:1 truth replay)', () {
    test('KnownSnippetVariableNames key count', () {
      expect(KnownSnippetVariableNames.length, (_truth['meta'] as Map<String, Object?>)['knownCount']);
    });

    for (final String key in <String>[
      'CURRENT_YEAR',
      'TM_FILENAME',
      'WORKSPACE_NAME',
      'UUID',
      'RANDOM_HEX',
    ]) {
      test('known:$key', () {
        expect(KnownSnippetVariableNames[key], t['known:$key']);
      });
    }

    test('CompositeSnippetVariableResolver delegate chain', () {
      final CompositeSnippetVariableResolver r =
          CompositeSnippetVariableResolver(<VariableResolver>[
        _Delegate('A', 'fromA'),
        _Delegate('B', 'fromB'),
      ]);
      expect(r.resolve(Variable('A')), t['composite:A']);
      expect(r.resolve(Variable('B')), t['composite:B']);
      expect(r.resolve(Variable('Z')), t['composite:missing']);
    });

    test('ClipboardBasedVariableResolver', () {
      expect(
          ClipboardBasedVariableResolver(() => 'hello', 0, 1, false)
              .resolve(Variable('CLIPBOARD')),
          t['clipboard:plain']);
      expect(
          _s(ClipboardBasedVariableResolver(() => '', 0, 1, false)
              .resolve(Variable('CLIPBOARD'))),
          t['clipboard:empty']);
      expect(
          _s(ClipboardBasedVariableResolver(() => 'hello', 0, 1, false)
              .resolve(Variable('X'))),
          t['clipboard:otherVar']);
      expect(
          ClipboardBasedVariableResolver(() => 'a\nb\nc', 1, 3, true)
              .resolve(Variable('CLIPBOARD')),
          t['clipboard:spreadHit']);
      expect(
          ClipboardBasedVariableResolver(() => 'a\nb\nc', 0, 2, true)
              .resolve(Variable('CLIPBOARD')),
          t['clipboard:spreadMiss']);
      expect(
          ClipboardBasedVariableResolver(() => 'a\n\nb', 1, 2, true)
              .resolve(Variable('CLIPBOARD')),
          t['clipboard:spreadSkipsBlank']);
    });

    test('TimeBasedVariableResolver (fixed 2021-01-15 13:45:30.123)', () {
      final TimeBasedVariableResolver r = TimeBasedVariableResolver(
          date: DateTime(2021, 1, 15, 13, 45, 30, 123));
      for (final String name in <String>[
        'CURRENT_YEAR',
        'CURRENT_YEAR_SHORT',
        'CURRENT_MONTH',
        'CURRENT_DATE',
        'CURRENT_HOUR',
        'CURRENT_MINUTE',
        'CURRENT_SECOND',
        'CURRENT_MILLISECOND',
        'CURRENT_DAY_NAME',
        'CURRENT_DAY_NAME_SHORT',
        'CURRENT_MONTH_NAME',
        'CURRENT_MONTH_NAME_SHORT',
        'CURRENT_SECONDS_UNIX',
        'CURRENT_MILLISECONDS_UNIX',
        'CURRENT_TIMEZONE_OFFSET',
      ]) {
        expect(_s(r.resolve(Variable(name))), t['time:$name'], reason: name);
      }
    });
  });
}
