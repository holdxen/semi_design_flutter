// Inline progress (`contrib/inlineProgress/browser/inlineProgress.ts`).
//
// Expected behavior comes from upstream `InlineProgressManager`:
//   * 500 ms show delay, overridable per operation;
//   * one current operation at a time (operation id/token), newer replaces
//     older, and an old operation's completion only clears while it is still
//     current;
//   * the placeholder decoration and widget exist only after the delay;
//   * clicking cancels through the delegate's `cancel()` callback;
//   * dispose clears state/timer and releases listeners.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/inline_progress.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const Position _anchor = Position(2, 3);

void main() {
  testWidgets('delays the widget and decoration by 500 ms by default', (
    WidgetTester tester,
  ) async {
    final InlineProgressManager manager = InlineProgressManager(id: 'test');
    addTearDown(manager.dispose);
    final InlineProgressOperation operation = manager.show(
      position: _anchor,
      title: 'Working...',
    );

    // Pending: token exists, nothing is displayed yet.
    expect(operation.isActive, isTrue);
    expect(operation.isVisible, isFalse);
    expect(manager.current, same(operation));
    expect(manager.isShowing, isFalse);
    expect(manager.decoration, isNull);
    expect(operation.decoration, isNull);

    await tester.pump(const Duration(milliseconds: 499));
    expect(manager.isShowing, isFalse);
    expect(manager.decoration, isNull);

    await tester.pump(const Duration(milliseconds: 2));
    expect(operation.isVisible, isTrue);
    expect(manager.isShowing, isTrue);
    expect(manager.current, same(operation));
    final InlineProgressDecoration? decoration = manager.decoration;
    expect(decoration, isNotNull);
    // The decoration is the empty range at the anchor position.
    expect(decoration!.range, Range(2, 3, 2, 3));
    expect(operation.range, Range(2, 3, 2, 3));
    expect(operation.title, 'Working...');
    expect(operation.position, _anchor);

    manager.dispose();
  });

  testWidgets('delayOverride replaces the 500 ms delay for one operation', (
    WidgetTester tester,
  ) async {
    final InlineProgressManager manager = InlineProgressManager(id: 'test');
    addTearDown(manager.dispose);
    manager.show(
      position: _anchor,
      title: 'Fast',
      delayOverride: const Duration(milliseconds: 10),
    );
    await tester.pump(const Duration(milliseconds: 9));
    expect(manager.isShowing, isFalse);
    await tester.pump(const Duration(milliseconds: 2));
    expect(manager.isShowing, isTrue);
    manager.dispose();
  });

  testWidgets(
    'showWhile hides fast operations and clears when the future ends',
    (WidgetTester tester) async {
      final InlineProgressManager manager = InlineProgressManager(id: 'test');
      addTearDown(manager.dispose);

      // A future that settles before the delay never shows the spinner.
      final List<int> notifications = <int>[];
      manager.addListener(() => notifications.add(manager.isShowing ? 1 : 0));
      manager.showWhile<void>(
        position: _anchor,
        title: 'Quick',
        future: Future<void>.value(),
      );
      await tester.pump();
      expect(manager.current, isNull);
      expect(manager.isShowing, isFalse);
      expect(manager.decoration, isNull);
      expect(notifications, isNot(contains(1)));

      // A future that outlives the delay shows it and then clears.
      final Completer<String> completer = Completer<String>();
      final Future<String> result = manager.showWhile<String>(
        position: const Position(1, 1),
        title: 'Slow',
        future: completer.future,
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(manager.isShowing, isTrue);
      expect(manager.current!.title, 'Slow');
      completer.complete('done');
      expect(await result, 'done');
      await tester.pump();
      expect(manager.current, isNull);
      expect(manager.isShowing, isFalse);
      expect(manager.decoration, isNull);
      manager.dispose();
    },
  );

  testWidgets('cancel clears immediately and invokes the cancel callback', (
    WidgetTester tester,
  ) async {
    final InlineProgressManager manager = InlineProgressManager(id: 'test');
    addTearDown(manager.dispose);
    int cancelled = 0;
    final InlineProgressOperation operation = manager.show(
      position: _anchor,
      title: 'Cancellable',
      onCancel: () => cancelled++,
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(manager.isShowing, isTrue);

    // Clicking the widget calls cancel() with no token.
    expect(manager.cancel(), isTrue);
    expect(cancelled, 1);
    expect(manager.current, isNull);
    expect(manager.isShowing, isFalse);
    expect(manager.decoration, isNull);
    expect(operation.isCancelled, isTrue);
    expect(operation.isActive, isFalse);

    // The operation token cancel after the fact is a no-op.
    expect(operation.cancel(), isFalse);
    expect(cancelled, 1);
    manager.dispose();
  });

  testWidgets('operation token cancel only cancels the matching operation', (
    WidgetTester tester,
  ) async {
    final InlineProgressManager manager = InlineProgressManager(id: 'test');
    addTearDown(manager.dispose);
    int firstCancelled = 0;
    int secondCancelled = 0;
    final InlineProgressOperation first = manager.show(
      position: _anchor,
      title: 'First',
      onCancel: () => firstCancelled++,
    );
    final InlineProgressOperation second = manager.show(
      position: _anchor,
      title: 'Second',
      onCancel: () => secondCancelled++,
    );
    expect(second.id, greaterThan(first.id));

    // The stale token cannot cancel the newer operation.
    expect(first.cancel(), isFalse);
    expect(firstCancelled, 0);
    expect(manager.current, same(second));

    expect(second.cancel(), isTrue);
    expect(secondCancelled, 1);
    expect(firstCancelled, 0);
    expect(manager.current, isNull);

    // The manager-level fallback callback runs when the operation has none.
    int fallback = 0;
    manager.onCancel = (InlineProgressOperation operation) => fallback++;
    final InlineProgressOperation third = manager.show(
      position: _anchor,
      title: 'Third',
    );
    expect(third.cancel(), isTrue);
    expect(fallback, 1);
    manager.dispose();
  });

  testWidgets(
    'a newer operation replaces the old one; old completion is ignored',
    (WidgetTester tester) async {
      final InlineProgressManager manager = InlineProgressManager(id: 'test');
      addTearDown(manager.dispose);

      final Completer<void> firstFuture = Completer<void>();
      final Completer<void> secondFuture = Completer<void>();
      final Future<void> first = manager.showWhile<void>(
        position: _anchor,
        title: 'First',
        future: firstFuture.future,
      );
      // Start the second before the first delay elapsed.
      final Future<void> second = manager.showWhile<void>(
        position: const Position(4, 1),
        title: 'Second',
        future: secondFuture.future,
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(manager.current!.title, 'Second');
      expect(manager.current!.position, const Position(4, 1));

      // The first future settling must not clear the second operation.
      firstFuture.complete();
      await first;
      await tester.pump();
      expect(manager.current, isNotNull);
      expect(manager.current!.title, 'Second');
      expect(manager.isShowing, isTrue);

      secondFuture.complete();
      await second;
      await tester.pump();
      expect(manager.current, isNull);
      expect(manager.isShowing, isFalse);
      manager.dispose();
    },
  );

  testWidgets('cancelling a showWhile operation ignores its late completion', (
    WidgetTester tester,
  ) async {
    final InlineProgressManager manager = InlineProgressManager(id: 'test');
    addTearDown(manager.dispose);
    int cancelled = 0;
    final Completer<void> completer = Completer<void>();
    final Future<void> result = manager.showWhile<void>(
      position: _anchor,
      title: 'Cancellable',
      future: completer.future,
      onCancel: () => cancelled++,
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(manager.isShowing, isTrue);

    // Clicking the spinner cancels and hides immediately.
    expect(manager.cancel(), isTrue);
    expect(cancelled, 1);
    expect(manager.current, isNull);
    expect(manager.isShowing, isFalse);
    expect(manager.decoration, isNull);

    // The host future still settles; its completion must not disturb anything.
    completer.complete();
    await result;
    await tester.pump();
    expect(manager.current, isNull);
    expect(manager.isShowing, isFalse);
    expect(cancelled, 1);
    manager.dispose();
  });

  testWidgets('a superseded pending timer never fires', (
    WidgetTester tester,
  ) async {
    final InlineProgressManager manager = InlineProgressManager(id: 'test');
    addTearDown(manager.dispose);
    int notifications = 0;
    manager.addListener(() => notifications++);

    manager.show(
      position: _anchor,
      title: 'First',
      onCancel: () {},
      delayOverride: const Duration(milliseconds: 100),
    );
    manager.show(
      position: _anchor,
      title: 'Second',
      delayOverride: const Duration(milliseconds: 300),
    );
    await tester.pump(const Duration(milliseconds: 150));
    // The first timer would have fired by now if it had not been cancelled.
    expect(manager.current!.title, 'Second');
    expect(manager.isShowing, isFalse);
    expect(manager.decoration, isNull);

    await tester.pump(const Duration(milliseconds: 160));
    expect(manager.isShowing, isTrue);
    expect(manager.current!.title, 'Second');
    manager.dispose();
  });

  testWidgets('clear() hides without invoking the cancel callback', (
    WidgetTester tester,
  ) async {
    final InlineProgressManager manager = InlineProgressManager(id: 'test');
    addTearDown(manager.dispose);
    int cancelled = 0;
    final InlineProgressOperation operation = manager.show(
      position: _anchor,
      title: 'Clearable',
      onCancel: () => cancelled++,
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(manager.isShowing, isTrue);

    manager.clear();
    expect(manager.current, isNull);
    expect(manager.isShowing, isFalse);
    expect(manager.decoration, isNull);
    expect(operation.isCancelled, isFalse);
    expect(cancelled, 0);

    // Clearing an idle manager is a no-op.
    manager.clear();
    manager.dispose();
  });

  testWidgets(
    'dispose clears the timer/state and invokes onDispose only once',
    (WidgetTester tester) async {
      final InlineProgressManager manager = InlineProgressManager(id: 'test');
      int disposed = 0;
      int cancelled = 0;
      manager.onDispose = () => disposed++;
      manager.show(
        position: _anchor,
        title: 'Pending',
        onCancel: () => cancelled++,
      );
      manager.dispose();
      expect(disposed, 1);
      // Disposing the manager does not cancel the host operation (upstream).
      expect(cancelled, 0);
      expect(manager.current, isNull);
      expect(manager.isShowing, isFalse);
      await tester.pump(const Duration(milliseconds: 600));
      expect(manager.isShowing, isFalse);
      expect(manager.decoration, isNull);

      manager.dispose();
      expect(disposed, 1);
      expect(manager.cancel(), isFalse);
      expect(
        () => manager.show(position: _anchor, title: 'After dispose'),
        throwsStateError,
      );
    },
  );

  testWidgets('listeners observe pending, visible and clear transitions', (
    WidgetTester tester,
  ) async {
    final InlineProgressManager manager = InlineProgressManager(id: 'test');
    addTearDown(manager.dispose);
    final List<bool> states = <bool>[];
    manager.addListener(() => states.add(manager.isShowing));

    final InlineProgressOperation operation = manager.show(
      position: _anchor,
      title: 'Listen',
      onCancel: () {},
    );
    expect(states, <bool>[false]);
    await tester.pump(const Duration(milliseconds: 500));
    expect(states, <bool>[false, true]);
    operation.cancel();
    expect(states, <bool>[false, true, false]);

    manager.removeListener(() {}); // unknown listener is ignored
    manager.dispose();
  });
}
