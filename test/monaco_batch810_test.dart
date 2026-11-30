// batch810 replay: linesTextBuffer.test.ts (_getInverseEditRanges suite)
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer.dart'
    show IValidatedEditOperation;
import 'package:semi_design_flutter/src/monaco/editor/test/common/model/lines_text_buffer/lines_text_buffer.test.dart'
    as sut;

void main() {
  final Map<String, Object?> truthData = jsonDecode(
      File('${Directory.current.path}/tool/ts2dart/batch810_truth.json')
          .readAsStringSync()) as Map<String, Object?>;
  // truth key: "PieceTreeTextBuffer._getInverseEdits :: <case name>"
  final Map<String, Object?> truthByName = <String, Object?>{};
  for (final Object? entry in (truthData['cases'] as List<Object?>)) {
    final List<Object?> pair = entry as List<Object?>;
    final String key = pair[0] as String;
    truthByName[key] = jsonDecode(pair[1] as String) as Object?;
  }

  for (final sut.InverseEditsCase c in sut.inverseEditsCases) {
    test('batch810: ${c.name}', () {
      final Object? truth = truthByName['PieceTreeTextBuffer._getInverseEdits :: ${c.name}'];
      expect(truth, isNotNull, reason: 'no truth for ${c.name}');
      final Map<String, Object?> truthMap = truth as Map<String, Object?>;
      expect(truthMap['skipped'], isNot(true));

      // Compute real inverse edit ranges with the ported PieceTreeTextBuffer.
      final List<IValidatedEditOperation> ops = <IValidatedEditOperation>[];
      for (final List<Object?> o in c.ops) {
        final List<String>? lines = o[4] == null
            ? null
            : (o[4] as List).map((Object? x) => x as String).toList();
        ops.add(sut.editOp(o[0] as int, o[1] as int, o[2] as int, o[3] as int, lines));
      }
      final List<List<int>> actual = sut.computeInverseFingerprint(ops);

      // truth asserts: [['deepStrictEqual', actual, expected, match], ...]
      final List<Object?> asserts = (truthMap['asserts'] as List<Object?>);
      expect(asserts, isNotEmpty);
      final List<Object?> a = asserts.first as List<Object?>;
      final Object? expected = a[2]; // official EXPECTED ranges
      // actual computed by real ported algorithm must equal official EXPECTED.
      expect(actual, equals(expected));
      // and the truth's own actual must also equal EXPECTED.
      expect(a[3], isTrue);
    });
  }
}
