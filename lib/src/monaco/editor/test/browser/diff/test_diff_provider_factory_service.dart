// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/browser/diff/testDiffProviderFactoryService.ts
// @bfbf12b (33 lines). Translated 1:1. Do not refactor.
//
// Adaptations:
//   - `ITextModel` is an erased interface locally; its two members are read
//     structurally via `as dynamic`.
//   - The source's inline `IDocumentDiff` object literal is a local carrier.
// ---------------------------------------------------------------------------

import '../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../base/common/event.dart' show Event;
import '../../../../base/common/lifecycle.dart' show toDisposable;
import '../../../browser/widget/diff_editor/diff_provider_factory_service.dart'
    show IDiffProviderFactoryServiceType;
import '../../../common/diff/document_diff_provider.dart'
    show
        IDocumentDiff,
        IDocumentDiffProvider,
        IDocumentDiffProviderOptions,
        DiffFallbackReason;
import '../../../common/diff/lines_diff_computers.dart' show linesDiffComputers;
import '../../../common/diff/lines_diff_computer.dart'
    show ILinesDiffComputerOptions, MovedText;
import '../../../common/diff/range_mapping.dart' show DetailedLineRangeMapping;
import '../../../common/diff/verify_lines_diff.dart' show LinesDiffValidity;

/// 1:1: `interface ITextModel` (erased carrier).
abstract class ITextModelForTestDiffProvider {
  List<String> getLinesContent();
  String getValue();
}

/// 1:1: inline `IDocumentDiff` object literal.
class _SyncDocumentDiff implements IDocumentDiff {
  _SyncDocumentDiff({
    required this.changes,
    required this.quitEarly,
    required this.identical,
    required this.moves,
  });

  @override
  final List<DetailedLineRangeMapping> changes;
  @override
  final bool quitEarly;
  @override
  final bool identical;
  @override
  final List<MovedText> moves;

  @override
  LinesDiffValidity? get validity => null;
  @override
  DiffFallbackReason? get fallback => null;
}

/// 1:1: `class SyncDocumentDiffProvider`
class SyncDocumentDiffProvider implements IDocumentDiffProvider {
  @override
  Future<IDocumentDiff> computeDiff(
    Object original,
    Object modified,
    IDocumentDiffProviderOptions options,
    CancellationToken cancellationToken,
  ) async {
    final result = linesDiffComputers.getDefault().computeDiff(
        (original as dynamic).getLinesContent() as List<String>,
        (modified as dynamic).getLinesContent() as List<String>,
        ILinesDiffComputerOptions(
          ignoreTrimWhitespace: options.ignoreTrimWhitespace,
          maxComputationTimeMs: options.maxComputationTimeMs,
          computeMoves: options.computeMoves,
          extendToSubwords: options.extendToSubwords,
        ));
    return _SyncDocumentDiff(
      changes: result.changes,
      quitEarly: result.hitTimeout,
      identical: (original as dynamic).getValue() == (modified as dynamic).getValue(),
      moves: result.moves,
    );
  }

  @override
  Event<void> get onDidChange => (listener, [thisArgs, disposables]) =>
      toDisposable(() {});
}

/// 1:1: `export class TestDiffProviderFactoryService`
class TestDiffProviderFactoryService implements IDiffProviderFactoryServiceType {
  @override
  Object createDiffProvider(Object options) => SyncDocumentDiffProvider();
}
