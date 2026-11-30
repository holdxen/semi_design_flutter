// 1:1 replay of findState.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/contrib/find/browser/find_state.dart'
    as fs;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch712_truth.json').readAsStringSync())
        as Map<String, Object?>;

Map<String, List<Object?>> _cases() {
  final Map<String, List<Object?>> out = <String, List<Object?>>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> pair = raw as List<Object?>;
    out[pair[0] as String] =
        ((pair[1] as Map<String, Object?>)['asserts'] as List<Object?>)
            .cast<Object?>();
  }
  return out;
}

void main() {
  final Map<String, List<Object?>> expected = _cases();

  void expectAsserts(List<Object?> actual, String name) =>
      expect(actual, equals(expected[name]));

  test('defaults', () {
    final fs.FindReplaceState<Object> s = fs.FindReplaceState<Object>();
    expectAsserts(
      <Object?>[
        <Object?>['json', jsonEncode(<String, Object?>{
          'searchString': s.searchString,
          'replaceString': s.replaceString,
          'isRevealed': s.isRevealed,
          'isRegex': s.isRegex,
          'wholeWord': s.wholeWord,
          'matchCase': s.matchCase,
          'loop': s.canNavigateBack(),
          'matchesPosition': s.matchesPosition,
          'matchesCount': s.matchesCount,
        })],
      ],
      'defaults',
    );
  });

  test('changeMatchInfo', () {
    final fs.FindReplaceState<Object> s = fs.FindReplaceState<Object>();
    final List<Object?> events = <Object?>[];
    s.onFindReplaceStateChange((fs.FindReplaceStateChangedEvent e) =>
        events.add(e.trueKeys()));
    s.changeMatchInfo(12, 10, Range(1, 1, 1, 2));
    final List<Object?> actual = <Object?>[
      <Object?>['json', jsonEncode(events)],
      <Object?>['val', s.matchesPosition.toString()],
      <Object?>['val', s.matchesCount.toString()],
    ];
    events.clear();
    s.changeMatchInfo(3, 0);
    actual.add(<Object?>['json', jsonEncode(events)]);
    actual.add(<Object?>['val', s.matchesPosition.toString()]);
    expectAsserts(actual, 'changeMatchInfo');
  });

  test('change basic', () {
    final fs.FindReplaceState<Object> s = fs.FindReplaceState<Object>();
    final List<Object?> events = <Object?>[];
    s.onFindReplaceStateChange((fs.FindReplaceStateChangedEvent e) =>
        events.add(e.trueKeys()));
    s.change(fs.NewFindReplaceState<Object>(
      searchString: 'abc',
      replaceString: 'x',
      matchCase: true,
    ), true, false);
    final List<Object?> actual = <Object?>[
      <Object?>['json', jsonEncode(events)],
      <Object?>['json', jsonEncode(<String, Object?>{
        'searchString': s.searchString,
        'replaceString': s.replaceString,
        'matchCase': s.matchCase,
        'actualMatchCase': s.actualMatchCase,
      })],
    ];
    events.clear();
    s.change(fs.NewFindReplaceState<Object>(searchString: 'abc'), false);
    actual.add(<Object?>['json', jsonEncode(events)]);
    expectAsserts(actual, 'change basic');
  });

  test('overrides', () {
    final fs.FindReplaceState<Object> s = fs.FindReplaceState<Object>();
    final List<Object?> actual = <Object?>[
      <Object?>['json', jsonEncode(<Object?>[s.isRegex, s.actualIsRegex])],
    ];
    s.change(fs.NewFindReplaceState<Object>(
        isRegex: true,
        isRegexOverride: fs.FindOptionOverride.True), false);
    actual.add(<Object?>['json', jsonEncode(<Object?>[s.isRegex, s.actualIsRegex])]);
    s.change(fs.NewFindReplaceState<Object>(
        isRegex: false,
        isRegexOverride: fs.FindOptionOverride.False), false);
    actual.add(<Object?>['json', jsonEncode(<Object?>[s.isRegex, s.actualIsRegex])]);
    s.change(fs.NewFindReplaceState<Object>(isRegex: true), false);
    actual.add(<Object?>['json', jsonEncode(<Object?>[s.isRegex, s.actualIsRegex])]);
    expectAsserts(actual, 'overrides');
  });

  test('searchScope and filters', () {
    final fs.FindReplaceState<Object> s = fs.FindReplaceState<Object>();
    final List<Object?> events = <Object?>[];
    s.onFindReplaceStateChange((fs.FindReplaceStateChangedEvent e) =>
        events.add(e.trueKeys()));
    s.change(
        fs.NewFindReplaceState<Object>(
            searchScope: <Range>[Range(1, 1, 1, 2)]),
        false);
    s.change(
        fs.NewFindReplaceState<Object>(
            searchScope: <Range>[Range(1, 1, 1, 2)]),
        false);
    s.change(
        fs.NewFindReplaceState<Object>(
            searchScope: <Range>[Range(2, 1, 2, 2)]),
        false);
    final List<Object?> actual = <Object?>[
      <Object?>['json', jsonEncode(events)],
    ];
    int updated = 0;
    s.change(fs.NewFindReplaceState<Object>(filters: <String, Object?>{
      'update': (Object? v) => updated++,
    }), false);
    actual.add(<Object?>['val', updated.toString()]);
    expectAsserts(actual, 'searchScope and filters');
  });

  test('navigation', () {
    final fs.FindReplaceState<Object> s = fs.FindReplaceState<Object>();
    final List<Object?> actual = <Object?>[
      <Object?>['val', '${s.canNavigateBack()},${s.canNavigateForward()}'],
    ];
    s.changeMatchInfo(2, 5);
    actual.add(<Object?>['val', '${s.canNavigateBack()},${s.canNavigateForward()}']);
    s.change(fs.NewFindReplaceState<Object>(loop: false), false);
    s.changeMatchInfo(5, 5);
    actual.add(<Object?>['val', '${s.canNavigateBack()},${s.canNavigateForward()}']);
    s.changeMatchInfo(1, 10000);
    actual.add(<Object?>['val', '${s.canNavigateBack()},${s.canNavigateForward()}']);
    expectAsserts(actual, 'navigation');
  });
}
