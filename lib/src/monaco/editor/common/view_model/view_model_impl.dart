// Port of vscode/src/vs/editor/common/viewModel/viewModelImpl.ts (1479 lines)
// @bfbf12b. Translated 1:1. Do not refactor.
//
// Adaptations:
//  * Erased interfaces (`ITextModel`, `IViewModel`, `IAttachedView`,
//    `ICursorState`, `IIdentifiedSingleEditOperation`, `ICursorStateComputer`,
//    `ICommand`, `IViewState`, `ILanguageConfigurationService`,
//    `IThemeService`) are carried as `dynamic` / `Object` per the repo
//    convention; accesses mirror the TS member names.
//  * `IViewState` is a small local carrier (the TS interface is erased in
//    `editorCommon.ts`); `getPlainTextToCopy` / `reduceRestoreState` return
//    Dart records instead of object literals.
//  * `IBatchableTarget` is ported as a local abstract class. The constructor's
//    tenth positional argument is `Object?` so the already-ported
//    `codeEditorWidget` replay factory (which passes `Map<String, Object?>`)
//    can be wired without touching it; a Map with a `batchChanges` entry is
//    adapted through `_MapBatchableTarget`.
//  * The erased model decorations-changed event is a `Map<String, bool>` in the
//    port; `_ModelDecorationsChangedEventForView` adapts it to
//    `IModelDecorationsChangedEventForView` for `ViewDecorationsChangedEvent`.
//  * `CustomLineHeightData.fromDecorations` takes
//    `List<IModelDecorationForLineHeight>`, while
//    `TextModel.getCustomLineHeightsDecorations*` returns `List<Object?>`
//    (interval nodes / `FontTokenDecoration`); `_toLineHeightDecorations`
//    bridges the structural difference.
//  * `_setTrackedRange` / `_getTrackedRange` are public members of the TS
//    `ITextModel` (model.ts); the port exposes them on `TextModel` as
//    `setTrackedRange` / `getTrackedRange` (Dart has no public underscore).
//  * JS number formatting (`${fontSize}px`) uses a local `_jsNum` helper
//    (same idiom as `fontInfo.dart`).
//  * Local helper `_truthy` mirrors JS truthiness for `getFontSizeAtPosition`.
//  * `viewModelDecorations.dart` declares its own `IViewModelLines` (distinct
//    from `viewModelLines.dart`'s), so `_lines` is passed there as `dynamic`;
//    `ViewEventHandler` is taken from `viewModelEventDispatcher.dart` (the
//    dispatcher declares its own contract) for `add/removeViewEventHandler`.

import 'dart:math' show max, min;

import '../../../base/common/arrays.dart' show ArrayQueue;
import '../../../base/common/async.dart' show RunOnceScheduler;
import '../../../base/common/color.dart' show Color, ColorFormatCSS;
import '../../../base/common/event.dart' show Event;
import '../../../base/common/lifecycle.dart' show Disposable, IDisposable;
import '../../../base/common/platform.dart' show isWindows;
import '../../../base/common/scrollable.dart' show NewScrollPosition, ScrollEvent;
import '../../../base/common/strings.dart' as strings;
import '../../../platform/theme/common/theme_service.dart' show IThemeServiceType;
import '../config/editor_configuration.dart' show IEditorConfiguration;
import '../config/editor_options.dart'
    show
        ConfigurationChangedEvent,
        EditorLayoutInfo,
        EditorOption,
        EditorStickyScrollOptions,
        EditorWrappingInfo,
        filterFontDecorations,
        filterValidationDecorations;
import '../config/font_info.dart' show EDITOR_FONT_DEFAULTS, FontInfo;
import '../coordinates_converter.dart' show ICoordinatesConverter;
import '../core/position.dart' show IPosition, Position;
import '../core/range.dart' show Range;
import '../core/selection.dart' show ISelection, Selection;
import '../cursor/cursor.dart' show CursorsController;
import '../cursor_common.dart'
    show
        CursorConfiguration,
        CursorState,
        ICursorSimpleModel,
        IColumnSelectData,
        PartialCursorState;
import '../cursor_events.dart' show CursorChangeReason;
import '../editor_common.dart' show ScrollType;
import '../editor_theme.dart' show EditorTheme;
import '../encoded_token_attributes.dart' show ColorId;
import '../languages.dart' show TokenizationRegistry;
import '../languages/language_configuration_registry.dart'
    show ILanguageConfigurationServiceForRegistry;
import '../languages/modes_registry.dart' show PLAINTEXT_LANGUAGE_ID;
import '../languages/text_to_html_tokenizer.dart' show tokenizeLineToHTML;
import '../model.dart'
    show EndOfLinePreference, TextDirection, TrackedRangeStickiness;
import '../model/text_model.dart' show IViewModelForTextModel;
import '../model_line_projection_data.dart'
    show
        ILineBreaksComputer,
        ILineBreaksComputerContext,
        ILineBreaksComputerFactory,
        InjectedText,
        ModelLineProjectionData;
import '../text_model_edit_source.dart' show TextModelEditSource;
import '../text_model_events.dart' as textModelEvents;
import '../text_model_guides.dart'
    show BracketGuideOptions, IActiveIndentGuideInfo, IndentGuide;
import '../view_events.dart' as viewEvents;
import '../view_events.dart' show IModelDecorationsChangedEventForView;
import '../view_layout/line_heights.dart'
    show
        CustomLineHeightData,
        IModelDecorationForLineHeight,
        IModelDecorationOptionsForLineHeight;
import '../view_layout/lines_layout.dart'
    show ILineHeightChangeAccessor, IWhitespaceChangeAccessor;
import '../view_layout/view_layout.dart' show ViewLayout;
import '../view_model.dart'
    show
        MinimapLinesRenderingData,
        OverviewRulerDecorationsGroup,
        ViewLineData,
        ViewLineRenderingData,
        ViewModelDecoration;
import '../view_model_event_dispatcher.dart'
    show
        ContentSizeChangedEvent,
        FocusChangedEvent,
        HiddenAreasChangedEvent,
        ModelContentChangedEvent,
        ModelDecorationsChangedEvent,
        ModelFontChangedEvent,
        ModelLanguageChangedEvent,
        ModelLanguageConfigurationChangedEvent,
        ModelLineHeightChangedEvent,
        ModelOptionsChangedEvent,
        ModelTokensChangedEvent,
        OutgoingViewModelEvent,
        ReadOnlyEditAttemptEvent,
        ScrollChangedEvent,
        ViewEventHandler,
        ViewModelEventDispatcher,
        ViewModelEventsCollector,
        ViewZonesChangedEvent,
        WidgetFocusChangedEvent;
import 'glyph_lanes_model.dart' show GlyphMarginLanesModel, IGlyphMarginLanesModel;
import 'inline_decorations.dart'
    show IInlineModelDecorationTextDirection, InlineDecoration;
import 'minimap_tokens_color_tracker.dart' show MinimapTokensColorTracker;
import 'view_model_decorations.dart' show ViewModelDecorations;
import 'view_model_lines.dart'
    show
        IViewModelLines,
        ViewModelLinesFromModelAsIs,
        ViewModelLinesFromProjectedModel;

/// 1:1: `const USE_IDENTITY_LINES_COLLECTION = true;`
const bool USE_IDENTITY_LINES_COLLECTION = true;

/// 1:1: `export class ViewModel extends Disposable implements IViewModel`.
class ViewModel extends Disposable
    implements IViewModelForTextModel, ICursorSimpleModel {
  late final int _editorId;
  late final IEditorConfiguration _configuration;
  late final dynamic model;
  late final ViewModelEventDispatcher _eventDispatcher;
  late final Event<OutgoingViewModelEvent> onEvent;
  late CursorConfiguration cursorConfig;
  late final RunOnceScheduler _updateConfigurationViewLineCount;
  late bool _hasFocus;
  late final ViewportStart _viewportStart;
  late final IViewModelLines _lines;
  late final ICoordinatesConverter coordinatesConverter;
  late final ViewLayout viewLayout;
  late final CursorsController _cursor;
  late final ViewModelDecorations _decorations;
  late final IGlyphMarginLanesModel glyphLanes;

  final ILanguageConfigurationServiceForRegistry languageConfigurationService;
  final IThemeServiceType _themeService;
  final Object _attachedView;
  late final IBatchableTarget _transactionalTarget;

  ViewModel(
    int editorId,
    IEditorConfiguration configuration,
    dynamic model,
    ILineBreaksComputerFactory domLineBreaksComputerFactory,
    ILineBreaksComputerFactory monospaceLineBreaksComputerFactory,
    IDisposable Function(void Function()) scheduleAtNextAnimationFrame,
    this.languageConfigurationService,
    this._themeService,
    Object attachedView,
    Object? transactionalTarget,
  )   : _attachedView = attachedView,
        super() {
    _transactionalTarget = transactionalTarget is IBatchableTarget
        ? transactionalTarget
        : _MapBatchableTarget(transactionalTarget as Map?);
    _editorId = editorId;
    _configuration = configuration;
    this.model = model;
    _eventDispatcher = ViewModelEventDispatcher();
    onEvent = _eventDispatcher.onEvent;
    cursorConfig = CursorConfiguration(
      this.model.getLanguageId(),
      this.model.getOptions(),
      _configuration,
      languageConfigurationService,
    );
    _updateConfigurationViewLineCount = register(
        RunOnceScheduler(() => _updateConfigurationViewLineCountNow(), 0));
    _hasFocus = false;
    _viewportStart = ViewportStart.create(this.model);
    glyphLanes = GlyphMarginLanesModel(0);

    if (USE_IDENTITY_LINES_COLLECTION &&
        (this.model.isTooLargeForTokenization() as bool)) {
      _lines = ViewModelLinesFromModelAsIs(this.model);
    } else {
      final dynamic options = _configuration.options;
      final FontInfo fontInfo = options.get(EditorOption.fontInfo) as FontInfo;
      final String wrappingStrategy =
          options.get(EditorOption.wrappingStrategy) as String;
      final EditorWrappingInfo wrappingInfo =
          options.get(EditorOption.wrappingInfo) as EditorWrappingInfo;
      final int wrappingIndent =
          options.get(EditorOption.wrappingIndent) as int;
      final String wordBreak = options.get(EditorOption.wordBreak) as String;
      final bool wrapOnEscapedLineFeeds =
          options.get(EditorOption.wrapOnEscapedLineFeeds) as bool;
      final bool useTwoCellFullwidthCharacters =
          options.get(EditorOption.effectiveFullwidthCharacterWidth) ==
              'twoCells';

      _lines = ViewModelLinesFromProjectedModel(
        _editorId,
        this.model,
        domLineBreaksComputerFactory,
        monospaceLineBreaksComputerFactory,
        fontInfo,
        (this.model.getOptions().tabSize as num).toInt(),
        wrappingStrategy,
        wrappingInfo.wrappingColumn.toInt(),
        wrappingIndent,
        wordBreak,
        wrapOnEscapedLineFeeds,
        useTwoCellFullwidthCharacters,
      );
    }

    coordinatesConverter = _lines.createCoordinatesConverter();

    _cursor = register(CursorsController(
        model, this, coordinatesConverter, cursorConfig));

    viewLayout = register(ViewLayout(_configuration, getLineCount(),
        _getCustomLineHeights(), scheduleAtNextAnimationFrame));

    register(viewLayout.onDidScroll((ScrollEvent e) {
      if (e.scrollTopChanged) {
        _handleVisibleLinesChanged();
      }
      if (e.scrollTopChanged) {
        _viewportStart.invalidate();
      }
      _eventDispatcher
          .emitSingleViewEvent(viewEvents.ViewScrollChangedEvent(e));
      _eventDispatcher.emitOutgoingEvent(ScrollChangedEvent(
        e.oldScrollWidth.toInt(),
        e.oldScrollLeft.toInt(),
        e.oldScrollHeight.toInt(),
        e.oldScrollTop.toInt(),
        e.scrollWidth.toInt(),
        e.scrollLeft.toInt(),
        e.scrollHeight.toInt(),
        e.scrollTop.toInt(),
      ));
    }));

    register(viewLayout.onDidContentSizeChange((ContentSizeChangedEvent e) {
      _eventDispatcher.emitOutgoingEvent(e);
    }));

    _decorations = ViewModelDecorations(_editorId, this.model, _configuration,
        _lines as dynamic, coordinatesConverter);

    _registerModelEvents();

    register(_configuration.onDidChangeFast((ConfigurationChangedEvent e) {
      try {
        final ViewModelEventsCollector eventsCollector =
            _eventDispatcher.beginEmitViewEvents();
        _onConfigurationChanged(eventsCollector, e);
      } finally {
        _eventDispatcher.endEmitViewEvents();
      }
    }));

    register(MinimapTokensColorTracker.getInstance().onDidChange(() {
      _eventDispatcher
          .emitSingleViewEvent(viewEvents.ViewTokensColorsChangedEvent());
    }));

    register(_themeService.onDidColorThemeChange((dynamic theme) {
      _invalidateDecorationsColorCache();
      _eventDispatcher
          .emitSingleViewEvent(viewEvents.ViewThemeChangedEvent(theme));
    }));

    _updateConfigurationViewLineCountNow();
    this.model.registerViewModel(this);
  }

  @override
  void dispose() {
    // First remove listeners, as disposing the lines might end up sending
    // model decoration changed events ... and we no longer care about them ...
    super.dispose();
    _decorations.dispose();
    _lines.dispose();
    _viewportStart.dispose();
    _eventDispatcher.dispose();
    this.model.unregisterViewModel(this);
  }

  Object? getEditorOption(Object id) {
    return _configuration.options.get(id);
  }

  ILineBreaksComputer createLineBreaksComputer(
          [ILineBreaksComputerContext? context]) =>
      _lines.createLineBreaksComputer(context);

  void addViewEventHandler(ViewEventHandler eventHandler) {
    _eventDispatcher.addViewEventHandler(eventHandler);
  }

  void removeViewEventHandler(ViewEventHandler eventHandler) {
    _eventDispatcher.removeViewEventHandler(eventHandler);
  }

  List<CustomLineHeightData> _getCustomLineHeights() {
    final bool allowVariableLineHeights =
        _configuration.options.get(EditorOption.allowVariableLineHeights)
            as bool;
    if (!allowVariableLineHeights) {
      return <CustomLineHeightData>[];
    }
    final decorations =
        this.model.getCustomLineHeightsDecorations(_editorId) as List;
    return CustomLineHeightData.fromDecorations(
        _toLineHeightDecorations(decorations),
        coordinatesConverter,
        _configuration);
  }

  List<CustomLineHeightData> _getCustomLineHeightsForLines(
      int fromLineNumber, int toLineNumber) {
    final bool allowVariableLineHeights =
        _configuration.options.get(EditorOption.allowVariableLineHeights)
            as bool;
    if (!allowVariableLineHeights) {
      return <CustomLineHeightData>[];
    }
    final Range modelRange = Range(fromLineNumber, 1, toLineNumber,
        this.model.getLineMaxColumn(toLineNumber) as int);
    final decorations =
        this.model.getCustomLineHeightsDecorationsInRange(modelRange, _editorId)
            as List;
    return CustomLineHeightData.fromDecorations(
        _toLineHeightDecorations(decorations),
        coordinatesConverter,
        _configuration);
  }

  void _updateConfigurationViewLineCountNow() {
    _configuration.setViewLineCount(_lines.getViewLineCount());
  }

  List<Range> getModelVisibleRanges() {
    final linesViewportData = viewLayout.getLinesViewportData();
    final Range viewVisibleRange = Range(
      linesViewportData.startLineNumber,
      getLineMinColumn(linesViewportData.startLineNumber),
      linesViewportData.endLineNumber,
      getLineMaxColumn(linesViewportData.endLineNumber),
    );
    final List<Range> modelVisibleRanges =
        _toModelVisibleRanges(viewVisibleRange);
    return modelVisibleRanges;
  }

  void visibleLinesStabilized() {
    final List<Range> modelVisibleRanges = getModelVisibleRanges();
    (_attachedView as dynamic).setVisibleLines(modelVisibleRanges, true);
  }

  void _handleVisibleLinesChanged() {
    final List<Range> modelVisibleRanges = getModelVisibleRanges();
    (_attachedView as dynamic).setVisibleLines(modelVisibleRanges, false);
  }

  /// The cursor collection backing this view model.
  ///
  /// `_cursor` is private in the TS source too (`private readonly _cursor`),
  /// but `ICodeEditor` reachable it through `ICursor`; the Dart port keeps the
  /// same field private, so a public read is provided here for the Flutter
  /// renderer (a different library). Same precedent as
  /// `CodeEditorWidget.getViewModel`.
  CursorsController get cursorController => _cursor;

  void setHasFocus(bool hasFocus) {
    _hasFocus = hasFocus;
    _cursor.setHasFocus(hasFocus);
    _eventDispatcher
        .emitSingleViewEvent(viewEvents.ViewFocusChangedEvent(hasFocus));
    _eventDispatcher
        .emitOutgoingEvent(FocusChangedEvent(!hasFocus, hasFocus));
  }

  void setHasWidgetFocus(bool hasWidgetFocus) {
    _eventDispatcher.emitOutgoingEvent(
        WidgetFocusChangedEvent(!hasWidgetFocus, hasWidgetFocus));
  }

  void onCompositionStart() {
    _eventDispatcher
        .emitSingleViewEvent(viewEvents.ViewCompositionStartEvent());
  }

  void onCompositionEnd() {
    _eventDispatcher
        .emitSingleViewEvent(viewEvents.ViewCompositionEndEvent());
  }

  StableViewport _captureStableViewport() {
    // We might need to restore the current start view range, so save it (if
    // available) But only if the scroll position is not at the top of the file
    if (_viewportStart.isValid && viewLayout.getCurrentScrollTop() > 0) {
      final Position previousViewportStartViewPosition = Position(
          _viewportStart.viewLineNumber,
          getLineMinColumn(_viewportStart.viewLineNumber));
      final Position previousViewportStartModelPosition = coordinatesConverter
          .convertViewPositionToModelPosition(
              previousViewportStartViewPosition);
      return StableViewport(
          previousViewportStartModelPosition, _viewportStart.startLineDelta);
    }
    return StableViewport(null, 0);
  }

  void _onConfigurationChanged(
      ViewModelEventsCollector eventsCollector, ConfigurationChangedEvent e) {
    final StableViewport stableViewport = _captureStableViewport();
    final dynamic options = _configuration.options;
    final FontInfo fontInfo = options.get(EditorOption.fontInfo) as FontInfo;
    final String wrappingStrategy =
        options.get(EditorOption.wrappingStrategy) as String;
    final EditorWrappingInfo wrappingInfo =
        options.get(EditorOption.wrappingInfo) as EditorWrappingInfo;
    final int wrappingIndent = options.get(EditorOption.wrappingIndent) as int;
    final String wordBreak = options.get(EditorOption.wordBreak) as String;
    final bool useTwoCellFullwidthCharacters =
        options.get(EditorOption.effectiveFullwidthCharacterWidth) ==
            'twoCells';

    if (_lines.setWrappingSettings(
        fontInfo,
        wrappingStrategy,
        wrappingInfo.wrappingColumn.toInt(),
        wrappingIndent,
        wordBreak,
        useTwoCellFullwidthCharacters)) {
      eventsCollector.emitViewEvent(viewEvents.ViewFlushedEvent());
      eventsCollector.emitViewEvent(viewEvents.ViewLineMappingChangedEvent());
      eventsCollector.emitViewEvent(viewEvents.ViewDecorationsChangedEvent(null));
      _cursor.onLineMappingChanged(eventsCollector);
      _decorations.onLineMappingChanged();
      viewLayout.onFlushed(getLineCount(), _getCustomLineHeights());

      _updateConfigurationViewLineCount.schedule();
    }

    if (e.hasChanged(EditorOption.readOnly)) {
      // Must read again all decorations due to readOnly filtering
      _decorations.reset();
      eventsCollector.emitViewEvent(viewEvents.ViewDecorationsChangedEvent(null));
    }

    if (e.hasChanged(EditorOption.renderValidationDecorations)) {
      _decorations.reset();
      eventsCollector.emitViewEvent(viewEvents.ViewDecorationsChangedEvent(null));
    }

    eventsCollector
        .emitViewEvent(viewEvents.ViewConfigurationChangedEvent(e));
    viewLayout.onConfigurationChanged(e);

    stableViewport.recoverViewportStart(coordinatesConverter, viewLayout);

    if (CursorConfiguration.shouldRecreate(e)) {
      cursorConfig = CursorConfiguration(
        this.model.getLanguageId(),
        this.model.getOptions(),
        _configuration,
        languageConfigurationService,
      );
      _cursor.updateConfiguration(cursorConfig);
    }
  }

  /// Gets called directly by the text model.
  @override
  void onDidChangeContentOrInjectedText(Object e) {
    try {
      final ViewModelEventsCollector eventsCollector =
          _eventDispatcher.beginEmitViewEvents();

      bool hadOtherModelChange = false;
      bool hadModelLineChangeThatChangedLineMapping = false;

      final List<textModelEvents.ModelRawChange> changes =
          e is textModelEvents.InternalModelContentChangeEvent
              ? e.rawContentChangedEvent.changes
              : (e as textModelEvents.ModelInjectedTextChangedEvent)
                  .changes
                  .cast<textModelEvents.ModelRawChange>();
      final int? versionId =
          e is textModelEvents.InternalModelContentChangeEvent
              ? e.rawContentChangedEvent.versionId
              : null;

      // Do a first pass to compute line mappings, and a second pass to
      // actually interpret them
      final ILineBreaksComputer lineBreaksComputer =
          _lines.createLineBreaksComputer();
      for (final textModelEvents.ModelRawChange change in changes) {
        switch (change.changeType) {
          case textModelEvents.RawContentChangedType.LinesInserted:
            {
              final textModelEvents.ModelRawLinesInserted inserted =
                  change as textModelEvents.ModelRawLinesInserted;
              for (int i = 0; i < inserted.count; i++) {
                lineBreaksComputer.addRequest(
                    inserted.fromLineNumberPostEdit + i, null);
              }
              break;
            }
          case textModelEvents.RawContentChangedType.LineChanged:
            {
              final textModelEvents.ModelRawLineChanged changedLine =
                  change as textModelEvents.ModelRawLineChanged;
              lineBreaksComputer.addRequest(
                  changedLine.lineNumberPostEdit, null);
              break;
            }
        }
      }
      final List<ModelLineProjectionData?> lineBreaks =
          lineBreaksComputer.finalize();
      final ArrayQueue<ModelLineProjectionData?> lineBreakQueue =
          ArrayQueue<ModelLineProjectionData?>(lineBreaks);

      // Collect model line ranges that need custom line height computation.
      // We defer this until after the loop because the coordinatesConverter
      // relies on projections that may not yet reflect all changes in the
      // batch.
      final List<({int fromLineNumber, int toLineNumber})>
          customLineHeightRangesToInsert =
          <({int fromLineNumber, int toLineNumber})>[];

      for (final textModelEvents.ModelRawChange change in changes) {
        switch (change.changeType) {
          case textModelEvents.RawContentChangedType.Flush:
            {
              _lines.onModelFlushed();
              eventsCollector.emitViewEvent(viewEvents.ViewFlushedEvent());
              _decorations.reset();
              viewLayout.onFlushed(getLineCount(), _getCustomLineHeights());
              hadOtherModelChange = true;
              break;
            }
          case textModelEvents.RawContentChangedType.LinesDeleted:
            {
              final textModelEvents.ModelRawLinesDeleted deleted =
                  change as textModelEvents.ModelRawLinesDeleted;
              final viewEvents.ViewLinesDeletedEvent? linesDeletedEvent =
                  _lines.onModelLinesDeleted(
                      versionId, deleted.fromLineNumber, deleted.toLineNumber);
              if (linesDeletedEvent != null) {
                eventsCollector.emitViewEvent(linesDeletedEvent);
                viewLayout.onLinesDeleted(
                    linesDeletedEvent.fromLineNumber,
                    linesDeletedEvent.toLineNumber);
                customLineHeightRangesToInsert.add((
                  fromLineNumber: deleted.lastUntouchedLinePostEdit,
                  toLineNumber: deleted.lastUntouchedLinePostEdit,
                ));
              }
              hadOtherModelChange = true;
              break;
            }
          case textModelEvents.RawContentChangedType.LinesInserted:
            {
              final textModelEvents.ModelRawLinesInserted inserted =
                  change as textModelEvents.ModelRawLinesInserted;
              final List<ModelLineProjectionData?> insertedLineBreaks =
                  lineBreakQueue.takeCount(inserted.count);
              final viewEvents.ViewLinesInsertedEvent? linesInsertedEvent =
                  _lines.onModelLinesInserted(versionId,
                      inserted.fromLineNumber, inserted.toLineNumber,
                      insertedLineBreaks);
              if (linesInsertedEvent != null) {
                eventsCollector.emitViewEvent(linesInsertedEvent);
                viewLayout.onLinesInserted(
                    linesInsertedEvent.fromLineNumber,
                    linesInsertedEvent.toLineNumber);
                customLineHeightRangesToInsert.add((
                  fromLineNumber: inserted.fromLineNumberPostEdit,
                  toLineNumber: inserted.toLineNumberPostEdit,
                ));
              }
              hadOtherModelChange = true;
              break;
            }
          case textModelEvents.RawContentChangedType.LineChanged:
            {
              final textModelEvents.ModelRawLineChanged changedLine =
                  change as textModelEvents.ModelRawLineChanged;
              final ModelLineProjectionData? changedLineBreakData =
                  lineBreakQueue.dequeue();
              final ({
                bool lineMappingChanged,
                viewEvents.ViewLinesChangedEvent? viewLinesChangedEvent,
                viewEvents.ViewLinesInsertedEvent? viewLinesInsertedEvent,
                viewEvents.ViewLinesDeletedEvent? viewLinesDeletedEvent
              }) result = _lines.onModelLineChanged(
                  versionId, changedLine.lineNumber, changedLineBreakData);
              hadModelLineChangeThatChangedLineMapping =
                  result.lineMappingChanged;
              if (result.viewLinesChangedEvent != null) {
                eventsCollector.emitViewEvent(result.viewLinesChangedEvent!);
              }
              if (result.viewLinesInsertedEvent != null) {
                eventsCollector
                    .emitViewEvent(result.viewLinesInsertedEvent!);
                viewLayout.onLinesInserted(
                    result.viewLinesInsertedEvent!.fromLineNumber,
                    result.viewLinesInsertedEvent!.toLineNumber);
                customLineHeightRangesToInsert.add((
                  fromLineNumber: changedLine.lineNumberPostEdit,
                  toLineNumber: changedLine.lineNumberPostEdit,
                ));
              }
              if (result.viewLinesDeletedEvent != null) {
                eventsCollector.emitViewEvent(result.viewLinesDeletedEvent!);
                viewLayout.onLinesDeleted(
                    result.viewLinesDeletedEvent!.fromLineNumber,
                    result.viewLinesDeletedEvent!.toLineNumber);
                customLineHeightRangesToInsert.add((
                  fromLineNumber: changedLine.lineNumberPostEdit,
                  toLineNumber: changedLine.lineNumberPostEdit,
                ));
              }
              break;
            }
          case textModelEvents.RawContentChangedType.EOLChanged:
            {
              // Nothing to do. The new version will be accepted below
              break;
            }
        }
      }

      if (versionId != null) {
        _lines.acceptVersionId(versionId);
      }

      // Apply deferred custom line heights now that projections are stable
      if (customLineHeightRangesToInsert.isNotEmpty) {
        viewLayout
            .changeSpecialLineHeights((ILineHeightChangeAccessor accessor) {
          for (final range in customLineHeightRangesToInsert) {
            final List<CustomLineHeightData> customLineHeights =
                _getCustomLineHeightsForLines(
                    range.fromLineNumber, range.toLineNumber);
            for (final CustomLineHeightData data in customLineHeights) {
              accessor.insertOrChangeCustomLineHeight(data.decorationId,
                  data.startLineNumber, data.endLineNumber, data.lineHeight);
            }
          }
        });
      }

      viewLayout.onHeightMaybeChanged();

      if (!hadOtherModelChange && hadModelLineChangeThatChangedLineMapping) {
        eventsCollector
            .emitViewEvent(viewEvents.ViewLineMappingChangedEvent());
        eventsCollector
            .emitViewEvent(viewEvents.ViewDecorationsChangedEvent(null));
        _cursor.onLineMappingChanged(eventsCollector);
        _decorations.onLineMappingChanged();
      }
    } finally {
      _eventDispatcher.endEmitViewEvents();
    }

    // Update the configuration and reset the centered view line
    final bool viewportStartWasValid = _viewportStart.isValid;
    _viewportStart.invalidate();
    _configuration.setModelLineCount(this.model.getLineCount() as int);
    _updateConfigurationViewLineCountNow();

    // Recover viewport
    if (!_hasFocus &&
        (this.model.getAttachedEditorCount() as int) >= 2 &&
        viewportStartWasValid) {
      final Range? modelRange = this
          .model
          .getTrackedRange(_viewportStart.modelTrackedRange) as Range?;
      if (modelRange != null) {
        final Position viewPosition = coordinatesConverter
            .convertModelPositionToViewPosition(modelRange.getStartPosition());
        final num viewPositionTop =
            viewLayout.getVerticalOffsetForLineNumber(viewPosition.lineNumber);
        viewLayout.setScrollPosition(
            NewScrollPosition(
                scrollTop: viewPositionTop + _viewportStart.startLineDelta),
            ScrollType.Immediate);
      }
    }

    _handleVisibleLinesChanged();
  }

  /// Gets called directly by the text model.
  @override
  void emitContentChangeEvent(Object e) {
    _emitViewEvent((ViewModelEventsCollector eventsCollector) {
      if (e is textModelEvents.InternalModelContentChangeEvent) {
        eventsCollector.emitOutgoingEvent(
            ModelContentChangedEvent(e.contentChangedEvent));
      }
      _cursor.onModelContentChanged(eventsCollector, e);
    });
  }

  void _registerModelEvents() {
    final bool allowVariableLineHeights =
        _configuration.options.get(EditorOption.allowVariableLineHeights)
            as bool;
    if (allowVariableLineHeights) {
      register(this.model.onDidChangeLineHeight(
          (textModelEvents.ModelLineHeightChangedEvent e) {
        final List<textModelEvents.ModelLineHeightChanged> filteredChanges =
            e.changes
                .where((textModelEvents.ModelLineHeightChanged change) =>
                    change.ownerId == _editorId || change.ownerId == 0)
                .toList();

        viewLayout
            .changeSpecialLineHeights((ILineHeightChangeAccessor accessor) {
          for (final textModelEvents.ModelLineHeightChanged change
              in filteredChanges) {
            final String decorationId = change.decorationId;
            final int lineNumber = change.lineNumber;
            final num? lineHeightMultiplier = change.lineHeightMultiplier;
            final Range viewRange =
                coordinatesConverter.convertModelRangeToViewRange(
              Range(lineNumber, 1, lineNumber,
                  this.model.getLineMaxColumn(lineNumber) as int),
            );
            if (lineHeightMultiplier != null) {
              accessor.insertOrChangeCustomLineHeight(
                decorationId,
                viewRange.startLineNumber,
                viewRange.endLineNumber,
                lineHeightMultiplier *
                    (_configuration.options.get(EditorOption.lineHeight)
                        as num),
              );
            } else {
              accessor.removeCustomLineHeight(decorationId);
            }
          }
        });

        // recreate the model event using the filtered changes
        if (filteredChanges.isNotEmpty) {
          final textModelEvents.ModelLineHeightChangedEvent filteredEvent =
              textModelEvents.ModelLineHeightChangedEvent(filteredChanges);
          _eventDispatcher
              .emitOutgoingEvent(ModelLineHeightChangedEvent(filteredEvent));
        }
      }));
    }

    final bool allowVariableFonts =
        _configuration.options.get(EditorOption.effectiveAllowVariableFonts)
            as bool;
    if (allowVariableFonts) {
      register(this.model
          .onDidChangeFont((textModelEvents.ModelFontChangedEvent e) {
        final List<textModelEvents.ModelFontChanged> filteredChanges = e.changes
            .where((textModelEvents.ModelFontChanged change) =>
                change.ownerId == _editorId || change.ownerId == 0)
            .toList();
        // recreate the model event using the filtered changes
        if (filteredChanges.isNotEmpty) {
          final textModelEvents.ModelFontChangedEvent filteredEvent =
              textModelEvents.ModelFontChangedEvent(filteredChanges);
          _eventDispatcher
              .emitOutgoingEvent(ModelFontChangedEvent(filteredEvent));
        }
      }));
    }

    register(this.model.onDidChangeTokens((Map<String, dynamic> e) {
      final List<({int fromLineNumber, int toLineNumber})> viewRanges =
          <({int fromLineNumber, int toLineNumber})>[];
      final List<dynamic> ranges = e['ranges'] as List<dynamic>;
      for (int j = 0, lenJ = ranges.length; j < lenJ; j++) {
        final Map<String, dynamic> modelRange =
            (ranges[j] as Map).cast<String, dynamic>();
        final int viewStartLineNumber = coordinatesConverter
            .convertModelPositionToViewPosition(
                Position(modelRange['fromLineNumber'] as int, 1))
            .lineNumber;
        final int viewEndLineNumber = coordinatesConverter
            .convertModelPositionToViewPosition(Position(
                modelRange['toLineNumber'] as int,
                this.model.getLineMaxColumn(
                    modelRange['toLineNumber'] as int) as int))
            .lineNumber;
        viewRanges.add((
          fromLineNumber: viewStartLineNumber,
          toLineNumber: viewEndLineNumber,
        ));
      }
      _eventDispatcher
          .emitSingleViewEvent(viewEvents.ViewTokensChangedEvent(viewRanges));
      _eventDispatcher.emitOutgoingEvent(ModelTokensChangedEvent(e));
    }));

    register(this.model
        .onDidChangeLanguageConfiguration((Map<String, dynamic> e) {
      _eventDispatcher
          .emitSingleViewEvent(viewEvents.ViewLanguageConfigurationEvent());
      cursorConfig = CursorConfiguration(
        this.model.getLanguageId(),
        this.model.getOptions(),
        _configuration,
        languageConfigurationService,
      );
      _cursor.updateConfiguration(cursorConfig);
      _eventDispatcher.emitOutgoingEvent(
          ModelLanguageConfigurationChangedEvent(e));
    }));

    register(this.model.onDidChangeLanguage((Map<String, dynamic> e) {
      cursorConfig = CursorConfiguration(
        this.model.getLanguageId(),
        this.model.getOptions(),
        _configuration,
        languageConfigurationService,
      );
      _cursor.updateConfiguration(cursorConfig);
      _eventDispatcher.emitOutgoingEvent(ModelLanguageChangedEvent(e));
    }));

    register(this.model.onDidChangeOptions((Map<String, bool> e) {
      // A tab size change causes a line mapping changed event => all view
      // parts will repaint OK, no further event needed here
      if (_lines.setTabSize(
          (this.model.getOptions().tabSize as num).toInt())) {
        try {
          final ViewModelEventsCollector eventsCollector =
              _eventDispatcher.beginEmitViewEvents();
          eventsCollector.emitViewEvent(viewEvents.ViewFlushedEvent());
          eventsCollector
              .emitViewEvent(viewEvents.ViewLineMappingChangedEvent());
          eventsCollector
              .emitViewEvent(viewEvents.ViewDecorationsChangedEvent(null));
          _cursor.onLineMappingChanged(eventsCollector);
          _decorations.onLineMappingChanged();
          viewLayout.onFlushed(getLineCount(), _getCustomLineHeights());
        } finally {
          _eventDispatcher.endEmitViewEvents();
        }
        _updateConfigurationViewLineCount.schedule();
      }

      cursorConfig = CursorConfiguration(
        this.model.getLanguageId(),
        this.model.getOptions(),
        _configuration,
        languageConfigurationService,
      );
      _cursor.updateConfiguration(cursorConfig);

      _eventDispatcher.emitOutgoingEvent(ModelOptionsChangedEvent(e));
    }));

    register(this.model.onDidChangeDecorations((Map<String, bool> e) {
      _decorations.onModelDecorationsChanged();
      _eventDispatcher.emitSingleViewEvent(viewEvents.ViewDecorationsChangedEvent(
          _ModelDecorationsChangedEventForView(e)));
      _eventDispatcher.emitOutgoingEvent(ModelDecorationsChangedEvent(e));
    }));
  }

  final HiddenAreasModel hiddenAreasModel = HiddenAreasModel();
  List<Range> previousHiddenAreas = <Range>[];

  String? getFontSizeAtPosition(IPosition position) {
    final bool allowVariableFonts =
        _configuration.options.get(EditorOption.effectiveAllowVariableFonts)
            as bool;
    if (!allowVariableFonts) {
      return null;
    }
    final decorations = this.model.getFontDecorationsInRange(
        Range.fromPositions(position), _editorId) as List;
    String fontSize = '${_jsNum((_configuration.options
            .get(EditorOption.fontInfo) as FontInfo)
        .fontSize)}px';
    for (final decoration in decorations) {
      final Object? options = (decoration as dynamic).options;
      final Object? optionFontSize = options is Map
          ? options['fontSize']
          : (options as dynamic).fontSize;
      if (_truthy(optionFontSize)) {
        fontSize = optionFontSize as String;
        break;
      }
    }
    return fontSize;
  }

  /// @param forceUpdate If true, the hidden areas will be updated even if the
  /// new ranges are the same as the previous ranges.
  /// This is because the model might have changed, which resets the hidden
  /// areas, but not the last cached value.
  /// This needs a better fix in the future.
  void setHiddenAreas(List<Range> ranges, [Object? source, bool? forceUpdate]) {
    hiddenAreasModel.setHiddenAreas(source, ranges);
    final List<Range> mergedRanges = hiddenAreasModel.getMergedRanges();
    if (identical(mergedRanges, previousHiddenAreas) &&
        !(forceUpdate ?? false)) {
      return;
    }

    previousHiddenAreas = mergedRanges;

    final StableViewport stableViewport = _captureStableViewport();

    bool lineMappingChanged = false;
    try {
      final ViewModelEventsCollector eventsCollector =
          _eventDispatcher.beginEmitViewEvents();
      lineMappingChanged = _lines.setHiddenAreas(mergedRanges);
      if (lineMappingChanged) {
        eventsCollector.emitViewEvent(viewEvents.ViewFlushedEvent());
        eventsCollector.emitViewEvent(viewEvents.ViewLineMappingChangedEvent());
        eventsCollector
            .emitViewEvent(viewEvents.ViewDecorationsChangedEvent(null));
        _cursor.onLineMappingChanged(eventsCollector);
        _decorations.onLineMappingChanged();
        viewLayout.onFlushed(getLineCount(), _getCustomLineHeights());
        viewLayout.onHeightMaybeChanged();
      }

      final int? firstModelLineInViewPort =
          stableViewport.viewportStartModelPosition?.lineNumber;
      final bool firstModelLineIsHidden = firstModelLineInViewPort != null &&
          mergedRanges.any((Range range) =>
              range.startLineNumber <= firstModelLineInViewPort &&
              firstModelLineInViewPort <= range.endLineNumber);
      if (!firstModelLineIsHidden) {
        stableViewport.recoverViewportStart(coordinatesConverter, viewLayout);
      }
    } finally {
      _eventDispatcher.endEmitViewEvents();
    }
    _updateConfigurationViewLineCount.schedule();

    if (lineMappingChanged) {
      _eventDispatcher.emitOutgoingEvent(HiddenAreasChangedEvent());
    }
  }

  List<Range> getVisibleRangesPlusViewportAboveBelow() {
    final dynamic options = _configuration.options;
    final EditorLayoutInfo layoutInfo =
        options.get(EditorOption.layoutInfo) as EditorLayoutInfo;
    final num lineHeight = options.get(EditorOption.lineHeight) as num;
    final int linesAround =
        max(20, (layoutInfo.height / lineHeight).round()).toInt();
    final partialData = viewLayout.getLinesViewportData();
    final int startViewLineNumber =
        max(1, partialData.completelyVisibleStartLineNumber - linesAround)
            .toInt();
    final int endViewLineNumber =
        min(getLineCount(), partialData.completelyVisibleEndLineNumber + linesAround)
            .toInt();

    return _toModelVisibleRanges(Range(
      startViewLineNumber,
      getLineMinColumn(startViewLineNumber),
      endViewLineNumber,
      getLineMaxColumn(endViewLineNumber),
    ));
  }

  List<Range> getVisibleRanges() {
    final Range visibleViewRange = getCompletelyVisibleViewRange();
    return _toModelVisibleRanges(visibleViewRange);
  }

  List<Range> getHiddenAreas() {
    return _lines.getHiddenAreas();
  }

  List<Range> _toModelVisibleRanges(Range visibleViewRange) {
    final Range visibleRange =
        coordinatesConverter.convertViewRangeToModelRange(visibleViewRange);
    final List<Range> hiddenAreas = _lines.getHiddenAreas();

    if (hiddenAreas.isEmpty) {
      return <Range>[visibleRange];
    }

    final List<Range> result = <Range>[];
    int startLineNumber = visibleRange.startLineNumber;
    int startColumn = visibleRange.startColumn;
    final int endLineNumber = visibleRange.endLineNumber;
    final int endColumn = visibleRange.endColumn;
    for (int i = 0, len = hiddenAreas.length; i < len; i++) {
      final int hiddenStartLineNumber = hiddenAreas[i].startLineNumber;
      final int hiddenEndLineNumber = hiddenAreas[i].endLineNumber;

      if (hiddenEndLineNumber < startLineNumber) {
        continue;
      }
      if (hiddenStartLineNumber > endLineNumber) {
        continue;
      }

      if (startLineNumber < hiddenStartLineNumber) {
        result.add(Range(
          startLineNumber,
          startColumn,
          hiddenStartLineNumber - 1,
          this.model.getLineMaxColumn(hiddenStartLineNumber - 1) as int,
        ));
      }
      startLineNumber = hiddenEndLineNumber + 1;
      startColumn = 1;
    }

    if (startLineNumber < endLineNumber ||
        (startLineNumber == endLineNumber && startColumn < endColumn)) {
      result.add(Range(
        startLineNumber,
        startColumn,
        endLineNumber,
        endColumn,
      ));
    }

    return result;
  }

  Range getCompletelyVisibleViewRange() {
    final partialData = viewLayout.getLinesViewportData();
    final int startViewLineNumber =
        partialData.completelyVisibleStartLineNumber;
    final int endViewLineNumber = partialData.completelyVisibleEndLineNumber;

    return Range(
      startViewLineNumber,
      getLineMinColumn(startViewLineNumber),
      endViewLineNumber,
      getLineMaxColumn(endViewLineNumber),
    );
  }

  Range getCompletelyVisibleViewRangeAtScrollTop(num scrollTop) {
    final partialData = viewLayout.getLinesViewportDataAtScrollTop(scrollTop);
    final int startViewLineNumber =
        partialData.completelyVisibleStartLineNumber;
    final int endViewLineNumber = partialData.completelyVisibleEndLineNumber;

    return Range(
      startViewLineNumber,
      getLineMinColumn(startViewLineNumber),
      endViewLineNumber,
      getLineMaxColumn(endViewLineNumber),
    );
  }

  /// Applies `cursorSurroundingLines` and `stickyScroll` padding to the given
  /// view range.
  Range getViewRangeWithCursorPadding(Range viewRange) {
    final dynamic options = _configuration.options;
    final num cursorSurroundingLines =
        options.get(EditorOption.cursorSurroundingLines) as num;
    final EditorStickyScrollOptions stickyScroll =
        options.get(EditorOption.stickyScroll) as EditorStickyScrollOptions;

    int startLineNumber = viewRange.startLineNumber;
    int endLineNumber = viewRange.endLineNumber;
    final int padding = min(
      max(cursorSurroundingLines,
          stickyScroll.enabled ? stickyScroll.maxLineCount : 0),
      ((endLineNumber - startLineNumber + 1) / 2).floor(),
    ).toInt();

    startLineNumber += padding;
    endLineNumber -= max(0, padding - 1).toInt();

    if (padding == 0 || startLineNumber > endLineNumber) {
      return viewRange;
    }

    return Range(
      startLineNumber,
      getLineMinColumn(startLineNumber),
      endLineNumber,
      getLineMaxColumn(endLineNumber),
    );
  }

  IViewState saveState() {
    final Map<String, num> compatViewState = viewLayout.saveState();

    final num scrollTop = compatViewState['scrollTop']!;
    final int firstViewLineNumber =
        viewLayout.getLineNumberAtVerticalOffset(scrollTop);
    final Position firstPosition =
        coordinatesConverter.convertViewPositionToModelPosition(Position(
            firstViewLineNumber, getLineMinColumn(firstViewLineNumber)));
    final num firstPositionDeltaTop =
        viewLayout.getVerticalOffsetForLineNumber(firstViewLineNumber) -
            scrollTop;

    return IViewState(
      scrollLeft: compatViewState['scrollLeft']!,
      firstPosition: firstPosition,
      firstPositionDeltaTop: firstPositionDeltaTop,
    );
  }

  ({num scrollLeft, num scrollTop}) reduceRestoreState(IViewState state) {
    if (state.firstPosition == null) {
      // This is a view state serialized by an older version
      return _reduceRestoreStateCompatibility(state);
    }

    final Position modelPosition =
        this.model.validatePosition(state.firstPosition!) as Position;
    final Position viewPosition = coordinatesConverter
        .convertModelPositionToViewPosition(modelPosition);
    final num scrollTop =
        viewLayout.getVerticalOffsetForLineNumber(viewPosition.lineNumber) -
            (state.firstPositionDeltaTop ?? 0);
    return (
      scrollLeft: state.scrollLeft,
      scrollTop: scrollTop,
    );
  }

  ({num scrollLeft, num scrollTop}) _reduceRestoreStateCompatibility(
      IViewState state) {
    return (
      scrollLeft: state.scrollLeft,
      scrollTop: state.scrollTopWithoutViewZones!,
    );
  }

  int getTabSize() {
    return (this.model.getOptions().tabSize as num).toInt();
  }

  int getLineCount() {
    return _lines.getViewLineCount();
  }

  /// Gives a hint that a lot of requests are about to come in for these line
  /// numbers.
  void setViewport(
      int startLineNumber, int endLineNumber, int centeredLineNumber) {
    _viewportStart.update(this, startLineNumber);
  }

  IActiveIndentGuideInfo getActiveIndentGuide(
      int lineNumber, int minLineNumber, int maxLineNumber) {
    return _lines.getActiveIndentGuide(lineNumber, minLineNumber, maxLineNumber);
  }

  List<int> getLinesIndentGuides(int startLineNumber, int endLineNumber) {
    return _lines.getViewLinesIndentGuides(startLineNumber, endLineNumber);
  }

  List<List<IndentGuide>> getBracketGuidesInRangeByLine(int startLineNumber,
      int endLineNumber, IPosition? activePosition, BracketGuideOptions options) {
    return _lines.getViewLinesBracketGuides(
        startLineNumber, endLineNumber, activePosition, options);
  }

  String getLineContent(int lineNumber) {
    return _lines.getViewLineContent(lineNumber);
  }

  int getLineLength(int lineNumber) {
    return _lines.getViewLineLength(lineNumber);
  }

  int getLineMinColumn(int lineNumber) {
    return _lines.getViewLineMinColumn(lineNumber);
  }

  int getLineMaxColumn(int lineNumber) {
    return _lines.getViewLineMaxColumn(lineNumber);
  }

  int getLineFirstNonWhitespaceColumn(int lineNumber) {
    final int result = strings.firstNonWhitespaceIndex(getLineContent(lineNumber));
    if (result == -1) {
      return 0;
    }
    return result + 1;
  }

  int getLineLastNonWhitespaceColumn(int lineNumber) {
    final int result = strings.lastNonWhitespaceIndex(getLineContent(lineNumber));
    if (result == -1) {
      return 0;
    }
    return result + 2;
  }

  List<ViewModelDecoration> getMinimapDecorationsInRange(Range range) {
    return _decorations.getMinimapDecorationsInRange(range);
  }

  List<ViewModelDecoration> getDecorationsInViewport(Range visibleRange) {
    return _decorations.getDecorationsViewportData(visibleRange).decorations;
  }

  InjectedText? getInjectedTextAt(Position viewPosition) {
    return _lines.getInjectedTextAt(viewPosition);
  }

  int _getTextDirection(
      int lineNumber, List<ViewModelDecoration> decorations) {
    int rtlCount = 0;

    for (final ViewModelDecoration decoration in decorations) {
      final Range range = decoration.range;
      if (range.startLineNumber > lineNumber ||
          range.endLineNumber < lineNumber) {
        continue;
      }
      final int? textDirection = _decorationTextDirection(decoration.options);
      if (textDirection == TextDirection.RTL) {
        rtlCount++;
      } else if (textDirection == TextDirection.LTR) {
        rtlCount--;
      }
    }

    return rtlCount > 0 ? TextDirection.RTL : TextDirection.LTR;
  }

  int getTextDirection(int lineNumber) {
    final decorationsCollection = _decorations.getDecorationsOnLine(lineNumber);
    return _getTextDirection(lineNumber, decorationsCollection.decorations);
  }

  ViewLineRenderingData getViewportViewLineRenderingData(
      Range visibleRange, int lineNumber) {
    final viewportDecorationsCollection =
        _decorations.getDecorationsViewportData(visibleRange);
    final int relativeLineNumber = lineNumber - visibleRange.startLineNumber;
    final List<InlineDecoration> inlineDecorations =
        viewportDecorationsCollection.inlineDecorations[relativeLineNumber];
    final bool hasVariableFonts =
        viewportDecorationsCollection.hasVariableFonts[relativeLineNumber];
    return _getViewLineRenderingData(lineNumber, inlineDecorations,
        hasVariableFonts, viewportDecorationsCollection.decorations);
  }

  ViewLineRenderingData getViewLineRenderingData(int lineNumber) {
    final decorationsCollection = _decorations.getDecorationsOnLine(lineNumber);
    return _getViewLineRenderingData(
        lineNumber,
        decorationsCollection.inlineDecorations[0],
        decorationsCollection.hasVariableFonts[0],
        decorationsCollection.decorations);
  }

  ViewLineRenderingData _getViewLineRenderingData(
      int lineNumber,
      List<InlineDecoration> inlineDecorations,
      bool hasVariableFonts,
      List<ViewModelDecoration> decorations) {
    final bool mightContainRTL = this.model.mightContainRTL() as bool;
    final bool mightContainNonBasicASCII =
        this.model.mightContainNonBasicASCII() as bool;
    final int tabSize = getTabSize();
    final ViewLineData lineData = _lines.getViewLineData(lineNumber);

    if (lineData.inlineDecorations != null) {
      inlineDecorations = <InlineDecoration>[
        ...inlineDecorations,
        ...lineData.inlineDecorations!.cast<InlineDecoration>(),
      ];
    }

    return ViewLineRenderingData(
      lineData.minColumn,
      lineData.maxColumn,
      lineData.content,
      lineData.continuesWithWrappedLine,
      mightContainRTL,
      mightContainNonBasicASCII,
      lineData.tokens,
      inlineDecorations,
      tabSize,
      lineData.startVisibleColumn,
      _getTextDirection(lineNumber, decorations),
      hasVariableFonts,
    );
  }

  ViewLineData getViewLineData(int lineNumber) {
    return _lines.getViewLineData(lineNumber);
  }

  bool getViewLineContinuesWithWrappedLine(int lineNumber) {
    return _lines.getViewLineContinuesWithWrappedLine(lineNumber);
  }

  MinimapLinesRenderingData getMinimapLinesRenderingData(
      int startLineNumber, int endLineNumber, List<bool> needed) {
    final List<ViewLineData?> result =
        _lines.getViewLinesData(startLineNumber, endLineNumber, needed);
    return MinimapLinesRenderingData(getTabSize(), result);
  }

  List<OverviewRulerDecorationsGroup> getAllOverviewRulerDecorations(
      EditorTheme theme) {
    final decorations = this.model.getOverviewRulerDecorations(
        _editorId,
        filterValidationDecorations(_configuration.options),
        filterFontDecorations(_configuration.options)) as List;
    final OverviewRulerDecorations result = OverviewRulerDecorations();
    for (final decoration in decorations) {
      final dynamic decorationOptions = (decoration as dynamic).options;
      if (decorationOptions == null) {
        continue;
      }
      final dynamic opts = decorationOptions.overviewRuler;
      if (opts == null) {
        continue;
      }
      final int lane = opts.position as int;
      if (lane == 0) {
        continue;
      }
      final String color = opts.getColor(theme.value) as String;
      final Range range = (decoration as dynamic).range as Range;
      final int viewStartLineNumber =
          coordinatesConverter.getViewLineNumberOfModelPosition(
              range.startLineNumber, range.startColumn);
      final int viewEndLineNumber =
          coordinatesConverter.getViewLineNumberOfModelPosition(
              range.endLineNumber, range.endColumn);

      result.accept(color, decorationOptions.zIndex as int,
          viewStartLineNumber, viewEndLineNumber, lane);
    }
    return result.asArray;
  }

  void _invalidateDecorationsColorCache() {
    final decorations =
        this.model.getOverviewRulerDecorations() as List;
    for (final decoration in decorations) {
      final dynamic options = (decoration as dynamic).options;
      final dynamic opts1 = options?.overviewRuler;
      if (opts1 != null) {
        opts1.invalidateCachedColor();
      }
      final dynamic opts2 = options?.minimap;
      if (opts2 != null) {
        opts2.invalidateCachedColor();
      }
    }
  }

  String getValueInRange(Range range, int eol) {
    final Range modelRange =
        coordinatesConverter.convertViewRangeToModelRange(range);
    return this.model.getValueInRange(modelRange, eol) as String;
  }

  int getValueLengthInRange(Range range, int eol) {
    final Range modelRange =
        coordinatesConverter.convertViewRangeToModelRange(range);
    return this.model.getValueLengthInRange(modelRange, eol) as int;
  }

  Position modifyPosition(Position position, int offset) {
    final Position modelPosition =
        coordinatesConverter.convertViewPositionToModelPosition(position);
    final Position resultModelPosition =
        this.model.modifyPosition(modelPosition, offset) as Position;
    return coordinatesConverter
        .convertModelPositionToViewPosition(resultModelPosition);
  }

  Position deduceModelPositionRelativeToViewPosition(
      Position viewAnchorPosition, int deltaOffset, int lineFeedCnt) {
    final Position modelAnchor = coordinatesConverter
        .convertViewPositionToModelPosition(viewAnchorPosition);
    if ((this.model.getEOL() as String).length == 2) {
      // This model uses CRLF, so the delta must take that into account
      if (deltaOffset < 0) {
        deltaOffset -= lineFeedCnt;
      } else {
        deltaOffset += lineFeedCnt;
      }
    }

    final int modelAnchorOffset = this.model.getOffsetAt(modelAnchor) as int;
    final int resultOffset = modelAnchorOffset + deltaOffset;
    return this.model.getPositionAt(resultOffset) as Position;
  }

  ({List<Range> sourceRanges, Object sourceText}) getPlainTextToCopy(
      List<Range> modelRanges, bool emptySelectionClipboard, bool forceCRLF) {
    final String newLineCharacter =
        forceCRLF ? '\r\n' : this.model.getEOL() as String;

    modelRanges = modelRanges.toList();
    modelRanges.sort(Range.compareRangesUsingStarts);

    bool hasEmptyRange = false;
    bool hasNonEmptyRange = false;
    for (final Range range in modelRanges) {
      if (range.isEmpty()) {
        hasEmptyRange = true;
      } else {
        hasNonEmptyRange = true;
      }
    }

    if (!hasNonEmptyRange && !emptySelectionClipboard) {
      // all ranges are empty
      return (
        sourceRanges: <Range>[],
        sourceText: '',
      );
    }

    final List<Range> ranges = <Range>[];
    final List<String> result = <String>[];
    void pushRange(Range modelRange, [String append = '']) {
      ranges.add(modelRange);
      result.add(
          (this.model.getValueInRange(modelRange,
              forceCRLF
                  ? EndOfLinePreference.CRLF
                  : EndOfLinePreference.TextDefined) as String) +
              append);
    }

    if (hasEmptyRange && emptySelectionClipboard) {
      // some (maybe all) empty selections
      int prevModelLineNumber = 0;
      for (final Range modelRange in modelRanges) {
        final int modelLineNumber = modelRange.startLineNumber;
        if (modelRange.isEmpty()) {
          if (modelLineNumber != prevModelLineNumber) {
            pushRange(
                Range(
                    modelLineNumber,
                    this.model.getLineMinColumn(modelLineNumber) as int,
                    modelLineNumber,
                    this.model.getLineMaxColumn(modelLineNumber) as int),
                newLineCharacter);
          }
        } else {
          pushRange(modelRange);
        }
        prevModelLineNumber = modelLineNumber;
      }
    } else {
      for (final Range modelRange in modelRanges) {
        if (!modelRange.isEmpty()) {
          pushRange(modelRange);
        }
      }
    }

    return (
      sourceRanges: ranges,
      sourceText: result.length == 1 ? result[0] : result,
    );
  }

  ({String html, String mode})? getRichTextToCopy(
      List<Range> modelRanges, bool emptySelectionClipboard) {
    final String languageId = this.model.getLanguageId() as String;
    if (languageId == PLAINTEXT_LANGUAGE_ID) {
      return null;
    }

    if (modelRanges.length != 1) {
      // no multiple selection support at this time
      return null;
    }

    Range range = modelRanges[0];
    if (range.isEmpty()) {
      if (!emptySelectionClipboard) {
        // nothing to copy
        return null;
      }
      final int lineNumber = range.startLineNumber;
      range = Range(
          lineNumber,
          this.model.getLineMinColumn(lineNumber) as int,
          lineNumber,
          this.model.getLineMaxColumn(lineNumber) as int);
    }

    final dynamic options = _configuration.options;
    final FontInfo fontInfo = options.get(EditorOption.fontInfo) as FontInfo;
    final List<String> colorMap = _getColorMap();
    final bool hasBadChars = RegExp(r'[:;\\\/<>]').hasMatch(fontInfo.fontFamily);
    final bool useDefaultFontFamily = (hasBadChars ||
        fontInfo.fontFamily == EDITOR_FONT_DEFAULTS.fontFamily);
    String fontFamily;
    if (useDefaultFontFamily) {
      fontFamily = EDITOR_FONT_DEFAULTS.fontFamily;
    } else {
      fontFamily = fontInfo.fontFamily;
      fontFamily = fontFamily.replaceAll(RegExp('"'), '\'');
      final bool hasQuotesOrIsList = RegExp("[,']").hasMatch(fontFamily);
      if (!hasQuotesOrIsList) {
        final bool needsQuotes = RegExp(r'[+ ]').hasMatch(fontFamily);
        if (needsQuotes) {
          fontFamily = '\'$fontFamily\'';
        }
      }
      fontFamily = '$fontFamily, ${EDITOR_FONT_DEFAULTS.fontFamily}';
    }

    return (
      mode: languageId,
      html: ('<div style="' +
          'color: ${colorMap[ColorId.defaultForeground]};' +
          'background-color: ${colorMap[ColorId.defaultBackground]};' +
          'font-family: $fontFamily;' +
          'font-weight: ${fontInfo.fontWeight};' +
          'font-size: ${_jsNum(fontInfo.fontSize)}px;' +
          'line-height: ${_jsNum(fontInfo.lineHeight)}px;' +
          'white-space: pre;' +
          '">' +
          _getHTMLToCopy(range, colorMap) +
          '</div>'),
    );
  }

  String _getHTMLToCopy(Range modelRange, List<String> colorMap) {
    final int startLineNumber = modelRange.startLineNumber;
    final int startColumn = modelRange.startColumn;
    final int endLineNumber = modelRange.endLineNumber;
    final int endColumn = modelRange.endColumn;

    final int tabSize = getTabSize();

    String result = '';

    for (int lineNumber = startLineNumber;
        lineNumber <= endLineNumber;
        lineNumber++) {
      final lineTokens = this.model.tokenization.getLineTokens(lineNumber);
      final String lineContent = lineTokens.getLineContent() as String;
      final int startOffset =
          (lineNumber == startLineNumber ? startColumn - 1 : 0);
      final int endOffset = (lineNumber == endLineNumber
          ? endColumn - 1
          : lineContent.length);

      if (lineContent == '') {
        result += '<br>';
      } else {
        result += tokenizeLineToHTML(lineContent, lineTokens.inflate(),
            colorMap, startOffset, endOffset, tabSize, isWindows);
      }
    }

    return result;
  }

  List<String> _getColorMap() {
    final List<Color?>? colorMap = TokenizationRegistry.getColorMap();
    final List<String> result = <String>['#000000'];
    if (colorMap != null) {
      for (int i = 1, len = colorMap.length; i < len; i++) {
        result.add(ColorFormatCSS.formatHex(colorMap[i]!));
      }
    }
    return result;
  }

  //#region cursor operations

  CursorState getPrimaryCursorState() {
    return _cursor.getPrimaryCursorState();
  }

  int getLastAddedCursorIndex() {
    return _cursor.getLastAddedCursorIndex();
  }

  List<CursorState> getCursorStates() {
    return _cursor.getCursorStates();
  }

  bool setCursorStates(
      String? source, int reason, List<PartialCursorState>? states) {
    return _withViewEventsCollector<bool>((ViewModelEventsCollector
            eventsCollector) =>
        _cursor.setStates(eventsCollector, source, reason, states));
  }

  IColumnSelectData getCursorColumnSelectData() {
    return _cursor.getCursorColumnSelectData();
  }

  List<Range> getCursorAutoClosedCharacters() {
    return _cursor.getAutoClosedCharacters();
  }

  void setCursorColumnSelectData(IColumnSelectData columnSelectData) {
    _cursor.setCursorColumnSelectData(columnSelectData);
  }

  int getPrevEditOperationType() {
    return _cursor.getPrevEditOperationType();
  }

  void setPrevEditOperationType(int type) {
    _cursor.setPrevEditOperationType(type);
  }

  Selection getSelection() {
    return _cursor.getSelection();
  }

  List<Selection> getSelections() {
    return _cursor.getSelections();
  }

  Position getPosition() {
    return _cursor.getPrimaryCursorState().modelState.position;
  }

  void setSelections(String? source, List<ISelection> selections,
      [int reason = CursorChangeReason.NotSet]) {
    _withViewEventsCollector<void>((ViewModelEventsCollector eventsCollector) =>
        _cursor.setSelections(
            eventsCollector, source, selections, reason));
  }

  List<Object?> saveCursorState() {
    return _cursor.saveState();
  }

  void restoreCursorState(List<Object?> states) {
    _withViewEventsCollector<void>((ViewModelEventsCollector eventsCollector) =>
        _cursor.restoreState(eventsCollector, states));
  }

  void _executeCursorEdit(
      void Function(ViewModelEventsCollector) callback) {
    final dynamic cursorConfig = _cursor.context.cursorConfig;
    if (cursorConfig.readOnly == true) {
      // we cannot edit when read only...
      _eventDispatcher.emitOutgoingEvent(ReadOnlyEditAttemptEvent());
      return;
    }
    _withViewEventsCollector<void>(callback);
  }

  void executeEdits(String? source, List<Object?> edits,
      Object cursorStateComputer, TextModelEditSource reason) {
    _executeCursorEdit((ViewModelEventsCollector eventsCollector) =>
        _cursor.executeEdits(
            eventsCollector, source, edits, cursorStateComputer, reason));
  }

  void startComposition() {
    _executeCursorEdit((ViewModelEventsCollector eventsCollector) =>
        _cursor.startComposition(eventsCollector));
  }

  void endComposition([String? source]) {
    _executeCursorEdit((ViewModelEventsCollector eventsCollector) =>
        _cursor.endComposition(eventsCollector, source));
  }

  void type(String text, [String? source]) {
    _executeCursorEdit((ViewModelEventsCollector eventsCollector) =>
        _cursor.type(eventsCollector, text, source));
  }

  void compositionType(String text, int replacePrevCharCnt,
      int replaceNextCharCnt, int positionDelta, [String? source]) {
    _executeCursorEdit((ViewModelEventsCollector eventsCollector) =>
        _cursor.compositionType(eventsCollector, text, replacePrevCharCnt,
            replaceNextCharCnt, positionDelta, source));
  }

  void paste(String text, bool pasteOnNewLine,
      [List<String>? multicursorText, String? source, bool isBlock = false]) {
    _executeCursorEdit((ViewModelEventsCollector eventsCollector) =>
        _cursor.paste(eventsCollector, text, pasteOnNewLine,
            multicursorText, source, isBlock));
  }

  void cut([String? source]) {
    _executeCursorEdit((ViewModelEventsCollector eventsCollector) =>
        _cursor.cut(eventsCollector, source));
  }

  void executeCommand(Object command, [String? source]) {
    _executeCursorEdit((ViewModelEventsCollector eventsCollector) =>
        _cursor.executeCommand(eventsCollector, command, source));
  }

  void executeCommands(List<Object?> commands, [String? source]) {
    _executeCursorEdit((ViewModelEventsCollector eventsCollector) =>
        _cursor.executeCommands(eventsCollector, commands, source));
  }

  void revealAllCursors(String? source, bool revealHorizontal,
      [bool minimalReveal = false]) {
    _withViewEventsCollector<void>((ViewModelEventsCollector eventsCollector) =>
        _cursor.revealAll(eventsCollector, source, minimalReveal,
            viewEvents.VerticalRevealType.Simple, revealHorizontal,
            ScrollType.Smooth));
  }

  void revealPrimaryCursor(String? source, bool revealHorizontal,
      [bool minimalReveal = false]) {
    _withViewEventsCollector<void>((ViewModelEventsCollector eventsCollector) =>
        _cursor.revealPrimary(eventsCollector, source, minimalReveal,
            viewEvents.VerticalRevealType.Simple, revealHorizontal,
            ScrollType.Smooth));
  }

  void revealTopMostCursor(String? source) {
    final Position viewPosition = _cursor.getTopMostViewPosition();
    final Range viewRange = Range(viewPosition.lineNumber, viewPosition.column,
        viewPosition.lineNumber, viewPosition.column);
    _withViewEventsCollector<void>((ViewModelEventsCollector eventsCollector) =>
        eventsCollector.emitViewEvent(viewEvents.ViewRevealRangeRequestEvent(
            source,
            false,
            viewRange,
            null,
            viewEvents.VerticalRevealType.Simple,
            true,
            ScrollType.Smooth)));
  }

  void revealBottomMostCursor(String? source) {
    final Position viewPosition = _cursor.getBottomMostViewPosition();
    final Range viewRange = Range(viewPosition.lineNumber, viewPosition.column,
        viewPosition.lineNumber, viewPosition.column);
    _withViewEventsCollector<void>((ViewModelEventsCollector eventsCollector) =>
        eventsCollector.emitViewEvent(viewEvents.ViewRevealRangeRequestEvent(
            source,
            false,
            viewRange,
            null,
            viewEvents.VerticalRevealType.Simple,
            true,
            ScrollType.Smooth)));
  }

  void revealRange(String? source, bool revealHorizontal, Range viewRange,
      int verticalType, int scrollType) {
    _withViewEventsCollector<void>((ViewModelEventsCollector eventsCollector) =>
        eventsCollector.emitViewEvent(viewEvents.ViewRevealRangeRequestEvent(
            source, false, viewRange, null, verticalType, revealHorizontal,
            scrollType)));
  }

  //#endregion

  //#region viewLayout
  void changeWhitespace(void Function(IWhitespaceChangeAccessor) callback) {
    final bool hadAChange = viewLayout.changeWhitespace(callback);
    if (hadAChange) {
      _eventDispatcher
          .emitSingleViewEvent(viewEvents.ViewZonesChangedEvent());
      _eventDispatcher.emitOutgoingEvent(ViewZonesChangedEvent());
    }
  }
  //#endregion

  T _withViewEventsCollector<T>(
      T Function(ViewModelEventsCollector) callback) {
    return _transactionalTarget.batchChanges<T>(() {
      return _emitViewEvent(callback);
    });
  }

  T _emitViewEvent<T>(T Function(ViewModelEventsCollector) callback) {
    try {
      final ViewModelEventsCollector eventsCollector =
          _eventDispatcher.beginEmitViewEvents();
      return callback(eventsCollector);
    } finally {
      _eventDispatcher.endEmitViewEvents();
    }
  }

  void batchEvents(void Function() callback) {
    _withViewEventsCollector<void>((ViewModelEventsCollector _) {
      callback();
    });
  }

  Position normalizePosition(Position position, int affinity) {
    return _lines.normalizePosition(position, affinity);
  }

  /// Gets the column at which indentation stops at a given line.
  /// @internal
  int getLineIndentColumn(int lineNumber) {
    return _lines.getLineIndentColumn(lineNumber);
  }
}

/// 1:1: `export interface IBatchableTarget`.
abstract class IBatchableTarget {
  /// Allows the target to apply the changes introduced by the callback in a
  /// batch.
  T batchChanges<T>(T Function() cb);
}

/// Adapts the ported widget replay carrier (`Map<String, Object?>`) to
/// [IBatchableTarget]; see the file header.
class _MapBatchableTarget implements IBatchableTarget {
  _MapBatchableTarget(this._map);

  final Map? _map;

  @override
  T batchChanges<T>(T Function() cb) {
    final Function batchChanges = _map!['batchChanges'] as Function;
    return batchChanges(cb) as T;
  }
}

/// Adapts the ported model decorations-changed event (`Map<String, bool>`) to
/// [IModelDecorationsChangedEventForView]; see the file header.
class _ModelDecorationsChangedEventForView
    implements IModelDecorationsChangedEventForView {
  _ModelDecorationsChangedEventForView(this._source);

  final Map<String, bool> _source;

  @override
  bool get affectsMinimap => _source['affectsMinimap'] ?? false;
  @override
  bool get affectsOverviewRuler => _source['affectsOverviewRuler'] ?? false;
  @override
  bool get affectsGlyphMargin => _source['affectsGlyphMargin'] ?? false;
  @override
  bool get affectsLineNumber => _source['affectsLineNumber'] ?? false;
}

/// Bridges the structural decorations read by `CustomLineHeightData`.
/// `fromDecorations` (see the file header).
List<IModelDecorationForLineHeight> _toLineHeightDecorations(
    List decorations) {
  final List<IModelDecorationForLineHeight> result =
      <IModelDecorationForLineHeight>[];
  for (final decoration in decorations) {
    if (decoration == null) {
      continue;
    }
    final String id = (decoration as dynamic).id as String;
    final Range range = (decoration as dynamic).range as Range;
    final Object? options = (decoration as dynamic).options;
    final num? lineHeight = options is Map
        ? options['lineHeight'] as num?
        : (options as dynamic).lineHeight as num?;
    result.add(IModelDecorationForLineHeight(
        id, range, IModelDecorationOptionsForLineHeight(lineHeight)));
  }
  return result;
}

/// 1:1: `export interface IViewState` (erased in the port's `editorCommon`).
class IViewState {
  IViewState({
    required this.scrollLeft,
    this.firstPosition,
    this.firstPositionDeltaTop,
    this.scrollTopWithoutViewZones,
  });

  final num scrollLeft;
  final Position? firstPosition;
  final num? firstPositionDeltaTop;
  final num? scrollTopWithoutViewZones;
}

/// 1:1: `class ViewportStart implements IDisposable`.
class ViewportStart implements IDisposable {
  static ViewportStart create(dynamic model) {
    final String? viewportStartLineTrackedRange =
        model.setTrackedRange(
            null,
            Range(1, 1, 1, 1),
            TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges) as String?;
    return ViewportStart._(
        model, 1, false, viewportStartLineTrackedRange!, 0);
  }

  int get viewLineNumber => _viewLineNumber;

  bool get isValid => _isValid;

  String get modelTrackedRange => _modelTrackedRange;

  num get startLineDelta => _startLineDelta;

  ViewportStart._(
    this._model,
    this._viewLineNumber,
    this._isValid,
    this._modelTrackedRange,
    this._startLineDelta,
  );

  final Object _model;
  int _viewLineNumber;
  bool _isValid;
  String _modelTrackedRange;
  num _startLineDelta;

  @override
  void dispose() {
    (_model as dynamic).setTrackedRange(_modelTrackedRange, null,
        TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges);
  }

  void update(dynamic viewModel, int startLineNumber) {
    final Position position = viewModel.coordinatesConverter
        .convertViewPositionToModelPosition(Position(
            startLineNumber, viewModel.getLineMinColumn(startLineNumber)))
        as Position;
    final String? viewportStartLineTrackedRange =
        viewModel.model.setTrackedRange(
            _modelTrackedRange,
            Range(position.lineNumber, position.column, position.lineNumber,
                position.column),
            TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges) as String?;
    final num viewportStartLineTop = viewModel.viewLayout
        .getVerticalOffsetForLineNumber(startLineNumber) as num;
    final num scrollTop =
        viewModel.viewLayout.getCurrentScrollTop() as num;

    _viewLineNumber = startLineNumber;
    _isValid = true;
    _modelTrackedRange = viewportStartLineTrackedRange!;
    _startLineDelta = scrollTop - viewportStartLineTop;
  }

  void invalidate() {
    _isValid = false;
  }
}

/// 1:1: `class OverviewRulerDecorations`.
class OverviewRulerDecorations {
  final Map<String, OverviewRulerDecorationsGroup> _asMap =
      <String, OverviewRulerDecorationsGroup>{};
  final List<OverviewRulerDecorationsGroup> asArray =
      <OverviewRulerDecorationsGroup>[];

  void accept(String color, int zIndex, int startLineNumber, int endLineNumber,
      int lane) {
    final OverviewRulerDecorationsGroup? prevGroup = _asMap[color];

    if (prevGroup != null) {
      final List<int> prevData = prevGroup.data;
      final int prevLane = prevData[prevData.length - 3];
      final int prevEndLineNumber = prevData[prevData.length - 1];
      if (prevLane == lane && prevEndLineNumber + 1 >= startLineNumber) {
        // merge into prev
        if (endLineNumber > prevEndLineNumber) {
          prevData[prevData.length - 1] = endLineNumber;
        }
        return;
      }

      // push
      prevData.addAll(<int>[lane, startLineNumber, endLineNumber]);
    } else {
      final OverviewRulerDecorationsGroup group = OverviewRulerDecorationsGroup(
          color, zIndex, <int>[lane, startLineNumber, endLineNumber]);
      _asMap[color] = group;
      asArray.add(group);
    }
  }
}

/// 1:1: `class HiddenAreasModel`.
class HiddenAreasModel {
  final Map<Object?, List<Range>> hiddenAreas =
      <Object?, List<Range>>{};
  bool shouldRecompute = false;
  List<Range> ranges = <Range>[];

  void setHiddenAreas(Object? source, List<Range> ranges) {
    final List<Range>? existing = hiddenAreas[source];
    if (existing != null && rangeArraysEqual(existing, ranges)) {
      return;
    }
    hiddenAreas[source] = ranges;
    shouldRecompute = true;
  }

  /// The returned array is immutable.
  List<Range> getMergedRanges() {
    if (!shouldRecompute) {
      return ranges;
    }
    shouldRecompute = false;
    List<Range> newRanges = <Range>[];
    for (final List<Range> hiddenAreas in hiddenAreas.values) {
      newRanges = mergeLineRangeArray(newRanges, hiddenAreas);
    }
    if (rangeArraysEqual(ranges, newRanges)) {
      return ranges;
    }
    ranges = newRanges;
    return ranges;
  }
}

List<Range> mergeLineRangeArray(List<Range> arr1, List<Range> arr2) {
  final List<Range> result = <Range>[];
  int i = 0;
  int j = 0;
  while (i < arr1.length && j < arr2.length) {
    final Range item1 = arr1[i];
    final Range item2 = arr2[j];

    if (item1.endLineNumber < item2.startLineNumber - 1) {
      result.add(arr1[i++]);
    } else if (item2.endLineNumber < item1.startLineNumber - 1) {
      result.add(arr2[j++]);
    } else {
      final int startLineNumber =
          min(item1.startLineNumber, item2.startLineNumber).toInt();
      final int endLineNumber =
          max(item1.endLineNumber, item2.endLineNumber).toInt();
      result.add(Range(startLineNumber, 1, endLineNumber, 1));
      i++;
      j++;
    }
  }
  while (i < arr1.length) {
    result.add(arr1[i++]);
  }
  while (j < arr2.length) {
    result.add(arr2[j++]);
  }
  return result;
}

bool rangeArraysEqual(List<Range> arr1, List<Range> arr2) {
  if (arr1.length != arr2.length) {
    return false;
  }
  for (int i = 0; i < arr1.length; i++) {
    if (!arr1[i].equalsRange(arr2[i])) {
      return false;
    }
  }
  return true;
}

/// Maintain a stable viewport by trying to keep the first line in the viewport
/// constant.
class StableViewport {
  StableViewport(this.viewportStartModelPosition, this.startLineDelta);

  final Position? viewportStartModelPosition;
  final num startLineDelta;

  void recoverViewportStart(
      ICoordinatesConverter coordinatesConverter, ViewLayout viewLayout) {
    if (viewportStartModelPosition == null) {
      return;
    }
    final Position viewPosition = coordinatesConverter
        .convertModelPositionToViewPosition(viewportStartModelPosition!);
    final num viewPositionTop =
        viewLayout.getVerticalOffsetForLineNumber(viewPosition.lineNumber);
    viewLayout.setScrollPosition(
        NewScrollPosition(scrollTop: viewPositionTop + startLineDelta),
        ScrollType.Immediate);
  }
}

/// JS `String(number)` semantics: integer-valued numbers carry no `.0`
/// (same idiom as `fontInfo.dart`).
String _jsNum(num value) {
  if (value is int) {
    return value.toString();
  }
  final double asDouble = value.toDouble();
  if (asDouble == asDouble.truncateToDouble() && asDouble.isFinite) {
    return asDouble.toInt().toString();
  }
  return asDouble.toString();
}

/// JS truthiness (used by `getFontSizeAtPosition`).
bool _truthy(Object? value) {
  if (value == null) {
    return false;
  }
  if (value is bool) {
    return value;
  }
  if (value is num) {
    return value != 0;
  }
  if (value is String) {
    return value.isNotEmpty;
  }
  return true;
}

/// Reads `decoration.options.textDirection`, tolerating the nominal options
/// carrier used by the inline-decoration adapters and structural maps.
int? _decorationTextDirection(Object? options) {
  if (options is IInlineModelDecorationTextDirection) {
    return options.textDirection;
  }
  if (options is Map) {
    return options['textDirection'] as int?;
  }
  return (options as dynamic).textDirection as int?;
}
