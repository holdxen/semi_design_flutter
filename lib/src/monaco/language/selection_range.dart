// Selection-range (smart select) providers and their feature service.
//
// Mirrors upstream `provideSelectionRanges` (smartSelect.ts) for the
// provider-driven part: every matching provider is asked for all positions at
// once; a provider result is used only when it has one entry per position;
// ranges that do not contain the position are dropped; all remaining ranges
// are sorted from innermost to outermost and reduced to a containment chain.
//
// Upstream's built-in word and bracket range providers (and the
// leading/trailing whitespace expansion) are smart-select feature behaviour
// rather than language-provider behaviour, so they are intentionally left to
// the UI layer.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'language_features.dart';

/// Mirrors upstream `SelectionRange`.
class SelectionRange {
  const SelectionRange({required this.range});

  final Range range;
}

abstract interface class SelectionRangeProvider {
  /// Returns one list of ranges per position in [positions] (same order and
  /// length), from the innermost range to the outermost.
  Future<List<List<SelectionRange>>?> provideSelectionRanges(
    Document model,
    List<Position> positions,
    CancellationToken token,
  );
}

class SelectionRangeService {
  SelectionRangeService([
    LanguageFeatureRegistry<SelectionRangeProvider>? registry,
  ]) : registry = registry ?? LanguageFeatureRegistry<SelectionRangeProvider>();

  final LanguageFeatureRegistry<SelectionRangeProvider> registry;

  /// Returns one chain per entry in [positions], ordered innermost first.
  ///
  /// The outer list always has the same length as [positions]; a position
  /// without provider ranges yields an empty chain.
  Future<List<List<Range>>> provideSelectionRanges({
    required MonacoEditorController controller,
    required List<Position> positions,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<List<Range>> raw = <List<Range>>[
      for (final Position _ in positions) <Range>[],
    ];
    if (positions.isEmpty || effectiveToken.isCancelled) {
      return raw;
    }
    for (final SelectionRangeProvider provider in registry.providersFor(
      controller.languageId,
    )) {
      if (effectiveToken.isCancelled) break;
      try {
        final List<List<SelectionRange>>? providerRanges = await provider
            .provideSelectionRanges(
              controller.model,
              positions,
              effectiveToken,
            );
        if (providerRanges == null || effectiveToken.isCancelled) continue;
        // Upstream ignores results that are empty or do not match the number
        // of requested positions.
        if (providerRanges.isEmpty ||
            providerRanges.length != positions.length) {
          continue;
        }
        for (int i = 0; i < positions.length; i++) {
          for (final SelectionRange selectionRange in providerRanges[i]) {
            // Upstream only keeps ranges that contain the queried position.
            if (Range.containsPosition(selectionRange.range, positions[i])) {
              raw[i].add(selectionRange.range);
            }
          }
        }
      } catch (_) {
        continue;
      }
    }
    return <List<Range>>[
      for (int i = 0; i < positions.length; i++) _chainFor(raw[i]),
    ];
  }

  static List<Range> _chainFor(List<Range> ranges) {
    if (ranges.isEmpty) return <Range>[];
    final List<Range> sorted = List<Range>.of(ranges)
      ..sort(_compareSelectionRanges);
    final List<Range> chain = <Range>[];
    Range? last;
    for (final Range range in sorted) {
      // Keep the range only when it strictly contains the previous one; equal
      // ranges (e.g. two providers returning the same range) are dropped.
      if (last == null ||
          (Range.containsRange(range, last) &&
              !Range.equalsRange(range, last))) {
        chain.add(range);
        last = range;
      }
    }
    return chain;
  }
}

/// Upstream ordering: later start first; for equal starts, smaller end first.
int _compareSelectionRanges(Range a, Range b) {
  final int byStart = Position.compare(
    b.getStartPosition(),
    a.getStartPosition(),
  );
  if (byStart != 0) return byStart;
  return Position.compare(a.getEndPosition(), b.getEndPosition());
}
