// Host dialog hook for the command palette's error report (MON-F-45).
//
// Upstream `AbstractCommandsQuickAccessProvider.toCommandPick.accept`
// (`src/vs/platform/quickinput/browser/commandsQuickAccess.ts`) catches a
// rejected `commandService.executeCommand` call and reports it through
// `dialogService.error(localize('canNotRun', "Command '{0}' resulted in an
// error", commandPick.label), toErrorMessage(error))`.
//
// `SemiCodeEditor` draws that modal itself by default (there is no workbench
// dialog service in the standalone port). A host that already has a dialog
// service can instead pass a [QuickCommandErrorDialogHandler] to
// `SemiCodeEditor.onShowErrorDialog`: it receives the same title/detail pair
// upstream hands to `IDialogService.error` and owns the dialog, while the
// palette stays open behind it exactly like upstream's modal dialog.
//
// Pure Dart: no Flutter dependency.

import 'dart:async';

/// Callback form of upstream `IDialogService.error(message, detail)`.
///
/// [message] is the localized title (`"Command '{0}' resulted in an error"` in
/// upstream; the port's Chinese localized counterpart) and [detail] is the
/// `toErrorMessage(error)` text (or the port's explanation when no error object
/// exists). Returning a [Future] lets the editor keep the palette alive while
/// the host dialog is open and restore filter focus once it closes; a
/// synchronous callback returns `null`/`void` and leaves focus untouched.
typedef QuickCommandErrorDialogHandler = FutureOr<void> Function(
  String message,
  String? detail,
);
