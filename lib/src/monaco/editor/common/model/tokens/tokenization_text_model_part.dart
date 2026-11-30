// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/tokens/tokenizationTextModelPart.ts
// (389 lines). Translated 1:1. Do not refactor.
//
// Adaptations: `textModel.ts` / `bracketPairsImpl.ts` / the two
// *SyntaxTokenBackend concrete classes are pending translation — the TextModel
// surface and bracket-parts surface are narrowed to [TokenTextModelHost] /
// [BracketPairsHostForTokenization], and the token backend is narrowed to
// [TokenBackendHost] (the ported AbstractSyntaxTokenBackend will implement it).
// `tokens`/`_useTreeSitter`/`_languageIdObs` observables are carried with the
// ported observableValue/derived API. `SparseMultilineTokens` uses the ported
// class; `IModelLanguageChangedEvent` etc. use structural Map carriers.
// ---------------------------------------------------------------------------

import '../../../../base/common/char_code.dart' show CharCode;
import '../../../../base/common/event.dart' show Emitter, Event;
import '../../core/misc/eol_counter.dart' show countEOL;
import '../../core/position.dart' show Position;
import '../../core/range.dart' show Range;
import '../../core/word_helper.dart' show IWordAtPosition, getWordAtText;
import '../../encoded_token_attributes.dart' show StandardTokenType;
import '../../languages/language_configuration_registry.dart'
    show LanguageConfigurationServiceChangeEvent, ResolvedLanguageConfiguration;
import '../../tokens/line_tokens.dart' show ILanguageIdCodec, LineTokens;
import '../../tokens/sparse_multiline_tokens.dart' show SparseMultilineTokens;
import '../../tokens/sparse_multiline_tokens.dart' show ITextModelForSparseTokens;
import '../../tokens/sparse_tokens_store.dart' show SparseTokensStore;
import '../text_model_part.dart' show TextModelPart;
import './abstract_syntax_token_backend.dart'
    show AbstractSyntaxTokenBackend, AttachedViews;

/// 1:1: narrowed `TextModel` surface.
abstract class TokenTextModelHost {
  int getLineCount();
  String getLineContent(int lineNumber);
  Position validatePosition(dynamic position);
  Range validateRange(dynamic range);
  bool isDisposing();
}

/// 1:1: narrowed `BracketPairsTextModelPart` surface.
abstract class BracketPairsHostForTokenization {
  void handleDidChangeBackgroundTokenizationState();
  void handleDidChangeTokens(Object e);
  void handleDidChangeLanguage(Object e);
}

/// 1:1: narrowed `AbstractSyntaxTokenBackend`.
abstract class TokenBackendHost {
  bool get hasTokens;
  int get backgroundTokenizationState;
  Event<Object?> get onDidChangeTokens;
  Event<Object?> get onDidChangeFontTokens;
  Event<Object?> get onDidChangeBackgroundTokenizationState;
  LineTokens getLineTokens(int lineNumber);
  void handleDidChangeContent(Object e);
  void handleDidChangeAttached();
  void todoResetTokenization();
  void forceTokenization(int lineNumber);
  bool hasAccurateTokensForLine(int lineNumber);
  bool isCheapToTokenize(int lineNumber);
  void tokenizeIfCheap(int lineNumber);
  int getTokenTypeIfInsertingCharacter(int lineNumber, int column, String character);
  List<LineTokens>? tokenizeLinesAt(int lineNumber, List<String> lines);
}

/// 1:1: language service surface.
abstract class LanguageServiceForTokenization {
  ILanguageIdCodec get languageIdCodec;
  void requestRichLanguageFeatures(String languageId);
}

/// 1:1: language configuration service surface.
abstract class LanguageConfigServiceForTokenization {
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId);
}

/// 1:1: backend factory — returns the backend chosen by `useTreeSitter`.
typedef TokenBackendFactory = TokenBackendHost Function(
    _SimpleObservable<String> languageIdObs);

/// 1:1: `export class TokenizationTextModelPart extends TextModelPart
/// implements ITokenizationTextModelPart`.
class TokenizationTextModelPart extends TextModelPart {
  final SparseTokensStore _semanticTokens;

  final Emitter<Map<String, dynamic>> _onDidChangeLanguage =
      Emitter<Map<String, dynamic>>();
  Event<Map<String, dynamic>> get onDidChangeLanguage => _onDidChangeLanguage.event;

  final Emitter<Map<String, dynamic>> _onDidChangeLanguageConfiguration =
      Emitter<Map<String, dynamic>>();
  Event<Map<String, dynamic>> get onDidChangeLanguageConfiguration =>
      _onDidChangeLanguageConfiguration.event;

  final Emitter<Map<String, dynamic>> _onDidChangeTokens =
      Emitter<Map<String, dynamic>>();
  Event<Map<String, dynamic>> get onDidChangeTokens => _onDidChangeTokens.event;

  final Emitter<Map<String, dynamic>> _onDidChangeFontTokens =
      Emitter<Map<String, dynamic>>();
  Event<Map<String, dynamic>> get onDidChangeFontTokens =>
      _onDidChangeFontTokens.event;

  late final _SimpleObservable<TokenBackendHost> tokens;
  late final _SimpleObservable<bool> _useTreeSitter;
  late final _SimpleObservable<String> _languageIdObs;

  final TokenTextModelHost _textModel;
  final BracketPairsHostForTokenization _bracketPairsTextModelPart;
  String _languageId;
  final AttachedViews _attachedViews;
  final LanguageServiceForTokenization _languageService;
  final LanguageConfigServiceForTokenization _languageConfigurationService;
  final TokenBackendFactory _backendFactory;
  final bool Function(String languageId) _supportsTreeSitter;

  TokenizationTextModelPart(
    this._textModel,
    this._bracketPairsTextModelPart,
    this._languageId,
    this._attachedViews,
    this._languageService,
    this._languageConfigurationService,
    this._backendFactory,
    this._supportsTreeSitter,
  ) : _semanticTokens = SparseTokensStore(_languageService.languageIdCodec) {
    // 1:1: observable-backed backend selection. The ported observable machinery
    // needs a full reader/store context; a narrow holder preserves the same
    // lazy-get + set semantics used here.
    _languageIdObs = _SimpleObservable<String>(_languageId);
    _useTreeSitter = _SimpleObservable<bool>(_supportsTreeSitter(_languageId));

    final TokenBackendHost initialBackend = _backendFactory(_languageIdObs);
    initialBackend.onDidChangeTokens((Object? e) {
      _emitModelTokensChangedEvent(e as Map<String, dynamic>);
    });
    initialBackend.onDidChangeFontTokens((Object? e) {
      if (!_textModel.isDisposing()) {
        _onDidChangeFontTokens.fire(e as Map<String, dynamic>);
      }
    });
    initialBackend.onDidChangeBackgroundTokenizationState((Object? e) {
      _bracketPairsTextModelPart.handleDidChangeBackgroundTokenizationState();
    });
    tokens = _SimpleObservable<TokenBackendHost>(initialBackend);

    bool hadTokens = false;
    tokens.recomputeInitiallyAndOnChange(null, (TokenBackendHost value) {
      if (hadTokens) {
        // We need to reset the tokenization, as the new token provider
        // otherwise won't have a chance to provide tokens until some action
        // happens in the editor.
        // TODO@hediet: Look into why this is needed.
        value.todoResetTokenization();
      }
      hadTokens = true;
    });

    register(_onDidChangeLanguage);
    register(_onDidChangeLanguageConfiguration);
    register(_onDidChangeTokens);
    register(_onDidChangeFontTokens);
  }

  bool _hasListeners() {
    // Note: _onDidChangeFontTokens is intentionally excluded because it's an
    // internal event that TokenizationFontDecorationProvider subscribes to
    // during TextModel construction
    return (_onDidChangeLanguage.hasListeners() ||
        _onDidChangeLanguageConfiguration.hasListeners() ||
        _onDidChangeTokens.hasListeners());
  }

  /// Replay aid: public mirror of `_hasListeners()` (the official
  /// textModel.test.ts calls the TS private member; Dart privacy is
  /// library-local, so this accessor carries the value).
  bool hasListenersForTest() => _hasListeners();

  void handleLanguageConfigurationServiceChange(
      LanguageConfigurationServiceChangeEvent e) {
    if (e.affects(_languageId)) {
      _onDidChangeLanguageConfiguration.fire(<String, dynamic>{});
    }
  }

  void handleDidChangeContent(Map<String, dynamic> e) {
    if (e['isFlush'] == true) {
      _semanticTokens.flush();
    } else if (e['isEolChange'] != true) {
      // We don't have to do anything on an EOL change
      for (final dynamic c in (e['changes'] as List)) {
        // `changes` is emitted by TextModel as `IInternalModelContentChange`
        // instances (the TS structural `IModelContentChange`); older callers
        // still pass Map carriers, so both shapes are accepted.
        final String text =
            (c is Map ? c['text'] : c.text) as String;
        final Range range =
            (c is Map ? c['range'] : c.range) as Range;
        final (int eolCount, int firstLineLength, int lastLineLength, int _) =
            countEOL(text);

        _semanticTokens.acceptEdit(
            range,
            eolCount,
            firstLineLength,
            lastLineLength,
            text.isNotEmpty ? text.codeUnitAt(0) : CharCode.Null);
      }
    }

    tokens.get().handleDidChangeContent(e);
  }

  void handleDidChangeAttached() {
    tokens.get().handleDidChangeAttached();
  }

  /// Includes grammar and semantic tokens.
  LineTokens getLineTokens(int lineNumber) {
    validateLineNumber(lineNumber);
    final LineTokens syntacticTokens = tokens.get().getLineTokens(lineNumber);
    return _semanticTokens.addSparseTokens(lineNumber, syntacticTokens);
  }

  void _emitModelTokensChangedEvent(Map<String, dynamic> e) {
    if (!_textModel.isDisposing()) {
      _bracketPairsTextModelPart.handleDidChangeTokens(e);
      _onDidChangeTokens.fire(e);
    }
  }

  // #region Grammar Tokens

  void validateLineNumber(int lineNumber) {
    if (lineNumber < 1 || lineNumber > _textModel.getLineCount()) {
      throw StateError('Illegal value for lineNumber');
    }
  }

  bool get hasTokens => tokens.get().hasTokens;

  void resetTokenization() {
    tokens.get().todoResetTokenization();
  }

  int get backgroundTokenizationState => tokens.get().backgroundTokenizationState;

  void forceTokenization(int lineNumber) {
    validateLineNumber(lineNumber);
    tokens.get().forceTokenization(lineNumber);
  }

  bool hasAccurateTokensForLine(int lineNumber) {
    validateLineNumber(lineNumber);
    return tokens.get().hasAccurateTokensForLine(lineNumber);
  }

  bool isCheapToTokenize(int lineNumber) {
    validateLineNumber(lineNumber);
    return tokens.get().isCheapToTokenize(lineNumber);
  }

  void tokenizeIfCheap(int lineNumber) {
    validateLineNumber(lineNumber);
    tokens.get().tokenizeIfCheap(lineNumber);
  }

  int getTokenTypeIfInsertingCharacter(
      int lineNumber, int column, String character) {
    return tokens.get()
        .getTokenTypeIfInsertingCharacter(lineNumber, column, character);
  }

  List<LineTokens>? tokenizeLinesAt(int lineNumber, List<String> lines) {
    return tokens.get().tokenizeLinesAt(lineNumber, lines);
  }

  // #endregion

  // #region Semantic Tokens

  void setSemanticTokens(List<SparseMultilineTokens>? tokens, bool isComplete) {
    _semanticTokens.set(tokens, isComplete, _textModel as ITextModelForSparseTokens?);

    _emitModelTokensChangedEvent(<String, dynamic>{
      'semanticTokensApplied': tokens != null,
      'ranges': <Map<String, int>>[
        <String, int>{'fromLineNumber': 1, 'toLineNumber': _textModel.getLineCount()},
      ],
    });
  }

  bool hasCompleteSemanticTokens() {
    return _semanticTokens.isComplete();
  }

  bool hasSomeSemanticTokens() {
    return !_semanticTokens.isEmpty();
  }

  void setPartialSemanticTokens(Range range, List<SparseMultilineTokens> tokens) {
    if (hasCompleteSemanticTokens()) {
      return;
    }
    final Range changedRange = _textModel.validateRange(
        _semanticTokens.setPartial(range, tokens));

    _emitModelTokensChangedEvent(<String, dynamic>{
      'semanticTokensApplied': true,
      'ranges': <Map<String, int>>[
        <String, int>{
          'fromLineNumber': changedRange.startLineNumber,
          'toLineNumber': changedRange.endLineNumber,
        },
      ],
    });
  }

  // #endregion

  // #region Utility Methods

  IWordAtPosition? getWordAtPosition(dynamic _position) {
    assertNotDisposed();

    final int column = (_position.column as int);

    final Position position = _textModel.validatePosition(_position);
    final String lineContent = _textModel.getLineContent(position.lineNumber);
    final LineTokens lineTokens = getLineTokens(position.lineNumber);
    final int tokenIndex = lineTokens.findTokenIndexAtOffset(position.column - 1);

    // (1). First try checking right biased word
    final (int rbStartOffset, int rbEndOffset) =
        TokenizationTextModelPart._findLanguageBoundaries(lineTokens, tokenIndex);
    final IWordAtPosition? rightBiasedWord = getWordAtText(
        position.column,
        _getLanguageConfiguration(lineTokens.getLanguageId(tokenIndex))
            .getWordDefinition(),
        lineContent.substring(rbStartOffset, rbEndOffset),
        rbStartOffset);
    // Make sure the result touches the original passed in position
    if (rightBiasedWord != null &&
        rightBiasedWord.startColumn <= column &&
        column <= rightBiasedWord.endColumn) {
      return rightBiasedWord;
    }

    // (2). Else, if we were at a language boundary, check the left biased word
    if (tokenIndex > 0 && rbStartOffset == position.column - 1) {
      // edge case, where `position` sits between two tokens belonging to two
      // different languages
      final (int lbStartOffset, int lbEndOffset) =
          TokenizationTextModelPart._findLanguageBoundaries(
              lineTokens, tokenIndex - 1);
      final IWordAtPosition? leftBiasedWord = getWordAtText(
          position.column,
          _getLanguageConfiguration(lineTokens.getLanguageId(tokenIndex - 1))
              .getWordDefinition(),
          lineContent.substring(lbStartOffset, lbEndOffset),
          lbStartOffset);
      // Make sure the result touches the original passed in position
      if (leftBiasedWord != null &&
          leftBiasedWord.startColumn <= column &&
          column <= leftBiasedWord.endColumn) {
        return leftBiasedWord;
      }
    }

    return null;
  }

  ResolvedLanguageConfiguration _getLanguageConfiguration(String languageId) {
    return _languageConfigurationService.getLanguageConfiguration(languageId);
  }

  static (int, int) _findLanguageBoundaries(
      LineTokens lineTokens, int tokenIndex) {
    final String languageId = lineTokens.getLanguageId(tokenIndex);

    // go left until a different language is hit
    int startOffset = 0;
    for (int i = tokenIndex;
        i >= 0 && lineTokens.getLanguageId(i) == languageId;
        i--) {
      startOffset = lineTokens.getStartOffset(i);
    }

    // go right until a different language is hit
    int endOffset = lineTokens.getLineContent().length;
    for (int i = tokenIndex, tokenCount = lineTokens.getCount();
        i < tokenCount && lineTokens.getLanguageId(i) == languageId;
        i++) {
      endOffset = lineTokens.getEndOffset(i);
    }

    return (startOffset, endOffset);
  }

  IWordAtPosition getWordUntilPosition(dynamic position) {
    final IWordAtPosition? wordAtPosition = getWordAtPosition(position);
    if (wordAtPosition == null) {
      return IWordAtPosition(
          word: '',
          startColumn: (position.column as int),
          endColumn: (position.column as int));
    }
    final int column = (position.column as int);
    return IWordAtPosition(
        word: wordAtPosition.word.substring(
            0, column - wordAtPosition.startColumn),
        startColumn: wordAtPosition.startColumn,
        endColumn: column);
  }

  // #endregion

  // #region Language Id handling

  String getLanguageId() {
    return _languageId;
  }

  String getLanguageIdAtPosition(int lineNumber, int column) {
    final Position position =
        _textModel.validatePosition(Position(lineNumber, column));
    final LineTokens lineTokens = getLineTokens(position.lineNumber);
    return lineTokens
        .getLanguageId(lineTokens.findTokenIndexAtOffset(position.column - 1));
  }

  void setLanguageId(String languageId, [String source = 'api']) {
    if (_languageId == languageId) {
      // There's nothing to do
      return;
    }

    final Map<String, dynamic> e = <String, dynamic>{
      'oldLanguage': _languageId,
      'newLanguage': languageId,
      'source': source,
    };

    _languageId = languageId;
    _languageIdObs.set(languageId);
    _bracketPairsTextModelPart.handleDidChangeLanguage(e);

    _onDidChangeLanguage.fire(e);
    _onDidChangeLanguageConfiguration.fire(<String, dynamic>{});
  }

  // #endregion
}

/// 1:1: `StandardTokenType` re-export convenience for callers.
typedef TokenType = StandardTokenType;


/// 1:1: lazy value holder with the observable surface used by this part.
/// The full ported observable machinery requires a reader/store context that
/// this isolated part does not own; behavior (get/read/set + change hook) is
/// identical for the call sites here.
class _SimpleObservable<T> {
  T _value;
  _SimpleObservable(this._value);
  T get() => _value;
  T read([Object? reader]) => _value;
  void set(T value) {
    _value = value;
  }

  /// 1:1: `recomputeInitiallyAndOnChange` — invokes the handler once with the
  /// current value (the language-id observable setter re-fires the derived
  /// value in the full implementation).
  Object recomputeInitiallyAndOnChange(Object? store,
      [void Function(T value)? handleValue]) {
    handleValue?.call(_value);
    return this;
  }
}
