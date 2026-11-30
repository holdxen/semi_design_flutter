// 1:1 replay of the official CompletionModel suite: cached filtering,
// incomplete providers, fuzzy snippets, zero-length word, snippet prefix
// sorting, filterText/sortText cases, incremental narrowing, relaxed matching
// and emmet ordering. Truth: _batch678_truth.cjs -> batch678_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/filters.dart'
    show FuzzyScoreOptions;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show IRange;
import 'package:semi_design_flutter/src/monaco/editor/common/languages.dart'
    show CompletionItemKind;
import 'package:semi_design_flutter/src/monaco/editor/contrib/suggest/browser/completion_model.dart'
    show CompletionModel, LineContext;
import 'package:semi_design_flutter/src/monaco/editor/contrib/suggest/browser/suggest.dart'
    show CompletionItem, SnippetSortOrder, getSuggestionComparator;
import 'package:semi_design_flutter/src/monaco/editor/contrib/suggest/test/browser/completion_model.test.dart'
    as official show runAll;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch678_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = <String, Object?>{};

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

  CompletionItem item(Object label, int overwriteBefore,
      [int kind = CompletionItemKind.Property,
      bool incomplete = false,
      Position? position,
      String? sortText,
      String? filterText]) {
    position ??= Position(1, 1);
    final String textLabel =
        label is String ? label : (label as _Label).label;
    final _Completion completion = _Completion(
      textLabel,
      kind,
      sortText: sortText,
      filterText: filterText,
      range: _Range(position.lineNumber, position.column - overwriteBefore,
          position.lineNumber, position.column),
    );
    final CompletionItem result = CompletionItem(
        position,
        completion,
        _Container(incomplete),
        <String, Object?>{'_debugDisplayName': 'test'});
    return result;
  }

  CompletionModel make(List<CompletionItem> items, int column, String line,
      [int delta = 0, String mode = 'inline']) {
    return CompletionModel(items, column, LineContext(line, delta),
        _NoDistance(), _Options(), mode, FuzzyScoreOptions.defaultOptions);
  }

  List<Object?> labels(CompletionModel model) =>
      model.items.map((CompletionItem i) => i.textLabel).toList();

  test('translated official suite assertions', () {
    official.runAll();
  });

  test('cached filtering and incomplete providers', () {
    final CompletionModel model = make(<CompletionItem>[
      item('foo', 3), item('Foo', 3), item('foo', 2),
    ], 1, 'foo');
    final List<CompletionItem> now = model.items;
    final bool sameContext = identical(now, model.items);
    model.lineContext = LineContext('foo', 0);
    final bool sameContextAfter = identical(now, model.items);
    model.lineContext = LineContext('foo1', 1);
    final bool changedAfter = !identical(now, model.items);
    expectTruth('filteringCached', <String, Object?>{
      'sameContext': sameContext,
      'sameContextAfter': sameContextAfter,
      'changedAfter': changedAfter,
    });

    final CompletionModel incompleteModel = make(<CompletionItem>[
      item('foo', 3, CompletionItemKind.Property, true), item('foo', 2),
    ], 1, 'foo');
    expectTruth('completeIncomplete', <String, Object?>{
      'base': 0,
      'incomplete': incompleteModel.getIncompleteProvider().length,
    });
  });

  test('fuzzy snippets and zero length word', () {
    final CompletionModel fuzzy = make(<CompletionItem>[
      for (int i = 1; i <= 5; i++)
        item('foobar$i', 1, CompletionItemKind.Property, false, Position(1, 2)),
      item('foofoo1', 1, CompletionItemKind.Property, true, Position(1, 2)),
    ], 2, 'f');
    expectTruth('fuzzySnippets', <String, Object?>{
      'incomplete': fuzzy.getIncompleteProvider().length,
      'count': fuzzy.items.length,
    });
    expectTruth(
        'zeroLengthWord',
        labels(make(<CompletionItem>[
          item('    </div', 4), item('a', 0), item('p', 0),
          item('    </tag', 4), item('    XYZ', 4),
        ], 1, '   <')));
  });

  test('snippet prefix sorting', () {
    for (final String mode in <String>['top', 'bottom', 'inline']) {
      final String caseName = 'snippet${mode[0].toUpperCase()}${mode.substring(1)}';
      expectTruth(
          caseName,
          labels(make(<CompletionItem>[
            item(mode == 'top' ? 'Snippet1' : 'snippet1', 1, CompletionItemKind.Snippet),
            item('tnippet2', 1, CompletionItemKind.Snippet),
            item(mode == 'bottom' ? 'Semver' : 'semver', 1),
          ], 1, 's', 0, mode)));
    }
  });

  test('filterText and sortText cases', () {
    final CompletionModel filtered = make(<CompletionItem>[
      item('Map - java.util', 1, CompletionItemKind.Property, false, null, null, 'Map'),
      item('Map - java.util', 1),
    ], 1, 'M');
    final int before = filtered.items.length;
    filtered.lineContext = LineContext('Map ', 3);
    expectTruth('filterTextIgnored', <String, Object?>{
      'before': before,
      'after': filtered.items.length,
    });

    final CompletionModel sortModel = make(<CompletionItem>[
      item('<- groups', 2, CompletionItemKind.Property, false, Position(1, 3),
          '00002', '  groups'),
      item('source', 0, CompletionItemKind.Property, false, Position(1, 3),
          '00001', 'source'),
    ], 3, '  ');
    expectTruth('sortTextIgnored', labels(sortModel));

    final List<CompletionItem> cmpItems = <CompletionItem>[
      item(_Label('ZZZ'), 0, CompletionItemKind.Operator),
      item(_Label('AAA'), 0, CompletionItemKind.Operator),
      item('III', 0, CompletionItemKind.Operator),
    ];
    cmpItems.sort(getSuggestionComparator(SnippetSortOrder.Inline));
    expectTruth('labelDetails',
        cmpItems.map((CompletionItem i) => i.textLabel).toList());
  });

  test('incremental narrowing, relaxed matching and emmet ordering', () {
    final CompletionModel narrow = make(<CompletionItem>[
      item('console', 0), item('co_new', 0), item('bar', 0), item('car', 0),
      item('foo', 0),
    ], 1, '');
    final List<Object?> counts = <Object?>[narrow.items.length];
    narrow.lineContext = LineContext('c', 1);
    counts.add(narrow.items.length);
    narrow.lineContext = LineContext('cn', 2);
    counts.add(narrow.items.length);
    narrow.lineContext = LineContext('', 0);
    counts.add(narrow.items.length);
    expectTruth('incrementalNarrowing', counts);

    final CompletionModel relaxed = make(<CompletionItem>[
      item('result', 0), item('replyToUser', 0), item('randomLolut', 0),
      item('car', 0), item('foo', 0),
    ], 1, '');
    relaxed.lineContext = LineContext('rlut', 4);
    expectTruth('relaxedMatching', labels(relaxed));

    final CompletionModel emmet = make(<CompletionItem>[
      item('from', 0), item('form', 0), item('form:get', 0),
      item('testForeignMeasure', 0), item('fooRoom', 0),
    ], 1, '');
    emmet.lineContext = LineContext('form', 4);
    final List<Object?> ls = labels(emmet);
    expectTruth('emmetOrdering', <String, Object?>{
      'count': ls.length,
      'first3': ls.sublist(0, 3),
    });
  });
}

class _Label {
  _Label(this.label);
  final String label;
}

class _Range implements IRange {
  _Range(this.startLineNumber, this.startColumn, this.endLineNumber,
      this.endColumn);
  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;
}

class _Completion {
  _Completion(this.label, this.kind, {this.sortText, this.filterText, this.range});
  final Object label;
  final int kind;
  final String? sortText;
  final String? filterText;
  final _Range? range;
  Object? get extensionId => null;
  Object? get resolveCompletionItem => null;
  Object? get insertText => label is String ? label : (label as _Label).label;
}

class _Container {
  _Container(this.incomplete);
  final bool incomplete;
}

class _NoDistance {
  int distance(dynamic position, dynamic completion) => 0;
}

class _Options {
  bool get filterGraceful => true;
}
