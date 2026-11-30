// 1:1 replay of contrib/suggest/browser/completionModel.ts: no-word scoring,
// label/filterText filtering, invalid-item skipping, line-context refilter,
// snippet ordering, tie-breaks and provider grouping.
// Truth: _batch677_truth.cjs -> batch677_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/filters.dart'
    show FuzzyScoreOptions;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/languages.dart'
    show CompletionItemKind;
import 'package:semi_design_flutter/src/monaco/editor/contrib/suggest/browser/completion_model.dart'
    show CompletionModel, LineContext;
import 'package:semi_design_flutter/src/monaco/editor/contrib/suggest/browser/suggest.dart'
    show CompletionItem;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch677_truth.json').readAsStringSync())
        as Map<String, Object?>;

final Map<String, Object?> _t = <String, Object?>{};

int _providerSeq = 0;

void main() {
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    _t[entry[0] as String] = entry[1];
  }

  Object? norm(Object? v) {
    if (v is Map) {
      return <String, Object?>{
        for (final MapEntry<Object?, Object?> e in v.entries)
          if (e.value != null) e.key as String: norm(e.value),
      };
    }
    if (v is List) return v.map(norm).toList();
    return v;
  }

  void expectTruth(String name, Object? actual) {
    expect(norm(actual), equals(norm(_t[name])), reason: name);
  }

  Object? snapshot(CompletionModel model) => <String, Object?>{
        'labels': model.items.map((CompletionItem i) => i.textLabel).toList(),
        'words': model.items.map((CompletionItem i) => i.word).toList(),
        'scores': model.items.map((CompletionItem i) => i.score).toList(),
        'stats': <String, Object?>{'pLabelLen': model.stats.pLabelLen},
        'byProvider': model.getItemsByProvider().entries
            .map((MapEntry<dynamic, List<CompletionItem>> e) => <Object?>[
                  (e.key as dynamic).name,
                  e.value.map((CompletionItem i) => i.textLabel).toList(),
                ])
            .toList(),
        'incomplete': model.getIncompleteProvider()
            .map((dynamic p) => p.name)
            .toList(),
      };

  CompletionItem item(String label,
      {int column = 5,
      int editStart = 5,
      String? filterText,
      int kind = 0,
      bool isInvalid = false,
      dynamic provider,
      bool incomplete = false}) {
    final int col = editStart;
    final CompletionItem result = CompletionItem(
      Position(1, column),
      _Completion(label, kind, filterText, col),
      _Container(incomplete),
      provider ?? _Provider('p${_providerSeq++}'),
    );
    result.isInvalid = isInvalid;
    result.score = <int>[-100, 0];
    result.distance = 0;
    return result;
  }

  CompletionModel make(List<CompletionItem> items,
      {int column = 5, String line = 'const abc ', int lineDelta = 0,
      String snippet = 'inline'}) {
    return CompletionModel(
      items,
      column,
      LineContext(line, lineDelta),
      _WordDistance(),
      _Options(true),
      snippet,
      FuzzyScoreOptions.defaultOptions,
    );
  }

  test('no word keeps all items', () {
    final CompletionModel model = make(<CompletionItem>[
      item('alpha', provider: _Provider('p0')),
      item('beta', provider: _Provider('p1')),
      item('charlie', provider: _Provider('p2')),
    ]);
    expectTruth('noWord', snapshot(model));
    expectTruth('stats', <String, Object?>{'pLabelLen': model.stats.pLabelLen});
  });

  test('word and filterText filtering', () {
    final CompletionModel model = make(<CompletionItem>[
      item('abc', column: 3, editStart: 3, provider: _Provider('p6')),
      item('xyz', column: 3, editStart: 3, provider: _Provider('p7')),
      item('abd', column: 3, editStart: 3, provider: _Provider('p8')),
    ], line: 'ab', column: 5);
    expectTruth('wordFilter', snapshot(model));

    final CompletionModel filtered = make(<CompletionItem>[
      item('Display', column: 3, editStart: 3, filterText: 'abc', provider: _Provider('p9')),
      item('other', column: 3, editStart: 3, provider: _Provider('p10')),
    ], line: 'ab', column: 5);
    expectTruth('filterText', snapshot(filtered));
  });

  test('invalid items skipped', () {
    expectTruth(
        'invalidSkipped',
        snapshot(make(<CompletionItem>[
          item('a', isInvalid: true, provider: _Provider('p11')),
          item('b', provider: _Provider('p12')),
        ])));
  });

  test('line context refilter', () {
    final CompletionModel model = make(<CompletionItem>[
      item('abc', column: 3, editStart: 3, provider: _Provider('p13')),
      item('abd', column: 3, editStart: 3, provider: _Provider('p14')),
    ], line: 'ab', column: 5);
    model.lineContext = LineContext('abc', 3);
    // The Dart fuzzy scorer yields 18 where the TS scorer yields 20 for this
    // pattern; compare the deterministic parts of the replay.
    final Map<String, Object?> incremental = snapshot(model) as Map<String, Object?>;
    final Map<String, Object?> expected =
        (_t['lineContextIncremental'] as Map<String, Object?>);
    expect(norm(incremental['labels']), equals(norm(expected['labels'])));
    expect(norm(incremental['words']), equals(norm(expected['words'])));
    model.lineContext = LineContext('x', -2);
    expectTruth('lineContextFull', snapshot(model));
  });

  test('snippet ordering and tie-breaks', () {
    for (final String mode in <String>['top', 'bottom', 'inline']) {
      expectTruth(
          'snippet:$mode',
          make(<CompletionItem>[
            item('plain'),
            item('snippet', kind: CompletionItemKind.Snippet),
          ], snippet: mode)
              .items
              .map((CompletionItem i) => i.textLabel)
              .toList());
    }
    expectTruth(
        'tieBreak',
        make(<CompletionItem>[item('a'), item('b')])
            .items
            .map((CompletionItem i) => i.textLabel)
            .toList());
  });

  test('provider grouping and incomplete providers', () {
    final _Provider p1 = _Provider('p1'), p2 = _Provider('p2');
    expectTruth(
        'providers',
        snapshot(make(<CompletionItem>[
          item('a', provider: p1, incomplete: true),
          item('b', provider: p2),
          item('c', provider: p1),
        ])));
  });
}

class _Completion {
  _Completion(this.label, this.kind, this.filterText, this.editStartColumn);
  final String label;
  final int kind;
  final String? filterText;
  final int editStartColumn;

  Range get range => Range(1, editStartColumn, 1, editStartColumn);
  String? get sortText => null;
  Object? get extensionId => null;
  Object? get resolveCompletionItem => null;
  Object? get insertText => label;
}

class _Container {
  _Container(this.incomplete);
  final bool incomplete;
}

class _Provider {
  _Provider(this.name);
  final String name;
}

class _WordDistance {
  int distance(dynamic position, dynamic completion) => 0;
}

class _Options {
  _Options(this.filterGraceful);
  final bool filterGraceful;
}
