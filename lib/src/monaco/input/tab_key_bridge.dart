// Tab / Shift+Tab routing between the editor and Flutter focus traversal.
//
// Upstream's core `tab` and `outdent` commands are bound with
// `editorTextFocus && tabDoesNotMoveFocus` (`coreCommands.ts`); the commands
// themselves require `writable` (`EditorContextKeys.writable`). When tab focus
// mode is on (`editorTabMovesFocus` is true, i.e. `tabDoesNotMoveFocus` is
// false) no editor command matches Tab and the browser/workbench moves focus.
// Read-only models also do not bind `tab`/`outdent`, so Tab is not trapped.
//
// Flutter's focus traversal belongs to the host widget tree rather than the
// controller. This bridge therefore exposes the decision as data
// ([MonacoTabKeyRoute]) and provides [MonacoTabKeyBridge.handleTabKey], which
// runs the editor command or delegates focus movement to a host callback.
// When `onMoveFocus` is null, `handleTabKey` returns false for `moveFocus` so
// the event can continue to Flutter's own traversal.
//
// Widget integration: `SemiCodeEditor` and `MonacoEditorView` now build their
// key context by calling `controller.applyContextKeys(context)` (focus keys
// stay view-owned), so `editorTabMovesFocus` follows the effective mode and the
// keymap stops matching `tab`/`outdent`. Both widgets wire this bridge after
// their keybinding resolution: when the editor does not handle Tab (tab focus
// mode, read-only model, or a host override), `handleTabKey` moves Flutter
// focus through the enclosing `FocusTraversalGroup` (or a host `onMoveFocus`).
import '../commands/context_key_service.dart';
import '../commands/default_keybindings.dart';
import '../commands/keybinding.dart';
import '../controller/monaco_editor_controller.dart';

/// What a Tab / Shift+Tab key press should do.
enum MonacoTabKeyAction {
  /// The editor handles Tab: insert indentation at the cursors.
  insertTab,

  /// The editor handles Shift+Tab: outdent the selected lines.
  outdent,

  /// Tab focus mode is on (or the model is read-only): the editor must not
  /// trap Tab; the host/Flutter should move focus.
  moveFocus,

  /// The editor does not handle Tab and no focus move is requested (for
  /// example the editor is not focused, or a host keybinding owns the chord).
  passThrough,
}

/// Result of [routeMonacoTabKey].
class MonacoTabKeyRoute {
  const MonacoTabKeyRoute({
    required this.action,
    required this.forward,
    this.commandId,
    this.reason,
  });

  final MonacoTabKeyAction action;

  /// For [MonacoTabKeyAction.moveFocus]: true for Tab, false for Shift+Tab.
  final bool forward;

  /// The editor command that handles the key (`tab` or `outdent`), or null.
  final String? commandId;

  /// Short diagnostic reason: `editor-command`, `tab-focus-mode`, `read-only`,
  /// `editor-not-focused`, `host-keybinding` or `unbound`.
  final String? reason;

  /// Whether the editor itself consumes the key.
  bool get isHandledByEditor =>
      action == MonacoTabKeyAction.insertTab ||
      action == MonacoTabKeyAction.outdent;

  @override
  String toString() =>
      'MonacoTabKeyRoute(action: ${action.name}, forward: $forward, '
      'commandId: $commandId, reason: $reason)';
}

/// Resolves Tab / Shift+Tab from the same keymap and context keys the editor
/// view uses, plus the controller's effective tab-focus state.
///
/// [editorHasFocus] mirrors `editorTextFocus`: when the editor does not own
/// text focus the key passes through untouched. [resolver] defaults to
/// [defaultMonacoKeybindings] for [os]; Tab/outdent rules are identical on all
/// platforms, but passing the platform keeps host overrides and diagnostics
/// consistent.
MonacoTabKeyRoute routeMonacoTabKey({
  required MonacoEditorController controller,
  bool shift = false,
  bool editorHasFocus = true,
  KeybindingResolver? resolver,
  MonacoOperatingSystem os = MonacoOperatingSystem.linux,
}) {
  final bool forward = !shift;
  if (!editorHasFocus) {
    return MonacoTabKeyRoute(
      action: MonacoTabKeyAction.passThrough,
      forward: forward,
      reason: 'editor-not-focused',
    );
  }
  final ContextKeyService context = ContextKeyService(<String, Object?>{
    'editorTextFocus': true,
    'textInputFocus': true,
    'editorFocus': true,
  });
  controller.applyContextKeys(context);
  final KeybindingResolver effectiveResolver =
      resolver ?? KeybindingResolver(defaultMonacoKeybindings(os: os));
  final EditorKeyChord chord = EditorKeyChord(EditorKey.tab, shift: shift);
  final String? commandId = effectiveResolver.resolve(chord, context);
  if (commandId == 'tab') {
    return MonacoTabKeyRoute(
      action: MonacoTabKeyAction.insertTab,
      forward: true,
      commandId: commandId,
      reason: 'editor-command',
    );
  }
  if (commandId == 'outdent') {
    return MonacoTabKeyRoute(
      action: MonacoTabKeyAction.outdent,
      forward: false,
      commandId: commandId,
      reason: 'editor-command',
    );
  }
  if (controller.tabMovesFocus) {
    return MonacoTabKeyRoute(
      action: MonacoTabKeyAction.moveFocus,
      forward: forward,
      reason: 'tab-focus-mode',
    );
  }
  if (controller.readOnly) {
    // `tab`/`outdent` are writable-only upstream, so a read-only editor never
    // traps Tab; the key falls through to focus traversal.
    return MonacoTabKeyRoute(
      action: MonacoTabKeyAction.moveFocus,
      forward: forward,
      reason: 'read-only',
    );
  }
  if (commandId != null) {
    // A host override bound Tab to something other than tab/outdent; leave it
    // to the host's keybinding layer.
    return MonacoTabKeyRoute(
      action: MonacoTabKeyAction.passThrough,
      forward: forward,
      commandId: commandId,
      reason: 'host-keybinding',
    );
  }
  return MonacoTabKeyRoute(
    action: MonacoTabKeyAction.passThrough,
    forward: forward,
    reason: 'unbound',
  );
}

/// Host callback that moves focus in response to Tab/Shift+Tab.
///
/// Return true when focus actually moved (the key is consumed), false to let
/// Flutter's own traversal process the event. A typical host implementation is
/// `FocusScope.of(context).nextFocus()` / `previousFocus()`.
typedef MonacoTabFocusMover = bool Function({required bool forward});

/// Testable input bridge for Tab / Shift+Tab.
///
/// A host wires this from `Focus.onKeyEvent`/`onPreviewKeyEvent` after its
/// overlay shortcuts:
///
/// ```dart
/// final MonacoTabKeyBridge tabBridge = MonacoTabKeyBridge(
///   controller: controller,
///   onMoveFocus: ({required bool forward}) {
///     if (forward) {
///       FocusScope.of(context).nextFocus();
///     } else {
///       FocusScope.of(context).previousFocus();
///     }
///     return true;
///   },
/// );
/// // in onKeyEvent:
/// if (event is KeyDownEvent &&
///     event.logicalKey == LogicalKeyboardKey.tab &&
///     tabBridge.handleTabKey(shift: ...)) {
///   return KeyEventResult.handled;
/// }
/// ```
class MonacoTabKeyBridge {
  MonacoTabKeyBridge({
    required this.controller,
    this.resolver,
    this.os = MonacoOperatingSystem.linux,
    this.onMoveFocus,
  });

  final MonacoEditorController controller;
  final KeybindingResolver? resolver;
  final MonacoOperatingSystem os;

  /// Moves Flutter focus; null leaves `moveFocus` to the host's default
  /// traversal (`handleTabKey` then returns false).
  MonacoTabFocusMover? onMoveFocus;

  /// The decision for a Tab/Shift+Tab press without executing anything.
  MonacoTabKeyRoute route({bool shift = false, bool editorHasFocus = true}) =>
      routeMonacoTabKey(
        controller: controller,
        shift: shift,
        editorHasFocus: editorHasFocus,
        resolver: resolver,
        os: os,
      );

  /// Handles Tab/Shift+Tab. Returns true when the key was consumed.
  ///
  /// * `insertTab` / `outdent` run the corresponding controller command
  ///   (`tab` / `outdent`) and return whether it ran;
  /// * `moveFocus` calls [onMoveFocus] when set; otherwise returns false so
  ///   Flutter's focus traversal can handle the event;
  /// * `passThrough` returns false.
  bool handleTabKey({bool shift = false, bool editorHasFocus = true}) {
    final MonacoTabKeyRoute decision = route(
      shift: shift,
      editorHasFocus: editorHasFocus,
    );
    switch (decision.action) {
      case MonacoTabKeyAction.insertTab:
      case MonacoTabKeyAction.outdent:
        return controller.executeCommand(decision.commandId!);
      case MonacoTabKeyAction.moveFocus:
        return onMoveFocus?.call(forward: decision.forward) ?? false;
      case MonacoTabKeyAction.passThrough:
        return false;
    }
  }
}
