// 1:1 replay of floatingMenu.contribution.ts + middleScroll.contribution.ts.
// Truth: tool/ts2dart/_batch598_truth.cjs -> batch598_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/contrib/floating_menu/browser/floating_menu.contribution.dart'
    show FloatingMenuContributionEnvironment, registerFloatingMenuContribution;
import '../lib/src/monaco/editor/contrib/middle_scroll/browser/middle_scroll.contribution.dart'
    show MiddleScrollContributionEnvironment, registerMiddleScrollContribution;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch598_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('floating menu registration', () {
    final List<Object?> events = <Object?>[];
    registerFloatingMenuContribution(FloatingMenuContributionEnvironment(
      registerContribution: (String id, String ctor, int type) =>
          events.add(<Object?>[id, ctor, type]),
    ));
    expect(events, expected['floating']);
  });

  test('middle scroll registration', () {
    final List<Object?> events = <Object?>[];
    registerMiddleScrollContribution(MiddleScrollContributionEnvironment(
      registerContribution: (String id, String ctor, int type) =>
          events.add(<Object?>[id, ctor, type]),
    ));
    expect(events, expected['middleScroll']);
  });
}
