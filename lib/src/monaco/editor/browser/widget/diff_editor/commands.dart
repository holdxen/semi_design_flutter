// 1:1 port of
// vscode/src/vs/editor/browser/widget/diff_editor/commands.ts
//
// Adaptations:
//   - `EditorAction2` and `DiffEditorWidget` are not ported yet; narrow
//     file-local carriers keep the class-shaped `instanceof` checks intact.
//   - TS interfaces (`ServicesAccessor`, `ICodeEditor`, `IDiffEditor`, `URI`)
//     are represented by `Object` and read through `dynamic` so replay fakes
//     preserve the exact call shapes.
//   - `getActiveElement` and the widget `instanceof` test have replay seams.

import '../../../../base/browser/dom.dart' show getActiveElement;
import '../../../../base/common/codicons.dart' show Codicon;
import '../../../../base/common/key_codes.dart' show KeyCode, KeyMod;
import '../../../../nls.dart' show localize2;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/editor_context_keys.dart' show EditorContextKeys;
import '../../services/code_editor_service.dart' show ICodeEditorService;
import '../../../../platform/actions/common/actions.dart' show Action2, MenuId;
import '../../../../platform/configuration/common/configuration.dart'
    show IConfigurationService;
import '../../../../platform/contextkey/common/contextkey.dart'
    show ContextKeyExpr;
import '../../../../platform/instantiation/common/instantiation.dart'
    show ServicesAccessor;
import '../../../../platform/keybinding/common/keybindings_registry.dart'
    show KeybindingWeight;

/// File-local carrier for the unported `EditorAction2` base class.
abstract class EditorAction2 extends Action2 {
  EditorAction2(super.desc);

  @override
  void run(ServicesAccessor accessor, [List<Object?> args = const <Object?>[]]) {
    // The harness exercises `runEditorCommand` directly. Keep the 1:1 default
    // path free of unported service lookups while preserving the call shape.
    final Object? editor = args.isEmpty ? null : args[0];
    runEditorCommand(
      accessor,
      editor,
      args.length > 1 ? args.sublist(1) : const <Object?>[],
    );
  }

  Object? runEditorCommand(
    ServicesAccessor accessor,
    Object? editor, [
    List<Object?> args = const <Object?>[],
  ]);
}

/// File-local carrier for the unported `DiffEditorWidget` class.
class DiffEditorWidget {}

Object? Function()? _activeElementForReplay;

/// Replay seam for `getActiveElement()` from `base/browser/dom.js`.
void configureActiveElementForReplay(Object? Function()? factory) {
  _activeElementForReplay = factory;
}

bool Function(Object?)? _isDiffEditorWidgetForReplay;

/// Replay seam for the `instanceof DiffEditorWidget` test.
void configureDiffEditorWidgetCheckForReplay(bool Function(Object?)? check) {
  _isDiffEditorWidgetForReplay = check;
}

Object? _activeElement() =>
    _activeElementForReplay?.call() ?? getActiveElement();

bool _isDiffEditorWidget(Object? value) =>
    _isDiffEditorWidgetForReplay?.call(value) ?? value is DiffEditorWidget;

String _uriString(Object? value) => (value as dynamic).toString();

final Object _diffEditorCategory = localize2('diffEditor', 'Diff Editor');
final Object _accessibleDiffViewerCategory =
    localize2('accessibleDiffViewer', 'Accessible Diff Viewer');

Map<String, Object?> _desc({
  required String id,
  required Object title,
  Object? icon,
  Object? toggled,
  Object? precondition,
  Object? menu,
  bool? f1,
  Object? category,
  Object? keybinding,
}) =>
    <String, Object?>{
      'id': id,
      'title': title,
      if (icon != null) 'icon': icon,
      if (toggled != null) 'toggled': toggled,
      if (precondition != null) 'precondition': precondition,
      if (menu != null) 'menu': menu,
      if (f1 != null) 'f1': f1,
      if (category != null) 'category': category,
      if (keybinding != null) 'keybinding': keybinding,
    };

Object? _read(Object? value, String property) {
  if (value == null) return null;
  if (value is Map) return value[property];
  final dynamic dynamicValue = value;
  switch (property) {
    case 'dryRun':
      return dynamicValue.dryRun;
    case 'originalUri':
      return dynamicValue.originalUri;
    case 'modifiedUri':
      return dynamicValue.modifiedUri;
    case 'mapping':
      return dynamicValue.mapping;
    case 'innerChanges':
      return dynamicValue.innerChanges;
    case 'destinationSelection':
      return dynamicValue.destinationSelection;
    default:
      throw StateError('unknown property $property');
  }
}

bool _dryRun(Object? arg) => _read(arg, 'dryRun') == true;

/// 1:1: `export class ToggleCollapseUnchangedRegions extends Action2`.
class ToggleCollapseUnchangedRegions extends Action2 {
  ToggleCollapseUnchangedRegions()
      : super(_desc(
          id: 'diffEditor.toggleCollapseUnchangedRegions',
          title: localize2('toggleCollapseUnchangedRegions',
              'Toggle Collapse Unchanged Regions'),
          icon: Codicon['map'],
          toggled: ContextKeyExpr.has(
              'config.diffEditor.hideUnchangedRegions.enabled'),
          precondition: ContextKeyExpr.has('isInDiffEditor'),
          menu: <String, Object?>{
            'when': ContextKeyExpr.has('isInDiffEditor'),
            'id': MenuId.EditorTitle,
            'order': 22,
            'group': 'navigation',
          },
        ));

  @override
  void run(ServicesAccessor accessor, [List<Object?> args = const <Object?>[]]) {
    final Object? configurationService = accessor.get(IConfigurationService);
    final Object? oldValue = (configurationService as dynamic)
        .getValue('diffEditor.hideUnchangedRegions.enabled');
    final bool newValue = oldValue != true;
    (configurationService as dynamic).updateValue(
        'diffEditor.hideUnchangedRegions.enabled', newValue);
  }
}

/// 1:1: `export class ToggleShowMovedCodeBlocks extends Action2`.
class ToggleShowMovedCodeBlocks extends Action2 {
  ToggleShowMovedCodeBlocks()
      : super(_desc(
          id: 'diffEditor.toggleShowMovedCodeBlocks',
          title: localize2(
              'toggleShowMovedCodeBlocks', 'Toggle Show Moved Code Blocks'),
          precondition: ContextKeyExpr.has('isInDiffEditor'),
        ));

  @override
  void run(ServicesAccessor accessor, [List<Object?> args = const <Object?>[]]) {
    final Object? configurationService = accessor.get(IConfigurationService);
    final Object? oldValue = (configurationService as dynamic)
        .getValue('diffEditor.experimental.showMoves');
    final bool newValue = oldValue != true;
    (configurationService as dynamic)
        .updateValue('diffEditor.experimental.showMoves', newValue);
  }
}

/// 1:1: `export class ToggleUseInlineViewWhenSpaceIsLimited extends Action2`.
class ToggleUseInlineViewWhenSpaceIsLimited extends Action2 {
  ToggleUseInlineViewWhenSpaceIsLimited()
      : super(_desc(
          id: 'diffEditor.toggleUseInlineViewWhenSpaceIsLimited',
          title: localize2('toggleUseInlineViewWhenSpaceIsLimited',
              'Toggle Use Inline View When Space Is Limited'),
          precondition: ContextKeyExpr.has('isInDiffEditor'),
        ));

  @override
  void run(ServicesAccessor accessor, [List<Object?> args = const <Object?>[]]) {
    final Object? configurationService = accessor.get(IConfigurationService);
    final Object? oldValue = (configurationService as dynamic)
        .getValue('diffEditor.useInlineViewWhenSpaceIsLimited');
    final bool newValue = oldValue != true;
    (configurationService as dynamic).updateValue(
        'diffEditor.useInlineViewWhenSpaceIsLimited', newValue);
  }
}

/// 1:1: `export class SwitchSide extends EditorAction2`.
class SwitchSide extends EditorAction2 {
  SwitchSide()
      : super(_desc(
          id: 'diffEditor.switchSide',
          title: localize2('switchSide', 'Switch Side'),
          icon: Codicon['arrowSwap'],
          precondition: ContextKeyExpr.has('isInDiffEditor'),
          f1: true,
          category: _diffEditorCategory,
        ));

  @override
  Object? runEditorCommand(
    ServicesAccessor accessor,
    Object? editor, [
    List<Object?> args = const <Object?>[],
  ]) {
    final Object? diffEditor = findFocusedDiffEditor(accessor);
    if (_isDiffEditorWidget(diffEditor)) {
      final Object? arg = args.isEmpty ? null : args[0];
      if (_dryRun(arg)) {
        final Object? selection =
            _read((diffEditor as dynamic).mapToOtherSide() as Object?,
                'destinationSelection');
        return <String, Object?>{'destinationSelection': selection};
      }
      (diffEditor as dynamic).switchSide();
    }
    return null;
  }
}

/// 1:1: `export class ExitCompareMove extends EditorAction2`.
class ExitCompareMove extends EditorAction2 {
  ExitCompareMove()
      : super(_desc(
          id: 'diffEditor.exitCompareMove',
          title: localize2('exitCompareMove', 'Exit Compare Move'),
          icon: Codicon['close'],
          precondition: EditorContextKeys.comparingMovedCode,
          f1: false,
          category: _diffEditorCategory,
          keybinding: <String, Object?>{
            'weight': 10000,
            'primary': KeyCode.Escape,
          },
        ));

  @override
  Object? runEditorCommand(
    ServicesAccessor accessor,
    Object? editor, [
    List<Object?> args = const <Object?>[],
  ]) {
    final Object? diffEditor = findFocusedDiffEditor(accessor);
    if (_isDiffEditorWidget(diffEditor)) {
      (diffEditor as dynamic).exitCompareMove();
    }
    return null;
  }
}

/// 1:1: `export class CollapseAllUnchangedRegions extends EditorAction2`.
class CollapseAllUnchangedRegions extends EditorAction2 {
  CollapseAllUnchangedRegions()
      : super(_desc(
          id: 'diffEditor.collapseAllUnchangedRegions',
          title: localize2('collapseAllUnchangedRegions',
              'Collapse All Unchanged Regions'),
          icon: Codicon['fold'],
          precondition: ContextKeyExpr.has('isInDiffEditor'),
          f1: true,
          category: _diffEditorCategory,
        ));

  @override
  Object? runEditorCommand(
    ServicesAccessor accessor,
    Object? editor, [
    List<Object?> args = const <Object?>[],
  ]) {
    final Object? diffEditor = findFocusedDiffEditor(accessor);
    if (_isDiffEditorWidget(diffEditor)) {
      (diffEditor as dynamic).collapseAllUnchangedRegions();
    }
    return null;
  }
}

/// 1:1: `export class ShowAllUnchangedRegions extends EditorAction2`.
class ShowAllUnchangedRegions extends EditorAction2 {
  ShowAllUnchangedRegions()
      : super(_desc(
          id: 'diffEditor.showAllUnchangedRegions',
          title: localize2(
              'showAllUnchangedRegions', 'Show All Unchanged Regions'),
          icon: Codicon['unfold'],
          precondition: ContextKeyExpr.has('isInDiffEditor'),
          f1: true,
          category: _diffEditorCategory,
        ));

  @override
  Object? runEditorCommand(
    ServicesAccessor accessor,
    Object? editor, [
    List<Object?> args = const <Object?>[],
  ]) {
    final Object? diffEditor = findFocusedDiffEditor(accessor);
    if (_isDiffEditorWidget(diffEditor)) {
      (diffEditor as dynamic).showAllUnchangedRegions();
    }
    return null;
  }
}

/// 1:1: `export class RevertHunkOrSelection extends Action2`.
class RevertHunkOrSelection extends Action2 {
  RevertHunkOrSelection()
      : super(_desc(
          id: 'diffEditor.revert',
          title: localize2('revert', 'Revert'),
          f1: true,
          category: _diffEditorCategory,
          precondition: ContextKeyExpr.has('isInDiffEditor'),
        ));

  @override
  Object? run(ServicesAccessor accessor, [List<Object?> args = const <Object?>[]]) {
    final Object? arg = args.isEmpty ? null : args[0];
    return arg != null
        ? runViaToolbarContext(accessor, arg)
        : runViaCursorOrSelection(accessor);
  }

  /// 1:1: `runViaCursorOrSelection(accessor)`.
  Object? runViaCursorOrSelection(ServicesAccessor accessor) {
    final Object? diffEditor = findFocusedDiffEditor(accessor);
    if (_isDiffEditorWidget(diffEditor)) {
      (diffEditor as dynamic).revertFocusedRangeMappings();
    }
    return null;
  }

  /// 1:1: `runViaToolbarContext(accessor, arg)`.
  Object? runViaToolbarContext(ServicesAccessor accessor, Object arg) {
    final Object? diffEditor = findDiffEditor(
      accessor,
      _read(arg, 'originalUri') as Object,
      _read(arg, 'modifiedUri') as Object,
    );
    if (_isDiffEditorWidget(diffEditor)) {
      final Object? innerChanges =
          _read(_read(arg, 'mapping'), 'innerChanges');
      final List<Object?> changes =
          (innerChanges as List<Object?>?) ?? const <Object?>[];
      (diffEditor as dynamic).revertRangeMappings(changes);
    }
    return null;
  }
}

/// 1:1: `export class AccessibleDiffViewerNext extends Action2`.
class AccessibleDiffViewerNext extends Action2 {
  AccessibleDiffViewerNext()
      : super(_desc(
          id: AccessibleDiffViewerNext.id,
          title: localize2(
              'editor.action.accessibleDiffViewer.next', 'Go to Next Difference'),
          category: _accessibleDiffViewerCategory,
          precondition: ContextKeyExpr.has('isInDiffEditor'),
          keybinding: <String, Object?>{
            'primary': KeyCode.F7,
            'weight': KeybindingWeight.EditorContrib,
          },
          f1: true,
        ));

  /// 1:1: `public static id = 'editor.action.accessibleDiffViewer.next'`.
  static const String id = 'editor.action.accessibleDiffViewer.next';

  @override
  void run(ServicesAccessor accessor, [List<Object?> args = const <Object?>[]]) {
    final Object? diffEditor = findFocusedDiffEditor(accessor);
    if (diffEditor != null) {
      (diffEditor as dynamic).accessibleDiffViewerNext();
    }
  }
}

/// 1:1: `export class AccessibleDiffViewerPrev extends Action2`.
class AccessibleDiffViewerPrev extends Action2 {
  AccessibleDiffViewerPrev()
      : super(_desc(
          id: AccessibleDiffViewerPrev.id,
          title: localize2('editor.action.accessibleDiffViewer.prev',
              'Go to Previous Difference'),
          category: _accessibleDiffViewerCategory,
          precondition: ContextKeyExpr.has('isInDiffEditor'),
          keybinding: <String, Object?>{
            'primary': KeyMod.Shift | KeyCode.F7,
            'weight': KeybindingWeight.EditorContrib,
          },
          f1: true,
        ));

  /// 1:1: `public static id = 'editor.action.accessibleDiffViewer.prev'`.
  static const String id = 'editor.action.accessibleDiffViewer.prev';

  @override
  void run(ServicesAccessor accessor, [List<Object?> args = const <Object?>[]]) {
    final Object? diffEditor = findFocusedDiffEditor(accessor);
    if (diffEditor != null) {
      (diffEditor as dynamic).accessibleDiffViewerPrev();
    }
  }
}

List<Object?> _listDiffEditors(ServicesAccessor accessor) {
  final Object? codeEditorService = accessor.get(ICodeEditorService);
  final Object? editors = (codeEditorService as dynamic).listDiffEditors();
  return (editors as List<Object?>?) ?? const <Object?>[];
}

/// 1:1: `export function findDiffEditor(accessor, originalUri, modifiedUri)`.
Object? findDiffEditor(
  ServicesAccessor accessor,
  Object originalUri,
  Object modifiedUri,
) {
  for (final Object? diffEditor in _listDiffEditors(accessor)) {
    final dynamic editor = diffEditor;
    final Object? modified = editor.getModifiedEditor();
    final Object? original = editor.getOriginalEditor();
    if (modified == null || original == null) continue;

    final Object? modifiedModel = (modified as dynamic).getModel();
    if (modifiedModel == null) continue;
    if (_uriString((modifiedModel as dynamic).uri) != modifiedUri.toString()) {
      continue;
    }

    final Object? originalModel = (original as dynamic).getModel();
    if (originalModel == null) continue;
    if (_uriString((originalModel as dynamic).uri) != originalUri.toString()) {
      continue;
    }
    return diffEditor;
  }
  return null;
}

/// 1:1: `export function findFocusedDiffEditor(accessor)`.
Object? findFocusedDiffEditor(ServicesAccessor accessor) {
  final List<Object?> diffEditors = _listDiffEditors(accessor);
  final Object? activeElement = _activeElement();
  if (activeElement != null) {
    for (final Object? diffEditor in diffEditors) {
      final Object? container =
          (diffEditor as dynamic).getContainerDomNode() as Object?;
      if (container != null &&
          (container as dynamic).contains(activeElement) == true) {
        return diffEditor;
      }
    }
  }
  return null;
}

/// 1:1: `export function findDiffEditorContainingCodeEditor(accessor, editor)`.
Object? findDiffEditorContainingCodeEditor(
  ServicesAccessor accessor,
  Object editor,
) {
  if ((editor as dynamic).getOption(EditorOption.inDiffEditor) != true) {
    return null;
  }

  for (final Object? diffEditor in _listDiffEditors(accessor)) {
    final dynamic candidate = diffEditor;
    if (identical(candidate.getOriginalEditor(), editor) ||
        identical(candidate.getModifiedEditor(), editor)) {
      return diffEditor;
    }
  }
  return null;
}
