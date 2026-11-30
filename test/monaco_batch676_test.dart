// 1:1 replay of contrib/suggest/browser/suggestMemory.ts: base preselect,
// LRU recency and JSON round-trip, prefix trie hit/substr fallback, and
// SuggestMemoryService strategy/persistence behavior.
// Truth: _batch676_truth.cjs -> batch676_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/contrib/suggest/browser/suggest.dart'
    show CompletionItem;
import 'package:semi_design_flutter/src/monaco/editor/contrib/suggest/browser/suggest_memory.dart'
    show LRUMemory, MemItem, NoMemory, PrefixMemory, SuggestMemoryService;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch676_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = <String, Object?>{};

void main() {
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    _t[entry[0] as String] = entry[1];
  }

  Object? norm(Object? v) {
    if (v is (Object?, Object?)) {
      return <Object?>[norm(v.$1), norm(v.$2)];
    }
    if (v is MemItem) {
      return <String, Object?>{
        'touch': v.touch,
        'type': v.type,
        'insertText': v.insertText,
      };
    }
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

  final Position pos = Position(1, 6);
  final _FakeModel model = _FakeModel();

  CompletionItem item(String label, int kind, String insertText,
      [List<int>? score, bool preselect = false]) {
    final CompletionItem result = CompletionItem(
        pos,
        _Completion(label, kind, insertText, preselect),
        <String, Object?>{'suggestions': <dynamic>[]},
        _Provider());
    // Override derived fields with the test's label/score.
    result.score = score ?? <int>[0, 0];
    return result;
  }

  test('base memory preselect', () {
    final NoMemory memory = NoMemory();
    expectTruth('baseEmpty', memory.select(model, pos, <CompletionItem>[]));
    expectTruth('basePreselect', memory.select(model, pos,
        <CompletionItem>[item('a', 0, 'a'), item('b', 1, 'b', null, true), item('c', 2, 'c')]));
    expectTruth('baseNoPreselect', memory.select(model, pos,
        <CompletionItem>[item('a', 0, 'a'), item('b', 1, 'b'), item('c', 2, 'c', <int>[-1, 0])]));
    expectTruth('noMemoryJSON', memory.toJSON());
  });

  test('LRU memory recency and JSON', () {
    final LRUMemory memory = LRUMemory();
    memory.memorize(model, pos, item('foo', 0, 'foo'));
    memory.memorize(model, pos, item('bar', 1, 'bar'));
    final List<CompletionItem> choices = <CompletionItem>[
      item('bar', 1, 'bar'), item('foo', 0, 'foo'), item('baz', 2, 'baz'),
    ];
    expectTruth('lruRecency', memory.select(model, pos, choices));
    expectTruth('lruJSON', memory.toJSON());
    memory.fromJSON(<dynamic>[
      <dynamic>['typescript/new', <String, Object?>{
        'type': 0, 'insertText': 'new', 'touch': 0,
      }],
    ]);
    expectTruth('lruFromJSON', <String, Object?>{
      'index': memory.select(model, pos, <CompletionItem>[item('new', 0, 'new')]),
      'json': memory.toJSON(),
    });
    expectTruth('lruWhitespaceFallback',
        memory.select(_FakeModel(line: 'const abc  '), pos, choices));
  });

  test('prefix memory trie and JSON', () {
    final PrefixMemory memory = PrefixMemory();
    memory.memorize(model, pos, item('abcd', 0, 'abcd'));
    final List<CompletionItem> choices = <CompletionItem>[
      item('other', 1, 'other'), item('abcd', 0, 'abcd'),
    ];
    expectTruth('prefixHit', memory.select(model, pos, choices));
    expectTruth('prefixJSON', memory.toJSON());
    expectTruth('prefixEmptyWordFallback',
        memory.select(_FakeModel(word: ''), pos, choices));
    memory.fromJSON(<dynamic>[
      <dynamic>['typescript/ab', <String, Object?>{
        'type': 1, 'insertText': 'from', 'touch': 3,
      }],
    ]);
    expectTruth('prefixFromJSON', <String, Object?>{
      'index': memory.select(model, pos, <CompletionItem>[item('from', 1, 'from')]),
      'json': memory.toJSON(),
    });
  });

  test('suggest memory service', () {
    final Map<String, Object?> stored = <String, Object?>{};
    final SuggestMemoryService service = SuggestMemoryService(
        _FakeStorage(stored), _FakeConfig('recentlyUsed'));
    service.memorize(model, pos, item('memo', 0, 'memo'));
    expectTruth('serviceSelect',
        service.select(model, pos, <CompletionItem>[item('memo', 0, 'memo')]));
    expectTruth('serviceStoredKeys', stored.keys.toList());
    service.dispose();

    final Map<String, Object?> stored2 = <String, Object?>{
      'suggest/memories/recentlyUsed/1': jsonEncode(<dynamic>[
        <dynamic>['typescript/restored', <String, Object?>{
          'type': 0, 'insertText': 'restored', 'touch': 0,
        }],
      ]),
    };
    final SuggestMemoryService service2 = SuggestMemoryService(
        _FakeStorage(stored2), _FakeConfig('recentlyUsed'));
    expectTruth('serviceRestored', service2.select(
        model, pos, <CompletionItem>[item('restored', 0, 'restored')]));
    service2.dispose();
  });
}

class _Completion {
  _Completion(this.label, this.kind, this.insertText, this.preselect);
  final String label;
  final int kind;
  final String insertText;
  final bool preselect;
  final Range range = Range(1, 3, 1, 6);
  String? get sortText => null;
  String? get filterText => null;
  Object? get extensionId => null;
  Object? get resolveCompletionItem => null;
}

class _Provider {
  Object? get resolveCompletionItem => null;
}

class _FakeModel {
  _FakeModel({this.line = 'const abc ', this.word = 'ab'});
  final String line;
  final String word;
  String getLanguageId() => 'typescript';
  String getLanguageIdAtPosition(int line, int column) => 'typescript';
  String getLineContent(int lineNumber) => line;
  Object getWordUntilPosition(dynamic pos) => _Word(word);
  String get uri => 'file:/a.ts';
}

class _Word {
  _Word(this.word);
  final String word;
}

class _FakeStorage {
  _FakeStorage(this.stored);
  final Map<String, Object?> stored;

  IDisposable onWillSaveState(Function cb) => _Disposable();
  Object? get(String key, int scope) => stored['$key/$scope'];
  void store(String key, Object? value, int scope, int target) =>
      stored['$key/$scope'] = value;
}

class _Disposable implements IDisposable {
  @override
  void dispose() {}
}

class _FakeConfig {
  _FakeConfig(this.mode);
  final String mode;

  Object getValue(String key, [Object? opts]) =>
      key == 'editor.suggestSelection' ? mode : false;
}
