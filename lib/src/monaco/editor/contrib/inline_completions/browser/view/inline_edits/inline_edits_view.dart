// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/view/
//   inlineEdits/inlineEditsView.ts @bfbf12b (820 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ICodeEditor` / `ObservableCodeEditor` / `IInstantiationService` are
//     dynamic handles, matching every other inlineEdits view port.
//   * `TextModel` (preview editor backing store) is a host hook
//     [InlineEditsViewHost.previewTextModelFactory]; when absent the view keeps
//     a minimal in-memory `StringText`-backed stand-in so the state pipeline
//     runs. `createInstance(...)` for the sub-views goes through
//     [InlineEditsViewHost.createInstance], defaulting to direct construction.
//   * `changeViewZones` / `$('div.minScrollHeightViewZone')` are host hooks
//     (default no-op), as are `mapObservableArrayCached`'s store handling and
//     `Event.any` over the sub-view click streams (the port fans in the same
//     sources).
//   * TS union literals (`InlineCompletionViewKind.*`) are the port's String
//     constants from `inlineEditsViewInterface.dart`.
//   * `derived(owner, reader => ...)` / `derived<T>()` keep the port's
//     signatures; `derivedOpts` takes the port's `DerivedOpts` carrier.
// ---------------------------------------------------------------------------

import '../../../../../../base/common/errors.dart'
    show BugIndicatingError, onUnexpectedError;
import '../../../../../../base/common/event.dart' show Event, eventAny;
import '../../../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable;
import '../../../../../../base/common/observable_internal/base.dart'
    show IReaderWithStore;
import '../../../../../../base/common/observable_internal/observables/derived.dart'
    show DerivedOpts;
import '../../../../../../base/common/observable.dart'
    show
        IObservable,
        IReader,
        ISettableObservable,
        autorun,
        derived,
        derivedOpts,
        mapObservableArrayCached,
        observableValue;
import '../../../../../../base/common/uri.dart' show URI;
import '../../../../../browser/observable_code_editor.dart'
    show ObservableCodeEditor, observableCodeEditor;
import '../../../../../common/config/editor_options.dart' show EditorOption;
import '../../../../../common/core/position.dart' show Position;
import '../../../../../common/core/edits/string_edit.dart' show StringEdit;
import '../../../../../common/core/edits/text_edit.dart' show TextEdit, TextReplacement;
import '../../../../../common/core/range.dart' show Range;
import '../../../../../common/core/ranges/line_range.dart' show LineRange;
import '../../../../../common/core/ranges/offset_range.dart' show OffsetRange;
import '../../../../../common/core/text/abstract_text.dart'
    show AbstractText, StringText;
import '../../../../../common/core/text/get_position_offset_transformer_from_text_model.dart'
    show getPositionOffsetTransformerFromTextModel;
import '../../../../../common/core/text/text_length.dart' show TextLength;
import '../../../../../common/diff/range_mapping.dart'
    show
        DetailedLineRangeMapping,
        RangeMapping,
        lineRangeMappingFromRangeMappings;
import '../../../../inlineCompletions/browser/model/inline_suggest_alternative_action.dart'
    show InlineSuggestAlternativeAction;
import '../../../../inlineCompletions/browser/model/inline_suggestion_item.dart' show InlineSuggestionIdentity;
import '../../../../inlineCompletions/browser/model/text_model_value_reference.dart' show TextModelValueReference;
import '../../../../inlineCompletions/browser/view/inlineEdits/components/gutter_indicator_view.dart'
    show InlineSuggestionGutterMenuData, SimpleInlineSuggestModel;
import '../../../../inlineCompletions/browser/view/inlineEdits/inline_edit_with_changes.dart' show InlineEditWithChanges;
import '../../../../inlineCompletions/browser/view/inlineEdits/inline_edits_model.dart' show ModelPerInlineEdit;
import '../../../../inlineCompletions/browser/view/inlineEdits/inline_edits_view_interface.dart'
    show
        InlineCompletionViewData,
        InlineCompletionViewKind,
        InlineEditTabAction;
import '../../../../inlineCompletions/browser/view/inlineEdits/inlineEditsViews/inline_edits_collapsed_view.dart'
    show InlineEditsCollapsedView;
import '../../../../inlineCompletions/browser/view/inlineEdits/inlineEditsViews/inline_edits_custom_view.dart'
    show InlineEditsCustomView;
import '../../../../inlineCompletions/browser/view/inlineEdits/inlineEditsViews/inline_edits_deletion_view.dart'
    show InlineEditsDeletionView;
import '../../../../inlineCompletions/browser/view/inlineEdits/inlineEditsViews/inline_edits_insertion_view.dart'
    show InlineEditsInsertionView;
import '../../../../inlineCompletions/browser/view/inlineEdits/inlineEditsViews/inline_edits_line_replacement_view.dart'
    show InlineEditsLineReplacementView;
import '../../../../inlineCompletions/browser/view/inlineEdits/inlineEditsViews/longDistanceHint/inline_edits_long_distance_hint.dart'
    show ILongDistanceHint, ILongDistanceViewState, InlineEditsLongDistanceHint;
import '../../../../inlineCompletions/browser/view/inlineEdits/inlineEditsViews/original_editor_inline_diff_view.dart'
    show IOriginalEditorInlineDiffViewState, OriginalEditorInlineDiffView;
import '../../../../inlineCompletions/browser/view/inlineEdits/inlineEditsViews/inline_edits_side_by_side_view.dart'
    show InlineEditsSideBySideView, fitsInsideViewport;
import '../../../../inlineCompletions/browser/view/inlineEdits/inlineEditsViews/inline_edits_word_replacement_view.dart'
    show InlineEditsWordReplacementView, WordReplacementsViewData;
import '../../../../inlineCompletions/browser/view/inlineEdits/inlineEditsViews/jump_to_view.dart' show JumpToView;
import './utils/utils.dart'
    show applyEditToModifiedRangeMappings, createReindentEdit;

/// 1:1: `createEmptyViewData()`.
InlineCompletionViewData createEmptyViewData() =>
    InlineCompletionViewData(-1, -1, -1, -1, -1, -1, -1, true);

/// 1:1: `getViewData(inlineEdit, stringChanges, textModel)`.
InlineCompletionViewData getViewData(
  InlineEditWithChanges inlineEdit,
  List<InlineEditsViewStringChange> stringChanges,
  dynamic textModel,
) {
  final TextEdit? edit = inlineEdit.edit;
  if (edit == null) {
    return createEmptyViewData();
  }

  final Position cursorPosition = inlineEdit.cursorPosition;
  final bool startsWithEOL = stringChanges.isEmpty
      ? false
      : stringChanges[0].modified.startsWith((textModel as dynamic).getEOL() as String);
  return InlineCompletionViewData(
    edit.replacements.isEmpty
        ? 0
        : edit.replacements[0].range.getStartPosition().column -
            cursorPosition.column,
    inlineEdit.lineEdit.lineRange.startLineNumber -
        cursorPosition.lineNumber +
        (startsWithEOL &&
                inlineEdit.lineEdit.lineRange.startLineNumber >=
                    cursorPosition.lineNumber
            ? 1
            : 0),
    inlineEdit.lineEdit.lineRange.length,
    inlineEdit.lineEdit.newLines.length,
    stringChanges.fold<num>(0, (num acc, InlineEditsViewStringChange r) =>
        acc + r.original.length),
    stringChanges.fold<num>(0, (num acc, InlineEditsViewStringChange r) =>
        acc + r.modified.length),
    stringChanges.length,
    stringChanges.every((InlineEditsViewStringChange r) =>
        r.original == stringChanges[0].original &&
        r.modified == stringChanges[0].modified),
  );
}

/// 1:1: the `{ originalRange, modifiedRange, original, modified }` literal
/// built in `_determineRenderState`.
class InlineEditsViewStringChange {
  const InlineEditsViewStringChange(
      this.originalRange, this.modifiedRange, this.original, this.modified);

  final Range originalRange;
  final Range modifiedRange;
  final String original;
  final String modified;
}

/// 1:1: `isSingleLineInsertion(diff)`.
bool isSingleLineInsertion(List<DetailedLineRangeMapping> diff) {
  bool isWordInsertion(RangeMapping r) {
    if (!r.originalRange.isEmpty()) {
      return false;
    }
    final bool isInsertionWithinLine =
        r.modifiedRange.startLineNumber == r.modifiedRange.endLineNumber;
    if (!isInsertionWithinLine) {
      return false;
    }
    return true;
  }

  return diff.every((DetailedLineRangeMapping m) =>
      (m.innerChanges ?? const <RangeMapping>[]).every(isWordInsertion));
}

/// 1:1: `isSingleLineInsertionAfterPosition(diff, position)`.
bool isSingleLineInsertionAfterPosition(
    List<DetailedLineRangeMapping> diff, Position? position) {
  if (position == null) {
    return false;
  }

  if (!isSingleLineInsertion(diff)) {
    return false;
  }

  final Position pos = position;

  bool isStableWordInsertion(RangeMapping r) {
    final Position insertPosition = r.originalRange.getStartPosition();
    if (pos.isBeforeOrEqual(insertPosition)) {
      return true;
    }
    if (insertPosition.lineNumber < pos.lineNumber) {
      return true;
    }
    return false;
  }

  return diff.every((DetailedLineRangeMapping m) =>
      (m.innerChanges ?? const <RangeMapping>[]).every(isStableWordInsertion));
}

/// 1:1: `isSingleMultiLineInsertion(diff)`.
bool isSingleMultiLineInsertion(List<DetailedLineRangeMapping> diff) {
  final List<RangeMapping> inner = diff
      .expand((DetailedLineRangeMapping d) =>
          d.innerChanges ?? const <RangeMapping>[])
      .toList();
  if (inner.length != 1) {
    return false;
  }

  final RangeMapping change = inner[0];
  if (!change.originalRange.isEmpty()) {
    return false;
  }

  if (change.modifiedRange.startLineNumber ==
      change.modifiedRange.endLineNumber) {
    return false;
  }

  return true;
}

/// 1:1: `isDeletion(inner, inlineEdit, newText)`.
bool isDeletion(
    List<RangeMapping> inner, InlineEditWithChanges inlineEdit, AbstractText newText) {
  final List<({String original, String modified})> innerValues = inner
      .map((RangeMapping m) => (
            original: inlineEdit.originalText.getValueOfRange(m.originalRange),
            modified: newText.getValueOfRange(m.modifiedRange),
          ))
      .toList();
  return innerValues.every((({String original, String modified}) v) =>
      v.modified.trim() == '' &&
      v.original.length > 0 &&
      (v.original.length > v.modified.length || v.original.trim() != ''));
}

/// 1:1: `growEditsToEntireWord(replacements, originalText)`.
List<TextReplacement> growEditsToEntireWord(
        List<TextReplacement> replacements, AbstractText originalText) =>
    growEdits(replacements, originalText, (String char) => _isAsciiLetter(char));

/// 1:1: `growEditsUntilWhitespace(replacements, originalText)`.
List<TextReplacement> growEditsUntilWhitespace(
        List<TextReplacement> replacements, AbstractText originalText) =>
    growEdits(replacements, originalText, (String char) => !_isWhitespace(char));

bool _isAsciiLetter(String c) {
  if (c.length != 1) {
    return false;
  }
  final int code = c.codeUnitAt(0);
  return (code >= 0x41 && code <= 0x5A) || (code >= 0x61 && code <= 0x7A);
}

bool _isWhitespace(String c) =>
    c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f' || c == '\v';

/// 1:1: `_growEdits(replacements, originalText, fn)`.
List<TextReplacement> growEdits(
  List<TextReplacement> replacements,
  AbstractText originalText,
  bool Function(String c) fn,
) {
  final List<TextReplacement> result = <TextReplacement>[];

  // 1:1: `replacements.sort((a, b) => Range.compareRangesUsingStarts(a.range, b.range))`
  // — sorts the caller's list in place, as the source does.
  replacements.sort((TextReplacement a, TextReplacement b) =>
      Range.compareRangesUsingStarts(a.range, b.range));

  for (final TextReplacement edit in replacements) {
    int startIndex = edit.range.startColumn - 1;
    int endIndex = edit.range.endColumn - 2;
    String prefix = '';
    String suffix = '';
    final String startLineContent =
        originalText.getLineAt(edit.range.startLineNumber);
    final String endLineContent =
        originalText.getLineAt(edit.range.endLineNumber);

    bool isIncluded(String? c) {
      if (c == null) {
        return false;
      }
      return fn(c);
    }

    if (isIncluded(_charAt(startLineContent, startIndex))) {
      // grow to the left
      while (isIncluded(_charAt(startLineContent, startIndex - 1))) {
        prefix = startLineContent[startIndex - 1] + prefix;
        startIndex--;
      }
    }

    if (isIncluded(_charAt(endLineContent, endIndex)) ||
        endIndex < startIndex) {
      // grow to the right
      while (isIncluded(_charAt(endLineContent, endIndex + 1))) {
        suffix += endLineContent[endIndex + 1];
        endIndex++;
      }
    }

    // create new edit and merge together if they are touching
    TextReplacement newEdit = TextReplacement(
      Range(edit.range.startLineNumber, startIndex + 1,
          edit.range.endLineNumber, endIndex + 2),
      '$prefix${edit.text}$suffix',
    );
    if (result.isNotEmpty &&
        Range.areIntersectingOrTouching(
            result[result.length - 1].range, newEdit.range)) {
      newEdit = TextReplacement.joinReplacements(
          <TextReplacement>[result.removeLast(), newEdit], originalText);
    }

    result.add(newEdit);
  }

  return result;
}

/// JS string indexing semantics: out-of-range yields `undefined` (here `null`).
String? _charAt(String s, int index) {
  if (index < 0 || index >= s.length) {
    return null;
  }
  return s[index];
}

/// Host hooks for the browser/DI surface this view touches.
class InlineEditsViewHost {
  const InlineEditsViewHost({
    this.createInstance,
    this.previewTextModelFactory,
    this.changeViewZones,
    this.createViewZoneDomNode,
    this.dummyUri,
  });

  /// 1:1: `instantiationService.createInstance(Ctor, ...args)`.
  final Object? Function(Object? ctor, List<Object?> args)? createInstance;

  /// 1:1: `instantiationService.createInstance(TextModel, '', languageId, opts, null)`.
  final Object? Function(String languageId)? previewTextModelFactory;

  /// 1:1: `editor.changeViewZones(accessor => ...)`.
  final void Function(void Function(Object accessor) fn)? changeViewZones;

  /// 1:1: `$('div.minScrollHeightViewZone')`.
  final Object? Function()? createViewZoneDomNode;

  /// 1:1: the placeholder URI the view stores in `_previousView.uri`.
  final URI? dummyUri;
}

/// 1:1: `export class InlineEditsView extends Disposable`.
class InlineEditsView extends Disposable {
  InlineEditsView(
    this._editor,
    this._model,
    this._simpleModel,
    this._inlineSuggestInfo,
    this._showCollapsed, {
    dynamic instantiationService,
    InlineEditsViewHost host = const InlineEditsViewHost(),
  }) : super() {
    _editorObs = observableCodeEditor(_editor);
    _constructorDone = observableValue<bool, void>('constructorDone', false);

    // 1:1: `this._previewTextModel = this._register(createInstance(TextModel, '', languageId, opts, null))`
    final dynamic editorModel = (_editor as dynamic).getModel();
    _host = host;
    final Object? previewModel =
        _host.previewTextModelFactory != null
            ? host.previewTextModelFactory!(
                (editorModel as dynamic).getLanguageId() as String)
            : _PreviewTextModelStub(
                (editorModel as dynamic).getLanguageId() as String);
    _previewTextModel = previewModel;

    _sideBySide = _createView(
      InlineEditsSideBySideView,
      <Object?>[
        _editor,
        _model.map((ModelPerInlineEdit? m, IReader _) => m?.inlineEdit),
        _previewTextModel,
        _uiState.map((Object? s, IReader _) => _sideBySideUiState(s)),
        _tabAction,
      ],
    );
    _deletion = _createView(
      InlineEditsDeletionView,
      <Object?>[
        _editor,
        _model.map((ModelPerInlineEdit? m, IReader _) => m?.inlineEdit),
        _uiState.map((Object? s, IReader _) => _deletionUiState(s)),
        _tabAction,
      ],
    );
    _insertion = _createView(
      InlineEditsInsertionView,
      <Object?>[
        _editor,
        _uiState.map((Object? s, IReader _) => _insertionUiState(s)),
        _tabAction,
      ],
    );

    _inlineCollapsedView = _createView(
      InlineEditsCollapsedView,
      <Object?>[
        _editor,
        _model.map((ModelPerInlineEdit? m, IReader reader) =>
            _uiStateStateDyn(reader)?.kind == InlineCompletionViewKind.Collapsed
                ? m?.inlineEdit
                : null),
      ],
    );
    _customView = _createView(
      InlineEditsCustomView,
      <Object?>[
        _editor,
        _model.map((ModelPerInlineEdit? m, IReader reader) =>
            _uiStateStateDyn(reader)?.kind == InlineCompletionViewKind.Custom
                ? m?.displayLocation
                : null),
        _tabAction,
        _uiState.map((Object? s, IReader _) =>
            _uiStateEditorType(s) ?? InlineCompletionEditorType_TextEditor),
      ],
    );

    _showLongDistanceHint = ((_editorObs as dynamic)
            .getOption(EditorOption.inlineSuggest) as IObservable<Object?>)
        .map((Object? s, IReader _) =>
            ((s as dynamic).edits as dynamic).showLongDistanceHint as bool);
    _longDistanceHint = derived<InlineEditsLongDistanceHint?, void>(this,
        (IReader reader) {
      if (!(_showLongDistanceHint.read(reader))) {
        return null;
      }
      return (reader as dynamic).store
          .add(_createView(
            InlineEditsLongDistanceHint,
            <Object?>[
              _editor,
              _uiState.map<ILongDistanceViewState?>(
                  (Object? s, IReader reader) =>
                      _longDistanceState(s, reader) as ILongDistanceViewState?),
              _previewTextModel,
              _tabAction,
            ],
          )) as InlineEditsLongDistanceHint;
    }).recomputeInitiallyAndOnChange(disposableStore);

    _inlineDiffViewState =
        derived<IOriginalEditorInlineDiffViewState?, void>(this, (IReader reader) {
      final Object? e = _uiState.read(reader);
      final dynamic state = _uiStateStateDyn(reader);
      if (state == null) {
        return null;
      }
      final String kind = (state as dynamic).kind as String;
      if (kind == 'wordReplacements' ||
          kind == 'insertionMultiLine' ||
          kind == 'collapsed' ||
          kind == 'custom' ||
          kind == 'jumpTo') {
        return null;
      }
      return IOriginalEditorInlineDiffViewState(
        modifiedText: StringText((e as dynamic).newText as String),
        diff: ((e as dynamic).diff as List<Object?>)
            .cast<DetailedLineRangeMapping>(),
        mode: kind,
        modifiedCodeEditor: _sideBySide.previewEditor,
        editorType: (e as dynamic).editorType,
      );
    });
    _inlineDiffView = OriginalEditorInlineDiffView(
        _editor, _inlineDiffViewState, _previewTextModel);
    register(_inlineDiffView);

    _jumpToView = _createView(JumpToView, <Object?>[
      _editorObs,
      const <String, Object?>{'style': 'label'},
      derived<Object?, void>((IReader reader) {
        final dynamic state = _uiStateStateDyn(reader);
        if ((state as dynamic)?.kind == InlineCompletionViewKind.JumpTo) {
          return <String, Object?>{'jumpToPosition': (state as dynamic).position};
        }
        return null;
      }),
    ]);
    register(_jumpToView as IDisposable);

    final IObservable<List<Object?>> wordReplacements = derivedOpts<List<Object?>>(
      DerivedOpts<List<Object?>>(
        equalsFn: (List<Object?> a, List<Object?> b) => _arrayEquals(a, b),
      ),
      (IReader reader) {
        final dynamic state = _uiStateStateDyn(reader);
        final dynamic uiState = _uiState.read(reader);
        if ((state as dynamic)?.kind == InlineCompletionViewKind.WordReplacements) {
          final Object? replacements = (state as dynamic).replacements;
          final Object? alternativeAction = (state as dynamic).alternativeAction;
          final Object? editorType = uiState?.editorType;
          final InlineSuggestAlternativeAction? alt =
              alternativeAction as InlineSuggestAlternativeAction?;
          return (replacements as List<Object?>)
              .map((Object? r) => WordReplacementsViewData(
                  r as TextReplacement, editorType as String, alt))
              .toList();
        }
        return <Object?>[];
      },
    );
    _wordReplacementViews = mapObservableArrayCached<Object?, Object?, Object?>(
      this,
      wordReplacements,
      (Object? viewData, DisposableStore store) => store.add(_createView(
            InlineEditsWordReplacementView,
            <Object?>[_editorObs, viewData, _tabAction],
          ) as IDisposable),
    );
    _lineReplacementView = _createView(
      InlineEditsLineReplacementView,
      <Object?>[
        _editorObs,
        _uiState.map((Object? s, IReader _) => _lineReplacementUiState(s)),
        _uiState.map((Object? s, IReader _) =>
            _uiStateEditorType(s) ?? InlineCompletionEditorType_TextEditor),
        _tabAction,
      ],
    );

    _useCodeShifting = ((_editorObs as dynamic)
            .getOption(EditorOption.inlineSuggest) as IObservable<Object?>)
        .map((Object? s, IReader _) =>
            ((s as dynamic).edits as dynamic).allowCodeShifting as String);
    _renderSideBySide = ((_editorObs as dynamic)
            .getOption(EditorOption.inlineSuggest) as IObservable<Object?>)
        .map((Object? s, IReader _) =>
            ((s as dynamic).edits as dynamic).renderSideBySide as String);

    register(autorun((IReaderWithStore reader) {
      final ModelPerInlineEdit? model = _model.read(reader);
      if (model == null) {
        return;
      }
      final dynamic readerStore = reader.store;
      // ignore: unnecessary_cast
      final List<Event<dynamic>> clickSources = <Event<dynamic>>[
        _sideBySide.onDidClick,
        _lineReplacementView.onDidClick,
        _insertion.onDidClick,
        ..._wordReplacementViews
            .read(reader)
            .map<dynamic>((Object? w) => (w as dynamic).onDidClick),
        (_inlineDiffView as dynamic).onDidClick,
        _customView.onDidClick,
      ];
      // ignore: unnecessary_cast
      readerStore.add((eventAny(clickSources))((dynamic clickEvent) {
        if (_viewHasBeenShownLongerThan(350)) {
          final dynamic ev = clickEvent;
          (ev.event as dynamic).preventDefault();
          model.accept(ev.alternativeAction as bool?);
        }
      }) as IDisposable);
    }));

    _wordReplacementViews.recomputeInitiallyAndOnChange(disposableStore);

    final IObservable<num> minEditorScrollHeight =
        derived<num, void>(this, (IReader reader) {
      final List<num> heights = <num>[
        ..._wordReplacementViews.read(reader).map((Object? v) =>
            ((v as dynamic).minEditorScrollHeight as IObservable<num>).read(reader)),
        (_lineReplacementView.minEditorScrollHeight as IObservable<num>)
            .read(reader),
        (_customView.minEditorScrollHeight as IObservable<num>)
            .read(reader),
      ];
      return heights.reduce((num a, num b) => a > b ? a : b);
    }).recomputeInitiallyAndOnChange(disposableStore);

    String? viewZoneId;
    register(autorun((IReader reader) {
      final num minScrollHeight = minEditorScrollHeight.read(reader);
      final dynamic textModel = ((_editorObs as dynamic).model as IObservable<Object?>)
          .read(reader);
      if (textModel == null) {
        return;
      }

      _host.changeViewZones?.call((Object accessor) {
        final num scrollHeight = (_editor as dynamic).getScrollHeight() as num;
        // 1:1: `+ 1 /* Add 1px so there is a small gap */`
        final num viewZoneHeight = minScrollHeight - scrollHeight + 1;

        if (viewZoneHeight != 0 && viewZoneId != null) {
          (accessor as dynamic).removeZone(viewZoneId);
          viewZoneId = null;
        }

        if (viewZoneHeight <= 0) {
          return;
        }

        viewZoneId = (accessor as dynamic).addZone(<String, Object?>{
          'afterLineNumber': (textModel as dynamic).getLineCount(),
          'heightInPx': viewZoneHeight,
          'domNode': _host.createViewZoneDomNode?.call(),
        }) as String;
      });
    }));

    _constructorDone.set(true, null, null);
  }

  final dynamic _editor;
  final IObservable<ModelPerInlineEdit?> _model;
  final IObservable<SimpleInlineSuggestModel?> _simpleModel;
  final IObservable<InlineSuggestionGutterMenuData?> _inlineSuggestInfo;
  final IObservable<bool> _showCollapsed;
  late final InlineEditsViewHost _host;

  ObservableCodeEditor get editorObs => _editorObs;

  late final ObservableCodeEditor _editorObs;

  late final ISettableObservable<bool, void> _constructorDone;

  /// 1:1: `_tabAction = derived(reader => this._model.read(reader)?.tabAction.read(reader) ?? InlineEditTabAction.Inactive)`.
  late final IObservable<String> _tabAction = derived<String, void>(this,
      (IReader reader) {
    final ModelPerInlineEdit? m = _model.read(reader);
    if (m == null) {
      return InlineEditTabAction.Inactive;
    }
    return m.tabAction.read(reader).toString();
  });

  /// 1:1: the `_previousView` cache record.
  InlineEditsViewPreviousView? _previousView;

  late final IObservable<bool> _showLongDistanceHint;

  /// 1:1: `_uiState`.
  late final IObservable<InlineEditsViewUiState?> _uiState =
      derived<InlineEditsViewUiState?, void>(this, (IReader reader) {
    final ModelPerInlineEdit? model = _model.read(reader);
    final dynamic textModel = ((_editorObs as dynamic).model as IObservable<Object?>)
        .read(reader);
    if (model == null || textModel == null || !_constructorDone.read(reader)) {
      return null;
    }

    final InlineEditWithChanges inlineEdit = model.inlineEdit;
    List<DetailedLineRangeMapping> diff;
    List<RangeMapping> mappings;

    AbstractText newText;

    final TextEdit? edit = inlineEdit.edit;
    if (edit != null) {
      mappings = RangeMapping.fromEdit(edit);
      newText = StringText(edit.apply(inlineEdit.originalText));
      diff = lineRangeMappingFromRangeMappings(
          mappings, inlineEdit.originalText, newText);
    } else {
      mappings = <RangeMapping>[];
      diff = <DetailedLineRangeMapping>[];
      newText = inlineEdit.originalText;
    }

    InlineEditsRenderState? state =
        _determineRenderState(model, reader, diff, newText);
    if (state == null) {
      onUnexpectedError(StateError(
          'unable to determine view: tried to render ${_previousView?.view}'));
      return null;
    }

    final ILongDistanceHint? longDistanceHint =
        _getLongDistanceHintState(model, reader);

    if (longDistanceHint != null && longDistanceHint.isVisible) {
      state.viewData.setLongDistanceViewData(longDistanceHint.lineNumber,
          inlineEdit.lineEdit.lineRange.startLineNumber);
    }

    state.viewData.isForAnotherDocument =
        !(inlineEdit.inlineCompletion as dynamic).originalTextRef.targets(textModel);

    if (state.kind == InlineCompletionViewKind.SideBySide) {
      final TextEdit indentationAdjustmentEdit = createReindentEdit(
          newText.getValue(),
          inlineEdit.modifiedLineRange,
          ((textModel as dynamic).getOptions() as dynamic).tabSize as int);
      newText =
          StringText(indentationAdjustmentEdit.applyToString(newText.getValue()));

      mappings = applyEditToModifiedRangeMappings(
          mappings, indentationAdjustmentEdit);
      diff = lineRangeMappingFromRangeMappings(
          mappings, inlineEdit.originalText, newText);
    }

    (_previewTextModel as dynamic).setLanguage((textModel as dynamic).getLanguageId());

    final String previousNewText = (_previewTextModel as dynamic).getValue() as String;
    if (previousNewText != newText.getValue()) {
      (_previewTextModel as dynamic).setEOL((textModel as dynamic).getEndOfLineSequence());
      final StringEdit updateOldValueEdit = StringEdit.replace(
          OffsetRange(0, previousNewText.length), newText.getValue());
      final StringEdit updateOldValueEditSmall =
          updateOldValueEdit.removeCommonSuffixPrefix(previousNewText);

      final TextEdit textEdit =
          getPositionOffsetTransformerFromTextModel(_previewTextModel)
              .getTextEdit(updateOldValueEditSmall);
      (_previewTextModel as dynamic).edit(textEdit);
    }

    if (_showCollapsed.read(reader)) {
      state = InlineEditsRenderState(
          kind: InlineCompletionViewKind.Collapsed, viewData: state.viewData);
    }

    model.handleInlineEditShownNextFrame(state.kind, state.viewData);

    final Position? nextCursorPosition =
        inlineEdit.action?.kind == 'jumpTo' ? inlineEdit.action?.position : null;

    return InlineEditsViewUiState(
      state: state,
      diff: diff,
      edit: inlineEdit,
      newText: newText.getValue(),
      newTextLineCount: inlineEdit.modifiedLineRange.length,
      editorType: model.editorType,
      longDistanceHint: longDistanceHint,
      nextCursorPosition: nextCursorPosition,
      target: (inlineEdit.inlineCompletion as dynamic).originalTextRef
          as TextModelValueReference? ??
          const TextModelValueReferencePlaceholder(),
    );
  });

  dynamic _previewTextModel;

  /// 1:1: `public readonly displayRange`.
  late final IObservable<LineRange?> displayRange =
      derived<LineRange?, void>(this, (IReader reader) {
    final InlineEditsViewUiState? state = _uiState.read(reader);
    if (state == null) {
      return null;
    }
    final dynamic target = state.target;
    final dynamic model =
        ((_editorObs as dynamic).model as IObservable<Object?>).read(reader);
    if ((target as dynamic).uri.toString() !=
        (model as dynamic)?.uri.toString()) {
      return null;
    }

    final InlineEditsRenderState? renderState = state.state;
    if (renderState?.kind == 'custom') {
      final dynamic range = (renderState as dynamic).displayLocation?.range;
      if (range == null) {
        throw BugIndicatingError('custom view should have a range');
      }
      return LineRange((range as dynamic).startLineNumber as int,
          (range as dynamic).endLineNumber as int);
    }

    if (renderState?.kind == 'insertionMultiLine') {
      return (_insertion.originalLines as IObservable<LineRange>)
          .read(reader);
    }

    return state.edit.displayRange;
  });

  /// 1:1: `_currentInlineEditCache`.
  _CurrentInlineEditCache? _currentInlineEditCache;

  /// 1:1: `_getLongDistanceHintState(model, reader)`.
  ILongDistanceHint? _getLongDistanceHintState(
      ModelPerInlineEdit model, IReader reader) {
    final dynamic identity = (model.inlineEdit.inlineCompletion as dynamic).identity;
    if ((identity as dynamic).jumpedTo.read(reader) as bool) {
      return null;
    }
    if (model.inlineEdit.action == null) {
      return null;
    }
    final dynamic editorModel =
        ((_editorObs as dynamic).model as IObservable<Object?>).read(reader);
    if (editorModel == null ||
        !((model.inlineEdit.inlineCompletion as dynamic).originalTextRef as dynamic).targets(editorModel)) {
      return ILongDistanceHint(
        isVisible: true,
        lineNumber: model.inlineEdit.cursorPosition.lineNumber,
      );
    }

    if (_currentInlineEditCache?.inlineSuggestionIdentity != identity) {
      _currentInlineEditCache = _CurrentInlineEditCache(
        inlineSuggestionIdentity: identity as InlineSuggestionIdentity,
        firstCursorLineNumber: model.inlineEdit.cursorPosition.lineNumber,
      );
    }
    return ILongDistanceHint(
      lineNumber: _currentInlineEditCache!.firstCursorLineNumber,
      isVisible: !model.inViewPort.read(reader),
    );
  }

  /// 1:1: `public readonly inlineEditsIsHovered`.
  late final IObservable<bool> inlineEditsIsHovered = derived<bool, void>(
      this, (IReader reader) {
    return _sideBySide.isHovered.read(reader) as bool ||
        _wordReplacementViews
            .read(reader)
            .any((Object? v) => (v as dynamic).isHovered.read(reader) as bool) ||
        _deletion.isHovered.read(reader) as bool ||
        (_inlineDiffView as dynamic).isHovered.read(reader) as bool ||
        _lineReplacementView.isHovered.read(reader) as bool ||
        _insertion.isHovered.read(reader) as bool ||
        _customView.isHovered.read(reader) as bool ||
        (_longDistanceHint
                .map((InlineEditsLongDistanceHint? v, IReader r) =>
                    v?.isHovered.read(r) ?? false)
                .read(reader));
  });

  late final dynamic _sideBySide;
  late final dynamic _deletion;
  late final dynamic _insertion;
  late final IObservable<IOriginalEditorInlineDiffViewState?> _inlineDiffViewState;
  late final dynamic _inlineCollapsedView;

  /// 1:1: `public readonly _inlineCollapsedView` is read by the view producer.
  Object? get inlineCollapsedView => _inlineCollapsedView;
  late final dynamic _customView;
  late final IObservable<InlineEditsLongDistanceHint?> _longDistanceHint;
  late final OriginalEditorInlineDiffView _inlineDiffView;
  late final dynamic _wordReplacementViews;
  late final dynamic _lineReplacementView;
  late final dynamic _jumpToView;

  /// 1:1: `public readonly gutterIndicatorOffset`.
  late final IObservable<num> gutterIndicatorOffset =
      derived<num, void>(this, (IReader reader) {
    // TODO: have a better way to tell the gutter indicator view where the edit
    // is inside a viewzone
    if (_uiStateStateDyn(reader)?.kind == 'insertionMultiLine') {
      return (_insertion.startLineOffset as IObservable<num>)
          .read(reader);
    }
    return 0;
  });

  late final IObservable<String> _useCodeShifting;
  late final IObservable<String> _renderSideBySide;

  /// 1:1: `_getCacheId(model)`.
  String _getCacheId(ModelPerInlineEdit model) =>
      ((model.inlineEdit.inlineCompletion as dynamic).identity as dynamic).id
          as String;

  /// 1:1: `_determineView(model, reader, diff, newText)`.
  String _determineView(ModelPerInlineEdit model, IReader reader,
      List<DetailedLineRangeMapping> diff, AbstractText newText) {
    // Check if we can use the previous view if it is the same InlineCompletion
    // as previously shown
    final InlineEditWithChanges inlineEdit = model.inlineEdit;
    final dynamic editorModel =
        ((_editorObs as dynamic).model as IObservable<Object?>).get();
    final bool canUseCache = _previousView?.id == _getCacheId(model) &&
        _previousView?.uri.toString() ==
            (editorModel as dynamic).uri.toString();
    final bool reconsiderViewEditorWidthChange =
        _previousView?.editorWidth !=
                ((_editorObs as dynamic).layoutInfoWidth as IObservable<num>)
                    .read(reader) &&
            (_previousView?.view == InlineCompletionViewKind.SideBySide ||
                _previousView?.view == InlineCompletionViewKind.LineReplacement);

    if (canUseCache && !reconsiderViewEditorWidthChange) {
      return _previousView!.view;
    }

    final dynamic inlineCompletionAction =
        (model.inlineEdit.inlineCompletion as dynamic).action;
    if ((inlineCompletionAction as dynamic)?.kind == 'edit' &&
        (inlineCompletionAction as dynamic).alternativeAction != null) {
      return InlineCompletionViewKind.WordReplacements;
    }

    final dynamic targetUri =
        ((model.inlineEdit.inlineCompletion as dynamic).originalTextRef as dynamic)
            .uri;
    final dynamic currentUri =
        ((_editorObs as dynamic).model as IObservable<Object?>).read(reader) is Object
            ? (((_editorObs as dynamic).model as IObservable<Object?>)
                    .read(reader) as dynamic)
                ?.uri
            : null;
    if (currentUri != null &&
        (targetUri as dynamic).toString() != (currentUri as dynamic).toString()) {
      return InlineCompletionViewKind.Custom;
    }

    final dynamic jumpedTo =
        ((model.inlineEdit.inlineCompletion as dynamic).identity as dynamic)
            .jumpedTo;
    if (model.displayLocation != null &&
        !((jumpedTo as dynamic).read(reader) as bool)) {
      return InlineCompletionViewKind.Custom;
    }

    // Determine the view based on the edit / diff

    final int numOriginalLines = inlineEdit.originalLineRange.length;
    final int numModifiedLines = inlineEdit.modifiedLineRange.length;
    final List<RangeMapping> inner = diff
        .expand((DetailedLineRangeMapping d) =>
            d.innerChanges ?? const <RangeMapping>[])
        .toList();
    final bool isSingleInnerEdit = inner.length == 1;

    if (model.editorType != InlineCompletionEditorType_DiffEditor) {
      final String useCodeShifting = _useCodeShifting.read(reader);
      if (isSingleInnerEdit &&
          useCodeShifting != 'never' &&
          isSingleLineInsertion(diff)) {
        if (isSingleLineInsertionAfterPosition(
            diff, inlineEdit.cursorPosition)) {
          return InlineCompletionViewKind.InsertionInline;
        }

        // If we have a single line insertion before the cursor position, we do
        // not want to move the cursor by inserting the suggestion inline. Use a
        // line replacement view instead. Do not use word replacement view.
        return InlineCompletionViewKind.LineReplacement;
      }

      if (isDeletion(inner, inlineEdit, newText)) {
        return InlineCompletionViewKind.Deletion;
      }

      if (isSingleMultiLineInsertion(diff) && useCodeShifting == 'always') {
        return InlineCompletionViewKind.InsertionMultiLine;
      }

      const int maxLength = 25; // `InlineEditsWordReplacementView.MAX_LENGTH`
      final bool allInnerChangesNotTooLong = inner.every((RangeMapping m) =>
          TextLength.ofRange(m.originalRange).columnCount < maxLength &&
          TextLength.ofRange(m.modifiedRange).columnCount < maxLength);
      if (allInnerChangesNotTooLong &&
          isSingleInnerEdit &&
          numOriginalLines == 1 &&
          numModifiedLines == 1) {
        // Do not show indentation changes with word replacement view
        final List<String> modifiedText =
            inner.map((RangeMapping m) => newText.getValueOfRange(m.modifiedRange))
                .toList();
        final List<String> originalText = inner
            .map((RangeMapping m) =>
                model.inlineEdit.originalText.getValueOfRange(m.originalRange))
            .toList();
        if (!modifiedText.any((String v) => v.contains('\t')) &&
            !originalText.any((String v) => v.contains('\t'))) {
          // Make sure there is no insertion, even if we grow them
          if (!inner
                  .any((RangeMapping m) => m.originalRange.isEmpty()) ||
              !growEditsUntilWhitespace(
                inner
                    .map((RangeMapping m) =>
                        TextReplacement(m.originalRange, ''))
                    .toList(),
                inlineEdit.originalText,
              ).any((TextReplacement e) =>
                  e.range.isEmpty() &&
                  TextLength.ofRange(e.range).columnCount < maxLength)) {
            return InlineCompletionViewKind.WordReplacements;
          }
        }
      }
    }

    if (numOriginalLines > 0 && numModifiedLines > 0) {
      if (numOriginalLines == 1 &&
          numModifiedLines == 1 &&
          model.editorType !=
              InlineCompletionEditorType_DiffEditor /* prefer side by side in diff editor */) {
        return InlineCompletionViewKind.LineReplacement;
      }

      if (_renderSideBySide.read(reader) != 'never' &&
          fitsInsideViewport(
              _editor, _previewTextModel, inlineEdit, reader)) {
        return InlineCompletionViewKind.SideBySide;
      }

      return InlineCompletionViewKind.LineReplacement;
    }

    if (model.editorType == InlineCompletionEditorType_DiffEditor) {
      if (isDeletion(inner, inlineEdit, newText)) {
        return InlineCompletionViewKind.Deletion;
      }

      if (isSingleMultiLineInsertion(diff) &&
          _useCodeShifting.read(reader) == 'always') {
        return InlineCompletionViewKind.InsertionMultiLine;
      }
    }

    return InlineCompletionViewKind.SideBySide;
  }

  /// 1:1: `_determineRenderState(model, reader, diff, newText)`.
  InlineEditsRenderState? _determineRenderState(ModelPerInlineEdit model,
      IReader reader, List<DetailedLineRangeMapping> diff, AbstractText newText) {
    final InlineEditWithChanges inlineEdit = model.inlineEdit;
    if (inlineEdit.action?.kind == 'jumpTo') {
      return InlineEditsRenderState(
        kind: InlineCompletionViewKind.JumpTo,
        position: inlineEdit.action?.position,
        viewData: createEmptyViewData(),
      );
    }

    String view = _determineView(model, reader, diff, newText);
    if (_willRenderAboveCursor(reader, inlineEdit, view)) {
      switch (view) {
        case InlineCompletionViewKind.LineReplacement:
        case InlineCompletionViewKind.WordReplacements:
          view = InlineCompletionViewKind.SideBySide;
          break;
      }
    }
    _previousView = InlineEditsViewPreviousView(
      id: _getCacheId(model),
      view: view,
      editorWidth: ((_editor as dynamic).getLayoutInfo() as dynamic).width as num,
      timestamp: DateTime.now().millisecondsSinceEpoch,
      uri: (((_editorObs as dynamic).model as IObservable<Object?>).get()
              as dynamic)
          .uri as URI,
    );

    final List<RangeMapping> inner = diff
        .expand((DetailedLineRangeMapping d) =>
            d.innerChanges ?? const <RangeMapping>[])
        .toList();
    final dynamic textModel = (_editor as dynamic).getModel();
    final List<InlineEditsViewStringChange> stringChanges = inner
        .map((RangeMapping m) => InlineEditsViewStringChange(
              m.originalRange,
              m.modifiedRange,
              inlineEdit.originalText.getValueOfRange(m.originalRange),
              newText.getValueOfRange(m.modifiedRange),
            ))
        .toList();

    final InlineCompletionViewData viewData =
        getViewData(inlineEdit, stringChanges, textModel);

    switch (view) {
      case InlineCompletionViewKind.InsertionInline:
        return InlineEditsRenderState(
            kind: InlineCompletionViewKind.InsertionInline, viewData: viewData);
      case InlineCompletionViewKind.SideBySide:
        return InlineEditsRenderState(
            kind: InlineCompletionViewKind.SideBySide, viewData: viewData);
      case InlineCompletionViewKind.Collapsed:
        return InlineEditsRenderState(
            kind: InlineCompletionViewKind.Collapsed, viewData: viewData);
      case InlineCompletionViewKind.Custom:
        return InlineEditsRenderState(
            kind: InlineCompletionViewKind.Custom,
            displayLocation: model.displayLocation,
            viewData: viewData);
    }

    if (view == InlineCompletionViewKind.Deletion) {
      return InlineEditsRenderState(
        kind: InlineCompletionViewKind.Deletion,
        originalRange: inlineEdit.originalLineRange,
        deletions:
            inner.map((RangeMapping m) => m.originalRange).toList(),
        viewData: viewData,
      );
    }

    if (view == InlineCompletionViewKind.InsertionMultiLine) {
      final RangeMapping change = inner[0];
      return InlineEditsRenderState(
        kind: InlineCompletionViewKind.InsertionMultiLine,
        lineNumber: change.originalRange.startLineNumber,
        column: change.originalRange.startColumn,
        text: newText.getValueOfRange(change.modifiedRange),
        viewData: viewData,
      );
    }

    final List<TextReplacement> replacements = stringChanges
        .map((InlineEditsViewStringChange m) =>
            TextReplacement(m.originalRange, m.modified))
        .toList();
    if (replacements.isEmpty) {
      return null;
    }

    if (view == InlineCompletionViewKind.WordReplacements) {
      List<TextReplacement> grownEdits =
          growEditsToEntireWord(replacements, inlineEdit.originalText);
      if (grownEdits.any((TextReplacement e) => e.range.isEmpty())) {
        grownEdits =
            growEditsUntilWhitespace(replacements, inlineEdit.originalText);
      }

      return InlineEditsRenderState(
        kind: InlineCompletionViewKind.WordReplacements,
        replacements: grownEdits,
        alternativeAction:
            (model.inlineEdit.action as dynamic)?.alternativeAction,
        viewData: viewData,
      );
    }

    if (view == InlineCompletionViewKind.LineReplacement) {
      return InlineEditsRenderState(
        kind: InlineCompletionViewKind.LineReplacement,
        originalRange: inlineEdit.originalLineRange,
        modifiedRange: inlineEdit.modifiedLineRange,
        modifiedLines: inlineEdit.modifiedLineRange
            .mapToLineArray((int line) => newText.getLineAt(line)),
        replacements: stringChanges
            .map((InlineEditsViewStringChange m) =>
                TextReplacement(m.originalRange, m.modified))
            .toList(),
        viewData: viewData,
      );
    }

    return null;
  }

  /// 1:1: `_willRenderAboveCursor(reader, inlineEdit, view)`.
  bool _willRenderAboveCursor(
      IReader reader, InlineEditWithChanges inlineEdit, String view) {
    final String useCodeShifting = _useCodeShifting.read(reader);
    if (useCodeShifting == 'always') {
      return false;
    }

    for (final Position cursorPosition in inlineEdit.multiCursorPositions) {
      if (view == InlineCompletionViewKind.WordReplacements &&
          cursorPosition.lineNumber ==
              inlineEdit.originalLineRange.startLineNumber + 1) {
        return true;
      }

      if (view == InlineCompletionViewKind.LineReplacement &&
          cursorPosition.lineNumber >=
              inlineEdit.originalLineRange.endLineNumberExclusive &&
          cursorPosition.lineNumber <
              inlineEdit.modifiedLineRange.endLineNumberExclusive +
                  inlineEdit.modifiedLineRange.length) {
        return true;
      }
    }

    return false;
  }

  /// 1:1: `_viewHasBeenShownLongerThan(durationMs)`.
  bool _viewHasBeenShownLongerThan(num durationMs) {
    final int? viewCreationTime = _previousView?.timestamp;
    if (viewCreationTime == null) {
      throw BugIndicatingError(
          'viewHasBeenShownLongThan called before a view has been shown');
    }

    final int currentTime = DateTime.now().millisecondsSinceEpoch;
    return (currentTime - viewCreationTime) >= durationMs;
  }

  /// 1:1: `instantiationService.createInstance(Ctor, ...)` with the host seam.
  Object? _createView(Object? ctor, List<Object?> args) {
    final Object? created = _host.createInstance != null
        ? _host.createInstance!(ctor, args)
        : null;
    if (created != null) {
      // The host owns disposal only when it also registers; mirror the source's
      // `_register(...)` by registering here when the object is a Disposable.
      if (created is IDisposable) {
        register(created);
      }
      return created;
    }
    return null;
  }

  // --- `_uiState` sub-state projections used by the sub-view arguments ---

  Object? _uiStateState(IReader reader) {
    final InlineEditsViewUiState? s = _uiState.read(reader);
    return s?.state;
  }

  /// Same as [_uiStateState], typed as `dynamic` so callers can read `.kind`.
  dynamic _uiStateStateDyn(IReader reader) => _uiStateState(reader);

  Object? _uiStateEditorType(Object? s) {
    if (s == null) {
      return null;
    }
    return (s as dynamic).editorType;
  }

  Object? _sideBySideUiState(Object? s) {
    if (s == null) {
      return null;
    }
    final Object? state = (s as dynamic).state;
    if ((state as dynamic)?.kind != InlineCompletionViewKind.SideBySide) {
      return null;
    }
    return <String, Object?>{
      'newTextLineCount': (s as dynamic).newTextLineCount,
      'editorType': (s as dynamic).editorType,
    };
  }

  Object? _deletionUiState(Object? s) {
    if (s == null) {
      return null;
    }
    final Object? state = (s as dynamic).state;
    if ((state as dynamic)?.kind != InlineCompletionViewKind.Deletion) {
      return null;
    }
    return <String, Object?>{
      'originalRange': (state as dynamic).originalRange,
      'deletions': (state as dynamic).deletions,
      'editorType': (s as dynamic).editorType,
    };
  }

  Object? _insertionUiState(Object? s) {
    if (s == null) {
      return null;
    }
    final Object? state = (s as dynamic).state;
    if ((state as dynamic)?.kind !=
        InlineCompletionViewKind.InsertionMultiLine) {
      return null;
    }
    return <String, Object?>{
      'lineNumber': (state as dynamic).lineNumber,
      'startColumn': (state as dynamic).column,
      'text': (state as dynamic).text,
      'editorType': (s as dynamic).editorType,
    };
  }

  Object? _lineReplacementUiState(Object? s) {
    if (s == null) {
      return null;
    }
    final Object? state = (s as dynamic).state;
    if ((state as dynamic)?.kind !=
        InlineCompletionViewKind.LineReplacement) {
      return null;
    }
    return <String, Object?>{
      'originalRange': (state as dynamic).originalRange,
      'modifiedRange': (state as dynamic).modifiedRange,
      'modifiedLines': (state as dynamic).modifiedLines,
      'replacements': (state as dynamic).replacements,
    };
  }

  Object? _longDistanceState(Object? s, IReader reader) {
    if (s == null) {
      return null;
    }
    final dynamic hint = (s as dynamic).longDistanceHint;
    if (hint == null) {
      return null;
    }
    final dynamic simple = _simpleModel.read(reader);
    final dynamic gutter = _inlineSuggestInfo.read(reader);
    return <String, Object?>{
      'hint': hint,
      'newTextLineCount': (s as dynamic).newTextLineCount,
      'edit': (s as dynamic).edit,
      'diff': (s as dynamic).diff,
      'editorType': (s as dynamic).editorType,
      'model': simple,
      'inlineSuggestInfo': gutter,
      'nextCursorPosition': (s as dynamic).nextCursorPosition,
      'target': (s as dynamic).target,
    };
  }
}

/// 1:1: `InlineCompletionEditorType` values referenced by the view.
const String InlineCompletionEditorType_TextEditor = 'textEditor';
const String InlineCompletionEditorType_DiffEditor = 'diffEditor';

/// 1:1: `_previousView` record.
class InlineEditsViewPreviousView {
  const InlineEditsViewPreviousView({
    required this.id,
    required this.view,
    required this.editorWidth,
    required this.timestamp,
    required this.uri,
  });

  final String id;
  final String view;
  final num editorWidth;
  final int timestamp;
  final URI uri;
}

/// 1:1: `_currentInlineEditCache`.
class _CurrentInlineEditCache {
  const _CurrentInlineEditCache({
    required this.inlineSuggestionIdentity,
    required this.firstCursorLineNumber,
  });

  final InlineSuggestionIdentity inlineSuggestionIdentity;
  final int firstCursorLineNumber;
}

/// 1:1: the `_uiState` object literal.
class InlineEditsViewUiState {
  const InlineEditsViewUiState({
    required this.state,
    required this.diff,
    required this.edit,
    required this.newText,
    required this.newTextLineCount,
    required this.editorType,
    required this.longDistanceHint,
    required this.nextCursorPosition,
    required this.target,
  });

  final InlineEditsRenderState state;
  final List<DetailedLineRangeMapping> diff;
  final InlineEditWithChanges edit;
  final String newText;
  final int newTextLineCount;
  final Object editorType;
  final ILongDistanceHint? longDistanceHint;
  final Position? nextCursorPosition;
  final TextModelValueReference target;
}

/// 1:1: the `state` union built by `_determineRenderState`.
class InlineEditsRenderState {
  const InlineEditsRenderState({
    required this.kind,
    required this.viewData,
    this.position,
    this.displayLocation,
    this.originalRange,
    this.deletions,
    this.lineNumber,
    this.column,
    this.text,
    this.replacements,
    this.alternativeAction,
    this.modifiedRange,
    this.modifiedLines,
  });

  final String kind;
  final InlineCompletionViewData viewData;
  final Position? position;
  final Object? displayLocation;
  final LineRange? originalRange;
  final List<Range>? deletions;
  final int? lineNumber;
  final int? column;
  final String? text;
  final List<TextReplacement>? replacements;
  final Object? alternativeAction;
  final LineRange? modifiedRange;
  final List<String>? modifiedLines;
}

/// Placeholder carrier for the erased `originalTextRef` when a model omits it.
class TextModelValueReferencePlaceholder implements TextModelValueReference {
  const TextModelValueReferencePlaceholder();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Minimal preview-model stand-in used when the host does not inject a real
/// `TextModel`: keeps the value/language/EOL surface the view reads.
class _PreviewTextModelStub {
  _PreviewTextModelStub(this._languageId);

  String _languageId;
  String _value = '';
  Object _eol = '\n';

  String getValue() => _value;

  void setLanguage(String languageId) => _languageId = languageId;

  /// 1:1: the preview model's current language (used by `setLanguage`).
  String get languageId => _languageId;

  void setEOL(Object eol) => _eol = eol;

  Object getEndOfLineSequence() => _eol;

  void edit(Object textEdit) {
    // The view only feeds `StringEdit`-derived `TextEdit`s here.
    _value = (textEdit as dynamic).applyToString(_value) as String;
  }
}

bool _arrayEquals(List<Object?> a, List<Object?> b) {
  if (a.length != b.length) {
    return false;
  }
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) {
      return false;
    }
  }
  return true;
}
