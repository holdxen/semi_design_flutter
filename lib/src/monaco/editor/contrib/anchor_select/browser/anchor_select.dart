// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/anchor_select/browser/anchorSelect.ts
// (177 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../base/browser/ui/aria/aria.dart' show alert;
import '../../../../base/common/html_content.dart' show MarkdownString;
import '../../../../base/common/key_codes.dart' show KeyChord, KeyCode, KeyMod;
import '../../../../base/common/lifecycle.dart' show IDisposable;
import '../../../../nls.dart' show localize, localize2;
import '../../../../platform/contextkey/common/contextkey.dart'
    show IContextKey, IContextKeyServiceType, RawContextKey;
import '../../../../platform/keybinding/common/keybindings_registry.dart'
    show KeybindingWeight;
import '../../../browser/editor_extensions.dart'
    show
        EditorAction,
        EditorContributionInstantiation,
        IActionOptions,
        ICommandKeybindingsOptions,
        ServicesAccessor,
        registerEditorAction,
        registerEditorContribution;
import '../../../common/core/selection.dart' show Selection;
import '../../../common/editor_context_keys.dart' show EditorContextKeys;
import '../../../common/model.dart' show TrackedRangeStickiness;

/// 1:1: `export const SelectionAnchorSet`.
final RawContextKey<bool> SelectionAnchorSet =
    RawContextKey<bool>('selectionAnchorSet', false);

/// 1:1: `class SelectionAnchorController implements IEditorContribution`.
class SelectionAnchorController {
  SelectionAnchorController(this.editor, Object contextKeyService) {
    selectionAnchorSetContextKey =
        SelectionAnchorSet.bindTo(contextKeyService as IContextKeyServiceType);
    modelChangeListener = (editor as dynamic).onDidChangeModel(
        () => selectionAnchorSetContextKey.reset()) as IDisposable;
  }

  static const String ID = 'editor.contrib.selectionAnchorController';

  static SelectionAnchorController? get(Object editor) =>
      (editor as dynamic).getContribution(ID) as SelectionAnchorController?;

  final Object editor;
  late final IContextKey<bool> selectionAnchorSetContextKey;
  late final IDisposable modelChangeListener;

  String? decorationId;

  void setSelectionAnchor() {
    if ((editor as dynamic).hasModel()) {
      final Object position = (editor as dynamic).getPosition() as Object;
      (editor as dynamic).changeDecorations((Object accessor) {
        if (decorationId != null) {
          (accessor as dynamic).removeDecoration(decorationId);
        }
        decorationId = (accessor as dynamic).addDecoration(
          Selection.fromPositions(position as dynamic, end: position as dynamic),
          <String, Object?>{
            'description': 'selection-anchor',
            'stickiness': TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
            'hoverMessage':
                MarkdownString().appendText(localize('selectionAnchor', 'Selection Anchor')),
            'className': 'selection-anchor',
          },
        ) as String;
      });
      selectionAnchorSetContextKey.set(decorationId != null);
      alert(localize(
        'anchorSet',
        'Anchor set at {0}:{1}',
        <Object?>[(position as dynamic).lineNumber, (position as dynamic).column],
      ));
    }
  }

  void goToSelectionAnchor() {
    if ((editor as dynamic).hasModel() && decorationId != null) {
      final Object? anchorPosition = (editor as dynamic)
          .getModel()
          .getDecorationRange(decorationId);
      if (anchorPosition != null) {
        (editor as dynamic)
            .setPosition((anchorPosition as dynamic).getStartPosition());
      }
    }
  }

  void selectFromAnchorToCursor() {
    if ((editor as dynamic).hasModel() && decorationId != null) {
      final Object? start = (editor as dynamic)
          .getModel()
          .getDecorationRange(decorationId);
      if (start != null) {
        final Object end = (editor as dynamic).getPosition() as Object;
        (editor as dynamic).setSelection(Selection.fromPositions(
            (start as dynamic).getStartPosition(), end: end as dynamic));
        cancelSelectionAnchor();
      }
    }
  }

  void cancelSelectionAnchor() {
    if (decorationId != null) {
      final String id = decorationId!;
      (editor as dynamic).changeDecorations((Object accessor) {
        (accessor as dynamic).removeDecoration(id);
        decorationId = null;
      });
      selectionAnchorSetContextKey.set(false);
    }
  }

  void dispose() {
    cancelSelectionAnchor();
    modelChangeListener.dispose();
  }
}

class SetSelectionAnchor extends EditorAction {
  SetSelectionAnchor()
      : super(IActionOptions(
          id: 'editor.action.setSelectionAnchor',
          precondition: null,
          label: localize2('setSelectionAnchor', 'Set Selection Anchor'),
          kbOpts: ICommandKeybindingsOptions(
            kbExpr: EditorContextKeys.editorTextFocus,
            primary: KeyChord(KeyMod.CtrlCmd | KeyCode.KeyK,
                KeyMod.CtrlCmd | KeyCode.KeyB),
            weight: KeybindingWeight.EditorContrib,
          ),
        ));

  @override
  Future<void> run(
      ServicesAccessor accessor, Object editor, Object? args) async {
    SelectionAnchorController.get(editor)?.setSelectionAnchor();
  }
}

class GoToSelectionAnchor extends EditorAction {
  GoToSelectionAnchor()
      : super(IActionOptions(
          id: 'editor.action.goToSelectionAnchor',
          precondition: null,
          label: localize2('goToSelectionAnchor', 'Go to Selection Anchor'),
        ));

  @override
  Future<void> run(
      ServicesAccessor accessor, Object editor, Object? args) async {
    SelectionAnchorController.get(editor)?.goToSelectionAnchor();
  }
}

class SelectFromAnchorToCursor extends EditorAction {
  SelectFromAnchorToCursor()
      : super(IActionOptions(
          id: 'editor.action.selectFromAnchorToCursor',
          precondition: null,
          label: localize2(
              'selectFromAnchorToCursor', 'Select from Anchor to Cursor'),
          kbOpts: ICommandKeybindingsOptions(
            kbExpr: EditorContextKeys.editorTextFocus,
            primary: KeyChord(KeyMod.CtrlCmd | KeyCode.KeyK,
                KeyMod.CtrlCmd | KeyCode.KeyK),
            weight: KeybindingWeight.EditorContrib,
          ),
        ));

  @override
  Future<void> run(
      ServicesAccessor accessor, Object editor, Object? args) async {
    SelectionAnchorController.get(editor)?.selectFromAnchorToCursor();
  }
}

class CancelSelectionAnchor extends EditorAction {
  CancelSelectionAnchor()
      : super(IActionOptions(
          id: 'editor.action.cancelSelectionAnchor',
          precondition: null,
          label: localize2('cancelSelectionAnchor', 'Cancel Selection Anchor'),
          kbOpts: ICommandKeybindingsOptions(
            kbExpr: EditorContextKeys.editorTextFocus,
            primary: KeyCode.Escape,
            weight: KeybindingWeight.EditorContrib,
          ),
        ));

  @override
  Future<void> run(
      ServicesAccessor accessor, Object editor, Object? args) async {
    SelectionAnchorController.get(editor)?.cancelSelectionAnchor();
  }
}

/// 1:1: module-level registrations.
void registerAnchorSelect() {
  registerEditorContribution(SelectionAnchorController.ID,
      SelectionAnchorController, EditorContributionInstantiation.Lazy);
  registerEditorAction(() => SetSelectionAnchor());
  registerEditorAction(() => GoToSelectionAnchor());
  registerEditorAction(() => SelectFromAnchorToCursor());
  registerEditorAction(() => CancelSelectionAnchor());
}
