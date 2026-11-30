// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/tokens/
// tokenizerSyntaxTokenBackend.ts (323 lines). Translated 1:1. Do not refactor.
//
// Narrowed carriers: TextModel -> TokenizerSyntaxTextModel (TextModel surface
// read here plus the contiguous-tokens store contract); tokenization support
// erased to TokenizationSupportForSyntaxTokenBackend (ITokenizationSupport
// subset); background tokenizer/store are local interfaces; model content
// change event and FontTokensUpdate are narrow carriers.
// ---------------------------------------------------------------------------

import '../../../../base/common/errors.dart' show onUnexpectedError;
import '../../../../base/common/lifecycle.dart' show DisposableMap;
import '../../core/misc/eol_counter.dart' show countEOL;
import '../../core/position.dart' show IPosition, Position;
import '../../core/range.dart' show IRange;
import '../../core/ranges/line_range.dart' show LineRange;
import '../../encoded_token_attributes.dart' show StandardTokenType;
import '../../languages.dart' show TokenizationRegistry;
import '../mirror_text_model.dart' show IModelContentChange;
import '../../tokenization_text_model_part.dart' show BackgroundTokenizationState;
import '../../tokens/contiguous_multiline_tokens.dart'
    show ContiguousMultilineTokens;
import '../../tokens/contiguous_multiline_tokens_builder.dart'
    show ContiguousMultilineTokensBuilder;
import '../../tokens/contiguous_tokens_store.dart' show ContiguousTokensStore;
import '../../tokens/line_tokens.dart' show ILanguageIdCodec, LineTokens;
import '../text_model_tokens.dart'
    show
        DefaultBackgroundTokenizer,
        IBackgroundTokenizationStoreForTokenModel,
        IStateForTokenization,
        ITextModelForTokenModel,
        ITokenizationSupportForTokenModel,
        TokenizerWithStateStoreAndTextModel,
        TrackingTokenizationStateStore;
import './abstract_syntax_token_backend.dart'
    show AbstractSyntaxTokenBackend, AttachedViewHandler, AttachedViewState,
        AttachedViews, IAttachedViewForSyntaxTokenBackend;

/// 1:1: `ITextModel` surface read by this backend.
abstract class TokenizerSyntaxTextModel implements ITextModelForTokenModel {
  int getLineCount();

  String getLanguageId();

  String getLineContent(int lineNumber);

  int getLineLength(int lineNumber);

  bool isTooLargeForTokenization();

  Position validatePosition(IPosition position);
}

/// 1:1: `IBackgroundTokenizer` subset read here.
abstract class IBackgroundTokenizerForSyntaxTokenBackend {
  void requestTokens(int startLineNumber, int stopLineNumber);

  void reportMismatchingTokens(int lineNumber);
}

/// 1:1: `ITokenizationSupport` subset read here (the rest comes from
/// [ITokenizationSupportForTokenModel]).
abstract class TokenizationSupportForSyntaxTokenBackend
    implements ITokenizationSupportForTokenModel {
  IBackgroundTokenizerForSyntaxTokenBackend? createBackgroundTokenizer(
      ITextModelForTokenModel textModel,
      IBackgroundTokenizationStoreForTokenModel store);

  bool get backgroundTokenizerShouldOnlyVerifyTokens;
}

/// 1:1: `FontTokensUpdate`.
class FontTokensUpdate {
  FontTokensUpdate(this.changes);
  final List<Object?> changes;
}

/// Narrowed `IModelContentChangedEvent` (source `textModelEvents.ts`).
abstract class IModelContentChangedEventForSyntaxTokenBackend {
  bool get isFlush;

  bool get isEolChange;

  List<IModelContentChange> get changes;
}

/// Adapts the repo-wide Map-based content change carrier (what `TextModel`
/// emits and `TokenizationTextModelPart` forwards) to the narrowed event read
/// by this backend. Forwarding the raw Map would fail the typed cast below.
class _ModelContentChangedEventFromMap
    implements IModelContentChangedEventForSyntaxTokenBackend {
  _ModelContentChangedEventFromMap(Map<String, dynamic> e)
      : isFlush = e['isFlush'] as bool,
        isEolChange = e['isEolChange'] as bool,
        changes = ((e['changes'] as List?) ?? <Object?>[])
            .map<IModelContentChange>((Object? raw) => raw is Map
                ? _ModelContentChangeFromMap(raw.cast<String, dynamic>())
                : _ModelContentChangeFromMap.fromInternal(raw))
            .toList();

  @override
  final bool isFlush;
  @override
  final bool isEolChange;
  @override
  final List<IModelContentChange> changes;
}

class _ModelContentChangeFromMap implements IModelContentChange {
  _ModelContentChangeFromMap(Map<String, dynamic> m)
      : range = m['range'] as IRange,
        rangeOffset = (m['rangeOffset'] as num).toInt(),
        rangeLength = (m['rangeLength'] as num).toInt(),
        text = m['text'] as String;

  /// TextModel emits `IInternalModelContentChange` instances.
  _ModelContentChangeFromMap.fromInternal(Object? m)
      : range = (m as dynamic).range as IRange,
        rangeOffset = ((m as dynamic).rangeOffset as num).toInt(),
        rangeLength = ((m as dynamic).rangeLength as num).toInt(),
        text = (m as dynamic).text as String;

  @override
  final IRange range;
  @override
  final int rangeOffset;
  @override
  final int rangeLength;
  @override
  final String text;
}

/// 1:1: background tokenization store passed to a created background tokenizer.
class _BackgroundTokenizationStore
    implements IBackgroundTokenizationStoreForTokenModel {
  _BackgroundTokenizationStore(this._backend);

  final TokenizerSyntaxTokenBackend _backend;

  @override
  void setTokens(List<ContiguousMultilineTokens> tokens) {
    _backend._setTokens(tokens);
  }

  void setFontInfo(FontTokensUpdate changes) {
    _backend._setFontInfo(changes);
  }

  @override
  void backgroundTokenizationFinished() {
    if (_backend._backgroundTokenizationState ==
        BackgroundTokenizationState.Completed) {
      // We already did a full tokenization and don't go back to progressing.
      return;
    }
    final int newState = BackgroundTokenizationState.Completed;
    _backend._backgroundTokenizationState = newState;
    _backend.didChangeBackgroundTokenizationStateEmitter.fire(null);
  }

  void setEndState(int lineNumber, IStateForTokenization state) {
    final TokenizerWithStateStoreAndTextModel? tokenizer =
        _backend._tokenizer;
    if (tokenizer == null) {
      return;
    }
    final int? firstInvalidEndStateLineNumber =
        tokenizer.store.getFirstInvalidEndStateLineNumber();
    // Don't accept states for definitely valid states, the renderer is ahead
    // of the worker!
    if (firstInvalidEndStateLineNumber != null &&
        lineNumber >= firstInvalidEndStateLineNumber) {
      tokenizer.store.setEndState(lineNumber, state);
    }
  }
}

/// 1:1: `export class TokenizerSyntaxTokenBackend`.
class TokenizerSyntaxTokenBackend extends AbstractSyntaxTokenBackend {
  TokenizerSyntaxTokenBackend(
    ILanguageIdCodec languageIdCodec,
    TokenizerSyntaxTextModel textModel,
    this.getLanguageId,
    AttachedViews attachedViews,
  ) : super(languageIdCodec, textModel) {
    _tokens = ContiguousTokensStore(languageIdCodec);

    register(TokenizationRegistry.onDidChange((dynamic e) {
      final String languageId = getLanguageId();
      final List<Object?> changedLanguages =
          (e as dynamic).changedLanguages as List<Object?>;
      if (!changedLanguages.contains(languageId)) {
        return;
      }
      todoResetTokenization();
    }));

    todoResetTokenization();

    register(attachedViews.onDidChangeVisibleRanges(
        (({Object view, AttachedViewState? state}) e) {
      final IAttachedViewForSyntaxTokenBackend view =
          e.view as IAttachedViewForSyntaxTokenBackend;
      if (e.state != null) {
        AttachedViewHandler? existing = _attachedViewStates.get(view);
        if (existing == null) {
          existing = AttachedViewHandler(
              () => refreshRanges(existing!.lineRanges));
          _attachedViewStates.set(view, existing);
        }
        existing.handleStateChange(e.state!);
      } else {
        _attachedViewStates.deleteAndDispose(view);
      }
    }));
  }

  TokenizerWithStateStoreAndTextModel? _tokenizer;
  int _backgroundTokenizationState = BackgroundTokenizationState.InProgress;

  @override
  int get backgroundTokenizationState => _backgroundTokenizationState;

  DefaultBackgroundTokenizer? _defaultBackgroundTokenizer;
  Object? _backgroundTokenizer;

  late final ContiguousTokensStore _tokens;
  ContiguousTokensStore? _debugBackgroundTokens;
  TrackingTokenizationStateStore<IStateForTokenization>? _debugBackgroundStates;

  Object? _debugBackgroundTokenizer;

  final DisposableMap<IAttachedViewForSyntaxTokenBackend, AttachedViewHandler>
      _attachedViewStates =
      DisposableMap<IAttachedViewForSyntaxTokenBackend, AttachedViewHandler>();

  final String Function() getLanguageId;

  TokenizerSyntaxTextModel get _textModel =>
      textModel as TokenizerSyntaxTextModel;

  @override
  void todoResetTokenization([bool fireTokenChangeEvent = true]) {
    _tokens.flush();
    _debugBackgroundTokens?.flush();
    if (_debugBackgroundStates != null) {
      _debugBackgroundStates =
          TrackingTokenizationStateStore<IStateForTokenization>(
              _textModel.getLineCount());
    }
    if (fireTokenChangeEvent) {
      didChangeTokensEmitter.fire(<String, Object?>{
        'semanticTokensApplied': false,
        'ranges': <Object?>[
          <String, Object?>{
            'fromLineNumber': 1,
            'toLineNumber': _textModel.getLineCount(),
          },
        ],
      });
    }

    (ITokenizationSupportForTokenModel?, IStateForTokenization?)
        initializeTokenization() {
      if (_textModel.isTooLargeForTokenization()) {
        return (null, null);
      }
      final Object? rawSupport = TokenizationRegistry.get(getLanguageId());
      if (rawSupport == null) {
        return (null, null);
      }
      final TokenizationSupportForSyntaxTokenBackend tokenizationSupport =
          rawSupport as TokenizationSupportForSyntaxTokenBackend;
      IStateForTokenization initialState;
      try {
        initialState = tokenizationSupport.getInitialState();
      } catch (e) {
        onUnexpectedError(e);
        return (null, null);
      }
      return (tokenizationSupport, initialState);
    }

    final (ITokenizationSupportForTokenModel? tokenizationSupport,
        IStateForTokenization? initialState) = initializeTokenization();
    if (tokenizationSupport != null && initialState != null) {
      _tokenizer = TokenizerWithStateStoreAndTextModel<IStateForTokenization>(
          _textModel.getLineCount(),
          tokenizationSupport,
          _textModel,
          languageIdCodec as ILanguageIdCodec);
    } else {
      _tokenizer = null;
    }

    _clearBackgroundTokenizer();

    _defaultBackgroundTokenizer = null;
    if (_tokenizer != null) {
      final _BackgroundTokenizationStore b =
          _BackgroundTokenizationStore(this);

      if (tokenizationSupport is TokenizationSupportForSyntaxTokenBackend &&
          !tokenizationSupport.backgroundTokenizerShouldOnlyVerifyTokens) {
        _backgroundTokenizer =
            tokenizationSupport.createBackgroundTokenizer(_textModel, b);
      }
      if (_backgroundTokenizer == null &&
          !_textModel.isTooLargeForTokenization()) {
        _backgroundTokenizer = _defaultBackgroundTokenizer =
            DefaultBackgroundTokenizer(_tokenizer!, b);
        _defaultBackgroundTokenizer!.handleChanges();
      }

      if (tokenizationSupport is TokenizationSupportForSyntaxTokenBackend &&
          tokenizationSupport.backgroundTokenizerShouldOnlyVerifyTokens) {
        _debugBackgroundTokens = ContiguousTokensStore(languageIdCodec as ILanguageIdCodec);
        _debugBackgroundStates =
            TrackingTokenizationStateStore<IStateForTokenization>(
                _textModel.getLineCount());
        _clearDebugBackgroundTokenizer();
        _debugBackgroundTokenizer =
            tokenizationSupport.createBackgroundTokenizer(
                _textModel, _DebugBackgroundStore(this));
      } else {
        _debugBackgroundTokens = null;
        _debugBackgroundStates = null;
        _clearDebugBackgroundTokenizer();
      }
    }

    refreshAllVisibleLineTokens();
  }

  @override
  void handleDidChangeAttached() {
    _defaultBackgroundTokenizer?.handleChanges();
  }

  @override
  void handleDidChangeContent(Object e) {
    final IModelContentChangedEventForSyntaxTokenBackend event =
        e is IModelContentChangedEventForSyntaxTokenBackend
            ? e
            : _ModelContentChangedEventFromMap((e as Map).cast<String, dynamic>());
    if (event.isFlush) {
      // Don't fire the event, as the view might not have got the text change
      // event yet
      todoResetTokenization(false);
    } else if (!event.isEolChange) {
      // We don't have to do anything on an EOL change
      for (final IModelContentChange c in event.changes) {
        final (int eolCount, int firstLineLength, _, _) = countEOL(c.text);
        _tokens.acceptEdit(c.range, eolCount, firstLineLength);
        _debugBackgroundTokens?.acceptEdit(c.range, eolCount, firstLineLength);
      }
      _debugBackgroundStates?.acceptChanges(event.changes);

      if (_tokenizer != null) {
        _tokenizer!.store.acceptChanges(event.changes);
      }
      _defaultBackgroundTokenizer?.handleChanges();
    }
  }

  ({List<({int fromLineNumber, int toLineNumber})> changes}) _setTokens(
      List<ContiguousMultilineTokens> tokens) {
    final ({List<({int fromLineNumber, int toLineNumber})> changes}) result =
        _tokens.setMultilineTokens(tokens, _textModel);

    if (result.changes.isNotEmpty) {
      didChangeTokensEmitter.fire(<String, Object?>{
        'semanticTokensApplied': false,
        'ranges': result.changes,
      });
    }

    return (changes: result.changes);
  }

  void _setFontInfo(FontTokensUpdate changes) {
    didChangeFontTokensEmitter.fire(<String, Object?>{'changes': changes});
  }

  void refreshAllVisibleLineTokens() {
    final List<LineRange> ranges = LineRange.joinMany(
        _attachedViewStates.values.map((AttachedViewHandler s) => s.lineRanges)
            .toList());
    refreshRanges(ranges);
  }

  void refreshRanges(List<LineRange> ranges) {
    for (final LineRange range in ranges) {
      refreshRange(range.startLineNumber, range.endLineNumberExclusive - 1);
    }
  }

  void refreshRange(int startLineNumber, int endLineNumber) {
    if (_tokenizer == null) {
      return;
    }

    startLineNumber =
        startLineNumber < 1 ? 1 : (startLineNumber > _textModel.getLineCount()
            ? _textModel.getLineCount()
            : startLineNumber);
    endLineNumber = endLineNumber > _textModel.getLineCount()
        ? _textModel.getLineCount()
        : endLineNumber;

    final ContiguousMultilineTokensBuilder builder =
        ContiguousMultilineTokensBuilder();
    final ({bool heuristicTokens}) r =
        _tokenizer!.tokenizeHeuristically(builder, startLineNumber, endLineNumber);
    final ({List<({int fromLineNumber, int toLineNumber})> changes})
        changedTokens = _setTokens(builder.finalize());

    if (r.heuristicTokens) {
      // We overrode tokens with heuristically computed ones.
      // Because old states might get reused (thus stopping invalidation),
      // we have to explicitly request the tokens for the changed ranges again.
      for (final ({int fromLineNumber, int toLineNumber}) c
          in changedTokens.changes) {
        _requestBackgroundTokens(c.fromLineNumber, c.toLineNumber + 1);
      }
    }

    _defaultBackgroundTokenizer?.checkFinished();
  }

  @override
  void forceTokenization(int lineNumber) {
    final ContiguousMultilineTokensBuilder builder =
        ContiguousMultilineTokensBuilder();
    _tokenizer?.updateTokensUntilLine(builder, lineNumber);
    _setTokens(builder.finalize());
    _defaultBackgroundTokenizer?.checkFinished();
  }

  @override
  bool hasAccurateTokensForLine(int lineNumber) {
    if (_tokenizer == null) {
      return true;
    }
    return _tokenizer!.hasAccurateTokensForLine(lineNumber);
  }

  @override
  bool isCheapToTokenize(int lineNumber) {
    if (_tokenizer == null) {
      return true;
    }
    return _tokenizer!.isCheapToTokenize(lineNumber);
  }

  void _clearBackgroundTokenizer() {
    final Object? v = _backgroundTokenizer;
    _backgroundTokenizer = null;
    if (v != null) (v as dynamic).dispose();
  }

  void _clearDebugBackgroundTokenizer() {
    final Object? v = _debugBackgroundTokenizer;
    _debugBackgroundTokenizer = null;
    if (v != null) (v as dynamic).dispose();
  }

  void _requestBackgroundTokens(int startLineNumber, int stopLineNumber) {
    final Object? t = _backgroundTokenizer;
    if (t != null) (t as dynamic).requestTokens(startLineNumber, stopLineNumber);
  }

  @override
  LineTokens getLineTokens(int lineNumber) {
    final String lineText = _textModel.getLineContent(lineNumber);
    final LineTokens result = _tokens.getTokens(
        _textModel.getLanguageId(), lineNumber - 1, lineText);
    if (_debugBackgroundTokens != null &&
        _debugBackgroundStates != null &&
        _tokenizer != null) {
      if (_debugBackgroundStates!
                  .getFirstInvalidEndStateLineNumberOrMax() >
              lineNumber &&
          _tokenizer!.store.getFirstInvalidEndStateLineNumberOrMax() >
              lineNumber) {
        final LineTokens backgroundResult = _debugBackgroundTokens!.getTokens(
            _textModel.getLanguageId(), lineNumber - 1, lineText);
        final Object? dbg = _debugBackgroundTokenizer;
        if (!result.equals(backgroundResult) && dbg != null) {
          (dbg as dynamic).reportMismatchingTokens(lineNumber);
        }
      }
    }
    return result;
  }

  @override
  int getTokenTypeIfInsertingCharacter(
      int lineNumber, int column, String character) {
    if (_tokenizer == null) {
      return StandardTokenType.other;
    }

    final Position position =
        _textModel.validatePosition(Position(lineNumber, column));
    forceTokenization(position.lineNumber);
    return _tokenizer!.getTokenTypeIfInsertingCharacter(position, character);
  }

  @override
  List<LineTokens>? tokenizeLinesAt(int lineNumber, List<String> lines) {
    if (_tokenizer == null) {
      return null;
    }
    forceTokenization(lineNumber);
    return _tokenizer!.tokenizeLinesAt(lineNumber, lines);
  }

  @override
  bool get hasTokens => _tokens.hasTokens;
}

/// Debug background store (source: the second `createBackgroundTokenizer`
/// argument with only `setTokens`/`setFontInfo`/`setEndState`).
class _DebugBackgroundStore
    implements IBackgroundTokenizationStoreForTokenModel {
  _DebugBackgroundStore(this._backend);
  final TokenizerSyntaxTokenBackend _backend;

  @override
  void setTokens(List<ContiguousMultilineTokens> tokens) {
    _backend._debugBackgroundTokens
        ?.setMultilineTokens(tokens, _backend._textModel);
  }

  void setFontInfo(FontTokensUpdate changes) {
    _backend._setFontInfo(changes);
  }

  @override
  void backgroundTokenizationFinished() {
    // NO OP
  }

  void setEndState(int lineNumber, IStateForTokenization state) {
    _backend._debugBackgroundStates?.setEndState(lineNumber, state);
  }
}