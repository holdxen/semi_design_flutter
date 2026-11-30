// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/word_operations/browser/wordOperations.ts
// @bfbf12b (540 lines). Translated 1:1. Do not refactor.
//
// Adaptations: erased services/editor/model interfaces are read via
// `as dynamic`; base commands come from editorExtensionsContracts.dart.
// ---------------------------------------------------------------------------

import '../../../../base/common/key_codes.dart' show KeyCode, KeyMod;
import '../../../../nls.dart' show localize, localize2;
import '../../../../platform/accessibility/common/accessibility.dart'
    show CONTEXT_ACCESSIBILITY_MODE_ENABLED;
import '../../../../platform/contextkey/common/contextkey.dart'
    show ContextKeyExpr, ContextKeyExpression;
import '../../../../platform/contextkey/common/contextkeys.dart'
    show IsWindowsContext;
import '../../../../platform/keybinding/common/keybindings_registry.dart'
    show KeybindingWeight;
import '../../../browser/editor_extensions_contracts.dart'
    show
        EditorAction,
        EditorCommand,
        ICommandOptions,
        ServicesAccessor,
        registerEditorAction,
        registerEditorCommand;
import '../../../common/commands/replace_command.dart' show ReplaceCommand;
import '../../../common/config/editor_options.dart' show EditorOption, EditorOptions;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show Range;
import '../../../common/core/selection.dart' show Selection;
import '../../../common/core/word_character_classifier.dart'
    show WordCharacterClassifier, getMapForWordSeparators;
import '../../../common/cursor/cursor_word_operations.dart'
    show
        DeleteWordContext,
        ITextModelForWordOperations,
        WordNavigationType,
        WordOperations;
import '../../../common/cursor_common.dart' show CursorState, ICursorSimpleModel;
import '../../../common/languages/language_configuration.dart' show AutoClosingPairs;
import '../../../common/cursor_events.dart' show CursorChangeReason;
import '../../../common/editor_common.dart' show ScrollType;
import '../../../common/editor_context_keys.dart' show EditorContextKeys;
import '../../../common/languages/language_configuration_registry.dart'
    show ILanguageConfigurationService;

/// 1:1: `interface MoveWordOptions`
class MoveWordOptions {
  MoveWordOptions({
    required this.inSelectionMode,
    required this.wordNavigationType,
    required this.id,
    this.precondition,
    this.kbOpts,
  });

  final bool inSelectionMode;
  final int wordNavigationType;
  final String id;
  final Object? precondition;
  final Map<String, Object?>? kbOpts;

  Map<String, Object?> toCommandOptions() => <String, Object?>{
        'inSelectionMode': inSelectionMode,
        'wordNavigationType': wordNavigationType,
        'id': id,
        'precondition': precondition,
        if (kbOpts != null) 'kbOpts': kbOpts,
      };
}

/// 1:1: `export abstract class MoveWordCommand`
abstract class MoveWordCommand extends EditorCommand {
  MoveWordCommand(MoveWordOptions opts)
      : _inSelectionMode = opts.inSelectionMode,
        _wordNavigationType = opts.wordNavigationType,
        super(opts.toCommandOptions());

  final bool _inSelectionMode;
  final int _wordNavigationType;

  Position move(
    Object wordSeparators,
    Object model,
    Position position,
    int wordNavigationType,
    bool hasMulticursor,
  );

  @override
  void runEditorCommand(Object accessor, Object editor, [Object? args]) {
    if (!((editor as dynamic).hasModel() as bool)) {
      return;
    }
    final Object wordSeparators = getMapForWordSeparators(
        (editor as dynamic).getOption(EditorOption.wordSeparators) as String,
        ((editor as dynamic)
                .getOption(EditorOption.wordSegmenterLocales) as List)
            .cast<String>());
    final Object model = (editor as dynamic).getModel() as Object;
    final List<Selection> selections =
        ((editor as dynamic).getSelections() as List).cast<Selection>();
    final bool hasMulticursor = selections.length > 1;
    final List<Selection> result = selections.map((Selection sel) {
      final Position inPosition =
          Position(sel.positionLineNumber, sel.positionColumn);
      final Position outPosition = move(wordSeparators, model, inPosition,
          _wordNavigationType, hasMulticursor);
      return _moveTo(sel, outPosition, _inSelectionMode);
    }).toList();

    (model as dynamic).pushStackElement();
    final Object viewModel = _getViewModelOf(editor);
    (viewModel as dynamic).setCursorStates(
        'moveWordCommand',
        CursorChangeReason.Explicit,
        result.map((Selection r) => CursorState.fromModelSelection(r)).toList());
    if (result.length == 1) {
      final Position pos =
          Position(result[0].positionLineNumber, result[0].positionColumn);
      (editor as dynamic).revealPosition(pos, ScrollType.Smooth);
    }
  }

  Selection _moveTo(Selection from, Position to, bool inSelectionMode) {
    if (inSelectionMode) {
      // move just position
      return Selection(
        from.selectionStartLineNumber,
        from.selectionStartColumn,
        to.lineNumber,
        to.column,
      );
    } else {
      // move everything
      return Selection(to.lineNumber, to.column, to.lineNumber, to.column);
    }
  }
}

/// 1:1: `export class WordLeftCommand`
class WordLeftCommand extends MoveWordCommand {
  WordLeftCommand(MoveWordOptions opts) : super(opts);

  @override
  Position move(
    Object wordSeparators,
    Object model,
    Position position,
    int wordNavigationType,
    bool hasMulticursor,
  ) =>
      WordOperations.moveWordLeft(
          wordSeparators as WordCharacterClassifier,
          model as ICursorSimpleModel,
          position,
          wordNavigationType,
          hasMulticursor);
}

/// 1:1: `export class WordRightCommand`
class WordRightCommand extends MoveWordCommand {
  WordRightCommand(MoveWordOptions opts) : super(opts);

  @override
  Position move(
    Object wordSeparators,
    Object model,
    Position position,
    int wordNavigationType,
    bool hasMulticursor,
  ) =>
      WordOperations.moveWordRight(wordSeparators as WordCharacterClassifier,
          model as ICursorSimpleModel, position, wordNavigationType);
}

/// 1:1: `export interface DeleteWordOptions`
class DeleteWordOptions {
  DeleteWordOptions({
    required this.whitespaceHeuristics,
    required this.wordNavigationType,
    required this.id,
    this.precondition,
    this.kbOpts,
  });

  final bool whitespaceHeuristics;
  final int wordNavigationType;
  final String id;
  final Object? precondition;
  final Map<String, Object?>? kbOpts;

  Map<String, Object?> toCommandOptions() => <String, Object?>{
        'whitespaceHeuristics': whitespaceHeuristics,
        'wordNavigationType': wordNavigationType,
        'id': id,
        'precondition': precondition,
        'canTriggerInlineEdits': true,
        if (kbOpts != null) 'kbOpts': kbOpts,
      };
}

/// 1:1: `export abstract class DeleteWordCommand`
abstract class DeleteWordCommand extends EditorCommand {
  DeleteWordCommand(DeleteWordOptions opts)
      : _whitespaceHeuristics = opts.whitespaceHeuristics,
        _wordNavigationType = opts.wordNavigationType,
        super(opts.toCommandOptions());

  final bool _whitespaceHeuristics;
  final int _wordNavigationType;

  Range delete(DeleteWordContext ctx, int wordNavigationType);

  @override
  void runEditorCommand(Object accessor, Object editor, [Object? args]) {
    final Object? languageConfigurationService =
        (accessor as dynamic?)?.get(ILanguageConfigurationService) as Object?;

    if (!((editor as dynamic).hasModel() as bool) ||
        languageConfigurationService == null) {
      return;
    }
    final Object wordSeparators = getMapForWordSeparators(
        (editor as dynamic).getOption(EditorOption.wordSeparators) as String,
        ((editor as dynamic)
                .getOption(EditorOption.wordSegmenterLocales) as List)
            .cast<String>());
    final Object model = (editor as dynamic).getModel() as Object;
    final List<Selection> selections =
        ((editor as dynamic).getSelections() as List).cast<Selection>();
    final String autoClosingBrackets =
        (editor as dynamic).getOption(EditorOption.autoClosingBrackets) as String;
    final String autoClosingQuotes =
        (editor as dynamic).getOption(EditorOption.autoClosingQuotes) as String;
    final Object autoClosingPairs = (languageConfigurationService as dynamic)
        .getLanguageConfiguration((model as dynamic).getLanguageId())
        .getAutoClosingPairs() as Object;
    final Object viewModel = _getViewModelOf(editor);

    final List<Object?> commands = selections.map((Selection sel) {
      final Range deleteRange = delete(
        DeleteWordContext(
          wordSeparators: wordSeparators as WordCharacterClassifier? ??
              getMapForWordSeparators('', <String>[]),
          model: model as ITextModelForWordOperations,
          selection: sel,
          whitespaceHeuristics: _whitespaceHeuristics,
          autoClosingDelete:
              (editor as dynamic).getOption(EditorOption.autoClosingDelete) as String,
          autoClosingBrackets: autoClosingBrackets,
          autoClosingQuotes: autoClosingQuotes,
          autoClosingPairs: autoClosingPairs as AutoClosingPairs,
          autoClosedCharacters: ((viewModel as dynamic)
                      .getCursorAutoClosedCharacters() as List)
                  .cast<Range>(),
        ),
        _wordNavigationType,
      );
      return ReplaceCommand(deleteRange, '');
    }).toList();

    (editor as dynamic).pushUndoStop();
    (editor as dynamic).executeCommands(id, commands);
    (editor as dynamic).pushUndoStop();
  }
}

/// 1:1: `export class DeleteWordLeftCommand`
abstract class DeleteWordLeftCommand extends DeleteWordCommand {
  DeleteWordLeftCommand(DeleteWordOptions opts) : super(opts);

  @override
  Range delete(DeleteWordContext ctx, int wordNavigationType) {
    final Range? r = WordOperations.deleteWordLeft(ctx, wordNavigationType);
    if (r != null) {
      return r;
    }
    return Range(1, 1, 1, 1);
  }
}

/// 1:1: `export class DeleteWordRightCommand`
abstract class DeleteWordRightCommand extends DeleteWordCommand {
  DeleteWordRightCommand(DeleteWordOptions opts) : super(opts);

  @override
  Range delete(DeleteWordContext ctx, int wordNavigationType) {
    final Range? r = WordOperations.deleteWordRight(ctx, wordNavigationType);
    if (r != null) {
      return r;
    }
    final int lineCount = ctx.model.getLineCount();
    final int maxColumn = ctx.model.getLineMaxColumn(lineCount);
    return Range(lineCount, maxColumn, lineCount, maxColumn);
  }
}

/// 1:1: `export class DeleteInsideWord`
class DeleteInsideWord extends EditorAction {
  late final Map<String, Object?> _options;

  DeleteInsideWord() {
    _options = <String, Object?>{
          'id': 'deleteInsideWord',
          'precondition': EditorContextKeys.writable,
          'label': localize2('deleteInsideWord', 'Delete Word'),
          'metadata': <String, Object?>{
            'description': localize2(
                'deleteInsideWord.description', 'Delete the word at the cursor'),
            'args': <Object?>[
              <String, Object?>{
                'name': 'args',
                'schema': <String, Object?>{
                  'type': 'object',
                  'properties': <String, Object?>{
                    'onlyWord': <String, Object?>{
                      'type': 'boolean',
                      'default': false,
                      'description': localize(
                          'deleteInsideWord.args.onlyWord',
                          'Delete only the word and leave surrounding whitespace'),
                    },
                  },
                },
              },
            ],
          },
    };
  }

  @override
  String get id => 'deleteInsideWord';

  @override
  Object get label => localize2('deleteInsideWord', 'Delete Word');

  @override
  Object? get precondition => EditorContextKeys.writable;

  @override
  void run(Object accessor, Object editor, [Object? args]) {
    if (!((editor as dynamic).hasModel() as bool)) {
      return;
    }

    final bool onlyWord = args is Map &&
        (args['onlyWord'] as bool? ?? false);
    final Object wordSeparators = getMapForWordSeparators(
        (editor as dynamic).getOption(EditorOption.wordSeparators) as String,
        ((editor as dynamic)
                .getOption(EditorOption.wordSegmenterLocales) as List)
            .cast<String>());
    final Object model = (editor as dynamic).getModel() as Object;
    final List<Selection> selections =
        ((editor as dynamic).getSelections() as List).cast<Selection>();

    final List<Object?> commands = selections.map((Selection sel) {
      final Range deleteRange = WordOperations.deleteInsideWord(
          wordSeparators as WordCharacterClassifier,
          model as ITextModelForWordOperations,
          sel,
          onlyWord);
      return ReplaceCommand(deleteRange, '');
    }).toList();

    (editor as dynamic).pushUndoStop();
    (editor as dynamic).executeCommands(id, commands);
    (editor as dynamic).pushUndoStop();
  }
}

/// 1:1: module-level registrations (exposed as a function in Dart).
void registerWordOperations() {
  registerEditorCommand(CursorWordStartLeft());
  registerEditorCommand(CursorWordEndLeft());
  registerEditorCommand(CursorWordLeft());
  registerEditorCommand(CursorWordStartLeftSelect());
  registerEditorCommand(CursorWordEndLeftSelect());
  registerEditorCommand(CursorWordLeftSelect());
  registerEditorCommand(CursorWordStartRight());
  registerEditorCommand(CursorWordEndRight());
  registerEditorCommand(CursorWordRight());
  registerEditorCommand(CursorWordStartRightSelect());
  registerEditorCommand(CursorWordEndRightSelect());
  registerEditorCommand(CursorWordRightSelect());
  registerEditorCommand(CursorWordAccessibilityLeft());
  registerEditorCommand(CursorWordAccessibilityLeftSelect());
  registerEditorCommand(CursorWordAccessibilityRight());
  registerEditorCommand(CursorWordAccessibilityRightSelect());
  registerEditorCommand(DeleteWordStartLeft());
  registerEditorCommand(DeleteWordEndLeft());
  registerEditorCommand(DeleteWordLeft());
  registerEditorCommand(DeleteWordStartRight());
  registerEditorCommand(DeleteWordEndRight());
  registerEditorCommand(DeleteWordRight());
  registerEditorAction(DeleteInsideWord);
}


Map<String, Object?> _kb(int primary, {int? macPrimary}) => <String, Object?>{
      'kbExpr': EditorContextKeys.textInputFocus,
      'primary': primary,
      if (macPrimary != null)
        'mac': <String, Object?>{'primary': macPrimary},
      'weight': KeybindingWeight.EditorContrib,
    };

Map<String, Object?> _accessibilityKb(int primary, {int? macPrimary}) =>
    <String, Object?>{
      'kbExpr': ContextKeyExpr.and(<ContextKeyExpression?>[
            EditorContextKeys.textInputFocus,
            ContextKeyExpr.and(<ContextKeyExpression?>[
              CONTEXT_ACCESSIBILITY_MODE_ENABLED,
              IsWindowsContext,
            ])?.negate(),
          ]),
      'primary': primary,
      if (macPrimary != null)
        'mac': <String, Object?>{'primary': macPrimary},
      'weight': KeybindingWeight.EditorContrib,
    };

class CursorWordStartLeft extends WordLeftCommand {
  CursorWordStartLeft()
      : super(MoveWordOptions(
          inSelectionMode: false,
          wordNavigationType: WordNavigationType.WordStart,
          id: 'cursorWordStartLeft',
          precondition: null));
}

class CursorWordEndLeft extends WordLeftCommand {
  CursorWordEndLeft()
      : super(MoveWordOptions(
          inSelectionMode: false,
          wordNavigationType: WordNavigationType.WordEnd,
          id: 'cursorWordEndLeft',
          precondition: null));
}

class CursorWordLeft extends WordLeftCommand {
  CursorWordLeft()
      : super(MoveWordOptions(
          inSelectionMode: false,
          wordNavigationType: WordNavigationType.WordStartFast,
          id: 'cursorWordLeft',
          precondition: null,
          kbOpts: _accessibilityKb(KeyMod.CtrlCmd | KeyCode.LeftArrow,
              macPrimary: KeyMod.Alt | KeyCode.LeftArrow)));
}

class CursorWordStartLeftSelect extends WordLeftCommand {
  CursorWordStartLeftSelect()
      : super(MoveWordOptions(
          inSelectionMode: true,
          wordNavigationType: WordNavigationType.WordStart,
          id: 'cursorWordStartLeftSelect',
          precondition: null));
}

class CursorWordEndLeftSelect extends WordLeftCommand {
  CursorWordEndLeftSelect()
      : super(MoveWordOptions(
          inSelectionMode: true,
          wordNavigationType: WordNavigationType.WordEnd,
          id: 'cursorWordEndLeftSelect',
          precondition: null));
}

class CursorWordLeftSelect extends WordLeftCommand {
  CursorWordLeftSelect()
      : super(MoveWordOptions(
          inSelectionMode: true,
          wordNavigationType: WordNavigationType.WordStartFast,
          id: 'cursorWordLeftSelect',
          precondition: null,
          kbOpts: _accessibilityKb(
              KeyMod.CtrlCmd | KeyMod.Shift | KeyCode.LeftArrow,
              macPrimary: KeyMod.Alt | KeyMod.Shift | KeyCode.LeftArrow)));
}

Object _defaultSeparators(Object classifier) => getMapForWordSeparators(
      EditorOptions.wordSeparators.defaultValue as String,
      (classifier as dynamic).intlSegmenterLocales as List<String>);

abstract class _AccessibilityWordLeftCommand extends WordLeftCommand {
  _AccessibilityWordLeftCommand(MoveWordOptions opts) : super(opts);

  @override
  Position move(Object wordSeparators, Object model, Position position,
          int wordNavigationType, bool hasMulticursor) =>
      super.move(_defaultSeparators(wordSeparators), model, position,
          wordNavigationType, hasMulticursor);
}

abstract class _AccessibilityWordRightCommand extends WordRightCommand {
  _AccessibilityWordRightCommand(MoveWordOptions opts) : super(opts);

  @override
  Position move(Object wordSeparators, Object model, Position position,
          int wordNavigationType, bool hasMulticursor) =>
      super.move(_defaultSeparators(wordSeparators), model, position,
          wordNavigationType, hasMulticursor);
}

class CursorWordAccessibilityLeft extends _AccessibilityWordLeftCommand {
  CursorWordAccessibilityLeft()
      : super(MoveWordOptions(
          inSelectionMode: false,
          wordNavigationType: WordNavigationType.WordAccessibility,
          id: 'cursorWordAccessibilityLeft',
          precondition: null));
}

class CursorWordAccessibilityLeftSelect extends _AccessibilityWordLeftCommand {
  CursorWordAccessibilityLeftSelect()
      : super(MoveWordOptions(
          inSelectionMode: true,
          wordNavigationType: WordNavigationType.WordAccessibility,
          id: 'cursorWordAccessibilityLeftSelect',
          precondition: null));
}

class CursorWordStartRight extends WordRightCommand {
  CursorWordStartRight()
      : super(MoveWordOptions(
          inSelectionMode: false,
          wordNavigationType: WordNavigationType.WordStart,
          id: 'cursorWordStartRight',
          precondition: null));
}

class CursorWordEndRight extends WordRightCommand {
  CursorWordEndRight()
      : super(MoveWordOptions(
          inSelectionMode: false,
          wordNavigationType: WordNavigationType.WordEnd,
          id: 'cursorWordEndRight',
          precondition: null,
          kbOpts: _accessibilityKb(KeyMod.CtrlCmd | KeyCode.RightArrow,
              macPrimary: KeyMod.Alt | KeyCode.RightArrow)));
}

class CursorWordRight extends WordRightCommand {
  CursorWordRight()
      : super(MoveWordOptions(
          inSelectionMode: false,
          wordNavigationType: WordNavigationType.WordEnd,
          id: 'cursorWordRight',
          precondition: null));
}

class CursorWordStartRightSelect extends WordRightCommand {
  CursorWordStartRightSelect()
      : super(MoveWordOptions(
          inSelectionMode: true,
          wordNavigationType: WordNavigationType.WordStart,
          id: 'cursorWordStartRightSelect',
          precondition: null));
}

class CursorWordEndRightSelect extends WordRightCommand {
  CursorWordEndRightSelect()
      : super(MoveWordOptions(
          inSelectionMode: true,
          wordNavigationType: WordNavigationType.WordEnd,
          id: 'cursorWordEndRightSelect',
          precondition: null,
          kbOpts: _accessibilityKb(
              KeyMod.CtrlCmd | KeyMod.Shift | KeyCode.RightArrow,
              macPrimary: KeyMod.Alt | KeyMod.Shift | KeyCode.RightArrow)));
}

class CursorWordRightSelect extends WordRightCommand {
  CursorWordRightSelect()
      : super(MoveWordOptions(
          inSelectionMode: true,
          wordNavigationType: WordNavigationType.WordEnd,
          id: 'cursorWordRightSelect',
          precondition: null));
}

class CursorWordAccessibilityRight extends _AccessibilityWordRightCommand {
  CursorWordAccessibilityRight()
      : super(MoveWordOptions(
          inSelectionMode: false,
          wordNavigationType: WordNavigationType.WordAccessibility,
          id: 'cursorWordAccessibilityRight',
          precondition: null));
}

class CursorWordAccessibilityRightSelect extends _AccessibilityWordRightCommand {
  CursorWordAccessibilityRightSelect()
      : super(MoveWordOptions(
          inSelectionMode: true,
          wordNavigationType: WordNavigationType.WordAccessibility,
          id: 'cursorWordAccessibilityRightSelect',
          precondition: null));
}

class DeleteWordStartLeft extends DeleteWordLeftCommand {
  DeleteWordStartLeft()
      : super(DeleteWordOptions(
          whitespaceHeuristics: false,
          wordNavigationType: WordNavigationType.WordStart,
          id: 'deleteWordStartLeft',
          precondition: EditorContextKeys.writable));
}

class DeleteWordEndLeft extends DeleteWordLeftCommand {
  DeleteWordEndLeft()
      : super(DeleteWordOptions(
          whitespaceHeuristics: false,
          wordNavigationType: WordNavigationType.WordEnd,
          id: 'deleteWordEndLeft',
          precondition: EditorContextKeys.writable));
}

class DeleteWordLeft extends DeleteWordLeftCommand {
  DeleteWordLeft()
      : super(DeleteWordOptions(
          whitespaceHeuristics: true,
          wordNavigationType: WordNavigationType.WordStart,
          id: 'deleteWordLeft',
          precondition: EditorContextKeys.writable,
          kbOpts: _kb(KeyMod.CtrlCmd | KeyCode.Backspace,
              macPrimary: KeyMod.Alt | KeyCode.Backspace)));
}

class DeleteWordStartRight extends DeleteWordRightCommand {
  DeleteWordStartRight()
      : super(DeleteWordOptions(
          whitespaceHeuristics: false,
          wordNavigationType: WordNavigationType.WordStart,
          id: 'deleteWordStartRight',
          precondition: EditorContextKeys.writable));
}

class DeleteWordEndRight extends DeleteWordRightCommand {
  DeleteWordEndRight()
      : super(DeleteWordOptions(
          whitespaceHeuristics: false,
          wordNavigationType: WordNavigationType.WordEnd,
          id: 'deleteWordEndRight',
          precondition: EditorContextKeys.writable));
}

class DeleteWordRight extends DeleteWordRightCommand {
  DeleteWordRight()
      : super(DeleteWordOptions(
          whitespaceHeuristics: true,
          wordNavigationType: WordNavigationType.WordEnd,
          id: 'deleteWordRight',
          precondition: EditorContextKeys.writable,
          kbOpts: _kb(KeyMod.CtrlCmd | KeyCode.Delete,
              macPrimary: KeyMod.Alt | KeyCode.Delete)));
}


Object _getViewModelOf(Object editor) {
  try {
    return (editor as dynamic)._getViewModel() as Object;
  } catch (_) {
    return (editor as dynamic).getViewModel() as Object;
  }
}
