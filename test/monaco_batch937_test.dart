// batch937 — replay of tool/ts2dart/_batch937_truth.json, recorded from the
// real `gotoSymbolQuickAccess.ts` `doGetSymbolPicks`.
//
// The Dart side drives the **real port** and compares the full pick list.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/fuzzy_scorer.dart'
    show prepareQuery;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/languages.dart'
    show SymbolTag;
import 'package:semi_design_flutter/src/monaco/editor/contrib/quick_access/browser/goto_symbol_quick_access.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch937_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _FakeSymbol {
  _FakeSymbol(this.name, this.kind, this.containerName, this.tags, this.range);

  final String name;
  final int kind;
  final String? containerName;
  final List<int> tags;
  final Range range;

  Range get selectionRange =>
      Range(range.startLineNumber, range.startColumn, range.startLineNumber,
          range.startColumn + name.length);
}

List<_FakeSymbol> _symbols() => <_FakeSymbol>[
      _FakeSymbol('alpha', 12, 'A', <int>[], Range(1, 1, 10, 1)),
      _FakeSymbol('beta', 13, 'B', <int>[], Range(1, 1, 10, 1)),
      _FakeSymbol('gamma', 12, 'A', <int>[], Range(1, 1, 10, 1)),
      _FakeSymbol('delta', 5, 'C', <int>[SymbolTag.Deprecated], Range(1, 1, 10, 1)),
    ];

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch937 gotoSymbolQuickAccess (truth replay)', () {
    test('doGetSymbolPicks matches truth', () {
      for (final Object? raw in truth['cases']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final String rawQuery = c['query']! as String;

        final SymbolPicksResult actual = doGetSymbolPicks(
          _symbols(),
          prepareQuery(rawQuery),
        );

        final List<Map<String, Object?>> expected =
            (c['entries']! as List<Object?>).cast<Map<String, Object?>>();
        expect(actual.picks.length, expected.length,
            reason: '$name entry count');

        for (int i = 0; i < expected.length; i++) {
          final Map<String, Object?> e = expected[i];
          final Object? pick = actual.picks[i];
          if (e['separator'] == true) {
            expect(pick, isA<IQuickPickSeparator>(),
                reason: '$name[$i] should be a separator');
            expect((pick! as IQuickPickSeparator).label, e['label'],
                reason: '$name[$i] separator label');
          } else {
            expect(pick, isA<IGotoSymbolQuickPickItem>(),
                reason: '$name[$i] should be an item');
            final IGotoSymbolQuickPickItem item =
                pick! as IGotoSymbolQuickPickItem;
            expect(item.label, e['label'], reason: '$name[$i].label');
            expect(item.kind, e['kind'], reason: '$name[$i].kind');
            expect(item.index, e['index'], reason: '$name[$i].index');
            expect(item.description, e['description'],
                reason: '$name[$i].description');
            expect(item.symbolName, e['symbolName'],
                reason: '$name[$i].symbolName');
            expect(item.strikethrough, e['strikethrough'],
                reason: '$name[$i].strikethrough');
            expect(item.score != null, e['scoreIsNumber'],
                reason: '$name[$i].scoreIsNumber');
          }
        }
      }
    });

    test('kind-scoped output is grouped with per-kind counts', () {
      final SymbolPicksResult result =
          doGetSymbolPicks(_symbols(), prepareQuery(':'));
      final List<IQuickPickSeparator> separators = result.separators;
      // methods (1), variables (2), constants (1)
      expect(separators.map((IQuickPickSeparator s) => s.label).toList(),
          <String>['methods (1)', 'variables (2)', 'constants (1)']);
      expect(result.items.length, 4);
    });

    test('deprecated symbols are struck through', () {
      final SymbolPicksResult result =
          doGetSymbolPicks(_symbols(), prepareQuery(''));
      final IGotoSymbolQuickPickItem delta = result.items
          .firstWhere((IGotoSymbolQuickPickItem i) => i.symbolName == 'delta');
      expect(delta.strikethrough, isTrue);
      expect(delta.highlights, isNull);
    });

    test('prefix constants match the source', () {
      expect(QuickAccessSymbolPrefixes.prefix, '@');
      expect(QuickAccessSymbolPrefixes.scopePrefix, ':');
      expect(QuickAccessSymbolPrefixes.prefixByCategory, '@:');
    });
  });
}
