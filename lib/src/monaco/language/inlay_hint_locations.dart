// Inlay-hint label-part navigation and commands.
//
// Upstream reference (`bfbf12b35b9`):
// `src/vs/editor/contrib/inlayHints/browser/inlayHintsLocations.ts`
//   * `goToDefinitionWithLocation(accessor, event, editor, location)` — opens the
//     part's `location`, side-by-side or in a peek when the trigger allows it;
//   * `showGoToContextMenu(accessor, editor, anchor, part)` — the context menu
//     with the symbol-navigation actions registered for `MenuId.EditorContext`
//     plus a separator and the part's command;
// and `inlayHintsController._installLinkGesture().onExecute`, which decides
// between the two on a trigger-modified click:
//
//   if (part.location) goToDefinitionWithLocation(...)
//   else if (part.command) _invokeCommand(part.command, item)
//
// This file ports the decision layer only: the host supplies the registered
// navigation actions and performs the returned action. Execution needs the
// editor services (opener, command service, context-view service), which are
// reported as hooks.
import 'code_lens.dart' show MonacoCommand;
import 'inlay_hint.dart';
import 'navigation.dart' show MonacoLocation;

/// What a trigger-modified click on a label part runs.
///
/// 1:1: `onExecute` — a `location` wins over a `command`.
enum InlayHintPartActivation {
  /// The part is plain text (`part.command || part.location` is false).
  none,

  /// Open `part.location` (`goToDefinitionWithLocation`).
  goToDefinition,

  /// Execute `part.command` (`_invokeCommand`).
  executeCommand,
}

/// 1:1: `_getInlayHintLabelPart(...).part` decision for a click.
class InlayHintPartAction {
  const InlayHintPartAction({
    required this.activation,
    this.location,
    this.command,
  });

  /// 1:1: the `onExecute` branch selection.
  factory InlayHintPartAction.forPart(InlayHintLabelPart part) {
    if (part.location != null) {
      return InlayHintPartAction(
        activation: InlayHintPartActivation.goToDefinition,
        location: part.location,
      );
    }
    if (part.command != null) {
      return InlayHintPartAction(
        activation: InlayHintPartActivation.executeCommand,
        command: part.command,
      );
    }
    return const InlayHintPartAction(activation: InlayHintPartActivation.none);
  }

  final InlayHintPartActivation activation;
  final MonacoLocation? location;
  final MonacoCommand? command;

  @override
  String toString() => 'InlayHintPartAction($activation)';
}

/// 1:1: `goToDefinitionWithLocation`'s targets.
///
/// `openToSide = event.hasSideBySideModifier`; `openInPeek` is
/// `!openToSide && editor.definitionLinkOpensInPeek && !PeekContext.isInPeek`.
class InlayHintDefinitionRequest {
  const InlayHintDefinitionRequest({
    required this.location,
    required this.openToSide,
    this.openInPeek = false,
  });

  final MonacoLocation location;
  final bool openToSide;
  final bool openInPeek;

  @override
  String toString() => 'InlayHintDefinitionRequest($location, '
      'sideBySide: $openToSide, peek: $openInPeek)';
}

/// 1:1: the `goToDefinitionWithLocation` request for a trigger-modified click.
///
/// Returns null when the part has no `location` (upstream returns early).
InlayHintDefinitionRequest? inlayHintDefinitionRequest({
  required InlayHintLabelPart part,
  required bool hasSideBySideModifier,
  required bool definitionLinkOpensInPeek,
  required bool isInPeek,
}) {
  final MonacoLocation? location = part.location;
  if (location == null) return null;
  final bool openToSide = hasSideBySideModifier;
  final bool openInPeek =
      !openToSide && definitionLinkOpensInPeek && !isInPeek;
  return InlayHintDefinitionRequest(
    location: location,
    openToSide: openToSide,
    openInPeek: openInPeek,
  );
}

/// One entry of the `showGoToContextMenu` action list.
enum InlayHintContextMenuEntryKind { symbolNavigation, separator, command }

class InlayHintContextMenuEntry {
  const InlayHintContextMenuEntry({
    required this.kind,
    this.id = '',
    this.title = '',
    this.location,
    this.command,
  });

  final InlayHintContextMenuEntryKind kind;

  /// The navigation action / command id.
  final String id;

  /// The menu title (the navigation action's short title upstream).
  final String title;

  /// Set for [InlayHintContextMenuEntryKind.symbolNavigation]: the definition
  /// to run with the chosen navigation action.
  final MonacoLocation? location;

  /// Set for [InlayHintContextMenuEntryKind.command].
  final MonacoCommand? command;

  @override
  String toString() => 'InlayHintContextMenuEntry($kind, $id)';
}

/// 1:1: `showGoToContextMenu`'s `menuActions` list.
///
/// Upstream filters the editor-context menu registrations down to the symbol
/// navigation actions and then appends `Separator` + the part's command. The
/// port has no menu registry, so the caller passes the registered navigation
/// actions (`SymbolNavigationAction.all()` ids and labels) and the ids that are
/// actually contributed to `MenuId.EditorContext`.
///
/// When the part has no `location` upstream returns without showing a menu, so
/// the list is empty.
List<InlayHintContextMenuEntry> inlayHintContextMenuEntries({
  required InlayHintLabelPart part,
  List<({String id, String title})> symbolNavigationActions =
      const <({String id, String title})>[],
  Set<String> editorContextMenuIds = const <String>{},
}) {
  final MonacoLocation? location = part.location;
  if (location == null) return const <InlayHintContextMenuEntry>[];
  final List<InlayHintContextMenuEntry> entries = <InlayHintContextMenuEntry>[
    for (final ({String id, String title}) action in symbolNavigationActions)
      if (editorContextMenuIds.contains(action.id))
        InlayHintContextMenuEntry(
          kind: InlayHintContextMenuEntryKind.symbolNavigation,
          id: action.id,
          title: action.title,
          location: location,
        ),
  if (part.command != null) ...<InlayHintContextMenuEntry>[
    const InlayHintContextMenuEntry(
      kind: InlayHintContextMenuEntryKind.separator,
    ),
    InlayHintContextMenuEntry(
      kind: InlayHintContextMenuEntryKind.command,
      id: part.command!.id,
      title: part.command!.title,
      command: part.command,
    ),
  ],
  ];
  return entries;
}
