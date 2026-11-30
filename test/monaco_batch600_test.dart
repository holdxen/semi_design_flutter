// 1:1 replay of editor/contrib/sticky_scroll/browser/stickyScrollContribution.ts.
// Truth: tool/ts2dart/_batch600_truth.cjs -> batch600_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/contrib/sticky_scroll/browser/sticky_scroll_contribution.dart'
    show StickyScrollContributionEnvironment, registerStickyScrollContribution;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch600_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('registrations match real TS truth', () {
    final List<Object?> events = <Object?>[];
    registerStickyScrollContribution(StickyScrollContributionEnvironment(
      registerContribution: (String id, String ctor, int type) =>
          events.add(<Object?>['contribution', id, ctor, type]),
      registerAction2: (String name) => events.add(<Object?>['action', name]),
    ));
    expect(events, expected['registrations']);
  });
}
