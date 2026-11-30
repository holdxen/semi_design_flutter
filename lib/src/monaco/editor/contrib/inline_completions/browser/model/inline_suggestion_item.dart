// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/model/
//   inlineSuggestionItem.ts @bfbf12b (849 lines). Translated 1:1.
// Do not refactor.
//
// Adaptations:
//   - `InlineSuggestionItem = InlineEditItem | InlineCompletionItem` becomes an
//     abstract base class `InlineSuggestionItem` with a static `create`, so the
//     `InlineSuggestionItem.create(...)` namespace call site is preserved.
//   - `InlineSuggestionAction` union -> abstract class + Edit/JumpTo subclasses.
//   - observable `signal.trigger(change, tx?)` -> `trigger(tx, change)` and
//     `value.set(v, tx)` -> `set(v, tx, change)` per the Dart port signatures.
//   - `handleX?.()` etc unchanged. `StringEdit.applyToOffsetOrUndefined` is not
//     ported; `_applyToOffsetOrUndefined` reimplements it locally.
//   - `InlineCompletionItem.hash` uses a stable textual fingerprint instead of
//     `JSON.stringify(toJson())` (identity is internal to this port).
// ---------------------------------------------------------------------------

import '../../../../../base/common/errors.dart' show BugIndicatingError;
import '../../../../../base/common/observable.dart'
    show IObservable, IObservableSignal, ITransaction, observableSignal, observableValue;
import '../../../../../base/common/strings.dart'
    show commonPrefixLength, commonSuffixLength, splitLines;
import '../../../../../platform/commands/common/commands.dart'
    show ICommandServiceType;
import '../../../../common/core/edits/string_edit.dart'
    show StringEdit, StringReplacement, applyEditsToRanges;
import '../../../../common/core/edits/text_edit.dart' show TextEdit, TextReplacement;
import '../../../../common/core/position.dart' show Position;
import '../../../../common/core/range.dart' show Range;
import '../../../../common/core/ranges/offset_range.dart' show OffsetRange;
import '../../../../common/core/text/abstract_text.dart' show StringText;
import '../../../../common/core/text/get_position_offset_transformer_from_text_model.dart'
    show getPositionOffsetTransformerFromTextModel;
import '../../../../common/core/text/position_to_offset.dart'
    show PositionOffsetTransformerBase;
import '../../../../common/core/text/text_length.dart' show TextLength;
import '../../../../common/diff/lines_diff_computer.dart'
    show ILinesDiffComputerOptions, LinesDiff;
import '../../../../common/diff/lines_diff_computers.dart' show linesDiffComputers;
import '../../../../common/diff/range_mapping.dart' show RangeMapping;
import '../../../../common/languages.dart'
    show
        Command,
        IInlineCompletionHint,
        InlineCompletion,
        InlineCompletionEndOfLifeReason,
        InlineCompletionTriggerKind,
        InlineCompletionWarning,
        PartialAcceptInfo;
import '../../../../common/model/text_model_text.dart' show TextModelText;
import '../../../inlineCompletions/browser/view/inlineEdits/inline_edits_view_interface.dart'
    show InlineCompletionViewData;
import '../../../inlineCompletions/browser/model/edit_kind.dart' as editKind;
import '../../../inlineCompletions/browser/model/inline_completion_is_visible.dart'
    show ITextModelForInlineCompletionIsVisible, inlineCompletionIsVisible;
import '../../../inlineCompletions/browser/model/provide_inline_completions.dart'
    show
        IInlineSuggestDataAction,
        IInlineSuggestDataActionEdit,
        IInlineSuggestDataActionJumpTo,
        InlineSuggestData,
        InlineSuggestionList,
        PartialAcceptance,
        RenameInfo,
        SnippetInfo;
import '../../../inlineCompletions/browser/model/inline_suggest_alternative_action.dart'
    show InlineSuggestAlternativeAction;
import '../../../inlineCompletions/browser/model/text_model_value_reference.dart' show TextModelValueReference;

/// 1:1: `export interface InlineSuggestHint`-adjacent action union.
abstract class InlineSuggestionAction {
  String get kind;
}

/// 1:1: `export interface IInlineSuggestionActionEdit`.
class IInlineSuggestionActionEdit extends InlineSuggestionAction {
  IInlineSuggestionActionEdit({
    required this.textReplacement,
    required this.snippetInfo,
    required this.stringEdit,
    required this.target,
    required this.alternativeAction,
  });

  final TextReplacement textReplacement;
  final SnippetInfo? snippetInfo;
  final StringEdit stringEdit;
  final TextModelValueReference target;
  final InlineSuggestAlternativeAction? alternativeAction;

  @override
  String get kind => 'edit';
}

/// 1:1: `export interface IInlineSuggestionActionJumpTo`.
class IInlineSuggestionActionJumpTo extends InlineSuggestionAction {
  IInlineSuggestionActionJumpTo({
    required this.position,
    required this.offset,
    required this.target,
  });

  final Position position;
  final int offset;
  final TextModelValueReference target;

  @override
  String get kind => 'jumpTo';
}

String _hashInlineSuggestionAction(InlineSuggestionAction? action) {
  if (action is IInlineSuggestionActionEdit) {
    return '[edit|${action.textReplacement.range}|${action.textReplacement.text}'
        '|${InlineSuggestAlternativeAction.toStringStatic(action.alternativeAction)}'
        '|${action.target.uri}]';
  } else if (action is IInlineSuggestionActionJumpTo) {
    return '[jumpTo|${action.position.lineNumber},${action.position.column}|${action.target.uri}]';
  }
  return 'undefined';
}

/// 1:1: `abstract class InlineSuggestionItemBase` (exported as the union type).
abstract class InlineSuggestionItem {
  InlineSuggestionItem(
    this._data,
    this.identity,
    this.hint,
    this.originalTextRef,
  );

  /// 1:1: `InlineSuggestionItem.create`.
  static InlineSuggestionItem create(
    InlineSuggestData data,
    TextModelValueReference textModel, [
    bool shouldDiffEdit = true,
  ]) {
    final IInlineSuggestDataAction? action = data.action;
    if (!data.isInlineEdit && action is IInlineSuggestDataActionEdit && action.uri == null) {
      return InlineCompletionItem.create(data, textModel, action);
    } else {
      return InlineEditItem.create(data, textModel, shouldDiffEdit);
    }
  }

  final InlineSuggestData _data;
  final InlineSuggestionIdentity identity;
  final InlineSuggestHint? hint;
  final TextModelValueReference originalTextRef;

  InlineSuggestionAction? get action;
  bool get isInlineEdit;

  /// A reference to the original inline completion list.
  InlineSuggestionList get source => _data.source;

  bool get isFromExplicitRequest =>
      _data.context.triggerKind == InlineCompletionTriggerKind.Explicit;

  bool get forwardStable =>
      source.inlineSuggestions.enableForwardStability ?? false;

  Range get targetRange {
    final InlineSuggestHint? h = hint;
    if (h != null) {
      return h.range;
    }
    final InlineSuggestionAction? a = action;
    if (a is IInlineSuggestionActionEdit) {
      return a.textReplacement.range;
    } else if (a is IInlineSuggestionActionJumpTo) {
      return Range.fromPositions(a.position);
    }
    throw BugIndicatingError(
        'InlineSuggestionItem: Either hint or action must be set');
  }

  String get semanticId => hash;

  Command? get gutterMenuLinkAction =>
      _sourceInlineCompletion.gutterMenuLinkAction;

  Command? get command => _sourceInlineCompletion.command;

  bool get supportsRename => _data.supportsRename;

  InlineCompletionWarning? get warning => _sourceInlineCompletion.warning;

  bool get showInlineEditMenu => showInlineEditMenuPreference ?? false;

  bool? get showInlineEditMenuPreference =>
      _sourceInlineCompletion.showInlineEditMenu;

  String get hash => _hashInlineSuggestionAction(action);

  /// @deprecated
  Command? get shownCommand => _sourceInlineCompletion.shownCommand;

  String get requestUuid => _data.context.requestUuid;

  PartialAcceptance get partialAccepts => _data.partialAccepts;

  InlineCompletion get _sourceInlineCompletion => _data.sourceInlineCompletion;

  InlineSuggestionItem? withEdit(StringEdit userEdit, dynamic textModel);

  InlineSuggestionItem withIdentity(InlineSuggestionIdentity identity);

  bool canBeReused(dynamic model, Position position);

  editKind.InlineSuggestionEditKind? computeEditKind(dynamic model);

  void addRef() {
    identity.addRef();
    source.addRef();
  }

  void removeRef() {
    identity.removeRef();
    source.removeRef();
  }

  void reportInlineEditShown(
    ICommandServiceType commandService,
    String viewKind,
    InlineCompletionViewData viewData,
    dynamic model,
    int timeWhenShown,
  ) {
    final InlineSuggestionAction? a = action;
    final String insertText =
        a is IInlineSuggestionActionEdit ? a.textReplacement.text : '';
    _data.reportInlineEditShown(commandService, insertText, viewKind, viewData,
        computeEditKind(model), timeWhenShown);
  }

  void reportPartialAccept(int acceptedCharacters, PartialAcceptInfo info,
      PartialAcceptance partialAcceptance) {
    _data.reportPartialAccept(acceptedCharacters, info, partialAcceptance);
  }

  void reportEndOfLife(InlineCompletionEndOfLifeReason reason) {
    _data.reportEndOfLife(reason);
  }

  void setEndOfLifeReason(InlineCompletionEndOfLifeReason reason) {
    _data.setEndOfLifeReason(reason);
  }

  void setIsPreceeded(InlineSuggestionItem item) {
    _data.setIsPreceeded(item.partialAccepts);
  }

  void setNotShownReasonIfNotSet(String reason) {
    _data.setNotShownReason(reason);
  }

  InlineCompletion getSourceCompletion() => _sourceInlineCompletion;

  void setRenameProcessingInfo(RenameInfo info) {
    _data.setRenameProcessingInfo(info);
  }

  InlineSuggestData withAction(IInlineSuggestDataAction action) {
    return _data.withAction(action);
  }

  void addPerformanceMarker(String marker) {
    _data.addPerformanceMarker(marker);
  }
}

/// 1:1: `export class InlineSuggestionIdentity`.
class InlineSuggestionIdentity {
  static int _idCounter = 0;

  late final IObservableSignal<Object?> _onDispose;
  late final dynamic _jumpedTo;

  InlineSuggestionIdentity() {
    _onDispose = observableSignal<Object?>(this);
    _jumpedTo = observableValue<bool, Object?>(this, false);
  }

  IObservable<Object?> get onDispose => _onDispose;

  IObservable<bool> get jumpedTo => _jumpedTo as IObservable<bool>;

  int _refCount = 0;

  final String id = 'InlineCompletionIdentity${InlineSuggestionIdentity._idCounter++}';

  void addRef() {
    _refCount++;
  }

  void removeRef() {
    _refCount--;
    if (_refCount == 0) {
      _onDispose.trigger(null, null);
    }
  }

  void setJumpTo(ITransaction? tx) {
    (_jumpedTo as dynamic).set(true, tx, null);
  }
}

/// 1:1: `export class InlineSuggestHint`.
class InlineSuggestHint {
  InlineSuggestHint._(this.range, this.content, this.style);

  static InlineSuggestHint create(IInlineCompletionHint hint) {
    return InlineSuggestHint._(Range.lift(hint.range)!, hint.content, hint.style);
  }

  final Range range;
  final String content;
  final int style;

  InlineSuggestHint? withEdit(
      StringEdit edit, PositionOffsetTransformerBase positionOffsetTransformer) {
    final OffsetRange offsetRange = OffsetRange(
      positionOffsetTransformer.getOffset(this.range.getStartPosition()),
      positionOffsetTransformer.getOffset(this.range.getEndPosition()),
    );

    final List<OffsetRange> newOffsetRanges =
        applyEditsToRanges(<OffsetRange>[offsetRange], edit);
    if (newOffsetRanges.isEmpty) {
      return null;
    }
    final Range newRange = positionOffsetTransformer.getRange(newOffsetRanges[0]);

    return InlineSuggestHint._(newRange, content, style);
  }
}

/// 1:1: `export class InlineCompletionItem`.
class InlineCompletionItem extends InlineSuggestionItem {
  InlineCompletionItem._(
    this._edit,
    this._trimmedEdit,
    this._textEdit,
    this._originalRange,
    this.snippetInfo,
    this.additionalTextEdits,
    InlineSuggestData data,
    InlineSuggestionIdentity identity,
    InlineSuggestHint? displayLocation,
    TextModelValueReference originalTextRef,
  ) : super(data, identity, displayLocation, originalTextRef);

  static InlineCompletionItem create(
    InlineSuggestData data,
    TextModelValueReference textModel,
    IInlineSuggestDataActionEdit action,
  ) {
    final InlineSuggestionIdentity identity = InlineSuggestionIdentity();
    final transformer = textModel.getTransformer();

    final String insertText =
        action.insertText.replaceAll(RegExp(r'\r\n|\r|\n'), textModel.getEOL());

    final StringReplacement edit = reshapeInlineCompletion(
        StringReplacement(transformer.getOffsetRange(action.range), insertText),
        textModel);
    final StringReplacement trimmedEdit =
        edit.removeCommonSuffixAndPrefix(textModel.getValue());
    final TextReplacement textEdit = transformer.getTextReplacement(edit);

    final InlineSuggestHint? displayLocation =
        data.hint != null ? InlineSuggestHint.create(data.hint!) : null;

    return InlineCompletionItem._(edit, trimmedEdit, textEdit, textEdit.range,
        action.snippetInfo, data.additionalTextEdits, data, identity,
        displayLocation, textModel);
  }

  @override
  final bool isInlineEdit = false;

  final StringReplacement _edit;
  final StringReplacement _trimmedEdit;
  final TextReplacement _textEdit;
  final Range _originalRange;
  final SnippetInfo? snippetInfo;
  final List<Object> additionalTextEdits;

  @override
  IInlineSuggestionActionEdit get action => IInlineSuggestionActionEdit(
        textReplacement: getSingleTextEdit(),
        snippetInfo: snippetInfo,
        stringEdit: StringEdit(<StringReplacement>[_trimmedEdit]),
        alternativeAction: null,
        target: originalTextRef,
      );

  @override
  String get hash =>
      '${_trimmedEdit.replaceRange.start}:${_trimmedEdit.replaceRange.endExclusive}:${_trimmedEdit.newText}';

  TextReplacement getSingleTextEdit() => _textEdit;

  @override
  InlineCompletionItem withIdentity(InlineSuggestionIdentity identity) {
    return InlineCompletionItem._(_edit, _trimmedEdit, _textEdit, _originalRange,
        snippetInfo, additionalTextEdits, _data, identity, hint, originalTextRef);
  }

  @override
  InlineCompletionItem? withEdit(StringEdit textModelEdit, dynamic textModel) {
    // If the edit is to a different model than our target, it's a noop.
    if (!originalTextRef.targets(textModel)) {
      return this; // unchanged
    }

    final List<OffsetRange> newEditRange =
        applyEditsToRanges(<OffsetRange>[_edit.replaceRange], textModelEdit);
    if (newEditRange.isEmpty) {
      return null;
    }
    final StringReplacement newEdit =
        StringReplacement(newEditRange[0], _textEdit.text);
    final PositionOffsetTransformerBase positionOffsetTransformer =
        getPositionOffsetTransformerFromTextModel(textModel);
    final TextReplacement newTextEdit =
        positionOffsetTransformer.getTextReplacement(newEdit);

    InlineSuggestHint? newDisplayLocation = hint;
    if (newDisplayLocation != null) {
      newDisplayLocation =
          newDisplayLocation.withEdit(textModelEdit, positionOffsetTransformer);
      if (newDisplayLocation == null) {
        return null;
      }
    }

    final StringReplacement trimmedEdit =
        newEdit.removeCommonSuffixAndPrefix(textModel.getValue());

    return InlineCompletionItem._(newEdit, trimmedEdit, newTextEdit,
        _originalRange, snippetInfo, additionalTextEdits, _data, identity,
        newDisplayLocation, originalTextRef);
  }

  @override
  bool canBeReused(dynamic model, Position position) {
    final Range updatedRange = _textEdit.range;
    final bool result = updatedRange.containsPosition(position) &&
        isVisible(model, position) &&
        TextLength.ofRange(updatedRange)
            .isGreaterThanOrEqualTo(TextLength.ofRange(_originalRange));
    return result;
  }

  bool isVisible(dynamic model, Position cursorPosition) {
    final TextReplacement singleTextEdit = getSingleTextEdit();
    return inlineCompletionIsVisible(singleTextEdit, _originalRange,
        model as ITextModelForInlineCompletionIsVisible, cursorPosition);
  }

  @override
  editKind.InlineSuggestionEditKind? computeEditKind(dynamic model) {
    return editKind.computeEditKind(
        StringEdit(<StringReplacement>[_edit]), model as editKind.IEditKindTextModel);
  }

  Range get editRange => getSingleTextEdit().range;

  String get insertText => getSingleTextEdit().text;
}

/// 1:1: `export class InlineEditItem`.
class InlineEditItem extends InlineSuggestionItem {
  InlineEditItem._(
    this._action,
    InlineSuggestData data,
    InlineSuggestionIdentity identity,
    this._edits,
    InlineSuggestHint? hint,
    this._lastChangePartOfInlineEdit,
    this._inlineEditModelVersion,
    TextModelValueReference originalTextRef,
  ) : super(data, identity, hint, originalTextRef);

  static InlineEditItem createForTest(
      TextModelValueReference textModel, Range range, String newText) {
    final IInlineSuggestDataAction action = IInlineSuggestDataActionEdit(
      range: range,
      insertText: newText,
      snippetInfo: null,
      uri: textModel.uri,
      alternativeAction: null,
    );
    return InlineEditItem.create(
        InlineSuggestData.createForTest(action, textModel.uri), textModel);
  }

  static InlineEditItem create(
    InlineSuggestData data,
    TextModelValueReference textModel, [
    bool shouldDiffEdit = true,
  ]) {
    InlineSuggestionAction? action;
    List<SingleUpdatedNextEdit> edits = <SingleUpdatedNextEdit>[];
    final IInlineSuggestDataAction? dataAction = data.action;
    if (dataAction is IInlineSuggestDataActionEdit) {
      final StringEdit offsetEdit = shouldDiffEdit
          ? getDiffedStringEdit(textModel, dataAction.range, dataAction.insertText)
          : getStringEdit(textModel, dataAction.range, dataAction.insertText);
      final TextEdit textEdit = TextEdit.fromStringEdit(offsetEdit, textModel);
      final TextReplacement singleTextEdit = offsetEdit.replacements.isEmpty
          ? TextReplacement(Range(1, 1, 1, 1), '')
          : textEdit.toReplacement(textModel);

      edits = offsetEdit.replacements.map((StringReplacement edit) {
        final Range replacedRange = Range.fromPositions(
            textModel.getPositionAt(edit.replaceRange.start),
            end: textModel.getTransformer()
                .getPosition(edit.replaceRange.endExclusive));
        final String replacedText = textModel.getValueInRange(replacedRange);
        return SingleUpdatedNextEdit.create(edit, replacedText);
      }).toList();

      action = IInlineSuggestionActionEdit(
        snippetInfo: dataAction.snippetInfo,
        stringEdit: offsetEdit,
        textReplacement: singleTextEdit,
        alternativeAction: dataAction.alternativeAction,
        target: textModel,
      );
    } else if (dataAction is IInlineSuggestDataActionJumpTo) {
      action = IInlineSuggestionActionJumpTo(
        position: dataAction.position,
        offset: textModel.getTransformer().getOffset(dataAction.position),
        target: textModel,
      );
    } else {
      action = null;
      if (data.hint == null) {
        throw BugIndicatingError(
            'InlineEditItem: action is undefined and no hint is provided');
      }
    }

    final InlineSuggestionIdentity identity = InlineSuggestionIdentity();

    final InlineSuggestHint? hint =
        data.hint != null ? InlineSuggestHint.create(data.hint!) : null;
    return InlineEditItem._(action, data, identity, edits, hint, false,
        textModel.getVersionId(), textModel);
  }

  @override
  final bool isInlineEdit = true;

  final SnippetInfo? snippetInfo = null;
  final List<Object> additionalTextEdits = <Object>[];

  final InlineSuggestionAction? _action;
  final List<SingleUpdatedNextEdit> _edits;
  final bool _lastChangePartOfInlineEdit;
  final int _inlineEditModelVersion;

  int get updatedEditModelVersion => _inlineEditModelVersion;

  @override
  InlineSuggestionAction? get action => _action;

  @override
  InlineEditItem withIdentity(InlineSuggestionIdentity identity) {
    return InlineEditItem._(_action, _data, identity, _edits, hint,
        _lastChangePartOfInlineEdit, _inlineEditModelVersion, originalTextRef);
  }

  @override
  bool canBeReused(dynamic model, Position position) {
    return _lastChangePartOfInlineEdit &&
        updatedEditModelVersion == (model.getVersionId() as int);
  }

  @override
  InlineEditItem? withEdit(StringEdit textModelChanges, dynamic textModel) {
    if (!originalTextRef.targets(textModel)) {
      return this; // unchanged
    }
    final InlineEditItem? edit =
        _applyTextModelChanges(textModelChanges, _edits, textModel);
    return edit;
  }

  InlineEditItem? _applyTextModelChanges(StringEdit textModelChanges,
      List<SingleUpdatedNextEdit> edits, dynamic textModel) {
    final PositionOffsetTransformerBase positionOffsetTransformer =
        getPositionOffsetTransformerFromTextModel(textModel);

    bool lastChangePartOfInlineEdit = false;
    int inlineEditModelVersion = _inlineEditModelVersion;
    InlineSuggestionAction? newAction;

    final TextModelValueReference updatedTarget =
        TextModelValueReference.snapshot(textModel);

    final InlineSuggestionAction? currentAction = action;
    if (currentAction is IInlineSuggestionActionEdit) {
      edits = edits
          .map((SingleUpdatedNextEdit innerEdit) =>
              innerEdit.applyTextModelChanges(textModelChanges))
          .toList();

      if (edits.any((SingleUpdatedNextEdit edit) => edit.edit == null)) {
        return null; // change is invalid, drop the completion
      }

      final int? newTextModelVersion = textModel.getVersionId() as int?;
      lastChangePartOfInlineEdit =
          edits.any((SingleUpdatedNextEdit edit) => edit.lastChangeUpdatedEdit);
      if (lastChangePartOfInlineEdit) {
        inlineEditModelVersion = newTextModelVersion ?? -1;
      }

      if (newTextModelVersion == null ||
          inlineEditModelVersion + 20 < newTextModelVersion) {
        return null; // ignored for a while, remove it
      }

      edits = edits
          .where((SingleUpdatedNextEdit innerEdit) =>
              !(innerEdit.edit!.replaceRange.isEmpty &&
                  innerEdit.edit!.newText.isEmpty))
          .toList();
      if (edits.isEmpty) {
        return null; // typed by the user
      }

      final StringEdit newEdit = StringEdit(
          edits.map((SingleUpdatedNextEdit edit) => edit.edit!).toList());

      final TextReplacement newTextEdit = positionOffsetTransformer
          .getTextEdit(newEdit)
          .toReplacement(TextModelText(textModel));

      newAction = IInlineSuggestionActionEdit(
        textReplacement: newTextEdit,
        snippetInfo: snippetInfo,
        stringEdit: newEdit,
        alternativeAction: currentAction.alternativeAction,
        target: updatedTarget,
      );
    } else if (currentAction is IInlineSuggestionActionJumpTo) {
      final int jumpToOffset = currentAction.offset;
      final int? newJumpToOffset =
          _applyToOffsetOrUndefined(textModelChanges, jumpToOffset);
      if (newJumpToOffset == null) {
        return null;
      }
      final Position newJumpToPosition =
          positionOffsetTransformer.getPosition(newJumpToOffset);

      newAction = IInlineSuggestionActionJumpTo(
        position: newJumpToPosition,
        offset: newJumpToOffset,
        target: updatedTarget,
      );
    } else {
      newAction = null;
    }

    InlineSuggestHint? newDisplayLocation = hint;
    if (newDisplayLocation != null) {
      newDisplayLocation =
          newDisplayLocation.withEdit(textModelChanges, positionOffsetTransformer);
      if (newDisplayLocation == null) {
        return null;
      }
    }

    return InlineEditItem._(newAction, _data, identity, edits, newDisplayLocation,
        lastChangePartOfInlineEdit, inlineEditModelVersion, updatedTarget);
  }

  @override
  editKind.InlineSuggestionEditKind? computeEditKind(dynamic model) {
    final InlineSuggestionAction? a = action;
    final StringEdit? edit = a is IInlineSuggestionActionEdit ? a.stringEdit : null;
    if (edit == null) {
      return null;
    }
    return editKind.computeEditKind(edit, model as editKind.IEditKindTextModel);
  }
}

int? _applyToOffsetOrUndefined(StringEdit edit, int offset) {
  int delta = 0;
  for (final StringReplacement r in edit.replacements) {
    final int start = r.replaceRange.start;
    final int end = r.replaceRange.endExclusive;
    if (offset < start) {
      break;
    }
    if (offset > end) {
      delta += r.newText.length - (end - start);
      continue;
    }
    if (offset == end) {
      delta += r.newText.length - (end - start);
      continue;
    }
    return null; // inside a replaced/deleted range
  }
  return offset + delta;
}

StringEdit getDiffedStringEdit(
    TextModelValueReference textModel, Range editRange, String replaceText) {
  final String eol = textModel.getEOL();
  final String editOriginalText = textModel.getValueOfRange(editRange);
  final String editReplaceText =
      replaceText.replaceAll(RegExp(r'\r\n|\r|\n'), eol);

  final LinesDiff lineDiffs = linesDiffComputers.getDefault().computeDiff(
        splitLines(editOriginalText),
        splitLines(editReplaceText),
        const ILinesDiffComputerOptions(
          ignoreTrimWhitespace: false,
          computeMoves: false,
          extendToSubwords: true,
          maxComputationTimeMs: 50,
        ),
      );

  final List<RangeMapping> innerChanges = <RangeMapping>[];
  for (final change in lineDiffs.changes) {
    if (change.innerChanges != null) {
      innerChanges.addAll(change.innerChanges!);
    }
  }

  Range addRangeToPos(Position pos, Range range) {
    final TextLength start = TextLength.fromPosition(range.getStartPosition());
    return TextLength.ofRange(range).createRange(start.addToPosition(pos));
  }

  final StringText modifiedText = StringText(editReplaceText);

  return StringEdit(innerChanges.map((RangeMapping c) {
    final Range rangeInModel =
        addRangeToPos(editRange.getStartPosition(), c.originalRange);
    final OffsetRange originalRange =
        textModel.getTransformer().getOffsetRange(rangeInModel);

    final String replaceText2 = modifiedText.getValueOfRange(c.modifiedRange);
    final StringReplacement edit = StringReplacement(originalRange, replaceText2);

    final String originalText = textModel.getValueOfRange(rangeInModel);
    return reshapeInlineEdit(edit, originalText, innerChanges.length, textModel);
  }).toList());
}

StringEdit getStringEdit(
    TextModelValueReference textModel, Range editRange, String replaceText) {
  return StringEdit(<StringReplacement>[
    StringReplacement(
        textModel.getTransformer().getOffsetRange(editRange), replaceText),
  ]);
}

class _ApplyChangesResult {
  _ApplyChangesResult(this.edit, this.editHasChanged);
  final StringReplacement edit;
  final bool editHasChanged;
}

/// 1:1: `class SingleUpdatedNextEdit`.
class SingleUpdatedNextEdit {
  SingleUpdatedNextEdit(this._edit, this._trimmedNewText, this._prefixLength,
      this._suffixLength,
      [this._lastChangeUpdatedEdit = false]);

  static SingleUpdatedNextEdit create(
      StringReplacement edit, String replacedText) {
    final int prefixLength = commonPrefixLength(edit.newText, replacedText);
    final int suffixLength = commonSuffixLength(edit.newText, replacedText);
    final String trimmedNewText =
        edit.newText.substring(prefixLength, edit.newText.length - suffixLength);
    return SingleUpdatedNextEdit(
        edit, trimmedNewText, prefixLength, suffixLength);
  }

  StringReplacement? _edit;
  String _trimmedNewText;
  int _prefixLength;
  int _suffixLength;
  bool _lastChangeUpdatedEdit;

  StringReplacement? get edit => _edit;
  bool get lastChangeUpdatedEdit => _lastChangeUpdatedEdit;

  SingleUpdatedNextEdit applyTextModelChanges(StringEdit textModelChanges) {
    final SingleUpdatedNextEdit c = _clone();
    c._applyTextModelChanges(textModelChanges);
    return c;
  }

  SingleUpdatedNextEdit _clone() {
    return SingleUpdatedNextEdit(_edit, _trimmedNewText, _prefixLength,
        _suffixLength, _lastChangeUpdatedEdit);
  }

  void _applyTextModelChanges(StringEdit textModelChanges) {
    _lastChangeUpdatedEdit = false;

    final StringReplacement? current = _edit;
    if (current == null) {
      throw BugIndicatingError('UpdatedInnerEdits: No edit to apply changes to');
    }

    final _ApplyChangesResult? result = _applyChanges(current, textModelChanges);
    if (result == null) {
      _edit = null;
      return;
    }
    _edit = result.edit;
    _lastChangeUpdatedEdit = result.editHasChanged;
  }

  _ApplyChangesResult? _applyChanges(
      StringReplacement edit, StringEdit textModelChanges) {
    int editStart = edit.replaceRange.start;
    int editEnd = edit.replaceRange.endExclusive;
    String editReplaceText = edit.newText;
    bool editHasChanged = false;

    final bool shouldPreserveEditShape = _prefixLength > 0 || _suffixLength > 0;

    for (int i = textModelChanges.replacements.length - 1; i >= 0; i--) {
      final StringReplacement change = textModelChanges.replacements[i];

      // INSERTIONS (only support inserting at start of edit).
      final bool isInsertion =
          change.newText.length > 0 && change.replaceRange.isEmpty;

      if (isInsertion &&
          !shouldPreserveEditShape &&
          change.replaceRange.start == editStart &&
          editReplaceText.startsWith(change.newText)) {
        editStart += change.newText.length;
        editReplaceText = editReplaceText.substring(change.newText.length);
        editEnd += change.newText.length;
        editHasChanged = true;
        continue;
      }

      if (isInsertion &&
          shouldPreserveEditShape &&
          change.replaceRange.start == editStart + _prefixLength &&
          _trimmedNewText.startsWith(change.newText)) {
        editEnd += change.newText.length;
        editHasChanged = true;
        _prefixLength += change.newText.length;
        _trimmedNewText = _trimmedNewText.substring(change.newText.length);
        continue;
      }

      // DELETIONS.
      final bool isDeletion =
          change.newText.length == 0 && change.replaceRange.length > 0;
      if (isDeletion &&
          change.replaceRange.start >= editStart + _prefixLength &&
          change.replaceRange.endExclusive <= editEnd - _suffixLength) {
        editEnd -= change.replaceRange.length;
        editHasChanged = true;
        continue;
      }

      // user did exactly the edit.
      if (change.equals(edit)) {
        editHasChanged = true;
        editStart = change.replaceRange.endExclusive;
        editReplaceText = '';
        continue;
      }

      // MOVE EDIT.
      if (change.replaceRange.start > editEnd) {
        continue;
      }
      if (change.replaceRange.endExclusive < editStart) {
        editStart += change.newText.length - change.replaceRange.length;
        editEnd += change.newText.length - change.replaceRange.length;
        continue;
      }

      // The change intersects the completion: drop the completion.
      return null;
    }

    // the resulting edit is a noop as the original and new text are the same.
    if (_trimmedNewText.isEmpty &&
        editStart + _prefixLength == editEnd - _suffixLength) {
      return _ApplyChangesResult(
          StringReplacement(
              OffsetRange(editStart + _prefixLength, editStart + _prefixLength),
              ''),
          true);
    }

    return _ApplyChangesResult(
        StringReplacement(OffsetRange(editStart, editEnd), editReplaceText),
        editHasChanged);
  }
}

StringReplacement reshapeInlineCompletion(
    StringReplacement edit, TextModelValueReference textModel) {
  // If the insertion is a multi line insertion starting on the next line,
  // move it forwards so that the multi line insertion starts on the current line.
  final String eol = textModel.getEOL();
  if (edit.replaceRange.isEmpty && edit.newText.contains(eol)) {
    edit = reshapeMultiLineInsertion(edit, textModel);
  }
  return edit;
}

StringReplacement reshapeInlineEdit(StringReplacement edit, String originalText,
    int totalInnerEdits, TextModelValueReference textModel) {
  // EOL are not properly trimmed by the diff algorithm (#12680).
  final String eol = textModel.getEOL();
  if (edit.newText.endsWith(eol) && originalText.endsWith(eol)) {
    edit = StringReplacement(edit.replaceRange.deltaEnd(-eol.length),
        edit.newText.substring(0, edit.newText.length - eol.length));
  }

  // INSERTION: if it ends with a new line and is inserted at the start of a
  // line which has text, move it to the end of the previous line if possible.
  if (totalInnerEdits == 1 && edit.replaceRange.isEmpty && edit.newText.contains(eol)) {
    final Position startPosition =
        textModel.getTransformer().getPosition(edit.replaceRange.start);
    final bool hasTextOnInsertionLine =
        textModel.getLineLength(startPosition.lineNumber) != 0;
    if (hasTextOnInsertionLine) {
      edit = reshapeMultiLineInsertion(edit, textModel);
    }
  }

  // The diff algorithm extended a simple edit to the entire word; shrink it
  // back to a simple edit if it is deletion/insertion only.
  if (totalInnerEdits == 1) {
    final int prefixLength = commonPrefixLength(originalText, edit.newText);
    final int suffixLength = commonSuffixLength(
        originalText.substring(prefixLength), edit.newText.substring(prefixLength));

    if (prefixLength + suffixLength == originalText.length) {
      return StringReplacement(
          edit.replaceRange.deltaStart(prefixLength).deltaEnd(-suffixLength),
          edit.newText.substring(prefixLength, edit.newText.length - suffixLength));
    }

    if (prefixLength + suffixLength == edit.newText.length) {
      return StringReplacement(
          edit.replaceRange.deltaStart(prefixLength).deltaEnd(-suffixLength), '');
    }
  }

  return edit;
}

StringReplacement reshapeMultiLineInsertion(
    StringReplacement edit, TextModelValueReference textModel) {
  if (!edit.replaceRange.isEmpty) {
    throw BugIndicatingError('Unexpected original range');
  }
  if (edit.replaceRange.start == 0) {
    return edit;
  }

  final String eol = textModel.getEOL();
  final Position startPosition =
      textModel.getTransformer().getPosition(edit.replaceRange.start);
  final int startColumn = startPosition.column;
  final int startLineNumber = startPosition.lineNumber;

  if (startColumn == 1 &&
      startLineNumber > 1 &&
      edit.newText.endsWith(eol) &&
      !edit.newText.startsWith(eol)) {
    return StringReplacement(edit.replaceRange.delta(-1),
        eol + edit.newText.substring(0, edit.newText.length - eol.length));
  }

  return edit;
}