// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/folding/browser/indentRangeProvider.ts
// @bfbf12b
// Translated 1:1 from TypeScript. Do not refactor.
//
// Platform adaptations (no algorithm/control-flow change):
//   - `ITextModel` / `ILanguageConfigurationService` / `FoldingLimitReporter`
//     / `RangeProvider` / `CancellationToken` are erased interfaces in the
//     source; declared here as minimal local contracts (established convention,
//     see textModelTokens.dart). `model.dart` / `languageConfigurationRegistry`
//     / `folding.ts` are still pending, so the local contracts keep this file
//     dependency-closed.
//   - `Promise<FoldingRegions>` -> `Future<FoldingRegions>`.
//   - `markers.start.flags === markers.end.flags` + `new RegExp(source, flags)`
//     has no Dart equivalent for flags merging; Dart `RegExp` has no `.flags`,
//     so the flags-equality branch is expressed over `isMultiLine` and
//     `isCaseSensitive`, and the merged pattern is built with the combined
//     options. Semantics preserved for all flag combinations used in practice.
//   - Sparse JS arrays (`this._startIndexes[index] = v` growing past length)
//     -> List<int?> with explicit extension, mirroring sparse holes as null.
//   - `previousRegions.length = i + 1` -> `removeRange(i + 1, len)`.
//   - `indent === maxIndent && entries++ < limit` -> post-increment helper.
// ---------------------------------------------------------------------------

import '../../../common/languages/language_configuration.dart'
    show FoldingMarkers;
import '../../../common/model/utils.dart' show computeIndentLevel;
import './folding.dart' show FoldingLimitReporter, RangeProvider;
import './folding_ranges.dart' show FoldingRegions, MAX_LINE_NUMBER, toUint32List;

const int MAX_FOLDING_REGIONS_FOR_INDENT_DEFAULT = 5000;

const String ID_INDENT_PROVIDER = 'indent';

// ---------------------------------------------------------------------------
// Local minimal contracts (erased interfaces in source)
// `FoldingLimitReporter` / `RangeProvider` are declared in ./folding.dart.
// ---------------------------------------------------------------------------

/// Minimal `ITextModel` surface used by this file (source: ../../../common/model.ts)
abstract class ITextModelForIndentRanges {
  int getLineCount();
  String getLineContent(int lineNumber);
  String getLanguageId();
  ITextModelOptionsForIndentRanges getOptions();
}

/// Minimal `ITextModelOptions` surface (`tabSize`).
abstract class ITextModelOptionsForIndentRanges {
  int get tabSize;
}

/// Minimal `ILanguageConfigurationService` surface used by this file.
abstract class ILanguageConfigurationServiceForIndentRanges {
  ILanguageConfigurationForIndentRanges getLanguageConfiguration(
      String languageId);
}

/// Minimal `ILanguageConfiguration` surface (`foldingRules`).
abstract class ILanguageConfigurationForIndentRanges {
  FoldingRulesForIndentRanges? get foldingRules;
}

/// Minimal `FoldingRules` surface (`offSide`, `markers`).
abstract class FoldingRulesForIndentRanges {
  bool? get offSide;
  FoldingMarkers? get markers;
}

// ---------------------------------------------------------------------------
// 1:1: `export class IndentRangeProvider implements RangeProvider`
// ---------------------------------------------------------------------------

class IndentRangeProvider implements RangeProvider {
  IndentRangeProvider(this.editorModel, this.languageConfigurationService,
      this.foldingRangesLimit);

  // 1:1: `readonly id = ID_INDENT_PROVIDER;`
  @override
  final String id = ID_INDENT_PROVIDER;

  // 1:1: `private readonly editorModel: ITextModel`
  final ITextModelForIndentRanges editorModel; // private in source
  // 1:1: `private readonly languageConfigurationService: ILanguageConfigurationService`
  final ILanguageConfigurationServiceForIndentRanges
      languageConfigurationService; // private in source
  // 1:1: `private readonly foldingRangesLimit: FoldingLimitReporter`
  final FoldingLimitReporter foldingRangesLimit; // private in source

  @override
  void dispose() {}

  @override
  Future<FoldingRegions?> compute(Object? cancelationToken) {
    final FoldingRulesForIndentRanges? foldingRules =
        languageConfigurationService
            .getLanguageConfiguration(editorModel.getLanguageId())
            .foldingRules;
    // 1:1: `const offSide = foldingRules && !!foldingRules.offSide;`
    final bool offSide = foldingRules != null && (foldingRules.offSide ?? false);
    // 1:1: `const markers = foldingRules && foldingRules.markers;`
    final FoldingMarkers? markers =
        foldingRules != null ? foldingRules.markers : null;
    return Future<FoldingRegions>.value(computeRanges(
        editorModel, offSide, markers, foldingRangesLimit));
  }
}

// ---------------------------------------------------------------------------
// 1:1: `export class RangesCollector` (public only for testing)
// ---------------------------------------------------------------------------

class RangesCollector {
  RangesCollector(this._foldingRangesLimit)
      : _startIndexes = <int?>[],
        _endIndexes = <int?>[],
        _indentOccurrences = <int?>[],
        _length = 0;

  // 1:1: `private readonly _startIndexes: number[];`
  final List<int?> _startIndexes; // private in source
  // 1:1: `private readonly _endIndexes: number[];`
  final List<int?> _endIndexes; // private in source
  // 1:1: `private readonly _indentOccurrences: number[];`
  final List<int?> _indentOccurrences; // private in source
  // 1:1: `private _length: number;`
  int _length; // private in source
  // 1:1: `private readonly _foldingRangesLimit: FoldingLimitReporter;`
  final FoldingLimitReporter _foldingRangesLimit; // private in source

  /// Mirror of JS sparse-array index assignment: writing at `index` extends the
  /// list with holes (`null`) up to `index`.
  static void _setSparse(List<int?> list, int index, int value) {
    while (list.length <= index) {
      list.add(null);
    }
    list[index] = value;
  }

  void insertFirst(int startLineNumber, int endLineNumber, int indent) {
    if (startLineNumber > MAX_LINE_NUMBER || endLineNumber > MAX_LINE_NUMBER) {
      return;
    }
    final int index = _length;
    _setSparse(_startIndexes, index, startLineNumber);
    _setSparse(_endIndexes, index, endLineNumber);
    _length++;
    if (indent < 1000) {
      // 1:1: `this._indentOccurrences[indent] = (this._indentOccurrences[indent] || 0) + 1;`
      final int current =
          (indent < _indentOccurrences.length
                  ? _indentOccurrences[indent]
                  : null) ??
              0;
      _setSparse(_indentOccurrences, indent, current + 1);
    }
  }

  FoldingRegions toIndentRanges(ITextModelForIndentRanges model) {
    final int limit = _foldingRangesLimit.limit;
    if (_length <= limit) {
      _foldingRangesLimit.update(_length, false);

      // reverse and create arrays of the exact length
      final List<int> startIndexes = List<int>.filled(_length, 0);
      final List<int> endIndexes = List<int>.filled(_length, 0);
      for (int i = _length - 1, k = 0; i >= 0; i--, k++) {
        startIndexes[k] = _startIndexes[i]!;
        endIndexes[k] = _endIndexes[i]!;
      }
      return FoldingRegions(
          toUint32List(startIndexes), toUint32List(endIndexes));
    } else {
      _foldingRangesLimit.update(_length, limit);

      int entries = 0;
      int maxIndent = _indentOccurrences.length;
      for (int i = 0; i < _indentOccurrences.length; i++) {
        final int? n = _indentOccurrences[i];
        // 1:1: `if (n) {` (JS truthiness: holes/0 are falsy)
        if (n != null && n != 0) {
          if (n + entries > limit) {
            maxIndent = i;
            break;
          }
          entries += n;
        }
      }
      final int tabSize = model.getOptions().tabSize;
      // reverse and create arrays of the exact length
      final List<int> startIndexes = List<int>.filled(limit, 0);
      final List<int> endIndexes = List<int>.filled(limit, 0);
      for (int i = _length - 1, k = 0; i >= 0; i--) {
        final int startIndex = _startIndexes[i]!;
        final String lineContent = model.getLineContent(startIndex);
        final int indent = computeIndentLevel(lineContent, tabSize);
        // 1:1: `indent < maxIndent || (indent === maxIndent && entries++ < limit)`
        bool accept = indent < maxIndent;
        if (!accept && indent == maxIndent) {
          accept = entries < limit;
          entries++; // post-increment: compared first, then bumped
        }
        if (accept) {
          // 1:1: source writes into a `Uint32Array(limit)`; a typed-array
          // write past `length` is silently dropped by the JS engine, and the
          // surrounding FoldingRegions then sees the shorter buffer. Mirror
          // that exactly instead of throwing (Dart List would).
          if (k < startIndexes.length) {
            startIndexes[k] = startIndex;
            endIndexes[k] = _endIndexes[i]!;
          }
          k++;
        }
      }
      return FoldingRegions(
          toUint32List(startIndexes), toUint32List(endIndexes));
    }
  }
}

// ---------------------------------------------------------------------------
// 1:1: `interface PreviousRegion`
// ---------------------------------------------------------------------------

class PreviousRegion {
  PreviousRegion({required this.indent, required this.endAbove, required this.line});

  int indent; // indent or -2 if a marker
  int endAbove; // end line number for the region above
  int line; // start line of the region. Only used for marker regions.
}

/// 1:1: `const foldingRangesLimitDefault: FoldingLimitReporter`
final FoldingLimitReporter foldingRangesLimitDefault =
    _DefaultFoldingLimitReporter();

class _DefaultFoldingLimitReporter implements FoldingLimitReporter {
  @override
  int get limit => MAX_FOLDING_REGIONS_FOR_INDENT_DEFAULT;
  @override
  void update(int computed, Object? limit) {}
}

// ---------------------------------------------------------------------------
// 1:1: `export function computeRanges`
// ---------------------------------------------------------------------------

FoldingRegions computeRanges(
  ITextModelForIndentRanges model,
  bool offSide, [
  FoldingMarkers? markers,
  FoldingLimitReporter? foldingRangesLimit,
]) {
  final FoldingLimitReporter limitReporter =
      foldingRangesLimit ?? foldingRangesLimitDefault;
  final int tabSize = model.getOptions().tabSize;
  final RangesCollector result = RangesCollector(limitReporter);

  RegExp? pattern;
  RegExp? startPattern;
  RegExp? endPattern;
  if (markers != null) {
    // 1:1: `if (markers.start.flags === markers.end.flags) { pattern = new RegExp(`(${start.source})|(?:${end.source})`, start.flags) } else { startPattern = start; endPattern = end; }`
    // Dart RegExp exposes no `.flags`; mirror flag equality through the
    // bool-flag accessors Dart does provide.
    final bool sameFlags =
        markers.start.isMultiLine == markers.end.isMultiLine &&
            markers.start.isCaseSensitive == markers.end.isCaseSensitive;
    if (sameFlags) {
      pattern = RegExp(
        '(${markers.start.pattern})|(?:${markers.end.pattern})',
        multiLine: markers.start.isMultiLine,
        caseSensitive: markers.start.isCaseSensitive,
      );
    } else {
      startPattern = markers.start;
      endPattern = markers.end;
    }
  }

  final List<PreviousRegion> previousRegions = <PreviousRegion>[];
  final int sentinelLine = model.getLineCount() + 1;
  // sentinel, to make sure there's at least one entry
  previousRegions.add(PreviousRegion(indent: -1, endAbove: sentinelLine, line: sentinelLine));

  for (int line = model.getLineCount(); line > 0; line--) {
    final String lineContent = model.getLineContent(line);
    final int indent = computeIndentLevel(lineContent, tabSize);
    PreviousRegion previous = previousRegions[previousRegions.length - 1];
    if (indent == -1) {
      if (offSide) {
        // for offSide languages, empty lines are associated to the previous block
        // note: the next block is already written to the results, so this only
        // impacts the end position of the block before
        previous.endAbove = line;
      }
      continue; // only whitespace
    }
    bool isStartMatch = false;
    bool isEndMatch = false;
    final RegExp? localPattern = pattern;
    if (localPattern != null) {
      // 1:1: `pattern.lastIndex = 0;` — Dart RegExp is stateless for
      // firstMatch/hasMatch, so the reset has no Dart counterpart (no-op).
      final RegExpMatch? match = localPattern.firstMatch(lineContent);
      if (match != null) {
        isStartMatch = match.group(1) != null;
        isEndMatch = !isStartMatch;
      }
    } else {
      final RegExp? localStart = startPattern;
      if (localStart != null) {
        isStartMatch = localStart.hasMatch(lineContent);
      }
      final RegExp? localEnd = endPattern;
      if (!isStartMatch && localEnd != null) {
        isEndMatch = localEnd.hasMatch(lineContent);
      }
    }
    if (isStartMatch || isEndMatch) {
      // folding pattern match
      if (isStartMatch) {
        // start pattern match
        // discard all regions until the folding pattern
        int i = previousRegions.length - 1;
        while (i > 0 && previousRegions[i].indent != -2) {
          i--;
        }
        if (i > 0) {
          // 1:1: `previousRegions.length = i + 1;`
          previousRegions.removeRange(i + 1, previousRegions.length);
          previous = previousRegions[i];

          // new folding range from pattern, includes the end line
          result.insertFirst(line, previous.line, indent);
          previous.line = line;
          previous.indent = indent;
          previous.endAbove = line;
          continue;
        } else {
          // no end marker found, treat line as a regular line
        }
      } else {
        // end pattern match
        previousRegions.add(
            PreviousRegion(indent: -2, endAbove: line, line: line));
        continue;
      }
    }
    if (previous.indent > indent) {
      // discard all regions with larger indent
      do {
        previousRegions.removeLast();
        previous = previousRegions[previousRegions.length - 1];
      } while (previous.indent > indent);

      // new folding range
      final int endLineNumber = previous.endAbove - 1;
      if (endLineNumber - line >= 1) {
        // needs at east size 1
        result.insertFirst(line, endLineNumber, indent);
      }
    }
    if (previous.indent == indent) {
      previous.endAbove = line;
    } else {
      // previous.indent < indent
      // new region with a bigger indent
      previousRegions
          .add(PreviousRegion(indent: indent, endAbove: line, line: line));
    }
  }
  return result.toIndentRanges(model);
}
