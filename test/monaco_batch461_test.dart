// 1:1 replay of editor/test/browser/diff/testDiffProviderFactoryService.ts.
// Truth: tool/ts2dart/_batch461_truth.cjs -> batch461_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/cancellation.dart' show CancellationToken;
import '../lib/src/monaco/editor/common/diff/document_diff_provider.dart'
    show IDocumentDiffProviderOptions;
import '../lib/src/monaco/editor/test/browser/diff/test_diff_provider_factory_service.dart'
    show TestDiffProviderFactoryService;

class _Model {
  _Model(this.lines);
  final List<String> lines;

  List<String> getLinesContent() => lines;
  String getValue() => lines.join('\n');
}

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch461_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };
  final Map<String, dynamic> actual = <String, dynamic>{};

  final provider = TestDiffProviderFactoryService().createDiffProvider(Object());
  final options = IDocumentDiffProviderOptions(
    ignoreTrimWhitespace: false,
    maxComputationTimeMs: 5000,
    computeMoves: false,
  );

  test('TestDiffProviderFactoryService matches the real TS results', () async {
    for (final entry in expected.entries) {
      final List<String> originalLines = entry.key == 'identical'
          ? <String>['a', 'b', 'c']
          : entry.key == 'oneChange'
              ? <String>['a', 'b', 'c']
              : entry.key == 'inserted'
                  ? <String>['a', 'c']
                  : <String>['a', 'b', 'c'];
      final List<String> modifiedLines = entry.key == 'identical'
          ? <String>['a', 'b', 'c']
          : entry.key == 'oneChange'
              ? <String>['a', 'B', 'c']
              : entry.key == 'inserted'
                  ? <String>['a', 'b', 'c']
                  : <String>['a', 'c'];
      final r = await (provider as dynamic).computeDiff(
          _Model(originalLines), _Model(modifiedLines), options,
          CancellationToken.none);
      actual[entry.key] = <String, Object?>{
        'identical': r.identical,
        'quitEarly': r.quitEarly,
        'changes': (r.changes as List)
            .map((dynamic c) => <dynamic>[
                  c.original.startLineNumber,
                  c.original.endLineNumberExclusive,
                  c.modified.startLineNumber,
                  c.modified.endLineNumberExclusive,
                ])
            .toList(),
        'moves': (r.moves as List).length,
      };
    }
    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}
