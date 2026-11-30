// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/bracketPairsTextModelPart/
// bracketPairsImpl.ts (871 lines). Translated 1:1. Do not refactor.
//
// Narrowed carriers (textModel.ts / languageConfigurationRegistry.ts service
// surface are still pending / broader than needed here):
//   - BracketPairsTextModel: TextModel surface read by this file (on top of
//     BracketPairsTreeTextModel used by the tree).
//   - BracketPairsLanguageConfigurationService: getLanguageConfiguration.
//   - IModelOptionsChangedEvent / IModelLanguageChangedEvent: marker events.
// Legacy bracket matching is kept 1:1 (BracketsUtils/RichEditBrackets/
// ignoreBracketsInToken/LineTokens); `[Range, Range]` tuples -> `(Range, Range)`
// records internally, exposed as `List<Range>` to match the Dart interface.
// ---------------------------------------------------------------------------

import '../../../../base/common/arrays.dart' show CallbackIterable, compareBy;
import '../../../../base/common/event.dart' show Emitter, Event;
import '../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable, IReference, MutableDisposable;
import '../../core/position.dart' show IPosition, Position;
import '../../core/range.dart' show IRange, Range;
import '../../languages/language_configuration_registry.dart'
    show LanguageConfigurationServiceChangeEvent, ResolvedLanguageConfiguration;
import '../../languages/supports.dart' show ignoreBracketsInToken;
import '../../languages/supports/language_brackets_configuration.dart'
    show
        BracketKind,
        ClosingBracketKind,
        LanguageBracketsConfiguration,
        OpeningBracketKind;
import '../../languages/supports/rich_edit_brackets.dart'
    show BracketsUtils, RichEditBracket, RichEditBrackets;
import '../../text_model_bracket_pairs.dart'
    show
        BracketInfo,
        BracketPairInfo,
        BracketPairWithMinIndentationInfo,
        IBracketPairsTextModelPart,
        IFoundBracket;
import '../../tokens/line_tokens.dart' show LineTokens;
import '../bracketPairsTextModelPart/bracketPairsTree/bracket_pairs_tree.dart'
    show
        BracketPairsTree,
        BracketPairsTreeTextModel,
        IModelContentChangedEventForBracketPairs,
        IModelTokensChangedEventForBracketPairs;

/// 1:1: `IModelOptionsChangedEvent` (marker; no fields read here).
abstract class IModelOptionsChangedEvent {}

/// 1:1: `IModelLanguageChangedEvent` (marker; no fields read here).
abstract class IModelLanguageChangedEvent {}

/// Narrowed from `TextModel` (source `../textModel.js`).
abstract class BracketPairsTextModel implements BracketPairsTreeTextModel {
  int getValueLength();

  Position validatePosition(IPosition position);

  String getLanguageIdAtPosition(int lineNumber, int column);

  String getValueInRange(Range range);
}

/// 1:1: `interface ILanguageConfigurationService` subset read here.
abstract class BracketPairsLanguageConfigurationService {
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId);
}

typedef _RangePair = (Range, Range);
typedef _ContinueBracketSearchPredicate = bool Function();

/// 1:1: `createDisposableRef`.
IReference<T> _createDisposableRef<T>(T object, [IDisposable? disposable]) =>
    _ReferenceImpl<T>(object, disposable);

class _ReferenceImpl<T> implements IReference<T> {
  _ReferenceImpl(this.object, [this._disposable]);
  @override
  final T object;
  final IDisposable? _disposable;
  @override
  void dispose() {
    _disposable?.dispose();
  }
}

/// 1:1: `export class BracketPairsTextModelPart`.
class BracketPairsTextModelPart extends Disposable
    implements IBracketPairsTextModelPart {
  BracketPairsTextModelPart(this.textModel, this.languageConfigurationService) {
    _bracketPairsTree =
        register(MutableDisposable<IReference<BracketPairsTree>>());
    _onDidChangeEmitter = register(Emitter<void>());
    onDidChange = _onDidChangeEmitter.event;
  }

  final BracketPairsTextModel textModel;
  final BracketPairsLanguageConfigurationService languageConfigurationService;

  late final MutableDisposable<IReference<BracketPairsTree>> _bracketPairsTree;

  late final Emitter<void> _onDidChangeEmitter;
  @override
  late final Event<void> onDidChange;

  bool get canBuildAST {
    const int maxSupportedDocumentLength = 50000 * 100;
    return textModel.getValueLength() <= maxSupportedDocumentLength;
  }

  bool _bracketsRequested = false;

  //#region TextModel events

  void handleLanguageConfigurationServiceChange(
      LanguageConfigurationServiceChangeEvent e) {
    final BracketPairsTree? tree = _bracketPairsTree.value?.object;
    if (e.languageId == null ||
        (tree != null && tree.didLanguageChange(e.languageId!))) {
      _bracketPairsTree.clear();
      _updateBracketPairsTree();
    }
  }

  void handleDidChangeOptions(IModelOptionsChangedEvent e) {
    _bracketPairsTree.clear();
    _updateBracketPairsTree();
  }

  void handleDidChangeLanguage(IModelLanguageChangedEvent e) {
    _bracketPairsTree.clear();
    _updateBracketPairsTree();
  }

  void handleDidChangeContent(IModelContentChangedEventForBracketPairs change) {
    _bracketPairsTree.value?.object.handleContentChanged(change);
  }

  void handleDidChangeBackgroundTokenizationState() {
    _bracketPairsTree.value?.object
        .handleDidChangeBackgroundTokenizationState();
  }

  void handleDidChangeTokens(IModelTokensChangedEventForBracketPairs e) {
    _bracketPairsTree.value?.object.handleDidChangeTokens(e);
  }

  //#endregion

  void _updateBracketPairsTree() {
    final IReference<BracketPairsTree>? current = _bracketPairsTree.value;
    if (_bracketsRequested && canBuildAST) {
      if (current == null) {
        final DisposableStore store = DisposableStore();

        final BracketPairsTree tree = store.add(BracketPairsTree(
            textModel,
            (String languageId) => languageConfigurationService
                .getLanguageConfiguration(languageId)));
        _bracketPairsTree.value = _createDisposableRef<BracketPairsTree>(
            tree, store);
        store.add(_bracketPairsTree.value!.object.onDidChange(
            (dynamic e) => _onDidChangeEmitter.fire(e)));
        _onDidChangeEmitter.fire(null);
      }
    } else {
      if (current != null) {
        _bracketPairsTree.clear();
        // Important: Don't call fire if there was no change!
        _onDidChangeEmitter.fire(null);
      }
    }
  }

  /// Returns all bracket pairs that intersect the given range.
  /// The result is sorted by the start position.
  @override
  CallbackIterable<BracketPairInfo> getBracketPairsInRange(IRange range) {
    _bracketsRequested = true;
    _updateBracketPairsTree();
    return _bracketPairsTree.value?.object
            .getBracketPairsInRange(_toRange(range), false) ??
        CallbackIterable.empty;
  }

  @override
  CallbackIterable<BracketPairWithMinIndentationInfo>
      getBracketPairsInRangeWithMinIndentation(IRange range) {
    _bracketsRequested = true;
    _updateBracketPairsTree();
    return _bracketPairsTree.value?.object
            .getBracketPairsInRange(_toRange(range), true) ??
        CallbackIterable.empty;
  }

  @override
  CallbackIterable<BracketInfo> getBracketsInRange(IRange range,
      [bool? onlyColorizedBrackets]) {
    _bracketsRequested = true;
    _updateBracketPairsTree();
    return _bracketPairsTree.value?.object.getBracketsInRange(
            _toRange(range), onlyColorizedBrackets ?? false) ??
        CallbackIterable.empty;
  }

  @override
  bool hasUnmatchedClosingBracketAfter(
      IPosition _position, String openingBracket) {
    final Position position = textModel.validatePosition(_position);
    final String languageId = textModel.getLanguageIdAtPosition(
        position.lineNumber, position.column);
    final OpeningBracketKind? openingBracketInfo =
        languageConfigurationService
            .getLanguageConfiguration(languageId)
            .bracketsNew
            .getOpeningBracketInfo(openingBracket);
    if (openingBracketInfo == null) {
      return false;
    }
    _bracketsRequested = true;
    _updateBracketPairsTree();
    return _bracketPairsTree.value?.object
            .hasUnmatchedClosingBracketAfter(position, openingBracketInfo) ??
        false;
  }

  @override
  Range? findMatchingBracketUp(String bracket, IPosition _position,
      [int? maxDuration]) {
    final Position position = textModel.validatePosition(_position);
    final String languageId = textModel.getLanguageIdAtPosition(
        position.lineNumber, position.column);

    if (canBuildAST) {
      final ClosingBracketKind? closingBracketInfo =
          languageConfigurationService
              .getLanguageConfiguration(languageId)
              .bracketsNew
              .getClosingBracketInfo(bracket);

      if (closingBracketInfo == null) {
        return null;
      }

      final BracketPairInfo? bracketPair = getBracketPairsInRange(
              Range.fromPositions(_position, end: _position))
          .findLast((BracketPairInfo b) =>
              closingBracketInfo.closes(b.openingBracketInfo));

      if (bracketPair != null) {
        return bracketPair.openingBracketRange;
      }
      return null;
    } else {
      // Fallback to old bracket matching code:
      final String lower = bracket.toLowerCase();

      final RichEditBrackets? bracketsSupport = languageConfigurationService
          .getLanguageConfiguration(languageId)
          .brackets;

      if (bracketsSupport == null) {
        return null;
      }

      final RichEditBracket? data = bracketsSupport.textIsBracket[lower];

      if (data == null) {
        return null;
      }

      return _stripBracketSearchCanceled<Range>(_findMatchingBracketUp(
          data,
          position,
          _createTimeBasedContinueBracketSearchPredicate(maxDuration)));
    }
  }

  @override
  List<Range>? matchBracket(IPosition position, [int? maxDuration]) {
    if (canBuildAST) {
      final BracketPairInfo? bracketPair = getBracketPairsInRange(
              Range.fromPositions(position, end: position))
          .filter((BracketPairInfo item) =>
              item.closingBracketRange != null &&
              (item.openingBracketRange.containsPosition(position) ||
                  item.closingBracketRange!.containsPosition(position)))
          .findLastMaxBy(compareBy<BracketPairInfo, IRange>(
              (BracketPairInfo item) =>
                  item.openingBracketRange.containsPosition(position)
                      ? item.openingBracketRange
                      : item.closingBracketRange!,
              Range.compareRangesUsingStarts));

      if (bracketPair != null) {
        return <Range>[
          bracketPair.openingBracketRange,
          bracketPair.closingBracketRange!,
        ];
      }
      return null;
    } else {
      // Fallback to old bracket matching code:
      final _ContinueBracketSearchPredicate continueSearchPredicate =
          _createTimeBasedContinueBracketSearchPredicate(maxDuration);
      final _RangePair? r =
          _matchBracket(textModel.validatePosition(position),
              continueSearchPredicate);
      return r == null ? null : <Range>[r.$1, r.$2];
    }
  }

  ({int searchStartOffset, int searchEndOffset}) _establishBracketSearchOffsets(
      Position position,
      LineTokens lineTokens,
      RichEditBrackets modeBrackets,
      int tokenIndex) {
    final int tokenCount = lineTokens.getCount();
    final String currentLanguageId = lineTokens.getLanguageId(tokenIndex);

    // limit search to not go before `maxBracketLength`
    int searchStartOffset =
        position.column - 1 - modeBrackets.maxBracketLength;
    if (searchStartOffset < 0) searchStartOffset = 0;
    for (int i = tokenIndex - 1; i >= 0; i--) {
      final int tokenEndOffset = lineTokens.getEndOffset(i);
      if (tokenEndOffset <= searchStartOffset) {
        break;
      }
      if (ignoreBracketsInToken(lineTokens.getStandardTokenType(i)) ||
          lineTokens.getLanguageId(i) != currentLanguageId) {
        searchStartOffset = tokenEndOffset;
        break;
      }
    }

    // limit search to not go after `maxBracketLength`
    int searchEndOffset =
        lineTokens.getLineContent().length < position.column - 1 + modeBrackets.maxBracketLength
            ? lineTokens.getLineContent().length
            : position.column - 1 + modeBrackets.maxBracketLength;
    for (int i = tokenIndex + 1; i < tokenCount; i++) {
      final int tokenStartOffset = lineTokens.getStartOffset(i);
      if (tokenStartOffset >= searchEndOffset) {
        break;
      }
      if (ignoreBracketsInToken(lineTokens.getStandardTokenType(i)) ||
          lineTokens.getLanguageId(i) != currentLanguageId) {
        searchEndOffset = tokenStartOffset;
        break;
      }
    }

    return (searchStartOffset: searchStartOffset, searchEndOffset: searchEndOffset);
  }

  _RangePair? _matchBracket(Position position,
      _ContinueBracketSearchPredicate continueSearchPredicate) {
    final int lineNumber = position.lineNumber;
    final LineTokens lineTokens =
        textModel.tokenization.getLineTokens(lineNumber) as LineTokens;
    final String lineText = textModel.getLineContent(lineNumber);

    final int tokenIndex =
        lineTokens.findTokenIndexAtOffset(position.column - 1);
    if (tokenIndex < 0) {
      return null;
    }
    final RichEditBrackets? currentModeBrackets = languageConfigurationService
        .getLanguageConfiguration(lineTokens.getLanguageId(tokenIndex))
        .brackets;

    // check that the token is not to be ignored
    if (currentModeBrackets != null &&
        !ignoreBracketsInToken(
            lineTokens.getStandardTokenType(tokenIndex))) {
      final ({int searchStartOffset, int searchEndOffset}) offsets =
          _establishBracketSearchOffsets(
              position, lineTokens, currentModeBrackets, tokenIndex);
      int searchStartOffset = offsets.searchStartOffset;
      final int searchEndOffset = offsets.searchEndOffset;

      // it might be the case that [currentTokenStart -> currentTokenEnd]
      // contains multiple brackets `bestResult` will contain the most
      // right-side result
      _RangePair? bestResult;
      while (true) {
        final Range? foundBracket = BracketsUtils.findNextBracketInRange(
            currentModeBrackets.forwardRegex,
            lineNumber,
            lineText,
            searchStartOffset,
            searchEndOffset);
        if (foundBracket == null) {
          // there are no more brackets in this text
          break;
        }

        // check that we didn't hit a bracket too far away from position
        if (foundBracket.startColumn <= position.column &&
            position.column <= foundBracket.endColumn) {
          final String foundBracketText = lineText
              .substring(foundBracket.startColumn - 1,
                  foundBracket.endColumn - 1)
              .toLowerCase();
          final Object? r = _matchFoundBracket(
              foundBracket,
              currentModeBrackets.textIsBracket[foundBracketText],
              currentModeBrackets.textIsOpenBracket[foundBracketText]!,
              continueSearchPredicate);
          if (r != null) {
            if (r is _BracketSearchCanceled) {
              return null;
            }
            bestResult = r as _RangePair;
          }
        }

        searchStartOffset = foundBracket.endColumn - 1;
      }

      if (bestResult != null) {
        return bestResult;
      }
    }

    // If position is in between two tokens, try also looking in the previous
    // token
    if (tokenIndex > 0 &&
        lineTokens.getStartOffset(tokenIndex) == position.column - 1) {
      final int prevTokenIndex = tokenIndex - 1;
      final RichEditBrackets? prevModeBrackets = languageConfigurationService
          .getLanguageConfiguration(lineTokens.getLanguageId(prevTokenIndex))
          .brackets;

      // check that previous token is not to be ignored
      if (prevModeBrackets != null &&
          !ignoreBracketsInToken(
              lineTokens.getStandardTokenType(prevTokenIndex))) {
        final ({int searchStartOffset, int searchEndOffset}) offsets =
            _establishBracketSearchOffsets(
                position, lineTokens, prevModeBrackets, prevTokenIndex);

        final Range? foundBracket = BracketsUtils.findPrevBracketInRange(
            prevModeBrackets.reversedRegex,
            lineNumber,
            lineText,
            offsets.searchStartOffset,
            offsets.searchEndOffset);

        // check that we didn't hit a bracket too far away from position
        if (foundBracket != null &&
            foundBracket.startColumn <= position.column &&
            position.column <= foundBracket.endColumn) {
          final String foundBracketText = lineText
              .substring(foundBracket.startColumn - 1,
                  foundBracket.endColumn - 1)
              .toLowerCase();
          final Object? r = _matchFoundBracket(
              foundBracket,
              prevModeBrackets.textIsBracket[foundBracketText],
              prevModeBrackets.textIsOpenBracket[foundBracketText]!,
              continueSearchPredicate);
          if (r != null) {
            if (r is _BracketSearchCanceled) {
              return null;
            }
            return r as _RangePair;
          }
        }
      }
    }

    return null;
  }

  Object? _matchFoundBracket(
      Range foundBracket,
      RichEditBracket? data,
      bool isOpen,
      _ContinueBracketSearchPredicate continueSearchPredicate) {
    if (data == null) {
      return null;
    }

    final Object? matched = isOpen
        ? _findMatchingBracketDown(data, foundBracket.getEndPosition(),
            continueSearchPredicate)
        : _findMatchingBracketUp(data, foundBracket.getStartPosition(),
            continueSearchPredicate);

    if (matched == null) {
      return null;
    }

    if (matched is _BracketSearchCanceled) {
      return matched;
    }

    return (foundBracket, matched as Range);
  }

  Object? _findMatchingBracketUp(RichEditBracket bracket, Position position,
      _ContinueBracketSearchPredicate continueSearchPredicate) {
    final String languageId = bracket.languageId;
    final RegExp reversedBracketRegex = bracket.reversedRegex;
    int count = -1;

    int totalCallCount = 0;
    Object? searchPrevMatchingBracketInRange(int lineNumber, String lineText,
        int searchStartOffset, int searchEndOffset) {
      while (true) {
        if ((++totalCallCount) % 100 == 0 && !continueSearchPredicate()) {
          return _BracketSearchCanceled.instance;
        }
        final Range? r = BracketsUtils.findPrevBracketInRange(
            reversedBracketRegex,
            lineNumber,
            lineText,
            searchStartOffset,
            searchEndOffset);
        if (r == null) {
          break;
        }

        final String hitText = lineText
            .substring(r.startColumn - 1, r.endColumn - 1)
            .toLowerCase();
        if (bracket.isOpen(hitText)) {
          count++;
        } else if (bracket.isClose(hitText)) {
          count--;
        }

        if (count == 0) {
          return r;
        }

        searchEndOffset = r.startColumn - 1;
      }

      return null;
    }

    for (int lineNumber = position.lineNumber;
        lineNumber >= 1;
        lineNumber--) {
      final LineTokens lineTokens =
          textModel.tokenization.getLineTokens(lineNumber) as LineTokens;
      final int tokenCount = lineTokens.getCount();
      final String lineText = textModel.getLineContent(lineNumber);

      int tokenIndex = tokenCount - 1;
      int searchStartOffset = lineText.length;
      int searchEndOffset = lineText.length;
      if (lineNumber == position.lineNumber) {
        tokenIndex =
            lineTokens.findTokenIndexAtOffset(position.column - 1);
        searchStartOffset = position.column - 1;
        searchEndOffset = position.column - 1;
      }

      bool prevSearchInToken = true;
      for (; tokenIndex >= 0; tokenIndex--) {
        final bool searchInToken =
            lineTokens.getLanguageId(tokenIndex) == languageId &&
                !ignoreBracketsInToken(
                    lineTokens.getStandardTokenType(tokenIndex));

        if (searchInToken) {
          // this token should be searched
          if (prevSearchInToken) {
            // the previous token should be searched, simply extend
            // searchStartOffset
            searchStartOffset = lineTokens.getStartOffset(tokenIndex);
          } else {
            // the previous token should not be searched
            searchStartOffset = lineTokens.getStartOffset(tokenIndex);
            searchEndOffset = lineTokens.getEndOffset(tokenIndex);
          }
        } else {
          // this token should not be searched
          if (prevSearchInToken && searchStartOffset != searchEndOffset) {
            final Object? r = searchPrevMatchingBracketInRange(
                lineNumber, lineText, searchStartOffset, searchEndOffset);
            if (r != null) {
              return r;
            }
          }
        }

        prevSearchInToken = searchInToken;
      }

      if (prevSearchInToken && searchStartOffset != searchEndOffset) {
        final Object? r = searchPrevMatchingBracketInRange(
            lineNumber, lineText, searchStartOffset, searchEndOffset);
        if (r != null) {
          return r;
        }
      }
    }

    return null;
  }

  Object? _findMatchingBracketDown(RichEditBracket bracket, Position position,
      _ContinueBracketSearchPredicate continueSearchPredicate) {
    final String languageId = bracket.languageId;
    final RegExp bracketRegex = bracket.forwardRegex;
    int count = 1;

    int totalCallCount = 0;
    Object? searchNextMatchingBracketInRange(int lineNumber, String lineText,
        int searchStartOffset, int searchEndOffset) {
      while (true) {
        if ((++totalCallCount) % 100 == 0 && !continueSearchPredicate()) {
          return _BracketSearchCanceled.instance;
        }
        final Range? r = BracketsUtils.findNextBracketInRange(
            bracketRegex,
            lineNumber,
            lineText,
            searchStartOffset,
            searchEndOffset);
        if (r == null) {
          break;
        }

        final String hitText = lineText
            .substring(r.startColumn - 1, r.endColumn - 1)
            .toLowerCase();
        if (bracket.isOpen(hitText)) {
          count++;
        } else if (bracket.isClose(hitText)) {
          count--;
        }

        if (count == 0) {
          return r;
        }

        searchStartOffset = r.endColumn - 1;
      }

      return null;
    }

    final int lineCount = textModel.getLineCount();
    for (int lineNumber = position.lineNumber;
        lineNumber <= lineCount;
        lineNumber++) {
      final LineTokens lineTokens =
          textModel.tokenization.getLineTokens(lineNumber) as LineTokens;
      final int tokenCount = lineTokens.getCount();
      final String lineText = textModel.getLineContent(lineNumber);

      int tokenIndex = 0;
      int searchStartOffset = 0;
      int searchEndOffset = 0;
      if (lineNumber == position.lineNumber) {
        tokenIndex =
            lineTokens.findTokenIndexAtOffset(position.column - 1);
        searchStartOffset = position.column - 1;
        searchEndOffset = position.column - 1;
      }

      bool prevSearchInToken = true;
      for (; tokenIndex < tokenCount; tokenIndex++) {
        final bool searchInToken =
            lineTokens.getLanguageId(tokenIndex) == languageId &&
                !ignoreBracketsInToken(
                    lineTokens.getStandardTokenType(tokenIndex));

        if (searchInToken) {
          // this token should be searched
          if (prevSearchInToken) {
            // the previous token should be searched, simply extend
            // searchEndOffset
            searchEndOffset = lineTokens.getEndOffset(tokenIndex);
          } else {
            // the previous token should not be searched
            searchStartOffset = lineTokens.getStartOffset(tokenIndex);
            searchEndOffset = lineTokens.getEndOffset(tokenIndex);
          }
        } else {
          // this token should not be searched
          if (prevSearchInToken && searchStartOffset != searchEndOffset) {
            final Object? r = searchNextMatchingBracketInRange(
                lineNumber, lineText, searchStartOffset, searchEndOffset);
            if (r != null) {
              return r;
            }
          }
        }

        prevSearchInToken = searchInToken;
      }

      if (prevSearchInToken && searchStartOffset != searchEndOffset) {
        final Object? r = searchNextMatchingBracketInRange(
            lineNumber, lineText, searchStartOffset, searchEndOffset);
        if (r != null) {
          return r;
        }
      }
    }

    return null;
  }

  @override
  IFoundBracket? findPrevBracket(IPosition _position) {
    final Position position = textModel.validatePosition(_position);

    if (canBuildAST) {
      _bracketsRequested = true;
      _updateBracketPairsTree();
      return _bracketPairsTree.value?.object.getFirstBracketBefore(position);
    }

    String? languageId;
    RichEditBrackets? modeBrackets;
    LanguageBracketsConfiguration? bracketConfig;
    for (int lineNumber = position.lineNumber;
        lineNumber >= 1;
        lineNumber--) {
      final LineTokens lineTokens =
          textModel.tokenization.getLineTokens(lineNumber) as LineTokens;
      final int tokenCount = lineTokens.getCount();
      final String lineText = textModel.getLineContent(lineNumber);

      int tokenIndex = tokenCount - 1;
      int searchStartOffset = lineText.length;
      int searchEndOffset = lineText.length;
      if (lineNumber == position.lineNumber) {
        tokenIndex =
            lineTokens.findTokenIndexAtOffset(position.column - 1);
        searchStartOffset = position.column - 1;
        searchEndOffset = position.column - 1;
        final String tokenLanguageId =
            lineTokens.getLanguageId(tokenIndex);
        if (languageId != tokenLanguageId) {
          languageId = tokenLanguageId;
          modeBrackets = languageConfigurationService
              .getLanguageConfiguration(languageId)
              .brackets;
          bracketConfig = languageConfigurationService
              .getLanguageConfiguration(languageId)
              .bracketsNew;
        }
      }

      bool prevSearchInToken = true;
      for (; tokenIndex >= 0; tokenIndex--) {
        final String tokenLanguageId =
            lineTokens.getLanguageId(tokenIndex);

        if (languageId != tokenLanguageId) {
          // language id change!
          if (modeBrackets != null &&
              bracketConfig != null &&
              prevSearchInToken &&
              searchStartOffset != searchEndOffset) {
            final Range? r = BracketsUtils.findPrevBracketInRange(
                modeBrackets.reversedRegex,
                lineNumber,
                lineText,
                searchStartOffset,
                searchEndOffset);
            if (r != null) {
              return _toFoundBracket(bracketConfig, r);
            }
            prevSearchInToken = false;
          }
          languageId = tokenLanguageId;
          modeBrackets = languageConfigurationService
              .getLanguageConfiguration(languageId)
              .brackets;
          bracketConfig = languageConfigurationService
              .getLanguageConfiguration(languageId)
              .bracketsNew;
        }

        final bool searchInToken = modeBrackets != null &&
            !ignoreBracketsInToken(
                lineTokens.getStandardTokenType(tokenIndex));

        if (searchInToken) {
          // this token should be searched
          if (prevSearchInToken) {
            // the previous token should be searched, simply extend
            // searchStartOffset
            searchStartOffset = lineTokens.getStartOffset(tokenIndex);
          } else {
            // the previous token should not be searched
            searchStartOffset = lineTokens.getStartOffset(tokenIndex);
            searchEndOffset = lineTokens.getEndOffset(tokenIndex);
          }
        } else {
          // this token should not be searched
          if (bracketConfig != null &&
              modeBrackets != null &&
              prevSearchInToken &&
              searchStartOffset != searchEndOffset) {
            final Range? r = BracketsUtils.findPrevBracketInRange(
                modeBrackets.reversedRegex,
                lineNumber,
                lineText,
                searchStartOffset,
                searchEndOffset);
            if (r != null) {
              return _toFoundBracket(bracketConfig, r);
            }
          }
        }

        prevSearchInToken = searchInToken;
      }

      if (bracketConfig != null &&
          modeBrackets != null &&
          prevSearchInToken &&
          searchStartOffset != searchEndOffset) {
        final Range? r = BracketsUtils.findPrevBracketInRange(
            modeBrackets.reversedRegex,
            lineNumber,
            lineText,
            searchStartOffset,
            searchEndOffset);
        if (r != null) {
          return _toFoundBracket(bracketConfig, r);
        }
      }
    }

    return null;
  }

  @override
  IFoundBracket? findNextBracket(IPosition _position) {
    final Position position = textModel.validatePosition(_position);

    if (canBuildAST) {
      _bracketsRequested = true;
      _updateBracketPairsTree();
      return _bracketPairsTree.value?.object.getFirstBracketAfter(position);
    }

    final int lineCount = textModel.getLineCount();

    String? languageId;
    RichEditBrackets? modeBrackets;
    LanguageBracketsConfiguration? bracketConfig;
    for (int lineNumber = position.lineNumber;
        lineNumber <= lineCount;
        lineNumber++) {
      final LineTokens lineTokens =
          textModel.tokenization.getLineTokens(lineNumber) as LineTokens;
      final int tokenCount = lineTokens.getCount();
      final String lineText = textModel.getLineContent(lineNumber);

      int tokenIndex = 0;
      int searchStartOffset = 0;
      int searchEndOffset = 0;
      if (lineNumber == position.lineNumber) {
        tokenIndex =
            lineTokens.findTokenIndexAtOffset(position.column - 1);
        searchStartOffset = position.column - 1;
        searchEndOffset = position.column - 1;
        final String tokenLanguageId =
            lineTokens.getLanguageId(tokenIndex);
        if (languageId != tokenLanguageId) {
          languageId = tokenLanguageId;
          modeBrackets = languageConfigurationService
              .getLanguageConfiguration(languageId)
              .brackets;
          bracketConfig = languageConfigurationService
              .getLanguageConfiguration(languageId)
              .bracketsNew;
        }
      }

      bool prevSearchInToken = true;
      for (; tokenIndex < tokenCount; tokenIndex++) {
        final String tokenLanguageId =
            lineTokens.getLanguageId(tokenIndex);

        if (languageId != tokenLanguageId) {
          // language id change!
          if (bracketConfig != null &&
              modeBrackets != null &&
              prevSearchInToken &&
              searchStartOffset != searchEndOffset) {
            final Range? r = BracketsUtils.findNextBracketInRange(
                modeBrackets.forwardRegex,
                lineNumber,
                lineText,
                searchStartOffset,
                searchEndOffset);
            if (r != null) {
              return _toFoundBracket(bracketConfig, r);
            }
            prevSearchInToken = false;
          }
          languageId = tokenLanguageId;
          modeBrackets = languageConfigurationService
              .getLanguageConfiguration(languageId)
              .brackets;
          bracketConfig = languageConfigurationService
              .getLanguageConfiguration(languageId)
              .bracketsNew;
        }

        final bool searchInToken = modeBrackets != null &&
            !ignoreBracketsInToken(
                lineTokens.getStandardTokenType(tokenIndex));
        if (searchInToken) {
          // this token should be searched
          if (prevSearchInToken) {
            // the previous token should be searched, simply extend
            // searchEndOffset
            searchEndOffset = lineTokens.getEndOffset(tokenIndex);
          } else {
            // the previous token should not be searched
            searchStartOffset = lineTokens.getStartOffset(tokenIndex);
            searchEndOffset = lineTokens.getEndOffset(tokenIndex);
          }
        } else {
          // this token should not be searched
          if (bracketConfig != null &&
              modeBrackets != null &&
              prevSearchInToken &&
              searchStartOffset != searchEndOffset) {
            final Range? r = BracketsUtils.findNextBracketInRange(
                modeBrackets.forwardRegex,
                lineNumber,
                lineText,
                searchStartOffset,
                searchEndOffset);
            if (r != null) {
              return _toFoundBracket(bracketConfig, r);
            }
          }
        }

        prevSearchInToken = searchInToken;
      }

      if (bracketConfig != null &&
          modeBrackets != null &&
          prevSearchInToken &&
          searchStartOffset != searchEndOffset) {
        final Range? r = BracketsUtils.findNextBracketInRange(
            modeBrackets.forwardRegex,
            lineNumber,
            lineText,
            searchStartOffset,
            searchEndOffset);
        if (r != null) {
          return _toFoundBracket(bracketConfig, r);
        }
      }
    }

    return null;
  }

  @override
  List<Range>? findEnclosingBrackets(IPosition _position, [int? maxDuration]) {
    final Position position = textModel.validatePosition(_position);

    if (canBuildAST) {
      final Range range = Range.fromPositions(position);
      final BracketPairInfo? bracketPair = getBracketPairsInRange(
              Range.fromPositions(position, end: position))
          .findLast((BracketPairInfo item) =>
              item.closingBracketRange != null &&
              item.range.strictContainsRange(range));
      if (bracketPair != null) {
        return <Range>[
          bracketPair.openingBracketRange,
          bracketPair.closingBracketRange!,
        ];
      }
      return null;
    }

    final _ContinueBracketSearchPredicate continueSearchPredicate =
        _createTimeBasedContinueBracketSearchPredicate(maxDuration);
    final int lineCount = textModel.getLineCount();
    final Map<String, List<int>> savedCounts = <String, List<int>>{};

    List<int> counts = <int>[];
    void resetCounts(String languageId, RichEditBrackets? modeBrackets) {
      if (!savedCounts.containsKey(languageId)) {
        final List<int> tmp = <int>[];
        final int len = modeBrackets != null ? modeBrackets.brackets.length : 0;
        for (int i = 0; i < len; i++) {
          tmp.add(0);
        }
        savedCounts[languageId] = tmp;
      }
      counts = savedCounts[languageId]!;
    }

    int totalCallCount = 0;
    Object? searchInRange(RichEditBrackets modeBrackets, int lineNumber,
        String lineText, int searchStartOffset, int searchEndOffset) {
      while (true) {
        if ((++totalCallCount) % 100 == 0 && !continueSearchPredicate()) {
          return _BracketSearchCanceled.instance;
        }
        final Range? r = BracketsUtils.findNextBracketInRange(
            modeBrackets.forwardRegex,
            lineNumber,
            lineText,
            searchStartOffset,
            searchEndOffset);
        if (r == null) {
          break;
        }

        final String hitText = lineText
            .substring(r.startColumn - 1, r.endColumn - 1)
            .toLowerCase();
        final RichEditBracket? bracket = modeBrackets.textIsBracket[hitText];
        if (bracket != null) {
          if (bracket.isOpen(hitText)) {
            counts[bracket.index]++;
          } else if (bracket.isClose(hitText)) {
            counts[bracket.index]--;
          }

          if (counts[bracket.index] == -1) {
            return _matchFoundBracket(
                r, bracket, false, continueSearchPredicate);
          }
        }

        searchStartOffset = r.endColumn - 1;
      }
      return null;
    }

    String? languageId;
    RichEditBrackets? modeBrackets;
    for (int lineNumber = position.lineNumber;
        lineNumber <= lineCount;
        lineNumber++) {
      final LineTokens lineTokens =
          textModel.tokenization.getLineTokens(lineNumber) as LineTokens;
      final int tokenCount = lineTokens.getCount();
      final String lineText = textModel.getLineContent(lineNumber);

      int tokenIndex = 0;
      int searchStartOffset = 0;
      int searchEndOffset = 0;
      if (lineNumber == position.lineNumber) {
        tokenIndex =
            lineTokens.findTokenIndexAtOffset(position.column - 1);
        searchStartOffset = position.column - 1;
        searchEndOffset = position.column - 1;
        final String tokenLanguageId =
            lineTokens.getLanguageId(tokenIndex);
        if (languageId != tokenLanguageId) {
          languageId = tokenLanguageId;
          modeBrackets = languageConfigurationService
              .getLanguageConfiguration(languageId)
              .brackets;
          resetCounts(languageId, modeBrackets);
        }
      }

      bool prevSearchInToken = true;
      for (; tokenIndex < tokenCount; tokenIndex++) {
        final String tokenLanguageId =
            lineTokens.getLanguageId(tokenIndex);

        if (languageId != tokenLanguageId) {
          // language id change!
          if (modeBrackets != null &&
              prevSearchInToken &&
              searchStartOffset != searchEndOffset) {
            final Object? r = searchInRange(modeBrackets, lineNumber, lineText,
                searchStartOffset, searchEndOffset);
            if (r != null) {
              final _RangePair? pair =
                  _stripBracketSearchCanceled<_RangePair>(r);
              return pair == null ? null : <Range>[pair.$1, pair.$2];
            }
            prevSearchInToken = false;
          }
          languageId = tokenLanguageId;
          modeBrackets = languageConfigurationService
              .getLanguageConfiguration(languageId)
              .brackets;
          resetCounts(languageId, modeBrackets);
        }

        final bool searchInToken = modeBrackets != null &&
            !ignoreBracketsInToken(
                lineTokens.getStandardTokenType(tokenIndex));
        if (searchInToken) {
          // this token should be searched
          if (prevSearchInToken) {
            // the previous token should be searched, simply extend
            // searchEndOffset
            searchEndOffset = lineTokens.getEndOffset(tokenIndex);
          } else {
            // the previous token should not be searched
            searchStartOffset = lineTokens.getStartOffset(tokenIndex);
            searchEndOffset = lineTokens.getEndOffset(tokenIndex);
          }
        } else {
          // this token should not be searched
          if (modeBrackets != null &&
              prevSearchInToken &&
              searchStartOffset != searchEndOffset) {
            final Object? r = searchInRange(modeBrackets, lineNumber, lineText,
                searchStartOffset, searchEndOffset);
            if (r != null) {
              final _RangePair? pair =
                  _stripBracketSearchCanceled<_RangePair>(r);
              return pair == null ? null : <Range>[pair.$1, pair.$2];
            }
          }
        }

        prevSearchInToken = searchInToken;
      }

      if (modeBrackets != null &&
          prevSearchInToken &&
          searchStartOffset != searchEndOffset) {
        final Object? r = searchInRange(modeBrackets, lineNumber, lineText,
            searchStartOffset, searchEndOffset);
        if (r != null) {
          final _RangePair? pair = _stripBracketSearchCanceled<_RangePair>(r);
          return pair == null ? null : <Range>[pair.$1, pair.$2];
        }
      }
    }

    return null;
  }

  IFoundBracket? _toFoundBracket(
      LanguageBracketsConfiguration bracketConfig, Range r) {
    String text = textModel.getValueInRange(r);
    text = text.toLowerCase();

    final BracketKind? bracketInfo = bracketConfig.getBracketInfo(text);
    if (bracketInfo == null) {
      return null;
    }

    return IFoundBracket(r, bracketInfo);
  }
}

// `IRange`/`IPosition` aliasing helpers: the model interface uses IRange,
// the tree takes concrete Range. Ranges arriving here are always Range
// instances from the editor, but we normalize defensively.


Range _toRange(IRange range) => range is Range
    ? range
    : Range(range.startLineNumber, range.startColumn, range.endLineNumber,
        range.endColumn);

/// 1:1: `class BracketSearchCanceled`.
class _BracketSearchCanceled {
  static final _BracketSearchCanceled instance = _BracketSearchCanceled._();
  _BracketSearchCanceled._();
}

/// 1:1: `stripBracketSearchCanceled`.
T? _stripBracketSearchCanceled<T>(Object? result) {
  if (result is _BracketSearchCanceled) {
    return null;
  }
  return result as T?;
}

/// 1:1: `createTimeBasedContinueBracketSearchPredicate`.
_ContinueBracketSearchPredicate _createTimeBasedContinueBracketSearchPredicate(
    int? maxDuration) {
  if (maxDuration == null) {
    return () => true;
  } else {
    final int startTime = DateTime.now().millisecondsSinceEpoch;
    return () => (DateTime.now().millisecondsSinceEpoch - startTime) <= maxDuration;
  }
}