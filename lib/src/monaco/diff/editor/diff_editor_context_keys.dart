// The diff editor's context keys.
//
// 1:1 reference: VS Code `bfbf12b35b9` (1.148.0):
//
//   * `diffEditorWidget.ts` `_contextKeyService` bindings:
//
//     ```ts
//     this._contextKeyService.createKey('isInDiffEditor', true);
//     bindContextKey(EditorContextKeys.isEmbeddedDiffEditor, ..., reader => this._options.isInEmbeddedEditor.read(reader));
//     bindContextKey(EditorContextKeys.comparingMovedCode, ..., reader => !!this._diffModel.read(reader)?.movedTextToCompare.read(reader));
//     bindContextKey(EditorContextKeys.diffEditorRenderSideBySideInlineBreakpointReached, ..., reader => this._options.couldShowInlineViewBecauseOfSize.read(reader));
//     bindContextKey(EditorContextKeys.diffEditorInlineMode, ..., reader => !this._options.renderSideBySide.read(reader));
//     bindContextKey(EditorContextKeys.diffEditorTemporaryInlineMode, ..., reader => this._options.temporaryInlineMode.read(reader));
//     bindContextKey(EditorContextKeys.diffEditorAutomaticRenderSideBySide, ..., reader => this._options.renderSideBySideInAutomaticMode.read(reader));
//     bindContextKey(EditorContextKeys.hasChanges, ..., reader => (diff.mappings.length ?? 0) > 0);
//     bindContextKey(EditorContextKeys.diffEditorOriginalWritable, ..., reader => this._options.originalEditable.read(reader));
//     bindContextKey(EditorContextKeys.diffEditorModifiedWritable, ..., reader => !this._options.readOnly.read(reader));
//     bindContextKey(EditorContextKeys.diffEditorOriginalUri, ..., reader => this._diffModel...original.uri.toString() ?? '');
//     bindContextKey(EditorContextKeys.diffEditorModifiedUri, ..., reader => this._diffModel...modified.uri.toString() ?? '');
//     ```
//
//   * `components/diffEditorEditors.ts` `isInDiffLeftEditor` /
//     `isInDiffRightEditor` (`createKey(..., editor.hasWidgetFocus())`, updated
//     on the inner editors' focus/blur events);
//   * `common/editorContextKeys.ts` for the key strings: `isInDiffEditor` is a
//     plain string key (the `inDiffEditor` RawContextKey is bound by the *code
//     editor* from its own `inDiffEditor` option, which upstream's
//     `_adjustOptionsForSubEditor` sets to `true` for both inner editors);
//   * `accessibleDiffViewerVisible` is declared in `editorContextKeys.ts`; the
//     accessible viewer contribution sets it while the viewer is visible.
//
// The port's inner editors are `MonacoEditorController`s and their own keys are
// applied by `MonacoEditorController.applyContextKeys`; this file adds the
// diff-editor-specific overlay. `MonacoDiffEditor.applyContextKeys` calls both.

import '../../commands/context_key_service.dart';

/// The values of the diff editor's context keys for one observable state.
///
/// Build one from the facade's current state (`MonacoDiffEditor.contextKeyValues`)
/// and hand it to [applyDiffEditorContextKeys]; the diff widget can build the
/// same values for its mounted view.
class DiffEditorContextKeyValues {
  const DiffEditorContextKeyValues({
    this.renderSideBySide = true,
    this.renderSideBySideInAutomaticMode = true,
    this.temporaryInlineMode = false,
    this.couldShowInlineViewBecauseOfSize = false,
    this.originalEditable = false,
    this.readOnly = false,
    this.hasChanges = false,
    this.isInEmbeddedEditor = false,
    this.isInDiffEditor = true,
    this.isInDiffLeftEditor = false,
    this.isInDiffRightEditor = false,
    this.comparingMovedCode = false,
    this.accessibleDiffViewerVisible = false,
    this.originalUri = '',
    this.modifiedUri = '',
  });

  /// Effective layout (`DiffEditorOptions.renderSideBySide`).
  final bool renderSideBySide;

  /// `DiffEditorOptions.renderSideBySideInAutomaticMode`.
  final bool renderSideBySideInAutomaticMode;

  /// `DiffEditorOptions.temporaryInlineMode`.
  final bool temporaryInlineMode;

  /// `DiffEditorOptions.couldShowInlineViewBecauseOfSize`.
  final bool couldShowInlineViewBecauseOfSize;

  /// `diffEditor.originalEditable`.
  final bool originalEditable;

  /// The inner editors' `editor.readOnly` (the modified pane's option).
  final bool readOnly;

  /// The diff has at least one change (`DiffState.mappings.length > 0`).
  final bool hasChanges;

  /// `diffEditor.isInEmbeddedEditor`.
  final bool isInEmbeddedEditor;

  /// The diff editor's context is in effect (`isInDiffEditor`).
  final bool isInDiffEditor;

  /// The original pane has focus (`isInDiffLeftEditor`).
  final bool isInDiffLeftEditor;

  /// The modified pane has focus (`isInDiffRightEditor`).
  final bool isInDiffRightEditor;

  /// A moved code block is selected for comparison (`comparingMovedCode`).
  ///
  /// 1:1: `diffEditorWidget.ts` binds it to
  /// `!!this._diffModel.read(reader)?.movedTextToCompare.read(reader)`, so it is
  /// `true` while the moved-block `Compare` action has a move selected.
  /// `MonacoDiffEditor.contextKeyValues` fills it from
  /// `MonacoDiffEditor.comparingMovedCode` (the `movedBlockCompareHandle`).
  final bool comparingMovedCode;

  /// The accessible diff viewer is visible (`accessibleDiffViewerVisible`).
  final bool accessibleDiffViewerVisible;

  /// The original model's URI (`diffEditorOriginalUri`).
  final String originalUri;

  /// The modified model's URI (`diffEditorModifiedUri`).
  final String modifiedUri;
}

/// Applies the diff editor's context keys to [context].
///
/// Key names are the upstream `RawContextKey` strings (`editorContextKeys.ts`)
/// verbatim, so upstream `when` expressions (`isInDiffEditor`,
/// `diffEditorHasChanges`, `!diffEditorModifiedWritable`, ...) evaluate the same
/// way in the port.
void applyDiffEditorContextKeys(
  ContextKeyService context,
  DiffEditorContextKeyValues values,
) {
  context.setAll(<String, Object?>{
    // `diffEditorWidget.ts` `createKey('isInDiffEditor', true)`.
    'isInDiffEditor': values.isInDiffEditor,
    // `EditorContextKeys.inDiffEditor` — bound by the code editor from its own
    // `inDiffEditor` option; every diff sub-editor sets it to `true`.
    'inDiffEditor': values.isInDiffEditor,
    // `EditorContextKeys.isEmbeddedDiffEditor.key`.
    'isEmbeddedDiffEditor': values.isInEmbeddedEditor,
    // `components/diffEditorEditors.ts`.
    'isInDiffLeftEditor': values.isInDiffLeftEditor,
    'isInDiffRightEditor': values.isInDiffRightEditor,
    // `EditorContextKeys.comparingMovedCode`.
    'comparingMovedCode': values.comparingMovedCode,
    // `EditorContextKeys.accessibleDiffViewerVisible`.
    'accessibleDiffViewerVisible': values.accessibleDiffViewerVisible,
    // `EditorContextKeys.diffEditorRenderSideBySideInlineBreakpointReached`.
    'diffEditorRenderSideBySideInlineBreakpointReached':
        values.couldShowInlineViewBecauseOfSize,
    // `EditorContextKeys.diffEditorInlineMode` = `!renderSideBySide`.
    'diffEditorInlineMode': !values.renderSideBySide,
    // `EditorContextKeys.diffEditorTemporaryInlineMode`.
    'diffEditorTemporaryInlineMode': values.temporaryInlineMode,
    // `EditorContextKeys.diffEditorAutomaticRenderSideBySide`.
    'diffEditorAutomaticRenderSideBySide':
        values.renderSideBySideInAutomaticMode,
    // `EditorContextKeys.hasChanges`.
    'diffEditorHasChanges': values.hasChanges,
    // `EditorContextKeys.diffEditorOriginalWritable` = `originalEditable`.
    'diffEditorOriginalWritable': values.originalEditable,
    // `EditorContextKeys.diffEditorModifiedWritable` = `!readOnly`.
    'diffEditorModifiedWritable': !values.readOnly,
    // `EditorContextKeys.diffEditorOriginalUri` / `...ModifiedUri`.
    'diffEditorOriginalUri': values.originalUri,
    'diffEditorModifiedUri': values.modifiedUri,
  });
}
