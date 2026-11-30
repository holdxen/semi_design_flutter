// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/services/testEditorWorkerService.ts
// (40 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../base/common/uri.dart' show URI;
import '../../../common/core/range.dart' show IRange;
import '../../../common/services/editor_worker.dart'
    show
      IDocumentDiff,
      IDocumentDiffProviderOptions,
      IEditorWorkerServiceType,
      IStringDiffOptions,
      IStringEditFromDiff,
      IUnicodeHighlightsResult;

/// 1:1: `TestEditorWorkerService`.
class TestEditorWorkerService implements IEditorWorkerServiceType {
  @override
  bool canComputeUnicodeHighlights(URI uri) => false;

  @override
  Future<IUnicodeHighlightsResult> computedUnicodeHighlights(
          URI uri, Object options, [IRange? range]) async =>
      IUnicodeHighlightsResult(
        ranges: const <IRange>[],
        hasMore: false,
        nonBasicAsciiCharacterCount: 0,
        invisibleCharacterCount: 0,
        ambiguousCharacterCount: 0,
      );

  @override
  Future<IDocumentDiff?> computeDiff(URI original, URI modified,
          IDocumentDiffProviderOptions options, String algorithm,
          [bool? verify]) async =>
      null;

  @override
  bool canComputeDirtyDiff(URI original, URI modified) => false;

  @override
  Future<List<Object>?> computeDirtyDiff(
          URI original, URI modified, bool ignoreTrimWhitespace) async =>
      null;

  @override
  Future<List<Object>?> computeMoreMinimalEdits(
          URI resource, Object? edits, [bool? pretty]) async =>
      null;

  @override
  Future<List<Object>?> computeHumanReadableDiff(
          URI resource, Object? edits) async =>
      null;

  @override
  bool canComputeWordRanges(URI resource) => false;

  @override
  Future<Map<String, List<IRange>>?> computeWordRanges(
          URI resource, IRange range) async =>
      null;

  @override
  bool canNavigateValueSet(URI resource) => false;

  @override
  Future<Object?> navigateValueSet(URI resource, IRange range, bool up) async =>
      null;

  @override
  Future<List<Object>> findSectionHeaders(URI uri, Object options) async =>
      <Object>[];

  @override
  Future<List<Object>?> computeDefaultDocumentColors(URI uri) async => null;

  @override
  Future<Object> computeStringEditFromDiff(String original, String modified,
          IStringDiffOptions options, String algorithm) =>
      throw UnimplementedError('Method not implemented.');

  @override
  Future<IStringEditFromDiff> computeStringEditFromDiffWithMetadata(
          String original,
          String modified,
          IStringDiffOptions options,
          String algorithm) =>
      throw UnimplementedError('Method not implemented.');
}
