// 1:1 replay of platform/contextview/browser/contextView.ts (service identifiers).
// Truth: tool/ts2dart/_batch593_truth.cjs -> batch593_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/platform/contextview/browser/context_view.dart'
    show IContextMenuService, IContextViewService;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch593_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final List<dynamic> expected = (truth['cases'] as List<dynamic>)[0][1] as List<dynamic>;
  test('service decorators match real TS truth', () {
    expect(IContextViewService.toString().contains(expected[0] as String), isTrue);
    expect(IContextMenuService.toString().contains(expected[1] as String), isTrue);
  });
}
