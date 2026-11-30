// 1:1 replay of editor/test/common/services/testEditorWorkerService.ts.
// Truth: tool/ts2dart/_batch621_truth.cjs -> batch621_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/uri.dart' show URI;
import '../lib/src/monaco/editor/common/core/range.dart' show IRange;
import '../lib/src/monaco/editor/common/services/editor_worker.dart'
    show IDocumentDiffProviderOptions, IStringDiffOptions;
import '../lib/src/monaco/editor/test/common/services/test_editor_worker_service.dart'
    show TestEditorWorkerService;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch621_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _DiffOptions implements IDocumentDiffProviderOptions {}

class _StringOptions implements IStringDiffOptions {
  @override
  int get maxComputationTimeMs => 0;
  @override
  bool? get computeRawChanges => null;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('TestEditorWorkerService matches real TS truth', () async {
    final TestEditorWorkerService s = TestEditorWorkerService();
    final URI u = URI.parse('u');
    expect(<Object?>[
      s.canComputeUnicodeHighlights(u),
      s.canComputeDirtyDiff(u, u),
      s.canComputeWordRanges(u),
      s.canNavigateValueSet(u),
    ], expected['simple']);
    final dynamic h = await s.computedUnicodeHighlights(u, const <String, Object?>{});
    expect(<Object?>[
      h.ranges,
      h.hasMore,
      h.ambiguousCharacterCount,
      h.invisibleCharacterCount,
      h.nonBasicAsciiCharacterCount,
    ], (expected['highlights'] as Map<dynamic, dynamic>).values.toList());
    expect(<Object?>[
      await s.computeDiff(u, u, _DiffOptions(), 'legacy'),
      await s.computeDirtyDiff(u, u, true),
      await s.computeMoreMinimalEdits(u, const <Object>[]),
      await s.computeHumanReadableDiff(u, const <Object>[]),
      await s.computeWordRanges(u, RangeStub()),
      await s.navigateValueSet(u, RangeStub(), true),
      await s.findSectionHeaders(u, const <String, Object?>{}),
      await s.computeDefaultDocumentColors(u),
    ], expected['nulls']);
    bool threw = false;
    try {
      s.computeStringEditFromDiff('a', 'b', _StringOptions(), 'legacy');
    } catch (_) {
      threw = true;
    }
    expect(threw, expected['unimplemented']);
  });
}

class RangeStub implements IRange {
  @override
  int get startLineNumber => 1;
  @override
  int get startColumn => 1;
  @override
  int get endLineNumber => 1;
  @override
  int get endColumn => 1;
}
