// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/tokens/treeSitter/
// treeSitterTokenizationImpl.ts @bfbf12b (816 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `@vscode/tree-sitter-wasm` handles (`Tree` / `Query` / `QueryCapture` /
//     `SyntaxNode`) are erased carriers: `QueryCapture` / `ISyntaxNode` are
//     declared here (the `QueryCapture` interface lives in the unported
//     `editor/common/languages.ts`), and the tree/query are `dynamic` handles
//     supplied by `TreeSitterSyntaxTokenBackend`.
//   * `ITextModel` is the narrow `TextModelForTreeSitterTokenization` carrier
//     (the members this file reads) — a superset of the members that
//     `TokenStore` needs is provided by the adapter at the call site.
//   * `IObservable<readonly LineRange[]>` is the port's real observable type.
//   * `setTimeout0` comes from `base/common/platform.dart`.
//   * `StopWatch` is the real port (elapsed ms).
//   * TS private members are public where the replay test / backend needs to
//     observe them (Dart libraries cannot reach `_`-prefixed members).
// ---------------------------------------------------------------------------

import 'dart:typed_data' show Uint32List;

import '../../../../../base/common/errors.dart' show BugIndicatingError;
import '../../../../../base/common/event.dart' show Emitter, Event;
import '../../../../../base/common/lifecycle.dart' show Disposable;
import '../../../../../base/common/observable.dart'
    show IObservable, IObservableWithChange, IReader, IReaderWithStore, autorun;
import '../../../../../base/common/observable_internal/reactions/autorun.dart'
    show AutorunHandleChangesOpts, autorunHandleChanges;
import '../../../../../base/common/observableInternal/change_tracker.dart'
    show ChangeSummary, recordChanges;
import '../../../../../base/common/observableInternal/utils/run_on_change.dart'
    show runOnChange;
import '../../../../../base/common/platform.dart' show setTimeout0;
import '../../../../../base/common/stopwatch.dart' show StopWatch;
import '../../../../../base/common/types.dart' show isDefined;
import '../../../core/position.dart' show Position;
import '../../../core/range.dart' show Range;
import '../../../core/ranges/line_range.dart' show LineRange;
import '../../../services/treeSitter/tree_sitter_theme_service.dart'
    show ITreeSitterThemeServiceType;
import '../../../tokens/line_tokens.dart'
    show ILanguageIdCodec, LineTokens;
import '../../text_model_tokens.dart'
    show ITextModelForTokenModel, findLikelyRelevantLines;
import '../treeSitter/token_store.dart' show TokenStore, TokenUpdate, TokenQuality;
import '../treeSitter/tree_sitter_tree.dart'
    show TreeSitterTree, TreeSitterTreeModel, RangeChange, RangeWithOffsets;

/// 1:1: `QueryCapture` (from `editor/common/languages.ts`).
class QueryCapture {
  QueryCapture({
    required this.name,
    this.text,
    required this.node,
    required this.encodedLanguageId,
  });

  final String name;
  final String? text;
  final SyntaxNode node;
  final int encodedLanguageId;
}

/// 1:1: `SyntaxNode` — the subset of tree-sitter's node used here.
abstract class SyntaxNode {
  int get startIndex;
  int get endIndex;
  String get text;

  /// 1-based `{ lineNumber, column }` (already converted by `captureAtRange`).
  Position get startPosition;
  Position get endPosition;
}

/// 1:1: `QueryCapture` node carrier built by `captureAtRange`.
class CapturedSyntaxNode implements SyntaxNode {
  CapturedSyntaxNode({
    required this.startIndex,
    required this.endIndex,
    required this.text,
    required this.startPosition,
    required this.endPosition,
  });

  @override
  final int startIndex;
  @override
  final int endIndex;
  @override
  final String text;
  @override
  final Position startPosition;
  @override
  final Position endPosition;
}

/// 1:1: `EndOffsetToken` (`{ endOffset, metadata }`).
class EndOffsetToken {
  EndOffsetToken(this.endOffset, this.metadata);

  final int endOffset;
  int metadata;
}

/// 1:1: `EndOffsetAndScopes` (`{ endOffset, scopes, bracket?, encodedLanguageId }`).
class EndOffsetAndScopes {
  EndOffsetAndScopes({
    required this.endOffset,
    required this.scopes,
    this.bracket,
    required this.encodedLanguageId,
  });

  int endOffset;
  List<String> scopes;
  List<int>? bracket;
  int encodedLanguageId;
}

/// 1:1: `EndOffsetWithMeta extends EndOffsetAndScopes` (`metadata?`).
class EndOffsetWithMeta extends EndOffsetAndScopes {
  EndOffsetWithMeta({
    required super.endOffset,
    required super.scopes,
    super.bracket,
    required super.encodedLanguageId,
  });

  int? metadata;
}

/// 1:1: `TREESITTER_BASE_SCOPES`.
const Map<String, String> TREESITTER_BASE_SCOPES = <String, String>{
  'css': 'source.css',
  'typescript': 'source.ts',
  'ini': 'source.ini',
  'regex': 'source.regex',
};

/// 1:1: `const BRACKETS = /[\{\}\[\]\<\>\(\)]/g`.
final RegExp BRACKETS = RegExp(r'[\{\}\[\]\<\>\(\)]');

/// Narrow `ITextModel` carrier: the members this implementation reads
/// (a superset of `ITextModelForTokenModel`, which `findLikelyRelevantLines`
/// requires).
abstract class TextModelForTreeSitterTokenization
    implements ITextModelForTokenModel {
  int getValueLength();
  int getVersionId();
  int getLineMaxColumn(int lineNumber);
  String getEOL();
  int getOffsetAt(Position position);
  Position getPositionAt(int offset);
  String getValueInRange(Range range);
  Range getFullModelRange();
  bool isDisposed();
}

/// Adapter so one carrier instance satisfies the `TokenStore`
/// (`ITextModelForTokenStore`) reads while this file keeps its wider carrier.
class _TokenStoreModelAdapter {
  _TokenStoreModelAdapter(this._model);

  final TextModelForTreeSitterTokenization _model;

  int getValueLength() => _model.getValueLength();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
      'unexpected TokenStore model access: ${invocation.memberName}');
}

/// 1:1: `export class TreeSitterTokenizationImpl extends Disposable`.
class TreeSitterTokenizationImpl extends Disposable {
  TreeSitterTokenizationImpl(
    this._tree,
    this._highlightingQueries,
    this._languageIdCodec,
    this._visibleLineRanges,
    this._treeSitterThemeService,
  ) : super() {
    _encodedLanguageId =
        _languageIdCodec.encodeLanguageId(_treeLanguageId);

    register(runOnChange<void, void>(_treeSitterThemeService.onChange,
        (void value, void previous, List<void> deltas) => _updateTheme()));

    _tokenStore =
        register(TokenStore(_TokenStoreModelAdapter(_textModel) as dynamic));
    _accurateVersion = _textModel.getVersionId();
    _guessVersion = _textModel.getVersionId();
    _tokenStore.buildStore(createEmptyTokens(), TokenQuality.None);

    register(autorun((IReaderWithStore reader) {
      final List<LineRange> visibleLineRanges =
          _visibleLineRanges.read(reader);
      _parseAndTokenizeViewPort(visibleLineRanges);
    }));

    register(autorunHandleChanges<ChangeSummary>(
      AutorunHandleChangesOpts<ChangeSummary>(
        owner: this,
        debugName: null,
        debugReferenceFn: null,
        changeTracker: recordChanges(<String, IObservableWithChange<Object?, Object?>>{
          'tree': _tree.tree as IObservableWithChange<Object?, Object?>,
        }),
      ),
      (IReader reader, ChangeSummary ctx) {
        final Object? firstChange =
            ctx.changes.isEmpty ? null : ctx.changes.first.change;
        if (ctx.changes.length > 1) {
          throw BugIndicatingError(
              'The tree changed twice in one transaction. This is currently not supported and should not happen.');
        }

        if (firstChange == null) {
          final Object? treeValue = ctx['tree'];
          if (treeValue != null) {
            _firstTreeUpdate(
                _tree.treeLastParsedVersion.read(reader));
          }
        } else {
          final dynamic changeEvent = firstChange;
          if (hasTokens()) {
            // Mark the range for refresh immediately
            for (final dynamic range in changeEvent.ranges as List<Object?>) {
              _markForRefresh(range.newRange as Range);
            }
          }

          // First time we see a tree we need to build a token store.
          if (!hasTokens()) {
            _firstTreeUpdate(changeEvent.versionId as int);
          } else {
            _handleTreeUpdate(
                (changeEvent.ranges as List<Object?>).cast<RangeChange>(),
                changeEvent.versionId as int);
          }
        }
      },
    ));
  }

  /// Truth-replay constructor: skips the observable/autorun wiring and relies
  /// on the `install*` seams below instead. Not part of the TS source.
  TreeSitterTokenizationImpl.forReplay() : super();

  late final TreeSitterTreeModel _tree;
  late final dynamic _highlightingQueries;
  late final ILanguageIdCodec _languageIdCodec;
  late final IObservable<List<LineRange>> _visibleLineRanges;
  late final ITreeSitterThemeServiceType _treeSitterThemeService;

  late TokenStore _tokenStore;
  late int _accurateVersion;
  late int _guessVersion;
  late int _encodedLanguageId;

  // --- truth-replay seams (not part of the TS source) ----------------------

  /// Replaces the tree model standing behind the `ITextModel` reads.
  void installTextModel(TextModelForTreeSitterTokenization model) {
    _replayTextModel = model;
  }

  /// Replaces the token store.
  void installTokenStore(TokenStore store) {
    _tokenStore = store;
  }

  /// Sets the accurate/guess versions used by `hasTokens`.
  void installVersions(int guessVersion, int accurateVersion) {
    _guessVersion = guessVersion;
    _accurateVersion = accurateVersion;
  }

  /// Sets the encoded language id used by the empty-token helpers.
  void installEncodedLanguageId(int encodedLanguageId) {
    _encodedLanguageId = encodedLanguageId;
  }

  /// Overrides the theme service's `findMetadata` result.
  void installThemeMetadata(int metadata) {
    _replayThemeMetadata = metadata;
  }

  /// Makes `captureAtRange` return the given captures.
  void installCaptures(List<QueryCapture> captures) {
    _replayCaptures = captures;
  }

  /// Controls whether `_createTokensFromCaptures` sees a tree.
  void installTreeForCreateTokens({required bool hasTree}) {
    _replayHasTree = hasTree;
  }

  TextModelForTreeSitterTokenization? _replayTextModel;
  int? _replayThemeMetadata;
  List<QueryCapture>? _replayCaptures;
  bool? _replayHasTree;

  late final Emitter<Map<String, Object?>> _onDidChangeTokens =
      register(Emitter<Map<String, Object?>>());

  /// 1:1: `public readonly onDidChangeTokens`.
  Event<Map<String, Object?>> get onDidChangeTokens =>
      _onDidChangeTokens.event;

  late final Emitter<void> _onDidCompleteBackgroundTokenization =
      register(Emitter<void>());

  /// 1:1: `public readonly onDidChangeBackgroundTokenization`.
  Event<void> get onDidChangeBackgroundTokenization =>
      _onDidCompleteBackgroundTokenization.event;

  /// 1:1: `private get _textModel()` → `this._tree.textModel`.
  TextModelForTreeSitterTokenization get _textModel =>
      _replayTextModel ??
      (_tree as dynamic).textModel as TextModelForTreeSitterTokenization;

  /// 1:1: `this._tree.languageId`.
  String get _treeLanguageId =>
      _replayTextModel != null ? (_replayLanguageId ?? 'typescript') : _tree.languageId;

  String? _replayLanguageId;

  /// 1:1: `handleContentChanged(e)`.
  void handleContentChanged(dynamic e) {
    _guessVersion = e.versionId as int;
    for (final dynamic change in e.changes) {
      if ((change.text as String).length > (change.rangeLength as int)) {
        // If possible, use the token before the change as the starting point
        // for the new token. This is more likely to let the new text be the
        // correct color as typing is usually at the end of the token.
        final int offset = (change.rangeOffset as int) > 0
            ? (change.rangeOffset as int) - 1
            : change.rangeOffset as int;
        final TokenUpdate? oldToken = _tokenStore.getTokenAt(offset);
        late final TokenUpdate newToken;
        if (oldToken != null) {
          // Insert. Just grow the token at this position to include the insert.
          newToken = TokenUpdate(
            oldToken.startOffsetInclusive,
            oldToken.length +
                (change.text as String).length -
                (change.rangeLength as int),
            oldToken.token,
          );
          // Also mark tokens that are in the range of the change as needing a
          // refresh.
          _tokenStore.markForRefresh(
              offset,
              (change.rangeOffset as int) +
                  ((change.text as String).length >
                          (change.rangeLength as int)
                      ? (change.text as String).length
                      : change.rangeLength as int));
        } else {
          // The document got larger and the change is at the end of the
          // document.
          newToken = TokenUpdate(
              offset, (change.text as String).length, 0);
        }
        _tokenStore.update(
            oldToken?.length ?? 0, <TokenUpdate>[newToken],
            TokenQuality.EditGuess);
      } else if ((change.text as String).length <
          (change.rangeLength as int)) {
        // Delete. Delete the tokens at the corresponding range.
        final int deletedCharCount =
            (change.rangeLength as int) - (change.text as String).length;
        _tokenStore.delete(deletedCharCount, change.rangeOffset as int);
      }
    }
  }

  /// 1:1: `getLineTokens(lineNumber)`.
  LineTokens getLineTokens(int lineNumber) {
    final String content = _textModel.getLineContent(lineNumber);
    final List<int> rawTokens = getTokens(lineNumber);
    return LineTokens(
        Uint32List.fromList(rawTokens), content, _languageIdCodec);
  }

  /// 1:1: `_createEmptyTokens()`.
  List<TokenUpdate> createEmptyTokens() {
    final int emptyToken = _emptyToken();
    final int modelEndOffset = _textModel.getValueLength();
    return <TokenUpdate>[
      _emptyTokensForOffsetAndLength(0, modelEndOffset, emptyToken),
    ];
  }

  /// 1:1: `_emptyToken()` (public for replay parity).
  int emptyToken() => _emptyToken();

  int _emptyToken() =>
      _replayThemeMetadata ??
      _treeSitterThemeService.findMetadata(
          <String>[], _encodedLanguageId, false, null);

  /// 1:1: `_emptyTokensForOffsetAndLength(offset, length, emptyToken)`
  /// (public for replay parity).
  TokenUpdate emptyTokensForOffsetAndLength(
          int offset, int length, int emptyToken) =>
      _emptyTokensForOffsetAndLength(offset, length, emptyToken);

  TokenUpdate _emptyTokensForOffsetAndLength(
          int offset, int length, int emptyToken) =>
      TokenUpdate(0, offset + length, emptyToken);

  /// 1:1: `hasAccurateTokensForLine(lineNumber)`.
  bool hasAccurateTokensForLine(int lineNumber) => hasTokens(Range(lineNumber,
      1, lineNumber, _textModel.getLineMaxColumn(lineNumber)));

  /// 1:1: `tokenizeLinesAt(lineNumber, lines)`.
  List<LineTokens>? tokenizeLinesAt(int lineNumber, List<String> lines) {
    final List<List<int>>? rawLineTokens =
        _guessTokensForLinesContent(lineNumber, lines);
    if (rawLineTokens == null) {
      return null;
    }
    final List<LineTokens> lineTokens = <LineTokens>[];
    for (int i = 0; i < rawLineTokens.length; i++) {
      lineTokens.add(LineTokens(
          Uint32List.fromList(rawLineTokens[i]),
          lines[i],
          _languageIdCodec));
    }
    return lineTokens;
  }

  /// 1:1: `_rangeHasTokens(range, minimumTokenQuality)`.
  bool _rangeHasTokens(Range range, int minimumTokenQuality) =>
      _tokenStore.rangeHasTokens(
          _textModel.getOffsetAt(range.getStartPosition()),
          _textModel.getOffsetAt(range.getEndPosition()),
          minimumTokenQuality);

  /// 1:1: `hasTokens(accurateForRange?)`.
  bool hasTokens([Range? accurateForRange]) {
    if (accurateForRange == null ||
        (_guessVersion == _accurateVersion)) {
      return true;
    }
    return !_tokenStore.rangeNeedsRefresh(
        _textModel.getOffsetAt(accurateForRange.getStartPosition()),
        _textModel.getOffsetAt(accurateForRange.getEndPosition()));
  }

  /// 1:1: `getTokens(line)`.
  List<int> getTokens(int line) {
    final int lineStartOffset = _textModel.getOffsetAt(
        Position(line, 1));
    final int lineEndOffset = _textModel.getOffsetAt(
        Position(line, _textModel.getLineLength(line) + 1));
    final List<TokenUpdate> lineTokens =
        _tokenStore.getTokensInRange(lineStartOffset, lineEndOffset);
    final List<int> result = List<int>.filled(lineTokens.length * 2, 0);
    for (int i = 0; i < lineTokens.length; i++) {
      result[i * 2] =
          lineTokens[i].startOffsetInclusive - lineStartOffset +
              lineTokens[i].length;
      result[i * 2 + 1] = lineTokens[i].token;
    }
    return result;
  }

  /// 1:1: `getTokensInRange(range, rangeStartOffset, rangeEndOffset, captures?)`.
  List<TokenUpdate>? getTokensInRange(Range range, int rangeStartOffset,
      int rangeEndOffset, [List<QueryCapture>? captures]) {
    final Object? tokens = captures != null
        ? _tokenizeCapturesWithMetadata(
            captures, rangeStartOffset, rangeEndOffset)
        : _tokenize(range, rangeStartOffset, rangeEndOffset);
    if (tokens != null) {
      final List<EndOffsetToken> endOffsetsAndMetadata =
          (tokens as dynamic).endOffsetsAndMetadata
              as List<EndOffsetToken>;
      return _rangeTokensAsUpdates(rangeStartOffset, endOffsetsAndMetadata);
    }
    return null;
  }

  /// 1:1: `_updateTokensInStore(version, updates, tokenQuality)`.
  void _updateTokensInStore(
    int version,
    List<({int? oldRangeLength, List<TokenUpdate> newTokens})> updates,
    int tokenQuality,
  ) {
    _accurateVersion = version;
    for (final ({int? oldRangeLength, List<TokenUpdate> newTokens}) update
        in updates) {
      final TokenUpdate? lastToken = update.newTokens.isNotEmpty
          ? update.newTokens[update.newTokens.length - 1]
          : null;
      late final int oldRangeLength;
      if (lastToken != null && (_guessVersion >= version)) {
        oldRangeLength = lastToken.startOffsetInclusive +
            lastToken.length -
            update.newTokens[0].startOffsetInclusive;
      } else if (update.oldRangeLength != null) {
        oldRangeLength = update.oldRangeLength!;
      } else {
        oldRangeLength = 0;
      }
      _tokenStore.update(oldRangeLength, update.newTokens, tokenQuality);
    }
  }

  /// 1:1: `_markForRefresh(range)`.
  void _markForRefresh(Range range) {
    _tokenStore.markForRefresh(
        _textModel.getOffsetAt(range.getStartPosition()),
        _textModel.getOffsetAt(range.getEndPosition()));
  }

  /// 1:1: `_getNeedsRefresh()`.
  List<({Range range, int startOffset, int endOffset})>
      _getNeedsRefresh() {
    final List<Map<String, int>>? needsRefreshOffsetRanges =
        _tokenStore.getNeedsRefresh();
    if (needsRefreshOffsetRanges == null) {
      return <({Range range, int startOffset, int endOffset})>[];
    }
    return needsRefreshOffsetRanges
        .map((Map<String, int> range) => (
              range: Range.fromPositions(
                  _textModel.getPositionAt(range['startOffset']!),
                  end: _textModel.getPositionAt(range['endOffset']!)),
              startOffset: range['startOffset']!,
              endOffset: range['endOffset']!,
            ))
        .toList();
  }

  /// 1:1: `_parseAndTokenizeViewPort(lineRanges)`.
  void _parseAndTokenizeViewPort(List<LineRange> lineRanges) {
    final List<Range> viewportRanges = lineRanges
        .map((LineRange r) => r.toInclusiveRange())
        .where(isDefined)
        .cast<Range>()
        .toList();
    for (final Range range in viewportRanges) {
      final int startOffsetOfRangeInDocument =
          _textModel.getOffsetAt(range.getStartPosition());
      final int endOffsetOfRangeInDocument =
          _textModel.getOffsetAt(range.getEndPosition());
      final int version = _textModel.getVersionId();
      if (_rangeHasTokens(range, TokenQuality.ViewportGuess)) {
        continue;
      }
      final String content = _textModel.getValueInRange(range);
      final List<TokenUpdate>? tokenUpdates = _forceParseAndTokenizeContent(
        range,
        startOffsetOfRangeInDocument,
        endOffsetOfRangeInDocument,
        content,
        true,
      );
      if (tokenUpdates == null ||
          _rangeHasTokens(range, TokenQuality.ViewportGuess)) {
        continue;
      }
      if (tokenUpdates.isEmpty) {
        continue;
      }
      final TokenUpdate lastToken =
          tokenUpdates[tokenUpdates.length - 1];
      final int oldRangeLength = lastToken.startOffsetInclusive +
          lastToken.length -
          tokenUpdates[0].startOffsetInclusive;
      _updateTokensInStore(
          version,
          <({int? oldRangeLength, List<TokenUpdate> newTokens})>[
            (oldRangeLength: oldRangeLength, newTokens: tokenUpdates),
          ],
          TokenQuality.ViewportGuess);
      _onDidChangeTokens.fire(<String, Object?>{
        'changes': <String, Object?>{
          'semanticTokensApplied': false,
          'ranges': <Object?>[
            <String, Object?>{
              'fromLineNumber': range.startLineNumber,
              'toLineNumber': range.endLineNumber,
            },
          ],
        },
      });
    }
  }

  /// 1:1: `_guessTokensForLinesContent(lineNumber, lines)`.
  List<List<int>>? _guessTokensForLinesContent(
      int lineNumber, List<String> lines) {
    if (lines.isEmpty) {
      return null;
    }
    final String lineContent = lines.join(_textModel.getEOL());
    final Range range = Range(
        1, 1, lineNumber + lines.length, lines[lines.length - 1].length + 1);
    final int startOffset =
        _textModel.getOffsetAt(Position(lineNumber, 1));
    final List<EndOffsetToken>? tokens = _forceParseAndTokenizeContent(
      range,
      startOffset,
      startOffset + lineContent.length,
      lineContent,
      false,
    );
    if (tokens == null) {
      return null;
    }
    final List<List<int>> tokensByLine =
        List<List<int>>.generate(lines.length, (_) => <int>[]);
    int tokensIndex = 0;
    int tokenStartOffset = 0;
    int lineStartOffset = 0;
    for (int i = 0; i < lines.length; i++) {
      final List<EndOffsetToken> tokensForLine = <EndOffsetToken>[];
      bool moveToNextLine = false;
      for (int j = tokensIndex;
          !moveToNextLine && (j < tokens.length);
          j++) {
        final EndOffsetToken token = tokens[j];
        final int lineAdjustedEndOffset =
            token.endOffset - lineStartOffset;
        final int lineAdjustedStartOffset =
            tokenStartOffset - lineStartOffset;
        if (lineAdjustedEndOffset <= lines[i].length) {
          tokensForLine.add(EndOffsetToken(
              lineAdjustedEndOffset, token.metadata));
          tokensIndex++;
        } else if (lineAdjustedStartOffset < lines[i].length) {
          final EndOffsetToken partialToken =
              EndOffsetToken(lines[i].length, token.metadata);
          tokensForLine.add(partialToken);
          moveToNextLine = true;
        } else {
          moveToNextLine = true;
        }
        tokenStartOffset = token.endOffset;
      }

      tokensByLine[i] = _endOffsetTokensToUint32Array(tokensForLine);
      lineStartOffset += lines[i].length + _textModel.getEOL().length;
    }

    return tokensByLine;
  }

  /// 1:1: `_forceParseAndTokenizeContent(..., asUpdate: true)`.
  List<TokenUpdate>? forceParseAndTokenizeContentAsUpdate(
          Range range,
          int startOffsetOfRangeInDocument,
          int endOffsetOfRangeInDocument,
          String content) =>
      _forceParseAndTokenizeContent(range, startOffsetOfRangeInDocument,
          endOffsetOfRangeInDocument, content, true);

  /// 1:1: `_forceParseAndTokenizeContent(..., asUpdate: false)`.
  List<EndOffsetToken>? forceParseAndTokenizeContentAsTokens(
          Range range,
          int startOffsetOfRangeInDocument,
          int endOffsetOfRangeInDocument,
          String content) =>
      _forceParseAndTokenizeContent(range, startOffsetOfRangeInDocument,
          endOffsetOfRangeInDocument, content, false);

  /// 1:1: `_forceParseAndTokenizeContent(range, ..., asUpdate)` (overloads
  /// collapsed; the two typed wrappers above preserve the source shapes).
  dynamic _forceParseAndTokenizeContent(
    Range range,
    int startOffsetOfRangeInDocument,
    int endOffsetOfRangeInDocument,
    String content,
    bool asUpdate,
  ) {
    final List<String> likelyRelevantLines =
        findLikelyRelevantLines(_textModel, range.startLineNumber)
            .likelyRelevantLines;
    final String likelyRelevantPrefix =
        likelyRelevantLines.join(_textModel.getEOL());

    final TreeSitterTree? tree =
        _tree.createParsedTreeSync('$likelyRelevantPrefix$content');
    if (tree == null) {
      return null;
    }

    final Range treeRange = Range(
        1,
        1,
        range.endLineNumber - range.startLineNumber + 1 +
            likelyRelevantLines.length,
        range.endColumn);
    final List<QueryCapture> captures = captureAtRange(treeRange);
    final Object? tokens = _tokenizeCapturesWithMetadata(
        captures,
        likelyRelevantPrefix.length,
        endOffsetOfRangeInDocument -
            startOffsetOfRangeInDocument +
            likelyRelevantPrefix.length);
    tree.delete();

    if (tokens == null) {
      return null;
    }

    if (asUpdate) {
      return _rangeTokensAsUpdates(
          startOffsetOfRangeInDocument,
          (tokens as dynamic).endOffsetsAndMetadata
              as List<EndOffsetToken>,
          likelyRelevantPrefix.length);
    } else {
      return (tokens as dynamic).endOffsetsAndMetadata
          as List<EndOffsetToken>;
    }
  }

  /// 1:1: `_firstTreeUpdate(versionId)`.
  void _firstTreeUpdate(int versionId) {
    _setViewPortTokens(versionId);
  }

  /// 1:1: `_setViewPortTokens(versionId)`.
  void _setViewPortTokens(int versionId) {
    final List<RangeChange> rangeChanges = (_visibleLineRanges.get())
        .map<RangeChange?>((LineRange lineRange) {
      final Range? range = lineRange.toInclusiveRange();
      if (range == null) {
        return null;
      }
      final int newRangeStartOffset =
          _textModel.getOffsetAt(range.getStartPosition());
      final int newRangeEndOffset =
          _textModel.getOffsetAt(range.getEndPosition());
      return RangeChange(range, newRangeStartOffset, newRangeEndOffset);
    }).where(isDefined).cast<RangeChange>().toList();

    _handleTreeUpdate(rangeChanges, versionId);
  }

  /// 1:1: `_handleTreeUpdate(ranges, versionId)`. Do not await.
  Future<void> _handleTreeUpdate(
      List<RangeChange> ranges, int versionId) {
    final List<RangeWithOffsets> rangeChanges = <RangeWithOffsets>[];
    const int chunkSize = 1000;

    for (int i = 0; i < ranges.length; i++) {
      final int rangeLinesLength = ranges[i].newRange.endLineNumber -
          ranges[i].newRange.startLineNumber;
      if (rangeLinesLength > chunkSize) {
        // Split the range into chunks to avoid long operations
        final int fullRangeEndLineNumber =
            ranges[i].newRange.endLineNumber;
        int chunkLineStart = ranges[i].newRange.startLineNumber;
        int chunkColumnStart = ranges[i].newRange.startColumn;
        int chunkLineEnd = chunkLineStart + chunkSize;
        do {
          final Position chunkStartingPosition =
              Position(chunkLineStart, chunkColumnStart);
          final int chunkEndColumn =
              ((chunkLineEnd == ranges[i].newRange.endLineNumber)
                  ? ranges[i].newRange.endColumn
                  : _textModel.getLineMaxColumn(chunkLineEnd));
          final Position chunkEndPosition =
              Position(chunkLineEnd, chunkEndColumn);
          final Range chunkRange = Range.fromPositions(
              chunkStartingPosition, end: chunkEndPosition);

          rangeChanges.add(RangeWithOffsets(
            chunkRange,
            _textModel.getOffsetAt(chunkRange.getStartPosition()),
            _textModel.getOffsetAt(chunkRange.getEndPosition()),
          ));

          chunkLineStart = chunkLineEnd + 1;
          chunkColumnStart = 1;
          if (chunkLineEnd < fullRangeEndLineNumber &&
              chunkLineEnd + chunkSize > fullRangeEndLineNumber) {
            chunkLineEnd = fullRangeEndLineNumber;
          } else {
            chunkLineEnd = chunkLineEnd + chunkSize;
          }
        } while (chunkLineEnd <= fullRangeEndLineNumber);
      } else {
        // Check that the previous range doesn't overlap
        if ((i == 0) ||
            (rangeChanges[i - 1].endOffset <
                ranges[i].newRangeStartOffset)) {
          rangeChanges.add(RangeWithOffsets(
            ranges[i].newRange,
            ranges[i].newRangeStartOffset,
            ranges[i].newRangeEndOffset,
          ));
        } else if (rangeChanges[i - 1].endOffset <
            ranges[i].newRangeEndOffset) {
          // clip the range to the previous range
          final Position startPosition = _textModel
              .getPositionAt(rangeChanges[i - 1].endOffset + 1);
          final Range range = Range(
              startPosition.lineNumber,
              startPosition.column,
              ranges[i].newRange.endLineNumber,
              ranges[i].newRange.endColumn);
          rangeChanges.add(RangeWithOffsets(
            range,
            rangeChanges[i - 1].endOffset + 1,
            ranges[i].newRangeEndOffset,
          ));
        }
      }
    }

    // Get the captures immediately while the text model is correct
    final List<List<QueryCapture>> captures = rangeChanges
        .map((RangeWithOffsets range) => _getCaptures(range.range))
        .toList();
    // Don't block
    return _updateTreeForRanges(rangeChanges, versionId, captures)
        .then((_) {
      if (!_textModel.isDisposed() &&
          (_tree.treeLastParsedVersion.get() ==
              _textModel.getVersionId())) {
        _refreshNeedsRefresh(versionId);
      }
    });
  }

  /// 1:1: `_updateTreeForRanges(rangeChanges, versionId, captures)`.
  Future<void> _updateTreeForRanges(
    List<RangeWithOffsets> rangeChanges,
    int versionId,
    List<List<QueryCapture>> captures,
  ) async {
    for (int i = 0; i < rangeChanges.length; i++) {
      if (!_textModel.isDisposed() &&
          versionId != _textModel.getVersionId()) {
        // Our captures have become invalid and we need to re-capture
        break;
      }
      final List<QueryCapture> capture = captures[i];
      final RangeWithOffsets range = rangeChanges[i];

      final List<TokenUpdate>? updates = getTokensInRange(
          range.range, range.startOffset, range.endOffset, capture);
      final List<TokenUpdate> newTokens =
          updates ?? <TokenUpdate>[];
      _updateTokensInStore(
        versionId,
        <({int? oldRangeLength, List<TokenUpdate> newTokens})>[
          (oldRangeLength: null, newTokens: newTokens),
        ],
        TokenQuality.Accurate,
      );
      _onDidChangeTokens.fire(<String, Object?>{
        'changes': <String, Object?>{
          'semanticTokensApplied': false,
          'ranges': <Object?>[
            <String, Object?>{
              'fromLineNumber':
                  range.range.getStartPosition().lineNumber,
              'toLineNumber': range.range.getEndPosition().lineNumber,
            },
          ],
        },
      });
      await Future<void>.delayed(Duration.zero).then((_) {});
      setTimeout0(() {});
    }
    _onDidCompleteBackgroundTokenization.fire(null);
  }

  /// 1:1: `_refreshNeedsRefresh(versionId)`.
  void _refreshNeedsRefresh(int versionId) {
    final List<({Range range, int startOffset, int endOffset})>
        rangesToRefresh = _getNeedsRefresh();
    if (rangesToRefresh.isEmpty) {
      return;
    }
    final List<RangeChange> rangeChanges =
        <RangeChange>[];
    for (int i = 0; i < rangesToRefresh.length; i++) {
      final ({Range range, int startOffset, int endOffset}) range =
          rangesToRefresh[i];
      rangeChanges.add(RangeChange(
          range.range, range.startOffset, range.endOffset));
    }

    _handleTreeUpdate(rangeChanges, versionId);
  }

  /// 1:1: `_rangeTokensAsUpdates(rangeOffset, endOffsetToken,
  /// startingOffsetInArray?)` (public for replay parity).
  List<TokenUpdate> rangeTokensAsUpdates(
    int rangeOffset,
    List<EndOffsetToken> endOffsetToken, [
    int? startingOffsetInArray,
  ]) =>
      _rangeTokensAsUpdates(
          rangeOffset, endOffsetToken, startingOffsetInArray);

  List<TokenUpdate> _rangeTokensAsUpdates(
    int rangeOffset,
    List<EndOffsetToken> endOffsetToken, [
    int? startingOffsetInArray,
  ]) {
    final List<TokenUpdate> updates = <TokenUpdate>[];
    int lastEnd = 0;
    for (final EndOffsetToken token in endOffsetToken) {
      if (token.endOffset <= lastEnd ||
          (startingOffsetInArray != null &&
              (token.endOffset < startingOffsetInArray))) {
        continue;
      }
      late final TokenUpdate tokenUpdate;
      if (startingOffsetInArray != null &&
          (lastEnd < startingOffsetInArray)) {
        tokenUpdate = TokenUpdate(
          rangeOffset + startingOffsetInArray,
          token.endOffset - startingOffsetInArray,
          token.metadata,
        );
      } else {
        tokenUpdate = TokenUpdate(
          rangeOffset + lastEnd,
          token.endOffset - lastEnd,
          token.metadata,
        );
      }
      updates.add(tokenUpdate);
      lastEnd = token.endOffset;
    }
    return updates;
  }

  /// 1:1: `_updateTheme()`.
  void _updateTheme() {
    final Range modelRange = _textModel.getFullModelRange();
    _markForRefresh(modelRange);
    final List<LineRange> visible = _visibleLineRanges.get();
    _parseAndTokenizeViewPort(visible);
  }

  /// 1:1: `captureAtPosition(lineNumber, column)`.
  List<QueryCapture> captureAtPosition(int lineNumber, int column) =>
      captureAtRangeWithInjections(
          Range(lineNumber, column, lineNumber, column + 1));

  /// 1:1: `captureAtRangeTree(range)`.
  List<QueryCapture> captureAtRangeTree(Range range) =>
      captureAtRangeWithInjections(range);

  /// 1:1: `captureAtRange(range)`.
  List<QueryCapture> captureAtRange(Range range) {
    final List<QueryCapture>? replay = _replayCaptures;
    if (replay != null) {
      return List<QueryCapture>.of(replay);
    }
    final Object? tree = _tree.tree.get();
    if (tree == null) {
      return <QueryCapture>[];
    }
    // Tree sitter row is 0 based, column is 0 based
    final Iterable<dynamic> rawCaptures =
        _highlightingQueries.captures(
      (tree as dynamic).rootNode,
      <String, Object?>{
        'startPosition': <String, int>{
          'row': range.startLineNumber - 1,
          'column': range.startColumn - 1,
        },
        'endPosition': <String, int>{
          'row': range.endLineNumber - 1,
          'column': range.endColumn - 1,
        },
      },
    ) as Iterable<dynamic>;
    return rawCaptures.map((dynamic capture) {
      final dynamic node = capture.node;
      return QueryCapture(
        name: capture.name as String,
        text: node.text as String?,
        node: CapturedSyntaxNode(
          startIndex: node.startIndex as int,
          endIndex: node.endIndex as int,
          text: node.text as String,
          startPosition: Position(
              (node.startPosition.row as int) + 1,
              (node.startPosition.column as int) + 1),
          endPosition: Position(
              (node.endPosition.row as int) + 1,
              (node.endPosition.column as int) + 1),
        ),
        encodedLanguageId: _encodedLanguageId,
      );
    }).toList();
  }

  /// 1:1: `captureAtRangeWithInjections(range)`.
  List<QueryCapture> captureAtRangeWithInjections(
      Range range) {
    final List<QueryCapture> captures = captureAtRange(range);
    for (int i = 0; i < captures.length; i++) {
      final QueryCapture capture = captures[i];

      final int capStartLine = capture.node.startPosition.lineNumber;
      final int capEndLine = capture.node.endPosition.lineNumber;
      final int capStartColumn = capture.node.startPosition.column;
      final int capEndColumn = capture.node.endPosition.column;

      final int startLine = ((capStartLine > range.startLineNumber) &&
              (capStartLine < range.endLineNumber))
          ? capStartLine
          : range.startLineNumber;
      final int endLine = ((capEndLine > range.startLineNumber) &&
              (capEndLine < range.endLineNumber))
          ? capEndLine
          : range.endLineNumber;
      final int startColumn = (capStartLine == range.startLineNumber)
          ? (capStartColumn < range.startColumn
              ? range.startColumn
              : capStartColumn)
          : (capStartLine < range.startLineNumber
              ? range.startColumn
              : capStartColumn);
      final int endColumn = (capEndLine == range.endLineNumber)
          ? (capEndColumn > range.endColumn
              ? range.endColumn
              : capEndColumn)
          : (capEndLine > range.endLineNumber
              ? range.endColumn
              : capEndColumn);
      final Range injectionRange =
          Range(startLine, startColumn, endLine, endColumn);

      final List<QueryCapture>? injection =
          _getInjectionCaptures(capture, injectionRange);
      if (injection != null && injection.isNotEmpty) {
        captures.insertAll(i + 1, injection);
        i += injection.length;
      }
    }
    return captures;
  }

  /// 1:1: `tokenizeEncoded(lineNumber)`.
  void tokenizeEncoded(int lineNumber) {
    final ({List<EndOffsetToken> result, int captureTime, int metadataTime, int versionId})?
        tokens = _tokenizeEncoded(lineNumber);
    if (tokens == null) {
      return;
    }
    final List<TokenUpdate> updates = _rangeTokensAsUpdates(
        _textModel.getOffsetAt(Position(lineNumber, 1)), tokens.result);
    if (tokens.versionId == _textModel.getVersionId()) {
      _updateTokensInStore(
        tokens.versionId,
        <({int? oldRangeLength, List<TokenUpdate> newTokens})>[
          (
            oldRangeLength: _textModel.getLineLength(lineNumber),
            newTokens: updates,
          ),
        ],
        TokenQuality.Accurate,
      );
    }
  }

  /// 1:1: `tokenizeEncodedInstrumented(lineNumber)`.
  ({List<int> result, int captureTime, int metadataTime})?
      tokenizeEncodedInstrumented(int lineNumber) {
    final ({List<EndOffsetToken> result, int captureTime, int metadataTime, int versionId})?
        tokens = _tokenizeEncoded(lineNumber);
    if (tokens == null) {
      return null;
    }
    return (
      result: _endOffsetTokensToUint32Array(tokens.result),
      captureTime: tokens.captureTime,
      metadataTime: tokens.metadataTime,
    );
  }

  /// 1:1: `_getCaptures(range)`.
  List<QueryCapture> _getCaptures(Range range) =>
      captureAtRangeWithInjections(range);

  /// 1:1: `_tokenize(range, rangeStartOffset, rangeEndOffset)`.
  ({List<EndOffsetToken> endOffsetsAndMetadata, int versionId, int captureTime, int metadataTime})?
      _tokenize(Range range, int rangeStartOffset,
          int rangeEndOffset) {
    final List<QueryCapture> captures = _getCaptures(range);
    final ({List<EndOffsetToken> endOffsetsAndMetadata, int captureTime, int metadataTime})?
        result = _tokenizeCapturesWithMetadata(
            captures, rangeStartOffset, rangeEndOffset);
    if (result == null) {
      return null;
    }
    return (
      endOffsetsAndMetadata: result.endOffsetsAndMetadata,
      versionId: _tree.treeLastParsedVersion.get(),
      captureTime: result.captureTime,
      metadataTime: result.metadataTime,
    );
  }

  /// 1:1: `_createTokensFromCaptures(captures, rangeStartOffset,
  /// rangeEndOffset)` (public for replay parity).
  ({List<EndOffsetAndScopes> endOffsets, int captureTime})?
      createTokensFromCaptures(List<QueryCapture> captures,
              int rangeStartOffset, int rangeEndOffset) =>
          _createTokensFromCaptures(captures, rangeStartOffset, rangeEndOffset);

  ({List<EndOffsetAndScopes> endOffsets, int captureTime})?
      _createTokensFromCaptures(List<QueryCapture> captures,
          int rangeStartOffset, int rangeEndOffset) {
    final Object? tree = _replayHasTree != null
        ? (_replayHasTree! ? Object() : null)
        : _tree.tree.get();
    final StopWatch stopwatch = StopWatch.create();
    final int rangeLength = rangeEndOffset - rangeStartOffset;
    final int encodedLanguageId = _replayTextModel != null
        ? _encodedLanguageId
        : _languageIdCodec.encodeLanguageId(_treeLanguageId);
    final String baseScope =
        TREESITTER_BASE_SCOPES[_treeLanguageId] ?? 'source';

    if (captures.isEmpty) {
      if (tree != null) {
        stopwatch.stop();
        final List<EndOffsetAndScopes> endOffsetsAndMetadata =
            <EndOffsetAndScopes>[
          EndOffsetAndScopes(
            endOffset: rangeLength,
            scopes: <String>[],
            encodedLanguageId: encodedLanguageId,
          ),
        ];
        return (
          endOffsets: endOffsetsAndMetadata,
          captureTime: stopwatch.elapsed().toInt(),
        );
      }
      return null;
    }

    final List<EndOffsetAndScopes> endOffsetsAndScopes =
        List<EndOffsetAndScopes>.generate(
            captures.length,
            (_) => EndOffsetAndScopes(
                  endOffset: 0,
                  scopes: <String>[baseScope],
                  encodedLanguageId: encodedLanguageId,
                ));
    int tokenIndex = 0;

    void increaseSizeOfTokensByOneToken() {
      endOffsetsAndScopes.add(EndOffsetAndScopes(
        endOffset: 0,
        scopes: <String>[baseScope],
        encodedLanguageId: encodedLanguageId,
      ));
    }

    List<int>? brackets(QueryCapture capture, int startOffset) {
      if (capture.name.contains('punctuation') &&
          (capture.text != null && capture.text!.isNotEmpty)) {
        return BRACKETS
            .allMatches(capture.text!)
            .map((RegExpMatch match) => startOffset + match.start)
            .toList();
      }
      return null;
    }

    void addCurrentTokenToArray(QueryCapture capture, int startOffset,
        int endOffset, [int? position]) {
      if (position != null) {
        final List<String> oldScopes =
            endOffsetsAndScopes[position].scopes;
        List<int>? oldBracket =
            endOffsetsAndScopes[position].bracket;
        // Check that the previous token ends at the same point that the
        // current token starts
        final int prevEndOffset = position > 0
            ? endOffsetsAndScopes[position - 1].endOffset
            : 0;
        if (prevEndOffset != startOffset) {
          List<int>? preInsertBracket;
          if (oldBracket != null && oldBracket.isNotEmpty) {
            preInsertBracket = <int>[];
            final List<int> postInsertBracket = <int>[];
            for (int i = 0; i < oldBracket.length; i++) {
              final int bracket = oldBracket[i];
              if (bracket < startOffset) {
                preInsertBracket.add(bracket);
              } else if (bracket > endOffset) {
                postInsertBracket.add(bracket);
              }
            }
            if (preInsertBracket.isEmpty) {
              preInsertBracket = null;
            }
            if (postInsertBracket.isEmpty) {
              oldBracket = null;
            } else {
              oldBracket = postInsertBracket;
            }
          }
          // We need to add some of the position token to cover the space
          endOffsetsAndScopes.insert(
            position,
            EndOffsetAndScopes(
              endOffset: startOffset,
              scopes: List<String>.of(oldScopes),
              bracket: preInsertBracket,
              encodedLanguageId: capture.encodedLanguageId,
            ),
          );
          position++;
          increaseSizeOfTokensByOneToken();
          tokenIndex++;
        }

        endOffsetsAndScopes.insert(
          position,
          EndOffsetAndScopes(
            endOffset: endOffset,
            scopes: <String>[...oldScopes, capture.name],
            bracket: brackets(capture, startOffset),
            encodedLanguageId: capture.encodedLanguageId,
          ),
        );
        endOffsetsAndScopes[tokenIndex].bracket = oldBracket;
      } else {
        endOffsetsAndScopes[tokenIndex] = EndOffsetAndScopes(
          endOffset: endOffset,
          scopes: <String>[baseScope, capture.name],
          bracket: brackets(capture, startOffset),
          encodedLanguageId: capture.encodedLanguageId,
        );
      }
      tokenIndex++;
    }

    for (int captureIndex = 0;
        captureIndex < captures.length;
        captureIndex++) {
      final QueryCapture capture = captures[captureIndex];
      final int tokenEndIndex = capture.node.endIndex < rangeEndOffset
          ? ((capture.node.endIndex < rangeStartOffset)
              ? rangeStartOffset
              : capture.node.endIndex)
          : rangeEndOffset;
      final int tokenStartIndex = capture.node.startIndex < rangeStartOffset
          ? rangeStartOffset
          : capture.node.startIndex;

      final int endOffset = tokenEndIndex - rangeStartOffset;

      // Not every character will get captured, so we need to make sure that
      // our current capture doesn't bleed toward the start of the line and
      // cover characters that it doesn't apply to. We do this by creating a
      // new token in the array if the previous token ends before the current
      // token starts.
      late final int previousEndOffset;
      final int currentTokenLength = tokenEndIndex - tokenStartIndex;
      if (captureIndex > 0) {
        previousEndOffset =
            endOffsetsAndScopes[tokenIndex - 1].endOffset;
      } else {
        previousEndOffset = tokenStartIndex - rangeStartOffset - 1;
      }
      final int startOffset = endOffset - currentTokenLength;
      if ((previousEndOffset >= 0) && (previousEndOffset < startOffset)) {
        // Add en empty token to cover the space where there were no captures
        endOffsetsAndScopes[tokenIndex] = EndOffsetAndScopes(
          endOffset: startOffset,
          scopes: <String>[baseScope],
          encodedLanguageId: _encodedLanguageId,
        );
        tokenIndex++;

        increaseSizeOfTokensByOneToken();
      }

      if (currentTokenLength < 0) {
        // This happens when we have a token "gap" right at the end of the
        // capture range. The last capture isn't used because it's start index
        // isn't included in the range.
        continue;
      }

      if (previousEndOffset >= endOffset) {
        // walk back through the tokens until we find the one that contains
        // the current token
        int withinTokenIndex = tokenIndex - 1;
        int previousTokenEndOffset =
            endOffsetsAndScopes[withinTokenIndex].endOffset;

        int previousTokenStartOffset = ((withinTokenIndex >= 2)
            ? endOffsetsAndScopes[withinTokenIndex - 1].endOffset
            : 0);
        do {
          // Check that the current token doesn't just replace the last token
          if ((previousTokenStartOffset + currentTokenLength) ==
              previousTokenEndOffset) {
            if (previousTokenStartOffset == startOffset) {
              // Current token and previous token span the exact same
              // characters, add the scopes to the previous token
              endOffsetsAndScopes[withinTokenIndex].scopes
                  .add(capture.name);
              final List<int>? oldBracket =
                  endOffsetsAndScopes[withinTokenIndex].bracket;
              endOffsetsAndScopes[withinTokenIndex].bracket =
                  ((oldBracket != null && (oldBracket.isNotEmpty))
                      ? oldBracket
                      : brackets(capture, startOffset));
            }
          } else if (previousTokenStartOffset <= startOffset) {
            addCurrentTokenToArray(
                capture, startOffset, endOffset, withinTokenIndex);
            break;
          }
          withinTokenIndex--;
          previousTokenStartOffset = ((withinTokenIndex >= 1)
              ? endOffsetsAndScopes[withinTokenIndex - 1].endOffset
              : 0);
          previousTokenEndOffset = ((withinTokenIndex >= 0)
              ? endOffsetsAndScopes[withinTokenIndex].endOffset
              : 0);
        } while (previousTokenEndOffset > startOffset);
      } else {
        // Just add the token to the array
        addCurrentTokenToArray(capture, startOffset, endOffset);
      }
    }

    // Account for uncaptured characters at the end of the line
    if ((endOffsetsAndScopes[tokenIndex - 1].endOffset <
        rangeLength)) {
      if (rangeLength -
              endOffsetsAndScopes[tokenIndex - 1].endOffset >
          0) {
        increaseSizeOfTokensByOneToken();
        endOffsetsAndScopes[tokenIndex] = EndOffsetAndScopes(
          endOffset: rangeLength,
          scopes: endOffsetsAndScopes[tokenIndex].scopes,
          encodedLanguageId: _encodedLanguageId,
        );
        tokenIndex++;
      }
    }
    for (int i = 0; i < endOffsetsAndScopes.length; i++) {
      final EndOffsetAndScopes token = endOffsetsAndScopes[i];
      if (token.endOffset == 0 && i != 0) {
        endOffsetsAndScopes.removeRange(
            i, endOffsetsAndScopes.length);
        break;
      }
    }
    final int captureTime = stopwatch.elapsed().toInt();
    return (
      endOffsets: endOffsetsAndScopes,
      captureTime: captureTime,
    );
  }

  /// 1:1: `_getInjectionCaptures(parentCapture, range)` (body is commented
  /// out upstream; always returns an empty list).
  List<QueryCapture> _getInjectionCaptures(
          QueryCapture parentCapture, Range range) =>
      <QueryCapture>[];

  /// 1:1: `_tokenizeCapturesWithMetadata(captures, rangeStartOffset, rangeEndOffset)`.
  ({List<EndOffsetToken> endOffsetsAndMetadata, int captureTime, int metadataTime})?
      _tokenizeCapturesWithMetadata(List<QueryCapture> captures,
          int rangeStartOffset, int rangeEndOffset) {
    final StopWatch stopwatch = StopWatch.create();
    final ({List<EndOffsetAndScopes> endOffsets, int captureTime})?
        emptyTokens = _createTokensFromCaptures(
            captures, rangeStartOffset, rangeEndOffset);
    if (emptyTokens == null) {
      return null;
    }
    final List<EndOffsetAndScopes> endOffsetsAndScopes =
        emptyTokens.endOffsets;
    final List<EndOffsetToken> endOffsetsAndMetadata =
        <EndOffsetToken>[];
    for (int i = 0; i < endOffsetsAndScopes.length; i++) {
      final EndOffsetAndScopes token = endOffsetsAndScopes[i];
      final int metadata = _treeSitterThemeService.findMetadata(
        token.scopes,
        token.encodedLanguageId,
        token.bracket != null && (token.bracket!.isNotEmpty),
        null,
      );
      endOffsetsAndMetadata.add(
          EndOffsetToken(token.endOffset, metadata));
    }

    final int metadataTime = stopwatch.elapsed().toInt();
    return (
      endOffsetsAndMetadata: endOffsetsAndMetadata,
      captureTime: emptyTokens.captureTime,
      metadataTime: metadataTime,
    );
  }

  /// 1:1: `_tokenizeEncoded(lineNumber)`.
  ({List<EndOffsetToken> result, int captureTime, int metadataTime, int versionId})?
      _tokenizeEncoded(int lineNumber) {
    final int lineOffset =
        _textModel.getOffsetAt(Position(lineNumber, 1));
    final int maxLine = _textModel.getLineCount();
    final int lineEndOffset = (lineNumber + 1 <= maxLine)
        ? _textModel.getOffsetAt(Position(lineNumber + 1, 1))
        : _textModel.getValueLength();
    final int lineLength = lineEndOffset - lineOffset;

    final ({List<EndOffsetToken> endOffsetsAndMetadata, int versionId, int captureTime, int metadataTime})?
        result = _tokenize(
            Range(lineNumber, 1, lineNumber, lineLength + 1),
            lineOffset,
            lineEndOffset);
    if (result == null) {
      return null;
    }
    return (
      result: result.endOffsetsAndMetadata,
      captureTime: result.captureTime,
      metadataTime: result.metadataTime,
      versionId: result.versionId,
    );
  }

  /// 1:1: `_endOffsetTokensToUint32Array(endOffsetsAndMetadata)`
  /// (public for replay parity).
  List<int> endOffsetTokensToUint32Array(
          List<EndOffsetToken> endOffsetsAndMetadata) =>
      _endOffsetTokensToUint32Array(endOffsetsAndMetadata);

  List<int> _endOffsetTokensToUint32Array(
      List<EndOffsetToken> endOffsetsAndMetadata) {
    final List<int> uint32Array =
        List<int>.filled(endOffsetsAndMetadata.length * 2, 0);
    for (int i = 0; i < endOffsetsAndMetadata.length; i++) {
      uint32Array[i * 2] = endOffsetsAndMetadata[i].endOffset;
      uint32Array[i * 2 + 1] = endOffsetsAndMetadata[i].metadata;
    }
    return uint32Array;
  }
}
