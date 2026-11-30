// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/cursor/cursor.ts @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations (documented inline):
//   - Erased interfaces (`ITextModel`, editorCommon.ICommand, ICursorState,
//     TextModelEditSource, ...) are read structurally via `as dynamic`.
//   - `IExecContext` / `ICommandData` / `ICommandsData` are local carriers for
//     the source's erased interfaces / inline object literals.
//   - `interface ICommandData`/`ICommandsData` are the same shape in the
//     source; both are carried as one class plus a typedef here.
// ---------------------------------------------------------------------------

import '../../../base/common/errors.dart' show onUnexpectedError;
import 'dart:typed_data' show Uint32List;

import '../../../base/common/lifecycle.dart' show Disposable, dispose;
import '../../../base/common/strings.dart' as strings;
import '../core/position.dart' show Position;
import '../core/range.dart' show IRange, Range;
import '../core/selection.dart'
    show ISelection, Selection, SelectionDirection;
import '../commands/command_interfaces.dart'
    show
        ICursorStateComputerData,
        ILineTokensForCommand,
        ITokenizationForCommand,
        ITextModelForCommand;
import '../cursor_common.dart'
    show
        CursorConfiguration,
        CursorState,
        EditOperationResult,
        EditOperationType,
        IColumnSelectData,
        ICursorSimpleModel,
        PartialCursorState;
import '../cursor_events.dart' show CursorChangeReason;
import '../editor_common.dart' show ScrollType;
import '../languages/auto_indent.dart' show ITextModelForAutoIndent;
import '../languages/language_configuration_registry.dart'
    show ITextModelForIndentation;
import '../languages/supports/indentation_line_processor.dart'
    show
        ITextModelForIndentationProcessor,
        ITokenizationForIndentation,
        IVirtualModel;
import '../tokens/line_tokens.dart'
    show ILanguageIdCodec, LineTokens;
import '../model.dart' show TrackedRangeStickiness;
import '../model/text_model.dart' show IIdentifiedSingleEditOperation;
import '../text_model_edit_source.dart' show EditSources, TextModelEditSource;
import '../text_model_events.dart'
    show
        InternalModelContentChangeEvent,
        ModelInjectedTextChangedEvent,
        RawContentChangedType;
import '../view_events.dart'
    show
        VerticalRevealType,
        ViewCursorStateChangedEvent,
        ViewRevealRangeRequestEvent;
import '../view_model_event_dispatcher.dart'
    show
        CursorStateChangedEvent,
        OutgoingViewModelEvent,
        ViewModelEventsCollector;
import '../coordinates_converter.dart' show ICoordinatesConverter;
import '../commands/command_interfaces.dart' show ICommand, IEditOperationBuilder;
import './cursor_collection.dart' show CursorCollection;
import './cursor_context.dart' show CursorContext;
import './cursor_delete_operations.dart' show DeleteOperations;
import './cursor_type_edit_operations.dart'
    show BaseTypeWithAutoClosingCommand, CompositionOutcome;
import './cursor_type_operations.dart' show TypeOperations;

/// 1:1: `interface IExecContext`
class IExecContext {
  IExecContext({
    required this.model,
    required this.selectionsBefore,
    required this.trackedRanges,
    required this.trackedRangesDirection,
  });

  final Object model;
  final List<Selection> selectionsBefore;
  final List<String> trackedRanges;
  final List<SelectionDirection> trackedRangesDirection;
}

/// 1:1: `interface ICommandData` / `interface ICommandsData`
class ICommandData {
  ICommandData({
    required this.operations,
    required this.hadTrackedEditOperation,
  });

  final List<Object?> operations;
  final bool hadTrackedEditOperation;
}

/// 1:1: `export class CursorsController`
class CursorsController extends Disposable {
  late final Object _model;
  late int _knownModelVersionId;
  late final Object _viewModel;
  late final ICoordinatesConverter _coordinatesConverter;
  late CursorContext context;
  late final CursorCollection _cursors;

  late bool _hasFocus;
  late bool _isHandling;
  late CompositionState? _compositionState;
  late IColumnSelectData? _columnSelectData;
  List<AutoClosedAction> _autoClosedActions = <AutoClosedAction>[];
  late int _prevEditOperationType;

  CursorsController(Object model, Object viewModel,
      ICoordinatesConverter coordinatesConverter,
      CursorConfiguration cursorConfig)
      : super() {
    _model = model;
    _knownModelVersionId = (_model as dynamic).getVersionId() as int;
    _viewModel = viewModel;
    _coordinatesConverter = coordinatesConverter;
    context = CursorContext(model, viewModel, coordinatesConverter, cursorConfig);
    _cursors = CursorCollection(context);

    _hasFocus = false;
    _isHandling = false;
    _compositionState = null;
    _columnSelectData = null;
    _prevEditOperationType = EditOperationType.Other;
  }

  @override
  void dispose() {
    _cursors.dispose();
    for (final AutoClosedAction action in _autoClosedActions) {
      action.dispose();
    }
    _autoClosedActions = <AutoClosedAction>[];
    super.dispose();
  }

  void updateConfiguration(CursorConfiguration cursorConfig) {
    context = CursorContext(
        _model, _viewModel, _coordinatesConverter, cursorConfig);
    _cursors.updateContext(context);
  }

  void onLineMappingChanged(ViewModelEventsCollector eventsCollector) {
    if (_knownModelVersionId != (_model as dynamic).getVersionId()) {
      return;
    }
    setStates(eventsCollector, 'viewModel', CursorChangeReason.NotSet,
        getCursorStates());
  }

  void setHasFocus(bool hasFocus) {
    _hasFocus = hasFocus;
  }

  void _validateAutoClosedActions() {
    if (_autoClosedActions.isNotEmpty) {
      final List<Range> selections = _cursors.getSelections();
      final List<AutoClosedAction> validActions = <AutoClosedAction>[];
      final List<AutoClosedAction> invalidActions = <AutoClosedAction>[];
      for (final AutoClosedAction autoClosedAction in _autoClosedActions) {
        if (autoClosedAction.isValid(selections)) {
          validActions.add(autoClosedAction);
        } else {
          invalidActions.add(autoClosedAction);
        }
      }
      _autoClosedActions = validActions;
      for (final AutoClosedAction action in invalidActions) {
        action.dispose();
      }
    }
  }

  // ------ some getters/setters

  CursorState getPrimaryCursorState() => _cursors.getPrimaryCursor();

  int getLastAddedCursorIndex() => _cursors.getLastAddedCursorIndex();

  List<CursorState> getCursorStates() => _cursors.getAll();

  bool setStates(
      ViewModelEventsCollector eventsCollector,
      String? source,
      int reason,
      List<PartialCursorState>? states) {
    bool reachedMaxCursorCount = false;
    final int multiCursorLimit =
        (context.cursorConfig as dynamic).multiCursorLimit as int;
    if (states != null && states.length > multiCursorLimit) {
      states = states.sublist(0, multiCursorLimit);
      reachedMaxCursorCount = true;
    }

    final CursorModelState oldState = CursorModelState.from(_model, this);

    _cursors.setStates(states);
    _cursors.normalize();
    _columnSelectData = null;

    _validateAutoClosedActions();

    return _emitStateChangedIfNecessary(
        eventsCollector, source, reason, oldState, reachedMaxCursorCount);
  }

  void setCursorColumnSelectData(IColumnSelectData columnSelectData) {
    _columnSelectData = columnSelectData;
  }

  void revealAll(
      ViewModelEventsCollector eventsCollector,
      String? source,
      bool minimalReveal,
      int verticalType,
      bool revealHorizontal,
      int scrollType) {
    final List<Position> viewPositions = _cursors.getViewPositions();

    Range? revealViewRange;
    List<Selection>? revealViewSelections;
    if (viewPositions.length > 1) {
      revealViewSelections = _cursors.getViewSelections();
    } else {
      revealViewRange =
          Range.fromPositions(viewPositions[0], end: viewPositions[0]);
    }

    eventsCollector.emitViewEvent(ViewRevealRangeRequestEvent(source,
        minimalReveal, revealViewRange, revealViewSelections, verticalType,
        revealHorizontal, scrollType));
  }

  void revealPrimary(
      ViewModelEventsCollector eventsCollector,
      String? source,
      bool minimalReveal,
      int verticalType,
      bool revealHorizontal,
      int scrollType) {
    final CursorState primaryCursor = _cursors.getPrimaryCursor();
    final List<Selection> revealViewSelections = <Selection>[
      primaryCursor.viewState.selection
    ];
    eventsCollector.emitViewEvent(ViewRevealRangeRequestEvent(
        source,
        minimalReveal,
        null,
        revealViewSelections,
        verticalType,
        revealHorizontal,
        scrollType));
  }

  List<Object?> saveState() {
    final List<Object?> result = <Object?>[];

    final List<Selection> selections = _cursors.getSelections();
    for (final Selection selection in selections) {
      result.add(<String, Object?>{
        'inSelectionMode': !selection.isEmpty(),
        'selectionStart': <String, Object?>{
          'lineNumber': selection.selectionStartLineNumber,
          'column': selection.selectionStartColumn,
        },
        'position': <String, Object?>{
          'lineNumber': selection.positionLineNumber,
          'column': selection.positionColumn,
        },
      });
    }

    return result;
  }

  void restoreState(
      ViewModelEventsCollector eventsCollector, List<Object?> states) {
    final List<ISelection> desiredSelections = <ISelection>[];

    for (final Object? state in states) {
      final Map<dynamic, dynamic> s = state as Map<dynamic, dynamic>;

      int positionLineNumber = 1;
      int positionColumn = 1;

      final Object? position = s['position'];
      if (position != null && (position as dynamic).lineNumber != null) {
        positionLineNumber = (position as dynamic).lineNumber as int;
      }
      if (position != null && (position as dynamic).column != null) {
        positionColumn = (position as dynamic).column as int;
      }

      int selectionStartLineNumber = positionLineNumber;
      int selectionStartColumn = positionColumn;

      final Object? selectionStart = s['selectionStart'];
      if (selectionStart != null &&
          (selectionStart as dynamic).lineNumber != null) {
        selectionStartLineNumber = (selectionStart as dynamic).lineNumber as int;
      }
      if (selectionStart != null &&
          (selectionStart as dynamic).column != null) {
        selectionStartColumn = (selectionStart as dynamic).column as int;
      }

      desiredSelections.add(Selection(selectionStartLineNumber,
          selectionStartColumn, positionLineNumber, positionColumn));
    }

    setStates(eventsCollector, 'restoreState', CursorChangeReason.NotSet,
        CursorState.fromModelSelections(desiredSelections));
    revealAll(eventsCollector, 'restoreState', false, VerticalRevealType.Simple,
        true, ScrollType.Immediate);
  }

  void onModelContentChanged(ViewModelEventsCollector eventsCollector,
      Object event) {
    if (event is ModelInjectedTextChangedEvent) {
      if (_isHandling) {
        return;
      }
      _isHandling = true;
      try {
        setStates(eventsCollector, 'modelChange', CursorChangeReason.NotSet,
            getCursorStates());
      } finally {
        _isHandling = false;
      }
    } else {
      final InternalModelContentChangeEvent e =
          event as InternalModelContentChangeEvent;
      final dynamic rawEvent = e.rawContentChangedEvent;
      _knownModelVersionId = rawEvent.versionId as int;
      if (_isHandling) {
        return;
      }

      final bool hadFlushEvent =
          rawEvent.containsEvent(RawContentChangedType.Flush) as bool;
      _prevEditOperationType = EditOperationType.Other;

      if (hadFlushEvent) {
        _cursors.dispose();
        _cursors = CursorCollection(context);
        _validateAutoClosedActions();
        _emitStateChangedIfNecessary(eventsCollector, 'model',
            CursorChangeReason.ContentFlush, null, false);
      } else {
        final Object? resultingSelection = rawEvent.resultingSelection;
        if (_hasFocus && resultingSelection != null &&
            (resultingSelection as List).isNotEmpty) {
          final List<PartialCursorState> cursorState =
              CursorState.fromModelSelections(
                  (resultingSelection as List).cast<ISelection>());
          if (setStates(
              eventsCollector,
              'modelChange',
              rawEvent.isUndoing
                  ? CursorChangeReason.Undo
                  : rawEvent.isRedoing
                      ? CursorChangeReason.Redo
                      : CursorChangeReason.RecoverFromMarkers,
              cursorState)) {
            revealAll(eventsCollector, 'modelChange', false,
                VerticalRevealType.Simple, true, ScrollType.Smooth);
          }
        } else {
          final List<Range> selectionsFromMarkers =
              _cursors.readSelectionFromMarkers();
          setStates(
              eventsCollector,
              'modelChange',
              CursorChangeReason.RecoverFromMarkers,
              CursorState.fromModelSelections(
                  selectionsFromMarkers.cast<ISelection>()));
        }
      }
    }
  }

  Selection getSelection() => _cursors.getPrimaryCursor().modelState.selection;

  Position getTopMostViewPosition() => _cursors.getTopMostViewPosition();

  Position getBottomMostViewPosition() => _cursors.getBottomMostViewPosition();

  IColumnSelectData getCursorColumnSelectData() {
    if (_columnSelectData != null) {
      return _columnSelectData!;
    }
    final CursorState primaryCursor = _cursors.getPrimaryCursor();
    final Position viewSelectionStart =
        primaryCursor.viewState.selectionStart.getStartPosition();
    final Position viewPosition = primaryCursor.viewState.position;
    final CursorConfiguration config = context.cursorConfig as CursorConfiguration;
    return IColumnSelectData(
      false,
      viewSelectionStart.lineNumber,
      config.visibleColumnFromColumn(
          _viewModel as ICursorSimpleModel, viewSelectionStart),
      viewPosition.lineNumber,
      config.visibleColumnFromColumn(
          _viewModel as ICursorSimpleModel, viewPosition),
    );
  }

  List<Selection> getSelections() => _cursors.getSelections();

  Position getPosition() => _cursors.getPrimaryCursor().modelState.position;

  void setSelections(
      ViewModelEventsCollector eventsCollector,
      String? source,
      List<ISelection> selections,
      int reason) {
    setStates(eventsCollector, source, reason,
        CursorState.fromModelSelections(selections));
  }

  int getPrevEditOperationType() => _prevEditOperationType;

  void setPrevEditOperationType(int type) {
    _prevEditOperationType = type;
  }

  // ------ auxiliary handling logic

  void _pushAutoClosedAction(List<Range> autoClosedCharactersRanges,
      List<Range> autoClosedEnclosingRanges) {
    final List<Object?> autoClosedCharactersDeltaDecorations = <Object?>[];
    final List<Object?> autoClosedEnclosingDeltaDecorations = <Object?>[];

    for (int i = 0; i < autoClosedCharactersRanges.length; i++) {
      autoClosedCharactersDeltaDecorations.add(<String, Object?>{
        'range': autoClosedCharactersRanges[i],
        'options': <String, Object?>{
          'description': 'auto-closed-character',
          'inlineClassName': 'auto-closed-character',
          'stickiness': TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
        },
      });
      autoClosedEnclosingDeltaDecorations.add(<String, Object?>{
        'range': autoClosedEnclosingRanges[i],
        'options': <String, Object?>{
          'description': 'auto-closed-enclosing',
          'stickiness': TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
        },
      });
    }

    final List<String> autoClosedCharactersDecorations =
        ((_model as dynamic).deltaDecorations(
                <String>[], autoClosedCharactersDeltaDecorations) as List)
            .cast<String>();
    final List<String> autoClosedEnclosingDecorations =
        ((_model as dynamic).deltaDecorations(
                <String>[], autoClosedEnclosingDeltaDecorations) as List)
            .cast<String>();
    _autoClosedActions.add(AutoClosedAction(_model,
        autoClosedCharactersDecorations, autoClosedEnclosingDecorations));
  }

  void _executeEditOperation(EditOperationResult? opResult,
      TextModelEditSource editReason) {
    if (opResult == null) {
      return;
    }

    if (opResult.shouldPushStackElementBefore) {
      (_model as dynamic).pushStackElement();
    }

    final List<Selection>? result = CommandExecutor.executeCommands(
        _model, _cursors.getSelections(), opResult.commands, editReason);
    if (result != null) {
      _interpretCommandResult(result);

      final List<Range> autoClosedCharactersRanges = <Range>[];
      final List<Range> autoClosedEnclosingRanges = <Range>[];

      for (final Object? command in opResult.commands) {
        if (command is BaseTypeWithAutoClosingCommand) {
          final Range? enclosingRange = command.enclosingRange;
          final Range? closeCharacterRange = command.closeCharacterRange;
          if (enclosingRange != null && closeCharacterRange != null) {
            autoClosedCharactersRanges.add(closeCharacterRange);
            autoClosedEnclosingRanges.add(enclosingRange);
          }
        }
      }

      if (autoClosedCharactersRanges.isNotEmpty) {
        _pushAutoClosedAction(
            autoClosedCharactersRanges, autoClosedEnclosingRanges);
      }

      _prevEditOperationType = opResult.type;
    }

    if (opResult.shouldPushStackElementAfter) {
      (_model as dynamic).pushStackElement();
    }

    if (result != null && opResult.followUp != null) {
      _executeEditOperation(opResult.followUp!(getSelections()), editReason);
    }
  }

  void _interpretCommandResult(List<Selection>? cursorState) {
    if (cursorState == null || cursorState.isEmpty) {
      cursorState = _cursors.readSelectionFromMarkers();
    }

    _columnSelectData = null;
    _cursors.setSelections(cursorState);
    _cursors.normalize();
  }

  // ------------------------------------------------------------------------
  // ----- emitting events

  bool _emitStateChangedIfNecessary(
      ViewModelEventsCollector eventsCollector,
      String? source,
      int reason,
      CursorModelState? oldState,
      bool reachedMaxCursorCount) {
    final CursorModelState newState = CursorModelState.from(_model, this);
    if (newState.equals(oldState)) {
      return false;
    }

    final List<Selection> selections = _cursors.getSelections();
    final List<Selection> viewSelections = _cursors.getViewSelections();

    eventsCollector.emitViewEvent(
        ViewCursorStateChangedEvent(viewSelections, selections, reason));

    if (oldState == null ||
        oldState.cursorState.length != newState.cursorState.length ||
        newState.cursorState.asMap().entries.any((entry) =>
            !entry.value.modelState
                .equals(oldState.cursorState[entry.key].modelState))) {
      final List<Selection>? oldSelections = oldState == null
          ? null
          : oldState.cursorState.map((s) => s.modelState.selection).toList();
      final int oldModelVersionId = oldState == null ? 0 : oldState.modelVersionId;
      eventsCollector.emitOutgoingEvent(CursorStateChangedEvent(
          oldSelections,
          selections,
          oldModelVersionId,
          newState.modelVersionId,
          source ?? 'keyboard',
          reason,
          reachedMaxCursorCount));
    }

    return true;
  }

  // ------------------------------------------------------------------------
  // ----- handlers beyond this point

  List<List<int>>? _findAutoClosingPairs(List<Object?> edits) {
    if (edits.isEmpty) {
      return null;
    }

    final List<List<int>> indices = <List<int>>[];
    for (final Object? edit in edits) {
      final String? text = (edit as dynamic).text as String?;
      if (text == null || text.isEmpty || text.indexOf('\n') >= 0) {
        return null;
      }

      final RegExpMatch? m = RegExp(r'''([)\]}>'"`])([^)\]}>'"`]*)$''')
          .firstMatch(text);
      if (m == null) {
        return null;
      }
      final String closeChar = m.group(1)!;

      final List<dynamic>? autoClosingPairsCandidates =
          ((context.cursorConfig as dynamic).autoClosingPairs
                  .autoClosingPairsCloseSingleChar as Map<String, dynamic>?)
              ?[closeChar];
      if (autoClosingPairsCandidates == null ||
          autoClosingPairsCandidates.length != 1) {
        return null;
      }

      final String openChar = autoClosingPairsCandidates[0].open as String;
      final int closeCharIndex = text.length - m.group(2)!.length - 1;
      final int openCharIndex = text.lastIndexOf(openChar, closeCharIndex - 1);
      if (openCharIndex == -1) {
        return null;
      }

      indices.add(<int>[openCharIndex, closeCharIndex]);
    }

    return indices;
  }

  void executeEdits(
      ViewModelEventsCollector eventsCollector,
      String? source,
      List<Object?> edits,
      Object cursorStateComputer,
      TextModelEditSource reason) {
    List<List<int>>? autoClosingIndices;
    if (source == 'snippet' || source == 'suggest') {
      autoClosingIndices = _findAutoClosingPairs(edits);
    }

    if (autoClosingIndices != null) {
      (edits[0] as dynamic)._isTracked = true;
    }
    final List<Range> autoClosedCharactersRanges = <Range>[];
    final List<Range> autoClosedEnclosingRanges = <Range>[];
    final List? selectionsRaw = ((_model as dynamic).pushEditOperations(
            _cursors.getSelections(),
            edits,
            (List<Object?> undoEdits) {
          if (autoClosingIndices != null) {
            for (int i = 0; i < autoClosingIndices.length; i++) {
              final int openCharInnerIndex = autoClosingIndices[i][0];
              final int closeCharInnerIndex = autoClosingIndices[i][1];
              final Object? undoEdit = undoEdits[i];
              final int lineNumber =
                  ((undoEdit as dynamic).range as IRange).startLineNumber;
              final int startColumn =
                  ((undoEdit as dynamic).range as IRange).startColumn;
              final int openCharIndex = startColumn - 1 + openCharInnerIndex;
              final int closeCharIndex = startColumn - 1 + closeCharInnerIndex;

              autoClosedCharactersRanges.add(Range(
                  lineNumber, closeCharIndex + 1, lineNumber, closeCharIndex + 2));
              autoClosedEnclosingRanges.add(Range(
                  lineNumber, openCharIndex + 1, lineNumber, closeCharIndex + 2));
            }
          }
          final List<Selection>? selections =
              (cursorStateComputer as dynamic)(undoEdits) as List<Selection>?;
          if (selections != null) {
            _isHandling = true;
          }
          return selections;
        },
            null,
            reason) as List?);
    final List<Selection> selections =
        selectionsRaw == null ? <Selection>[] : selectionsRaw.cast<Selection>();
    if (selections.isNotEmpty) {
      _isHandling = false;
      setSelections(eventsCollector, source, selections, CursorChangeReason.NotSet);
    }
    if (autoClosedCharactersRanges.isNotEmpty) {
      _pushAutoClosedAction(
          autoClosedCharactersRanges, autoClosedEnclosingRanges);
    }
  }

  void _executeEdit(void Function() callback,
      ViewModelEventsCollector eventsCollector, String? source,
      [int cursorChangeReason = CursorChangeReason.NotSet]) {
    if ((context.cursorConfig as dynamic).readOnly as bool) {
      return;
    }

    final CursorModelState oldState = CursorModelState.from(_model, this);
    _cursors.stopTrackingSelections();
    _isHandling = true;

    try {
      _cursors.ensureValidState();
      callback();
    } catch (err) {
      onUnexpectedError(err);
    }

    _isHandling = false;
    _cursors.startTrackingSelections();
    _validateAutoClosedActions();
    if (_emitStateChangedIfNecessary(
        eventsCollector, source, cursorChangeReason, oldState, false)) {
      revealAll(eventsCollector, source, false, VerticalRevealType.Simple, true,
          ScrollType.Smooth);
    }
  }

  List<Range> getAutoClosedCharacters() =>
      AutoClosedAction.getAllAutoClosedCharacters(_autoClosedActions);

  void startComposition(ViewModelEventsCollector eventsCollector) {
    _compositionState = CompositionState(_model, getSelections());
  }

  void endComposition(ViewModelEventsCollector eventsCollector,
      [String? source]) {
    final TextModelEditSource reason = EditSources.cursor(kind: 'compositionEnd', detailedSource: source);

    final List<CompositionOutcome>? compositionOutcome = _compositionState
        ?.deduceOutcome(_model, getSelections());
    _compositionState = null;

    _executeEdit(() {
      if (source == 'keyboard') {
        _executeEditOperation(
            TypeOperations.compositionEndWithInterceptors(
                _prevEditOperationType,
                context.cursorConfig as CursorConfiguration,
                _model,
                compositionOutcome,
                getSelections(),
                getAutoClosedCharacters()),
            reason);
      }
    }, eventsCollector, source);
  }

  void type(ViewModelEventsCollector eventsCollector, String text,
      [String? source]) {
    final TextModelEditSource reason = EditSources.cursor(kind: 'type', detailedSource: source);

    _executeEdit(() {
      if (source == 'keyboard') {
        final int len = text.length;
        int offset = 0;
        while (offset < len) {
          final int charLength = strings.nextCharLength(text, offset);
          final String chr = text.substring(offset, offset + charLength);

          _executeEditOperation(
              TypeOperations.typeWithInterceptors(
                  _compositionState != null,
                  _prevEditOperationType,
                  context.cursorConfig as CursorConfiguration,
                  _asCommandModel(_model),
                  getSelections(),
                  getAutoClosedCharacters(),
                  chr),
              reason);

          offset += charLength;
        }
      } else {
        _executeEditOperation(
            TypeOperations.typeWithoutInterceptors(
                _prevEditOperationType,
                context.cursorConfig as CursorConfiguration,
                _model,
                getSelections(),
                text),
            reason);
      }
    }, eventsCollector, source);
  }

  void compositionType(
      ViewModelEventsCollector eventsCollector,
      String text,
      int replacePrevCharCnt,
      int replaceNextCharCnt,
      int positionDelta,
      [String? source]) {
    final TextModelEditSource reason = EditSources.cursor(kind: 'compositionType', detailedSource: source);

    if (text.isEmpty &&
        replacePrevCharCnt == 0 &&
        replaceNextCharCnt == 0) {
      if (positionDelta != 0) {
        final List<Selection> newSelections = getSelections().map((selection) {
          final Position position = selection.getPosition();
          return Selection(
              position.lineNumber,
              position.column + positionDelta,
              position.lineNumber,
              position.column + positionDelta);
        }).toList();
        setSelections(eventsCollector, source, newSelections,
            CursorChangeReason.NotSet);
      }
      return;
    }
    _executeEdit(() {
      _executeEditOperation(
          TypeOperations.compositionType(
              _prevEditOperationType,
              context.cursorConfig as CursorConfiguration,
              _model,
              getSelections(),
              text,
              replacePrevCharCnt,
              replaceNextCharCnt,
              positionDelta),
          reason);
    }, eventsCollector, source);
  }

  void paste(
      ViewModelEventsCollector eventsCollector,
      String text,
      bool pasteOnNewLine, [
      List<String>? multicursorText,
      String? source,
      bool isBlock = false]) {
    final TextModelEditSource reason = EditSources.cursor(kind: 'paste', detailedSource: source);

    _executeEdit(() {
      _executeEditOperation(
          TypeOperations.paste(
              context.cursorConfig as CursorConfiguration,
              _model as ICursorSimpleModel,
              getSelections(),
              text,
              pasteOnNewLine,
              multicursorText ?? <String>[],
              isBlock),
          reason);
    }, eventsCollector, source, CursorChangeReason.Paste);
  }

  void cut(ViewModelEventsCollector eventsCollector, [String? source]) {
    final TextModelEditSource reason = EditSources.cursor(kind: 'cut', detailedSource: source);
    _executeEdit(() {
      _executeEditOperation(
          DeleteOperations.cut(
              context.cursorConfig as CursorConfiguration,
              _model as ICursorSimpleModel,
              getSelections()),
          reason);
    }, eventsCollector, source);
  }

  void executeCommand(ViewModelEventsCollector eventsCollector, Object command,
      [String? source]) {
    final TextModelEditSource reason = EditSources.cursor(kind: 'executeCommand', detailedSource: source);

    _executeEdit(() {
      _cursors.killSecondaryCursors();

      _executeEditOperation(
          EditOperationResult(EditOperationType.Other, <Object?>[command],
              shouldPushStackElementBefore: false,
              shouldPushStackElementAfter: false),
          reason);
    }, eventsCollector, source);
  }

  void executeCommands(ViewModelEventsCollector eventsCollector,
      List<Object?> commands, [String? source]) {
    final TextModelEditSource reason = EditSources.cursor(kind: 'executeCommands', detailedSource: source);

    _executeEdit(() {
      _executeEditOperation(
          EditOperationResult(EditOperationType.Other, commands,
              shouldPushStackElementBefore: false,
              shouldPushStackElementAfter: false),
          reason);
    }, eventsCollector, source);
  }
}

/// A snapshot of the cursor and the model state.
class CursorModelState {
  CursorModelState.from(Object model, CursorsController cursor)
      : modelVersionId = (model as dynamic).getVersionId() as int,
        cursorState = cursor.getCursorStates();

  CursorModelState(this.modelVersionId, this.cursorState);

  final int modelVersionId;
  final List<CursorState> cursorState;

  bool equals(CursorModelState? other) {
    if (other == null) return false;
    if (modelVersionId != other.modelVersionId) return false;
    if (cursorState.length != other.cursorState.length) return false;
    for (int i = 0; i < cursorState.length; i++) {
      if (!cursorState[i].equals(other.cursorState[i])) return false;
    }
    return true;
  }
}

class AutoClosedAction {
  AutoClosedAction(this._model, this._autoClosedCharactersDecorations,
      this._autoClosedEnclosingDecorations);

  static List<Range> getAllAutoClosedCharacters(
      List<AutoClosedAction> autoClosedActions) {
    List<Range> autoClosedCharacters = <Range>[];
    for (final AutoClosedAction autoClosedAction in autoClosedActions) {
      autoClosedCharacters = autoClosedCharacters +
          autoClosedAction.getAutoClosedCharactersRanges();
    }
    return autoClosedCharacters;
  }

  final Object _model;
  List<String> _autoClosedCharactersDecorations;
  List<String> _autoClosedEnclosingDecorations;

  void dispose() {
    (_model as dynamic).changeDecorations((dynamic accessor) {
      _autoClosedCharactersDecorations =
          (accessor.deltaDecorations(_autoClosedCharactersDecorations, <Object>[])
                  as List)
              .cast<String>();
      _autoClosedEnclosingDecorations =
          (accessor.deltaDecorations(_autoClosedEnclosingDecorations, <Object>[])
                  as List)
              .cast<String>();
    });
  }

  List<Range> getAutoClosedCharactersRanges() {
    final List<Range> result = <Range>[];
    for (final String id in _autoClosedCharactersDecorations) {
      final Object? decorationRange =
          (_model as dynamic).getDecorationRange(id) as Object?;
      if (decorationRange != null) {
        result.add(decorationRange as Range);
      }
    }
    return result;
  }

  bool isValid(List<Range> selections) {
    final List<Range> enclosingRanges = <Range>[];
    for (final String id in _autoClosedEnclosingDecorations) {
      final Object? decorationRange =
          (_model as dynamic).getDecorationRange(id) as Object?;
      if (decorationRange != null) {
        final Range range = decorationRange as Range;
        enclosingRanges.add(range);
        if (range.startLineNumber != range.endLineNumber) {
          return false;
        }
      }
    }
    enclosingRanges.sort(Range.compareRangesUsingStarts);

    selections.sort(Range.compareRangesUsingStarts);

    for (int i = 0; i < selections.length; i++) {
      if (i >= enclosingRanges.length) return false;
      if (!enclosingRanges[i].strictContainsRange(selections[i])) return false;
    }

    return true;
  }
}

/// Minimal local contract for the erased `ICommand` used by CommandExecutor.
abstract class ICommandForExecutor {
  List<Object?> getEditOperations(Object model, IEditOperationBuilder builder);
  Selection computeCursorState(Object model, Object helper);
}

/// Command execution pipeline (source: `CommandExecutor`).
class CommandExecutor {
  static List<Selection>? executeCommands(Object model,
      List<Selection> selectionsBefore, List<Object?> commands,
      [TextModelEditSource? editReason]) {
    editReason ??= EditSources.unknown(name: 'executeCommands');
    final IExecContext ctx = IExecContext(
      model: model,
      selectionsBefore: selectionsBefore,
      trackedRanges: <String>[],
      trackedRangesDirection: <SelectionDirection>[],
    );

    final List<Selection>? result =
        _innerExecuteCommands(ctx, commands, editReason);

    for (final String trackedRange in ctx.trackedRanges) {
      (ctx.model as dynamic).setTrackedRange(
          trackedRange, null, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges);
    }

    return result;
  }

  static List<Selection>? _innerExecuteCommands(IExecContext ctx,
      List<Object?> commands, TextModelEditSource editReason) {
    if (_arrayIsEmpty(commands)) {
      return null;
    }

    final ICommandData commandsData = _getEditOperations(ctx, commands);
    if (commandsData.operations.isEmpty) {
      return null;
    }

    final List<Object?> rawOperations = commandsData.operations;

    final Map<String, bool> loserCursorsMap = _getLoserCursorMap(rawOperations);
    if (loserCursorsMap.containsKey('0')) {
      return null;
    }

    final List<Object?> filteredOperations = <Object?>[];
    for (final Object? rawOperation in rawOperations) {
      final int major = ((rawOperation as dynamic).identifier as dynamic).major as int;
      if (!loserCursorsMap.containsKey(major.toString())) {
        filteredOperations.add(rawOperation);
      }
    }

    if (commandsData.hadTrackedEditOperation && filteredOperations.isNotEmpty) {
      (filteredOperations[0] as IIdentifiedSingleEditOperation).isTracked = true;
    }
    List<Selection>? selectionsAfter =
        ((ctx.model as dynamic).pushEditOperations(
                    ctx.selectionsBefore,
                    filteredOperations,
                    (List<Object?> inverseEditOperations) {
                  final List<List<Object?>> groupedInverseEditOperations =
                      List<List<Object?>>.generate(
                          ctx.selectionsBefore.length, (_) => <Object?>[]);
                  for (final Object? op in inverseEditOperations) {
                    final Object? identifier = (op as dynamic).identifier;
                    if (identifier == null) continue;
                    groupedInverseEditOperations[
                            (identifier as dynamic).major as int]
                        .add(op);
                  }
                  int Function(Object?, Object?) minorBasedSorter =
                      (Object? a, Object? b) =>
                          ((a as dynamic).identifier as dynamic).minor -
                          ((b as dynamic).identifier as dynamic).minor;
                  final List<Selection> cursorSelections = <Selection>[];
                  for (int i = 0; i < ctx.selectionsBefore.length; i++) {
                    if (groupedInverseEditOperations[i].isNotEmpty) {
                      groupedInverseEditOperations[i].sort(minorBasedSorter);
                      cursorSelections.add(_computeCursorStateWith(
                          commands[i]!,
                          ctx.model,
                          _CursorStateComputerDataBridge(
                            ctx, groupedInverseEditOperations[i], i,
                          )));
                    } else {
                      cursorSelections.add(ctx.selectionsBefore[i]);
                    }
                  }
                  return cursorSelections;
                },
                    null,
                    editReason) as List?)
            ?.cast<Selection>();
    if (selectionsAfter == null) {
      selectionsAfter = ctx.selectionsBefore;
    }

    final List<int> losingCursors = <int>[];
    for (final String losingCursorIndex in loserCursorsMap.keys) {
      if (loserCursorsMap.containsKey(losingCursorIndex)) {
        losingCursors.add(int.parse(losingCursorIndex));
      }
    }

    losingCursors.sort((a, b) => b - a);

    for (final int losingCursor in losingCursors) {
      selectionsAfter.removeAt(losingCursor);
    }

    return selectionsAfter;
  }

  static bool _arrayIsEmpty(List<Object?> commands) {
    for (final Object? command in commands) {
      if (command != null) return false;
    }
    return true;
  }

  static ICommandData _getEditOperations(
      IExecContext ctx, List<Object?> commands) {
    List<Object?> operations = <Object?>[];
    bool hadTrackedEditOperation = false;

    for (int i = 0; i < commands.length; i++) {
      final Object? command = commands[i];
      if (command != null) {
        final ICommandData r = _getEditOperationsFromCommand(ctx, i, command);
        operations = operations + r.operations;
        hadTrackedEditOperation =
            hadTrackedEditOperation || r.hadTrackedEditOperation;
      }
    }
    return ICommandData(
        operations: operations,
        hadTrackedEditOperation: hadTrackedEditOperation);
  }

  static ICommandData _getEditOperationsFromCommand(
      IExecContext ctx, int majorIdentifier, Object command) {
    final List<Object?> operations = <Object?>[];
    int operationMinor = 0;

    void addEditOperation(IRange range, String? text,
        [bool forceMoveMarkers = false]) {
      if (Range.isEmptyStatic(range) && text == '') {
        return;
      }
      operations.add(IIdentifiedSingleEditOperation(
        range,
        identifier: _EditOperationIdentifier(majorIdentifier, operationMinor++),
        text: text,
        forceMoveMarkers: forceMoveMarkers,
        isAutoWhitespaceEdit: _tryGetInsertsAutoWhitespace(command),
      ));
    }

    bool hadTrackedEditOperation = false;
    void addTrackedEditOperation(IRange selection, String? text,
        [bool? forceMoveMarkers]) {
      hadTrackedEditOperation = true;
      addEditOperation(selection, text, forceMoveMarkers ?? false);
    }

    String trackSelection(ISelection _selection,
        [bool? trackPreviousOnEmpty]) {
      final Selection selection = Selection.liftSelection(_selection);
      late final int stickiness;
      if (selection.isEmpty()) {
        if (trackPreviousOnEmpty != null) {
          stickiness = trackPreviousOnEmpty
              ? TrackedRangeStickiness.GrowsOnlyWhenTypingBefore
              : TrackedRangeStickiness.GrowsOnlyWhenTypingAfter;
        } else {
          final int maxLineColumn =
              (ctx.model as dynamic).getLineMaxColumn(selection.startLineNumber);
          if (selection.startColumn == maxLineColumn) {
            stickiness = TrackedRangeStickiness.GrowsOnlyWhenTypingBefore;
          } else {
            stickiness = TrackedRangeStickiness.GrowsOnlyWhenTypingAfter;
          }
        }
      } else {
        stickiness = TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges;
      }

      final int l = ctx.trackedRanges.length;
      final String id = (ctx.model as dynamic).setTrackedRange(
          null, selection, stickiness) as String;
      ctx.trackedRanges.add(id);
      ctx.trackedRangesDirection.add(selection.getDirection());
      return l.toString();
    }

    final IEditOperationBuilder editOperationBuilder = _EditOperationBuilderBridge(
      addEditOperation,
      addTrackedEditOperation,
      trackSelection,
    );

    try {
      (command as dynamic).getEditOperations(ctx.model, editOperationBuilder);
    } on TypeError {
      // Erased-upstream adaptation: `ICommand.getEditOperations` is nominal in
      // Dart (`ITextModelForCommand`), while the source's `ITextModel` satisfies
      // it structurally; retry with the bridge.
      try {
        (command as dynamic)
            .getEditOperations(_CommandModel(ctx.model), editOperationBuilder);
      } catch (e) {
        onUnexpectedError(e);
        return ICommandData(
            operations: <Object?>[], hadTrackedEditOperation: false);
      }
    } catch (e) {
      onUnexpectedError(e);
      return ICommandData(
          operations: <Object?>[], hadTrackedEditOperation: false);
    }

    return ICommandData(
        operations: operations,
        hadTrackedEditOperation: hadTrackedEditOperation);
  }

  /// Bridge used by the port verification test (source member is private).
  static Map<String, bool> getLoserCursorMapForTest(List<Object?> operations) =>
      _getLoserCursorMap(operations);

  /// Bridge used by the port verification test (source member is private).
  static bool arrayIsEmptyForTest(List<Object?> commands) =>
      _arrayIsEmpty(commands);

  static Map<String, bool> _getLoserCursorMap(List<Object?> operations) {
    operations = operations.toList();

    operations.sort((Object? a, Object? b) =>
        -(Range.compareRangesUsingEnds(
            ((a as dynamic).range as IRange), ((b as dynamic).range as IRange))));

    final Map<String, bool> loserCursorsMap = <String, bool>{};

    for (int i = 1; i < operations.length; i++) {
      final Object? previousOp = operations[i - 1];
      final Object? currentOp = operations[i];

      if (Range.getStartPositionStatic((previousOp as dynamic).range as IRange)
          .isBefore(
              Range.getEndPositionStatic((currentOp as dynamic).range as IRange))) {
        late final int loserMajor;
        final int previousMajor =
            ((previousOp as dynamic).identifier as dynamic).major as int;
        final int currentMajor =
            ((currentOp as dynamic).identifier as dynamic).major as int;
        loserMajor = previousMajor > currentMajor ? previousMajor : currentMajor;

        loserCursorsMap[loserMajor.toString()] = true;

        for (int j = 0; j < operations.length; j++) {
          final int major =
              (((operations[j] as dynamic).identifier as dynamic).major) as int;
          if (major == loserMajor) {
            operations.removeAt(j);
            if (j < i) i--;
            j--;
          }
        }

        if (i > 0) i--;
      }
    }

    return loserCursorsMap;
  }
}

/// Bridge implementing the source's inline `IEditOperationBuilder` literal.
class _EditOperationBuilderBridge implements IEditOperationBuilder {
  _EditOperationBuilderBridge(
    this._add,
    this._addTracked,
    this._track,
  );

  final void Function(IRange, String?, [bool]) _add;
  final void Function(IRange, String?, [bool?]) _addTracked;
  final String Function(ISelection, [bool?]) _track;

  @override
  void addEditOperation(IRange range, String? text, [bool? forceMoveMarkers]) =>
      _add(range, text, forceMoveMarkers ?? false);

  @override
  void addTrackedEditOperation(IRange range, String? text,
          [bool? forceMoveMarkers]) =>
      _addTracked(range, text, forceMoveMarkers);

  @override
  String trackSelection(Selection selection, [bool? trackPreviousOnEmpty]) =>
      _track(selection, trackPreviousOnEmpty);
}

/// Bridge implementing the source's inline `ICursorStateComputerData` literal.
class _CursorStateComputerDataBridge implements ICursorStateComputerData {
  _CursorStateComputerDataBridge(
    this.ctx,
    this.operations,
    this.index,
  );

  final IExecContext ctx;
  final List<Object?> operations;
  final int index;

  List<Object?> getInverseEditOperations() => operations;

  Selection getTrackedSelection(String id) {
    final int idx = int.parse(id);
    final Range range =
        (ctx.model as dynamic).getTrackedRange(ctx.trackedRanges[idx]) as Range;
    if (ctx.trackedRangesDirection[idx] == SelectionDirection.LTR) {
      return Selection(
          range.startLineNumber,
          range.startColumn,
          range.endLineNumber,
          range.endColumn);
    }
    return Selection(
        range.endLineNumber,
        range.endColumn,
        range.startLineNumber,
        range.startColumn);
  }
}

class CompositionLineState {
  CompositionLineState(
    this.text,
    this.lineNumber,
    this.startSelectionOffset,
    this.endSelectionOffset,
  );

  final String text;
  final int lineNumber;
  final int startSelectionOffset;
  final int endSelectionOffset;
}

class CompositionState {
  CompositionState(Object textModel, List<Selection> selections)
      : _original = _capture(textModel, selections);

  final List<CompositionLineState>? _original;

  static List<CompositionLineState>? _capture(
      Object textModel, List<Selection> selections) {
    final List<CompositionLineState> result = <CompositionLineState>[];
    for (final Selection selection in selections) {
      if (selection.startLineNumber != selection.endLineNumber) {
        return null;
      }
      final int lineNumber = selection.startLineNumber;
      result.add(CompositionLineState(
        (textModel as dynamic).getLineContent(lineNumber) as String,
        lineNumber,
        selection.startColumn - 1,
        selection.endColumn - 1,
      ));
    }
    return result;
  }

  /// Returns the inserted text during this composition. Returns `null` when
  /// the composition resulted in existing text being changed.
  List<CompositionOutcome>? deduceOutcome(
      Object textModel, List<Selection> selections) {
    final List<CompositionLineState>? original = _original;
    if (original == null) return null;
    final List<CompositionLineState>? current = _capture(textModel, selections);
    if (current == null) return null;
    if (original.length != current.length) return null;
    final List<CompositionOutcome> result = <CompositionOutcome>[];
    for (int i = 0; i < original.length; i++) {
      result.add(_deduceOutcome(original[i], current[i]));
    }
    return result;
  }

  static CompositionOutcome _deduceOutcome(
      CompositionLineState original, CompositionLineState current) {
    final int commonPrefix = _minI3(
      original.startSelectionOffset,
      current.startSelectionOffset,
      strings.commonPrefixLength(original.text, current.text),
    );
    final int commonSuffix = _minI3(
      original.text.length - original.endSelectionOffset,
      current.text.length - current.endSelectionOffset,
      strings.commonSuffixLength(original.text, current.text),
    );
    final String deletedText = original.text.substring(
        commonPrefix, original.text.length - commonSuffix);
    final int insertedTextStartOffset = commonPrefix;
    final int insertedTextEndOffset = current.text.length - commonSuffix;
    final String insertedText = current.text.substring(
        insertedTextStartOffset, insertedTextEndOffset);
    final Range insertedTextRange = Range(
        current.lineNumber,
        insertedTextStartOffset + 1,
        current.lineNumber,
        insertedTextEndOffset + 1);
    return CompositionOutcome(
      deletedText,
      original.startSelectionOffset - commonPrefix,
      original.endSelectionOffset - commonPrefix,
      insertedText,
      current.startSelectionOffset - commonPrefix,
      current.endSelectionOffset - commonPrefix,
      insertedTextRange,
    );
  }

  static int _minI3(int a, int b, int c) =>
      a < b ? (a < c ? a : c) : (b < c ? b : c);
}

/// Erased-upstream adaptation: `ITextModel` structurally satisfies
/// `ITextModelForCommand` upstream; Dart's nominal interface rejects the real
/// model, so command/cursor helpers receive this bridge.
Object _asCommandModel(Object model) =>
    model is ITextModelForCommand ? model : _CommandModel(model);

/// Erased-upstream adaptation: the source's `ITextModel` structurally
/// satisfies `ICommand`'s `ITextModelForCommand` / `ICursorSimpleModel`
/// parameters, but Dart's nominal interfaces reject the real `TextModel`.
/// `_getEditOperationsFromCommand` / `_computeCursorStateWith` retry with this
/// forwarding bridge only when the nominal check fails.
class _CommandModel
    implements
        ITextModelForCommand,
        ICursorSimpleModel,
        ITextModelForAutoIndent,
        IVirtualModel,
        ITextModelForIndentationProcessor,
        ITextModelForIndentation {  _CommandModel(this._model);

  final Object _model;

  @override
  int getLineCount() => (_model as dynamic).getLineCount() as int;

  @override
  String getLineContent(int lineNumber) =>
      (_model as dynamic).getLineContent(lineNumber) as String;

  @override
  int getLineMaxColumn(int lineNumber) =>
      (_model as dynamic).getLineMaxColumn(lineNumber) as int;

  @override
  int getLineMinColumn(int lineNumber) =>
      (_model as dynamic).getLineMinColumn(lineNumber) as int;

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) =>
      (_model as dynamic).getLineFirstNonWhitespaceColumn(lineNumber) as int;

  @override
  int getLineLastNonWhitespaceColumn(int lineNumber) =>
      (_model as dynamic).getLineLastNonWhitespaceColumn(lineNumber) as int;

  @override
  int getLineIndentColumn(int lineNumber) =>
      (_model as dynamic).getLineIndentColumn(lineNumber) as int;

  int getLineLength(int lineNumber) =>
      (_model as dynamic).getLineLength(lineNumber) as int;

  @override
  Position normalizePosition(Position position, int affinity) =>
      (_model as dynamic).normalizePosition(position, affinity) as Position;

  @override
  String getEOL() => (_model as dynamic).getEOL() as String;

  @override
  String getValueInRange(IRange range) =>
      (_model as dynamic).getValueInRange(range) as String;

  @override
  ITokenizationForCommand get tokenization =>
      _CommandTokenization((_model as dynamic).tokenization as Object);

  String getLanguageId() => (_model as dynamic).getLanguageId() as String;

  String getLanguageIdAtPosition(int lineNumber, int column) =>
      (_model as dynamic).getLanguageIdAtPosition(lineNumber, column) as String;
}

class _CommandTokenization
    implements ITokenizationForCommand, ITokenizationForIndentation {
  _CommandTokenization(this._inner);

  final Object _inner;

  @override
  bool hasAccurateTokensForLine(int lineNumber) =>
      (_inner as dynamic).hasAccurateTokensForLine(lineNumber) as bool;

  @override
  _TwinLineTokens getLineTokens(int lineNumber) => _TwinLineTokens.fromReal(
      (_inner as dynamic).getLineTokens(lineNumber) as LineTokens);

  bool isCheapToTokenize(int lineNumber) =>
      (_inner as dynamic).isCheapToTokenize(lineNumber) as bool;

  @override
  void forceTokenization(int lineNumber) =>
      (_inner as dynamic).forceTokenization(lineNumber);

  String getLanguageId() => (_inner as dynamic).getLanguageId() as String;
}

/// A real [LineTokens] rebuilt as a nominal [ILineTokensForCommand] too, so
/// the single tokenization bridge can serve both erased contracts.
class _TwinLineTokens extends LineTokens implements ILineTokensForCommand {
  _TwinLineTokens(
      Uint32List tokens, String text, ILanguageIdCodec decoder)
      : super(tokens, text, decoder);

  factory _TwinLineTokens.fromReal(LineTokens real) {
    final List<int> data = <int>[];
    real.forEach((int i) {
      data.add(real.getEndOffset(i));
      data.add(real.getMetadata(i));
    });
    return _TwinLineTokens(
        Uint32List.fromList(data), real.getLineContent(), real.languageIdCodec);
  }
}

Selection _computeCursorStateWith(
    Object command, Object model, Object helper) {
  try {
    return (command as dynamic).computeCursorState(model, helper) as Selection;
  } on TypeError {
    return (command as dynamic).computeCursorState(
        _CommandModel(model), helper) as Selection;
  }
}

/// `ICommand.insertsAutoWhitespace?: boolean` is optional upstream; Dart
/// commands such as ShiftCommand simply do not declare it.
bool? _tryGetInsertsAutoWhitespace(Object command) {
  try {
    return (command as dynamic).insertsAutoWhitespace as bool?;
  } on NoSuchMethodError {
    return null;
  }
}

/// 1:1: the erased `ICommand` operation identifier literal `{major, minor}`.
class _EditOperationIdentifier {
  _EditOperationIdentifier(this.major, this.minor);
  final int major;
  final int minor;
}
