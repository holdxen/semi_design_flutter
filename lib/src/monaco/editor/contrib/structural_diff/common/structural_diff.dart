// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/structural_diff/common/structuralDiff.ts
// (315 lines). Translated 1:1. Do not refactor.
//
// Adaptations: the erased ITextModel / IEditorWorkerService /
// ITextResourceConfigurationService interfaces and the StructuralDiff data
// shapes are carried by narrow classes here (languages.dart only holds the
// enums). Module-private helpers stay top-level so they can be replayed
// headlessly against the real TypeScript truth.
// ---------------------------------------------------------------------------

import '../../../../base/common/arrays_find.dart'
    show findFirstIdxMonotonousOrArrLen;
import '../../../../base/common/async.dart' show raceCancellationError;
import '../../../../base/common/cancellation.dart'
    show CancellationToken, CancellationTokenSource;
import '../../../../base/common/errors.dart'
    show CancellationError, isCancellationError, onUnexpectedExternalError;
import '../../../../base/common/lifecycle.dart' show DisposableStore;
import '../../../../base/common/uint.dart' show Constants;
import '../../../common/config/diff_editor.dart' show diffEditorDefaultOptions;
import '../../../common/config/editor_options.dart' show clampedInt;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show IRange, Range;
import '../../../common/languages.dart'
    show
        StructuralDiffClassification,
        StructuralDiffTag,
        SymbolKind,
        symbolKindNames;

/// 1:1: `const MAX_COMPUTATION_TIME_SETTING`.
const String MAX_COMPUTATION_TIME_SETTING = 'diffEditor.maxComputationTime';

/// 1:1: the structural diff provider result shape (erased in languages.dart).
class StructuralDiffItem {
  StructuralDiffItem({
    required this.name,
    this.detail,
    required this.kind,
    required this.range,
    this.selectionRange,
  });

  dynamic name;
  dynamic detail;
  dynamic kind;
  dynamic range;
  dynamic selectionRange;
}

/// Sentinel for a TS `originalItem`/`modifiedItem` that is explicitly `null`.
///
/// The TS validator distinguishes an omitted item (`undefined`) from a present
/// but invalid one (`null`): the former is skipped, the latter is rejected with
/// `has an invalid <side> item`. Dart's nullable fields conflate both, so an
/// explicit `null` is carried by this sentinel instead of `null`.
class StructuralDiffInvalidItem extends StructuralDiffItem {
  StructuralDiffInvalidItem()
      : super(name: null, kind: null, range: null);
}

/// 1:1: `StructuralDiffCoverage`.
class StructuralDiffCoverage {
  StructuralDiffCoverage({
    required this.textChangeIndex,
    required this.range,
    required this.classification,
    this.tags,
  });

  dynamic textChangeIndex;
  dynamic range;
  dynamic classification;
  dynamic tags;
}

/// 1:1: `StructuralDiffNode`.
class StructuralDiffNode {
  StructuralDiffNode({
    required this.id,
    this.originalItem,
    this.modifiedItem,
    List<StructuralDiffCoverage>? originalChanges,
    List<StructuralDiffCoverage>? modifiedChanges,
    List<StructuralDiffNode>? children,
  })  : originalChanges = originalChanges ?? <StructuralDiffCoverage>[],
        modifiedChanges = modifiedChanges ?? <StructuralDiffCoverage>[],
        children = children ?? <StructuralDiffNode>[];

  dynamic id;
  StructuralDiffItem? originalItem;
  StructuralDiffItem? modifiedItem;
  List<StructuralDiffCoverage> originalChanges;
  List<StructuralDiffCoverage> modifiedChanges;
  List<StructuralDiffNode> children;
}

/// 1:1: `StructuralDiff`.
class StructuralDiff {
  StructuralDiff({required this.root, required this.isIncomplete});

  StructuralDiffNode root;
  dynamic isIncomplete;
}

/// 1:1: one entry of `StructuralDiffContext.changes`.
typedef StructuralDiffChange = ({
  IRange originalRange,
  IRange modifiedRange
});

/// 1:1: `StructuralDiffContext`.
class StructuralDiffContext {
  StructuralDiffContext({required this.changes});

  List<StructuralDiffChange> changes;
}

/// 1:1: `StructuralDiffResult` (`{ ...result, context }`).
class StructuralDiffResult extends StructuralDiff {
  StructuralDiffResult({
    required super.root,
    required super.isIncomplete,
    required this.context,
  });

  StructuralDiffContext context;
}

/// 1:1: `StructuralDiffProvider` (an erased interface in the source).
typedef ProvideStructuralDiff = Future<StructuralDiff?> Function(
  dynamic originalModel,
  dynamic modifiedModel,
  StructuralDiffContext context,
  CancellationToken token,
);

class StructuralDiffProvider {
  StructuralDiffProvider(this.provideStructuralDiff);

  final ProvideStructuralDiff provideStructuralDiff;
}

/// 1:1: `StructuralDiffs.TimeoutError`.
class TimeoutError implements Exception {
  TimeoutError(this.maxComputationTimeMs);

  final num maxComputationTimeMs;

  String get message =>
      'Cannot compute a structural diff without a complete text diff: it did '
      'not complete within $maxComputationTimeMs ms. Increase '
      '"$MAX_COMPUTATION_TIME_SETTING" to allow more time.';

  @override
  String toString() => message;
}

/// Errors thrown by the validator (TS `new Error(<message>)`).
class StructuralDiffError implements Exception {
  StructuralDiffError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 1:1: `namespace StructuralDiffs`.
class StructuralDiffs {
  const StructuralDiffs._();

  /// 1:1: `StructuralDiffs.compute`.
  static Future<StructuralDiffResult?> compute(
    dynamic workerService,
    dynamic configurationService,
    dynamic registry,
    dynamic originalModel,
    dynamic modifiedModel,
    CancellationToken token, [
    void Function(Object? error)? onProviderError,
  ]) async {
    if (token.isCancellationRequested ||
        originalModel.isDisposed() as bool ||
        modifiedModel.isDisposed() as bool) {
      throw CancellationError();
    }

    final List<dynamic> providers =
        (registry.ordered(modifiedModel) as List<dynamic>).toList();
    if (providers.isEmpty) {
      return null;
    }

    final Object? originalVersion = originalModel.getVersionId();
    final Object? modifiedVersion = modifiedModel.getVersionId();
    final DisposableStore disposables = DisposableStore();
    final CancellationTokenSource source =
        disposables.add(CancellationTokenSource(token));
    final Set<dynamic> models = Set<dynamic>.identity()
      ..add(originalModel)
      ..add(modifiedModel);
    for (final dynamic model in models) {
      // TS ignores the event argument; real Dart events are typed, so the
      // listener takes one (dynamic) argument.
      disposables.add(model.onDidChangeContent((dynamic _) => source.cancel()));
      disposables.add(model.onWillDispose((dynamic _) => source.cancel()));
      disposables.add(model.onDidChangeLanguage((dynamic _) => source.cancel()));
    }
    void checkCancellation() {
      if (source.token.isCancellationRequested ||
          originalModel.getVersionId() != originalVersion ||
          modifiedModel.getVersionId() != modifiedVersion) {
        throw CancellationError();
      }
    }

    try {
      final int maxComputationTimeMs = (clampedInt(
            configurationService.getValue(
                modifiedModel.uri, MAX_COMPUTATION_TIME_SETTING),
            diffEditorDefaultOptions.maxComputationTime,
            0,
            Constants.MAX_SAFE_SMALL_INTEGER,
          ) as num)
          .toInt();
      final dynamic textDiff = await raceCancellationError<dynamic>(
        workerService.computeDiff(
              originalModel.uri,
              modifiedModel.uri,
              <String, Object?>{
                'ignoreTrimWhitespace': false,
                'maxComputationTimeMs': maxComputationTimeMs,
                'computeMoves': false,
              },
              'advanced',
            ) as Future<dynamic>,
        source.token,
      );
      checkCancellation();
      if (textDiff == null) {
        throw StructuralDiffError(
            'Cannot compute a structural diff without a complete text diff');
      }
      if (textDiff.quitEarly as bool) {
        throw TimeoutError(maxComputationTimeMs);
      }

      // As in the diff editor, a change can include short unchanged text,
      // which keeps rewritten text from splitting into many small changes.
      final StructuralDiffContext context = StructuralDiffContext(
        changes: (textDiff.changes as List<dynamic>).expand((dynamic change) {
          final List<dynamic> mappings = change.innerChanges != null
              ? (change.innerChanges as List<dynamic>)
              : <dynamic>[change.toRangeMapping()];
          return mappings.map((dynamic mapping) => (
                originalRange:
                    clampRange(originalModel, mapping.originalRange as IRange),
                modifiedRange:
                    clampRange(modifiedModel, mapping.modifiedRange as IRange),
              ));
        }).toList(),
      );
      for (final dynamic provider in providers) {
        checkCancellation();
        try {
          final StructuralDiff? result = await raceCancellationError<
              StructuralDiff?>(
            (provider as StructuralDiffProvider).provideStructuralDiff(
                originalModel, modifiedModel, context, source.token),
            source.token,
          );
          checkCancellation();
          if (result != null) {
            validateStructuralDiff(result, context, originalModel, modifiedModel);
            return StructuralDiffResult(
              root: result.root,
              isIncomplete: result.isIncomplete,
              context: context,
            );
          }
        } catch (error) {
          if (source.token.isCancellationRequested || isCancellationError(error)) {
            throw CancellationError();
          }
          onUnexpectedExternalError(error);
          onProviderError?.call(error);
        }
      }
      return null;
    } finally {
      disposables.dispose();
    }
  }
}

/// 1:1: `type Side = 'original' | 'modified'`.
typedef Side = String;

/// 1:1: `const sides`.
const List<Side> sides = <Side>['original', 'modified'];

/// 1:1: `getItem`.
StructuralDiffItem? getItem(StructuralDiffNode node, Side side) =>
    side == 'original' ? node.originalItem : node.modifiedItem;

/// 1:1: `invalid`.
StructuralDiffError invalid(StructuralDiffNode node, String problem) =>
    StructuralDiffError(
        "Invalid structural diff: node '${node.id}' $problem");

/// 1:1: `isEnumValue` — TS numeric enums have reverse mappings; the Dart enums
/// are constant classes, and `symbolKindNames` is a real Map.
bool isEnumValue(Object? enumObject, Object? value) {
  if (value is! num) {
    return false;
  }
  final int v = value.toInt();
  if (enumObject is Map<Object?, Object?>) {
    return enumObject[v] is String;
  }
  if (identical(enumObject, StructuralDiffClassification)) {
    return v >= StructuralDiffClassification.Declaration &&
        v <= StructuralDiffClassification.Other;
  }
  if (identical(enumObject, StructuralDiffTag)) {
    return v == StructuralDiffTag.Test;
  }
  if (identical(enumObject, SymbolKind)) {
    return v >= SymbolKind.File && v <= SymbolKind.TypeParameter;
  }
  return false;
}

/// 1:1: `isOptionalString`.
bool isOptionalString(Object? value) => value == null || value is String;

/// 1:1: `clampRange`.
IRange clampRange(dynamic model, IRange range) => Range.fromPositions(
      model.getPositionAt(
          model.getOffsetAt(Range.getStartPositionStatic(range))) as Position,
      end: model.getPositionAt(
          model.getOffsetAt(Range.getEndPositionStatic(range))) as Position,
    );

/// 1:1: `toValidRange`.
IRange? toValidRange(dynamic model, Object? range) {
  if (!Range.isIRange(range)) {
    return null;
  }
  final IRange valid = clampRange(model, range as IRange);
  return Range.equalsRangeStatic(valid, range) ? valid : null;
}

/// 1:1: `containsChangedText`.
bool containsChangedText(IRange range, List<IRange> changedRanges) {
  final Position start = Range.getStartPositionStatic(range);
  final int index = findFirstIdxMonotonousOrArrLen(
    changedRanges,
    (IRange changed) => start.isBefore(Range.getEndPositionStatic(changed)),
  );
  return index < changedRanges.length &&
      Range.areIntersecting(range, changedRanges[index]);
}

/// 1:1: `validateItem`.
void validateItem(StructuralDiffNode node, Side side, StructuralDiffItem item,
    dynamic model, StructuralDiffNode? parent) {
  if (item is StructuralDiffInvalidItem) {
    throw invalid(node, 'has an invalid $side item');
  }
  if (item.name is! String ||
      !isOptionalString(item.detail) ||
      !isEnumValue(symbolKindNames, item.kind)) {
    throw invalid(node, 'has an invalid $side item name, detail or kind');
  }
  final IRange? range = toValidRange(model, item.range);
  if (range == null) {
    throw invalid(node, 'has a range outside the $side document');
  }
  if (item.selectionRange != null &&
      !(toValidRange(model, item.selectionRange) != null &&
          Range.containsRangeStatic(range, item.selectionRange as IRange))) {
    throw invalid(node,
        'has a selection range in the $side document that is invalid or not contained in the item range');
  }
  final StructuralDiffItem? parentItem =
      parent != null ? getItem(parent, side) : null;
  if (parent != null &&
      !(parentItem != null &&
          Range.containsRangeStatic(parentItem.range as IRange, range))) {
    throw invalid(
        node, 'has an item in the $side document that is not contained in its parent');
  }
}

/// 1:1: `validateCoverage`.
IRange validateCoverage(
  StructuralDiffNode node,
  Side side,
  StructuralDiffCoverage coverage,
  StructuralDiffItem item,
  dynamic model,
  StructuralDiffContext context,
) {
  final StructuralDiffChange? textChange =
      coverage.textChangeIndex is int &&
              (coverage.textChangeIndex as int) >= 0 &&
              (coverage.textChangeIndex as int) < context.changes.length
          ? context.changes[coverage.textChangeIndex as int]
          : null;
  if (textChange == null) {
    throw invalid(
        node, 'has $side changes that refer to a text change that does not exist');
  }
  final IRange? range = toValidRange(model, coverage.range);
  final IRange changedRange =
      side == 'original' ? textChange.originalRange : textChange.modifiedRange;
  if (range == null ||
      Range.isEmptyStatic(range) ||
      !Range.containsRangeStatic(changedRange, range)) {
    throw invalid(
        node,
        'has $side changes with a range that is empty, invalid or not contained in its text change');
  }
  if (!Range.containsRangeStatic(item.range as IRange, range)) {
    throw invalid(node, 'has $side changes that are not contained in its $side item');
  }
  if (!isEnumValue(StructuralDiffClassification, coverage.classification) ||
      (coverage.tags != null &&
          !(coverage.tags is List &&
              (coverage.tags as List)
                  .every((Object? tag) => isEnumValue(StructuralDiffTag, tag))))) {
    throw invalid(
        node, 'has $side changes with an invalid classification or tag');
  }
  return range;
}

/// 1:1: `validateStructuralDiff`.
void validateStructuralDiff(StructuralDiff diff, StructuralDiffContext context,
    dynamic originalModel, dynamic modifiedModel) {
  final Map<Side, dynamic> models = <Side, dynamic>{
    'original': originalModel,
    'modified': modifiedModel,
  };
  final Map<Side, List<IRange>> changedRanges = <Side, List<IRange>>{
    'original': context.changes
        .map((StructuralDiffChange change) => change.originalRange)
        .toList(),
    'modified': context.changes
        .map((StructuralDiffChange change) => change.modifiedRange)
        .toList(),
  };
  final Set<String> ids = <String>{};
  final Map<Side, Map<int, List<IRange>>> coverage =
      <Side, Map<int, List<IRange>>>{
    'original': <int, List<IRange>>{},
    'modified': <int, List<IRange>>{},
  };

  void validateNode(StructuralDiffNode node, StructuralDiffNode? parent) {
    if (node.id is! String || ids.contains(node.id)) {
      throw invalid(node, 'must have an identifier that is unique within the result');
    }
    ids.add(node.id as String);
    if (node.originalItem == null && node.modifiedItem == null) {
      throw invalid(node, 'must have an original or a modified item');
    }
    bool isChanged = false;
    for (final Side side in sides) {
      final StructuralDiffItem? item = getItem(node, side);
      final List<StructuralDiffCoverage> changes =
          side == 'original' ? node.originalChanges : node.modifiedChanges;
      if (item == null) {
        if (changes.isNotEmpty) {
          throw invalid(node, 'has $side changes but no $side item');
        }
        continue;
      }
      validateItem(node, side, item, models[side], parent);
      isChanged = isChanged ||
          containsChangedText(item.range as IRange, changedRanges[side]!);
      for (final StructuralDiffCoverage change in changes) {
        final IRange range = validateCoverage(
            node, side, change, item, models[side], context);
        final List<IRange> ranges =
            coverage[side]!.putIfAbsent(change.textChangeIndex as int,
                () => <IRange>[]);
        ranges.add(range);
      }
    }
    // Unchanged subtrees are omitted, so the root has no children when the
    // documents are identical. A node can contain changed text without owning
    // changes, because its ancestors can own them.
    if (parent != null && !isChanged) {
      throw invalid(node, 'contains no changed text, so it must be omitted');
    }
    for (final StructuralDiffNode child in node.children) {
      validateNode(child, node);
    }
  }

  // The completeness checks below depend on this flag, so a value other than
  // a boolean must not skip them.
  if (diff.isIncomplete is! bool) {
    throw StructuralDiffError(
        'Invalid structural diff: isIncomplete must be true or false');
  }
  final StructuralDiffNode root = diff.root;
  if (root.originalItem?.kind != SymbolKind.File ||
      root.modifiedItem?.kind != SymbolKind.File) {
    throw invalid(root, 'must be a file on both sides');
  }
  for (final Side side in sides) {
    if (!Range.equalsRangeStatic(
        getItem(root, side)?.range as IRange?,
        (models[side] as dynamic).getFullModelRange() as IRange)) {
      throw invalid(root, 'must cover the complete $side document');
    }
  }
  validateNode(root, null);

  for (final Side side in sides) {
    final List<IRange> ranges = coverage[side]!.values
        .expand((List<IRange> list) => list)
        .toList()
      ..sort(Range.compareRangesUsingStarts);
    for (int index = 1; index < ranges.length; index++) {
      if (!Range.getEndPositionStatic(ranges[index - 1])
          .isBeforeOrEqual(Range.getStartPositionStatic(ranges[index]))) {
        throw StructuralDiffError(
            'Invalid structural diff: $side changes ${ranges[index - 1]} and ${ranges[index]} overlap');
      }
    }
  }

  if (diff.isIncomplete == false) {
    for (final Side side in sides) {
      for (final MapEntry<int, StructuralDiffChange> entry
          in context.changes.asMap().entries) {
        final int textChangeIndex = entry.key;
        final StructuralDiffChange change = entry.value;
        final IRange changedRange =
            side == 'original' ? change.originalRange : change.modifiedRange;
        // The coverage does not overlap and lies within the text change, so it
        // is complete if it is contiguous from start to end.
        Position covered = Range.getStartPositionStatic(changedRange);
        for (final IRange range in (coverage[side]![textChangeIndex] ??
            <IRange>[])
          ..sort(Range.compareRangesUsingStarts)) {
          if (!Range.getStartPositionStatic(range).equals(covered)) {
            break;
          }
          covered = Range.getEndPositionStatic(range);
        }
        if (!covered.equals(Range.getEndPositionStatic(changedRange))) {
          throw StructuralDiffError(
              'Invalid structural diff: the $side side of text change '
              '$textChangeIndex is not completely covered, although the result '
              'is not marked as incomplete');
        }
      }
    }
  }
}
