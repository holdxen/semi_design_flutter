// Tests for the additive cancellation-token event added for the structural-diff
// port (`structuralDiff.ts` uses upstream `CancellationToken
// .onCancellationRequested` through `raceCancellationError`).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/base/common/cancellation.ts` (`CancellationToken
//     .onCancellationRequested`, `CancellationTokenSource(parent)`),
//   * `src/vs/base/common/errors.ts` (`CancellationError`,
//     `isCancellationError`),
//   * `src/vs/base/common/async.ts` (`raceCancellationError`).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';

void main() {
  group('CancellationToken.onCancellationRequested', () {
    test('fires once when cancelled and twice-cancel is a no-op', () {
      final CancellationTokenSource source = CancellationTokenSource();
      final List<String> events = <String>[];
      source.token.onCancellationRequested(() => events.add('listener'));
      expect(source.token.isCancellationRequested, isFalse);
      source.cancel();
      source.cancel();
      expect(events, <String>['listener']);
      expect(source.token.isCancelled, isTrue);
      expect(source.token.isCancellationRequested, isTrue);
    });

    test('a listener registered after cancellation fires immediately', () {
      final CancellationTokenSource source = CancellationTokenSource()
        ..cancel();
      int calls = 0;
      source.token.onCancellationRequested(() => calls++);
      expect(calls, 1);
    });

    test('disposable unregisters the listener', () {
      final CancellationTokenSource source = CancellationTokenSource();
      int calls = 0;
      final MonacoDisposable dispose = source.token.onCancellationRequested(
        () => calls++,
      );
      dispose();
      dispose(); // idempotent
      source.cancel();
      expect(calls, 0);
    });

    test('dispose() still cancels and notifies (port compatibility)', () {
      final CancellationTokenSource source = CancellationTokenSource();
      int calls = 0;
      source.token.onCancellationRequested(() => calls++);
      source.dispose();
      expect(source.token.isCancelled, isTrue);
      expect(calls, 1);
    });

    test('dispose(cancel: false) releases listeners without cancelling', () {
      final CancellationTokenSource source = CancellationTokenSource();
      int calls = 0;
      source.token.onCancellationRequested(() => calls++);
      source.dispose(cancel: false);
      expect(source.token.isCancelled, isFalse);
      source.cancel();
      expect(source.token.isCancelled, isTrue);
      // The listener was released by dispose, so only cancellation state flips.
      expect(calls, 0);
    });
  });

  group('CancellationTokenSource(parent)', () {
    test(
      'cancelling the parent cancels the child and notifies its listeners',
      () {
        final CancellationTokenSource parent = CancellationTokenSource();
        final CancellationTokenSource child = CancellationTokenSource(
          parent.token,
        );
        int childCalls = 0;
        child.token.onCancellationRequested(() => childCalls++);
        parent.cancel();
        expect(child.token.isCancelled, isTrue);
        expect(childCalls, 1);
      },
    );

    test('a child of an already cancelled parent starts cancelled', () {
      final CancellationTokenSource parent = CancellationTokenSource()
        ..cancel();
      final CancellationTokenSource child = CancellationTokenSource(
        parent.token,
      );
      expect(child.token.isCancelled, isTrue);
    });

    test('dispose(cancel: false) detaches the child from its parent', () {
      final CancellationTokenSource parent = CancellationTokenSource();
      final CancellationTokenSource child = CancellationTokenSource(
        parent.token,
      );
      child.dispose(cancel: false);
      parent.cancel();
      expect(child.token.isCancelled, isFalse);
    });
  });

  group('CancellationError', () {
    test('isCancellationError only matches CancellationError', () {
      const CancellationError error = CancellationError();
      expect(isCancellationError(error), isTrue);
      expect(isCancellationError(StateError('nope')), isFalse);
      expect(error.toString(), 'Operation cancelled');
      expect(const CancellationError('custom').message, 'custom');
    });
  });
}
