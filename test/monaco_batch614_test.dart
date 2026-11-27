// 1:1 replay of editor/browser/gpu/raster/raster.ts (type-only module).
// Truth: tool/ts2dart/_batch614_truth.cjs -> batch614_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/browser/gpu/raster/raster.dart'
    show BoundingBox, IGlyphRasterizer, IRasterizedGlyph;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch614_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final bool empty = (truth['cases'] as List<dynamic>)[0][1] as bool;
  test('type-only module carries no runtime exports', () {
    expect(empty, isTrue);
    final b = BoundingBox(left: 0, top: 1, right: 2, bottom: 3);
    expect(<num>[b.left, b.top, b.right, b.bottom], <num>[0, 1, 2, 3]);
    expect(IGlyphRasterizer, isNotNull);
    expect(IRasterizedGlyph, isNotNull);
  });
}
