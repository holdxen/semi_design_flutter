// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/folding/browser/syntaxRangeProvider.ts
// @bfbf12b
// Translated 1:1 from TypeScript. Do not refactor.
//
// Platform adaptations (no algorithm/control-flow change):
//   - `ITextModel` / `FoldingContext` / `FoldingRange` / `FoldingRangeProvider`
//     live in common/model.ts + common/languages.ts (still pending) =>
//     minimal local contracts capturing only the members read here.
//   - `DisposableStore` / `CancellationToken` / `onUnexpectedExternalError` are
//     the ported base implementations (event/lifecycle/cancellation/errors).
//   - `Array.isArray(ranges)` -> `is List`.
//   - `entry.kind && entry.kind.value` -> `entry.kind?.value`.
//   - `previous.pop()` in a do/while -> `isNotEmpty ? removeLast() : null`
//     (JS pop on empty yields undefined, terminating the loop).
//   - `Uint32Array(limit)` overflow writes are silently dropped in JS; mirrored
//     with an explicit `k < length` guard.
// ---------------------------------------------------------------------------

import '../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../base/common/errors.dart' show onUnexpectedExternalError;
import '../../../../base/common/lifecycle.dart' show DisposableStore;
import './folding.dart' show FoldingLimitReporter, RangeProvider;
import './folding_ranges.dart'
    show FoldingRegions, MAX_LINE_NUMBER, toUint32List;

// ---------------------------------------------------------------------------
// Local minimal contracts (in-source dependencies still pending)
// ---------------------------------------------------------------------------

/// Minimal `ITextModel` surface (source: ../../../common/model.ts).
abstract class ITextModelForSyntaxRanges {
  int getLineCount();
  bool isDisposed();
}

/// 1:1: `interface FoldingContext` carrier (source: ../../../common/languages.ts).
class FoldingContext {}

/// 1:1: `FoldingRange` carrier (source: ../../../common/languages.ts).
class FoldingRangeCarrier {
  FoldingRangeCarrier({
    required this.start,
    required this.end,
    this.kind,
  });

  final int start;
  final int end;
  final FoldingRangeKind? kind;
}

/// 1:1: `FoldingRangeKind` carrier (`.value` is the only member read).
class FoldingRangeKind {
  FoldingRangeKind(this.value);
  final String value;
}

/// 1:1: `FoldingRangeProvider` surface used here.
abstract class FoldingRangeProvider {
  Future<List<FoldingRangeCarrier>?> provideFoldingRanges(
      ITextModelForSyntaxRanges model,
      FoldingContext context,
      CancellationToken token);
  /// `onDidChange` is optional in the source (`typeof === 'function'` check).
  Object? get onDidChange;
}

/// 1:1: `export interface IFoldingRangeData extends FoldingRange`
class IFoldingRangeData extends FoldingRangeCarrier {
  IFoldingRangeData({
    required super.start,
    required super.end,
    super.kind,
    required this.rank,
  });

  final int rank;
}

/// 1:1: `const foldingContext: FoldingContext = {};`
final FoldingContext foldingContext = FoldingContext();

const String ID_SYNTAX_PROVIDER = 'syntax';

// ---------------------------------------------------------------------------
// 1:1: `export class SyntaxRangeProvider implements RangeProvider`
// ---------------------------------------------------------------------------

class SyntaxRangeProvider implements RangeProvider {
  SyntaxRangeProvider(
    this.editorModel,
    this.providers,
    this.handleFoldingRangesChange,
    this.foldingRangesLimit,
    this.fallbackRangeProvider,
  ) {
    disposables = DisposableStore();
    final RangeProvider? fallback = fallbackRangeProvider;
    if (fallback != null) {
      disposables.add(fallback);
    }

    for (final FoldingRangeProvider provider in providers) {
      // 1:1: `if (typeof provider.onDidChange === 'function')`
      final Object? onDidChange = provider.onDidChange;
      if (onDidChange is Function) {
        disposables.add(
            onDidChange(handleFoldingRangesChange) as dynamic);
      }
    }
  }

  // 1:1: `readonly id = ID_SYNTAX_PROVIDER;`
  @override
  final String id = ID_SYNTAX_PROVIDER;

  // 1:1: `readonly disposables: DisposableStore;`
  late final DisposableStore disposables;

  // 1:1: `private readonly editorModel: ITextModel`
  final ITextModelForSyntaxRanges editorModel; // private in source
  // 1:1: `private readonly providers: FoldingRangeProvider[]`
  final List<FoldingRangeProvider> providers; // private in source
  // 1:1: `readonly handleFoldingRangesChange: () => void`
  final void Function() handleFoldingRangesChange;
  // 1:1: `private readonly foldingRangesLimit: FoldingLimitReporter`
  final FoldingLimitReporter foldingRangesLimit; // private in source
  // 1:1: `private readonly fallbackRangeProvider: RangeProvider | undefined`
  final RangeProvider? fallbackRangeProvider; // private in source

  @override
  Future<FoldingRegions?> compute(Object? cancellationToken) {
    return collectSyntaxRanges(providers, editorModel,
            cancellationToken is CancellationToken ? cancellationToken : null)
        .then<FoldingRegions?>((List<IFoldingRangeData>? ranges) {
      if (editorModel.isDisposed()) {
        return null;
      }
      if (ranges != null) {
        final FoldingRegions res = sanitizeRanges(ranges, foldingRangesLimit);
        return res;
      }
      // 1:1: `return this.fallbackRangeProvider?.compute(cancellationToken) ?? null;`
      final RangeProvider? fallback = fallbackRangeProvider;
      if (fallback == null) {
        return null;
      }
      return fallback.compute(cancellationToken);
    });
  }

  @override
  void dispose() {
    disposables.dispose();
  }
}

/// 1:1: `function collectSyntaxRanges(providers, model, cancellationToken)`
Future<List<IFoldingRangeData>?> collectSyntaxRanges(
    List<FoldingRangeProvider> providers,
    ITextModelForSyntaxRanges model,
    CancellationToken? cancellationToken) {
  List<IFoldingRangeData>? rangeData;

  final List<Future<void>> promises = <Future<void>>[];
  for (int i = 0; i < providers.length; i++) {
    final FoldingRangeProvider provider = providers[i];
    promises.add(Future<Object?>.value(provider.provideFoldingRanges(
            model,
            foldingContext,
            cancellationToken ?? CancellationToken.none))
        .then<void>((Object? ranges) {
      if (cancellationToken != null &&
          cancellationToken.isCancellationRequested) {
        return;
      }
      // 1:1: `if (Array.isArray(ranges))`
      if (ranges is List) {
        if (rangeData is! List) {
          rangeData = <IFoldingRangeData>[];
        }
        final List<IFoldingRangeData> data = rangeData!;
        final int nLines = model.getLineCount();
        for (final Object? r in ranges) {
          if (r is FoldingRangeCarrier) {
            if (r.start > 0 && r.end > r.start && r.end <= nLines) {
              data.add(IFoldingRangeData(
                  start: r.start, end: r.end, rank: i, kind: r.kind));
            }
          }
        }
      }
    }, onError: (Object e) {
      onUnexpectedExternalError(e);
    }));
  }
  return Future.wait(promises).then((_) => rangeData);
}

// ---------------------------------------------------------------------------
// 1:1: `class RangesCollector` (in syntaxRangeProvider.ts)
// ---------------------------------------------------------------------------

class RangesCollector {
  RangesCollector(this._foldingRangesLimit)
      : _startIndexes = <int?>[],
        _endIndexes = <int?>[],
        _nestingLevels = <int?>[],
        _nestingLevelCounts = <int?>[],
        _types = <String?>[],
        _length = 0;

  final List<int?> _startIndexes; // private in source
  final List<int?> _endIndexes; // private in source
  final List<int?> _nestingLevels; // private in source
  final List<int?> _nestingLevelCounts; // private in source
  final List<String?> _types; // private in source
  int _length; // private in source
  final FoldingLimitReporter _foldingRangesLimit; // private in source

  /// Mirror of JS sparse-array index assignment (grows with holes).
  static void _setSparse<T>(List<T?> list, int index, T? value) {
    while (list.length <= index) {
      list.add(null);
    }
    list[index] = value;
  }

  void add(int startLineNumber, int endLineNumber, String? type,
      int nestingLevel) {
    if (startLineNumber > MAX_LINE_NUMBER || endLineNumber > MAX_LINE_NUMBER) {
      return;
    }
    final int index = _length;
    _setSparse(_startIndexes, index, startLineNumber);
    _setSparse(_endIndexes, index, endLineNumber);
    _setSparse(_nestingLevels, index, nestingLevel);
    _setSparse<String>(_types, index, type);
    _length++;
    if (nestingLevel < 30) {
      // 1:1: `this._nestingLevelCounts[nestingLevel] = (this._nestingLevelCounts[nestingLevel] || 0) + 1;`
      final int current =
          (nestingLevel < _nestingLevelCounts.length
                  ? _nestingLevelCounts[nestingLevel]
                  : null) ??
              0;
      _setSparse(_nestingLevelCounts, nestingLevel, current + 1);
    }
  }

  FoldingRegions toIndentRanges() {
    final int limit = _foldingRangesLimit.limit;
    if (_length <= limit) {
      _foldingRangesLimit.update(_length, false);

      final List<int> startIndexes = List<int>.filled(_length, 0);
      final List<int> endIndexes = List<int>.filled(_length, 0);
      for (int i = 0; i < _length; i++) {
        startIndexes[i] = _startIndexes[i]!;
        endIndexes[i] = _endIndexes[i]!;
      }
      return FoldingRegions(
          toUint32List(startIndexes), toUint32List(endIndexes), _types);
    } else {
      _foldingRangesLimit.update(_length, limit);

      int entries = 0;
      int maxLevel = _nestingLevelCounts.length;
      for (int i = 0; i < _nestingLevelCounts.length; i++) {
        final int? n = _nestingLevelCounts[i];
        // 1:1: `if (n) {` (JS truthiness)
        if (n != null && n != 0) {
          if (n + entries > limit) {
            maxLevel = i;
            break;
          }
          entries += n;
        }
      }

      final List<int> startIndexes = List<int>.filled(limit, 0);
      final List<int> endIndexes = List<int>.filled(limit, 0);
      final List<String?> types = <String?>[];
      for (int i = 0, k = 0; i < _length; i++) {
        final int level = _nestingLevels[i] ?? 0;
        // 1:1: `level < maxLevel || (level === maxLevel && entries++ < limit)`
        bool accept = level < maxLevel;
        if (!accept && level == maxLevel) {
          accept = entries < limit;
          entries++;
        }
        if (accept) {
          // typed-array overflow writes are dropped in JS; mirror that.
          if (k < startIndexes.length) {
            startIndexes[k] = _startIndexes[i]!;
            endIndexes[k] = _endIndexes[i]!;
            _setSparse<String>(types, k, _types[i]);
          }
          k++;
        }
      }
      return FoldingRegions(
          toUint32List(startIndexes), toUint32List(endIndexes), types);
    }
  }
}

// ---------------------------------------------------------------------------
// 1:1: `export function sanitizeRanges(rangeData, foldingRangesLimit)`
// ---------------------------------------------------------------------------

FoldingRegions sanitizeRanges(
    List<IFoldingRangeData> rangeData, FoldingLimitReporter foldingRangesLimit) {
  final List<IFoldingRangeData> sorted = rangeData.toList()
    ..sort((IFoldingRangeData d1, IFoldingRangeData d2) {
      int diff = d1.start - d2.start;
      if (diff == 0) {
        diff = d1.rank - d2.rank;
      }
      return diff;
    });
  final RangesCollector collector = RangesCollector(foldingRangesLimit);

  IFoldingRangeData? top;
  final List<IFoldingRangeData> previous = <IFoldingRangeData>[];
  for (final IFoldingRangeData entry in sorted) {
    if (top == null) {
      top = entry;
      collector.add(entry.start, entry.end, entry.kind?.value, previous.length);
    } else {
      if (entry.start > top.start) {
        if (entry.end <= top.end) {
          previous.add(top);
          top = entry;
          collector.add(
              entry.start, entry.end, entry.kind?.value, previous.length);
        } else {
          if (entry.start > top.end) {
            do {
              // 1:1: `top = previous.pop();` (undefined on empty ends loop)
              top = previous.isNotEmpty ? previous.removeLast() : null;
            } while (top != null && entry.start > top.end);
            if (top != null) {
              previous.add(top);
            }
            top = entry;
          }
          collector.add(
              entry.start, entry.end, entry.kind?.value, previous.length);
        }
      }
    }
  }
  return collector.toIndentRanges();
}
