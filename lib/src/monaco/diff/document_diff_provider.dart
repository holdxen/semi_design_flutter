// Port of VSCode `src/vs/editor/common/diff/documentDiffProvider.ts`
// (`bfbf12b35b9`): the `IDocumentDiffProvider` contract, the options passed to
// `computeDiff`, the `IDocumentDiff` result shape and the `nullDocumentDiff`
// constant.
//
// The port has no `ITextModel` in this layer (`MonacoModel` lives in
// `standalone/monaco.dart`, which imports this directory), so the diff layer
// only sees a `DiffTextModel`: the model URI / id, its `Document` and its
// disposed flag. `MonacoModel implements DiffTextModel` in `monaco.dart`.
//
// Upstream:
//
// ```ts
// export interface IDocumentDiffProvider {
//   computeDiff(original: ITextModel, modified: ITextModel,
//     options: IDocumentDiffProviderOptions, cancellationToken: CancellationToken): Promise<IDocumentDiff>;
//   readonly onDidChange: Event<void>;
// }
// ```
import 'package:flutter/foundation.dart' show Listenable;

import '../language/language_features.dart' show CancellationToken;
import '../textbuffer/document.dart' show Document;
import 'editor/diff_editor_options.dart' show DiffAlgorithm;
import 'lines_diff_computer.dart' show MovedText;
import 'range_mapping.dart' show DetailedLineRangeMapping;
import 'verify_lines_diff.dart' show LinesDiffValidity;

/// The diff layer's view of an `ITextModel` (`IDocumentDiffProvider
/// .computeDiff`'s arguments).
///
/// Upstream `IDocumentDiffProvider.computeDiff` takes two `ITextModel`s and
/// reads `uri`, `id`, `getAlternativeVersionId()`, `isDisposed()` and the
/// content. The port's model object is `MonacoModel` (`standalone/monaco.dart`);
/// this interface is the subset of it the provider needs, so the diff layer
/// stays independent of the standalone facade.
abstract interface class DiffTextModel {
  /// Model URI (`ITextModel.uri.toString()`); `MonacoModel.uri`/`id`.
  String get id;

  /// The model's text buffer (`ITextModel`'s line access / value).
  Document get document;

  /// `ITextModel.isDisposed()`.
  bool get isDisposed;
}

/// Options for the diff computation (`IDocumentDiffProviderOptions`).
class IDocumentDiffProviderOptions {
  const IDocumentDiffProviderOptions({
    required this.ignoreTrimWhitespace,
    required this.maxComputationTimeMs,
    required this.computeMoves,
    this.extendToSubwords = false,
  });

  /// When set to true, the diff should ignore whitespace changes.
  final bool ignoreTrimWhitespace;

  /// A diff computation should throw if it takes longer than this value.
  final int maxComputationTimeMs;

  /// If set, the diff computation should compute moves in addition to
  /// insertions and deletions.
  final bool computeMoves;

  final bool extendToSubwords;

  /// The `JSON.stringify(options)` projection upstream uses as part of the
  /// provider's cache context.
  String get contextKey =>
      '{"ignoreTrimWhitespace":$ignoreTrimWhitespace,'
      '"maxComputationTimeMs":$maxComputationTimeMs,'
      '"computeMoves":$computeMoves,'
      '"extendToSubwords":$extendToSubwords}';

  @override
  bool operator ==(Object other) =>
      other is IDocumentDiffProviderOptions &&
      other.ignoreTrimWhitespace == ignoreTrimWhitespace &&
      other.maxComputationTimeMs == maxComputationTimeMs &&
      other.computeMoves == computeMoves &&
      other.extendToSubwords == extendToSubwords;

  @override
  int get hashCode => Object.hash(
    ignoreTrimWhitespace,
    maxComputationTimeMs,
    computeMoves,
    extendToSubwords,
  );

  @override
  String toString() =>
      'IDocumentDiffProviderOptions(ignoreTrimWhitespace: '
      '$ignoreTrimWhitespace, maxComputationTimeMs: $maxComputationTimeMs, '
      'computeMoves: $computeMoves, extendToSubwords: $extendToSubwords)';
}

/// Why a diff from the package algorithm (`@vscode/diff`) was replaced by the
/// built-in algorithm's result: the package threw, or a sampled verification
/// found its diff invalid.
enum DiffFallbackReason { error, invalid }

/// Represents a diff between two text models (`IDocumentDiff`).
class DocumentDiff {
  const DocumentDiff({
    required this.identical,
    required this.quitEarly,
    required this.changes,
    required this.moves,
    this.validity,
    this.fallback,
  });

  /// If true, both text models are identical (byte-wise).
  final bool identical;

  /// If true, the diff computation timed out and the diff might not be
  /// accurate.
  final bool quitEarly;

  /// Maps all modified line ranges in the original to the corresponding line
  /// ranges in the modified text model.
  final List<DetailedLineRangeMapping> changes;

  /// Sorted by original line ranges. The original line ranges and the
  /// modified line ranges must be disjoint (but can be touching).
  final List<MovedText> moves;

  /// Whether applying the changes to the original reproduces the modified
  /// text. Only set if verification was requested, which happens for a sample
  /// of diffs.
  final LinesDiffValidity? validity;

  /// Why the requested algorithm's result was replaced by the built-in
  /// algorithm's result, if it was.
  final DiffFallbackReason? fallback;

  @override
  String toString() =>
      'DocumentDiff(identical: $identical, quitEarly: $quitEarly, '
      'changes: ${changes.length}, moves: ${moves.length}, '
      'validity: $validity, fallback: $fallback)';
}

/// `nullDocumentDiff` in `documentDiffProvider.ts`.
const DocumentDiff nullDocumentDiff = DocumentDiff(
  identical: true,
  quitEarly: false,
  changes: <DetailedLineRangeMapping>[],
  moves: <MovedText>[],
);

/// A document diff provider computes the diff between two text models.
///
/// 1:1: `IDocumentDiffProvider`. The port's provider implementations compute
/// synchronously and return an already-resolved future (see
/// `DocumentDiffProvider`).
abstract interface class IDocumentDiffProvider {
  /// Computes the diff between the text models [original] and [modified].
  Future<DocumentDiff> computeDiff(
    DiffTextModel original,
    DiffTextModel modified,
    IDocumentDiffProviderOptions options, [
    CancellationToken? cancellationToken,
  ]);

  /// Is fired when settings of the diff algorithm change that could alter the
  /// result of the diffing computation.
  ///
  /// Any user of this provider should recompute the diff when this event is
  /// fired. Upstream exposes it as `Event<void>`; the port exposes a
  /// payload-less [Listenable] (`addListener`/`removeListener`), matching
  /// `MonacoDiffEditor.onDidContentSizeChange`.
  Listenable get onDidChange;
}

/// Port-internal factory seam for the algorithm used by a
/// [IDocumentDiffProvider].
///
/// Upstream's `IDiffProviderFactoryService.createDiffProvider({diffAlgorithm})`
/// creates one provider per algorithm (`diffProviderFactoryService.ts`); the
/// port's `DocumentDiffProvider` stores the algorithm as a mutable option and
/// exposes `setOptions`, so a factory is only needed when a host wants to
/// control the algorithm per view model.
typedef DiffProviderFactory = IDocumentDiffProvider Function(
  DiffAlgorithm diffAlgorithm,
);
