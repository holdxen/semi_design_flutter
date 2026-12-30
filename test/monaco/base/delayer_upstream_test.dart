// Upstream-derived tests for `Delayer<T>` — the port of
// `src/vs/base/common/async.ts:422-492` (VS Code `bfbf12b35b9`, v1.148.0)
// that lives in `lib/src/monaco/support/delayer.dart`.
//
// Why this file exists: MON-F-55's documented residual "upstream Delayer
// approximated by a 300 ms Timer". The port's only production consumer is
// `SemiCodeEditor`'s sticky model scheduler, which mirrors upstream
// `stickyScrollModelProvider.ts:49`
//
//     private _updateScheduler: Delayer<StickyModel | null> =
//         this._register(new Delayer<StickyModel | null>(300));
//
// so every behaviour the sticky wiring depends on is pinned here against the
// upstream class semantics, line by line:
//
//  * `trigger` is a **trailing** debounce (`async.ts:432-466`): the task runs
//    `delay` ms after the *last* trigger, exactly once per burst, and every
//    `trigger` of a burst returns the *same* completion promise holding the
//    **latest** task's value;
//  * a re-trigger replaces the task and re-arms the timer (`async.ts:440-441,
//    465`), so the first deadline never fires;
//  * `cancel()` drops the pending run and rejects the outstanding promise with
//    `CancellationError` (`async.ts:472-479`);
//  * `dispose()` is exactly `cancel()` — upstream has no disposed/disabled
//    flag (`async.ts:474-476`);
//  * a task that throws (or returns a rejected promise) fails the returned
//    promise, because the completion promise *is* `task()`'s result
//    (`async.ts:447-458`);
//  * `delay === MicrotaskDelay` schedules `microtaskDeferred` instead of
//    `timeoutDeferred` (`async.ts:465`, factories at `:369-397`).
//
// The widgets that consume the ported class are covered by
// `test/monaco/editor_view/sticky_scroll_update_scheduler_test.dart`.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show CancellationError;
import 'package:semi_design_flutter/src/monaco/support/delayer.dart';

/// Real time passes in `test()`; the margins below are deliberately wider than
/// one timer tick so a reschedule is observable either way.
Future<void> _wait(int milliseconds) =>
    Future<void>.delayed(Duration(milliseconds: milliseconds));

void main() {
  group('Delayer (base/common/async.ts:422-492)', () {
    test(
      'trigger is a trailing debounce: one run after the default 300 ms, '
      'value passed through, never twice',
      () async {
        final Delayer<int> delayer = Delayer<int>(300);
        int runs = 0;
        final Future<int> completion = delayer.trigger(() {
          runs++;
          return 7;
        });

        expect(delayer.defaultDelay, 300);
        expect(delayer.isTriggered(), isTrue, reason: 'async.ts:468-470');
        expect(runs, 0, reason: 'the task must not run synchronously');
        await _wait(200);
        expect(runs, 0, reason: 'still inside the 300 ms delay');
        await _wait(160);
        expect(runs, 1, reason: 'exactly one run per trigger (async.ts:447-458)');
        expect(await completion, 7, reason: 'the task value is the promise value');
        expect(delayer.isTriggered(), isFalse);

        await _wait(400);
        expect(runs, 1, reason: 'no second fire after the run');
      },
    );

    test(
      'a re-trigger before the delay replaces the task, reschedules the run '
      'and shares one completion future (async.ts:440-443)',
      () async {
        final Delayer<String> delayer = Delayer<String>(120);
        final List<String> ran = <String>[];

        final Future<String> first = delayer.trigger(() {
          ran.add('a');
          return 'a';
        });
        await _wait(70);
        final Future<String> second = delayer.trigger(() {
          ran.add('b');
          return 'b';
        });
        expect(
          identical(first, second),
          isTrue,
          reason: 'one completion promise per burst (async.ts:443)',
        );

        // Past the *first* deadline (120 ms) but inside the second (190 ms).
        await _wait(80);
        expect(
          ran,
          isEmpty,
          reason: 'the replaced task must never fire at its old deadline',
        );
        await _wait(100);
        expect(
          ran,
          <String>['b'],
          reason: 'only the latest task runs, and only once',
        );
        expect(await first, 'b');
        expect(await second, 'b');
      },
    );

    test(
      'cancel() drops the pending run and rejects the outstanding future '
      'with CancellationError (async.ts:472-479)',
      () async {
        final Delayer<int> delayer = Delayer<int>(60);
        int runs = 0;
        final Future<int> completion = delayer.trigger(() {
          runs++;
          return 1;
        });
        final Future<void> rejected = expectLater(
          completion,
          throwsA(isA<CancellationError>()),
        );

        delayer.cancel();
        expect(delayer.isTriggered(), isFalse);
        await rejected;
        await _wait(120);
        expect(runs, 0, reason: 'a cancelled delay must never fire');
      },
    );

    test(
      'dispose() is exactly cancel(): the pending run is dropped and upstream '
      'has no disabled flag afterwards (async.ts:474-476)',
      () async {
        final Delayer<int> delayer = Delayer<int>(60);
        int runs = 0;
        Future<int> completion = delayer.trigger(() {
          runs++;
          return 1;
        });
        final Future<void> rejected = expectLater(
          completion,
          throwsA(isA<CancellationError>()),
        );

        delayer.dispose();
        await rejected;
        await _wait(120);
        expect(runs, 0, reason: 'dispose must cancel the pending delay');

        // `dispose() { this.cancel(); }` — upstream `Delayer` keeps no
        // disposed state, so a later trigger schedules again.
        completion = delayer.trigger(() {
          runs++;
          return 2;
        }, 20);
        await _wait(60);
        expect(runs, 1);
        expect(await completion, 2);
      },
    );

    test(
      'a task that throws fails the returned future and the delayer stays '
      'usable (async.ts:447-458)',
      () async {
        final Delayer<int> delayer = Delayer<int>(20);
        int runs = 0;
        final Future<int> failing = delayer.trigger(() {
          runs++;
          throw StateError('boom');
        });
        await expectLater(failing, throwsA(isA<StateError>()));
        expect(runs, 1);

        // A finished run ends the burst; the next trigger starts a new one.
        final Future<int> ok = delayer.trigger(() {
          runs++;
          return 3;
        }, 20);
        await _wait(60);
        expect(await ok, 3);
        expect(runs, 2);
      },
    );

    test(
      'a task returning a rejected future rejects the completion promise '
      '(factory pass-through)',
      () async {
        final Delayer<int> delayer = Delayer<int>(20);
        final Future<int> failing = delayer.trigger(
          () => Future<int>.error(ArgumentError('bad')),
          20,
        );
        await expectLater(failing, throwsA(isA<ArgumentError>()));
        expect(delayer.isTriggered(), isFalse);
      },
    );

    test(
      'a trigger while the task is still running starts a fresh burst '
      '(async.ts:453-457)',
      () async {
        final Delayer<int> delayer = Delayer<int>(20);
        final Completer<int> slow = Completer<int>();
        final Future<int> running = delayer.trigger(() => slow.future);
        await _wait(60); // the first task has started and is awaiting `slow`

        final Future<int> next = delayer.trigger(() => 42, 20);
        await _wait(60);
        expect(
          await next,
          42,
          reason: 'a running task must not block the next burst',
        );

        slow.complete(1);
        expect(await running, 1, reason: 'the in-flight run keeps its value');
      },
    );

    test(
      'microtaskDelay fires on the microtask queue and cancel before it '
      'drops the run (async.ts:384-397, 465)',
      () async {
        final Delayer<int> delayer = Delayer<int>(300);
        int runs = 0;

        delayer.trigger(() {
          runs++;
          return 1;
        }, Delayer.microtaskDelay);
        expect(runs, 0, reason: 'not synchronous');
        // A zero-duration timer runs after every pending microtask, so this
        // drains the `microtaskDeferred` callback *and* the completion chain
        // it schedules without waiting the default 300 ms.
        await Future<void>.delayed(Duration.zero);
        expect(
          runs,
          1,
          reason: 'the microtask deferred runs before any 300 ms timeout',
        );

        final Future<int> pending = delayer.trigger(() {
          runs++;
          return 2;
        }, Delayer.microtaskDelay);
        final Future<void> rejected = expectLater(
          pending,
          throwsA(isA<CancellationError>()),
        );
        delayer.cancel();
        await Future<void>.delayed(Duration.zero);
        await rejected;
        expect(runs, 1, reason: 'a disposed microtask deferred is a no-op');
      },
    );
  });
}
