// TextModel: the document's state and its change notifications.
//
// 1:1 reference: `src/vs/editor/common/model/textModel.ts`. Monaco's `TextModel`
// is the public face of the buffer: it owns the `ITextBuffer`, exposes
// line/offset reads, applies edits, tracks decorations, and emits
// `onDidChangeContent`. `Document` already does all of that, so this file is the
// named layer rather than a second implementation:
//
//   TextModel          ← this file (state + events)
//     └─ Document      ← buffer + decorations + undo
//          └─ PieceTreeTextBuffer
//
// Why a thin wrapper at all: Monaco's layer names are load-bearing in the code
// that reads them (`TextModel` is what `TextModelResolverService` returns, what
// `IModelService` hands out). Keeping the name means a future port of those
// services has something to attach to, and it gives one obvious place for the
// model-level API that is *not* buffer-level (e.g. `getValueLengthInRange`,
// `pushEditOperations`) without widening `Document` further.
//
// What is intentionally absent: full tokenization (`textModelTokens.ts`), the
// bracket-pairs model part, and the `ModelService` registry. The decoration
// provider seam (`DecorationProvider`) covers bracket-pair / font-token
// providers at the model-query boundary; see `textbuffer/decoration_provider.dart`.
//
// Model-level capabilities that are not buffer reads live here, 1:1 with
// `textModel.ts`: `validatePosition` / `validateRange` / `isValidRange` /
// `modifyPosition` (surrogate-pair aware), `setValue` (fresh buffer, flush
// event, decorations/history reset), `createSnapshot` (chunk-coalescing
// `TextModelSnapshot`), `normalizeIndentation`, `mightContainRTL`,
// `getLinesContent`, `getCharacterCountInRange`, `findMatches` /
// `findNextMatch` / `findPreviousMatch`, `getValue` / `getValueLength` with EOL
// and BOM options, `getAlternativeVersionId`, `getOptions` / `updateOptions` /
// `detectIndentation` / `getFormattingOptions`, `setEOL` / `pushEOL` /
// `getEndOfLineSequence` with EOL-change events, the model-level decoration
// queries and `changeDecorations` accessor, `getCustomLineHeightsDecorations*`,
// `getFontDecorationsInRange`, `getLineInjectedText` / `LineInjectedText`, and
// the `trimAutoWhitespace` execution path of `pushEditOperations`. Their
// expectations are frozen from the real Upstream runtime in
// `test/monaco/textbuffer/reference/`.


import 'text_model_tokens.dart';
import '../language/tokenization/tokenization_types.dart'
    show TokenizedToken, TokenizationSupport;
import '../textbuffer/decorations.dart'
    show
        DecorationChangeAccessor,
        DecorationSpec,
        ModelDecoration,
        ModelDecorationsChangedEvent;
import '../textbuffer/decoration_provider.dart' show DecorationProvider;
import '../textbuffer/document.dart'
    show Document, DocumentContentChange, DocumentContentChangedEvent;
import '../textbuffer/line_injected_text.dart';
import '../textbuffer/indentation.dart' as indentation;
import '../textbuffer/indentation_guesser.dart'
    show GuessedIndentation, guessIndentation;
import '../textbuffer/interval_tree.dart'
    show DecorationOptionsLike, IntervalNode;
import '../textbuffer/model_types.dart'
    show IValidEditOperation, ValidAnnotatedEditOperation;
import '../textbuffer/model_options.dart'
    show
        FormattingOptions,
        ModelOptionsChangedEvent,
        TextModelResolvedOptions,
        TextModelUpdateOptions;
import '../textbuffer/piece_tree_types.dart'
    show
        DefaultEndOfLine,
        EndOfLinePreference,
        FindMatch,
        ITextSnapshot;
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import '../textbuffer/selection.dart';
import '../textbuffer/strings.dart' show isHighSurrogate;
import '../textbuffer/text_model_search.dart'
    show SearchParams, SearchableModel, TextModelSearch, limitFindCount;

export '../textbuffer/document.dart'
    show DocumentContentChange, DocumentContentChangedEvent;
export '../textbuffer/model_options.dart'
    show
        FormattingOptions,
        ModelOptionsChangedEvent,
        TextModelResolvedOptions,
        TextModelUpdateOptions;
export '../textbuffer/decorations.dart'
    show
        DecorationChangeAccessor,
        DecorationSpec,
        MinimapPosition,
        ModelDecoration,
        ModelDecorationInjectedTextOptions,
        ModelDecorationMinimapOptions,
        ModelDecorationOverviewRulerOptions,
        ModelDecorationsChangedEvent,
        OverviewRulerLane;
export '../textbuffer/interval_tree.dart' show DecorationOptionsLike;
export '../textbuffer/piece_tree_types.dart' show EndOfLineSequence;
export '../textbuffer/line_injected_text.dart'
    show FixedWidthInjectedTextRange, LineInjectedText;
export '../textbuffer/decoration_provider.dart'
    show
        BracketPairDecorationInfo,
        BracketsInRangeProvider,
        ColorizedBracketPairsDecorationProvider,
        DecorationProvider,
        FontTokenAnnotation,
        TokenizationFontDecorationProvider;

/// 1:1: `TextModel` — document state plus `onDidChangeContent`.
///
/// A single model may be attached to several view models; each view model listens
/// here for changes. That relationship is why this layer exists separately from
/// `Document`: `Document` is the storage contract, `TextModel` is the state
/// contract shared by every view.
class TextModel implements SearchableModel {
  TextModel._(
    this._document,
    this._options, {
    DecorationProvider? decorationProvider,
    DecorationProvider? fontTokenDecorationProvider,
  })  : _decorationProvider = decorationProvider,
        _fontTokenDecorationProvider = fontTokenDecorationProvider {
    // 1:1: the model owns its buffer, so its resolved `trimAutoWhitespace`
    // option is what the buffer records auto-whitespace candidates with.
    _document.trimAutoWhitespace = _options.trimAutoWhitespace;
  }

  /// Model-level tokenization part (`ITokenizationTextModelPart`).
  ///
  /// Lazy: it only allocates its caches once a tokenizer support is installed
  /// ([setTokensProvider]) or tokens are requested; a model with no support
  /// reports empty token streams like upstream's `nullTokenize`.
  late final TextModelTokenization _tokenization = TextModelTokenization(this);

  /// 1:1: `getLanguageId()`.
  String _languageId = 'plaintext';

  final List<void Function(String languageId)> _languageListeners =
      <void Function(String languageId)>[];

  /// Creates a model over [text].
  ///
  /// 1:1: `TextModel.createFromString` (the common standalone path).
  ///
  /// The model options follow `TextModel.DEFAULT_CREATION_OPTIONS` /
  /// `EDITOR_MODEL_DEFAULTS`: `tabSize: 4, indentSize: 4, insertSpaces: true,
  /// detectIndentation: false, trimAutoWhitespace: true, defaultEOL: LF`. When
  /// [detectIndentation] is true the options are guessed from [text] with the
  /// same `guessIndentation` algorithm Upstream's `resolveOptions` uses, and
  /// `indentSize` resolves to `'tabSize'`.
  ///
  /// [indentSize] accepts an `int` or the literal `'tabSize'` (1:1 with
  /// Upstream's `number | 'tabSize'`).
  factory TextModel.createFromString(
    String text, {
    int defaultEOL = DefaultEndOfLine.lf,
    int tabSize = 4,
    Object indentSize = 4,
    bool insertSpaces = true,
    bool detectIndentation = false,
    bool trimAutoWhitespace = true,
    DecorationProvider? decorationProvider,
    DecorationProvider? fontTokenDecorationProvider,
    String? languageId,
  }) {
    final Document document = Document.create(text, defaultEOL: defaultEOL);
    final TextModel model = TextModel._(
      document,
      _resolveOptions(
        document,
        tabSize: tabSize,
        indentSize: indentSize,
        insertSpaces: insertSpaces,
        detectIndentation: detectIndentation,
        trimAutoWhitespace: trimAutoWhitespace,
        defaultEOL: defaultEOL,
      ),
      decorationProvider: decorationProvider,
      fontTokenDecorationProvider: fontTokenDecorationProvider,
    );
    if (languageId != null) model._languageId = languageId;
    return model;
  }

  /// Wraps an existing document (used by tests and by the view layers).
  ///
  /// [defaultEOL] defaults to the document's creation default so `setValue`
  /// keeps using the same fallback EOL as the wrapped document.
  factory TextModel.wrap(
    Document document, {
    int tabSize = 4,
    Object indentSize = 4,
    bool insertSpaces = true,
    bool detectIndentation = false,
    bool trimAutoWhitespace = true,
    int? defaultEOL,
    DecorationProvider? decorationProvider,
    DecorationProvider? fontTokenDecorationProvider,
    String? languageId,
  }) {
    final TextModel model = TextModel._(
      document,
      _resolveOptions(
        document,
        tabSize: tabSize,
        indentSize: indentSize,
        insertSpaces: insertSpaces,
        detectIndentation: detectIndentation,
        trimAutoWhitespace: trimAutoWhitespace,
        defaultEOL: defaultEOL ?? document.defaultEOL,
      ),
      decorationProvider: decorationProvider,
      fontTokenDecorationProvider: fontTokenDecorationProvider,
    );
    if (languageId != null) model._languageId = languageId;
    return model;
  }

  /// 1:1: `TextModel.resolveOptions(textBuffer, options)`.
  static TextModelResolvedOptions _resolveOptions(
    Document document, {
    required int tabSize,
    required Object indentSize,
    required bool insertSpaces,
    required bool detectIndentation,
    required bool trimAutoWhitespace,
    required int defaultEOL,
  }) {
    if (detectIndentation) {
      final GuessedIndentation guessed =
          guessIndentation(document, tabSize, insertSpaces);
      return TextModelResolvedOptions(
        tabSize: guessed.tabSize,
        indentSize: 'tabSize',
        insertSpaces: guessed.insertSpaces,
        defaultEOL: defaultEOL,
        trimAutoWhitespace: trimAutoWhitespace,
      );
    }
    return TextModelResolvedOptions(
      tabSize: tabSize,
      indentSize: indentSize,
      insertSpaces: insertSpaces,
      defaultEOL: defaultEOL,
      trimAutoWhitespace: trimAutoWhitespace,
    );
  }

  final Document _document;
  TextModelResolvedOptions _options;

  /// 1:1: `_decorationProvider` — computed decorations merged into the model's
  /// decoration queries (bracket-pair colorization upstream). Null when no
  /// provider was supplied.
  DecorationProvider? _decorationProvider;

  /// 1:1: `_fontTokenDecorationsProvider` — font/line-height decorations from
  /// tokenization, merged into the model's queries.
  DecorationProvider? _fontTokenDecorationProvider;

  /// The bracket-pair / generic decoration provider merged into model queries.
  DecorationProvider? get decorationProvider => _decorationProvider;
  set decorationProvider(DecorationProvider? value) =>
      _decorationProvider = value;

  /// The font-token decoration provider merged into model queries.
  DecorationProvider? get fontTokenDecorationProvider =>
      _fontTokenDecorationProvider;
  set fontTokenDecorationProvider(DecorationProvider? value) =>
      _fontTokenDecorationProvider = value;

  /// The underlying storage. View models read lines from here.
  Document get document => _document;

  /// Effective `indentSize` option used by [normalizeIndentation].
  int get indentSize => _options.indentSize;

  /// Effective `insertSpaces` option used by [normalizeIndentation].
  bool get insertSpaces => _options.insertSpaces;

  // ---------------------------------------------------------------------------
  // Identity and version
  // ---------------------------------------------------------------------------

  /// 1:1: `getVersionId()` — monotonic, bumped once per applied edit batch.
  ///
  /// Upstream model versions start at 1 (a fresh `TextModel` is at version 1 and
  /// its first edit yields version 2). `Document`'s internal counter starts at
  /// 0, so the wrapper presents `document.getVersionId() + 1` and shifts event
  /// versions the same way.
  int getVersionId() => _document.getVersionId() + 1;

  /// 1:1: `getAlternativeVersionId()`.
  ///
  /// Unlike [getVersionId] this can go down on undo and forward again on redo:
  /// it tracks "the same visual state" so view caches can be reused. `Document`
  /// tracks it 0-based, so the wrapper presents +1 (a fresh model is at 1).
  int getAlternativeVersionId() => _document.getAlternativeVersionId() + 1;

  /// 1:1: `getLanguageId()`.
  String get languageId => _languageId;

  /// 1:1: `setLanguage(languageId)`.
  ///
  /// Fires the language listeners and invalidates the token store, whose
  /// tokenizer support belongs to the previous language.
  void setLanguage(String languageId) {
    if (_languageId == languageId) return;
    _languageId = languageId;
    _tokenization.resetTokenization();
    for (final void Function(String) listener
        in List<void Function(String)>.of(_languageListeners)) {
      listener(languageId);
    }
  }

  /// Registers a listener for [setLanguage].
  void addLanguageListener(void Function(String languageId) listener) =>
      _languageListeners.add(listener);

  /// Removes a language listener.
  void removeLanguageListener(void Function(String languageId) listener) =>
      _languageListeners.remove(listener);

  // ---------------------------------------------------------------------------
  // Tokenization (`ITokenizationTextModelPart`).
  // ---------------------------------------------------------------------------

  /// The model's tokenization part.
  TextModelTokenization get tokenization => _tokenization;

  /// 1:1: `setTokensProvider()`; null disables tokenization.
  void setTokensProvider(TokenizationSupport? support) =>
      _tokenization.setTokensProvider(support);

  /// 1:1: `setTokens()` test seam.
  void setTokensForTesting(int lineNumber, List<TokenizedToken> tokens) =>
      _tokenization.setTokens(lineNumber, tokens);

  /// 1:1: `getLineTokens(lineNumber)`.
  ModelLineTokens getLineTokens(int lineNumber) =>
      _tokenization.getLineTokens(lineNumber);

  /// 1:1: `onDidChangeTokens`.
  void addTokenChangeListener(
    void Function(ModelTokensChangedEvent event) listener,
  ) =>
      _tokenization.addTokenChangeListener(listener);

  /// Removes a listener added with [addTokenChangeListener].
  void removeTokenChangeListener(
    void Function(ModelTokensChangedEvent event) listener,
  ) =>
      _tokenization.removeTokenChangeListener(listener);

  // ---------------------------------------------------------------------------
  // Options
  // ---------------------------------------------------------------------------

  /// 1:1: `getOptions()` — the resolved model options.
  TextModelResolvedOptions getOptions() => _options;

  /// 1:1: `getFormattingOptions()`.
  ///
  /// Reports `indentSize` as `tabSize` (1:1 with Upstream:
  /// `{ tabSize: this._options.indentSize, insertSpaces: this._options.insertSpaces }`).
  FormattingOptions getFormattingOptions() => FormattingOptions(
        tabSize: _options.indentSize,
        insertSpaces: _options.insertSpaces,
      );

  /// 1:1: `updateOptions(newOpts)`.
  ///
  /// Unspecified fields keep their current value. When `indentSize` is
  /// currently `'tabSize'` and the update only moves `tabSize`, `indentSize`
  /// follows it. A no-op update (resolved options equal) emits no event.
  void updateOptions(TextModelUpdateOptions newOpts) {
    final int tabSize = newOpts.tabSize ?? _options.tabSize;
    final Object indentSize = newOpts.indentSize ?? _options.originalIndentSize;
    final bool insertSpaces = newOpts.insertSpaces ?? _options.insertSpaces;
    final bool trimAutoWhitespace =
        newOpts.trimAutoWhitespace ?? _options.trimAutoWhitespace;

    final TextModelResolvedOptions next = TextModelResolvedOptions(
      tabSize: tabSize,
      indentSize: indentSize,
      insertSpaces: insertSpaces,
      defaultEOL: _options.defaultEOL,
      trimAutoWhitespace: trimAutoWhitespace,
    );

    if (_options.equals(next)) return;

    final ModelOptionsChangedEvent event = _options.createChangeEvent(next);
    _options = next;
    _document.trimAutoWhitespace = trimAutoWhitespace;
    for (final void Function(ModelOptionsChangedEvent) listener
        in List<void Function(ModelOptionsChangedEvent)>.of(
            _optionsListeners)) {
      listener(event);
    }
  }

  /// 1:1: `detectIndentation(defaultInsertSpaces, defaultTabSize)`.
  ///
  /// Guesses the document's indentation and applies it via [updateOptions]
  /// (`insertSpaces`, `tabSize`, and `indentSize = tabSize`). Emits
  /// `onDidChangeOptions` only when the resolved options actually changed.
  void detectIndentation(bool defaultInsertSpaces, int defaultTabSize) {
    final GuessedIndentation guessed =
        guessIndentation(_document, defaultTabSize, defaultInsertSpaces);
    updateOptions(TextModelUpdateOptions(
      insertSpaces: guessed.insertSpaces,
      tabSize: guessed.tabSize,
      indentSize: guessed.tabSize,
    ));
  }

  final List<void Function(ModelOptionsChangedEvent)> _optionsListeners =
      <void Function(ModelOptionsChangedEvent)>[];

  /// 1:1: `onDidChangeOptions`.
  void onDidChangeOptions(
      void Function(ModelOptionsChangedEvent event) listener) {
    _optionsListeners.add(listener);
  }

  /// Removes a listener added with [onDidChangeOptions].
  void removeOnDidChangeOptions(
      void Function(ModelOptionsChangedEvent event) listener) {
    _optionsListeners.remove(listener);
  }

  // ---------------------------------------------------------------------------
  // Reads
  // ---------------------------------------------------------------------------

  /// 1:1: `getLineCount()`.
  @override
  int getLineCount() => _document.getLineCount();

  /// 1:1: `getLineContent(lineNumber)`.
  @override
  String getLineContent(int lineNumber) => _document.getLineContent(lineNumber);

  /// 1:1: `getLineLength(lineNumber)`.
  int getLineLength(int lineNumber) => _document.getLineLength(lineNumber);

  /// 1:1: `getLineMaxColumn(lineNumber)`.
  @override
  int getLineMaxColumn(int lineNumber) =>
      _document.getLineMaxColumn(lineNumber);

  /// 1:1: `getLineMinColumn(lineNumber)`.
  int getLineMinColumn(int lineNumber) => 1;

  /// 1:1: `getLineFirstNonWhitespaceColumn(lineNumber)`.
  int getLineFirstNonWhitespaceColumn(int lineNumber) =>
      _document.getLineFirstNonWhitespaceColumn(lineNumber);

  /// 1:1: `getLineLastNonWhitespaceColumn(lineNumber)`.
  int getLineLastNonWhitespaceColumn(int lineNumber) =>
      _document.getLineLastNonWhitespaceColumn(lineNumber);

  /// 1:1: `getLinesContent()`.
  List<String> getLinesContent() => _document.getLinesContent();

  /// 1:1: `getEOL()`.
  @override
  String getEOL() => _document.getEOL();

  /// 1:1: `getEndOfLineSequence()` — `EndOfLineSequence.lf` (0) or `.crlf` (1).
  int getEndOfLineSequence() => _document.getEndOfLineSequence();

  /// 1:1: `setEOL(eol)` — changes the EOL without recording it on the undo
  /// stack.
  ///
  /// A switch emits one content-change event with `isEolChange: true`, the new
  /// [TextModelContentChangedEvent.eol], and a single full-model replacement
  /// change; version and alternative version advance. Decorations keep their
  /// line/column ranges and their offsets are recomputed. Setting the current
  /// EOL again is a no-op (no event, no version bump).
  void setEOL(int eol) => _document.setEOL(eol);

  /// 1:1: `pushEOL(eol)` — preferred EOL switch: records the change on the undo
  /// stack (appending to the current edit group when one is open).
  ///
  /// [eol] must be [EndOfLineSequence.lf] or [EndOfLineSequence.crlf]; setting
  /// the current EOL is a no-op.
  void pushEOL(int eol) => _document.pushEOL(eol);

  /// 1:1: `getOffsetAt(lineNumber, column)`.
  @override
  int getOffsetAt(int lineNumber, int column) =>
      _document.getOffsetAt(lineNumber, column);

  /// 1:1: `getPositionAt(offset)`.
  @override
  Position getPositionAt(int offset) => _document.getPositionAt(offset);

  /// 1:1: `getFullModelRange()`.
  Range getFullModelRange() => _document.getFullModelRange();

  /// 1:1: `getValueInRange(range, eol)`.
  ///
  /// The range is validated first (clamped to the document, surrogate pairs
  /// expanded), 1:1 with `TextModel.getValueInRange`.
  @override
  String getValueInRange(Range range,
          [int eol = EndOfLinePreference.textDefined]) =>
      _document.getValueInRange(validateRange(range), eol);

  /// 1:1: `getValueLengthInRange(range, eol)`.
  ///
  /// Offsets use the text EOL, so a cross-line range needs compensation when
  /// the requested EOL differs in length from the document's EOL (1:1 with
  /// `PieceTreeTextBuffer.getValueLengthInRange`).
  int getValueLengthInRange(Range range,
          [int eol = EndOfLinePreference.textDefined]) =>
      _document.getValueLengthInRange(validateRange(range), eol);

  /// 1:1: `getCharacterCountInRange(range, eol)`.
  ///
  /// Counts user-perceived characters (a surrogate pair is one character)
  /// instead of UTF-16 code units.
  int getCharacterCountInRange(Range range,
          [int eol = EndOfLinePreference.textDefined]) =>
      _document.getCharacterCountInRange(validateRange(range), eol);

  /// 1:1: `getValue()`.
  ///
  /// Accepts the Upstream optional `eol` and `preserveBOM` arguments; the
  /// model's stored BOM is only prepended when [preserveBOM] is true.
  String getValue([
    int eol = EndOfLinePreference.textDefined,
    bool preserveBOM = false,
  ]) {
    final String value = getValueInRange(getFullModelRange(), eol);
    return preserveBOM ? _document.getBOM() + value : value;
  }

  /// 1:1: `getValueLength(eol, preserveBOM)`.
  int getValueLength([
    int eol = EndOfLinePreference.textDefined,
    bool preserveBOM = false,
  ]) {
    final int length = getValueLengthInRange(getFullModelRange(), eol);
    return preserveBOM ? _document.getBOM().length + length : length;
  }

  /// 1:1: `mightContainRTL()`.
  bool mightContainRTL() => _document.mightContainRTL();

  /// 1:1: `mightContainNonBasicASCII()`.
  bool mightContainNonBasicASCII() => _document.mightContainNonBasicASCII();

  /// 1:1: `mightContainUnusualLineTerminators()`.
  bool mightContainUnusualLineTerminators() =>
      _document.mightContainUnusualLineTerminators();

  /// 1:1: `createSnapshot(preserveBOM)`.
  ///
  /// Wraps the buffer snapshot in a [TextModelSnapshot], which coalesces the
  /// buffer's per-piece chunks and suppresses the empty first chunk upstream's
  /// `TextModelSnapshot` suppresses (an empty model reads `null`).
  ITextSnapshot createSnapshot([bool preserveBOM = false]) =>
      TextModelSnapshot(_document.createSnapshot(preserveBOM));

  // ---------------------------------------------------------------------------
  // Position / range validation and indentation
  // ---------------------------------------------------------------------------

  /// 1:1: `validatePosition(position)`.
  ///
  /// Clamps out-of-document positions and, when a position falls between the
  /// two code units of a high/low surrogate pair, moves it before the pair.
  ///
  /// Dart difference: [IPosition] is integer-typed, so Upstream's NaN and
  /// fractional inputs have no representation in this port. The clamping rules
  /// for all representable inputs are the same; see the reference README for
  /// the Upstream cases that cannot be ported.
  Position validatePosition(IPosition position) {
    if (position is Position &&
        _isValidPosition(position.lineNumber, position.column,
            surrogatePairs: true)) {
      return position;
    }
    return _validatePosition(position.lineNumber, position.column,
        surrogatePairs: true);
  }

  /// 1:1: `isValidRange(range)`.
  bool isValidRange(Range range) => _isValidRange(range, surrogatePairs: true);

  /// 1:1: `validateRange(range)`.
  ///
  /// Clamps both corners and expands a range that starts or ends inside a
  /// surrogate pair so it always covers the whole pair. A collapsed range
  /// inside a pair is moved before the pair instead of being expanded.
  Range validateRange(IRange range) {
    if (range is Range && _isValidRange(range, surrogatePairs: true)) {
      return range;
    }

    final Position start = _validatePosition(
        range.startLineNumber, range.startColumn,
        surrogatePairs: false);
    final Position end = _validatePosition(
        range.endLineNumber, range.endColumn,
        surrogatePairs: false);
    final int startLineNumber = start.lineNumber;
    final int startColumn = start.column;
    final int endLineNumber = end.lineNumber;
    final int endColumn = end.column;

    final bool startInsideSurrogatePair = _isInsideSurrogatePair(
        startLineNumber, startColumn,
        endColumnCheck: false);
    final bool endInsideSurrogatePair = _isInsideSurrogatePair(
        endLineNumber, endColumn,
        endColumnCheck: true);

    if (!startInsideSurrogatePair && !endInsideSurrogatePair) {
      return Range(startLineNumber, startColumn, endLineNumber, endColumn);
    }

    if (startLineNumber == endLineNumber && startColumn == endColumn) {
      // Do not expand a collapsed range, simply move it before the pair.
      return Range(
          startLineNumber, startColumn - 1, endLineNumber, endColumn - 1);
    }

    if (startInsideSurrogatePair && endInsideSurrogatePair) {
      return Range(startLineNumber, startColumn - 1, endLineNumber, endColumn + 1);
    }

    if (startInsideSurrogatePair) {
      return Range(startLineNumber, startColumn - 1, endLineNumber, endColumn);
    }

    return Range(startLineNumber, startColumn, endLineNumber, endColumn + 1);
  }

  /// 1:1: `modifyPosition(rawPosition, offset)`.
  ///
  /// Moves [offset] UTF-16 code units from [rawPosition] and clamps the result
  /// to the document.
  Position modifyPosition(IPosition rawPosition, int offset) {
    final int candidate =
        getOffsetAt(rawPosition.lineNumber, rawPosition.column) + offset;
    final int length = _document.getLength();
    return getPositionAt(
        candidate < 0 ? 0 : (candidate > length ? length : candidate));
  }

  /// 1:1: `normalizeIndentation(str)`.
  ///
  /// Re-emits the leading whitespace run according to the model's
  /// `indentSize`/`insertSpaces` options; the rest of the string is untouched.
  String normalizeIndentation(String str) =>
      indentation.normalizeIndentation(
          str, _options.indentSize, _options.insertSpaces);

  bool _isValidPosition(int lineNumber, int column,
      {required bool surrogatePairs}) {
    if (lineNumber < 1 || column < 1) return false;
    if (lineNumber > getLineCount()) return false;
    if (column == 1) return true;
    final int maxColumn = getLineMaxColumn(lineNumber);
    if (column > maxColumn) return false;
    if (surrogatePairs) {
      final int charCodeBefore =
          getLineContent(lineNumber).codeUnitAt(column - 2);
      if (isHighSurrogate(charCodeBefore)) return false;
    }
    return true;
  }

  bool _isValidRange(IRange range, {required bool surrogatePairs}) {
    if (!_isValidPosition(range.startLineNumber, range.startColumn,
        surrogatePairs: false)) {
      return false;
    }
    if (!_isValidPosition(range.endLineNumber, range.endColumn,
        surrogatePairs: false)) {
      return false;
    }
    if (!surrogatePairs) return true;
    return !_isInsideSurrogatePair(range.startLineNumber, range.startColumn,
            endColumnCheck: false) &&
        !_isInsideSurrogatePair(range.endLineNumber, range.endColumn,
            endColumnCheck: true);
  }

  /// Whether [column] on [lineNumber] sits just after a high surrogate and
  /// therefore inside a high/low pair.
  ///
  /// Upstream checks the start unconditionally once `column > 1`, while the
  /// end check only applies when `endColumn <= lineLength` (an end-of-line
  /// position is never "inside" the pair).
  bool _isInsideSurrogatePair(int lineNumber, int column,
      {required bool endColumnCheck}) {
    if (column <= 1) return false;
    final int lineLength = getLineLength(lineNumber);
    if (endColumnCheck && column > lineLength) return false;
    return isHighSurrogate(getLineContent(lineNumber).codeUnitAt(column - 2));
  }

  Position _validatePosition(int rawLineNumber, int rawColumn,
      {required bool surrogatePairs}) {
    final int lineCount = getLineCount();
    if (rawLineNumber < 1) return const Position(1, 1);
    if (rawLineNumber > lineCount) {
      return Position(lineCount, getLineMaxColumn(lineCount));
    }
    final int lineNumber = rawLineNumber;
    if (rawColumn <= 1) return Position(lineNumber, 1);
    final int maxColumn = getLineMaxColumn(lineNumber);
    if (rawColumn >= maxColumn) return Position(lineNumber, maxColumn);
    if (surrogatePairs) {
      final int charCodeBefore =
          getLineContent(lineNumber).codeUnitAt(rawColumn - 2);
      if (isHighSurrogate(charCodeBefore)) {
        return Position(lineNumber, rawColumn - 1);
      }
    }
    return Position(lineNumber, rawColumn);
  }

  // ---------------------------------------------------------------------------
  // Edits
  // ---------------------------------------------------------------------------

  /// 1:1: `setValue(value)`.
  ///
  /// [value] is either a [String] or an [ITextSnapshot] (read to the end).
  /// Replaces the whole text with a fresh buffer (re-detecting EOL/BOM),
  /// destroys all decorations and undo history, increments the version and
  /// emits one flush content-change event. As with the rest of this wrapper,
  /// listeners registered through [onDidChangeContent] only fire once
  /// [attach] has wired the document.
  void setValue(Object value) {
    final String text;
    if (value is String) {
      text = value;
    } else if (value is ITextSnapshot) {
      text = _readSnapshot(value);
    } else {
      throw ArgumentError.value(
          value, 'value', 'Expected a String or an ITextSnapshot');
    }
    _document.setValue(text);
  }

  static String _readSnapshot(ITextSnapshot snapshot) {
    final StringBuffer buffer = StringBuffer();
    String? chunk = snapshot.read();
    while (chunk != null) {
      buffer.write(chunk);
      chunk = snapshot.read();
    }
    return buffer.toString();
  }

  /// 1:1: `pushEditOperations(beforeCursorState, operations, cursorStateComputer)`
  /// — records undo and returns the derived cursor state.
  ///
  /// This is where Upstream's `trimAutoWhitespace` execution path lives: when
  /// the option is on and the previous buffer edit recorded candidates (lines
  /// that became whitespace-only through `isAutoWhitespaceEdit` operations),
  /// the candidates are appended as trailing delete operations before the edit
  /// is applied. The candidate lines are skipped when the incoming edits make
  /// trimming unsafe:
  ///  * when `beforeCursorState` is supplied and an incoming edit is not on any
  ///    cursor's line (Upstream's auto-formatter heuristic), nothing is trimmed;
  ///  * when an incoming edit touches the candidate line, except the two
  ///    "insert a newline right before/after the candidate" cases.
  ///
  /// The candidates from this edit replace the previous ones (1:1 with
  /// `_doApplyEdits` assigning `_trimAutoWhitespaceLines`).
  List<Selection>? pushEditOperations(
    List<Selection>? beforeCursorState,
    List<ValidAnnotatedEditOperation> operations,
    List<Selection>? Function(List<IValidEditOperation>)? cursorStateComputer,
  ) {
    final List<ValidAnnotatedEditOperation> effectiveOperations =
        _withTrimAutoWhitespace(beforeCursorState, operations);
    return _document.pushEditOperations(
        beforeCursorState, effectiveOperations, cursorStateComputer);
  }

  /// 1:1: the trim-edit half of `TextModel._pushEditOperations`.
  ///
  /// Returns [operations] unchanged (same list) when nothing needs trimming.
  List<ValidAnnotatedEditOperation> _withTrimAutoWhitespace(
    List<Selection>? beforeCursorState,
    List<ValidAnnotatedEditOperation> operations,
  ) {
    final List<int>? trimCandidates = _document.trimAutoWhitespaceLineNumbers;
    if (!_options.trimAutoWhitespace || trimCandidates == null) {
      return operations;
    }

    // Upstream validates incoming ranges before running the heuristic.
    final List<Range> incomingRanges = <Range>[
      for (final ValidAnnotatedEditOperation op in operations)
        validateRange(op.range),
    ];

    // Auto-formatters may move ranges; only trim when every edit is near a
    // cursor, so formatting far from the cursor does not eat whitespace.
    bool editsAreNearCursors = true;
    if (beforeCursorState != null) {
      for (final Selection sel in beforeCursorState) {
        bool foundEditNearSel = false;
        for (final Range editRange in incomingRanges) {
          final bool selIsAbove = editRange.startLineNumber > sel.endLineNumber;
          final bool selIsBelow = sel.startLineNumber > editRange.endLineNumber;
          if (!selIsAbove && !selIsBelow) {
            foundEditNearSel = true;
            break;
          }
        }
        if (!foundEditNearSel) {
          editsAreNearCursors = false;
          break;
        }
      }
    }

    final List<ValidAnnotatedEditOperation> result =
        List<ValidAnnotatedEditOperation>.of(operations);
    if (editsAreNearCursors) {
      for (final int trimLineNumber in trimCandidates) {
        final int maxLineColumn = getLineMaxColumn(trimLineNumber);
        bool allowTrimLine = true;
        for (int j = 0; j < operations.length; j++) {
          final Range editRange = incomingRanges[j];
          final String? editText = operations[j].text;
          if (trimLineNumber < editRange.startLineNumber ||
              trimLineNumber > editRange.endLineNumber) {
            // `trimLine` is completely outside this edit.
            continue;
          }
          // At this point editRange.startLineNumber <= trimLine
          // <= editRange.endLineNumber.
          if (trimLineNumber == editRange.startLineNumber &&
              editRange.startColumn == maxLineColumn &&
              editRange.isEmptyRange() &&
              editText != null &&
              editText.isNotEmpty &&
              editText.codeUnitAt(0) == 0x0A /* \n */) {
            // Inserts a new line (and maybe other text) after `trimLine`.
            continue;
          }
          if (trimLineNumber == editRange.startLineNumber &&
              editRange.startColumn == 1 &&
              editRange.isEmptyRange() &&
              editText != null &&
              editText.isNotEmpty &&
              editText.codeUnitAt(editText.length - 1) == 0x0A /* \n */) {
            // Inserts a new line (and maybe other text) before `trimLine`.
            continue;
          }
          // Looks like trimming would interfere with an incoming edit.
          allowTrimLine = false;
          break;
        }
        if (allowTrimLine) {
          result.add(ValidAnnotatedEditOperation(
            null,
            Range(trimLineNumber, 1, trimLineNumber, maxLineColumn),
            null,
            false,
            false,
            false,
          ));
        }
      }
    }

    return result;
  }

  /// 1:1: `applyEdits(operations, computeUndoEdits)`.
  ///
  /// Upstream runs every operation through `_validateEditOperations` first
  /// (`textModel.ts:1494`), which applies [validateRange] (surrogate-pair
  /// aware) and strips a trailing lone CR when the range ends right before a
  /// CRLF. A `ValidAnnotatedEditOperation` is passed through unchanged
  /// (`_validateEditOperation` early-returns for that type).
  List<IValidEditOperation> applyEdits(
      List<ValidAnnotatedEditOperation> operations,
      {bool computeUndoEdits = true}) {
    final List<ValidAnnotatedEditOperation> validated =
        <ValidAnnotatedEditOperation>[
      for (final ValidAnnotatedEditOperation operation in operations)
        _validateEditOperation(operation),
    ];
    return _document.applyEdits(validated, computeUndoEdits: computeUndoEdits);
  }

  /// 1:1: `_validateEditOperation` (`textModel.ts:1295`).
  ValidAnnotatedEditOperation _validateEditOperation(
      ValidAnnotatedEditOperation operation) {
    final Range validatedRange = validateRange(operation.range);
    String? text = operation.text;
    if (text != null && text.isNotEmpty) {
      final bool endsWithLoneCr = text.codeUnitAt(text.length - 1) == 0x0D;
      final bool removeTrailingCr = getEOL() == '\r\n' &&
          endsWithLoneCr &&
          validatedRange.endColumn ==
              getLineMaxColumn(validatedRange.endLineNumber);
      if (removeTrailingCr) {
        text = text.substring(0, text.length - 1);
      }
    }
    if (identical(validatedRange, operation.range) && text == operation.text) {
      return operation;
    }
    return ValidAnnotatedEditOperation(
      operation.identifier,
      validatedRange,
      text,
      operation.forceMoveMarkers,
      operation.isAutoWhitespaceEdit,
      operation.isTracked,
    );
  }

  /// 1:1: `undo()` / `redo()`.
  void undo() => _document.undo();
  void redo() => _document.redo();

  /// 1:1: `pushStackElement()` — closes the current undo group, so the next
  /// edit starts a new undo step.
  void pushStackElement() => _document.pushStackElement();

  /// 1:1: `popStackElement()` — reopens the current undo group.
  void popStackElement() => _document.popStackElement();

  bool get canUndo => _document.canUndo;
  bool get canRedo => _document.canRedo;

  // ---------------------------------------------------------------------------
  // Find
  // ---------------------------------------------------------------------------

  /// 1:1: `findMatches(searchString, searchScope, isRegex, matchCase,
  /// wordSeparators, captureMatches, limitResultCount = LIMIT_FIND_COUNT)`.
  ///
  /// [searchScope] accepts `null`, `true` or `false` for the whole model, a
  /// single [IRange], or a list of ranges. Matching Upstream, ranges are
  /// validated, sorted by start position and merged when they intersect.
  ///
  /// Port note: Upstream's non-regex single-line case calls the piece-tree
  /// buffer's `findMatchesLineByLine` fast path; this port routes every search
  /// through [TextModelSearch], the same engine the find controller uses. Both
  /// paths agree for whole-model and line-aligned scopes; see
  /// `test/monaco/textbuffer/reference/README.md` for the recorded difference
  /// when a fast-path scope ends in the middle of a line.
  List<FindMatch> findMatches(
    String searchString,
    Object? searchScope,
    bool isRegex,
    bool matchCase,
    String? wordSeparators,
    bool captureMatches, [
    int limitResultCount = limitFindCount,
  ]) {
    List<Range>? searchRanges;
    if (searchScope != null && searchScope is! bool) {
      List<IRange>? rawRanges;
      if (searchScope is IRange) {
        rawRanges = <IRange>[searchScope];
      } else if (searchScope is Iterable) {
        final List<Object?> items = searchScope.toList();
        if (items.every((Object? item) => item is IRange)) {
          rawRanges = items.cast<IRange>();
        }
      }
      if (rawRanges != null) {
        searchRanges =
            rawRanges.map((IRange r) => validateRange(r)).toList();
      }
    }

    searchRanges ??= <Range>[getFullModelRange()];

    searchRanges.sort((Range a, Range b) {
      final int lineDelta = a.startLineNumber - b.startLineNumber;
      if (lineDelta != 0) return lineDelta;
      return a.startColumn - b.startColumn;
    });

    final List<Range> uniqueSearchRanges = <Range>[];
    if (searchRanges.isNotEmpty) {
      Range merged = searchRanges[0];
      for (int i = 1; i < searchRanges.length; i++) {
        final Range current = searchRanges[i];
        if (Range.areIntersecting(merged, current)) {
          merged = merged.plus(current);
        } else {
          uniqueSearchRanges.add(merged);
          merged = current;
        }
      }
      uniqueSearchRanges.add(merged);
    }

    final SearchParams searchParams =
        SearchParams(searchString, isRegex, matchCase, wordSeparators);
    final List<FindMatch> result = <FindMatch>[];
    for (final Range searchRange in uniqueSearchRanges) {
      result.addAll(TextModelSearch.findMatches(
          this, searchParams, searchRange, captureMatches, limitResultCount));
    }
    return result;
  }

  /// 1:1: `findNextMatch(searchString, searchStart, isRegex, matchCase,
  /// wordSeparators, captureMatches)`.
  ///
  /// [rawSearchStart] is validated first and matching wraps around the model.
  FindMatch? findNextMatch(
    String searchString,
    IPosition rawSearchStart,
    bool isRegex,
    bool matchCase,
    String? wordSeparators,
    bool captureMatches,
  ) {
    final Position searchStart = validatePosition(rawSearchStart);
    return TextModelSearch.findNextMatch(
      this,
      SearchParams(searchString, isRegex, matchCase, wordSeparators),
      searchStart,
      captureMatches,
    );
  }

  /// 1:1: `findPreviousMatch(searchString, searchStart, isRegex, matchCase,
  /// wordSeparators, captureMatches)`.
  ///
  /// [rawSearchStart] is validated first and matching wraps around the model.
  FindMatch? findPreviousMatch(
    String searchString,
    IPosition rawSearchStart,
    bool isRegex,
    bool matchCase,
    String? wordSeparators,
    bool captureMatches,
  ) {
    final Position searchStart = validatePosition(rawSearchStart);
    return TextModelSearch.findPreviousMatch(
      this,
      SearchParams(searchString, isRegex, matchCase, wordSeparators),
      searchStart,
      captureMatches,
    );
  }

  // ---------------------------------------------------------------------------
  // Decorations
  // ---------------------------------------------------------------------------

  /// 1:1: `deltaDecorations(oldDecorations, newDecorations, ownerId)`.
  ///
  /// Positions are paired one-to-one: a reused id keeps its node and range (so
  /// swapping options does not create a new decoration); leftover old ids are
  /// deleted and leftover new decorations get fresh ids.
  List<String> deltaDecorations(
          List<String> oldDecorations,
          List<DecorationSpec> newDecorations,
          [int ownerId = 0]) =>
      _document.deltaDecorations(oldDecorations, newDecorations, ownerId);

  /// 1:1: `getDecorationRange(id)`.
  Range? getDecorationRange(String id) => _document.getDecorationRange(id);

  /// 1:1: `getDecorationOptions(id)`.
  DecorationOptionsLike? getDecorationOptions(String id) =>
      _document.getDecorationOptions(id);

  /// 1:1: `changeDecorations(callback, ownerId)`.
  ///
  /// Runs [callback] with a [DecorationChangeAccessor] that can add, change,
  /// move, remove, or delta-replace decorations. All mutations inside the
  /// callback coalesce into one `onDidChangeDecorations` event. Matching
  /// Upstream, a throwing callback is logged and yields `null`; the accessor is
  /// invalid after the callback returns.
  T? changeDecorations<T>(
          T Function(DecorationChangeAccessor changeAccessor) callback,
          [int ownerId = 0]) =>
      _document.changeDecorations(callback, ownerId);

  /// 1:1: `getAllDecorations(ownerId, filterOutValidation, filterFontDecorations)`.
  ///
  /// Tree decorations come first, then the bracket-pair provider and the
  /// font-token provider, matching Upstream's concat order.
  List<ModelDecoration> getAllDecorations([
    int ownerId = 0,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
  ]) {
    final List<ModelDecoration> result = _document.getAllDecorations(
        ownerId, filterOutValidation, filterFontDecorations);
    final DecorationProvider? decorationProvider = _decorationProvider;
    if (decorationProvider != null) {
      result.addAll(decorationProvider.getAllDecorations(
          ownerId: ownerId, filterOutValidation: filterOutValidation));
    }
    final DecorationProvider? fontProvider = _fontTokenDecorationProvider;
    if (fontProvider != null) {
      result.addAll(fontProvider.getAllDecorations(
          ownerId: ownerId, filterOutValidation: filterOutValidation));
    }
    return result;
  }

  /// 1:1: `getLineDecorations(lineNumber, ownerId, filterOutValidation,
  /// filterFontDecorations)`.
  ///
  /// Out-of-document line numbers yield an empty list (Upstream behavior) rather
  /// than throwing.
  List<ModelDecoration> getLineDecorations(
    int lineNumber, [
    int ownerId = 0,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
  ]) {
    if (lineNumber < 1 || lineNumber > getLineCount()) {
      return <ModelDecoration>[];
    }
    return getLinesDecorations(
        lineNumber, lineNumber, ownerId, filterOutValidation, filterFontDecorations);
  }

  /// 1:1: `getLinesDecorations(startLineNumber, endLineNumber, ownerId,
  /// filterOutValidation, filterFontDecorations, onlyMarginDecorations)`.
  List<ModelDecoration> getLinesDecorations(
    int startLineNumber,
    int endLineNumber, [
    int ownerId = 0,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
    bool onlyMarginDecorations = false,
  ]) {
    final List<ModelDecoration> result = _document.getLinesDecorations(
        startLineNumber, endLineNumber, ownerId, filterOutValidation,
        filterFontDecorations, onlyMarginDecorations);
    final int lineCount = getLineCount();
    final int start = startLineNumber.clamp(1, lineCount);
    final int end = endLineNumber.clamp(1, lineCount);
    final Range range =
        Range(start, 1, end, getLineMaxColumn(end));
    final DecorationProvider? decorationProvider = _decorationProvider;
    if (decorationProvider != null) {
      result.addAll(decorationProvider.getDecorationsInRange(
        range,
        ownerId: ownerId,
        filterOutValidation: filterOutValidation,
        filterFontDecorations: filterFontDecorations,
      ));
    }
    final DecorationProvider? fontProvider = _fontTokenDecorationProvider;
    if (fontProvider != null) {
      result.addAll(fontProvider.getDecorationsInRange(
        range,
        ownerId: ownerId,
        filterOutValidation: filterOutValidation,
        filterFontDecorations: filterFontDecorations,
      ));
    }
    return result;
  }

  /// 1:1: `getDecorationsInRange(range, ownerId, filterOutValidation,
  /// filterFontDecorations, onlyMinimapDecorations, onlyMarginDecorations)`.
  ///
  /// The range is validated first, matching `TextModel.getDecorationsInRange`.
  List<ModelDecoration> getDecorationsInRange(
    IRange range, [
    int ownerId = 0,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
    bool onlyMinimapDecorations = false,
    bool onlyMarginDecorations = false,
  ]) {
    final Range validatedRange = validateRange(range);
    final List<ModelDecoration> result = _document
        .getDecorationsInRange(validatedRange, ownerId, filterOutValidation,
            filterFontDecorations, onlyMarginDecorations)
        .whereType<IntervalNode>()
        .map(ModelDecoration.fromNode)
        .toList();
    final DecorationProvider? decorationProvider = _decorationProvider;
    if (decorationProvider != null) {
      result.addAll(decorationProvider.getDecorationsInRange(
        validatedRange,
        ownerId: ownerId,
        filterOutValidation: filterOutValidation,
        filterFontDecorations: filterFontDecorations,
        onlyMinimapDecorations: onlyMinimapDecorations,
      ));
    }
    final DecorationProvider? fontProvider = _fontTokenDecorationProvider;
    if (fontProvider != null) {
      result.addAll(fontProvider.getDecorationsInRange(
        validatedRange,
        ownerId: ownerId,
        filterOutValidation: filterOutValidation,
        filterFontDecorations: filterFontDecorations,
        onlyMinimapDecorations: onlyMinimapDecorations,
      ));
    }
    return result;
  }

  /// 1:1: `getOverviewRulerDecorations(ownerId, filterOutValidation,
  /// filterFontDecorations)`.
  List<ModelDecoration> getOverviewRulerDecorations([
    int ownerId = 0,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
  ]) =>
      _document.getOverviewRulerDecorations(
          ownerId, filterOutValidation, filterFontDecorations);

  /// 1:1: `getAllMarginDecorations(ownerId)`.
  List<ModelDecoration> getAllMarginDecorations([int ownerId = 0]) =>
      _document.getAllMarginDecorations(ownerId);

  /// 1:1: `getInjectedTextDecorations(ownerId)`.
  List<ModelDecoration> getInjectedTextDecorations([int ownerId = 0]) =>
      _document.getInjectedTextDecorations(ownerId);

  /// 1:1: `getCustomLineHeightsDecorations(ownerId)`.
  ///
  /// Tree decorations whose normalized `lineHeight` is set, followed by the
  /// font-token provider's decorations (a font token can carry a line-height
  /// multiplier).
  List<ModelDecoration> getCustomLineHeightsDecorations([int ownerId = 0]) {
    final List<ModelDecoration> result =
        _document.getCustomLineHeightsDecorations(ownerId);
    final DecorationProvider? fontProvider = _fontTokenDecorationProvider;
    if (fontProvider != null) {
      result.addAll(fontProvider.getAllDecorations(ownerId: ownerId));
    }
    return result;
  }

  /// 1:1: `getCustomLineHeightsDecorationsInRange(range, ownerId)`.
  List<ModelDecoration> getCustomLineHeightsDecorationsInRange(
      Range range, [int ownerId = 0]) {
    final List<ModelDecoration> result =
        _document.getCustomLineHeightsDecorationsInRange(range, ownerId);
    final DecorationProvider? fontProvider = _fontTokenDecorationProvider;
    if (fontProvider != null) {
      result.addAll(
          fontProvider.getDecorationsInRange(range, ownerId: ownerId));
    }
    return result;
  }

  /// 1:1: `getFontDecorationsInRange(range, ownerId)`.
  ///
  /// Only the plain decoration tree is searched (Upstream does not append the
  /// providers here), and only decorations whose `affectsFont` is true are
  /// returned. The range is *not* validated, matching Upstream.
  List<ModelDecoration> getFontDecorationsInRange(IRange range,
      [int ownerId = 0]) {
    final Range rawRange = range is Range
        ? range
        : Range(range.startLineNumber, range.startColumn,
            range.endLineNumber, range.endColumn);
    return _document.getFontDecorationsInRange(rawRange, ownerId);
  }

  /// 1:1: `getLineInjectedText(lineNumber, ownerId)`.
  ///
  /// Collects the injected-text decorations intersecting the line and returns
  /// their `before` / `after` runs sorted by column (before before after at the
  /// same column). The line itself contributes the offset interval
  /// `[lineStart, lineStart + lineLength)`; an empty range decoration is kept
  /// only when `showIfCollapsed` is set. Only runs that occupy horizontal space
  /// (non-empty content or positive `widthInEm`) survive.
  List<LineInjectedText> getLineInjectedText(int lineNumber,
      [int ownerId = 0]) {
    final int startOffset = getOffsetAt(lineNumber, 1);
    final int endOffset = startOffset + getLineLength(lineNumber);
    final List<ModelDecoration> result =
        _document.getInjectedTextInInterval(startOffset, endOffset, ownerId);
    return LineInjectedText.fromDecorations(result)
        .where((LineInjectedText t) => t.lineNumber == lineNumber)
        .toList();
  }

  /// 1:1: `removeAllDecorationsWithOwnerId(ownerId)`.
  void removeAllDecorationsWithOwnerId(int ownerId) =>
      _document.removeAllDecorationsWithOwnerId(ownerId);

  final List<void Function(ModelDecorationsChangedEvent)>
      _decorationListeners = <void Function(ModelDecorationsChangedEvent)>[];

  /// 1:1: `onDidChangeDecorations`.
  ///
  /// Fires once per decoration batch (including the `changeDecorations`
  /// callback as a whole) and once when a text edit shifts decorations. The
  /// event's four flags report which visual surfaces were affected. As with
  /// [onDidChangeContent], listeners only fire once [attach] wired the document.
  void onDidChangeDecorations(
      void Function(ModelDecorationsChangedEvent event) listener) {
    _decorationListeners.add(listener);
  }

  /// Removes a listener added with [onDidChangeDecorations].
  void removeOnDidChangeDecorations(
      void Function(ModelDecorationsChangedEvent event) listener) {
    _decorationListeners.remove(listener);
  }

  // ---------------------------------------------------------------------------
  // Change notification
  // ---------------------------------------------------------------------------

  final List<void Function(TextModelContentChangedEvent)> _listeners =
      <void Function(TextModelContentChangedEvent)>[];

  /// 1:1: `onDidChangeContent`.
  ///
  /// Mirrors Monaco's event shape (`changes`, `versionId`, `isUndoing`,
  /// `isRedoing`) plus the resulting selection, which the view model needs in
  /// order to place cursors after an undo.
  void onDidChangeContent(
      void Function(TextModelContentChangedEvent event) listener) {
    _listeners.add(listener);
  }

  /// Removes a listener added with [onDidChangeContent].
  void removeOnDidChangeContent(
      void Function(TextModelContentChangedEvent event) listener) {
    _listeners.remove(listener);
  }

  /// Bridges `Document`'s event to the model-level event.
  ///
  /// Called by [attach]; kept separate so the subscription can be torn down.
  void _forward(DocumentContentChangedEvent e) {
    final TextModelContentChangedEvent event = TextModelContentChangedEvent(
      changes: e.changes,
      versionId: e.versionId + 1,
      isUndoing: e.isUndoing,
      isRedoing: e.isRedoing,
      isFlush: e.isFlush,
      isEolChange: e.isEolChange,
      eol: e.eol,
      resultingSelection: e.resultingSelection,
    );
    for (final void Function(TextModelContentChangedEvent) listener
        in List<void Function(TextModelContentChangedEvent)>.of(_listeners)) {
      listener(event);
    }
  }

  /// Invalidates the token store for the changed suffix before forwarding the
  /// content event (upstream `_onDidChangeContent` -> `_invalidateLineTokens`).
  void _forwardContent(DocumentContentChangedEvent e) {
    _tokenization.handleContentChanged(e);
    _forward(e);
  }

  /// Bridges `Document`'s decoration event to the model-level event.
  void _forwardDecorations(ModelDecorationsChangedEvent e) {
    for (final void Function(ModelDecorationsChangedEvent) listener
        in List<void Function(ModelDecorationsChangedEvent)>.of(
            _decorationListeners)) {
      listener(e);
    }
  }

  /// Starts forwarding document changes to [onDidChangeContent].
  ///
  /// 1:1: in Monaco the model owns its emitter, so there is nothing to attach.
  /// The port wires the layers explicitly, which makes the dependency visible and
  /// makes disposal testable.
  void attach() {
    if (_attached) return;
    _document.addContentListener(_forwardContent);
    _document.addDecorationsChangedListener(_forwardDecorations);
    _attached = true;
  }

  bool _attached = false;

  /// Releases listeners and the document.
  void dispose() {
    if (_attached) {
      _document.removeContentListener(_forwardContent);
      _document.removeDecorationsChangedListener(_forwardDecorations);
      _attached = false;
    }
    _listeners.clear();
    _optionsListeners.clear();
    _decorationListeners.clear();
    _languageListeners.clear();
    _tokenization.dispose();
    _document.dispose();
  }
}

/// 1:1: `IModelContentChangedEvent`.
class TextModelContentChangedEvent {
  const TextModelContentChangedEvent({
    required this.changes,
    required this.versionId,
    required this.isUndoing,
    required this.isRedoing,
    this.isFlush = false,
    this.isEolChange = false,
    this.eol = '',
    this.resultingSelection,
  });

  /// One entry per changed span, in application order.
  final List<DocumentContentChange> changes;

  /// The model's version after the change.
  final int versionId;

  final bool isUndoing;
  final bool isRedoing;

  /// 1:1: `IModelContentChangedEvent.isFlush` — true when the whole model was
  /// replaced by [TextModel.setValue] rather than edited incrementally.
  final bool isFlush;

  /// 1:1: `IModelContentChangedEvent.isEolChange` — true when the event
  /// describes an EOL switch ([TextModel.setEOL] / [TextModel.pushEOL] or the
  /// EOL restoration step of undo/redo).
  final bool isEolChange;

  /// 1:1: `IModelContentChangedEvent.eol` — the (new) EOL string after the
  /// change (`'\n'` or `'\r\n'`).
  final String eol;

  /// Cursor state to apply after the change, when the edit computed one.
  final List<Selection>? resultingSelection;

  /// Whether the change grew the line count.
  bool get grewLineCount => changes.any(
      (DocumentContentChange c) => c.text.contains('\n') && c.rangeLength == 0);

  @override
  String toString() => 'TextModelContentChangedEvent(v$versionId, '
      '${changes.length} change(s))';
}

/// 1:1: `class TextModelSnapshot implements ITextSnapshot`.
///
/// Upstream's model-level snapshot wraps the buffer's `ITextSnapshot` and:
///  * coalesces chunks until at least 64K characters have been collected (so a
///    large single-piece file is returned in one `read()`, and a many-piece
///    file in a small number of reads);
///  * skips empty chunks, which is why an empty model's first `read()` is
///    `null` even though the raw buffer snapshot yields an empty BOM chunk.
///
/// The wrapper is single-pass (`read()` after the end keeps returning `null`),
/// exactly like the buffer snapshot it wraps.
class TextModelSnapshot implements ITextSnapshot {
  TextModelSnapshot(this._source);

  static const int _chunkSize = 64 * 1024;

  final ITextSnapshot _source;
  bool _eos = false;

  @override
  String? read() {
    if (_eos) return null;

    final List<String> result = <String>[];
    int resultLength = 0;

    while (true) {
      final String? chunk = _source.read();
      if (chunk == null) {
        _eos = true;
        if (result.isEmpty) return null;
        return result.join();
      }
      if (chunk.isNotEmpty) {
        result.add(chunk);
        resultLength += chunk.length;
      }
      if (resultLength >= _chunkSize) {
        return result.join();
      }
    }
  }
}
