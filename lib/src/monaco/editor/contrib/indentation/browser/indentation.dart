// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/indentation/browser/indentation.ts
// @bfbf12b (653 lines). Translated 1:1. Do not refactor.
//
// Adaptations (minimal, erased-`ITextModel`/DI seams only):
//   - `ICodeEditor` is passed as `Object editor` and accessed dynamically
//     (mirrors this repo's convention for `EditorAction.run`).
//   - `ITextModel` is erased; local structural adapters (`_ModelAdapter`,
//     `_VirtualModel`, `_TokensModel`) forward to the real `TextModel` where a
//     nominal contract is required (`getReindentEditOperations`,
//     `getGoodIndentForLine`, `getIndentMetadata`,
//     `getStandardTokenTypeAtPosition`).
//   - `TextModel.isDisposed()` is `isModelDisposed()` in this port (same
//     adaptation as editor/contrib/wordHighlighter).
//   - `ITextModelUpdateOptions` carries named fields instead of a TS object
//     literal; `parseInt(label, 10)` is `int.parse(label)`.
//   - `ICommand` is erased at dispatch time (the cursor executor calls
//     `getEditOperations`/`computeCursorState` dynamically), so the command
//     classes do not implement a nominal interface.
//   - `setTimeout(..., 50)` is `Future<void>.delayed`.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart' show DisposableStore, IDisposable;
import '../../../../base/common/strings.dart' as strings;
import '../../../../nls.dart' show localize, localize2;
import '../../../../platform/commands/common/commands.dart'
    show ICommandMetadata;
import '../../../../platform/instantiation/common/instantiation.dart'
    show ServicesAccessor;
import '../../../../platform/quickinput/common/quickInput.dart'
    show IQuickInputService, IQuickInputServiceType;
import '../../../browser/editorExtensions.dart'
    show
        EditorAction,
        EditorContributionInstantiation,
        IActionOptions,
        registerEditorAction,
        registerEditorContribution;
import '../../../common/commands/commandInterfaces.dart'
    show ICursorStateComputerData, IEditOperationBuilder;
import '../../../common/commands/shiftCommand.dart' show ShiftCommand;
import '../../../common/config/editorOptions.dart'
    show EditorAutoIndentStrategy, EditorOption;
import '../../../common/core/editOperation.dart' show ISingleEditOperation;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show IRange, Range;
import '../../../common/core/selection.dart' show Selection;
import '../../../common/editorContextKeys.dart' show EditorContextKeys;
import '../../../common/encodedTokenAttributes.dart' show StandardTokenType;
import '../../../common/languages.dart' show TextEdit;
import '../../../common/languages/autoIndent.dart'
    show
        IIndentConverter,
        ITextModelForAutoIndent,
        IVirtualModel,
        getGoodIndentForLine,
        getIndentMetadata;
import '../../../common/languages/languageConfigurationRegistry.dart'
    show
        ILanguageConfigurationService,
        ILanguageConfigurationServiceForRegistry;
import '../../../common/languages/supports/indentRules.dart' show IndentConsts;
import '../../../common/model.dart'
    show TextModelResolvedOptions;
import '../../../common/model/textModel.dart' show ITextModelUpdateOptions;
import '../../../common/services/model.dart'
    show IModelService, IModelServiceType;
import '../../../common/tokens/lineTokens.dart'
    show
        ITextModel,
        ITokenizationTextModelPart,
        IViewLineTokens,
        getStandardTokenTypeAtPosition;
import '../../indentation/common/indentation.dart'
    show ITextModelForIndentation, getReindentEditOperations;
import '../../indentation/common/indentUtils.dart' as indentUtils;

// ---------------------------------------------------------------------------
// Structural adapters over the real `TextModel`.
// ---------------------------------------------------------------------------

/// 1:1: erased `ITextModel` for `../common/indentation.ts` +
/// `../common/autoIndent.ts`.
class _ModelAdapter
    implements ITextModelForIndentation, ITextModelForAutoIndent, IVirtualModel {
  _ModelAdapter(this._model);

  final Object _model;

  dynamic get _m => _model;

  @override
  int getLineCount() => _m.getLineCount() as int;

  @override
  String getLineContent(int lineNumber) => _m.getLineContent(lineNumber) as String;

  @override
  int getLineMaxColumn(int lineNumber) => _m.getLineMaxColumn(lineNumber) as int;

  @override
  String getLanguageId() => _m.getLanguageId() as String;

  @override
  String getLanguageIdAtPosition(int lineNumber, int column) =>
      _m.getLanguageIdAtPosition(lineNumber, column) as String;

  @override
  TextModelResolvedOptions getOptions() =>
      _m.getOptions() as TextModelResolvedOptions;

  @override
  Object get tokenization => _m.tokenization as Object;

  int getLineFirstNonWhitespaceColumn(int lineNumber) =>
      _m.getLineFirstNonWhitespaceColumn(lineNumber) as int;

  String getValueInRange(IRange range) => _m.getValueInRange(range) as String;
}

/// The ad-hoc `virtualModel` literal built inside `AutoIndentOnPaste.trigger`.
class _VirtualModel implements IVirtualModel {
  _VirtualModel(this._model, this._firstLineNumber, this._firstLineText);

  final Object _model;
  final int _firstLineNumber;
  final String _firstLineText;

  dynamic get _m => _model;

  @override
  dynamic get tokenization => _VirtualTokenization(this);

  @override
  String getLineContent(int lineNumber) => lineNumber == _firstLineNumber
      ? _firstLineText
      : _m.getLineContent(lineNumber) as String;

  @override
  int getLineMaxColumn(int lineNumber) => getLineContent(lineNumber).length + 1;

  @override
  String getLanguageId() => _m.getLanguageId() as String;

  @override
  String getLanguageIdAtPosition(int lineNumber, int column) =>
      _m.getLanguageIdAtPosition(lineNumber, column) as String;
}

class _VirtualTokenization {
  _VirtualTokenization(this._vm);

  final _VirtualModel _vm;

  Object getLineTokens(int lineNumber) =>
      ((_vm._model as dynamic).tokenization as dynamic)
          .getLineTokens(lineNumber) as Object;

  String getLanguageId() => _vm.getLanguageId();

  String getLanguageIdAtPosition(int lineNumber, int column) =>
      _vm.getLanguageIdAtPosition(lineNumber, column);

  void forceTokenization(int lineNumber) =>
      ((_vm._model as dynamic).tokenization as dynamic)
          .forceTokenization(lineNumber);
}

/// 1:1: erased `ITextModel` for `tokens/lineTokens.dart`'s
/// `getStandardTokenTypeAtPosition`.
class _TokensModel implements ITextModel {
  _TokensModel(this._model);

  final Object _model;

  dynamic get _m => _model;

  @override
  ITokenizationTextModelPart get tokenization =>
      _TokensTokenization(_m.tokenization as Object);

  @override
  String getLanguageId() => _m.getLanguageId() as String;

  @override
  int getLineLength(int lineNumber) => _m.getLineLength(lineNumber) as int;
}

class _TokensTokenization implements ITokenizationTextModelPart {
  _TokensTokenization(this._inner);

  final Object _inner;

  dynamic get _i => _inner;

  @override
  bool isCheapToTokenize(int lineNumber) =>
      _i.isCheapToTokenize(lineNumber) as bool;

  @override
  void forceTokenization(int lineNumber) => _i.forceTokenization(lineNumber);

  @override
  IViewLineTokens getLineTokens(int lineNumber) =>
      _i.getLineTokens(lineNumber) as IViewLineTokens;
}

/// 1:1: erased `TextEdit` literal produced in `AutoIndentOnPaste.trigger`.
class _TextEditImpl extends TextEdit {
  _TextEditImpl(this.range, this.text);

  @override
  final IRange range;

  @override
  final String text;
}

// ---------------------------------------------------------------------------
// Actions.
// ---------------------------------------------------------------------------

/// 1:1: `export class IndentationToSpacesAction extends EditorAction`
class IndentationToSpacesAction extends EditorAction {
  static const String ID = 'editor.action.indentationToSpaces';

  IndentationToSpacesAction()
      : super(IActionOptions(
          id: IndentationToSpacesAction.ID,
          label: localize2('indentationToSpaces', "Convert Indentation to Spaces"),
          precondition: EditorContextKeys.writable,
          metadata: ICommandMetadata(
            description: localize2('indentationToSpacesDescription',
                "Convert the tab indentation to spaces."),
          ),
        ));

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    final Object? model = (editor as dynamic).getModel() as Object?;
    if (model == null) {
      return;
    }
    final TextModelResolvedOptions modelOpts =
        (model as dynamic).getOptions() as TextModelResolvedOptions;
    final Selection? selection = (editor as dynamic).getSelection() as Selection?;
    if (selection == null) {
      return;
    }
    final IndentationToSpacesCommand command =
        IndentationToSpacesCommand(selection, modelOpts.tabSize.toInt());

    (editor as dynamic).pushUndoStop();
    (editor as dynamic).executeCommands(this.id, <Object>[command]);
    (editor as dynamic).pushUndoStop();

    (model as dynamic).updateOptions(ITextModelUpdateOptions(insertSpaces: true));
  }
}

/// 1:1: `export class IndentationToTabsAction extends EditorAction`
class IndentationToTabsAction extends EditorAction {
  static const String ID = 'editor.action.indentationToTabs';

  IndentationToTabsAction()
      : super(IActionOptions(
          id: IndentationToTabsAction.ID,
          label: localize2('indentationToTabs', "Convert Indentation to Tabs"),
          precondition: EditorContextKeys.writable,
          metadata: ICommandMetadata(
            description: localize2('indentationToTabsDescription',
                "Convert the spaces indentation to tabs."),
          ),
        ));

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    final Object? model = (editor as dynamic).getModel() as Object?;
    if (model == null) {
      return;
    }
    final TextModelResolvedOptions modelOpts =
        (model as dynamic).getOptions() as TextModelResolvedOptions;
    final Selection? selection = (editor as dynamic).getSelection() as Selection?;
    if (selection == null) {
      return;
    }
    final IndentationToTabsCommand command =
        IndentationToTabsCommand(selection, modelOpts.tabSize.toInt());

    (editor as dynamic).pushUndoStop();
    (editor as dynamic).executeCommands(this.id, <Object>[command]);
    (editor as dynamic).pushUndoStop();

    (model as dynamic)
        .updateOptions(ITextModelUpdateOptions(insertSpaces: false));
  }
}

/// 1:1: `export class ChangeIndentationSizeAction extends EditorAction`
class ChangeIndentationSizeAction extends EditorAction {
  ChangeIndentationSizeAction(
      this.insertSpaces, this.displaySizeOnly, IActionOptions opts)
      : super(opts);

  final bool insertSpaces;
  final bool displaySizeOnly;

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    final IQuickInputServiceType quickInputService =
        accessor.get(IQuickInputService) as IQuickInputServiceType;
    final IModelServiceType modelService =
        accessor.get(IModelService) as IModelServiceType;

    final Object? model = (editor as dynamic).getModel() as Object?;
    if (model == null) {
      return;
    }

    final Object creationOpts = modelService.getCreationOptions(
        (model as dynamic).getLanguageId() as String,
        (model as dynamic).uri,
        (model as dynamic).isForSimpleWidget as bool) as Object;
    final TextModelResolvedOptions modelOpts =
        (model as dynamic).getOptions() as TextModelResolvedOptions;
    final List<Map<String, Object?>> picks = <int>[1, 2, 3, 4, 5, 6, 7, 8]
        .map((int n) => <String, Object?>{
              'id': n.toString(),
              'label': n.toString(),
              // add description for tabSize value set in the configuration
              'description': (n == (creationOpts as dynamic).tabSize &&
                      n == modelOpts.tabSize
                  ? localize('configuredTabSize', "Configured Tab Size")
                  : n == (creationOpts as dynamic).tabSize
                      ? localize('defaultTabSize', "Default Tab Size")
                      : n == modelOpts.tabSize
                          ? localize('currentTabSize', "Current Tab Size")
                          : null),
            })
        .toList();

    // auto focus the tabSize set for the current editor
    final int autoFocusIndex =
        _minI(modelOpts.tabSize.toInt() - 1, 7);

    Future<void>.delayed(
        const Duration(milliseconds: 50), () {
      quickInputService.pick(picks, <String, Object?>{
        'placeHolder': localize(<String, Object?>{
          'key': 'selectTabWidth',
          'comment': <String>['Tab corresponds to the tab key'],
        }, "Select Tab Size for Current File"),
        'activeItem': picks[autoFocusIndex],
      }).then((Object? pick) {
        if (pick != null) {
          if (model != null && !_modelIsDisposed(model)) {
            final int pickedVal = int.parse((pick as dynamic).label as String);
            if (displaySizeOnly) {
              (model as dynamic).updateOptions(
                  ITextModelUpdateOptions(tabSize: pickedVal));
            } else {
              (model as dynamic).updateOptions(ITextModelUpdateOptions(
                tabSize: pickedVal,
                indentSize: pickedVal,
                insertSpaces: insertSpaces,
              ));
            }
          }
        }
      });
    });
  }
}

/// 1:1: `export class IndentUsingTabs extends ChangeIndentationSizeAction`
class IndentUsingTabs extends ChangeIndentationSizeAction {
  static const String ID = 'editor.action.indentUsingTabs';

  IndentUsingTabs()
      : super(
            false,
            false,
            IActionOptions(
              id: IndentUsingTabs.ID,
              label: localize2('indentUsingTabs', "Indent Using Tabs"),
              precondition: null,
              metadata: ICommandMetadata(
                description: localize2('indentUsingTabsDescription',
                    "Use indentation with tabs."),
              ),
            ));
}

/// 1:1: `export class IndentUsingSpaces extends ChangeIndentationSizeAction`
class IndentUsingSpaces extends ChangeIndentationSizeAction {
  static const String ID = 'editor.action.indentUsingSpaces';

  IndentUsingSpaces()
      : super(
            true,
            false,
            IActionOptions(
              id: IndentUsingSpaces.ID,
              label: localize2('indentUsingSpaces', "Indent Using Spaces"),
              precondition: null,
              metadata: ICommandMetadata(
                description: localize2('indentUsingSpacesDescription',
                    "Use indentation with spaces."),
              ),
            ));
}

/// 1:1: `export class ChangeTabDisplaySize extends ChangeIndentationSizeAction`
class ChangeTabDisplaySize extends ChangeIndentationSizeAction {
  static const String ID = 'editor.action.changeTabDisplaySize';

  ChangeTabDisplaySize()
      : super(
            true,
            true,
            IActionOptions(
              id: ChangeTabDisplaySize.ID,
              label: localize2('changeTabDisplaySize', "Change Tab Display Size"),
              precondition: null,
              metadata: ICommandMetadata(
                description: localize2('changeTabDisplaySizeDescription',
                    "Change the space size equivalent of the tab."),
              ),
            ));
}

/// 1:1: `export class DetectIndentation extends EditorAction`
class DetectIndentation extends EditorAction {
  static const String ID = 'editor.action.detectIndentation';

  DetectIndentation()
      : super(IActionOptions(
          id: DetectIndentation.ID,
          label:
              localize2('detectIndentation', "Detect Indentation from Content"),
          precondition: null,
          metadata: ICommandMetadata(
            description: localize2('detectIndentationDescription',
                "Detect the indentation from content."),
          ),
        ));

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    final IModelServiceType modelService =
        accessor.get(IModelService) as IModelServiceType;

    final Object? model = (editor as dynamic).getModel() as Object?;
    if (model == null) {
      return;
    }

    final Object creationOpts = modelService.getCreationOptions(
        (model as dynamic).getLanguageId() as String,
        (model as dynamic).uri,
        (model as dynamic).isForSimpleWidget as bool) as Object;
    (model as dynamic).detectIndentation(
        (creationOpts as dynamic).insertSpaces as bool,
        (creationOpts as dynamic).tabSize as int);
  }
}

/// 1:1: `export class ReindentLinesAction extends EditorAction`
class ReindentLinesAction extends EditorAction {
  ReindentLinesAction()
      : super(IActionOptions(
          id: 'editor.action.reindentlines',
          label: localize2('editor.reindentlines', "Reindent Lines"),
          precondition: EditorContextKeys.writable,
          metadata: ICommandMetadata(
            description: localize2('editor.reindentlinesDescription',
                "Reindent the lines of the editor."),
          ),
          canTriggerInlineEdits: true,
        ));

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    final ILanguageConfigurationServiceForRegistry languageConfigurationService =
        (accessor as dynamic).get(ILanguageConfigurationService)
            as ILanguageConfigurationServiceForRegistry;

    final Object? model = (editor as dynamic).getModel() as Object?;
    if (model == null) {
      return;
    }
    final List<ISingleEditOperation> edits = getReindentEditOperations(
        _ModelAdapter(model),
        languageConfigurationService,
        1,
        (model as dynamic).getLineCount() as int);
    if (edits.length > 0) {
      (editor as dynamic).pushUndoStop();
      (editor as dynamic).executeEdits(this.id, edits);
      (editor as dynamic).pushUndoStop();
    }
  }
}

/// 1:1: `export class ReindentSelectedLinesAction extends EditorAction`
class ReindentSelectedLinesAction extends EditorAction {
  ReindentSelectedLinesAction()
      : super(IActionOptions(
          id: 'editor.action.reindentselectedlines',
          label: localize2(
              'editor.reindentselectedlines', "Reindent Selected Lines"),
          precondition: EditorContextKeys.writable,
          metadata: ICommandMetadata(
            description: localize2('editor.reindentselectedlinesDescription',
                "Reindent the selected lines of the editor."),
          ),
          canTriggerInlineEdits: true,
        ));

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    final ILanguageConfigurationServiceForRegistry languageConfigurationService =
        (accessor as dynamic).get(ILanguageConfigurationService)
            as ILanguageConfigurationServiceForRegistry;

    final Object? model = (editor as dynamic).getModel() as Object?;
    if (model == null) {
      return;
    }

    final List<Selection>? selections =
        (editor as dynamic).getSelections() as List<Selection>?;
    if (selections == null) {
      return;
    }

    final List<ISingleEditOperation> edits = <ISingleEditOperation>[];

    for (final Selection selection in selections) {
      int startLineNumber = selection.startLineNumber;
      int endLineNumber = selection.endLineNumber;

      if (startLineNumber != endLineNumber && selection.endColumn == 1) {
        endLineNumber--;
      }

      if (startLineNumber == 1) {
        if (startLineNumber == endLineNumber) {
          continue;
        }
      } else {
        startLineNumber--;
      }

      final List<ISingleEditOperation> editOperations =
          getReindentEditOperations(_ModelAdapter(model),
              languageConfigurationService, startLineNumber, endLineNumber);
      edits.addAll(editOperations);
    }

    if (edits.length > 0) {
      (editor as dynamic).pushUndoStop();
      (editor as dynamic).executeEdits(this.id, edits);
      (editor as dynamic).pushUndoStop();
    }
  }
}

// ---------------------------------------------------------------------------
// AutoIndentOnPaste.
// ---------------------------------------------------------------------------

/// 1:1: `export class AutoIndentOnPasteCommand implements ICommand`
class AutoIndentOnPasteCommand {
  AutoIndentOnPasteCommand(List<TextEdit> edits, Selection initialSelection)
      : _initialSelection = initialSelection,
        _edits = <TextEdit>[],
        _selectionId = null {
    for (final TextEdit edit in edits) {
      if (edit.range != null && edit.text is String) {
        _edits.add(edit);
      }
    }
  }

  final List<TextEdit> _edits;
  final Selection _initialSelection;
  String? _selectionId;

  void getEditOperations(Object model, IEditOperationBuilder builder) {
    for (final TextEdit edit in _edits) {
      builder.addEditOperation(Range.lift(edit.range)!, edit.text);
    }

    bool selectionIsSet = false;
    if (_edits is List<TextEdit> &&
        _edits.length == 1 &&
        _initialSelection.isEmpty()) {
      if (_edits[0].range.startColumn == _initialSelection.endColumn &&
          _edits[0].range.startLineNumber == _initialSelection.endLineNumber) {
        selectionIsSet = true;
        _selectionId = builder.trackSelection(_initialSelection, true);
      } else if (_edits[0].range.endColumn ==
              _initialSelection.startColumn &&
          _edits[0].range.endLineNumber ==
              _initialSelection.startLineNumber) {
        selectionIsSet = true;
        _selectionId = builder.trackSelection(_initialSelection, false);
      }
    }

    if (!selectionIsSet) {
      _selectionId = builder.trackSelection(_initialSelection);
    }
  }

  Selection computeCursorState(Object model, ICursorStateComputerData helper) {
    return helper.getTrackedSelection(_selectionId!);
  }
}

/// 1:1: `export class AutoIndentOnPaste implements IEditorContribution`
class AutoIndentOnPaste {
  static const String ID = 'editor.contrib.autoIndentOnPaste';

  AutoIndentOnPaste(this.editor, this._languageConfigurationService) {
    callOnDispose.add((editor as dynamic).onDidChangeConfiguration(
        () => update()) as IDisposable);
    callOnDispose.add(
        (editor as dynamic).onDidChangeModel(() => update()) as IDisposable);
    callOnDispose.add((editor as dynamic)
        .onDidChangeModelLanguage(() => update()) as IDisposable);
  }

  final Object editor;
  final ILanguageConfigurationServiceForRegistry _languageConfigurationService;

  final DisposableStore callOnDispose = DisposableStore();
  final DisposableStore callOnModel = DisposableStore();

  void update() {
    // clean up
    callOnModel.clear();

    // we are disabled
    if (!((editor as dynamic).getOption(EditorOption.autoIndentOnPaste) as bool) ||
        ((editor as dynamic).getOption(EditorOption.autoIndent) as int) <
            EditorAutoIndentStrategy.Full) {
      return;
    }

    // no model
    if (!((editor as dynamic).hasModel() as bool)) {
      return;
    }

    callOnModel.add((editor as dynamic).onDidPaste((Object e) {
      trigger((e as dynamic).range as Range);
    }) as IDisposable);
  }

  void trigger(Range range) {
    final List<Selection>? selections =
        (editor as dynamic).getSelections() as List<Selection>?;
    if (selections == null || selections.length > 1) {
      return;
    }

    final Object? model = (editor as dynamic).getModel() as Object?;
    if (model == null) {
      return;
    }
    final bool containsOnlyWhitespace =
        rangeContainsOnlyWhitespaceCharacters(model, range);
    if (containsOnlyWhitespace) {
      return;
    }
    if (!((editor as dynamic).getOption(
                EditorOption.autoIndentOnPasteWithinString) as bool) &&
        isStartOrEndInString(model, range)) {
      return;
    }
    if (!((model as dynamic).tokenization as dynamic)
        .isCheapToTokenize(range.getStartPosition().lineNumber) as bool) {
      return;
    }
    final int autoIndent =
        (editor as dynamic).getOption(EditorOption.autoIndent) as int;
    final TextModelResolvedOptions modelOptions =
        (model as dynamic).getOptions() as TextModelResolvedOptions;
    final int tabSize = modelOptions.tabSize.toInt();
    final int indentSize = modelOptions.indentSize.toInt();
    final bool insertSpaces = modelOptions.insertSpaces;
    final List<TextEdit> textEdits = <TextEdit>[];

    final IIndentConverter indentConverter = _IndentConverterImpl(
      (String indentation) => ShiftCommand.shiftIndent(
          indentation, indentation.length + 1, tabSize, indentSize,
          insertSpaces),
      (String indentation) => ShiftCommand.unshiftIndent(
          indentation, indentation.length + 1, tabSize, indentSize,
          insertSpaces),
    );

    int startLineNumber = range.startLineNumber;

    String firstLineText =
        (model as dynamic).getLineContent(startLineNumber) as String;
    if (!RegExp(r'\S').hasMatch(_jsSubstring(firstLineText, 0, range.startColumn - 1))) {
      final String? indentOfFirstLine = getGoodIndentForLine(
          autoIndent,
          _ModelAdapter(model),
          (model as dynamic).getLanguageId() as String,
          startLineNumber,
          indentConverter,
          _languageConfigurationService);

      if (indentOfFirstLine != null) {
        final String oldIndentation = strings.getLeadingWhitespace(firstLineText);
        final int newSpaceCnt = indentUtils.getSpaceCnt(indentOfFirstLine, tabSize);
        final int oldSpaceCnt = indentUtils.getSpaceCnt(oldIndentation, tabSize);

        if (newSpaceCnt != oldSpaceCnt) {
          final String newIndent =
              indentUtils.generateIndent(newSpaceCnt, tabSize, insertSpaces);
          textEdits.add(_TextEditImpl(
            Range(startLineNumber, 1, startLineNumber, oldIndentation.length + 1),
            newIndent,
          ));
          firstLineText = newIndent +
              _jsSubstring(firstLineText, oldIndentation.length,
                  firstLineText.length);
        } else {
          final int? indentMetadata = getIndentMetadata(
              _ModelAdapter(model), startLineNumber,
              _languageConfigurationService);

          if (indentMetadata == 0 ||
              indentMetadata == IndentConsts.UNINDENT_MASK) {
            // we paste content into a line where only contains whitespaces
            // after pasting, the indentation of the first line is already correct
            // the first line doesn't match any indentation rule
            // then no-op.
            return;
          }
        }
      }
    }

    final int firstLineNumber = startLineNumber;

    // ignore empty or ignored lines
    while (startLineNumber < range.endLineNumber) {
      if (!RegExp(r'\S').hasMatch(
          (model as dynamic).getLineContent(startLineNumber + 1) as String)) {
        startLineNumber++;
        continue;
      }
      break;
    }

    if (startLineNumber != range.endLineNumber) {
      final _VirtualModel virtualModel =
          _VirtualModel(model, firstLineNumber, firstLineText);
      final String? indentOfSecondLine = getGoodIndentForLine(
          autoIndent,
          virtualModel,
          (model as dynamic).getLanguageId() as String,
          startLineNumber + 1,
          indentConverter,
          _languageConfigurationService);
      if (indentOfSecondLine != null) {
        final int newSpaceCntOfSecondLine =
            indentUtils.getSpaceCnt(indentOfSecondLine, tabSize);
        final int oldSpaceCntOfSecondLine = indentUtils.getSpaceCnt(
            strings.getLeadingWhitespace(
                (model as dynamic).getLineContent(startLineNumber + 1) as String),
            tabSize);

        if (newSpaceCntOfSecondLine != oldSpaceCntOfSecondLine) {
          final int spaceCntOffset =
              newSpaceCntOfSecondLine - oldSpaceCntOfSecondLine;
          for (int i = startLineNumber + 1; i <= range.endLineNumber; i++) {
            final String lineContent =
                (model as dynamic).getLineContent(i) as String;
            final String originalIndent =
                strings.getLeadingWhitespace(lineContent);
            final int originalSpacesCnt =
                indentUtils.getSpaceCnt(originalIndent, tabSize);
            final int newSpacesCnt = originalSpacesCnt + spaceCntOffset;
            final String newIndent = indentUtils.generateIndent(
                newSpacesCnt, tabSize, insertSpaces);

            if (newIndent != originalIndent) {
              textEdits.add(_TextEditImpl(
                Range(i, 1, i, originalIndent.length + 1),
                newIndent,
              ));
            }
          }
        }
      }
    }

    if (textEdits.length > 0) {
      (editor as dynamic).pushUndoStop();
      final AutoIndentOnPasteCommand cmd = AutoIndentOnPasteCommand(
          textEdits, (editor as dynamic).getSelection() as Selection);
      (editor as dynamic).executeCommand('autoIndentOnPaste', cmd);
      (editor as dynamic).pushUndoStop();
    }
  }

  bool rangeContainsOnlyWhitespaceCharacters(Object model, Range range) {
    bool lineContainsOnlyWhitespace(String content) =>
        content.trim().length == 0;
    bool containsOnlyWhitespace = true;
    if (range.startLineNumber == range.endLineNumber) {
      final String lineContent =
          (model as dynamic).getLineContent(range.startLineNumber) as String;
      final String linePart = _jsSubstring(
          lineContent, range.startColumn - 1, range.endColumn - 1);
      containsOnlyWhitespace = lineContainsOnlyWhitespace(linePart);
    } else {
      for (int i = range.startLineNumber; i <= range.endLineNumber; i++) {
        final String lineContent =
            (model as dynamic).getLineContent(i) as String;
        if (i == range.startLineNumber) {
          final String linePart =
              _jsSubstring(lineContent, range.startColumn - 1, lineContent.length);
          containsOnlyWhitespace = lineContainsOnlyWhitespace(linePart);
        } else if (i == range.endLineNumber) {
          final String linePart =
              _jsSubstring(lineContent, 0, range.endColumn - 1);
          containsOnlyWhitespace = lineContainsOnlyWhitespace(linePart);
        } else {
          containsOnlyWhitespace =
              (model as dynamic).getLineFirstNonWhitespaceColumn(i) == 0;
        }
        if (!containsOnlyWhitespace) {
          break;
        }
      }
    }
    return containsOnlyWhitespace;
  }

  void dispose() {
    callOnDispose.dispose();
    callOnModel.dispose();
  }
}

class _IndentConverterImpl implements IIndentConverter {
  _IndentConverterImpl(this._shift, this._unshift);

  final String Function(String) _shift;
  final String Function(String) _unshift;

  @override
  String shiftIndent(String indentation) => _shift(indentation);

  @override
  String unshiftIndent(String indentation) => _unshift(indentation);

  @override
  String normalizeIndentation(String indentation) => indentation;
}

bool isStartOrEndInString(Object model, Range range) {
  bool isPositionInString(Position position) {
    final int? tokenType =
        getStandardTokenTypeAtPosition(_TokensModel(model), position);
    return tokenType == StandardTokenType.string;
  }

  return isPositionInString(range.getStartPosition()) ||
      isPositionInString(range.getEndPosition());
}

void getIndentationEditOperations(
    Object model, IEditOperationBuilder builder, int tabSize, bool tabsToSpaces) {
  if ((model as dynamic).getLineCount() == 1 &&
      (model as dynamic).getLineMaxColumn(1) == 1) {
    // Model is empty
    return;
  }

  String spaces = '';
  for (int i = 0; i < tabSize; i++) {
    spaces += ' ';
  }

  final RegExp spacesRegExp = RegExp(spaces, caseSensitive: false);

  for (int lineNumber = 1,
          lineCount = (model as dynamic).getLineCount() as int;
      lineNumber <= lineCount;
      lineNumber++) {
    int lastIndentationColumn =
        (model as dynamic).getLineFirstNonWhitespaceColumn(lineNumber) as int;
    if (lastIndentationColumn == 0) {
      lastIndentationColumn =
          (model as dynamic).getLineMaxColumn(lineNumber) as int;
    }

    if (lastIndentationColumn == 1) {
      continue;
    }

    final Range originalIndentationRange =
        Range(lineNumber, 1, lineNumber, lastIndentationColumn);
    final String originalIndentation =
        (model as dynamic).getValueInRange(originalIndentationRange) as String;
    final String newIndentation = (tabsToSpaces
        ? originalIndentation.replaceAll(RegExp(r'\t'), spaces)
        : originalIndentation.replaceAll(spacesRegExp, '\t'));

    builder.addEditOperation(originalIndentationRange, newIndentation);
  }
}

/// 1:1: `export class IndentationToSpacesCommand implements ICommand`
class IndentationToSpacesCommand {
  IndentationToSpacesCommand(this.selection, this.tabSize);

  final Selection selection;
  int tabSize;
  String? selectionId;

  void getEditOperations(Object model, IEditOperationBuilder builder) {
    selectionId = builder.trackSelection(selection);
    getIndentationEditOperations(model, builder, tabSize, true);
  }

  Selection computeCursorState(Object model, ICursorStateComputerData helper) {
    return helper.getTrackedSelection(selectionId!);
  }
}

/// 1:1: `export class IndentationToTabsCommand implements ICommand`
class IndentationToTabsCommand {
  IndentationToTabsCommand(this.selection, this.tabSize);

  final Selection selection;
  int tabSize;
  String? selectionId;

  void getEditOperations(Object model, IEditOperationBuilder builder) {
    selectionId = builder.trackSelection(selection);
    getIndentationEditOperations(model, builder, tabSize, false);
  }

  Selection computeCursorState(Object model, ICursorStateComputerData helper) {
    return helper.getTrackedSelection(selectionId!);
  }
}

// ---------------------------------------------------------------------------
// Helpers (JS semantics used by the source).
// ---------------------------------------------------------------------------

/// JS `String.prototype.substring`: clamps to `[0, length]` and swaps the
/// bounds when `start > end`.
String _jsSubstring(String text, int start, int end) {
  int from = start < 0 ? 0 : (start > text.length ? text.length : start);
  int to = end < 0 ? 0 : (end > text.length ? text.length : end);
  if (from > to) {
    final int tmp = from;
    from = to;
    to = tmp;
  }
  return text.substring(from, to);
}

/// `Math.min(a, b)` for ints.
int _minI(int a, int b) => a < b ? a : b;

/// `ITextModel.isDisposed()`; this port's `TextModel` exposes
/// `isModelDisposed()` (plus a few model types that expose `isDisposed`).
bool _modelIsDisposed(Object model) {
  final dynamic m = model;
  try {
    return m.isModelDisposed() as bool;
  } catch (_) {
    return m.isDisposed() as bool;
  }
}

// ---------------------------------------------------------------------------
// Registrations (module load).
// ---------------------------------------------------------------------------
bool _indentationRegistered = false;

/// 1:1: module-load `registerEditorContribution` + `registerEditorAction` x8
/// (exposed explicitly, guarded against duplicate registration).
void registerIndentation() {
  if (_indentationRegistered) return;
  _indentationRegistered = true;
  registerEditorContribution(AutoIndentOnPaste.ID, AutoIndentOnPaste,
      EditorContributionInstantiation.BeforeFirstInteraction);
  registerEditorAction(() => IndentationToSpacesAction());
  registerEditorAction(() => IndentationToTabsAction());
  registerEditorAction(() => IndentUsingTabs());
  registerEditorAction(() => IndentUsingSpaces());
  registerEditorAction(() => ChangeTabDisplaySize());
  registerEditorAction(() => DetectIndentation());
  registerEditorAction(() => ReindentLinesAction());
  registerEditorAction(() => ReindentSelectedLinesAction());
}
