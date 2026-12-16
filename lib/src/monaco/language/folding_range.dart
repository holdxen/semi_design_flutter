// Folding-range providers and the service that aggregates them.
//
// Mirrors upstream `collectSyntaxRanges` (syntaxRangeProvider.ts): every
// matching provider is queried; ranges are kept only when they describe a
// foldable span inside the document (`start > 0`, `end > start`,
// `end <= lineCount`); failures are ignored and each provider contributes at
// most one range per start line (the highest-priority provider wins), which is
// how the upstream ranges collector resolves equal start lines.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import 'language_features.dart';

/// Mirrors upstream `FoldingRangeKind`; the static values are `comment`,
/// `imports` and `region`.
enum FoldingRangeKind { comment, imports, region }

/// Mirrors upstream `FoldingRange`. Line numbers are 1-based and inclusive.
class MonacoFoldingRange {
  const MonacoFoldingRange({
    required this.startLine,
    required this.endLine,
    this.kind,
  });

  /// One-based start line of the folded area.
  final int startLine;

  /// One-based end line of the folded area.
  final int endLine;

  final FoldingRangeKind? kind;
}

abstract interface class FoldingRangeProvider {
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  );
}

class FoldingRangeService {
  FoldingRangeService([LanguageFeatureRegistry<FoldingRangeProvider>? registry])
    : registry = registry ?? LanguageFeatureRegistry<FoldingRangeProvider>();

  final LanguageFeatureRegistry<FoldingRangeProvider> registry;

  Future<List<MonacoFoldingRange>> provideFoldingRanges({
    required MonacoEditorController controller,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final int lineCount = controller.model.getLineCount();
    final List<FoldingRangeProvider> providers = registry.providersFor(
      controller.languageId,
    );
    final List<({MonacoFoldingRange range, int rank})> candidates =
        <({MonacoFoldingRange range, int rank})>[];
    for (int rank = 0; rank < providers.length; rank++) {
      if (effectiveToken.isCancelled) break;
      final FoldingRangeProvider provider = providers[rank];
      try {
        final List<MonacoFoldingRange>? ranges = await provider
            .provideFoldingRanges(controller.model, effectiveToken);
        if (ranges == null || effectiveToken.isCancelled) continue;
        for (final MonacoFoldingRange range in ranges) {
          // Upstream filters impossible ranges before they reach the folding
          // model: `r.start > 0 && r.end > r.start && r.end <= nLines`.
          if (range.startLine > 0 &&
              range.endLine > range.startLine &&
              range.endLine <= lineCount) {
            candidates.add((range: range, rank: rank));
          }
        }
      } catch (_) {
        continue;
      }
    }
    // Upstream sorts by start line and then by provider rank.
    candidates.sort((
      ({MonacoFoldingRange range, int rank}) a,
      ({MonacoFoldingRange range, int rank}) b,
    ) {
      final int byStart = a.range.startLine.compareTo(b.range.startLine);
      if (byStart != 0) return byStart;
      return a.rank.compareTo(b.rank);
    });
    final List<MonacoFoldingRange> result = <MonacoFoldingRange>[];
    for (final ({MonacoFoldingRange range, int rank}) candidate in candidates) {
      // Equal start lines: the ranges collector keeps only the first entry
      // (the highest-priority provider).
      if (result.isNotEmpty &&
          result.last.startLine == candidate.range.startLine) {
        continue;
      }
      result.add(candidate.range);
    }
    return result;
  }
}
