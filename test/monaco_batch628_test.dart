// 1:1 replay of inlineEdits/theme.ts.
// Truth: tool/ts2dart/_batch628_truth.cjs -> batch628_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/theme.dart'
    show inlineEditThemeRegistrations;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch628_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('theme registrations match real TS truth', () {
    final List<Object?> actual = inlineEditThemeRegistrations
        .map((r) => <Object?>[r.id, r.defaults, r.description, r.needTransparency])
        .toList();
    expect(actual, expected['registrations']);
  });
}
