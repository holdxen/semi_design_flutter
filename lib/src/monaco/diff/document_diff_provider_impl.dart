// Port of VSCode `src/vs/editor/browser/widget/diffEditor/diffProviderFactoryService.ts`
// (`WorkerBasedDocumentDiffProvider`) from `bfbf12b35b9`.
//
// Upstream:
//
// ```ts
// export class WorkerBasedDocumentDiffProvider implements IDocumentDiffProvider, IDisposable {
//   async computeDiff(original, modified, options, cancellationToken): Promise<IDocumentDiff> {
//     if (original.getLineCount() === 1 && original.getLineMaxColumn(1) === 1) { ...fast path... }
//     const uriKey = JSON.stringify([original.uri.toString(), modified.uri.toString()]);
//     const context = JSON.stringify([original.id, modified.id,
//       original.getAlternativeVersionId(), modified.getAlternativeVersionId(),
//       JSON.stringify(options)]);
//     const c = diffCache.get(uriKey);
//     if (c && c.context === context) { return c.result; }
//     const verify = this._shouldVerify(original, modified);
//     const result = await this.editorWorkerService.computeDiff(
//       original.uri, modified.uri, options, this.diffAlgorithm, verify);
//     ...
//   }
// }
// ```
//
// Deviation (recorded): the port has no web worker. The lines diff is computed
// synchronously by `resolveLinesDiffComputerWithFallback` and the returned
// `Future` completes on the next microtask, so the API shape (`Promise<...>`,
// `waitForDiff()`, `onDidUpdateDiff`) matches upstream while no work leaves the
// main isolate. Telemetry (`telemetryService.publicLog2('diffEditor.computeDiff',
// ...)`) has no counterpart in the port and is omitted.
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ChangeNotifier, Listenable;

import '../language/language_features.dart' show CancellationToken;
import '../textbuffer/document.dart' show Document;
import '../textbuffer/range.dart' show Range;
import 'document_diff_provider.dart';
import 'editor/diff_editor_options.dart' show DiffAlgorithm;
import 'line_range.dart' show LineRange;
import 'lines_diff_computer.dart' show ILinesDiffComputer, ILinesDiffComputerOptions, MovedText;
import 'lines_diff_with_fallback.dart'
    show
        ILinesDiffWithFallback,
        LinesDiffWithFallbackComputer,
        resolveLinesDiffComputerWithFallback;
import 'range_mapping.dart' show DetailedLineRangeMapping, RangeMapping;

/// 1:1: `WorkerBasedDocumentDiffProvider` (`diffProviderFactoryService.ts`),
/// without the worker backend.
///
/// `computeDiff` uses the same empty-original fast path, the same static
/// uri/context cache (`<original.uri, modified.uri>` + ids + alternative
/// version ids + serialized options) and the same verification sampling
/// (`_shouldVerify`) as upstream; the actual lines diff comes from
/// `resolveLinesDiffComputerWithFallback`, so the package fallback and
/// verification bookkeeping are the upstream ones.
class DocumentDiffProvider implements IDocumentDiffProvider {
  DocumentDiffProvider({
    DiffAlgorithm diffAlgorithm = DiffAlgorithm.advanced,
    double verifySampleRate = 0.0,
    math.Random? random,
    ILinesDiffComputer Function(DiffAlgorithm algorithm)? resolveComputer,
  }) : _diffAlgorithm = diffAlgorithm,
       _verifySampleRate = verifySampleRate,
       _random = random ?? math.Random(),
       _resolveComputer = resolveComputer;

  /// `private diffAlgorithm: DiffAlgorithmName | IDocumentDiffProvider`.
  DiffAlgorithm _diffAlgorithm;

  /// `configurationService.getValue<number>('diffEditor.experimental.verifyDiffSampleRate') ?? 0`.
  ///
  /// Upstream reads the sampling rate from configuration; the port takes it as
  /// a constructor value (0 by default, i.e. verification off).
  final double _verifySampleRate;

  /// `Math.random()`; injectable so a test can make the sampling deterministic.
  final math.Random _random;

  /// Overridable in tests upstream (`EditorWorker._resolveLinesDiffComputer`);
  /// here it is the seam a host/test uses to inject a package-backed computer.
  final ILinesDiffComputer Function(DiffAlgorithm algorithm)? _resolveComputer;

  final _EmitNotifier _onDidChange = _EmitNotifier();

  /// Resolved `LinesDiffWithFallbackComputer` per algorithm (the upstream
  /// provider is constructed per algorithm by the factory service).
  final Map<DiffAlgorithm, Future<LinesDiffWithFallbackComputer>> _computers =
      <DiffAlgorithm, Future<LinesDiffWithFallbackComputer>>{};

  /// `private static readonly diffCache = new Map<string,
  /// { result: IDocumentDiff; context: string }>();`
  static final Map<String, ({DocumentDiff result, String context})> _diffCache =
      <String, ({DocumentDiff result, String context})>{};

  /// `private static readonly maxVerifiedLineCount = 50_000;`
  static const int maxVerifiedLineCount = 50000;

  /// `private static readonly maxCacheSize` implied by the upstream eviction
  /// check (`if (diffCache.size > 10) delete first key`).
  static const int maxCacheSize = 10;

  /// `public readonly onDidChange: Event<void>` (fired when `setOptions`
  /// changes the algorithm).
  @override
  Listenable get onDidChange => _onDidChange;

  /// The effective `diffEditor.diffAlgorithm`.
  DiffAlgorithm get diffAlgorithm => _diffAlgorithm;

  /// The effective `diffEditor.experimental.verifyDiffSampleRate`.
  double get verifySampleRate => _verifySampleRate;

  /// 1:1: `WorkerBasedDocumentDiffProvider.computeDiff`.
  @override
  Future<DocumentDiff> computeDiff(
    DiffTextModel original,
    DiffTextModel modified,
    IDocumentDiffProviderOptions options, [
    CancellationToken? cancellationToken,
  ]) async {
    if (original.isDisposed || modified.isDisposed) {
      // Upstream's `TODO@hediet` disposed-model result.
      return const DocumentDiff(
        changes: <DetailedLineRangeMapping>[],
        identical: true,
        quitEarly: false,
        moves: <MovedText>[],
      );
    }

    // This significantly speeds up the case when the original file is empty.
    if (original.document.getLineCount() == 1 &&
        original.document.getLineMaxColumn(1) == 1) {
      if (modified.document.getLineCount() == 1 &&
          modified.document.getLineMaxColumn(1) == 1) {
        return const DocumentDiff(
          changes: <DetailedLineRangeMapping>[],
          identical: true,
          quitEarly: false,
          moves: <MovedText>[],
        );
      }
      final Document modifiedDocument = modified.document;
      final int modifiedLineCount = modifiedDocument.getLineCount();
      return DocumentDiff(
        changes: <DetailedLineRangeMapping>[
          DetailedLineRangeMapping(
            LineRange(1, 2),
            LineRange(1, modifiedLineCount + 1),
            <RangeMapping>[
              RangeMapping(
                _fullModelRange(original.document),
                _fullModelRange(modifiedDocument),
              ),
            ],
          ),
        ],
        identical: false,
        quitEarly: false,
        moves: <MovedText>[],
      );
    }

    final String uriKey = '${original.id}\u0000${modified.id}';
    final String context =
        '${original.id}\u0000${original.document.getAlternativeVersionId()}'
        '\u0000${modified.id}\u0000${modified.document.getAlternativeVersionId()}'
        '\u0000${options.contextKey}';
    final ({DocumentDiff result, String context})? cached = _diffCache[uriKey];
    if (cached != null && cached.context == context) {
      return cached.result;
    }

    if (cancellationToken?.isCancelled ?? false) {
      return _cancelledDiff;
    }

    final List<String> originalLines = _getLinesContent(original.document);
    final List<String> modifiedLines = _getLinesContent(modified.document);
    final bool verify = _shouldVerify(original.document, modified.document);
    final LinesDiffWithFallbackComputer computer = await _computerFor(
      _diffAlgorithm,
    );
    final ILinesDiffWithFallback computed = computer(
      originalLines,
      modifiedLines,
      ILinesDiffComputerOptions(
        ignoreTrimWhitespace: options.ignoreTrimWhitespace,
        maxComputationTimeMs: options.maxComputationTimeMs,
        computeMoves: options.computeMoves,
        extendToSubwords: options.extendToSubwords,
      ),
      verify,
    );

    if (cancellationToken?.isCancelled ?? false) {
      // Text models might be disposed!
      return _cancelledDiff;
    }

    // `EditorWorker.toDiffComputationResult`: `identical = changes.length > 0
    // ? false : _modelsAreIdentical(...)`.
    final bool identical = computed.result.changes.isNotEmpty
        ? false
        : _modelsAreIdentical(originalLines, modifiedLines);
    final DocumentDiff result = DocumentDiff(
      identical: identical,
      quitEarly: computed.result.hitTimeout,
      changes: computed.result.changes,
      moves: computed.result.moves,
      validity: computed.validity,
      fallback: computed.fallback,
    );

    // max 10 items in cache
    if (_diffCache.length > maxCacheSize) {
      _diffCache.remove(_diffCache.keys.first);
    }
    _diffCache[uriKey] = (result: result, context: context);
    return result;
  }

  /// Upstream's cancelled/timed-out result:
  /// `{ changes: [], identical: false, quitEarly: true, moves: [] }`.
  static const DocumentDiff _cancelledDiff = DocumentDiff(
    changes: <DetailedLineRangeMapping>[],
    identical: false,
    quitEarly: true,
    moves: <MovedText>[],
  );

  /// 1:1: `WorkerBasedDocumentDiffProvider._shouldVerify`.
  ///
  /// Verifying a diff is linear in the document size, so it is only done for
  /// a sample of diffs, controlled by an experiment, and never for very large
  /// documents. Upstream uses `Math.random() < sampleRate`; the port uses the
  /// injectable [_random] so tests are deterministic.
  bool _shouldVerify(Document original, Document modified) =>
      _random.nextDouble() < _verifySampleRate &&
      original.getLineCount() <= maxVerifiedLineCount &&
      modified.getLineCount() <= maxVerifiedLineCount;

  /// 1:1: `EditorWorker._modelsAreIdentical`.
  ///
  /// The computed diff alone is not enough for `identical`, because
  /// `ignoreTrimWhitespace` can hide whitespace-only differences.
  bool _modelsAreIdentical(
    List<String> originalLines,
    List<String> modifiedLines,
  ) {
    if (originalLines.length != modifiedLines.length) return false;
    for (int i = 0; i < originalLines.length; i++) {
      if (originalLines[i] != modifiedLines[i]) return false;
    }
    return true;
  }

  /// 1:1: `getLinesContent()`.
  List<String> _getLinesContent(Document document) =>
      document.getValue().split('\n');

  /// `ITextModel.getFullModelRange()`.
  Range _fullModelRange(Document document) {
    final int lineCount = document.getLineCount();
    return Range(1, 1, lineCount, document.getLineMaxColumn(lineCount));
  }

  Future<LinesDiffWithFallbackComputer> _computerFor(DiffAlgorithm algorithm) =>
      _computers.putIfAbsent(
        algorithm,
        () => resolveLinesDiffComputerWithFallback(
          algorithm,
          resolve: _resolveComputer,
        ),
      );

  /// 1:1: `WorkerBasedDocumentDiffProvider.setOptions(newOptions)`.
  ///
  /// Upstream fires `onDidChange` when the algorithm changes, so the view model
  /// recomputes; the port keeps the same contract.
  void setOptions({DiffAlgorithm? diffAlgorithm}) {
    if (diffAlgorithm != null && diffAlgorithm != _diffAlgorithm) {
      _diffAlgorithm = diffAlgorithm;
      _onDidChange.emit();
    }
  }

  /// `IDisposable.dispose`.
  void dispose() {
    _onDidChange.dispose();
    _computers.clear();
  }
}

/// `Emitter<void>` (upstream `Event<void>`): a payload-less change notifier.
class _EmitNotifier extends ChangeNotifier {
  void emit() => notifyListeners();
}
