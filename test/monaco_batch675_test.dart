// 1:1 replay of contrib/suggest/browser/suggest.ts: CompletionItem
// normalization, provider group iteration, filters/reuse, snippet sorting,
// clipboard detection, cancellation and error recovery.
// Truth: _batch675_truth.cjs -> batch675_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/cancellation.dart'
    show CancellationToken;
import 'package:semi_design_flutter/src/monaco/base/common/errors.dart'
    show CancellationError, setUnexpectedErrorHandler;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/languages.dart'
    show
        CompletionItemInsertTextRule,
        CompletionItemKind,
        CompletionItemTag;
import 'package:semi_design_flutter/src/monaco/editor/contrib/suggest/browser/suggest.dart'
    show
        CompletionItem,
        CompletionItemModel,
        CompletionOptions,
        SnippetSortOrder,
        provideSuggestionItems,
        setSnippetSuggestSupport;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch675_truth.json').readAsStringSync())
        as Map<String, Object?>;

final Map<String, Object?> _t = <String, Object?>{};

void main() {
  setUnexpectedErrorHandler((Object? error) {});
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    _t[entry[0] as String] = entry[1];
  }

  final Position pos = Position(1, 5);
  const String sourceName = 'normalize:';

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

  Object? itemJson(CompletionItem item) => <String, Object?>{
        'textLabel': item.textLabel,
        'labelLow': item.labelLow,
        if (item.sortTextLow != null) 'sortTextLow': item.sortTextLow,
        'isInvalid': item.isInvalid,
        'editStart': <Object?>[item.editStart.lineNumber, item.editStart.column],
        'editInsertEnd': <Object?>[
          item.editInsertEnd.lineNumber,
          item.editInsertEnd.column,
        ],
        'editReplaceEnd': <Object?>[
          item.editReplaceEnd.lineNumber,
          item.editReplaceEnd.column,
        ],
        'kind': item.completion.kind,
        'resolved': item.isResolved,
      };

  test('CompletionItem normalization', () {
    final dynamic provider = _Provider('p');
    final dynamic container = <String, Object?>{'suggestions': <dynamic>[]};
    final Map<String, Object?> cases = <String, Object?>{
      'stringLabel': _Suggestion('Foo', 0),
      'objectLabel': _Suggestion(_Label('Bar'), 1)..sortText = 'ZZ',
      'insertReplace': _Suggestion2(
          'Baz', 2, _InsertReplaceRange(Range(1, 3, 1, 5), Range(1, 3, 1, 6))),
      'invalidMultiLine': _Suggestion('Bad', 0)..range = Range(1, 3, 2, 1),
      'invalidOtherLine': _Suggestion('Bad2', 0)..range = Range(2, 3, 2, 6),
      'invalidInsertReplace': _Suggestion2('Bad3', 0,
          _InsertReplaceRange(Range(1, 3, 1, 5), Range(1, 4, 1, 6))),
      'resolver': _Suggestion('Res', 0),
    };
    for (final MapEntry<String, Object?> entry in cases.entries) {
      final dynamic completion = entry.value;
      final dynamic providerArg = entry.key == 'resolver'
          ? _ResolvingProvider('resolver')
          : provider;
      expectTruth('$sourceName${entry.key}',
          itemJson(CompletionItem(pos, completion, container, providerArg)));
    }
  });

  final _FakeModel model = _FakeModel();

  test('provider groups and same-group aggregation', () async {
    final _Provider p1 = _Provider('p1', <dynamic>[
      _suggestion('beta', 0), _suggestion('alpha', 0),
    ]);
    final _Provider p2 = _Provider('p2', <dynamic>[_suggestion('gamma', 0)]);
    final CompletionItemModel result = await provideSuggestionItems(
        _Registry(<List<dynamic>>[<dynamic>[p1], <dynamic>[p2]]), model, pos);
    expectTruth('groupsStopAtFirst', <String, Object?>{
      'labels': result.items.map((CompletionItem i) => i.textLabel).toList(),
      'needsClipboard': result.needsClipboard,
      'durations': (result.durations['entries'] as List<Object?>)
          .map((Object? e) => <String, Object?>{
                'providerName': (e as Map<String, Object?>)['providerName'],
                'elapsedProvider': e['elapsedProvider'],
              })
          .toList(),
    });
    final _Provider a = _Provider('p1', <dynamic>[_suggestion('a', 0)]);
    final _Provider b = _Provider('p2', <dynamic>[_suggestion('b', 0)]);
    final CompletionItemModel same = await provideSuggestionItems(
        _Registry(<List<dynamic>>[<dynamic>[a, b]]), model, pos);
    expectTruth('sameGroupAll',
        same.items.map((CompletionItem i) => i.textLabel).toList());
  });

  test('snippet sort order', () async {
    final _Provider p = _Provider('p1', <dynamic>[
      _suggestion('snippet', CompletionItemKind.Snippet),
      _suggestion('plain', 0),
    ]);
    for (final MapEntry<String, int> order in <MapEntry<String, int>>[
      const MapEntry<String, int>('top', SnippetSortOrder.Top),
      const MapEntry<String, int>('inline', SnippetSortOrder.Inline),
      const MapEntry<String, int>('bottom', SnippetSortOrder.Bottom),
    ]) {
      final CompletionItemModel result = await provideSuggestionItems(
          _Registry(<List<dynamic>>[<dynamic>[p]]), model, pos,
          CompletionOptions(SnippetSortOrder.Bottom));
      expectTruth('sort:${order.key}',
          result.items.map((CompletionItem i) => i.textLabel).toList());
    }
  });

  test('reuse, provider filter, kind filter and deprecation', () async {
    final _Provider p1 = _Provider('p1', <dynamic>[_suggestion('a', 0)]);
    final dynamic reused = CompletionItem(
        pos,
        _suggestion('reused', 0),
        <String, Object?>{'suggestions': <dynamic>[]},
        _Provider('reuse'));
    final CompletionItemModel reuse = await provideSuggestionItems(
        _Registry(<List<dynamic>>[<dynamic>[p1]]), model, pos,
        CompletionOptions(SnippetSortOrder.Bottom, <int>{}, <dynamic>{},
            <dynamic, List<CompletionItem>>{p1: <CompletionItem>[reused]}));
    expectTruth('reuse',
        reuse.items.map((CompletionItem i) => i.textLabel).toList());

    final _Provider p2 = _Provider('p2', <dynamic>[_suggestion('b', 0)]);
    final CompletionItemModel filtered = await provideSuggestionItems(
        _Registry(<List<dynamic>>[<dynamic>[p1], <dynamic>[p2]]),
        model,
        pos,
        CompletionOptions(SnippetSortOrder.Bottom, <int>{}, <dynamic>{p2}));
    expectTruth('providerFilter',
        filtered.items.map((CompletionItem i) => i.textLabel).toList());

    final _Provider dep = _Provider('p', <dynamic>[
      _suggestion('deprecated', 0, tags: <int>[CompletionItemTag.Deprecated]),
      _suggestion('normal', 0),
    ]);
    final CompletionItemModel hidden = await provideSuggestionItems(
        _Registry(<List<dynamic>>[<dynamic>[dep]]), model, pos,
        CompletionOptions(SnippetSortOrder.Bottom, <int>{}, <dynamic>{},
            <dynamic, List<CompletionItem>>{}, false));
    expectTruth('hideDeprecated',
        hidden.items.map((CompletionItem i) => i.textLabel).toList());

    final CompletionItemModel kindFiltered = await provideSuggestionItems(
        _Registry(<List<dynamic>>[<dynamic>[p1]]), model, pos,
        CompletionOptions(SnippetSortOrder.Bottom, <int>{0}));
    expectTruth('kindFilter',
        kindFiltered.items.map((CompletionItem i) => i.textLabel).toList());
  });

  test('clipboard, cancellation, provider error and snippet support', () async {
    final _Provider clipped = _Provider('p1', <dynamic>[
      _suggestion('snip', 0,
          insertText: r'${CLIPBOARD}',
          insertTextRules: CompletionItemInsertTextRule.InsertAsSnippet),
    ]);
    final CompletionItemModel clipboard = await provideSuggestionItems(
        _Registry(<List<dynamic>>[<dynamic>[clipped]]), model, pos);
    expectTruth('clipboard', clipboard.needsClipboard);

    final _Provider p = _Provider('p1', <dynamic>[_suggestion('a', 0)]);
    Object? cancelledError;
    try {
      await provideSuggestionItems(
          _Registry(<List<dynamic>>[<dynamic>[p]]), model, pos, null, null,
          _CancelledToken());
    } catch (e) {
      cancelledError = e is CancellationError ? 'CancellationError' : e.toString();
    }
    expectTruth('cancelled', cancelledError);

    final _Provider throwing = _Provider('p1')..throwOnProvide = true;
    final _Provider recovery = _Provider('p2', <dynamic>[_suggestion('b', 0)]);
    final CompletionItemModel recovered = await provideSuggestionItems(
        _Registry(<List<dynamic>>[<dynamic>[throwing], <dynamic>[recovery]]),
        model,
        pos);
    expectTruth('providerError',
        recovered.items.map((CompletionItem i) => i.textLabel).toList());

    setSnippetSuggestSupport(_Provider('snippets', <dynamic>[_suggestion('snippet', 0)]));
    final CompletionItemModel snippets = await provideSuggestionItems(
        _Registry(<List<dynamic>>[]), model, pos);
    expectTruth('snippetSupport',
        snippets.items.map((CompletionItem i) => i.textLabel).toList());
    setSnippetSuggestSupport(null);
  });
}

_Suggestion _suggestion(String label, int kind,
        {List<int>? tags, String? insertText, int? insertTextRules}) =>
    _Suggestion(label, kind,
        tags: tags, insertText: insertText, insertTextRules: insertTextRules);

class _Label {
  _Label(this.label);
  final String label;
}

class _Suggestion {
  _Suggestion(this.label, this.kind,
      {this.tags, this.insertText, this.insertTextRules})
      : range = Range(1, 3, 1, 6);
  Object label;
  int kind;
  Range range;
  List<int>? tags;
  String? insertText;
  int? insertTextRules;
  String? sortText;
  String? filterText;
  Object? extensionId;
  Object? duration;
  void addAll(Map<String, Object?> other) {}
}

class _Suggestion2 {
  _Suggestion2(this.label, this.kind, this.range);
  Object label;
  int kind;
  Object range;
  String? get sortText => null;
  String? get filterText => null;
  Object? get extensionId => null;
}

class _InsertReplaceRange {
  _InsertReplaceRange(this.insert, this.replace);
  final Range insert;
  final Range replace;
}

class _Word {
  int get startColumn => 3;
  int get endColumn => 6;
}

class _FakeModel {
  _Word getWordAtPosition(Position pos) => _Word();
}

class _CompletionList {
  _CompletionList(this.suggestions);
  final List<dynamic> suggestions;
  bool get incomplete => false;
  Object? get duration => null;
}

class _Registry {
  _Registry(this.groups);
  final List<List<dynamic>> groups;
  List<List<dynamic>> orderedGroups(dynamic model) => groups;
}

class _CancelledToken implements CancellationToken {
  @override
  bool get isCancellationRequested => true;

  @override
  IDisposable onCancellationRequested(dynamic listener,
          [dynamic thisArgs, List<IDisposable>? disposables]) =>
      throw UnimplementedError();
}

class _Provider {
  _Provider(this.debugDisplayName, [this.suggestions = const <dynamic>[]]);
  final String debugDisplayName;
  final List<dynamic> suggestions;
  bool throwOnProvide = false;

  Future<_CompletionList> provideCompletionItems(dynamic model,
      dynamic position, dynamic context, dynamic token) async {
    if (throwOnProvide) {
      throw StateError('provider boom');
    }
    return _CompletionList(suggestions);
  }

}

class _ResolvingProvider extends _Provider {
  _ResolvingProvider(super.name);

  Future<Map<String, Object?>> resolveCompletionItem(
          dynamic completion, dynamic token) async =>
      <String, Object?>{'detail': 'x'};
}
