// 1:1 replay of diffEditorBreadcrumbs/contribution.ts.
// Truth: tool/ts2dart/_batch506_truth.cjs -> batch506_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/event.dart' show Emitter;
import '../lib/src/monaco/editor/common/core/range.dart' show Range;
import '../lib/src/monaco/editor/common/core/ranges/line_range.dart'
    show LineRange;
import '../lib/src/monaco/editor/contrib/diff_editor_breadcrumbs/browser/contribution.dart'
    show DiffEditorBreadcrumbsSource;
import '../lib/src/monaco/editor/contrib/document_symbols/browser/outline_model.dart'
    show OutlineDocumentSymbol;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch506_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _LangFeatures {
  Object get documentSymbolProvider => _Symbols();
}

class _Symbols {
  Object get onDidChange => Emitter<void>().event;
}

class _OutlineService {
  Future<Object> getOrCreate(Object model, Object token) async => model;
}

class _Model {
  _Model(this.symbols);
  final List<OutlineDocumentSymbol> symbols;
  List<OutlineDocumentSymbol> asListOfDocumentSymbols() => symbols;
}

OutlineDocumentSymbol _sym(String name, int start, int end) =>
    OutlineDocumentSymbol(
      name: name,
      kind: 1,
      range: Range(start, 1, end, 1),
      selectionRange: Range(start, 1, start, 2),
    );

DiffEditorBreadcrumbsSource _source(_Model model) {
  final DiffEditorBreadcrumbsSource source = DiffEditorBreadcrumbsSource(
      Object(), _LangFeatures(), _OutlineService());
  source.currentModel.set(model, null);
  return source;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  final _Model model = _Model(<OutlineDocumentSymbol>[
    _sym('a', 1, 6),
    _sym('b', 3, 9),
    _sym('c', 5, 12),
    _sym('d', 8, 15),
  ]);

  test('DiffEditorBreadcrumbsSource matches real TS truth', () {
    final DiffEditorBreadcrumbsSource source = _source(model);
    expect(source.getBreadcrumbItems(LineRange(5, 10), null),
        expected['breadcrumbItems'],
        reason: 'breadcrumbItems');
    expect(source.getBreadcrumbItems(LineRange(1, 20), null),
        expected['breadcrumbItemsWide'],
        reason: 'breadcrumbItemsWide');
    expect(source.getAt(7, null), expected['at7'], reason: 'at7');
    expect(source.getAt(20, null), expected['at20'], reason: 'at20');
    source.currentModel.set(null, null);
    expect(source.getBreadcrumbItems(LineRange(1, 20), null), expected['empty'],
        reason: 'empty');
  });
}
