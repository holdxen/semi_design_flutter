// `QuickCommandDialogService`: the contained `IDialogService` abstraction for
// the command palette error report (MON-F-45 residual "full IDialogService
// abstraction").
//
// Upstream references:
//  * `src/vs/platform/quickinput/browser/commandsQuickAccess.ts:303-317`:
//    `toCommandPick.accept` catches a rejected `commandService.executeCommand`
//    and calls `dialogService.error(localize('canNotRun', "Command '{0}'
//    resulted in an error", commandPick.label), toErrorMessage(error))`.
//  * `src/vs/platform/dialogs/common/dialogs.ts:477-537`: `IDialogService` is a
//    workbench service (`error` returns `Promise<void>`); the command palette
//    only ever calls `error`.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/quick_command_dialog.dart';

void main() {
  group('QuickCommandDialogCallbackService', () {
    test('forwards the upstream error(message, detail) pair', () {
      final List<(String, String?)> calls = <(String, String?)>[];
      final QuickCommandDialogCallbackService service =
          QuickCommandDialogCallbackService((String message, String? detail) {
            calls.add((message, detail));
          });

      service.error('命令“撤销”执行失败', 'boom');

      expect(calls, <(String, String?)>[('命令“撤销”执行失败', 'boom')]);
    });

    test('forwards a null detail (no error object)', () {
      final List<(String, String?)> calls = <(String, String?)>[];
      final QuickCommandDialogService service = QuickCommandDialogCallbackService(
        (String message, String? detail) => calls.add((message, detail)),
      );

      service.error('命令“撤销”执行失败', null);

      expect(calls, <(String, String?)>[('命令“撤销”执行失败', null)]);
    });

    test('returns the handler Future so the palette can await the host dialog', () async {
      final Completer<void> dialog = Completer<void>();
      final QuickCommandDialogService service = QuickCommandDialogCallbackService(
        (String message, String? detail) => dialog.future,
      );

      final FutureOr<void> pending = service.error('title', 'detail');
      expect(pending, isA<Future<void>>());
      bool completed = false;
      unawaited(
        (pending as Future<void>).then((_) => completed = true),
      );
      await Future<void>.delayed(Duration.zero);
      expect(completed, isFalse, reason: 'host dialog is still open');

      dialog.complete();
      await pending;
      expect(completed, isTrue);
    });

    test('propagates a host dialog failure instead of swallowing it', () async {
      final QuickCommandDialogService service = QuickCommandDialogCallbackService(
        (String message, String? detail) async {
          throw StateError('dialog failed');
        },
      );

      await expectLater(
        Future<void>.sync(() => service.error('title', 'detail')),
        throwsStateError,
      );
    });
  });

  group('QuickCommandDialogService', () {
    test('a host workbench dialog service implements the consumed IDialogService surface', () async {
      final _RecordingDialogService host = _RecordingDialogService();
      final QuickCommandDialogService service = host;

      await service.error('命令“撤销”执行失败', 'stack trace');

      expect(host.errors, <(String, String?)>[
        ('命令“撤销”执行失败', 'stack trace'),
      ]);
    });

    test('synchronous implementations are valid FutureOr<void> results', () {
      final QuickCommandDialogService service = QuickCommandDialogCallbackService(
        (String message, String? detail) {},
      );

      final FutureOr<void> result = service.error('title', null);
      expect(result, isNot(isA<Future<void>>()));
    });
  });
}

class _RecordingDialogService implements QuickCommandDialogService {
  final List<(String, String?)> errors = <(String, String?)>[];

  @override
  Future<void> error(String message, String? detail) async {
    errors.add((message, detail));
  }
}
