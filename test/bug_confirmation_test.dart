// Regression tests for three fixed bugs:
// 1. external pop of a useSystem dialog must complete the awaiting caller;
// 2. keepSingle re-show with no explicit tag must reuse the existing dialog;
// 3. commit graph layout must tolerate malformed duplicate-parent input.
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/overlay/dialog_engine/flutter_smart_dialog.dart';
import 'package:semi_design_flutter/src/overlay/dialog_engine/helper/dialog_proxy.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(DialogProxy.instance.resetForTest);

  // BUG 1: externally popping a useSystem dialog leaves the await hanging.
  testWidgets('BUG1 external system dialog pop completes the await', (
    tester,
  ) async {
    await tester.pumpWidget(const SemiApp(home: Text('home')));
    await tester.pump();

    var completed = false;
    SmartDialog.show<void>(
      useSystem: true,
      useAnimation: false,
      builder: (_) => const Text('system-dialog'),
    ).then((_) => completed = true);

    await tester.pumpAndSettle();
    expect(find.text('system-dialog'), findsOneWidget);

    // Simulate Android back / external Navigator.pop of the system route.
    final navigator = DialogProxy.contextNavigator!;
    Navigator.of(navigator, rootNavigator: true).pop();
    await tester.pumpAndSettle();

    expect(
      completed,
      isTrue,
      reason: 'await SmartDialog.show(useSystem: true) must complete when '
          'the system dialog route is popped externally',
    );
  });

  // BUG 2: keepSingle re-show with an identical (const) child fails to rebind
  // the fresh controller, so dismiss() cannot remove or animate the dialog.
  testWidgets('BUG2 keepSingle identical child can be dismissed', (
    tester,
  ) async {
    await tester.pumpWidget(const SemiApp(home: Text('home')));
    await tester.pump();

    const child = Text('same-child');
    SmartDialog.show<void>(
      useAnimation: false,
      builder: (_) => child,
    ).ignore();
    await tester.pump();
    expect(find.text('same-child'), findsOneWidget);

    // Re-show with an identical child and keepSingle: a new controller is
    // created and must be bound to the existing SmartDialogWidget.
    SmartDialog.show<void>(
      useAnimation: false,
      keepSingle: true,
      builder: (_) => child,
    ).ignore();
    await tester.pump();

    final dismiss = SmartDialog.dismiss<void>();
    await tester.pump();
    await tester.pumpAndSettle();
    await dismiss;

    expect(
      find.text('same-child'),
      findsNothing,
      reason: 'dismiss() after a keepSingle re-show with an identical child '
          'must remove the dialog',
    );
  });

  // BUG 3: graph layout throws RangeError on malformed (duplicate-parent)
  // commit topologies instead of degrading gracefully.
  test('BUG3 commit graph tolerates duplicate parents without crashing', () {
    final nodes = [
      SemiCommitGraphNode(id: 'c0', parents: ['c5', 'c3']),
      SemiCommitGraphNode(id: 'c1', parents: ['c8', 'c2', 'c2']),
      SemiCommitGraphNode(id: 'c2', parents: ['c3', 'c5']),
      SemiCommitGraphNode(id: 'c3', parents: ['c4']),
      SemiCommitGraphNode(id: 'c4'),
      SemiCommitGraphNode(id: 'c5', parents: ['c6', 'c6', 'c7']),
      SemiCommitGraphNode(id: 'c6'),
      SemiCommitGraphNode(id: 'c7', parents: ['c8', 'c8', 'c8', 'c8']),
      SemiCommitGraphNode(id: 'c8'),
    ];
    expect(
      () => const SemiCommitGraphLayout().compute(nodes),
      returnsNormally,
      reason: 'commit graph layout must not throw RangeError on malformed '
          'commit data (duplicate parent ids)',
    );
  });
}
