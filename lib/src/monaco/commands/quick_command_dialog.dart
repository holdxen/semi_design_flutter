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
// service can instead pass a [QuickCommandDialogService] (or the narrower
// [QuickCommandErrorDialogHandler] callback via
// [QuickCommandDialogCallbackService]) to `SemiCodeEditor.onShowErrorDialog`:
// it receives the same title/detail pair upstream hands to
// `IDialogService.error` and owns the dialog, while the palette stays open
// behind it exactly like upstream's modal dialog.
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

/// Port of the `IDialogService` surface the quick command provider consumes.
///
/// Upstream `AbstractCommandsQuickAccessProvider` is injected with
/// `IDialogService` and its `toCommandPick.accept` calls only
/// `dialogService.error(localize('canNotRun', ...), toErrorMessage(error))`
/// (`src/vs/platform/quickinput/browser/commandsQuickAccess.ts:310-317`). The
/// rest of upstream `IDialogService` (`confirm`/`prompt`/`input`/`info`/
/// `warn`/`about`) is never reached from the command palette, so this seam is
/// the consumed surface: a host with its own workbench dialog service can pass
/// an object implementing [error] instead of a bare callback, and the palette
/// awaits a [Future] the same way it awaits `dialogService.error`.
abstract class QuickCommandDialogService {
  /// Upstream `IDialogService.error(message, detail)`; [detail] is
  /// `toErrorMessage(error)` (or the port's explanation when there is no
  /// error object) and may be `null`.
  FutureOr<void> error(String message, String? detail);
}

/// Adapts a [QuickCommandErrorDialogHandler] callback to
/// [QuickCommandDialogService], preserving the original `onShowErrorDialog`
/// seam.
class QuickCommandDialogCallbackService implements QuickCommandDialogService {
  const QuickCommandDialogCallbackService(this.handler);

  final QuickCommandErrorDialogHandler handler;

  @override
  FutureOr<void> error(String message, String? detail) =>
      handler(message, detail);
}
