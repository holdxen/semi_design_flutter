// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/suggest/browser/wordDistance.ts
// (80 lines). Translated 1:1. Do not refactor.
//
// Adaptations: `CompletionItem` is consumed structurally (label/kind), and the
// bracket-selection provider is injectable so the async chain can be replayed
// without a full editor model.
//   * The real `TextModel` is not nominally an `IBracketSelectionModel` (TS
//     typing is structural) and its `bracketPairs` part exposes the
//     `textModelBracketPairs.dart` `IFoundBracket` carrier, while
//     `bracketSelections.dart` declares its own narrow carriers. The default
//     provider therefore routes non-`IBracketSelectionModel` models through a
//     small adapter that forwards the same calls (`bracketPairs`,
//     `getLineFirstNonWhitespaceColumn`, `getLineLastNonWhitespaceColumn`).
// ---------------------------------------------------------------------------

import '../../../../base/common/arrays.dart'
    show binarySearch, isFalsyOrEmpty;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/position.dart' show IPosition, Position;
import '../../../common/core/range.dart' show IRange, Range;
import '../../../common/languages.dart' show CompletionItemKind;
import '../../smart_select/browser/bracket_selections.dart'
    show
        BracketSelectionRangeProvider,
        IBracketInfo,
        IBracketPairs,
        IBracketSelectionModel,
        IFoundBracket;
import '../../smart_select/browser/word_selections.dart' show SelectionRange;

/// 1:1: injectable `new BracketSelectionRangeProvider().provideSelectionRanges`.
typedef WordDistanceSelectionRangesProvider =
    Future<List<List<SelectionRange>>> Function(
        Object model, Position position);

/// 1:1: `export abstract class WordDistance`.
abstract class WordDistance {
  /// 1:1: `static readonly None = new class extends WordDistance { ... }`.
  static final WordDistance None = _WordDistanceNone();

  /// Test seam for the bracket provider (defaults to the real ported provider).
  static WordDistanceSelectionRangesProvider selectionRangesProvider =
      (Object model, Position position) =>
          BracketSelectionRangeProvider().provideSelectionRanges(
              model is IBracketSelectionModel
                  ? model
                  : _TextModelBracketSelectionModelAdapter(model),
              <Position>[position]);

  /// 1:1: `static async create(service, editor)`.
  static Future<WordDistance> create(Object service, Object editor) async {
    final dynamic e = editor;
    final dynamic opts = e.getOption(EditorOption.suggest);
    if (!opts.localityBonus) {
      return WordDistance.None;
    }

    if (!e.hasModel()) {
      return WordDistance.None;
    }

    final Object model = e.getModel() as Object;
    final Position position = e.getPosition() as Position;

    final dynamic s = service;
    final Object uri = (model as dynamic).uri as Object;
    if (!s.canComputeWordRanges(uri)) {
      return WordDistance.None;
    }

    final List<List<SelectionRange>> ranges =
        await selectionRangesProvider(model, position);
    if (ranges.isEmpty) {
      return WordDistance.None;
    }

    final Map<String, List<IRange>>? wordRanges =
        await s.computeWordRanges(uri, ranges[0][0].range) as Map<String, List<IRange>>?;
    if (wordRanges == null) {
      return WordDistance.None;
    }

    // remove current word
    final dynamic wordUntilPos =
        (model as dynamic).getWordUntilPosition(position);
    wordRanges.remove(wordUntilPos.word as String);

    return _ComputedWordDistance(
      editor: editor,
      position: position,
      ranges: ranges,
      wordRanges: wordRanges,
    );
  }

  /// 1:1: `abstract distance(anchor, suggestion)`.
  int distance(IPosition anchor, Object suggestion);
}

class _WordDistanceNone extends WordDistance {
  @override
  int distance(IPosition anchor, Object suggestion) => 0;
}

class _ComputedWordDistance extends WordDistance {
  _ComputedWordDistance({
    required this.editor,
    required this.position,
    required this.ranges,
    required this.wordRanges,
  });

  final Object editor;
  final Position position;
  final List<List<SelectionRange>> ranges;
  final Map<String, List<IRange>> wordRanges;

  @override
  int distance(IPosition anchor, Object suggestion) {
    final dynamic e = editor;
    if (!position.equals(e.getPosition() as IPosition)) {
      return 0;
    }
    final dynamic item = suggestion;
    if (item.kind == CompletionItemKind.Keyword) {
      return 2 << 20;
    }
    final String word = item.label is String
        ? item.label as String
        : item.label.label as String;
    final List<IRange>? wordLines = wordRanges[word];
    if (isFalsyOrEmpty(wordLines)) {
      return 2 << 20;
    }
    final int idx = binarySearch<IRange>(
        wordLines!, Range.fromPositions(anchor), Range.compareRangesUsingStarts);
    final int fallback = (~idx) - 1;
    final IRange bestWordRange = idx >= 0
        ? wordLines[idx]
        : wordLines[fallback < 0 ? 0 : fallback];
    final List<SelectionRange> positionRanges = ranges[0];
    int blockDistance = positionRanges.length;
    for (final SelectionRange range in positionRanges) {
      if (!Range.containsRangeStatic(range.range, bestWordRange)) {
        break;
      }
      blockDistance -= 1;
    }
    return blockDistance;
  }
}

// ---------------------------------------------------------------------------
// Dart-only structural adapters (see file header). They forward the exact
// members the real portered `TextModel` / bracket-pair part expose; no
// behaviour is added.
// ---------------------------------------------------------------------------

class _TextModelBracketSelectionModelAdapter implements IBracketSelectionModel {
  _TextModelBracketSelectionModelAdapter(this._model);

  final dynamic _model;

  @override
  IBracketPairs get bracketPairs =>
      _TextModelBracketPairsAdapter(_model.bracketPairs);

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) =>
      _model.getLineFirstNonWhitespaceColumn(lineNumber) as int;

  @override
  int getLineLastNonWhitespaceColumn(int lineNumber) =>
      _model.getLineLastNonWhitespaceColumn(lineNumber) as int;
}

class _TextModelBracketPairsAdapter implements IBracketPairs {
  _TextModelBracketPairsAdapter(this._pairs);

  final dynamic _pairs;

  @override
  IFoundBracket? findNextBracket(Position pos) =>
      _wrap(_pairs.findNextBracket(pos));

  @override
  IFoundBracket? findPrevBracket(Position pos) =>
      _wrap(_pairs.findPrevBracket(pos));

  IFoundBracket? _wrap(Object? found) {
    if (found == null) {
      return null;
    }
    final dynamic f = found;
    return _FoundBracketAdapter(f.range as Range, f.bracketInfo);
  }
}

class _FoundBracketAdapter implements IFoundBracket {
  _FoundBracketAdapter(this.range, this._info);

  @override
  final Range range;

  final dynamic _info;

  @override
  IBracketInfo get bracketInfo => _BracketInfoAdapter(_info);
}

class _BracketInfoAdapter implements IBracketInfo {
  _BracketInfoAdapter(this._info);

  final dynamic _info;

  @override
  bool get isOpeningBracket => _info.isOpeningBracket as bool;

  @override
  String get bracketText => _info.bracketText as String;

  @override
  List<IBracketInfo> getOpeningBrackets() => (_info.getOpeningBrackets()
          as List)
      .map<IBracketInfo>((Object? b) => _BracketInfoAdapter(b))
      .toList();
}

