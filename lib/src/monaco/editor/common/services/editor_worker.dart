// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/services/editorWorker.ts
// (113 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../base/common/uri.dart' show URI;
import '../../../platform/instantiation/common/instantiation.dart'
    show createDecorator;
import '../core/range.dart' show IRange;

/// 1:1: `IEditorWorkerService` decorator.
final Object IEditorWorkerService =
    createDecorator<IEditorWorkerServiceType>('editorWorkerService');

/// 1:1: `DiffAlgorithmName`.
typedef DiffAlgorithmName = String;

/// 1:1: `IDocumentDiff` subset.
abstract class IDocumentDiff {}

/// 1:1: `IDocumentDiffProviderOptions` subset.
abstract class IDocumentDiffProviderOptions {}

/// 1:1: `IUnicodeHighlightsResult`.
class IUnicodeHighlightsResult {
  IUnicodeHighlightsResult({
    required this.ranges,
    required this.hasMore,
    required this.nonBasicAsciiCharacterCount,
    required this.invisibleCharacterCount,
    required this.ambiguousCharacterCount,
  });
  final List<IRange> ranges;
  final bool hasMore;
  final int nonBasicAsciiCharacterCount;
  final int invisibleCharacterCount;
  final int ambiguousCharacterCount;
}

/// 1:1: `IStringEditFromDiff`.
abstract class IStringEditFromDiff {
  Object get edit;
  bool get isCoarse;
}

/// 1:1: `IStringDiffOptions`.
abstract class IStringDiffOptions {
  int get maxComputationTimeMs;
  bool? get computeRawChanges;
}

/// 1:1: `IEditorWorkerService` erased interface.
abstract class IEditorWorkerServiceType {
  bool canComputeUnicodeHighlights(URI uri);
  Future<IUnicodeHighlightsResult> computedUnicodeHighlights(
      URI uri, Object options, [IRange? range]);
  Future<IDocumentDiff?> computeDiff(URI original, URI modified,
      IDocumentDiffProviderOptions options, DiffAlgorithmName algorithm,
      [bool? verify]);
  bool canComputeDirtyDiff(URI original, URI modified);
  Future<List<Object>?> computeDirtyDiff(
      URI original, URI modified, bool ignoreTrimWhitespace);
  Future<List<Object>?> computeMoreMinimalEdits(URI resource, Object? edits,
      [bool? pretty]);
  Future<List<Object>?> computeHumanReadableDiff(URI resource, Object? edits);
  Future<Object> computeStringEditFromDiff(String original, String modified,
      IStringDiffOptions options, DiffAlgorithmName algorithm);
  Future<IStringEditFromDiff> computeStringEditFromDiffWithMetadata(
      String original,
      String modified,
      IStringDiffOptions options,
      DiffAlgorithmName algorithm);
  bool canComputeWordRanges(URI resource);
  Future<Map<String, List<IRange>>?> computeWordRanges(URI resource, IRange range);
  bool canNavigateValueSet(URI resource);
  Future<Object?> navigateValueSet(URI resource, IRange range, bool up);
  Future<List<Object>> findSectionHeaders(URI uri, Object options);
  Future<List<Object>?> computeDefaultDocumentColors(URI uri);
}

/// 1:1: `ILineChange`.
typedef ILineChange = (
  int,
  int,
  int,
  int,
  List<ICharChange>?,
);

/// 1:1: `ICharChange`.
typedef ICharChange = (
  int,
  int,
  int,
  int,
  int,
  int,
  int,
  int,
);

/// 1:1: `ITextMove`.
typedef ITextMove = (
  int,
  int,
  int,
  int,
  List<ILineChange>,
);
