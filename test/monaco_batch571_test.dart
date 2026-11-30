// 1:1 replay of editor/contrib/drop_or_paste_into/browser/edit.ts.
// Truth: tool/ts2dart/_batch571_truth.cjs -> batch571_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/hierarchical_kind.dart'
    show HierarchicalKind;
import '../lib/src/monaco/base/common/uri.dart' show URI;
import '../lib/src/monaco/editor/browser/services/bulk_edit_service.dart'
    show ResourceTextEdit;
import '../lib/src/monaco/editor/common/core/range.dart' show Range;
import '../lib/src/monaco/editor/contrib/drop_or_paste_into/browser/edit.dart'
    show DropYieldTo, createCombinedWorkspaceEdit, sortEditsByYieldTo;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch571_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Additional {
  _Additional(this.edits);
  final List<Object> edits;
}

class _Edit {
  _Edit(this.insertText, [this.additionalEdit]);
  final Object insertText;
  final Object? additionalEdit;
}

class _Snippet {
  _Snippet(this.snippet);
  final String snippet;
}

class _SortEdit {
  _SortEdit(this.name, this.kind, this.handledMimeType, this.yieldTo);
  final String name;
  final HierarchicalKind kind;
  final String? handledMimeType;
  final List<DropYieldTo>? yieldTo;
  @override
  String toString() => name;
}

Object? _normEdit(Object edit) {
  if (edit is ResourceTextEdit) {
    final Map<String, Object?> textEdit = edit.textEdit as Map<String, Object?>;
    return <Object?>[
      'rte',
      (textEdit['range'] as Range).startLineNumber,
      textEdit['text'],
      textEdit['insertAsSnippet'],
    ];
  }
  if (edit is Map) return <Object?>['raw', edit['tag']];
  final dynamic e = edit;
  return <Object?>['raw', e.tag];
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  final URI uri = URI.parse('file:///a');
  final List<Range> ranges = <Range>[Range(1, 1, 1, 1), Range(2, 1, 2, 1)];
  final _Additional extra = _Additional(<Object>[<String, Object>{'tag': 'extra'}]);

  final Map<String, Object> editCases = <String, Object>{
    'emptyString': _Edit('', extra),
    'emptySnippet': _Edit(_Snippet(''), extra),
    'string': _Edit('a\$b', extra),
    'snippet': _Edit(_Snippet('x\$y')),
  };
  for (final MapEntry<String, Object> entry in editCases.entries) {
    test('createCombinedWorkspaceEdit ${entry.key} matches real TS truth', () {
      final Object result =
          createCombinedWorkspaceEdit(uri, ranges, entry.value);
      expect(((result as dynamic).edits as List<Object>).map(_normEdit).toList(),
          expected[entry.key]);
    });
  }

  final _SortEdit a = _SortEdit('A', HierarchicalKind('a'), 'text/a', null);
  final _SortEdit b = _SortEdit('B', HierarchicalKind('b'), 'text/b',
      <DropYieldTo>[DropYieldTo(kind: HierarchicalKind('a'))]);
  final _SortEdit c = _SortEdit('C', HierarchicalKind('c'), 'text/c',
      <DropYieldTo>[DropYieldTo(mimeType: 'text/b')]);
  final _SortEdit d = _SortEdit('D', HierarchicalKind('d'), null,
      <DropYieldTo>[DropYieldTo(kind: HierarchicalKind('c'))]);

  test('sortKind matches real TS truth', () {
    expect(sortEditsByYieldTo<_SortEdit>(<_SortEdit>[b, c, a])
        .map((e) => e.name)
        .toList(), expected['sortKind']);
  });
  test('sortNone matches real TS truth', () {
    expect(sortEditsByYieldTo<_SortEdit>(<_SortEdit>[c, b, a])
        .map((e) => e.name)
        .toList(), expected['sortNone']);
  });
  test('sortCycle matches real TS truth', () {
    expect(sortEditsByYieldTo<_SortEdit>(<_SortEdit>[c, d])
        .map((e) => e.name)
        .toList(), expected['sortCycle']);
  });
}
