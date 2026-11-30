// batch922 — replay of tool/ts2dart/_batch922_truth.json, recorded from the
// real `middleScrollController.ts` `toScrollPosition` plus the `Point`
// arithmetic the scroll session applies.
//
// The Dart side drives the **real port** (`toScrollPosition`) and the ported
// `Point`, comparing every field.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/2d/point.dart'
    show Point;
import 'package:semi_design_flutter/src/monaco/editor/contrib/middle_scroll/browser/middle_scroll_controller.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch922_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch922 middleScrollController (truth replay)', () {
    test('toScrollPosition matches truth', () {
      for (final Object? raw in truth['scroll']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final Map<String, Object?> input = c['input']! as Map<String, Object?>;
        final INewScrollPosition actual = toScrollPosition(
            Point(input['x']! as num, input['y']! as num));
        expect(actual.scrollLeft, c['scrollLeft'],
            reason: 'scrollLeft for $input');
        expect(actual.scrollTop, c['scrollTop'],
            reason: 'scrollTop for $input');
      }
    });

    test('Point arithmetic matches truth', () {
      final Map<String, Point> builders = <String, Point>{
        'subtract': Point(110, 220).subtract(Point(100, 200)),
        'withThreshold-below': Point(3, 4).withThreshold(5),
        'withThreshold-x-exceeds': Point(9, 2).withThreshold(5),
        'withThreshold-y-exceeds': Point(1, -8).withThreshold(5),
        'scale-int': Point(10, 20).scale(2),
        'scale-fraction': Point(9, 18).scale(0.5),
        'scale-zero': Point(7, 7).scale(0),
      };
      for (final Object? raw in truth['points']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final Point actual = builders[name]!;
        expect(actual.x, c['x'], reason: '$name.x');
        expect(actual.y, c['y'], reason: '$name.y');
      }
    });

    test('scroll factor math matches truth', () {
      // 1:1: `const factor = frameDurationMs / 32; scrollDelta = mouseDelta.scale(factor)`
      for (final Object? raw in truth['factors']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final num frameDurationMs = c['frameDurationMs']! as num;
        final num factor = frameDurationMs / 32;
        expect(factor, c['factor'], reason: 'factor($frameDurationMs)');
        final Point delta = Point(64, -32).scale(factor);
        expect(delta.x, c['x'], reason: 'delta.x($frameDurationMs)');
        expect(delta.y, c['y'], reason: 'delta.y($frameDurationMs)');
        expect(delta.isZero(), c['isZero'], reason: 'isZero($frameDurationMs)');
      }
    });

    test('contribution id matches the source', () {
      expect(MiddleScrollController.ID, 'editor.contrib.middleScroll');
    });
  });
}
