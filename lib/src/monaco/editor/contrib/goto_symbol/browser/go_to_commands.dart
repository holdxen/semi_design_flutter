// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/goto_symbol/browser/goToCommands.ts
// @bfbf12b (861 lines). Translated 1:1. Do not refactor.
//
// Adaptations:
//   - Erased services (`ServicesAccessor`, language features, progress,
//     notification, editor services) are `dynamic` carriers.
//   - The full editor-command execution path is delegated to the injectable
//     [gotoCommandsRunHook]; the local no-model guard is kept 1:1.
//   - TS module-load `registerAction2` registrations become
//     [registerGoToCommands].
// ---------------------------------------------------------------------------

import '../../../common/core/position.dart' show Position;

/// 1:1: `SymbolNavigationActionConfig`.
class SymbolNavigationActionConfig {
  const SymbolNavigationActionConfig({
    required this.openToSide,
    required this.openInPeek,
    required this.muteMessage,
  });

  final bool openToSide;
  final bool openInPeek;
  final bool muteMessage;
}

/// 1:1: `class SymbolNavigationAnchor`.
class SymbolNavigationAnchor {
  SymbolNavigationAnchor(this.model, this.position);

  final Object model;
  final Position position;

  static bool isAnchor(Object? thing) {
    if (thing == null) return false;
    if (thing is SymbolNavigationAnchor) return true;
    if (thing is Map &&
        thing['position'] is Position &&
        thing['model'] != null) {
      return true;
    }
    return false;
  }
}

/// 1:1: `registerAction2` / `registerCommandAlias` capture hooks.
final List<List<String>> gotoCommandsAliases = <List<String>>[];
final List<List<Object?>> gotoCommandsMenuItems = <List<Object?>>[];

/// 1:1: the `@IEditorProgressService`-driven command body hook.
Future<void> Function(
  SymbolNavigationAction action,
  Object editor,
  Object? arg,
  Object? range,
)? gotoCommandsRunHook;

/// 1:1: `abstract class SymbolNavigationAction`.
abstract class SymbolNavigationAction {
  static final Map<String, SymbolNavigationAction> _all =
      <String, SymbolNavigationAction>{};
  static final Set<String> _activeAlternativeCommands = <String>{};

  SymbolNavigationAction(this.configuration, Map<String, Object?> opts) {
    desc = <String, Object?>{...opts, 'f1': true};
    _all['${opts['id']}'] = this;
  }

  late final Map<String, Object?> desc;
  final SymbolNavigationActionConfig configuration;

  static Iterable<SymbolNavigationAction> all() => _all.values;
  static bool isActiveAlternative(String id) =>
      _activeAlternativeCommands.contains(id);
  static void setActiveAlternative(String id, bool active) {
    if (active) {
      _activeAlternativeCommands.add(id);
    } else {
      _activeAlternativeCommands.remove(id);
    }
  }

  /// 1:1: `runEditorCommand(accessor, editor, arg?, range?)`.
  Future<void> runEditorCommand(
    Object accessor,
    Object editor, [
    Object? arg,
    Object? range,
  ]) async {
    if ((editor as dynamic).hasModel() != true) return;
    final Future<void> Function(
      SymbolNavigationAction, Object, Object?, Object?)? hook = gotoCommandsRunHook;
    if (hook != null) {
      await hook(this, editor, arg, range);
    }
  }

  String noResultMessage(Object? info);
  String? alternativeCommand(Object editor);
  String? goToPreference(Object editor);
}

Object? _gotoOption(Object editor, String key) {
  final Object? value = (editor as dynamic).getOption('gotoLocation');
  if (value is Map) return value[key];
  if (value == null) return null;
  try {
    return (value as dynamic).noSuchMethod(Invocation.getter(Symbol(key)));
  } catch (_) {
    return null;
  }
}

/// 1:1: `class DefinitionAction`.
abstract class DefinitionAction extends SymbolNavigationAction {
  DefinitionAction(SymbolNavigationActionConfig config, Map<String, Object?> opts)
      : super(config, opts);

  @override
  String noResultMessage(Object? info) {
    final String? word = info is Map ? info['word'] as String? : null;
    return word != null && word.isNotEmpty
        ? "No definition found for '$word'"
        : 'No definition found';
  }

  @override
  String? alternativeCommand(Object editor) =>
      _gotoOption(editor, 'alternativeDefinitionCommand') as String?;

  @override
  String? goToPreference(Object editor) =>
      _gotoOption(editor, 'multipleDefinitions') as String?;
}

/// 1:1: `class DeclarationAction`.
abstract class DeclarationAction extends SymbolNavigationAction {
  DeclarationAction(SymbolNavigationActionConfig config, Map<String, Object?> opts)
      : super(config, opts);

  @override
  String noResultMessage(Object? info) {
    final String? word = info is Map ? info['word'] as String? : null;
    return word != null && word.isNotEmpty
        ? "No declaration found for '$word'"
        : 'No declaration found';
  }

  @override
  String? alternativeCommand(Object editor) =>
      _gotoOption(editor, 'alternativeDeclarationCommand') as String?;

  @override
  String? goToPreference(Object editor) =>
      _gotoOption(editor, 'multipleDeclarations') as String?;
}

/// 1:1: `class TypeDefinitionAction`.
abstract class TypeDefinitionAction extends SymbolNavigationAction {
  TypeDefinitionAction(SymbolNavigationActionConfig config, Map<String, Object?> opts)
      : super(config, opts);

  @override
  String noResultMessage(Object? info) {
    final String? word = info is Map ? info['word'] as String? : null;
    return word != null && word.isNotEmpty
        ? "No type definition found for '$word'"
        : 'No type definition found';
  }

  @override
  String? alternativeCommand(Object editor) =>
      _gotoOption(editor, 'alternativeTypeDefinitionCommand') as String?;

  @override
  String? goToPreference(Object editor) =>
      _gotoOption(editor, 'multipleTypeDefinitions') as String?;
}

/// 1:1: `class ImplementationAction`.
abstract class ImplementationAction extends SymbolNavigationAction {
  ImplementationAction(SymbolNavigationActionConfig config, Map<String, Object?> opts)
      : super(config, opts);

  @override
  String noResultMessage(Object? info) {
    final String? word = info is Map ? info['word'] as String? : null;
    return word != null && word.isNotEmpty
        ? "No implementation found for '$word'"
        : 'No implementation found';
  }

  @override
  String? alternativeCommand(Object editor) =>
      _gotoOption(editor, 'alternativeImplementationCommand') as String?;

  @override
  String? goToPreference(Object editor) =>
      _gotoOption(editor, 'multipleImplementations') as String?;
}

/// 1:1: `abstract class ReferencesAction`.
abstract class ReferencesAction extends SymbolNavigationAction {
  ReferencesAction(SymbolNavigationActionConfig config, Map<String, Object?> opts)
      : super(config, opts);

  @override
  String noResultMessage(Object? info) {
    final String? word = info is Map ? info['word'] as String? : null;
    return word != null && word.isNotEmpty
        ? "No references found for '$word'"
        : 'No references found';
  }

  @override
  String? alternativeCommand(Object editor) =>
      _gotoOption(editor, 'alternativeReferenceCommand') as String?;

  @override
  String? goToPreference(Object editor) =>
      _gotoOption(editor, 'multipleReferences') as String?;
}

Map<String, Object?> _desc(
  String id,
  String title,
  String precondition,
  List<Object?> menus, [
  String mnemonic = '',
]) =>
    <String, Object?>{
  'id': id,
  'title': title,
  'mnemonic': mnemonic,
  'precondition': precondition,
  'menus': menus,
};

List<Object?> _contextMenu(String when) => <Object?>[
  <String>['editorContext', when],
  <String>['go', ''],
];

List<Object?> _peekMenu(String when) => <Object?>[
  <String>['editorContextPeek', when],
];

/// 1:1: `registerAction2(class GoToDefinitionAction ...)`.
class GoToDefinitionAction extends DefinitionAction {
  GoToDefinitionAction()
      : super(
          const SymbolNavigationActionConfig(
              openToSide: false, openInPeek: false, muteMessage: false),
          _desc(
            'editor.action.revealDefinition',
            'Go to Definition',
            'hasDefinitionProvider',
            _contextMenu('hasDefinitionProvider&undefined'),
            'Go to &&Definition',
          ),
        );
}

/// 1:1: `registerAction2(class OpenDefinitionToSideAction ...)`.
class OpenDefinitionToSideAction extends DefinitionAction {
  OpenDefinitionToSideAction()
      : super(
          const SymbolNavigationActionConfig(
              openToSide: true, openInPeek: false, muteMessage: false),
          _desc(
            'editor.action.revealDefinitionAside',
            'Open Definition to the Side',
            'hasDefinitionProvider&!isInEmbeddedEditor',
            const <Object?>[],
          ),
        );
}

/// 1:1: `registerAction2(class PeekDefinitionAction ...)`.
class PeekDefinitionAction extends DefinitionAction {
  PeekDefinitionAction()
      : super(
          const SymbolNavigationActionConfig(
              openToSide: false, openInPeek: true, muteMessage: false),
          _desc(
            'editor.action.peekDefinition',
            'Peek Definition',
            'hasDefinitionProvider&notInPeekEditor&!isInEmbeddedEditor',
            _peekMenu(
                'hasDefinitionProvider&notInPeekEditor&!isInEmbeddedEditor&undefined'),
          ),
        );
}

/// 1:1: `registerAction2(class GoToDeclarationAction ...)`.
class GoToDeclarationAction extends DeclarationAction {
  GoToDeclarationAction()
      : super(
          const SymbolNavigationActionConfig(
              openToSide: false, openInPeek: false, muteMessage: false),
          _desc(
            'editor.action.revealDeclaration',
            'Go to Declaration',
            'hasDeclarationProvider&!isInEmbeddedEditor',
            _contextMenu('hasDeclarationProvider&!isInEmbeddedEditor&undefined'),
            'Go to &&Declaration',
          ),
        );
}

/// 1:1: `registerAction2(class PeekDeclarationAction ...)`.
class PeekDeclarationAction extends DeclarationAction {
  PeekDeclarationAction()
      : super(
          const SymbolNavigationActionConfig(
              openToSide: false, openInPeek: true, muteMessage: false),
          _desc(
            'editor.action.peekDeclaration',
            'Peek Declaration',
            'hasDeclarationProvider&notInPeekEditor&!isInEmbeddedEditor',
            _peekMenu(
                'hasDeclarationProvider&notInPeekEditor&!isInEmbeddedEditor&undefined'),
          ),
        );
}

/// 1:1: `registerAction2(class GoToTypeDefinitionAction ...)`.
class GoToTypeDefinitionAction extends TypeDefinitionAction {
  GoToTypeDefinitionAction()
      : super(
          const SymbolNavigationActionConfig(
              openToSide: false, openInPeek: false, muteMessage: false),
          _desc(
            'editor.action.goToTypeDefinition',
            'Go to Type Definition',
            'hasTypeDefinitionProvider',
            _contextMenu('hasTypeDefinitionProvider&undefined'),
            'Go to &&Type Definition',
          ),
        );
}

/// 1:1: `registerAction2(class PeekTypeDefinitionAction ...)`.
class PeekTypeDefinitionAction extends TypeDefinitionAction {
  PeekTypeDefinitionAction()
      : super(
          const SymbolNavigationActionConfig(
              openToSide: false, openInPeek: true, muteMessage: false),
          _desc(
            'editor.action.peekTypeDefinition',
            'Peek Type Definition',
            'hasTypeDefinitionProvider&notInPeekEditor&!isInEmbeddedEditor',
            _peekMenu(
                'hasTypeDefinitionProvider&notInPeekEditor&!isInEmbeddedEditor&undefined'),
          ),
        );
}

/// 1:1: `registerAction2(class GoToImplementationAction ...)`.
class GoToImplementationAction extends ImplementationAction {
  GoToImplementationAction()
      : super(
          const SymbolNavigationActionConfig(
              openToSide: false, openInPeek: false, muteMessage: false),
          _desc(
            'editor.action.goToImplementation',
            'Go to Implementations',
            'hasImplementationProvider',
            _contextMenu('hasImplementationProvider&undefined'),
            'Go to &&Implementations',
          ),
        );
}

/// 1:1: `registerAction2(class PeekImplementationAction ...)`.
class PeekImplementationAction extends ImplementationAction {
  PeekImplementationAction()
      : super(
          const SymbolNavigationActionConfig(
              openToSide: false, openInPeek: true, muteMessage: false),
          _desc(
            'editor.action.peekImplementation',
            'Peek Implementations',
            'hasImplementationProvider&notInPeekEditor&!isInEmbeddedEditor',
            _peekMenu(
                'hasImplementationProvider&notInPeekEditor&!isInEmbeddedEditor&undefined'),
          ),
        );
}

/// 1:1: `registerAction2(class GoToReferencesAction ...)`.
class GoToReferencesAction extends ReferencesAction {
  GoToReferencesAction()
      : super(
          const SymbolNavigationActionConfig(
              openToSide: false, openInPeek: false, muteMessage: false),
          _desc(
            'editor.action.goToReferences',
            'Go to References',
            'hasReferenceProvider&notInPeekEditor&!isInEmbeddedEditor',
            _contextMenu(
                'hasReferenceProvider&notInPeekEditor&!isInEmbeddedEditor&undefined'),
            'Go to &&References',
          ),
        );
}

/// 1:1: `registerAction2(class PeekReferencesAction ...)`.
class PeekReferencesAction extends ReferencesAction {
  PeekReferencesAction()
      : super(
          const SymbolNavigationActionConfig(
              openToSide: false, openInPeek: true, muteMessage: false),
          _desc(
            'editor.action.referenceSearch.trigger',
            'Peek References',
            'hasReferenceProvider&notInPeekEditor&!isInEmbeddedEditor',
            _peekMenu(
                'hasReferenceProvider&notInPeekEditor&!isInEmbeddedEditor&undefined'),
          ),
        );
}

bool _goToCommandsRegistered = false;

/// 1:1: module-load `registerAction2` calls plus aliases / menu item.
void registerGoToCommands() {
  if (_goToCommandsRegistered) return;
  _goToCommandsRegistered = true;

  GoToDefinitionAction();
  OpenDefinitionToSideAction();
  PeekDefinitionAction();
  GoToDeclarationAction();
  PeekDeclarationAction();
  GoToTypeDefinitionAction();
  PeekTypeDefinitionAction();
  GoToImplementationAction();
  PeekImplementationAction();
  GoToReferencesAction();
  PeekReferencesAction();

  gotoCommandsAliases.addAll(<List<String>>[
    <String>['editor.action.goToDeclaration', 'editor.action.revealDefinition'],
    <String>['editor.action.openDeclarationToTheSide', 'editor.action.revealDefinitionAside'],
    <String>['editor.action.previewDeclaration', 'editor.action.peekDefinition'],
    <String>['editor.action.showReferences', 'editor.action.peekLocations'],
  ]);
  gotoCommandsMenuItems.add(<Object?>['editorContext', 'editorContextPeek']);
}
