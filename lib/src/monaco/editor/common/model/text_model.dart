// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/textModel.ts (2747 lines) @bfbf12b.
// Translated 1:1. Do not refactor.
//
// Adaptations (Dart has no structural typing / DI decorators):
//  * erased interfaces are carried by local classes:
//      - `IModelContentChangedEvent` -> `Map<String, dynamic>` (repo convention,
//        same shape textModelEvents.dart already consumes);
//      - `IModelDecorationsChangedEvent` / `IModelOptionsChangedEvent` ->
//        `Map<String, bool>`;
//      - `IIdentifiedSingleEditOperation` / `IModelDecorationOptions` /
//        `IModelDeltaDecoration` / `IModelDecorationsChangeAccessor` ->
//        local classes below;
//      - `ITextBuffer` is a marker in pieceTreeTextBuffer.dart, so the concrete
//        [PieceTreeTextBuffer] is the internal static type (only implementation).
//  * constructor injection decorators are replaced by named parameters.
//  * `ModelDecorationOptions` from intervalTree.dart is imported as a prefix and
//    the full class here implements it.
//  * the bracket-pairs / tokenization / font-decoration sub-parts declare narrow
//    carriers; small adapters at the bottom of this file bridge [TextModel] to
//    them without touching those already-ported files.
//  * `_overwriteVersionId` / `_overwriteAlternativeVersionId` /
//    `_overwriteInitialUndoRedoSnapshot` are public (`overwriteVersionId` /
//    `overwriteAlternativeVersionId` / `overwriteInitialUndoRedoSnapshot`)
//    because Dart privacy is library-scoped and `ModelService` (services/
//    modelService.dart) must call them.
//  * `TextModel` implements the `../services/model.dart` marker
//    `ITextModelForModelService`, and `ITextModelCreationOptions` implements
//    `ITextModelCreationOptionsForModelService`, so `ModelService` can
//    implement `IModelServiceType` without casts.
// ---------------------------------------------------------------------------

import 'dart:async' show Completer;
import 'dart:math' as math;

import '../../../base/common/arrays.dart' show pushMany;
import '../../../base/common/buffer.dart' show VSBuffer;
import '../../../base/common/char_code.dart' show CharCode;
import '../../../base/common/collections.dart' show SetWithKey;
import '../../../base/common/color.dart' show Color;
import '../../../base/common/errors.dart'
    show BugIndicatingError, illegalArgument, onUnexpectedError;
import '../../../base/common/event.dart' show Emitter, Event;
import '../../../base/common/html_content.dart' show IMarkdownString;
import '../../../base/common/lifecycle.dart'
    show Disposable, IDisposable, MutableDisposable;
import '../../../base/common/stream.dart' show ReadableStreamEvents;
import '../../../base/common/strings.dart' as strings;
import '../../../base/common/themables.dart' show ThemeColor;
import '../../../base/common/uint.dart' show Constants;
import '../../../base/common/uri.dart' show URI;
import '../../../platform/instantiation/common/instantiation.dart'
    show IInstantiationServiceType;
import '../../../platform/theme/common/theme.dart' show isDark;
import '../../../platform/theme/common/theme_service.dart' show IColorTheme;
import '../../../platform/undo_redo/common/undo_redo.dart'
    show IUndoRedoServiceType, ResourceEditStackSnapshot, UndoRedoGroup;
import '../core/edit_operation.dart' show ISingleEditOperation;
import '../core/edits/text_edit.dart' show TextEdit;
import '../core/misc/eol_counter.dart' show countEOL;
import '../core/misc/indentation.dart' as indentation;
import '../core/misc/text_model_defaults.dart' show EDITOR_MODEL_DEFAULTS;
import '../core/position.dart' show IPosition, Position;
import '../core/range.dart' show IRange, Range;
import '../core/ranges/offset_range.dart' show OffsetRange;
import '../core/selection.dart' show Selection;
import '../core/text_change.dart' show TextChange;
import '../core/word_helper.dart' show IWordAtPosition;
import '../languages/language.dart'
    show ILanguageSelection, ILanguageServiceType;
import '../languages/language_configuration_registry.dart'
    show
        ILanguageConfigurationServiceForRegistry,
        ResolvedLanguageConfiguration;
import '../model.dart' as model;
import '../services/model.dart'
    show
        ITextModelCreationOptionsForModelService,
        ITextModelForModelService;
import '../text_model_bracket_pairs.dart' show IBracketPairsTextModelPart;
import '../text_model_edit_source.dart' show EditSources, TextModelEditSource;
import '../text_model_events.dart'
    show
        InternalModelContentChangeEvent,
        LineInjectedText,
        ModelFontChanged,
        ModelFontChangedEvent,
        ModelInjectedTextChangedEvent,
        ModelLineHeightChanged,
        ModelLineHeightChangedEvent,
        ModelRawChange,
        ModelRawContentChangedEvent,
        ModelRawEOLChanged,
        ModelRawFlush,
        ModelRawLineChanged,
        ModelRawLinesDeleted,
        ModelRawLinesInserted;
import '../text_model_guides.dart' show IGuidesTextModelPart;
import '../tokens/line_tokens.dart'
    show ILanguageIdCodec, IViewLineTokens, LineTokens, TokenArray, TokenInfo;
import '../services/tree_sitter/tree_sitter_library_service.dart'
    show ITreeSitterLibraryServiceType;
import 'bracket_pairs_text_model_part/bracket_pairs_impl.dart'
    show
        BracketPairsLanguageConfigurationService,
        BracketPairsTextModel,
        BracketPairsTextModelPart,
        IModelLanguageChangedEvent,
        IModelOptionsChangedEvent;
import 'bracket_pairs_text_model_part/bracket_pairs_tree/ast.dart'
    show IEditorOptionsForAst;
import 'bracket_pairs_text_model_part/bracket_pairs_tree/bracket_pairs_tree.dart'
    show
        BracketPairsTreeTextModel,
        BracketPairsTreeTokenization,
        IModelContentChangedEventForBracketPairs,
        IModelTokensChangedEventForBracketPairs;
import 'bracket_pairs_text_model_part/colorized_bracket_pairs_decoration_provider.dart'
    show
        BracketInfoForColorization,
        BracketPairColorizationOptionsForColorization,
        ColorizedBracketPairsDecorationProvider,
        TextModelForColorization;
import './decoration_provider.dart'
    show LineFontChangingDecoration, LineHeightChangingDecoration;
import './edit_stack.dart'
    show
        EditStack,
        EditStackModelHost,
        ICursorStateComputer,
        IValidEditOperationCarrier;
import './guides_text_model_part.dart'
    show GuidesTextModelCarrier, GuidesTextModelPart, LanguageConfigServiceForGuides;
import './indentation_guesser.dart' show IGuessedIndentation, guessIndentation;
import './interval_tree.dart' as intervalTree;
import 'piece_tree_text_buffer/piece_tree_base.dart' show ITextSnapshot;
import 'piece_tree_text_buffer/piece_tree_text_buffer.dart'
    show
        IInternalModelContentChange,
        IReverseSingleEditOperation,
        ITextBuffer,
        PieceTreeTextBuffer;
import '../language_feature_registry.dart' show ILanguageFeatureModel;
import '../services/language_feature_debounce.dart' show IDebounceModel;
import './mirror_text_model.dart' show IModelContentChange;
import 'piece_tree_text_buffer/piece_tree_text_buffer_builder.dart'
    show
        ITextBufferFactory,
        ITextBufferFactoryCreateResult,
        PieceTreeTextBufferBuilder;
import './text_model_search.dart'
    show ITextModelForSearch, SearchParams, TextModelSearch;
import './tokens/annotations.dart' show IAnnotationUpdate;
import './tokens/abstract_syntax_token_backend.dart'
    show AttachedViews, IAttachedViewForSyntaxTokenBackend;
import './tokens/tokenization_font_decorations_provider.dart'
    show
        FontTokenOption,
        FontTokensChangeForProvider,
        FontTokensChangedEventForProvider,
        ModelContentChangedEventForProvider,
        TextModelForProvider,
        TokenizationFontDecorationProvider,
        TokenizationTextModelPartForProvider;
import './tokens/tokenization_text_model_part.dart'
    show
        BracketPairsHostForTokenization,
        LanguageConfigServiceForTokenization,
        LanguageServiceForTokenization,
        TokenBackendFactory,
        TokenBackendHost,
        TokenTextModelHost,
        TokenizationTextModelPart;
import '../tokens/sparse_multiline_tokens.dart' show ITextModelForSparseTokens;
import './tokens/tokenizer_syntax_token_backend.dart'
    show FontTokensUpdate, TokenizerSyntaxTextModel, TokenizerSyntaxTokenBackend;
import 'tokens/tree_sitter/tree_sitter_syntax_token_backend.dart'
    show TreeSitterSyntaxTokenBackend;

/// 1:1: `export function createTextBufferFactory(text: string)`.
ITextBufferFactory createTextBufferFactory(String text) {
  final PieceTreeTextBufferBuilder builder = PieceTreeTextBufferBuilder();
  builder.acceptChunk(text);
  return builder.finish();
}

/// 1:1: `createTextBufferFactoryFromStream(stream)`.
///
/// The two TS overloads (`ITextStream` / `VSBufferReadableStream`) collapse to
/// [ReadableStreamEvents] of dynamic chunks; `typeof chunk === 'string'` is kept.
Future<ITextBufferFactory> createTextBufferFactoryFromStream(Object stream) {
  final Completer<ITextBufferFactory> completer =
      Completer<ITextBufferFactory>();
  final PieceTreeTextBufferBuilder builder = PieceTreeTextBufferBuilder();
  bool done = false;

  final ReadableStreamEvents<Object?> events =
      stream as ReadableStreamEvents<Object?>;
  events.on('data', (dynamic chunk) {
    builder.acceptChunk(
        (chunk is String) ? chunk : (chunk as VSBuffer).toString());
  });
  events.on('error', (Object error) {
    if (!done) {
      done = true;
      completer.completeError(error);
    }
  });
  events.on('end', () {
    if (!done) {
      done = true;
      completer.complete(builder.finish());
    }
  });

  return completer.future;
}

/// 1:1: `createTextBufferFactoryFromSnapshot(snapshot)`.
ITextBufferFactory createTextBufferFactoryFromSnapshot(ITextSnapshot snapshot) {
  final PieceTreeTextBufferBuilder builder = PieceTreeTextBufferBuilder();

  String? chunk;
  while ((chunk = snapshot.read()) != null) {
    builder.acceptChunk(chunk!);
  }

  return builder.finish();
}

/// 1:1: `createTextBuffer(value, defaultEOL): { textBuffer, disposable }`.
ITextBufferFactoryCreateResultForTextModel createTextBuffer(
    Object value, int defaultEOL) {
  ITextBufferFactory factory;
  if (value is String) {
    factory = createTextBufferFactory(value);
  } else if (model.isITextSnapshot(value)) {
    factory = createTextBufferFactoryFromSnapshot(value as ITextSnapshot);
  } else {
    factory = value as ITextBufferFactory;
  }
  final ITextBufferFactoryCreateResult result = factory.create(defaultEOL);
  return ITextBufferFactoryCreateResultForTextModel(
      result.textBuffer, result.disposable);
}

/// 1:1: the `{ textBuffer, disposable }` pair — reuses the ported factory
/// result class (`pieceTreeTextBufferBuilder.dart`).
typedef ITextBufferFactoryCreateResultForTextModel = ITextBufferFactoryCreateResult;

int MODEL_ID = 0;

const int LIMIT_FIND_COUNT = 999;
const int LONG_LINE_BOUNDARY = 10000;
const int LINE_HEIGHT_CEILING = 300;

/// 1:1: `class TextModelSnapshot implements model.ITextSnapshot`.
class TextModelSnapshot implements ITextSnapshot {
  final ITextSnapshot _source;
  bool _eos;

  TextModelSnapshot(this._source) : _eos = false;

  @override
  String? read() {
    if (_eos) {
      return null;
    }

    final List<String> result = <String>[];
    int resultLength = 0;

    do {
      final String? tmp = _source.read();

      if (tmp == null) {
        // end-of-stream
        _eos = true;
        if (result.isEmpty) {
          return null;
        } else {
          return result.join('');
        }
      }

      if (tmp.isNotEmpty) {
        result.add(tmp);
        resultLength += tmp.length;
      }

      if (resultLength >= 64 * 1024) {
        return result.join('');
      }
    } while (true);
  }
}

/// 1:1: `const invalidFunc = () => { throw new Error('Invalid change accessor'); }`.
Never _invalidFunc([Object? _]) {
  throw StateError('Invalid change accessor');
}

/// 1:1: `const enum StringOffsetValidationType`.
class StringOffsetValidationType {
  /// Even allowed in surrogate pairs.
  static const int Relaxed = 0;

  /// Not allowed in surrogate pairs.
  static const int SurrogatePairs = 1;

  const StringOffsetValidationType._();
}

/// 1:1: erased `model.ITextModelCreationOptions` object literal.
class ITextModelCreationOptions
    implements ITextModelCreationOptionsForModelService {
  ITextModelCreationOptions({
    this.isForSimpleWidget = false,
    this.tabSize = 4,
    this.indentSize = 4,
    this.insertSpaces = true,
    this.detectIndentation = false,
    this.defaultEOL = model.DefaultEndOfLine.LF,
    this.trimAutoWhitespace = true,
    this.largeFileOptimizations = true,
    this.bracketPairColorizationOptions,
  });

  bool isForSimpleWidget;
  num tabSize;

  /// `number | 'tabSize'`
  Object indentSize;
  bool insertSpaces;
  bool detectIndentation;
  int defaultEOL;
  bool trimAutoWhitespace;
  bool largeFileOptimizations;
  Object? bracketPairColorizationOptions;
}

/// 1:1: erased `model.ITextModelUpdateOptions`.
class ITextModelUpdateOptions {
  ITextModelUpdateOptions({
    this.tabSize,
    this.indentSize,
    this.insertSpaces,
    this.trimAutoWhitespace,
    this.bracketColorizationOptions,
  });

  num? tabSize;

  /// `number | 'tabSize'`
  Object? indentSize;
  bool? insertSpaces;
  bool? trimAutoWhitespace;
  Object? bracketColorizationOptions;
}

/// 1:1: erased `FormattingOptions` (languages.ts) returned by
/// `getFormattingOptions`.
class FormattingOptions {
  FormattingOptions(this.tabSize, this.insertSpaces);
  final num tabSize;
  final bool insertSpaces;
}

/// 1:1: erased `model.IIdentifiedSingleEditOperation`.
class IIdentifiedSingleEditOperation {
  IIdentifiedSingleEditOperation(
    this.range, {
    this.identifier,
    this.text,
    this.forceMoveMarkers,
    this.isAutoWhitespaceEdit,
    this.isTracked,
  });

  Object? identifier;
  IRange range;
  String? text;
  bool? forceMoveMarkers;
  bool? isAutoWhitespaceEdit;
  bool? isTracked;
}

/// 1:1: erased `model.IModelDeltaDecoration`.
class IModelDeltaDecoration {
  IModelDeltaDecoration(this.range, this.options);
  final IRange range;

  /// `IModelDecorationOptions` or an already normalized
  /// [ModelDecorationOptions] (see `_normalizeOptions`).
  final Object options;
}

/// 1:1: erased `model.IModelDecorationOptions` (object literal carrier).
class IModelDecorationOptions {
  IModelDecorationOptions({
    this.description = '',
    this.blockClassName,
    this.blockIsAfterEnd,
    this.blockDoesNotCollapse,
    this.blockPadding,
    this.stickiness,
    this.zIndex,
    this.className,
    this.shouldFillLineOnLineBreak,
    this.hoverMessage,
    this.hoverMessageCopyContent,
    this.glyphMarginHoverMessage,
    this.isWholeLine,
    this.lineHeight,
    this.fontSize,
    this.fontFamily,
    this.fontWeight,
    this.fontStyle,
    this.showIfCollapsed,
    this.collapseOnReplaceEdit,
    this.overviewRuler,
    this.minimap,
    this.glyphMargin,
    this.glyphMarginClassName,
    this.linesDecorationsClassName,
    this.lineNumberClassName,
    this.lineNumberHoverMessage,
    this.linesDecorationsTooltip,
    this.firstLineDecorationClassName,
    this.marginClassName,
    this.inlineClassName,
    this.inlineClassNameAffectsLetterSpacing,
    this.beforeContentClassName,
    this.afterContentClassName,
    this.after,
    this.before,
    this.hideInCommentTokens,
    this.hideInStringTokens,
    this.affectsFont,
    this.textDirection,
  });

  String description;
  String? blockClassName;
  bool? blockIsAfterEnd;
  bool? blockDoesNotCollapse;

  /// `[top, right, bottom, left]`
  List<num>? blockPadding;
  int? stickiness;
  int? zIndex;
  String? className;
  bool? shouldFillLineOnLineBreak;
  Object? hoverMessage;
  String? hoverMessageCopyContent;
  Object? glyphMarginHoverMessage;
  bool? isWholeLine;
  num? lineHeight;
  String? fontSize;
  String? fontFamily;
  String? fontWeight;
  String? fontStyle;
  bool? showIfCollapsed;
  bool? collapseOnReplaceEdit;
  IModelDecorationOverviewRulerOptions? overviewRuler;
  IModelDecorationMinimapOptions? minimap;
  IModelDecorationGlyphMarginOptions? glyphMargin;
  String? glyphMarginClassName;
  String? linesDecorationsClassName;
  String? lineNumberClassName;
  Object? lineNumberHoverMessage;
  String? linesDecorationsTooltip;
  String? firstLineDecorationClassName;
  String? marginClassName;
  String? inlineClassName;
  bool? inlineClassNameAffectsLetterSpacing;
  String? beforeContentClassName;
  String? afterContentClassName;
  InjectedTextOptions? after;
  InjectedTextOptions? before;
  bool? hideInCommentTokens;
  bool? hideInStringTokens;
  bool? affectsFont;
  int? textDirection;
}

/// 1:1: erased `model.IModelDecorationOverviewRulerOptions`.
class IModelDecorationOverviewRulerOptions {
  IModelDecorationOverviewRulerOptions({
    this.color,
    this.darkColor,
    this.position,
  });

  /// `string | ThemeColor`
  Object? color;
  Object? darkColor;
  int? position;
}

/// 1:1: erased `model.IModelDecorationMinimapOptions`.
class IModelDecorationMinimapOptions {
  IModelDecorationMinimapOptions({
    this.color,
    this.darkColor,
    required this.position,
    this.sectionHeaderStyle,
    this.sectionHeaderText,
  });

  Object? color;
  Object? darkColor;
  int position;
  int? sectionHeaderStyle;
  String? sectionHeaderText;
}

/// 1:1: erased `model.IModelDecorationGlyphMarginOptions`.
class IModelDecorationGlyphMarginOptions {
  IModelDecorationGlyphMarginOptions({this.position, this.persistLane});
  int? position;
  bool? persistLane;
}

/// 1:1: erased `model.InjectedTextOptions`.
class InjectedTextOptions {
  InjectedTextOptions({
    required this.content,
    this.tokens,
    this.inlineClassName,
    this.inlineClassNameAffectsLetterSpacing,
    this.widthInEm,
    this.attachedData,
    this.cursorStops,
  });

  final String content;
  final TokenArray? tokens;
  final String? inlineClassName;
  final bool? inlineClassNameAffectsLetterSpacing;
  final num? widthInEm;
  final Object? attachedData;
  final int? cursorStops;
}

/// 1:1: erased `IModelDecorationsChangeAccessor`.
class IModelDecorationsChangeAccessor {
  IModelDecorationsChangeAccessor({
    required this.addDecoration,
    required this.changeDecoration,
    required this.changeDecorationOptions,
    required this.removeDecoration,
    required this.deltaDecorations,
  });

  String Function(IRange range, IModelDecorationOptions options) addDecoration;
  void Function(String id, IRange newRange) changeDecoration;
  void Function(String id, IModelDecorationOptions options)
      changeDecorationOptions;
  void Function(String id) removeDecoration;
  List<String> Function(
      List<String> oldDecorations, List<IModelDeltaDecoration> newDecorations)
      deltaDecorations;

  /// 1:1: `changeAccessor.addDecoration = invalidFunc` (TS invalidates the
  /// accessor object after the callback).
  void invalidate() {
    addDecoration = (IRange range, IModelDecorationOptions options) =>
        _invalidFunc();
    changeDecoration = (String id, IRange newRange) => _invalidFunc();
    changeDecorationOptions =
        (String id, IModelDecorationOptions options) => _invalidFunc();
    removeDecoration = (String id) => _invalidFunc();
    deltaDecorations = (List<String> oldDecorations,
            List<IModelDeltaDecoration> newDecorations) =>
        _invalidFunc();
  }
}

/// 1:1: narrowed `IViewModel` surface touched by TextModel
/// (`viewModel.ts` declares the full interface).
abstract class IViewModelForTextModel {
  void onDidChangeContentOrInjectedText(Object e);
  void emitContentChangeEvent(Object e);
}

/// 1:1: `export interface IDecorationsTreesHost`.
abstract class IDecorationsTreesHost {
  int getVersionId();
  Range getRangeAt(int start, int end);
}

/// 1:1: `export class TextModel extends Disposable implements
/// model.ITextModel, IDecorationsTreesHost`.
class TextModel extends Disposable
    implements
        IDecorationsTreesHost,
        EditStackModelHost,
        TokenTextModelHost,
        BracketPairsHostForTokenization,
        GuidesTextModelCarrier,
        TokenizerSyntaxTextModel,
        TextModelForColorization,
        TextModelForProvider,
        ITextModelForSearch,
        ITextModelForModelService,
        ILanguageFeatureModel,
        IDebounceModel,
        ITextModelForSparseTokens {
  static int _MODEL_SYNC_LIMIT = 50 * 1024 * 1024; // 50 MB, used in tests
  static const int LARGE_FILE_SIZE_THRESHOLD = 20 * 1024 * 1024; // 20 MB
  static const int LARGE_FILE_LINE_COUNT_THRESHOLD = 300 * 1000; // 300K lines
  static const int LARGE_FILE_HEAP_OPERATION_THRESHOLD =
      256 * 1024 * 1024; // 256M chars

  static final ITextModelCreationOptions DEFAULT_CREATION_OPTIONS =
      ITextModelCreationOptions(
    isForSimpleWidget: false,
    tabSize: EDITOR_MODEL_DEFAULTS['tabSize']! as num,
    indentSize: EDITOR_MODEL_DEFAULTS['indentSize']! as num,
    insertSpaces: EDITOR_MODEL_DEFAULTS['insertSpaces']! as bool,
    detectIndentation: false,
    defaultEOL: model.DefaultEndOfLine.LF,
    trimAutoWhitespace: EDITOR_MODEL_DEFAULTS['trimAutoWhitespace']! as bool,
    largeFileOptimizations:
        EDITOR_MODEL_DEFAULTS['largeFileOptimizations']! as bool,
    bracketPairColorizationOptions:
        EDITOR_MODEL_DEFAULTS['bracketPairColorizationOptions'],
  );

  /// 1:1: `static resolveOptions(textBuffer, options)`.
  static model.TextModelResolvedOptions resolveOptions(
      ITextBuffer textBuffer, ITextModelCreationOptions options) {
    if (options.detectIndentation) {
      final IGuessedIndentation guessedIndentation =
          guessIndentation(textBuffer, options.tabSize.toInt(),
              options.insertSpaces);
      return model.TextModelResolvedOptions(model.TextModelResolvedOptionsSource(
        tabSize: guessedIndentation.tabSize,
        indentSize: 'tabSize',
        insertSpaces: guessedIndentation.insertSpaces,
        trimAutoWhitespace: options.trimAutoWhitespace,
        defaultEOL: options.defaultEOL,
        bracketPairColorizationOptions: options.bracketPairColorizationOptions,
      ));
    }

    return model.TextModelResolvedOptions(model.TextModelResolvedOptionsSource(
      tabSize: options.tabSize,
      indentSize: options.indentSize,
      insertSpaces: options.insertSpaces,
      defaultEOL: options.defaultEOL,
      trimAutoWhitespace: options.trimAutoWhitespace,
      bracketPairColorizationOptions: options.bracketPairColorizationOptions,
    ));
  }

  //#region Events
  final Emitter<void> _onWillDispose = Emitter<void>();
  Event<void> get onWillDispose => _onWillDispose.event;

  late final DidChangeDecorationsEmitter _onDidChangeDecorations;
  late final Event<Map<String, bool>> onDidChangeDecorations;

  Event<Map<String, dynamic>> get onDidChangeLanguage =>
      _tokenizationTextModelPart!.onDidChangeLanguage;
  Event<Map<String, dynamic>> get onDidChangeLanguageConfiguration =>
      _tokenizationTextModelPart!.onDidChangeLanguageConfiguration;
  Event<Map<String, dynamic>> get onDidChangeTokens =>
      _tokenizationTextModelPart!.onDidChangeTokens;

  final Emitter<Map<String, bool>> _onDidChangeOptions =
      Emitter<Map<String, bool>>();
  Event<Map<String, bool>> get onDidChangeOptions => _onDidChangeOptions.event;

  final Emitter<void> _onDidChangeAttached = Emitter<void>();
  Event<void> get onDidChangeAttached => _onDidChangeAttached.event;

  final Emitter<ModelLineHeightChangedEvent> _onDidChangeLineHeight =
      Emitter<ModelLineHeightChangedEvent>();
  Event<ModelLineHeightChangedEvent> get onDidChangeLineHeight =>
      _onDidChangeLineHeight.event;

  final Emitter<ModelFontChangedEvent> _onDidChangeFont =
      Emitter<ModelFontChangedEvent>();
  Event<ModelFontChangedEvent> get onDidChangeFont => _onDidChangeFont.event;

  late final DidChangeContentEmitter _eventEmitter;

  /// Replay aid: number of `onDidChangeContent` registrations (the official
  /// semantic tokens test spies on `onDidChangeContent` and asserts the call
  /// count).
  int onDidChangeContentRegistrationCountForTest = 0;

  IDisposable onDidChangeContent(
      void Function(Map<String, dynamic> e) listener) {
    onDidChangeContentRegistrationCountForTest++;
    return _eventEmitter.event((InternalModelContentChangeEvent e) =>
        listener(e.contentChangedEvent));
  }
  //#endregion

  final String id;
  final bool isForSimpleWidget;
  final URI _associatedResource;
  int _attachedEditorCount;
  late PieceTreeTextBuffer _buffer;
  IDisposable _bufferDisposable = Disposable.none;
  late model.TextModelResolvedOptions _options;
  final MutableDisposable<IDisposable> _languageSelectionListener =
      MutableDisposable<IDisposable>();

  bool _isDisposed;
  bool __isDisposing;
  bool isDisposing() => __isDisposing;

  /// Replay aid: 1:1 `TextModel._hasListeners()` (the official
  /// textModel.test.ts calls the TS private member; Dart privacy is
  /// library-local, so this accessor carries the value).
  bool hasListenersForTest() {
    return _onWillDispose.hasListeners() ||
        _onDidChangeDecorations.hasListeners() ||
        _tokenizationTextModelPart.hasListenersForTest() ||
        _onDidChangeOptions.hasListeners() ||
        _onDidChangeAttached.hasListeners() ||
        _onDidChangeLineHeight.hasListeners() ||
        _onDidChangeFont.hasListeners() ||
        _eventEmitter.hasListeners();
  }
  int _versionId;
  int _alternativeVersionId;
  ResourceEditStackSnapshot? _initialUndoRedoSnapshot;
  late final bool _isTooLargeForSyncing;
  late final bool _isTooLargeForTokenization;
  late final bool _isTooLargeForHeapOperation;

  //#region Editing
  late final EditStack _commandManager;
  bool _isUndoing;
  bool _isRedoing;
  List<int>? _trimAutoWhitespaceLines;
  //#endregion

  //#region Decorations
  final String _instanceId;
  int _deltaDecorationCallCnt = 0;
  int _lastDecorationId = 0;
  final Map<String, intervalTree.IntervalNode> _decorations =
      <String, intervalTree.IntervalNode>{};
  DecorationsTrees _decorationsTree = DecorationsTrees();
  late final ColorizedBracketPairsDecorationProvider _decorationProvider;
  late final TokenizationFontDecorationProvider _fontTokenDecorationsProvider;
  //#endregion

  late final TokenizationTextModelPart _tokenizationTextModelPart;
  TokenizationTextModelPart get tokenization => _tokenizationTextModelPart;

  late final BracketPairsTextModelPart _bracketPairs;
  IBracketPairsTextModelPart get bracketPairs => _bracketPairs;

  late final GuidesTextModelPart _guidesTextModelPart;

  /// 1:1: `IGuidesTextModelPart` — the ported concrete part implements the
  /// same members but does not declare the interface (kept 1:1).
  GuidesTextModelPart get guides => _guidesTextModelPart;

  final AttachedViews _attachedViews = AttachedViews();
  final Set<IViewModelForTextModel> _viewModels = <IViewModelForTextModel>{};

  final IUndoRedoServiceType _undoRedoService;
  final ILanguageServiceType _languageService;
  final ILanguageConfigurationServiceForRegistry
      _languageConfigurationService;
  final IInstantiationServiceType _instantiationService;
  final ITreeSitterLibraryServiceType? _treeSitterLibraryService;
  late final _LanguageConfigAdapter _languageConfigAdapter;
  late final _LanguageServiceAdapter _languageServiceAdapter;

  TextModel(
    Object source,
    Object languageIdOrSelection,
    ITextModelCreationOptions creationOptions, {
    URI? associatedResource,
    required IUndoRedoServiceType undoRedoService,
    required ILanguageServiceType languageService,
    required ILanguageConfigurationServiceForRegistry
        languageConfigurationService,
    required IInstantiationServiceType instantiationService,
    ITreeSitterLibraryServiceType? treeSitterLibraryService,
  })  : _undoRedoService = undoRedoService,
        _languageService = languageService,
        _languageConfigurationService = languageConfigurationService,
        _instantiationService = instantiationService,
        _treeSitterLibraryService = treeSitterLibraryService,
        id = '\$model${++MODEL_ID}',
        isForSimpleWidget = creationOptions.isForSimpleWidget,
        _associatedResource = associatedResource ??
            URI.parse('inmemory://model/$MODEL_ID'),
        _attachedEditorCount = 0,
        _isDisposed = false,
        __isDisposing = false,
        _versionId = 1,
        _alternativeVersionId = 1,
        _initialUndoRedoSnapshot = null,
        _isUndoing = false,
        _isRedoing = false,
        _instanceId = strings.singleLetterHash(MODEL_ID) {
    _onDidChangeDecorations =
        DidChangeDecorationsEmitter(_handleBeforeFireDecorationsChangedEvent);
    _eventEmitter = DidChangeContentEmitter();
    register(_onWillDispose);
    register(_onDidChangeDecorations);
    onDidChangeDecorations = _onDidChangeDecorations.event;
    register(_onDidChangeOptions);
    register(_onDidChangeAttached);
    register(_onDidChangeLineHeight);
    register(_onDidChangeFont);
    register(_eventEmitter);
    register(_languageSelectionListener);
    register(_attachedViews);

    final ITextBufferFactoryCreateResult createResult =
        createTextBuffer(source, creationOptions.defaultEOL);
    _buffer = createResult.textBuffer as PieceTreeTextBuffer;
    _bufferDisposable = createResult.disposable;

    final int bufferLineCount = _buffer.getLineCount();
    final int bufferTextLength = _buffer.getValueLengthInRange(
        Range(1, 1, bufferLineCount,
            _buffer.getLineLength(bufferLineCount) + 1),
        model.EndOfLinePreference.TextDefined);

    // !!! Make a decision in the ctor and permanently respect this decision !!!
    if (creationOptions.largeFileOptimizations) {
      _isTooLargeForTokenization =
          (bufferTextLength > TextModel.LARGE_FILE_SIZE_THRESHOLD) ||
              (bufferLineCount > TextModel.LARGE_FILE_LINE_COUNT_THRESHOLD);
      _isTooLargeForHeapOperation =
          bufferTextLength > TextModel.LARGE_FILE_HEAP_OPERATION_THRESHOLD;
    } else {
      _isTooLargeForTokenization = false;
      _isTooLargeForHeapOperation = false;
    }

    _options = TextModel.resolveOptions(_buffer, creationOptions);

    late final String languageId;
    if (languageIdOrSelection is String) {
      languageId = languageIdOrSelection;
    } else {
      final ILanguageSelection selection =
          languageIdOrSelection as ILanguageSelection;
      languageId = selection.languageId;
      _languageSelectionListener.value = selection
          .onDidChange((dynamic _) => _setLanguage(selection.languageId, null));
    }

    _languageConfigAdapter = _LanguageConfigAdapter(_languageConfigurationService);
    _languageServiceAdapter = _LanguageServiceAdapter(_languageService);

    _bracketPairs = register(BracketPairsTextModelPart(
        _BracketPairsHostAdapter(this), _languageConfigAdapter));
    _guidesTextModelPart = register(
        GuidesTextModelPart(this, _languageConfigAdapter));
    _decorationProvider =
        register(ColorizedBracketPairsDecorationProvider(this));
    _tokenizationTextModelPart = TokenizationTextModelPart(
      this,
      _BracketPairsHostForTokenizationAdapter(_bracketPairs),
      languageId,
      _attachedViews,
      _languageServiceAdapter,
      _languageConfigAdapter,
      _createTokenBackend,
      (String id) =>
          _treeSitterLibraryService?.supportsLanguage(id, null) ?? false,
    );
    _fontTokenDecorationsProvider = register(TokenizationFontDecorationProvider(
        this, _TokenizationForFontProviderAdapter(_tokenizationTextModelPart)));

    _isTooLargeForSyncing = (bufferTextLength > TextModel._MODEL_SYNC_LIMIT);

    _versionId = 1;
    _alternativeVersionId = 1;
    _initialUndoRedoSnapshot = null;

    _isDisposed = false;
    __isDisposing = false;

    _lastDecorationId = 0;
    _decorations.clear();
    _decorationsTree = DecorationsTrees();

    // 1:1: `this._register(new EditStack(...))` — the ported EditStack is not
    // an IDisposable and holds no listeners, so it needs no registration.
    _commandManager = EditStack(this, _undoRedoService);
    _isUndoing = false;
    _isRedoing = false;
    _trimAutoWhitespaceLines = null;

    register(_decorationProvider.onDidChange((Object? _) {
      _onDidChangeDecorations.beginDeferredEmit();
      _onDidChangeDecorations.fire();
      _onDidChangeDecorations.endDeferredEmit();
    }));
    register(_fontTokenDecorationsProvider
        .onDidChangeLineHeight((Set<LineHeightChangingDecoration> lines) {
      _onDidChangeDecorations.beginDeferredEmit();
      _onDidChangeDecorations.fire();
      _fireOnDidChangeLineHeight(lines);
      _onDidChangeDecorations.endDeferredEmit();
    }));
    register(_fontTokenDecorationsProvider
        .onDidChangeFont((Set<LineFontChangingDecoration> lines) {
      _onDidChangeDecorations.beginDeferredEmit();
      _onDidChangeDecorations.fire();
      _fireOnDidChangeFont(lines);
      _onDidChangeDecorations.endDeferredEmit();
    }));

    _languageService.requestRichLanguageFeatures(languageId);

    register(_languageConfigurationService.onDidChange((dynamic e) {
      _bracketPairs.handleLanguageConfigurationServiceChange(e);
      _tokenizationTextModelPart.handleLanguageConfigurationServiceChange(e);
    }));
  }

  /// 1:1: `createInstance(TokenizationTextModelPart, ...)` — the DI-created
  /// backend selection from `ITreeSitterLibraryService.supportsLanguage`.
  TokenBackendHost _createTokenBackend(dynamic languageIdObs) {
    if (_treeSitterLibraryService?.supportsLanguage(
            languageIdObs.get() as String, null) ??
        false) {
      return TreeSitterSyntaxTokenBackend(
        languageIdObs,
        _languageService.languageIdCodec,
        this,
        _attachedViews.visibleLineRanges as dynamic,
        _treeSitterLibraryService!,
        _instantiationService,
      );
    }
    // 1:1: TS passes `() => this._languageId` (the TokenizationTextModelPart
    // field), not `textModel.getLanguageId()`: the backend is created from within
    // the part's constructor, before `TextModel._tokenizationTextModelPart` is
    // assigned, so reading the model would hit an uninitialized field.
    return TokenizerSyntaxTokenBackend(_languageService.languageIdCodec, this,
        () => languageIdObs.get() as String, _attachedViews);
  }

  @override
  void dispose() {
    __isDisposing = true;
    _onWillDispose.fire(null);
    _tokenizationTextModelPart.dispose();
    _isDisposed = true;
    super.dispose();
    _bufferDisposable.dispose();
    __isDisposing = false;
    // Manually release reference to previous text buffer to avoid large leaks.
    final PieceTreeTextBuffer emptyDisposedTextBuffer =
        PieceTreeTextBuffer(<Never>[], '', '\n', false, false, true, true);
    emptyDisposedTextBuffer.dispose();
    _buffer = emptyDisposedTextBuffer;
    _bufferDisposable = Disposable.none;
  }

  void _assertNotDisposed() {
    if (_isDisposed) {
      throw BugIndicatingError('Model is disposed!');
    }
  }

  void registerViewModel(IViewModelForTextModel viewModel) {
    _viewModels.add(viewModel);
  }

  void unregisterViewModel(IViewModelForTextModel viewModel) {
    _viewModels.remove(viewModel);
  }

  bool equalsTextBuffer(ITextBuffer other) {
    _assertNotDisposed();
    return _buffer.equals(other);
  }

  ITextBuffer getTextBuffer() {
    _assertNotDisposed();
    return _buffer;
  }

  void _emitContentChangedEvent(ModelRawContentChangedEvent rawChange,
      Map<String, dynamic> change,
      [List<Selection>? resultingSelection]) {
    if (__isDisposing) {
      // Do not confuse listeners by emitting any event after disposing.
      return;
    }
    _tokenizationTextModelPart.handleDidChangeContent(change);
    _bracketPairs
        .handleDidChangeContent(_ModelContentChangedEventForBracketPairs(change));
    _fontTokenDecorationsProvider
        .handleDidChangeContent(ModelContentChangedEventForProvider(
            ((change['changes'] as List?) ?? <Object?>[])
                .map<IModelContentChange>(
                    (Object? raw) => _ModelContentChange(raw))
                .toList()));
    final InternalModelContentChangeEvent contentChangeEvent =
        InternalModelContentChangeEvent(rawChange, change);
    // Set resultingSelection early so viewModels can use it.
    if (resultingSelection != null) {
      contentChangeEvent.rawContentChangedEvent.resultingSelection =
          resultingSelection;
    }
    _onDidChangeContentOrInjectedText(contentChangeEvent);
    _eventEmitter.fire(contentChangeEvent);
  }

  void setValue(Object value,
      [TextModelEditSource? reason]) {
    _assertNotDisposed();

    if (value == null) {
      throw illegalArgument();
    }

    final ITextBufferFactoryCreateResult createResult =
        createTextBuffer(value, _options.defaultEOL.toInt());
    _setValueFromTextBuffer(createResult.textBuffer, createResult.disposable,
        reason ?? EditSources.setValue());
  }

  Map<String, dynamic> _createContentChanged2(
      Range range,
      int rangeOffset,
      int rangeLength,
      Position rangeEndPosition,
      String text,
      bool isUndoing,
      bool isRedoing,
      bool isFlush,
      bool isEolChange,
      TextModelEditSource reason) {
    return <String, dynamic>{
      'changes': <Map<String, dynamic>>[
        <String, dynamic>{
          'range': range,
          'rangeOffset': rangeOffset,
          'rangeLength': rangeLength,
          'text': text,
        }
      ],
      'eol': _buffer.getEOL(),
      'isEolChange': isEolChange,
      'versionId': getVersionId(),
      'isUndoing': isUndoing,
      'isRedoing': isRedoing,
      'isFlush': isFlush,
      'detailedReasons': <TextModelEditSource>[reason],
      'detailedReasonsChangeLengths': <int>[1],
    };
  }

  void _setValueFromTextBuffer(ITextBuffer textBuffer,
      IDisposable textBufferDisposable, TextModelEditSource reason) {
    _assertNotDisposed();
    final Range oldFullModelRange = getFullModelRange();
    final int oldModelValueLength =
        getValueLengthInRange(oldFullModelRange);
    final int endLineNumber = getLineCount();
    final int endColumn = getLineMaxColumn(endLineNumber);

    _buffer = textBuffer as PieceTreeTextBuffer;
    _bufferDisposable.dispose();
    _bufferDisposable = textBufferDisposable;
    _increaseVersionId();

    // Destroy all my decorations.
    _decorations.clear();
    _decorationsTree = DecorationsTrees();

    // Destroy my edit history and settings.
    _commandManager.clear();
    _trimAutoWhitespaceLines = null;

    _emitContentChangedEvent(
        ModelRawContentChangedEvent(
            <ModelRawChange>[ModelRawFlush()], _versionId, false, false),
        _createContentChanged2(
            Range(1, 1, endLineNumber, endColumn),
            0,
            oldModelValueLength,
            Position(endLineNumber, endColumn),
            getValue(),
            false,
            false,
            true,
            false,
            reason));
  }

  void setEOL(int eol) {
    _assertNotDisposed();
    final String newEOL =
        (eol == model.EndOfLineSequence.CRLF ? '\r\n' : '\n');
    if (_buffer.getEOL() == newEOL) {
      // Nothing to do.
      return;
    }

    final Range oldFullModelRange = getFullModelRange();
    final int oldModelValueLength = getValueLengthInRange(oldFullModelRange);
    final int endLineNumber = getLineCount();
    final int endColumn = getLineMaxColumn(endLineNumber);

    _onBeforeEOLChange();
    _buffer.setEOL(newEOL);
    _increaseVersionId();
    _onAfterEOLChange();

    _emitContentChangedEvent(
        ModelRawContentChangedEvent(
            <ModelRawChange>[ModelRawEOLChanged()], _versionId, false, false),
        _createContentChanged2(
            Range(1, 1, endLineNumber, endColumn),
            0,
            oldModelValueLength,
            Position(endLineNumber, endColumn),
            getValue(),
            false,
            false,
            false,
            true,
            EditSources.eolChange()));
  }

  void _onBeforeEOLChange() {
    // Ensure all decorations get their `range` set.
    _decorationsTree.ensureAllNodesHaveRanges(this);
  }

  void _onAfterEOLChange() {
    // Transform back `range` to offsets.
    final int versionId = getVersionId();
    final List<intervalTree.IntervalNode> allDecorations =
        _decorationsTree.collectNodesPostOrder();
    for (int i = 0, len = allDecorations.length; i < len; i++) {
      final intervalTree.IntervalNode node = allDecorations[i];
      final Range range = node.range!; // defined due to `_onBeforeEOLChange`

      final int delta = node.cachedAbsoluteStart - node.start;

      final int startOffset =
          _buffer.getOffsetAt(range.startLineNumber, range.startColumn);
      final int endOffset =
          _buffer.getOffsetAt(range.endLineNumber, range.endColumn);

      node.cachedAbsoluteStart = startOffset;
      node.cachedAbsoluteEnd = endOffset;
      node.cachedVersionId = versionId;

      node.start = startOffset - delta;
      node.end = endOffset - delta;

      intervalTree.recomputeMaxEnd(node);
    }
  }

  Object onBeforeAttached() {
    _attachedEditorCount++;
    if (_attachedEditorCount == 1) {
      _tokenizationTextModelPart.handleDidChangeAttached();
      _onDidChangeAttached.fire(null);
    }
    return _attachedViews.attachView();
  }

  void onBeforeDetached(Object view) {
    _attachedEditorCount--;
    if (_attachedEditorCount == 0) {
      _tokenizationTextModelPart.handleDidChangeAttached();
      _onDidChangeAttached.fire(null);
    }
    _attachedViews.detachView(view as IAttachedViewForSyntaxTokenBackend);
  }

  bool isAttachedToEditor() => _attachedEditorCount > 0;

  int getAttachedEditorCount() => _attachedEditorCount;

  bool isTooLargeForSyncing() => _isTooLargeForSyncing;

  bool isTooLargeForTokenization() => _isTooLargeForTokenization;

  bool isTooLargeForHeapOperation() => _isTooLargeForHeapOperation;

  bool isModelDisposed() => _isDisposed;

  bool isDominatedByLongLines() {
    _assertNotDisposed();
    if (isTooLargeForTokenization()) {
      // Cannot word wrap huge files anyways, so it doesn't really matter.
      return false;
    }
    int smallLineCharCount = 0;
    int longLineCharCount = 0;

    final int lineCount = _buffer.getLineCount();
    for (int lineNumber = 1; lineNumber <= lineCount; lineNumber++) {
      final int lineLength = _buffer.getLineLength(lineNumber);
      if (lineLength >= LONG_LINE_BOUNDARY) {
        longLineCharCount += lineLength;
      } else {
        smallLineCharCount += lineLength;
      }
    }

    return (longLineCharCount > smallLineCharCount);
  }

  @override
  URI get uri => _associatedResource;

  //#region Options

  model.TextModelResolvedOptions getOptions() {
    _assertNotDisposed();
    return _options;
  }

  FormattingOptions getFormattingOptions() {
    return FormattingOptions(_options.indentSize, _options.insertSpaces);
  }

  void updateOptions(ITextModelUpdateOptions newOpts) {
    _assertNotDisposed();
    final num tabSize = newOpts.tabSize ?? _options.tabSize;
    final Object indentSize =
        newOpts.indentSize ?? _options.originalIndentSize;
    final bool insertSpaces =
        newOpts.insertSpaces ?? _options.insertSpaces;
    final bool trimAutoWhitespace =
        newOpts.trimAutoWhitespace ?? _options.trimAutoWhitespace;
    final Object? bracketPairColorizationOptions =
        newOpts.bracketColorizationOptions ??
            _options.bracketPairColorizationOptions;

    final model.TextModelResolvedOptions resolved =
        model.TextModelResolvedOptions(
            model.TextModelResolvedOptionsSource(
      tabSize: tabSize,
      indentSize: indentSize,
      insertSpaces: insertSpaces,
      defaultEOL: _options.defaultEOL,
      trimAutoWhitespace: trimAutoWhitespace,
      bracketPairColorizationOptions: bracketPairColorizationOptions,
    ));

    if (_options.equals(resolved)) {
      return;
    }

    final Map<String, bool> e = _options.createChangeEvent(resolved);
    _options = resolved;

    _bracketPairs.handleDidChangeOptions(_ModelOptionsChangedEvent());
    _decorationProvider.handleDidChangeOptions(e);
    _onDidChangeOptions.fire(e);
  }

  void detectIndentation(bool defaultInsertSpaces, int defaultTabSize) {
    _assertNotDisposed();
    final IGuessedIndentation guessedIndentation =
        guessIndentation(_buffer, defaultTabSize, defaultInsertSpaces);
    updateOptions(ITextModelUpdateOptions(
      insertSpaces: guessedIndentation.insertSpaces,
      tabSize: guessedIndentation.tabSize,
      indentSize: guessedIndentation.tabSize,
    ));
  }

  String normalizeIndentationForModel(String str) {
    _assertNotDisposed();
    return indentation.normalizeIndentation(str, _options.indentSize.toInt(),
        _options.insertSpaces);
  }

  /// 1:1: TS `ITextModel.normalizeIndentation(str)` (model.ts). The port
  /// renamed the implementation to `normalizeIndentationForModel`; this alias
  /// exposes the original name used by snippetSession.
  String normalizeIndentation(String str) =>
      normalizeIndentationForModel(str);

  //#endregion

  //#region Reading

  @override
  int getVersionId() {
    _assertNotDisposed();
    return _versionId;
  }

  bool mightContainRTL() => _buffer.mightContainRTL();

  bool mightContainUnusualLineTerminators() =>
      _buffer.mightContainUnusualLineTerminators();

  void removeUnusualLineTerminators([List<Selection>? selections]) {
    final List<model.FindMatch> matches = findMatches(
        strings.UNUSUAL_LINE_TERMINATORS.pattern,
        false,
        true,
        false,
        null,
        false,
        Constants.MAX_SAFE_SMALL_INTEGER);
    _buffer.resetMightContainUnusualLineTerminators();
    pushEditOperations(
        selections,
        matches
            .map((model.FindMatch m) =>
                IIdentifiedSingleEditOperation(m.range, text: null))
            .toList(),
        null);
  }

  bool mightContainNonBasicASCII() => _buffer.mightContainNonBasicASCII();

  @override
  int getAlternativeVersionId() {
    _assertNotDisposed();
    return _alternativeVersionId;
  }

  ResourceEditStackSnapshot? getInitialUndoRedoSnapshot() {
    _assertNotDisposed();
    return _initialUndoRedoSnapshot;
  }

  @override
  int getOffsetAt(dynamic rawPosition) {
    _assertNotDisposed();
    final Position position = _validatePosition(
        rawPosition.lineNumber as num,
        rawPosition.column as num,
        StringOffsetValidationType.Relaxed);
    return _buffer.getOffsetAt(position.lineNumber, position.column);
  }

  Position getPositionAt(int rawOffset) {
    _assertNotDisposed();
    final int offset =
        math.min(_buffer.getLength(), math.max(0, rawOffset));
    return _buffer.getPositionAt(offset);
  }

  void _increaseVersionId() {
    _versionId = _versionId + 1;
    _alternativeVersionId = _versionId;
  }

  void overwriteVersionId(int versionId) {
    _versionId = versionId;
  }

  void overwriteAlternativeVersionId(int newAlternativeVersionId) {
    _alternativeVersionId = newAlternativeVersionId;
  }

  void overwriteInitialUndoRedoSnapshot(
      ResourceEditStackSnapshot? newInitialUndoRedoSnapshot) {
    _initialUndoRedoSnapshot = newInitialUndoRedoSnapshot;
  }

  String getValue([int? eol, bool preserveBOM = false]) {
    _assertNotDisposed();
    if (isTooLargeForHeapOperation()) {
      throw BugIndicatingError('Operation would exceed heap memory limits');
    }

    final Range fullModelRange = getFullModelRange();
    final String fullModelValue = getValueInRange(fullModelRange, eol);

    if (preserveBOM) {
      return _buffer.getBOM() + fullModelValue;
    }

    return fullModelValue;
  }

  ITextSnapshot createSnapshot([bool preserveBOM = false]) {
    return TextModelSnapshot(_buffer.createSnapshot(preserveBOM));
  }

  int getValueLength([int? eol, bool preserveBOM = false]) {
    _assertNotDisposed();
    final Range fullModelRange = getFullModelRange();
    final int fullModelValue =
        getValueLengthInRange(fullModelRange, eol);

    if (preserveBOM) {
      return _buffer.getBOM().length + fullModelValue;
    }

    return fullModelValue;
  }

  @override
  String getValueInRange(dynamic rawRange, [int? eol]) {
    _assertNotDisposed();
    // `ModelLineProjection` passes the `IRange`-shaped object literal used by
    // the TS source (carried as a Map by the port); normalize it to `Range`.
    if (rawRange is Map) {
      rawRange = Range(
        (rawRange['startLineNumber'] as num).toInt(),
        (rawRange['startColumn'] as num).toInt(),
        (rawRange['endLineNumber'] as num).toInt(),
        (rawRange['endColumn'] as num).toInt(),
      );
    }
    return _buffer.getValueInRange(validateRange(rawRange),
        eol ?? model.EndOfLinePreference.TextDefined);
  }

  int getValueLengthInRange(IRange rawRange,
      [int? eol]) {
    _assertNotDisposed();
    return _buffer.getValueLengthInRange(validateRange(rawRange),
        eol ?? model.EndOfLinePreference.TextDefined);
  }

  int getCharacterCountInRange(IRange rawRange,
      [int eol = model.EndOfLinePreference.TextDefined]) {
    _assertNotDisposed();
    return _buffer.getCharacterCountInRange(validateRange(rawRange), eol);
  }

  @override
  int getLineCount() {
    _assertNotDisposed();
    return _buffer.getLineCount();
  }

  @override
  String getLineContent(int lineNumber) {
    _assertNotDisposed();
    if (lineNumber < 1 || lineNumber > getLineCount()) {
      throw BugIndicatingError('Illegal value for lineNumber');
    }

    return _buffer.getLineContent(lineNumber);
  }

  @override
  int getLineLength(int lineNumber) {
    _assertNotDisposed();
    if (lineNumber < 1 || lineNumber > getLineCount()) {
      throw BugIndicatingError('Illegal value for lineNumber');
    }

    return _buffer.getLineLength(lineNumber);
  }

  List<String> getLinesContent() {
    _assertNotDisposed();
    if (isTooLargeForHeapOperation()) {
      throw BugIndicatingError('Operation would exceed heap memory limits');
    }

    return _buffer.getLinesContent();
  }

  @override
  String getEOL() {
    _assertNotDisposed();
    return _buffer.getEOL();
  }

  int getEndOfLineSequence() {
    _assertNotDisposed();
    return (_buffer.getEOL() == '\n'
        ? model.EndOfLineSequence.LF
        : model.EndOfLineSequence.CRLF);
  }

  int getLineMinColumn(int lineNumber) {
    _assertNotDisposed();
    return 1;
  }

  @override
  int getLineMaxColumn(int lineNumber) {
    _assertNotDisposed();
    if (lineNumber < 1 || lineNumber > getLineCount()) {
      throw BugIndicatingError('Illegal value for lineNumber');
    }
    return _buffer.getLineLength(lineNumber) + 1;
  }

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) {
    _assertNotDisposed();
    if (lineNumber < 1 || lineNumber > getLineCount()) {
      throw BugIndicatingError('Illegal value for lineNumber');
    }
    return _buffer.getLineFirstNonWhitespaceColumn(lineNumber);
  }

  int getLineLastNonWhitespaceColumn(int lineNumber) {
    _assertNotDisposed();
    if (lineNumber < 1 || lineNumber > getLineCount()) {
      throw BugIndicatingError('Illegal value for lineNumber');
    }
    return _buffer.getLineLastNonWhitespaceColumn(lineNumber);
  }

  /// Validates `range` is within buffer bounds, but allows it to sit in between
  /// surrogate pairs, etc. Will try to not allocate if possible.
  Range _validateRangeRelaxedNoAllocations(IRange range) {
    final int linesCount = _buffer.getLineCount();

    final int initialStartLineNumber = range.startLineNumber;
    final int initialStartColumn = range.startColumn;
    int startLineNumber = (initialStartLineNumber is num &&
            !initialStartLineNumber.isNaN)
        ? initialStartLineNumber.floor()
        : 1;
    int startColumn =
        (initialStartColumn is num && !initialStartColumn.isNaN)
            ? initialStartColumn.floor()
            : 1;

    if (startLineNumber < 1) {
      startLineNumber = 1;
      startColumn = 1;
    } else if (startLineNumber > linesCount) {
      startLineNumber = linesCount;
      startColumn = getLineMaxColumn(startLineNumber);
    } else {
      if (startColumn <= 1) {
        startColumn = 1;
      } else {
        final int maxColumn = getLineMaxColumn(startLineNumber);
        if (startColumn >= maxColumn) {
          startColumn = maxColumn;
        }
      }
    }

    final int initialEndLineNumber = range.endLineNumber;
    final int initialEndColumn = range.endColumn;
    int endLineNumber =
        (initialEndLineNumber is num && !initialEndLineNumber.isNaN)
            ? initialEndLineNumber.floor()
            : 1;
    int endColumn = (initialEndColumn is num && !initialEndColumn.isNaN)
        ? initialEndColumn.floor()
        : 1;

    if (endLineNumber < 1) {
      endLineNumber = 1;
      endColumn = 1;
    } else if (endLineNumber > linesCount) {
      endLineNumber = linesCount;
      endColumn = getLineMaxColumn(endLineNumber);
    } else {
      if (endColumn <= 1) {
        endColumn = 1;
      } else {
        final int maxColumn = getLineMaxColumn(endLineNumber);
        if (endColumn >= maxColumn) {
          endColumn = maxColumn;
        }
      }
    }

    if (initialStartLineNumber == startLineNumber &&
        initialStartColumn == startColumn &&
        initialEndLineNumber == endLineNumber &&
        initialEndColumn == endColumn &&
        range is Range &&
        range is! Selection) {
      return range;
    }

    return Range(startLineNumber, startColumn, endLineNumber, endColumn);
  }

  /// Replay aid for the official test call
  /// `model._validateRangeRelaxedNoAllocations(new Range(undefined, 0,
  /// undefined, 1))`: TS range fields may be `undefined`, while Dart's [Range]
  /// is `int`-typed, so non-numbers fall back to the same `1` the method uses.
  Range validateRangeRelaxedNoAllocationsForTest(Object? startLineNumber,
      Object? startColumn, Object? endLineNumber, Object? endColumn) {
    int asIntOrOne(Object? v) => (v is num && !v.isNaN) ? v.floor() : 1;
    return _validateRangeRelaxedNoAllocations(Range(
        asIntOrOne(startLineNumber),
        asIntOrOne(startColumn),
        asIntOrOne(endLineNumber),
        asIntOrOne(endColumn)));
  }

  bool _isValidPosition(
      num lineNumber, num column, int validationType) {
    if (lineNumber.isNaN || column.isNaN) {
      return false;
    }

    if (lineNumber < 1 || column < 1) {
      return false;
    }

    if (lineNumber.toInt() != lineNumber || column.toInt() != column) {
      return false;
    }

    final int lineCount = _buffer.getLineCount();
    if (lineNumber > lineCount) {
      return false;
    }

    if (column == 1) {
      return true;
    }

    final int maxColumn = getLineMaxColumn(lineNumber.toInt());
    if (column > maxColumn) {
      return false;
    }

    if (validationType == StringOffsetValidationType.SurrogatePairs) {
      // !!At this point, column > 1
      final int charCodeBefore =
          _buffer.getLineCharCode(lineNumber.toInt(), column.toInt() - 2);
      if (strings.isHighSurrogate(charCodeBefore)) {
        return false;
      }
    }

    return true;
  }

  Position _validatePosition(num _lineNumber, num _column, int validationType) {
    final int lineNumber = (!_lineNumber.isNaN) ? _lineNumber.floor() : 1;
    final int column = (!_column.isNaN) ? _column.floor() : 1;
    final int lineCount = _buffer.getLineCount();

    if (lineNumber < 1) {
      return Position(1, 1);
    }

    if (lineNumber > lineCount) {
      return Position(lineCount, getLineMaxColumn(lineCount));
    }

    if (column <= 1) {
      return Position(lineNumber, 1);
    }

    final int maxColumn = getLineMaxColumn(lineNumber);
    if (column >= maxColumn) {
      return Position(lineNumber, maxColumn);
    }

    if (validationType == StringOffsetValidationType.SurrogatePairs) {
      // If the position would end up in the middle of a high-low surrogate
      // pair, we move it to before the pair.
      final int charCodeBefore =
          _buffer.getLineCharCode(lineNumber, column - 2);
      if (strings.isHighSurrogate(charCodeBefore)) {
        return Position(lineNumber, column - 1);
      }
    }

    return Position(lineNumber, column);
  }

  @override
  Position validatePosition(dynamic position) {
    const int validationType = StringOffsetValidationType.SurrogatePairs;
    _assertNotDisposed();

    // Avoid object allocation and cover most likely case.
    if (position is Position) {
      if (_isValidPosition(
          position.lineNumber, position.column, validationType)) {
        return position;
      }
    }

    return _validatePosition(
        position.lineNumber as num, position.column as num, validationType);
  }

  bool isValidRange(Range range) {
    return _isValidRange(range, StringOffsetValidationType.SurrogatePairs);
  }

  bool _isValidRange(Range range, int validationType) {
    final int startLineNumber = range.startLineNumber;
    final int startColumn = range.startColumn;
    final int endLineNumber = range.endLineNumber;
    final int endColumn = range.endColumn;

    if (!_isValidPosition(
        startLineNumber, startColumn, StringOffsetValidationType.Relaxed)) {
      return false;
    }
    if (!_isValidPosition(
        endLineNumber, endColumn, StringOffsetValidationType.Relaxed)) {
      return false;
    }

    if (validationType == StringOffsetValidationType.SurrogatePairs) {
      final int charCodeBeforeStart = (startColumn > 1
          ? _buffer.getLineCharCode(startLineNumber, startColumn - 2)
          : 0);
      final int charCodeBeforeEnd = (endColumn > 1 &&
              endColumn <= _buffer.getLineLength(endLineNumber)
          ? _buffer.getLineCharCode(endLineNumber, endColumn - 2)
          : 0);

      final bool startInsideSurrogatePair =
          strings.isHighSurrogate(charCodeBeforeStart);
      final bool endInsideSurrogatePair =
          strings.isHighSurrogate(charCodeBeforeEnd);

      if (!startInsideSurrogatePair && !endInsideSurrogatePair) {
        return true;
      }
      return false;
    }

    return true;
  }

  @override
  Range validateRange(dynamic _range) {
    const int validationType = StringOffsetValidationType.SurrogatePairs;
    _assertNotDisposed();

    // Avoid object allocation and cover most likely case.
    if ((_range is Range) && (_range is! Selection)) {
      if (_isValidRange(_range, validationType)) {
        return _range;
      }
    }

    final dynamic range = _range;
    final Position start = _validatePosition(range.startLineNumber as num,
        range.startColumn as num, StringOffsetValidationType.Relaxed);
    final Position end = _validatePosition(range.endLineNumber as num,
        range.endColumn as num, StringOffsetValidationType.Relaxed);

    final int startLineNumber = start.lineNumber;
    final int startColumn = start.column;
    final int endLineNumber = end.lineNumber;
    final int endColumn = end.column;

    if (validationType == StringOffsetValidationType.SurrogatePairs) {
      final int charCodeBeforeStart = (startColumn > 1
          ? _buffer.getLineCharCode(startLineNumber, startColumn - 2)
          : 0);
      final int charCodeBeforeEnd = (endColumn > 1 &&
              endColumn <= _buffer.getLineLength(endLineNumber)
          ? _buffer.getLineCharCode(endLineNumber, endColumn - 2)
          : 0);

      final bool startInsideSurrogatePair =
          strings.isHighSurrogate(charCodeBeforeStart);
      final bool endInsideSurrogatePair =
          strings.isHighSurrogate(charCodeBeforeEnd);

      if (!startInsideSurrogatePair && !endInsideSurrogatePair) {
        return Range(startLineNumber, startColumn, endLineNumber, endColumn);
      }

      if (startLineNumber == endLineNumber && startColumn == endColumn) {
        // do not expand a collapsed range, simply move it to a valid location
        return Range(startLineNumber, startColumn - 1, endLineNumber,
            endColumn - 1);
      }

      if (startInsideSurrogatePair && endInsideSurrogatePair) {
        // expand range at both ends
        return Range(
            startLineNumber, startColumn - 1, endLineNumber, endColumn + 1);
      }

      if (startInsideSurrogatePair) {
        // only expand range at the start
        return Range(startLineNumber, startColumn - 1, endLineNumber, endColumn);
      }

      // only expand range at the end
      return Range(startLineNumber, startColumn, endLineNumber, endColumn + 1);
    }

    return Range(startLineNumber, startColumn, endLineNumber, endColumn);
  }

  Position modifyPosition(IPosition rawPosition, int offset) {
    _assertNotDisposed();
    final int candidate = getOffsetAt(rawPosition) + offset;
    return getPositionAt(
        math.min(_buffer.getLength(), math.max(0, candidate)));
  }

  Range getFullModelRange() {
    _assertNotDisposed();
    final int lineCount = getLineCount();
    return Range(1, 1, lineCount, getLineMaxColumn(lineCount));
  }

  List<model.FindMatch> _findMatchesLineByLine(Range searchRange,
      model.SearchData searchData, bool captureMatches, int limitResultCount) {
    return _buffer.findMatchesLineByLine(
        searchRange, searchData, captureMatches, limitResultCount);
  }

  List<model.FindMatch> findMatches(
      String searchString,
      Object? rawSearchScope,
      bool isRegex,
      bool matchCase,
      String? wordSeparators,
      bool captureMatches,
      [int limitResultCount = LIMIT_FIND_COUNT]) {
    _assertNotDisposed();

    List<Range>? searchRanges;

    if (rawSearchScope != null && rawSearchScope is! bool) {
      final Object scope = rawSearchScope;
      final List<Object?> scopes =
          (scope is List) ? scope : <Object?>[scope];

      if (scopes.every((Object? searchScope) =>
          Range.isIRange(searchScope))) {
        searchRanges = scopes
            .map((Object? searchScope) =>
                validateRange(searchScope as IRange))
            .toList();
      }
    }

    if (searchRanges == null) {
      searchRanges = <Range>[getFullModelRange()];
    }

    searchRanges.sort((Range d1, Range d2) =>
        d1.startLineNumber - d2.startLineNumber != 0
            ? d1.startLineNumber - d2.startLineNumber
            : d1.startColumn - d2.startColumn);

    final List<Range> uniqueSearchRanges = <Range>[];
    uniqueSearchRanges.add(searchRanges.reduce((Range prev, Range curr) {
      if (Range.areIntersecting(prev, curr)) {
        return prev.plusRange(curr);
      }

      uniqueSearchRanges.add(prev);
      return curr;
    }));

    List<model.FindMatch> Function(Range) matchMapper;
    if (!isRegex && searchString.indexOf('\n') < 0) {
      // not regex, not multi line
      final SearchParams searchParams =
          SearchParams(searchString, isRegex, matchCase, wordSeparators);
      final model.SearchData? searchData =
          searchParams.parseSearchRequest();

      if (searchData == null) {
        return <model.FindMatch>[];
      }

      matchMapper = (Range searchRange) => _findMatchesLineByLine(
          searchRange, searchData, captureMatches, limitResultCount);
    } else {
      matchMapper = (Range searchRange) => TextModelSearch.findMatches(
          this,
          SearchParams(searchString, isRegex, matchCase, wordSeparators),
          searchRange,
          captureMatches,
          limitResultCount);
    }

    final List<model.FindMatch> result = <model.FindMatch>[];
    for (final Range range in uniqueSearchRanges) {
      pushMany(result, matchMapper(range));
    }
    return result;
  }

  model.FindMatch? findNextMatch(
      String searchString,
      IPosition rawSearchStart,
      bool isRegex,
      bool matchCase,
      String? wordSeparators,
      bool captureMatches) {
    _assertNotDisposed();
    final Position searchStart = validatePosition(rawSearchStart);

    if (!isRegex && searchString.indexOf('\n') < 0) {
      final SearchParams searchParams =
          SearchParams(searchString, isRegex, matchCase, wordSeparators);
      final model.SearchData? searchData =
          searchParams.parseSearchRequest();
      if (searchData == null) {
        return null;
      }

      final int lineCount = getLineCount();
      Range searchRange = Range(searchStart.lineNumber, searchStart.column,
          lineCount, getLineMaxColumn(lineCount));
      List<model.FindMatch> ret =
          _findMatchesLineByLine(searchRange, searchData, captureMatches, 1);
      TextModelSearch.findNextMatch(
          this,
          SearchParams(searchString, isRegex, matchCase, wordSeparators),
          searchStart,
          captureMatches);
      if (ret.isNotEmpty) {
        return ret[0];
      }

      searchRange = Range(1, 1, searchStart.lineNumber,
          getLineMaxColumn(searchStart.lineNumber));
      ret = _findMatchesLineByLine(searchRange, searchData, captureMatches, 1);

      if (ret.isNotEmpty) {
        return ret[0];
      }

      return null;
    }

    return TextModelSearch.findNextMatch(
        this,
        SearchParams(searchString, isRegex, matchCase, wordSeparators),
        searchStart,
        captureMatches);
  }

  model.FindMatch? findPreviousMatch(
      String searchString,
      IPosition rawSearchStart,
      bool isRegex,
      bool matchCase,
      String? wordSeparators,
      bool captureMatches) {
    _assertNotDisposed();
    final Position searchStart = validatePosition(rawSearchStart);
    return TextModelSearch.findPreviousMatch(
        this,
        SearchParams(searchString, isRegex, matchCase, wordSeparators),
        searchStart,
        captureMatches);
  }

  //#endregion

  //#region Editing

  void pushStackElement() {
    _commandManager.pushStackElement();
  }

  void popStackElement() {
    _commandManager.popStackElement();
  }

  void pushEOL(int eol) {
    final int currentEOL = (getEOL() == '\n'
        ? model.EndOfLineSequence.LF
        : model.EndOfLineSequence.CRLF);
    if (currentEOL == eol) {
      return;
    }
    try {
      _onDidChangeDecorations.beginDeferredEmit();
      _eventEmitter.beginDeferredEmit();
      if (_initialUndoRedoSnapshot == null) {
        _initialUndoRedoSnapshot =
            _undoRedoService.createSnapshot(uri);
      }
      _commandManager.pushEOL(eol);
    } finally {
      _eventEmitter.endDeferredEmit();
      _onDidChangeDecorations.endDeferredEmit();
    }
  }

  model.ValidAnnotatedEditOperation _validateEditOperation(
      Object? rawOperation) {
    if (rawOperation is model.ValidAnnotatedEditOperation) {
      return rawOperation;
    }

    final IIdentifiedSingleEditOperation op =
        rawOperation is IIdentifiedSingleEditOperation
            ? rawOperation
            : rawOperation is ISingleEditOperation
                ? IIdentifiedSingleEditOperation(rawOperation.range,
                    text: rawOperation.text,
                    forceMoveMarkers: rawOperation.forceMoveMarkers)
                : rawOperation as IIdentifiedSingleEditOperation;

    final Range validatedRange = validateRange(op.range);

    // Normalize edit when replacement text ends with lone CR
    // and the range ends right before a CRLF in the buffer.
    // We strip the trailing CR from the replacement text.
    String? opText = op.text;
    if (opText != null) {
      final bool endsWithLoneCR = (opText.isNotEmpty &&
          opText.codeUnitAt(opText.length - 1) == CharCode.CarriageReturn);
      final bool removeTrailingCR = (getEOL() == '\r\n' &&
          endsWithLoneCR &&
          validatedRange.endColumn ==
              getLineMaxColumn(validatedRange.endLineNumber));
      if (removeTrailingCR) {
        opText = opText.substring(0, opText.length - 1);
      }
    }

    return model.ValidAnnotatedEditOperation(
      op.identifier ?? null,
      validatedRange,
      opText,
      op.forceMoveMarkers ?? false,
      op.isAutoWhitespaceEdit ?? false,
      op.isTracked ?? false,
    );
  }

  List<model.ValidAnnotatedEditOperation> _validateEditOperations(
      List<Object?> rawOperations) {
    final List<model.ValidAnnotatedEditOperation> result =
        <model.ValidAnnotatedEditOperation>[];
    for (int i = 0, len = rawOperations.length; i < len; i++) {
      result.add(_validateEditOperation(rawOperations[i]));
    }
    return result;
  }

  void edit(TextEdit edit, [TextModelEditSource? reason]) {
    pushEditOperations(
        null,
        edit.replacements
            .map((dynamic r) => IIdentifiedSingleEditOperation(r.range as IRange,
                text: r.text as String?))
            .toList(),
        null);
  }

  List<Selection>? pushEditOperations(
      List<Selection>? beforeCursorState,
      List<Object?> editOperations,
      ICursorStateComputer? cursorStateComputer,
      [UndoRedoGroup? group,
      TextModelEditSource? reason]) {
    try {
      _onDidChangeDecorations.beginDeferredEmit();
      _eventEmitter.beginDeferredEmit();
      return _pushEditOperations(beforeCursorState,
          _validateEditOperations(editOperations), cursorStateComputer, group,
          reason);
    } finally {
      _eventEmitter.endDeferredEmit();
      _onDidChangeDecorations.endDeferredEmit();
    }
  }

  List<Selection>? _pushEditOperations(
      List<Selection>? beforeCursorState,
      List<model.ValidAnnotatedEditOperation> editOperations,
      ICursorStateComputer? cursorStateComputer,
      [UndoRedoGroup? group,
      TextModelEditSource? reason]) {
    if (_options.trimAutoWhitespace && _trimAutoWhitespaceLines != null) {
      // Go through each saved line number and insert a trim whitespace edit
      // if it is safe to do so (no conflicts with other edits).
      final List<({Range range, String? text})> incomingEdits =
          editOperations
              .map((model.ValidAnnotatedEditOperation op) =>
                  (range: validateRange(op.range), text: op.text))
              .toList();

      // Sometimes, auto-formatters change ranges automatically which can cause
      // undesired auto whitespace trimming near the cursor. We'll use the
      // following heuristic: if the edits occur near the cursor, then it's ok
      // to trim auto whitespace.
      bool editsAreNearCursors = true;
      if (beforeCursorState != null) {
        for (int i = 0, len = beforeCursorState.length; i < len; i++) {
          final Selection sel = beforeCursorState[i];
          bool foundEditNearSel = false;
          for (int j = 0, lenJ = incomingEdits.length; j < lenJ; j++) {
            final Range editRange = incomingEdits[j].range;
            final bool selIsAbove =
                editRange.startLineNumber > sel.endLineNumber;
            final bool selIsBelow =
                sel.startLineNumber > editRange.endLineNumber;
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

      if (editsAreNearCursors) {
        for (int i = 0, len = _trimAutoWhitespaceLines!.length;
            i < len;
            i++) {
          final int trimLineNumber = _trimAutoWhitespaceLines![i];
          final int maxLineColumn = getLineMaxColumn(trimLineNumber);

          bool allowTrimLine = true;
          for (int j = 0, lenJ = incomingEdits.length; j < lenJ; j++) {
            final Range editRange = incomingEdits[j].range;
            final String? editText = incomingEdits[j].text;

            if (trimLineNumber < editRange.startLineNumber ||
                trimLineNumber > editRange.endLineNumber) {
              // `trimLine` is completely outside this edit
              continue;
            }

            if (trimLineNumber == editRange.startLineNumber &&
                editRange.startColumn == maxLineColumn &&
                editRange.isEmpty() &&
                editText != null &&
                editText.isNotEmpty &&
                editText[0] == '\n') {
              // This edit inserts a new line (and maybe other text) after
              // `trimLine`
              continue;
            }

            if (trimLineNumber == editRange.startLineNumber &&
                editRange.startColumn == 1 &&
                editRange.isEmpty() &&
                editText != null &&
                editText.isNotEmpty &&
                editText[editText.length - 1] == '\n') {
              // This edit inserts a new line (and maybe other text) before
              // `trimLine`
              continue;
            }

            // Looks like we can't trim this line as it would interfere with an
            // incoming edit.
            allowTrimLine = false;
            break;
          }

          if (allowTrimLine) {
            final Range trimRange =
                Range(trimLineNumber, 1, trimLineNumber, maxLineColumn);
            editOperations.add(model.ValidAnnotatedEditOperation(
                null, trimRange, null, false, false, false));
          }
        }
      }

      _trimAutoWhitespaceLines = null;
    }
    if (_initialUndoRedoSnapshot == null) {
      _initialUndoRedoSnapshot = _undoRedoService.createSnapshot(uri);
    }
    // 1:1: TS passes the validated (annotated) operations straight through to
    // EditStack/applyEdits. Keeping them annotated preserves `identifier` and
    // `isTracked`, which snippetSession relies on to recognise its own edits.
    return _commandManager.pushEditOperation(
        beforeCursorState, editOperations, cursorStateComputer, group, reason);
  }

  @override
  void applyUndo(List<TextChange> changes, int beforeEOL, int beforeVersionId,
      List<Selection>? beforeCursorState) {
    _applyUndo(changes, beforeEOL, beforeVersionId, beforeCursorState);
  }

  @override
  void applyRedo(List<TextChange> changes, int afterEOL, int afterVersionId,
      List<Selection>? afterCursorState) {
    _applyRedo(changes, afterEOL, afterVersionId, afterCursorState);
  }

  void _applyUndo(List<TextChange> changes, int eol,
      int resultingAlternativeVersionId, List<Selection>? resultingSelection) {
    final List<ISingleEditOperation> edits =
        changes.map<ISingleEditOperation>((TextChange change) {
      final Position rangeStart = getPositionAt(change.newPosition);
      final Position rangeEnd = getPositionAt(change.newEnd);
      return ISingleEditOperation(
          Range(rangeStart.lineNumber, rangeStart.column, rangeEnd.lineNumber,
              rangeEnd.column),
          change.oldText);
    }).toList();
    _applyUndoRedoEdits(edits, eol, true, false, resultingAlternativeVersionId,
        resultingSelection);
  }

  void _applyRedo(List<TextChange> changes, int eol,
      int resultingAlternativeVersionId, List<Selection>? resultingSelection) {
    final List<ISingleEditOperation> edits =
        changes.map<ISingleEditOperation>((TextChange change) {
      final Position rangeStart = getPositionAt(change.oldPosition);
      final Position rangeEnd = getPositionAt(change.oldEnd);
      return ISingleEditOperation(
          Range(rangeStart.lineNumber, rangeStart.column, rangeEnd.lineNumber,
              rangeEnd.column),
          change.newText);
    }).toList();
    _applyUndoRedoEdits(edits, eol, false, true, resultingAlternativeVersionId,
        resultingSelection);
  }

  void _applyUndoRedoEdits(
      List<ISingleEditOperation> edits,
      int eol,
      bool isUndoing,
      bool isRedoing,
      int resultingAlternativeVersionId,
      List<Selection>? resultingSelection) {
    try {
      _onDidChangeDecorations.beginDeferredEmit();
      _eventEmitter.beginDeferredEmit();
      _isUndoing = isUndoing;
      _isRedoing = isRedoing;
      final List<model.ValidAnnotatedEditOperation> operations =
          _validateEditOperations(edits);
      _doApplyEdits(operations, false, EditSources.applyEdits(),
          resultingSelection);
      setEOL(eol);
      overwriteAlternativeVersionId(resultingAlternativeVersionId);
    } finally {
      _isUndoing = false;
      _isRedoing = false;
      _eventEmitter.endDeferredEmit(resultingSelection);
      _onDidChangeDecorations.endDeferredEmit();
    }
  }

  @override
  List<IValidEditOperationCarrier> applyEdits(
      List<Object?> rawOperations, bool computeUndoEdits,
      TextModelEditSource reason) {
    try {
      _onDidChangeDecorations.beginDeferredEmit();
      _eventEmitter.beginDeferredEmit();
      final List<model.ValidAnnotatedEditOperation> operations =
          _validateEditOperations(rawOperations);
      final Object? result =
          _doApplyEdits(operations, computeUndoEdits, reason, null);
      return result == null
          ? <IValidEditOperationCarrier>[]
          : result as List<IValidEditOperationCarrier>;
    } finally {
      _eventEmitter.endDeferredEmit();
      _onDidChangeDecorations.endDeferredEmit();
    }
  }

  /// 1:1: `applyEdits(operations[, computeUndoEdits][, reason])` overloads —
  /// the narrowed form used by callers (returns reverse edits when requested).
  List<IValidEditOperationCarrier> applyEditsWithResult(
      List<Object?> rawOperations,
      [bool computeUndoEdits = false,
      TextModelEditSource? reason]) {
    try {
      _onDidChangeDecorations.beginDeferredEmit();
      _eventEmitter.beginDeferredEmit();
      final List<model.ValidAnnotatedEditOperation> operations =
          _validateEditOperations(rawOperations);
      final Object? result = _doApplyEdits(operations, computeUndoEdits,
          reason ?? EditSources.applyEdits(), null);
      return result == null
          ? <IValidEditOperationCarrier>[]
          : result as List<IValidEditOperationCarrier>;
    } finally {
      _eventEmitter.endDeferredEmit();
      _onDidChangeDecorations.endDeferredEmit();
    }
  }

  Object? _doApplyEdits(
      List<model.ValidAnnotatedEditOperation> rawOperations,
      bool computeUndoEdits,
      TextModelEditSource reason,
      [List<Selection>? resultingSelection]) {
    final int oldLineCount = _buffer.getLineCount();
    final model.ApplyEditsResult result = _buffer.applyEdits(
        rawOperations, _options.trimAutoWhitespace, computeUndoEdits);
    final int newLineCount = _buffer.getLineCount();

    final List<IInternalModelContentChange> contentChanges =
        result.changes.cast<IInternalModelContentChange>();
    _trimAutoWhitespaceLines =
        result.trimAutoWhitespaceLineNumbers?.map((num n) => n.toInt()).toList();

    if (contentChanges.isNotEmpty) {
      // We do a first pass to update decorations
      // because we want to read decorations in the second pass
      // where we will emit content change events
      // and we want to read the final decorations.
      for (int i = 0, len = contentChanges.length; i < len; i++) {
        final IInternalModelContentChange change = contentChanges[i];
        _decorationsTree.acceptReplace(change.rangeOffset, change.rangeLength,
            change.text.length, change.forceMoveMarkers);
      }

      final List<ModelRawChange> rawContentChanges = <ModelRawChange>[];

      _increaseVersionId();

      int lineCount = oldLineCount;
      for (int i = 0, len = contentChanges.length; i < len; i++) {
        final IInternalModelContentChange change = contentChanges[i];
        final int eolCount = countEOL(change.text).$1;
        _onDidChangeDecorations.fire();

        final int startLineNumber = change.range.startLineNumber;
        final int endLineNumber = change.range.endLineNumber;

        final int deletingLinesCnt = endLineNumber - startLineNumber;
        final int insertingLinesCnt = eolCount;
        final int editingLinesCnt =
            math.min(deletingLinesCnt, insertingLinesCnt);

        final int changeLineCountDelta = (insertingLinesCnt - deletingLinesCnt);

        final int currentEditStartLineNumber =
            newLineCount - lineCount - changeLineCountDelta + startLineNumber;

        for (int j = editingLinesCnt; j >= 0; j--) {
          final int editLineNumber = startLineNumber + j;
          final int currentEditLineNumber = currentEditStartLineNumber + j;

          rawContentChanges
              .add(ModelRawLineChanged(editLineNumber, currentEditLineNumber));
        }

        if (editingLinesCnt < deletingLinesCnt) {
          // Must delete some lines.
          final int spliceStartLineNumber = startLineNumber + editingLinesCnt;
          final int cnt = insertingLinesCnt - deletingLinesCnt;
          final int lastUntouchedLinePostEdit =
              newLineCount - lineCount - cnt + spliceStartLineNumber;
          rawContentChanges.add(ModelRawLinesDeleted(
              spliceStartLineNumber + 1, endLineNumber,
              lastUntouchedLinePostEdit));
        }

        if (editingLinesCnt < insertingLinesCnt) {
          // Must insert some lines.
          final int spliceLineNumber = startLineNumber + editingLinesCnt;
          final int cnt = insertingLinesCnt - editingLinesCnt;
          final int fromLineNumber =
              newLineCount - lineCount - cnt + spliceLineNumber + 1;
          rawContentChanges.add(ModelRawLinesInserted(
              spliceLineNumber + 1, fromLineNumber, cnt));
        }

        lineCount += changeLineCountDelta;
      }

      _emitContentChangedEvent(
          ModelRawContentChangedEvent(
              rawContentChanges, getVersionId(), _isUndoing, _isRedoing),
          <String, dynamic>{
            'changes': contentChanges,
            'eol': _buffer.getEOL(),
            'isEolChange': false,
            'versionId': getVersionId(),
            'isUndoing': _isUndoing,
            'isRedoing': _isRedoing,
            'isFlush': false,
            'detailedReasons': <TextModelEditSource>[reason],
            'detailedReasonsChangeLengths': <int>[contentChanges.length],
          },
          resultingSelection);
    }

    return (result.reverseEdits == null
        ? null
        : result.reverseEdits!
            .map((Object? e) {
              final IReverseSingleEditOperation op =
                  e as IReverseSingleEditOperation;
              return IValidEditOperationCarrier(
                  op.textChange, op.range, op.identifier);
            })
            .toList());
  }

  Object? undo() {
    return _undoRedoService.undo(uri);
  }

  bool canUndo() {
    return _undoRedoService.canUndo(uri);
  }

  Object? redo() {
    return _undoRedoService.redo(uri);
  }

  bool canRedo() {
    return _undoRedoService.canRedo(uri);
  }

  //#endregion

  //#region Decorations

  void _handleBeforeFireDecorationsChangedEvent(
      Set<int>? affectedInjectedTextLines,
      SetWithKey<LineHeightChangingDecoration>? affectedLineHeights,
      SetWithKey<LineFontChangingDecoration>? affectedFontLines) {
    // This is called before the decoration changed event is fired.
    if (affectedInjectedTextLines != null &&
        affectedInjectedTextLines.isNotEmpty) {
      final List<int> affectedLines = affectedInjectedTextLines.toList();
      final List<ModelRawLineChanged> lineChangeEvents = affectedLines
          .map((int lineNumber) => ModelRawLineChanged(lineNumber, lineNumber))
          .toList();
      _onDidChangeContentOrInjectedText(
          ModelInjectedTextChangedEvent(lineChangeEvents));
    }
    _fireOnDidChangeLineHeight(affectedLineHeights);
    _fireOnDidChangeFont(affectedFontLines);
  }

  void _fireOnDidChangeLineHeight(
      Set<LineHeightChangingDecoration>? affectedLineHeights) {
    if (affectedLineHeights != null && affectedLineHeights.isNotEmpty) {
      final List<LineHeightChangingDecoration> affectedLines =
          affectedLineHeights.toList();
      final List<ModelLineHeightChanged> lineHeightChangeEvent = affectedLines
          .map((LineHeightChangingDecoration specialLineHeightChange) =>
              ModelLineHeightChanged(
                  specialLineHeightChange.ownerId,
                  specialLineHeightChange.decorationId,
                  specialLineHeightChange.lineNumber,
                  specialLineHeightChange.lineHeight))
          .toList();
      _onDidChangeLineHeight
          .fire(ModelLineHeightChangedEvent(lineHeightChangeEvent));
    }
  }

  void _fireOnDidChangeFont(
      Set<LineFontChangingDecoration>? affectedFontLines) {
    if (affectedFontLines != null && affectedFontLines.isNotEmpty) {
      final List<LineFontChangingDecoration> affectedLines =
          affectedFontLines.toList();
      final List<ModelFontChanged> fontChangeEvent = affectedLines
          .map((LineFontChangingDecoration fontChange) => ModelFontChanged(
              fontChange.ownerId, fontChange.lineNumber))
          .toList();
      _onDidChangeFont.fire(ModelFontChangedEvent(fontChangeEvent));
    }
  }

  void _onDidChangeContentOrInjectedText(Object e) {
    for (final IViewModelForTextModel viewModel in _viewModels) {
      try {
        viewModel.onDidChangeContentOrInjectedText(e);
      } catch (error) {
        onUnexpectedError(error);
      }
    }
    for (final IViewModelForTextModel viewModel in _viewModels) {
      try {
        viewModel.emitContentChangeEvent(e);
      } catch (error) {
        onUnexpectedError(error);
      }
    }
  }

  Object? changeDecorations(Object? Function(IModelDecorationsChangeAccessor changeAccessor) callback,
      [int ownerId = 0]) {
    _assertNotDisposed();

    try {
      _onDidChangeDecorations.beginDeferredEmit();
      return _changeDecorations(ownerId, callback);
    } finally {
      _onDidChangeDecorations.endDeferredEmit();
    }
  }

  Object? _changeDecorations(
      int ownerId,
      Object? Function(IModelDecorationsChangeAccessor changeAccessor)
          callback) {
    final IModelDecorationsChangeAccessor changeAccessor =
        IModelDecorationsChangeAccessor(
      addDecoration: (IRange range, IModelDecorationOptions options) {
        return _deltaDecorationsImpl(
            ownerId, <String>[], <IModelDeltaDecoration>[IModelDeltaDecoration(range, options)])[0];
      },
      changeDecoration: (String id, IRange newRange) {
        _changeDecorationImpl(ownerId, id, newRange);
      },
      changeDecorationOptions: (String id, IModelDecorationOptions options) {
        _changeDecorationOptionsImpl(ownerId, id, _normalizeOptions(options));
      },
      removeDecoration: (String id) {
        _deltaDecorationsImpl(ownerId, <String>[id], <IModelDeltaDecoration>[]);
      },
      deltaDecorations: (List<String> oldDecorations,
          List<IModelDeltaDecoration> newDecorations) {
        if (oldDecorations.isEmpty && newDecorations.isEmpty) {
          // nothing to do
          return <String>[];
        }
        return _deltaDecorationsImpl(ownerId, oldDecorations, newDecorations);
      },
    );
    Object? result;
    try {
      result = callback(changeAccessor);
    } catch (e) {
      onUnexpectedError(e);
    }
    // Invalidate change accessor.
    changeAccessor.invalidate();
    return result;
  }

  List<String> deltaDecorations(
      List<String> oldDecorations, List<IModelDeltaDecoration> newDecorations,
      [int ownerId = 0]) {
    _assertNotDisposed();
    if (oldDecorations.isEmpty && newDecorations.isEmpty) {
      // nothing to do
      return <String>[];
    }

    try {
      _deltaDecorationCallCnt++;
      if (_deltaDecorationCallCnt > 1) {
        onUnexpectedError(StateError(
            'Invoking deltaDecorations recursively could lead to leaking decorations.'));
      }
      _onDidChangeDecorations.beginDeferredEmit();
      return _deltaDecorationsImpl(ownerId, oldDecorations, newDecorations);
    } finally {
      _onDidChangeDecorations.endDeferredEmit();
      _deltaDecorationCallCnt--;
    }
  }

  /// 1:1: `_getTrackedRange` — public member of `ITextModel` (model.ts), so it
  /// is exposed without the Dart library-private underscore.
  Range? getTrackedRange(String id) {
    return getDecorationRange(id);
  }

  /// 1:1: `_setTrackedRange` — public member of `ITextModel` (model.ts).
  String? setTrackedRange(
      String? id, Range? newRange, int newStickiness) {
    final intervalTree.IntervalNode? node =
        (id != null ? _decorations[id] : null);

    if (node == null) {
      if (newRange == null) {
        // node doesn't exist, the request is to delete => nothing to do
        return null;
      }
      // node doesn't exist, the request is to set => add the tracked range
      return _deltaDecorationsImpl(
              0,
              <String>[],
              <IModelDeltaDecoration>[
                IModelDeltaDecoration(newRange, TRACKED_RANGE_OPTIONS[newStickiness])
              ],
              true)
          .first;
    }

    if (newRange == null) {
      // node exists, the request is to delete => delete node
      _decorationsTree.delete(node);
      _decorations.remove(node.id);
      return null;
    }

    // node exists, the request is to set => change the tracked range and its
    // options.
    final Range range = _validateRangeRelaxedNoAllocations(newRange);
    final int startOffset =
        _buffer.getOffsetAt(range.startLineNumber, range.startColumn);
    final int endOffset =
        _buffer.getOffsetAt(range.endLineNumber, range.endColumn);
    _decorationsTree.delete(node);
    node.reset(getVersionId(), startOffset, endOffset, range);
    node.setOptions(TRACKED_RANGE_OPTIONS[newStickiness]);
    _decorationsTree.insert(node);
    return node.id;
  }

  void removeAllDecorationsWithOwnerId(int ownerId) {
    if (_isDisposed) {
      return;
    }
    final List<intervalTree.IntervalNode> nodes =
        _decorationsTree.collectNodesFromOwner(ownerId);
    for (int i = 0, len = nodes.length; i < len; i++) {
      final intervalTree.IntervalNode node = nodes[i];

      _decorationsTree.delete(node);
      _decorations.remove(node.id);
    }
  }

  ModelDecorationOptions? getDecorationOptions(String decorationId) {
    final intervalTree.IntervalNode? node = _decorations[decorationId];
    if (node == null) {
      return null;
    }
    return node.options as ModelDecorationOptions?;
  }

  Range? getDecorationRange(String decorationId) {
    final intervalTree.IntervalNode? node = _decorations[decorationId];
    if (node == null) {
      return null;
    }
    return _decorationsTree.getNodeRange(this, node);
  }

  List<Object?> getLineDecorations(int lineNumber,
      [int ownerId = 0,
      bool filterOutValidation = false,
      bool filterFontDecorations = false]) {
    if (lineNumber < 1 || lineNumber > getLineCount()) {
      return <Object?>[];
    }
    return getLinesDecorations(
        lineNumber, lineNumber, ownerId, filterOutValidation, filterFontDecorations);
  }

  List<Object?> getLinesDecorations(
      int _startLineNumber,
      int _endLineNumber, [
      int ownerId = 0,
      bool filterOutValidation = false,
      bool filterFontDecorations = false,
      bool onlyMarginDecorations = false,
    ]) {
    final int lineCount = getLineCount();
    final int startLineNumber = math.min(lineCount, math.max(1, _startLineNumber));
    final int endLineNumber = math.min(lineCount, math.max(1, _endLineNumber));
    final int endColumn = getLineMaxColumn(endLineNumber);
    final Range range = Range(startLineNumber, 1, endLineNumber, endColumn);

    final List<Object?> decorations = <Object?>[
      ..._getDecorationsInRange(range, ownerId, filterOutValidation,
          filterFontDecorations, onlyMarginDecorations)
    ];
    pushMany(decorations,
        _decorationProvider.getDecorationsInRange(
            range, ownerId, filterOutValidation, filterFontDecorations));
    pushMany(
        decorations,
        _fontTokenDecorationsProvider.getDecorationsInRange(
            range, ownerId, filterOutValidation, filterFontDecorations));
    return decorations;
  }

  List<Object?> getDecorationsInRange(IRange range,
      [int ownerId = 0,
      bool filterOutValidation = false,
      bool filterFontDecorations = false,
      bool onlyMinimapDecorations = false,
      bool onlyMarginDecorations = false]) {
    final Range validatedRange = validateRange(range);

    final List<Object?> decorations = <Object?>[
      ..._getDecorationsInRange(validatedRange, ownerId, filterOutValidation,
          filterFontDecorations, onlyMarginDecorations)
    ];
    pushMany(
        decorations,
        _decorationProvider.getDecorationsInRange(validatedRange, ownerId,
            filterOutValidation, filterFontDecorations, onlyMinimapDecorations));
    pushMany(
        decorations,
        _fontTokenDecorationsProvider.getDecorationsInRange(validatedRange,
            ownerId, filterOutValidation, filterFontDecorations,
            onlyMinimapDecorations));
    return decorations;
  }

  List<intervalTree.IntervalNode> getOverviewRulerDecorations(
      [int ownerId = 0,
      bool filterOutValidation = false,
      bool filterFontDecorations = false]) {
    return _decorationsTree.getAll(this, ownerId, filterOutValidation,
        filterFontDecorations, true, false);
  }

  List<intervalTree.IntervalNode> getInjectedTextDecorations(
      [int ownerId = 0]) {
    return _decorationsTree.getAllInjectedText(this, ownerId);
  }

  List<Object?> getCustomLineHeightsDecorations([int ownerId = 0]) {
    final List<Object?> decs = <Object?>[
      ..._decorationsTree.getAllCustomLineHeights(this, ownerId)
    ];
    pushMany(decs,
        _fontTokenDecorationsProvider.getAllDecorations(ownerId));
    return decs;
  }

  List<Object?> getCustomLineHeightsDecorationsInRange(Range range,
      [int ownerId = 0]) {
    final List<Object?> decs = <Object?>[
      ..._decorationsTree.getCustomLineHeightsInInterval(this,
          getOffsetAt(range.getStartPosition()),
          getOffsetAt(range.getEndPosition()), ownerId)
    ];
    pushMany(decs,
        _fontTokenDecorationsProvider.getDecorationsInRange(range, ownerId));
    return decs;
  }

  List<LineInjectedText> getLineInjectedText(int lineNumber,
      [int ownerId = 0]) {
    final int startOffset = _buffer.getOffsetAt(lineNumber, 1);
    final int endOffset = startOffset + _buffer.getLineLength(lineNumber);

    final List<intervalTree.IntervalNode> result =
        _decorationsTree.getInjectedTextInInterval(
            this, startOffset, endOffset, ownerId);
    return LineInjectedText.fromDecorations(
            result.map((intervalTree.IntervalNode n) =>
                <String, dynamic>{
                  'id': n.id,
                  'ownerId': n.ownerId,
                  'range': n.range,
                  'options': _injectedOptionsToMap(
                      n.options as ModelDecorationOptions?),
                }).toList())
        .where((LineInjectedText t) => t.lineNumber == lineNumber)
        .toList();
  }

  List<intervalTree.IntervalNode> getFontDecorationsInRange(IRange range,
      [int ownerId = 0]) {
    final int startOffset =
        _buffer.getOffsetAt(range.startLineNumber, range.startColumn);
    final int endOffset =
        _buffer.getOffsetAt(range.endLineNumber, range.endColumn);
    return _decorationsTree.getFontDecorationsInInterval(
        this, startOffset, endOffset, ownerId);
  }

  List<Object?> getAllDecorations(
      [int ownerId = 0,
      bool filterOutValidation = false,
      bool filterFontDecorations = false]) {
    List<Object?> result = <Object?>[
      ..._decorationsTree.getAll(this, ownerId, filterOutValidation,
          filterFontDecorations, false, false)
    ];
    result = <Object?>[
      ...result,
      ..._decorationProvider.getAllDecorations(ownerId, filterOutValidation)
    ];
    result = <Object?>[
      ...result,
      ..._fontTokenDecorationsProvider.getAllDecorations(
          ownerId, filterOutValidation)
    ];
    return result;
  }

  List<intervalTree.IntervalNode> getAllMarginDecorations(
      [int ownerId = 0]) {
    return _decorationsTree.getAll(this, ownerId, false, false, false, true);
  }

  List<intervalTree.IntervalNode> _getDecorationsInRange(
      Range filterRange,
      int filterOwnerId,
      bool filterOutValidation,
      bool filterFontDecorations,
      bool onlyMarginDecorations) {
    final int startOffset = _buffer.getOffsetAt(
        filterRange.startLineNumber, filterRange.startColumn);
    final int endOffset =
        _buffer.getOffsetAt(filterRange.endLineNumber, filterRange.endColumn);
    return _decorationsTree.getAllInInterval(this, startOffset, endOffset,
        filterOwnerId, filterOutValidation, filterFontDecorations,
        onlyMarginDecorations);
  }

  @override
  Range getRangeAt(int start, int end) {
    return _buffer.getRangeAt(start, end - start);
  }

  void _changeDecorationImpl(
      int ownerId, String decorationId, IRange _range) {
    final intervalTree.IntervalNode? node = _decorations[decorationId];
    if (node == null) {
      return;
    }

    final ModelDecorationOptions nodeOptions = node.options as ModelDecorationOptions;
    if (nodeOptions.after != null) {
      final Range? oldRange = getDecorationRange(decorationId);
      _onDidChangeDecorations
          .recordLineAffectedByInjectedText(oldRange!.endLineNumber);
    }
    if (nodeOptions.before != null) {
      final Range? oldRange = getDecorationRange(decorationId);
      _onDidChangeDecorations
          .recordLineAffectedByInjectedText(oldRange!.startLineNumber);
    }
    if (nodeOptions.lineHeight != null) {
      final Range? oldRange = getDecorationRange(decorationId);
      _onDidChangeDecorations.recordLineAffectedByLineHeightChange(
          ownerId, decorationId, oldRange!.startLineNumber, null);
    }
    if ((nodeOptions.affectsFont ?? false)) {
      final Range? oldRange = getDecorationRange(decorationId);
      _onDidChangeDecorations.recordLineAffectedByFontChange(
          ownerId, node.id, oldRange!.startLineNumber);
    }

    final Range range = _validateRangeRelaxedNoAllocations(_range);
    final int startOffset =
        _buffer.getOffsetAt(range.startLineNumber, range.startColumn);
    final int endOffset =
        _buffer.getOffsetAt(range.endLineNumber, range.endColumn);

    _decorationsTree.delete(node);
    node.reset(getVersionId(), startOffset, endOffset, range);
    _decorationsTree.insert(node);
    _onDidChangeDecorations.checkAffectedAndFire(nodeOptions);

    if (nodeOptions.after != null) {
      _onDidChangeDecorations
          .recordLineAffectedByInjectedText(range.endLineNumber);
    }
    if (nodeOptions.before != null) {
      _onDidChangeDecorations
          .recordLineAffectedByInjectedText(range.startLineNumber);
    }
    if (nodeOptions.lineHeight != null) {
      _onDidChangeDecorations.recordLineAffectedByLineHeightChange(
          ownerId, decorationId, range.startLineNumber, nodeOptions.lineHeight);
    }
    if ((nodeOptions.affectsFont ?? false)) {
      _onDidChangeDecorations.recordLineAffectedByFontChange(
          ownerId, node.id, range.startLineNumber);
    }
  }

  void _changeDecorationOptionsImpl(
      int ownerId, String decorationId, ModelDecorationOptions options) {
    final intervalTree.IntervalNode? node = _decorations[decorationId];
    if (node == null) {
      return;
    }

    final ModelDecorationOptions nodeOptions = node.options as ModelDecorationOptions;
    final bool nodeWasInOverviewRuler =
        (nodeOptions.overviewRuler != null &&
            nodeOptions.overviewRuler!.color != null);
    final bool nodeIsInOverviewRuler =
        (options.overviewRuler != null && options.overviewRuler!.color != null);

    _onDidChangeDecorations.checkAffectedAndFire(nodeOptions);
    _onDidChangeDecorations.checkAffectedAndFire(options);

    if (nodeOptions.after != null || options.after != null) {
      final Range nodeRange = _decorationsTree.getNodeRange(this, node);
      _onDidChangeDecorations
          .recordLineAffectedByInjectedText(nodeRange.endLineNumber);
    }
    if (nodeOptions.before != null || options.before != null) {
      final Range nodeRange = _decorationsTree.getNodeRange(this, node);
      _onDidChangeDecorations
          .recordLineAffectedByInjectedText(nodeRange.startLineNumber);
    }
    if (nodeOptions.lineHeight != null || options.lineHeight != null) {
      final Range nodeRange = _decorationsTree.getNodeRange(this, node);
      _onDidChangeDecorations.recordLineAffectedByLineHeightChange(
          ownerId, decorationId, nodeRange.startLineNumber, options.lineHeight);
    }
    if ((nodeOptions.affectsFont ?? false) || (options.affectsFont ?? false)) {
      final Range nodeRange = _decorationsTree.getNodeRange(this, node);
      _onDidChangeDecorations.recordLineAffectedByFontChange(
          ownerId, decorationId, nodeRange.startLineNumber);
    }

    final bool movedInOverviewRuler =
        nodeWasInOverviewRuler != nodeIsInOverviewRuler;
    final bool changedWhetherInjectedText =
        _isOptionsInjectedText(options) != _isNodeInjectedText(node);
    if (movedInOverviewRuler || changedWhetherInjectedText) {
      _decorationsTree.delete(node);
      node.setOptions(options);
      _decorationsTree.insert(node);
    } else {
      node.setOptions(options);
    }
  }

  List<String> _deltaDecorationsImpl(int ownerId,
      List<String> oldDecorationsIds, List<IModelDeltaDecoration> newDecorations,
      [bool suppressEvents = false]) {
    final int versionId = getVersionId();

    final int oldDecorationsLen = oldDecorationsIds.length;
    int oldDecorationIndex = 0;

    final int newDecorationsLen = newDecorations.length;
    int newDecorationIndex = 0;

    _onDidChangeDecorations.beginDeferredEmit();
    try {
      final List<String> result = List<String>.filled(newDecorationsLen, '');
      while (oldDecorationIndex < oldDecorationsLen ||
          newDecorationIndex < newDecorationsLen) {
        intervalTree.IntervalNode? node;

        if (oldDecorationIndex < oldDecorationsLen) {
          // (1) get ourselves an old node
          String decorationId;
          do {
            decorationId = oldDecorationsIds[oldDecorationIndex++];
            node = _decorations[decorationId];
          } while (node == null && oldDecorationIndex < oldDecorationsLen);

          // (2) remove the node from the tree (if it exists)
          if (node != null) {
            final ModelDecorationOptions nodeOptions =
                node.options as ModelDecorationOptions;
            if (nodeOptions.after != null) {
              final Range nodeRange =
                  _decorationsTree.getNodeRange(this, node);
              _onDidChangeDecorations.recordLineAffectedByInjectedText(
                  nodeRange.endLineNumber);
            }
            if (nodeOptions.before != null) {
              final Range nodeRange =
                  _decorationsTree.getNodeRange(this, node);
              _onDidChangeDecorations.recordLineAffectedByInjectedText(
                  nodeRange.startLineNumber);
            }
            if (nodeOptions.lineHeight != null) {
              final Range nodeRange =
                  _decorationsTree.getNodeRange(this, node);
              _onDidChangeDecorations.recordLineAffectedByLineHeightChange(
                  ownerId, decorationId, nodeRange.startLineNumber, null);
            }
            if ((nodeOptions.affectsFont ?? false)) {
              final Range nodeRange =
                  _decorationsTree.getNodeRange(this, node);
              _onDidChangeDecorations.recordLineAffectedByFontChange(
                  ownerId, decorationId, nodeRange.startLineNumber);
            }
            _decorationsTree.delete(node);

            if (!suppressEvents) {
              _onDidChangeDecorations.checkAffectedAndFire(nodeOptions);
            }
          }
        }

        if (newDecorationIndex < newDecorationsLen) {
          // (3) create a new node if necessary
          if (node == null) {
            final int internalDecorationId = (++_lastDecorationId);
            final String decorationId =
                '$_instanceId;$internalDecorationId';
            node = intervalTree.IntervalNode(decorationId, 0, 0);
            _decorations[decorationId] = node;
          }

          // (4) initialize node
          final IModelDeltaDecoration newDecoration =
              newDecorations[newDecorationIndex];
          final Range range =
              _validateRangeRelaxedNoAllocations(newDecoration.range);
          final ModelDecorationOptions options =
              _normalizeOptions(newDecoration.options);
          final int startOffset =
              _buffer.getOffsetAt(range.startLineNumber, range.startColumn);
          final int endOffset =
              _buffer.getOffsetAt(range.endLineNumber, range.endColumn);

          node.ownerId = ownerId;
          node.reset(versionId, startOffset, endOffset, range);
          node.setOptions(options);

          if (options.after != null) {
            _onDidChangeDecorations
                .recordLineAffectedByInjectedText(range.endLineNumber);
          }
          if (options.before != null) {
            _onDidChangeDecorations
                .recordLineAffectedByInjectedText(range.startLineNumber);
          }
          if (options.lineHeight != null) {
            _onDidChangeDecorations.recordLineAffectedByLineHeightChange(
                ownerId, node.id, range.startLineNumber, options.lineHeight);
          }
          if ((options.affectsFont ?? false)) {
            _onDidChangeDecorations.recordLineAffectedByFontChange(
                ownerId, node.id, range.startLineNumber);
          }
          if (!suppressEvents) {
            _onDidChangeDecorations.checkAffectedAndFire(options);
          }

          _decorationsTree.insert(node);

          result[newDecorationIndex] = node.id;

          newDecorationIndex++;
        } else {
          if (node != null) {
            _decorations.remove(node.id);
          }
        }
      }

      return result;
    } finally {
      _onDidChangeDecorations.endDeferredEmit();
    }
  }

  //#endregion

  //#region Tokenization

  // TODO move them to the tokenization part.
  String getLanguageId() {
    return tokenization.getLanguageId();
  }

  void setLanguage(Object languageIdOrSelection, [String? source]) {
    if (languageIdOrSelection is String) {
      _languageSelectionListener.clear();
      _setLanguage(languageIdOrSelection, source);
    } else {
      final ILanguageSelection selection =
          languageIdOrSelection as ILanguageSelection;
      _languageSelectionListener.value = selection.onDidChange(
          (dynamic _) => _setLanguage(selection.languageId, source));
      _setLanguage(selection.languageId, source);
    }
  }

  void _setLanguage(String languageId, [String? source]) {
    tokenization.setLanguageId(languageId, source ?? 'api');
    _languageService.requestRichLanguageFeatures(languageId);
  }

  String getLanguageIdAtPosition(int lineNumber, int column) {
    return tokenization.getLanguageIdAtPosition(lineNumber, column);
  }

  IWordAtPosition? getWordAtPosition(IPosition position) {
    return _tokenizationTextModelPart.getWordAtPosition(position);
  }

  IWordAtPosition getWordUntilPosition(IPosition position) {
    return _tokenizationTextModelPart.getWordUntilPosition(position);
  }

  //#endregion

  Position normalizePosition(Position position, int affinity) {
    return position;
  }

  /// Gets the column at which indentation stops at a given line.
  /// @internal
  int getLineIndentColumn(int lineNumber) {
    // Columns start with 1.
    return indentOfLine(getLineContent(lineNumber)) + 1;
  }

  @override
  String toString() {
    return 'TextModel(${uri.toString()})';
  }

  // ---- carriers used by sub-parts (see file header) ----------------------

  @override
  int getValueLengthForBracketPairs() => getValueLength();

  @override
  bool get hasTokens => _tokenizationTextModelPart.hasTokens;

  @override
  int get backgroundTokenizationState =>
      _tokenizationTextModelPart.backgroundTokenizationState;

  @override
  bool hasAccurateTokensForLine(int lineNumber) =>
      _tokenizationTextModelPart.hasAccurateTokensForLine(lineNumber);

  /// 1:1: `ITextModel.getLineTokens(lineNumber)` exposed for bracket pairs.
  LineTokens getLineTokens(int lineNumber) =>
      _tokenizationTextModelPart.getLineTokens(lineNumber);

  @override
  void handleDidChangeContent(Object e) {
    _tokenizationTextModelPart.handleDidChangeContent(_asMap(e));
  }

  @override
  void handleDidChangeAttached() {
    _tokenizationTextModelPart.handleDidChangeAttached();
  }

  @override
  void todoResetTokenization() => _tokenizationTextModelPart.resetTokenization();

  @override
  void forceTokenization(int lineNumber) =>
      _tokenizationTextModelPart.forceTokenization(lineNumber);

  @override
  bool isCheapToTokenize(int lineNumber) =>
      _tokenizationTextModelPart.isCheapToTokenize(lineNumber);

  @override
  void tokenizeIfCheap(int lineNumber) =>
      _tokenizationTextModelPart.tokenizeIfCheap(lineNumber);

  @override
  int getTokenTypeIfInsertingCharacter(
          int lineNumber, int column, String character) =>
      _tokenizationTextModelPart.getTokenTypeIfInsertingCharacter(
          lineNumber, column, character);

  @override
  List<LineTokens>? tokenizeLinesAt(int lineNumber, List<String> lines) =>
      _tokenizationTextModelPart.tokenizeLinesAt(lineNumber, lines);

  @override
  void handleDidChangeBackgroundTokenizationState() {
    _bracketPairs.handleDidChangeBackgroundTokenizationState();
  }

  @override
  void handleDidChangeTokens(Object e) {
    _bracketPairs.handleDidChangeTokens(
        _ModelTokensChangedEventForBracketPairs(_asMap(e)));
  }

  @override
  void handleDidChangeLanguage(Object e) {
    _bracketPairs
        .handleDidChangeLanguage(_ModelLanguageChangedEventImpl());
  }

  /// 1:1: `BracketPairColorizationOptions get colorizationOptions`.
  @override
  BracketPairColorizationOptionsForColorization get colorizationOptions {
    final Object? raw = _options.bracketPairColorizationOptions;
    if (raw is BracketPairColorizationOptionsForColorization) {
      return raw;
    }
    if (raw is Map) {
      return BracketPairColorizationOptionsForColorization(
        enabled: raw['enabled'] as bool? ?? true,
        independentColorPoolPerBracketType:
            raw['independentColorPoolPerBracketType'] as bool? ?? false,
      );
    }
    return BracketPairColorizationOptionsForColorization(
        enabled: true, independentColorPoolPerBracketType: false);
  }

  @override
  Event<Object?> get onBracketPairsChanged => _bracketPairs.onDidChange;

  @override
  List<BracketInfoForColorization> getBracketsInRange(Range range) {
    return _bracketPairs
        .getBracketsInRange(range, true)
        .map<BracketInfoForColorization>((dynamic bracket) => BracketInfoForColorization(
              bracket.range as Range,
              bracket.nestingLevel as int,
              bracket.nestingLevelOfEqualBracketType as int,
              bracket.isInvalid as bool,
            ))
        .toArray();
  }

  // ---- narrow carrier members (adapters delegate here) -------------------

  int get tabSize => _options.tabSize.toInt();
  int get indentSize => _options.indentSize.toInt();
  bool get bracketPairIndependentColorPoolPerBracketType {
    final Object? raw = _options.bracketPairColorizationOptions;
    if (raw is Map) {
      return raw['independentColorPoolPerBracketType'] as bool? ?? false;
    }
    if (raw is BracketPairColorizationOptionsForColorization) {
      return raw.independentColorPoolPerBracketType;
    }
    return false;
  }

  Map<String, dynamic> _asMap(Object? e) {
    if (e is Map) return e.cast<String, dynamic>();
    return <String, dynamic>{};
  }
}

// ---------------------------------------------------------------------------
// 1:1: `#region Decorations` helper functions.
// ---------------------------------------------------------------------------

bool _isNodeInOverviewRuler(intervalTree.IntervalNode node) {
  final ModelDecorationOptions? options =
      node.options as ModelDecorationOptions?;
  return options?.overviewRuler?.color != null;
}

bool _isOptionsInjectedText(ModelDecorationOptions options) {
  return options.after != null || options.before != null;
}

bool _isNodeInjectedText(intervalTree.IntervalNode node) {
  final ModelDecorationOptions? options =
      node.options as ModelDecorationOptions?;
  return options?.after != null || options?.before != null;
}

/// 1:1: `export interface IDecorationsTreesHost` implementation carrier.
class DecorationsTrees {
  /// This tree holds decorations that do not show up in the overview ruler.
  final intervalTree.IntervalTree _decorationsTree0 =
      intervalTree.IntervalTree();

  /// This tree holds decorations that show up in the overview ruler.
  final intervalTree.IntervalTree _decorationsTree1 =
      intervalTree.IntervalTree();

  /// This tree holds decorations that contain injected text.
  final intervalTree.IntervalTree _injectedTextDecorationsTree =
      intervalTree.IntervalTree();

  void ensureAllNodesHaveRanges(IDecorationsTreesHost host) {
    getAll(host, 0, false, false, false, false);
  }

  List<intervalTree.IntervalNode> _ensureNodesHaveRanges(
      IDecorationsTreesHost host, List<intervalTree.IntervalNode> nodes) {
    for (final intervalTree.IntervalNode node in nodes) {
      if (node.range == null) {
        node.range =
            host.getRangeAt(node.cachedAbsoluteStart, node.cachedAbsoluteEnd);
      }
    }
    return nodes;
  }

  List<intervalTree.IntervalNode> getAllInInterval(
      IDecorationsTreesHost host,
      int start,
      int end,
      int filterOwnerId,
      bool filterOutValidation,
      bool filterFontDecorations,
      bool onlyMarginDecorations) {
    final int versionId = host.getVersionId();
    final List<intervalTree.IntervalNode> result = _intervalSearch(start, end,
        filterOwnerId, filterOutValidation, filterFontDecorations, versionId,
        onlyMarginDecorations);
    return _ensureNodesHaveRanges(host, result);
  }

  List<intervalTree.IntervalNode> _intervalSearch(
      int start,
      int end,
      int filterOwnerId,
      bool filterOutValidation,
      bool filterFontDecorations,
      int cachedVersionId,
      bool onlyMarginDecorations) {
    final List<intervalTree.IntervalNode> r0 =
        _decorationsTree0.intervalSearch(start, end, filterOwnerId,
            filterOutValidation, filterFontDecorations, cachedVersionId,
            onlyMarginDecorations);
    final List<intervalTree.IntervalNode> r1 =
        _decorationsTree1.intervalSearch(start, end, filterOwnerId,
            filterOutValidation, filterFontDecorations, cachedVersionId,
            onlyMarginDecorations);
    final List<intervalTree.IntervalNode> r2 =
        _injectedTextDecorationsTree.intervalSearch(start, end, filterOwnerId,
            filterOutValidation, filterFontDecorations, cachedVersionId,
            onlyMarginDecorations);
    return <intervalTree.IntervalNode>[...r0, ...r1, ...r2];
  }

  List<intervalTree.IntervalNode> getInjectedTextInInterval(
      IDecorationsTreesHost host, int start, int end, int filterOwnerId) {
    final int versionId = host.getVersionId();
    final List<intervalTree.IntervalNode> result =
        _injectedTextDecorationsTree.intervalSearch(
            start, end, filterOwnerId, false, false, versionId, false);
    return _ensureNodesHaveRanges(host, result)
        .where((intervalTree.IntervalNode node) {
      final ModelDecorationOptions options =
          node.options as ModelDecorationOptions;
      return options.showIfCollapsed || !node.range!.isEmpty();
    }).toList();
  }

  List<intervalTree.IntervalNode> getFontDecorationsInInterval(
      IDecorationsTreesHost host, int start, int end, int filterOwnerId) {
    final int versionId = host.getVersionId();
    final List<intervalTree.IntervalNode> decorations =
        _decorationsTree0.intervalSearch(
            start, end, filterOwnerId, false, false, versionId, false);
    return _ensureNodesHaveRanges(host, decorations)
        .where((intervalTree.IntervalNode node) =>
            (node.options as ModelDecorationOptions).affectsFont ?? false)
        .toList();
  }

  List<intervalTree.IntervalNode> getAllInjectedText(
      IDecorationsTreesHost host, int filterOwnerId) {
    final int versionId = host.getVersionId();
    final List<intervalTree.IntervalNode> result =
        _injectedTextDecorationsTree.search(
            filterOwnerId, false, false, versionId, false);
    return _ensureNodesHaveRanges(host, result)
        .where((intervalTree.IntervalNode node) {
      final ModelDecorationOptions options =
          node.options as ModelDecorationOptions;
      return options.showIfCollapsed || !node.range!.isEmpty();
    }).toList();
  }

  List<intervalTree.IntervalNode> getAllCustomLineHeights(
      IDecorationsTreesHost host, int filterOwnerId) {
    final int versionId = host.getVersionId();
    final List<intervalTree.IntervalNode> result = _search(
        filterOwnerId, false, false, false, versionId, false);
    return _ensureNodesHaveRanges(host, result)
        .where((intervalTree.IntervalNode node) =>
            (node.options as ModelDecorationOptions).lineHeight != null)
        .toList();
  }

  List<intervalTree.IntervalNode> getCustomLineHeightsInInterval(
      IDecorationsTreesHost host,
      int start,
      int end,
      int filterOwnerId) {
    final int versionId = host.getVersionId();
    final List<intervalTree.IntervalNode> result = _intervalSearch(
        start, end, filterOwnerId, false, false, versionId, false);
    return _ensureNodesHaveRanges(host, result)
        .where((intervalTree.IntervalNode node) =>
            (node.options as ModelDecorationOptions).lineHeight != null)
        .toList();
  }

  List<intervalTree.IntervalNode> getAll(
      IDecorationsTreesHost host,
      int filterOwnerId,
      bool filterOutValidation,
      bool filterFontDecorations,
      bool overviewRulerOnly,
      bool onlyMarginDecorations) {
    final int versionId = host.getVersionId();
    final List<intervalTree.IntervalNode> result = _search(filterOwnerId,
        filterOutValidation, filterFontDecorations, overviewRulerOnly, versionId,
        onlyMarginDecorations);
    return _ensureNodesHaveRanges(host, result);
  }

  List<intervalTree.IntervalNode> _search(
      int filterOwnerId,
      bool filterOutValidation,
      bool filterFontDecorations,
      bool overviewRulerOnly,
      int cachedVersionId,
      bool onlyMarginDecorations) {
    if (overviewRulerOnly) {
      return _decorationsTree1.search(filterOwnerId, filterOutValidation,
          filterFontDecorations, cachedVersionId, onlyMarginDecorations);
    } else {
      final List<intervalTree.IntervalNode> r0 = _decorationsTree0.search(
          filterOwnerId, filterOutValidation, filterFontDecorations,
          cachedVersionId, onlyMarginDecorations);
      final List<intervalTree.IntervalNode> r1 = _decorationsTree1.search(
          filterOwnerId, filterOutValidation, filterFontDecorations,
          cachedVersionId, onlyMarginDecorations);
      final List<intervalTree.IntervalNode> r2 =
          _injectedTextDecorationsTree.search(filterOwnerId,
              filterOutValidation, filterFontDecorations, cachedVersionId,
              onlyMarginDecorations);
      return <intervalTree.IntervalNode>[...r0, ...r1, ...r2];
    }
  }

  List<intervalTree.IntervalNode> collectNodesFromOwner(int ownerId) {
    return <intervalTree.IntervalNode>[
      ..._decorationsTree0.collectNodesFromOwner(ownerId),
      ..._decorationsTree1.collectNodesFromOwner(ownerId),
      ..._injectedTextDecorationsTree.collectNodesFromOwner(ownerId),
    ];
  }

  List<intervalTree.IntervalNode> collectNodesPostOrder() {
    return <intervalTree.IntervalNode>[
      ..._decorationsTree0.collectNodesPostOrder(),
      ..._decorationsTree1.collectNodesPostOrder(),
      ..._injectedTextDecorationsTree.collectNodesPostOrder(),
    ];
  }

  void insert(intervalTree.IntervalNode node) {
    if (_isNodeInjectedText(node)) {
      _injectedTextDecorationsTree.insert(node);
    } else if (_isNodeInOverviewRuler(node)) {
      _decorationsTree1.insert(node);
    } else {
      _decorationsTree0.insert(node);
    }
  }

  void delete(intervalTree.IntervalNode node) {
    if (_isNodeInjectedText(node)) {
      _injectedTextDecorationsTree.delete(node);
    } else if (_isNodeInOverviewRuler(node)) {
      _decorationsTree1.delete(node);
    } else {
      _decorationsTree0.delete(node);
    }
  }

  Range getNodeRange(IDecorationsTreesHost host, intervalTree.IntervalNode node) {
    final int versionId = host.getVersionId();
    if (node.cachedVersionId != versionId) {
      _resolveNode(node, versionId);
    }
    if (node.range == null) {
      node.range =
          host.getRangeAt(node.cachedAbsoluteStart, node.cachedAbsoluteEnd);
    }
    return node.range!;
  }

  void _resolveNode(intervalTree.IntervalNode node, int cachedVersionId) {
    if (_isNodeInjectedText(node)) {
      _injectedTextDecorationsTree.resolveNode(node, cachedVersionId);
    } else if (_isNodeInOverviewRuler(node)) {
      _decorationsTree1.resolveNode(node, cachedVersionId);
    } else {
      _decorationsTree0.resolveNode(node, cachedVersionId);
    }
  }

  void acceptReplace(
      int offset, int length, int textLength, bool forceMoveMarkers) {
    _decorationsTree0.acceptReplace(
        offset, length, textLength, forceMoveMarkers);
    _decorationsTree1.acceptReplace(
        offset, length, textLength, forceMoveMarkers);
    _injectedTextDecorationsTree.acceptReplace(
        offset, length, textLength, forceMoveMarkers);
  }
}

String cleanClassName(String className) {
  return className.replaceAll(RegExp(r'[^a-z0-9\-_]', caseSensitive: false), ' ');
}

/// 1:1: `class DecorationOptions implements model.IDecorationOptions`.
class DecorationOptions {
  DecorationOptions(Object? options) {
    if (options is Map) {
      color = options['color'] ?? '';
      darkColor = options['darkColor'] ?? '';
    } else {
      color = '';
      darkColor = '';
    }
  }

  /// `string | ThemeColor`
  Object color = '';

  /// `string | ThemeColor`
  Object darkColor = '';
}

/// 1:1: `export class ModelDecorationOverviewRulerOptions`.
class ModelDecorationOverviewRulerOptions extends DecorationOptions {
  ModelDecorationOverviewRulerOptions(Object? options)
      : position =
            (options is Map && options['position'] is num) ? (options['position'] as num).toInt() : model.OverviewRulerLane.Center,
        super(options);

  final int position;
  String? _resolvedColor;

  String getColor(IColorTheme theme) {
    if (_resolvedColor == null) {
      if (isDark(theme.type) && _truthy(darkColor)) {
        _resolvedColor = _resolveColor(darkColor, theme);
      } else {
        _resolvedColor = _resolveColor(color, theme);
      }
    }
    return _resolvedColor!;
  }

  void invalidateCachedColor() {
    _resolvedColor = null;
  }

  String _resolveColor(Object color, IColorTheme theme) {
    if (color is String) {
      return color;
    }
    final Color? c = (color is ThemeColor) ? theme.getColor(color.id) : null;
    if (c == null) {
      return '';
    }
    return c.toString();
  }
}

/// 1:1: `export class ModelDecorationGlyphMarginOptions`.
class ModelDecorationGlyphMarginOptions {
  ModelDecorationGlyphMarginOptions(Object? options)
      : position = (options is Map && options['position'] is num)
            ? (options['position'] as num).toInt()
            : model.GlyphMarginLane.Center,
        persistLane =
            (options is Map) ? options['persistLane'] as bool? : null;

  final int position;
  final bool? persistLane;
}

/// 1:1: `export class ModelDecorationMinimapOptions`.
class ModelDecorationMinimapOptions extends DecorationOptions {
  ModelDecorationMinimapOptions(Object? options)
      : position = (options is Map)
            ? (options['position'] as num).toInt()
            : (options is IModelDecorationMinimapOptions
                ? options.position
                : 0),
        sectionHeaderStyle = (options is Map)
            ? options['sectionHeaderStyle'] as int?
            : (options is IModelDecorationMinimapOptions
                ? options.sectionHeaderStyle
                : null),
        sectionHeaderText = (options is Map)
            ? options['sectionHeaderText'] as String?
            : (options is IModelDecorationMinimapOptions
                ? options.sectionHeaderText
                : null),
        super(options);

  final int position;
  final int? sectionHeaderStyle;
  final String? sectionHeaderText;
  Color? _resolvedColor;

  Color? getColor(IColorTheme theme) {
    if (_resolvedColor == null) {
      if (isDark(theme.type) && _truthy(darkColor)) {
        _resolvedColor = _resolveColor(darkColor, theme);
      } else {
        _resolvedColor = _resolveColor(color, theme);
      }
    }
    return _resolvedColor;
  }

  void invalidateCachedColor() {
    _resolvedColor = null;
  }

  Color? _resolveColor(Object color, IColorTheme theme) {
    if (color is String) {
      return Color.fromHex(color);
    }
    return (color is ThemeColor) ? theme.getColor(color.id) : null;
  }
}

/// 1:1: `export class ModelDecorationInjectedTextOptions implements
/// model.InjectedTextOptions`.
class ModelDecorationInjectedTextOptions implements InjectedTextOptions {
  static ModelDecorationInjectedTextOptions from(InjectedTextOptions options) {
    if (options is ModelDecorationInjectedTextOptions) {
      return options;
    }
    return ModelDecorationInjectedTextOptions._(options);
  }

  ModelDecorationInjectedTextOptions._(InjectedTextOptions options)
      : content = options.content,
        tokens = options.tokens,
        inlineClassName = options.inlineClassName,
        inlineClassNameAffectsLetterSpacing =
            options.inlineClassNameAffectsLetterSpacing ?? false,
        widthInEm = (options.widthInEm != null &&
                options.widthInEm!.isFinite &&
                options.widthInEm! >= 0)
            ? options.widthInEm
            : null,
        attachedData = options.attachedData,
        cursorStops = options.cursorStops;

  @override
  final String content;
  @override
  final TokenArray? tokens;
  @override
  final String? inlineClassName;
  @override
  final bool inlineClassNameAffectsLetterSpacing;
  @override
  final num? widthInEm;
  @override
  final Object? attachedData;
  @override
  final int? cursorStops;
}

/// 1:1: `export class ModelDecorationOptions implements
/// model.IModelDecorationOptions`.
class ModelDecorationOptions
    implements
        intervalTree.ModelDecorationOptions,
        model.IModelDecorationVisibilityOptions {
  static final ModelDecorationOptions EMPTY = ModelDecorationOptions.register(
      IModelDecorationOptions(description: 'empty'));

  static ModelDecorationOptions register(IModelDecorationOptions options) {
    return ModelDecorationOptions.from(options);
  }

  static ModelDecorationOptions createDynamic(IModelDecorationOptions options) {
    return ModelDecorationOptions.from(options);
  }

  ModelDecorationOptions.from(IModelDecorationOptions options)
      : description = options.description,
        blockClassName = options.blockClassName != null
            ? cleanClassName(options.blockClassName!)
            : null,
        blockDoesNotCollapse = options.blockDoesNotCollapse,
        blockIsAfterEnd = options.blockIsAfterEnd,
        blockPadding = options.blockPadding,
        stickiness = options.stickiness ??
            model.TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges,
        zIndex = options.zIndex ?? 0,
        className = options.className != null
            ? cleanClassName(options.className!)
            : null,
        shouldFillLineOnLineBreak = options.shouldFillLineOnLineBreak,
        hoverMessage = options.hoverMessage,
        hoverMessageCopyContent = options.hoverMessageCopyContent,
        glyphMarginHoverMessage = options.glyphMarginHoverMessage,
        lineNumberHoverMessage = options.lineNumberHoverMessage,
        isWholeLine = options.isWholeLine ?? false,
        lineHeight = options.lineHeight != null
            ? math.min(options.lineHeight!, LINE_HEIGHT_CEILING)
            : null,
        fontSize = options.fontSize,
        affectsFont = (options.fontSize != null ||
                options.fontFamily != null ||
                options.fontWeight != null ||
                options.fontStyle != null)
            ? true
            : null,
        showIfCollapsed = options.showIfCollapsed ?? false,
        collapseOnReplaceEdit = options.collapseOnReplaceEdit ?? false,
        overviewRuler = options.overviewRuler != null
            ? ModelDecorationOverviewRulerOptions(options.overviewRuler)
            : null,
        minimap = options.minimap != null
            ? ModelDecorationMinimapOptions(options.minimap)
            : null,
        glyphMargin = (options.glyphMargin != null &&
                options.glyphMarginClassName != null)
            ? ModelDecorationGlyphMarginOptions(options.glyphMargin)
            : null,
        glyphMarginClassName = options.glyphMarginClassName != null
            ? cleanClassName(options.glyphMarginClassName!)
            : null,
        linesDecorationsClassName = options.linesDecorationsClassName != null
            ? cleanClassName(options.linesDecorationsClassName!)
            : null,
        lineNumberClassName = options.lineNumberClassName != null
            ? cleanClassName(options.lineNumberClassName!)
            : null,
        linesDecorationsTooltip = options.linesDecorationsTooltip != null
            ? strings.htmlAttributeEncodeValue(options.linesDecorationsTooltip!)
            : null,
        firstLineDecorationClassName =
            options.firstLineDecorationClassName != null
                ? cleanClassName(options.firstLineDecorationClassName!)
                : null,
        marginClassName = options.marginClassName != null
            ? cleanClassName(options.marginClassName!)
            : null,
        inlineClassName = options.inlineClassName != null
            ? cleanClassName(options.inlineClassName!)
            : null,
        inlineClassNameAffectsLetterSpacing =
            options.inlineClassNameAffectsLetterSpacing ?? false,
        beforeContentClassName = options.beforeContentClassName != null
            ? cleanClassName(options.beforeContentClassName!)
            : null,
        afterContentClassName = options.afterContentClassName != null
            ? cleanClassName(options.afterContentClassName!)
            : null,
        after = options.after != null
            ? ModelDecorationInjectedTextOptions.from(options.after!)
            : null,
        before = options.before != null
            ? ModelDecorationInjectedTextOptions.from(options.before!)
            : null,
        hideInCommentTokens = options.hideInCommentTokens ?? false,
        hideInStringTokens = options.hideInStringTokens ?? false,
        textDirection = options.textDirection;

  final String description;
  final String? blockClassName;
  final bool? blockIsAfterEnd;
  final bool? blockDoesNotCollapse;
  final List<num>? blockPadding;
  @override
  final int stickiness;
  final int zIndex;
  @override
  final String? className;
  final bool? shouldFillLineOnLineBreak;
  final Object? hoverMessage;
  final String? hoverMessageCopyContent;
  final Object? glyphMarginHoverMessage;
  final Object? lineNumberHoverMessage;
  final bool isWholeLine;
  final num? lineHeight;
  final String? fontSize;
  @override
  final bool? affectsFont;
  final bool showIfCollapsed;
  @override
  final bool collapseOnReplaceEdit;
  final ModelDecorationOverviewRulerOptions? overviewRuler;
  final ModelDecorationMinimapOptions? minimap;
  final ModelDecorationGlyphMarginOptions? glyphMargin;
  @override
  final String? glyphMarginClassName;
  final String? linesDecorationsClassName;
  final String? lineNumberClassName;
  final String? linesDecorationsTooltip;
  final String? firstLineDecorationClassName;
  final String? marginClassName;
  final String? inlineClassName;
  final bool inlineClassNameAffectsLetterSpacing;
  final String? beforeContentClassName;
  final String? afterContentClassName;
  final ModelDecorationInjectedTextOptions? after;
  final ModelDecorationInjectedTextOptions? before;
  final bool hideInCommentTokens;
  final bool hideInStringTokens;
  final int? textDirection;
}

/// The order carefully matches the values of the enum.
final List<ModelDecorationOptions> TRACKED_RANGE_OPTIONS =
    <ModelDecorationOptions>[
  ModelDecorationOptions.register(IModelDecorationOptions(
      description: 'tracked-range-always-grows-when-typing-at-edges',
      stickiness:
          model.TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges)),
  ModelDecorationOptions.register(IModelDecorationOptions(
      description: 'tracked-range-never-grows-when-typing-at-edges',
      stickiness: model.TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges)),
  ModelDecorationOptions.register(IModelDecorationOptions(
      description: 'tracked-range-grows-only-when-typing-before',
      stickiness: model.TrackedRangeStickiness.GrowsOnlyWhenTypingBefore)),
  ModelDecorationOptions.register(IModelDecorationOptions(
      description: 'tracked-range-grows-only-when-typing-after',
      stickiness: model.TrackedRangeStickiness.GrowsOnlyWhenTypingAfter)),
];

ModelDecorationOptions _normalizeOptions(Object options) {
  if (options is ModelDecorationOptions) {
    return options;
  }
  return ModelDecorationOptions.createDynamic(options as IModelDecorationOptions);
}

/// 1:1: `class DidChangeDecorationsEmitter extends Disposable`.
class DidChangeDecorationsEmitter extends Disposable {
  DidChangeDecorationsEmitter(this._handleBeforeFire);

  final void Function(
      Set<int>? affectedInjectedTextLines,
      SetWithKey<LineHeightChangingDecoration>? affectedLineHeights,
      SetWithKey<LineFontChangingDecoration>? affectedFontLines)
      _handleBeforeFire;

  final Emitter<Map<String, bool>> _actual =
      Emitter<Map<String, bool>>();
  late final Event<Map<String, bool>> event = _actual.event;

  int _deferredCnt = 0;
  bool _shouldFireDeferred = false;
  bool _affectsMinimap = false;
  bool _affectsOverviewRuler = false;
  Set<int>? _affectedInjectedTextLines;
  SetWithKey<LineHeightChangingDecoration>? _affectedLineHeights;
  SetWithKey<LineFontChangingDecoration>? _affectedFontLines;
  bool _affectsGlyphMargin = false;
  bool _affectsLineNumber = false;

  bool hasListeners() {
    return _actual.hasListeners();
  }

  void beginDeferredEmit() {
    _deferredCnt++;
  }

  void endDeferredEmit() {
    _deferredCnt--;
    if (_deferredCnt == 0) {
      if (_shouldFireDeferred) {
        _doFire();
      }

      _affectedInjectedTextLines?.clear();
      _affectedInjectedTextLines = null;
      _affectedLineHeights?.clear();
      _affectedLineHeights = null;
      _affectedFontLines?.clear();
      _affectedFontLines = null;
    }
  }

  void recordLineAffectedByInjectedText(int lineNumber) {
    _affectedInjectedTextLines ??= <int>{};
    _affectedInjectedTextLines!.add(lineNumber);
  }

  void recordLineAffectedByLineHeightChange(
      int ownerId, String decorationId, int lineNumber, num? lineHeight) {
    _affectedLineHeights ??= SetWithKey<LineHeightChangingDecoration>(
        <LineHeightChangingDecoration>[], LineHeightChangingDecoration.toKey);
    _affectedLineHeights!.add(
        LineHeightChangingDecoration(ownerId, decorationId, lineNumber, lineHeight));
  }

  void recordLineAffectedByFontChange(
      int ownerId, String decorationId, int lineNumber) {
    _affectedFontLines ??= SetWithKey<LineFontChangingDecoration>(
        <LineFontChangingDecoration>[], LineFontChangingDecoration.toKey);
    _affectedFontLines!
        .add(LineFontChangingDecoration(ownerId, decorationId, lineNumber));
  }

  void checkAffectedAndFire(ModelDecorationOptions options) {
    _affectsMinimap = _affectsMinimap || (options.minimap?.position != null);
    _affectsOverviewRuler =
        _affectsOverviewRuler || (options.overviewRuler?.color != null);
    _affectsGlyphMargin =
        _affectsGlyphMargin || (options.glyphMarginClassName != null);
    _affectsLineNumber =
        _affectsLineNumber || (options.lineNumberClassName != null);
    _tryFire();
  }

  void fire() {
    _affectsMinimap = true;
    _affectsOverviewRuler = true;
    _affectsGlyphMargin = true;
    _tryFire();
  }

  void _tryFire() {
    if (_deferredCnt == 0) {
      _doFire();
    } else {
      _shouldFireDeferred = true;
    }
  }

  void _doFire() {
    _handleBeforeFire(
        _affectedInjectedTextLines, _affectedLineHeights, _affectedFontLines);

    final Map<String, bool> event = <String, bool>{
      'affectsMinimap': _affectsMinimap,
      'affectsOverviewRuler': _affectsOverviewRuler,
      'affectsGlyphMargin': _affectsGlyphMargin,
      'affectsLineNumber': _affectsLineNumber,
    };
    _shouldFireDeferred = false;
    _affectsMinimap = false;
    _affectsOverviewRuler = false;
    _affectsGlyphMargin = false;
    _actual.fire(event);
  }
}

/// 1:1: `class DidChangeContentEmitter extends Disposable`.
class DidChangeContentEmitter extends Disposable {
  final Emitter<InternalModelContentChangeEvent> _emitter =
      Emitter<InternalModelContentChangeEvent>();
  late final Event<InternalModelContentChangeEvent> event = _emitter.event;

  int _deferredCnt = 0;
  InternalModelContentChangeEvent? _deferredEvent;

  bool hasListeners() {
    return _emitter.hasListeners();
  }

  void beginDeferredEmit() {
    _deferredCnt++;
  }

  void endDeferredEmit([List<Selection>? resultingSelection]) {
    _deferredCnt--;
    if (_deferredCnt == 0) {
      final InternalModelContentChangeEvent? deferred = _deferredEvent;
      if (deferred != null) {
        deferred.rawContentChangedEvent.resultingSelection =
            resultingSelection;
        _deferredEvent = null;
        _emitter.fire(deferred);
      }
    }
  }

  void fire(InternalModelContentChangeEvent e) {
    if (_deferredCnt > 0) {
      final InternalModelContentChangeEvent? deferred = _deferredEvent;
      _deferredEvent = deferred != null ? deferred.merge(e) : e;
      return;
    }
    _emitter.fire(e);
  }
}

/// 1:1: `export function getLineTokensWithInjections(tokens,
/// injectionOptions, injectionOffsets)`.
///
/// Adaptation: `InjectedTextOptions` is carried structurally as a Map by
/// `modelLineProjectionData.dart`.
LineTokens getLineTokensWithInjections(LineTokens tokens,
    List<Map<String, dynamic>>? injectionOptions,
    List<int>? injectionOffsets) {
  late LineTokens lineTokens;
  if (injectionOffsets != null) {
    final List<({int offset, String text, int tokenMetadata})> tokensToInsert =
        <({int offset, String text, int tokenMetadata})>[];

    for (int idx = 0; idx < injectionOffsets.length; idx++) {
      final int offset = injectionOffsets[idx];
      final Object? rawTokens = injectionOptions![idx]['tokens'];
      final String content = injectionOptions[idx]['content'] as String? ?? '';
      if (rawTokens is TokenArray) {
        rawTokens.forEach((OffsetRange range, TokenInfo info) {
          tokensToInsert.add((
            offset: offset,
            text: range.substring(content),
            tokenMetadata: info.metadata,
          ));
        });
      } else {
        tokensToInsert.add((
          offset: offset,
          text: content,
          tokenMetadata: LineTokens.defaultTokenMetadata,
        ));
      }
    }
    lineTokens = tokens.withInserted(tokensToInsert);
  } else {
    lineTokens = tokens;
  }
  return lineTokens;
}

/// 1:1: `function indentOfLine(line)`.
int indentOfLine(String line) {
  int indent = 0;
  for (int i = 0, len = line.length; i < len; i++) {
    final int code = line.codeUnitAt(i);
    if (code == CharCode.Space || code == CharCode.Tab) {
      indent++;
    } else {
      break;
    }
  }
  return indent;
}

// ---------------------------------------------------------------------------
// Adaptations: adapters bridging [TextModel] to the narrow carriers declared by
// the already-ported sub-parts (no changes to those files).
// ---------------------------------------------------------------------------

bool _truthy(Object? value) {
  if (value == null) return false;
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) return value.isNotEmpty;
  return true;
}

class _LanguageConfigAdapter
    implements
        LanguageConfigServiceForGuides,
        LanguageConfigServiceForTokenization,
        BracketPairsLanguageConfigurationService {
  _LanguageConfigAdapter(this._service);
  final ILanguageConfigurationServiceForRegistry _service;

  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) {
    return _service.getLanguageConfiguration(languageId);
  }
}

class _LanguageServiceAdapter implements LanguageServiceForTokenization {
  _LanguageServiceAdapter(this._service);
  final ILanguageServiceType _service;

  @override
  ILanguageIdCodec get languageIdCodec => _service.languageIdCodec;

  @override
  void requestRichLanguageFeatures(String languageId) {
    _service.requestRichLanguageFeatures(languageId);
  }
}

class _BracketPairsHostAdapter implements BracketPairsTextModel {
  _BracketPairsHostAdapter(this._model);
  final TextModel _model;

  @override
  String getValue() => _model.getValue();

  @override
  int getValueLength() => _model.getValueLength();

  @override
  int getLineCount() => _model.getLineCount();

  @override
  int getLineLength(int lineNumber) => _model.getLineLength(lineNumber);

  @override
  BracketPairsTreeTokenization get tokenization =>
      _TokenizationView(_model._tokenizationTextModelPart);

  @override
  String getLanguageId() => _model.getLanguageId();

  @override
  String getLanguageIdAtPosition(int lineNumber, int column) =>
      _model.getLanguageIdAtPosition(lineNumber, column);

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) =>
      _model.getLineFirstNonWhitespaceColumn(lineNumber);

  @override
  String getLineContent(int lineNumber) => _model.getLineContent(lineNumber);

  @override
  IEditorOptionsForAst getOptions() => _OptionsView(_model._options);

  @override
  Position validatePosition(IPosition position) =>
      _model.validatePosition(position);

  @override
  String getValueInRange(Range range) => _model.getValueInRange(range);
}

class _OptionsView implements IEditorOptionsForAst {
  _OptionsView(this._options);
  final model.TextModelResolvedOptions _options;

  @override
  int get tabSize => _options.tabSize.toInt();
}

class _TokenizationView implements BracketPairsTreeTokenization {
  _TokenizationView(this._part);
  final TokenizationTextModelPart _part;

  @override
  bool get hasTokens => _part.hasTokens;

  @override
  int get backgroundTokenizationState => _part.backgroundTokenizationState;

  @override
  bool hasAccurateTokensForLine(int lineNumber) =>
      _part.hasAccurateTokensForLine(lineNumber);

  @override
  IViewLineTokens getLineTokens(int lineNumber) =>
      _part.getLineTokens(lineNumber);
}

class _BracketPairsHostForTokenizationAdapter
    implements BracketPairsHostForTokenization {
  _BracketPairsHostForTokenizationAdapter(this._part);
  final BracketPairsTextModelPart _part;

  @override
  void handleDidChangeBackgroundTokenizationState() {
    _part.handleDidChangeBackgroundTokenizationState();
  }

  @override
  void handleDidChangeTokens(Object e) {
    _part.handleDidChangeTokens(_ModelTokensChangedEventForBracketPairs(e));
  }

  @override
  void handleDidChangeLanguage(Object e) {
    _part.handleDidChangeLanguage(_ModelLanguageChangedEventImpl());
  }
}

class _ModelLanguageChangedEventImpl implements IModelLanguageChangedEvent {}

class _ModelOptionsChangedEvent implements IModelOptionsChangedEvent {}

class _ModelTokensChangedEventForBracketPairs
    implements IModelTokensChangedEventForBracketPairs {
  _ModelTokensChangedEventForBracketPairs(Object e)
      : ranges = _readRanges(e);
  @override
  final List<({int fromLineNumber, int toLineNumber})> ranges;

  static List<({int fromLineNumber, int toLineNumber})> _readRanges(Object e) {
    if (e is Map && e['ranges'] is List) {
      return (e['ranges'] as List).whereType<Map>().map((Map r) => (
            fromLineNumber: (r['fromLineNumber'] as num).toInt(),
            toLineNumber: (r['toLineNumber'] as num).toInt(),
          )).toList();
    }
    return <({int fromLineNumber, int toLineNumber})>[];
  }
}

class _ModelContentChange implements IModelContentChange {
  _ModelContentChange(Object? raw) {
    if (raw is IInternalModelContentChange) {
      range = raw.range;
      rangeOffset = raw.rangeOffset;
      rangeLength = raw.rangeLength;
      text = raw.text;
    } else if (raw is Map) {
      range = raw['range'] as IRange;
      rangeOffset = (raw['rangeOffset'] as num).toInt();
      rangeLength = (raw['rangeLength'] as num).toInt();
      text = raw['text'] as String;
    } else {
      range = Range(1, 1, 1, 1);
      rangeOffset = 0;
      rangeLength = 0;
      text = '';
    }
  }

  @override
  late final IRange range;
  @override
  late final int rangeOffset;
  @override
  late final int rangeLength;
  @override
  late final String text;
}

class _ModelContentChangedEventForBracketPairs
    implements IModelContentChangedEventForBracketPairs {
  _ModelContentChangedEventForBracketPairs(Map<String, dynamic> e)
      : changes = ((e['changes'] as List?) ?? <Object?>[])
            .map<IModelContentChange>(
                (Object? raw) => _ModelContentChange(raw))
            .toList();
  @override
  final List<IModelContentChange> changes;
}

class _TokenizationForFontProviderAdapter
    implements TokenizationTextModelPartForProvider {
  _TokenizationForFontProviderAdapter(this._part);
  final TokenizationTextModelPart _part;

  @override
  Event<FontTokensChangedEventForProvider> get onDidChangeFontTokens =>
      (dynamic listener, [dynamic thisArgs, dynamic disposables]) =>
          _part.onDidChangeFontTokens((Map<String, dynamic> e) {
            final Object? changes = e['changes'];
            final List<IAnnotationUpdate<FontTokenOption>> annotations =
                changes is FontTokensUpdate
                    ? changes.changes
                        .cast<IAnnotationUpdate<FontTokenOption>>()
                    : <IAnnotationUpdate<FontTokenOption>>[];
            return (listener as dynamic)(
                FontTokensChangedEventForProvider(
                    FontTokensChangeForProvider(annotations)),
                thisArgs);
          });
}

Map<String, dynamic> _injectedTextToMap(
    ModelDecorationInjectedTextOptions options) {
  return <String, dynamic>{
    'content': options.content,
    'tokens': options.tokens,
    'inlineClassName': options.inlineClassName,
    'inlineClassNameAffectsLetterSpacing':
        options.inlineClassNameAffectsLetterSpacing,
    'widthInEm': options.widthInEm,
    'attachedData': options.attachedData,
    'cursorStops': options.cursorStops,
  };
}

Map<String, dynamic> _injectedOptionsToMap(ModelDecorationOptions? options) {
  if (options == null) {
    return <String, dynamic>{};
  }
  return <String, dynamic>{
    'showIfCollapsed': options.showIfCollapsed,
    'before':
        options.before != null ? _injectedTextToMap(options.before!) : null,
    'after': options.after != null ? _injectedTextToMap(options.after!) : null,
  };
}
