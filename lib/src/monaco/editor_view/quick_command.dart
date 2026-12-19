// Quick command palette row affordances (MON-F-45).
//
// Upstream references:
//  * `src/vs/platform/quickinput/browser/commandsQuickAccess.ts`
//    `AbstractCommandsQuickAccessProvider.toCommandPick`: recently used picks
//    get one extra trailing button
//    `{ iconClass: ThemeIcon.asClassName(Codicon.close),
//       tooltip: localize('removeFromRecentlyUsed', "Remove from Recently Used") }`;
//    its `trigger` calls `commandsHistory.remove(commandId)` and returns
//    `TriggerAction.REMOVE_ITEM`, which takes the row out of the picker
//    without running the command.
//  * `src/vs/editor/standalone/browser/quickAccess/standaloneCommandsQuickAccess.ts`
//    is the F1 provider that installs these picks in the standalone editor.
//
// The Dart port renders the palette inside the editor (there is no workbench
// dialog service), so this file hosts the row/dialog widgets the overlay
// composes instead of a separate quick input implementation.
import 'package:flutter/material.dart';

import '../codicon/codicon_widget.dart';

/// Key of the remove button rendered on the recently-used row of [commandId].
ValueKey<String> quickCommandRemoveButtonKey(String commandId) =>
    ValueKey<String>('monaco-quick-command-remove-$commandId');

/// Upstream `localize('removeFromRecentlyUsed', "Remove from Recently Used")`.
const String quickCommandRemoveTooltip = '从最近使用中移除';

/// Upstream's trailing row button (`Codicon.close`) for recently used picks.
///
/// Rendered as the last element of the row so the row's own `onTap` (accept)
/// keeps the label area; the inner gesture recognizer wins the tap arena, so
/// pressing the button removes the MRU entry instead of running the command.
class QuickCommandRemoveButton extends StatelessWidget {
  const QuickCommandRemoveButton({
    super.key,
    required this.onPressed,
    required this.color,
    this.tooltip = quickCommandRemoveTooltip,
  });

  final VoidCallback onPressed;
  final Color color;

  /// Upstream button tooltip, also used as the semantics label.
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    // Upstream's picker keeps keyboard focus while its row buttons are
    // pressed. Flutter's [EditableText] unfocuses on taps outside its own
    // [TextFieldTapRegion], which would close the palette (`_quickAccessFocus`
    // lost focus); joining the text-field tap region makes the press an
    // in-picker tap instead.
    Widget button = Semantics(
      button: true,
      label: tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: CodiconIcon.byName(
            'close',
            size: 12,
            color: color,
            semanticLabel: tooltip,
          ),
        ),
      ),
    );
    // The tooltip is upstream's `tooltip` affordance, but it needs an
    // [Overlay] (`MaterialApp`/`Navigator`); hosts that embed the editor bare
    // (`Directionality` only) must not fail to build, so the tooltip is only
    // attached when an overlay exists.
    final Widget result = Overlay.maybeOf(context) == null
        ? button
        : Tooltip(message: tooltip, child: button);
    return TextFieldTapRegion(child: result);
  }
}

/// Keys of the modal error dialog and its parts.
const ValueKey<String> quickCommandErrorDialogKey = ValueKey<String>(
  'monaco-quick-command-error-dialog',
);
const ValueKey<String> quickCommandErrorDialogMessageKey = ValueKey<String>(
  'monaco-quick-command-error-dialog-message',
);
const ValueKey<String> quickCommandErrorDialogDetailKey = ValueKey<String>(
  'monaco-quick-command-error-dialog-detail',
);
const ValueKey<String> quickCommandErrorDialogOkKey = ValueKey<String>(
  'monaco-quick-command-error-dialog-ok',
);

/// Upstream error dialogs are dismissed with a single confirmation button.
const String quickCommandErrorDialogOkLabel = '确定';

/// Modal error report for a command that could not run.
///
/// Upstream `toCommandPick.accept` catches the rejected
/// `commandService.executeCommand` call and reports it through
/// `dialogService.error(localize('canNotRun', "Command '{0}' resulted in an
/// error", commandPick.label), toErrorMessage(error))`. The Dart port has no
/// workbench dialog service, so the palette renders the same modal message
/// (`message`) and error detail (`detail`) itself.
class QuickCommandErrorDialog extends StatelessWidget {
  const QuickCommandErrorDialog({
    super.key,
    required this.message,
    this.detail,
    required this.onDismiss,
    required this.focusNode,
    required this.foreground,
    required this.background,
    required this.border,
    this.okLabel = quickCommandErrorDialogOkLabel,
  });

  /// Upstream dialog title (`localize('canNotRun', ...)`).
  final String message;

  /// Upstream `toErrorMessage(error)`; absent when there is no error object.
  final String? detail;

  final VoidCallback onDismiss;
  final FocusNode focusNode;
  final Color foreground;
  final Color background;
  final Color border;
  final String okLabel;

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: focusNode,
      child: Material(
        key: quickCommandErrorDialogKey,
        color: background,
        elevation: 8,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
          decoration: BoxDecoration(
            border: Border.all(color: border),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                message,
                key: quickCommandErrorDialogMessageKey,
                style: TextStyle(color: foreground, fontSize: 13),
              ),
              if (detail != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    detail!,
                    key: quickCommandErrorDialogDetailKey,
                    style: TextStyle(
                      color: foreground.withValues(alpha: 0.7),
                      fontSize: 12,
                    ),
                  ),
                ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: quickCommandErrorDialogOkKey,
                  onPressed: onDismiss,
                  child: Text(okLabel),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
