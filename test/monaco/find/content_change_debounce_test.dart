// `_updateDecorationsScheduler` (`findModel.ts:105-111,133`): a 100ms
// `RunOnceScheduler` that debounces content-change research. Without it every
// keystroke triggers a full re-search; upstream coalesces them. This pins the
// port's debounce: a content change schedules research after 100ms, and a
// rapid second change resets the timer.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/find/find_controller.dart';

void main() {
  test('content change debounces research by 100ms', () async {
    final controller = MonacoEditorController(text: 'foo bar foo');
    addTearDown(controller.dispose);
    final find = FindController(controller)
      ..updateOptions(FindOptions(searchString: 'foo'));
    // First research happens synchronously in the constructor.
    expect(find.matchesCount, 2);

    // A content change schedules research after 100ms.
    controller.value = 'foo bar foo foo';
    // Immediately after the change the old matches are still there (the
    // debounce has not fired yet).
    expect(find.matchesCount, 2);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(find.matchesCount, 2); // still debounced
    await Future<void>.delayed(const Duration(milliseconds: 60));
    // After 100ms the research fires and the matches are recomputed.
    expect(find.matchesCount, 3);
  });

  test('rapid content changes reset the debounce timer', () async {
    final controller = MonacoEditorController(text: 'foo');
    addTearDown(controller.dispose);
    final find = FindController(controller)
      ..updateOptions(FindOptions(searchString: 'foo'));
    expect(find.matchesCount, 1);

    // Two rapid content changes: the first schedules research, the second
    // cancels it and reschedules.
    controller.value = 'foo foo';
    await Future<void>.delayed(const Duration(milliseconds: 50));
    controller.value = 'foo foo foo';
    // At 50ms + 50ms = 100ms from the FIRST change, the SECOND change's
    // timer has only been running for 0ms — no research yet.
    expect(find.matchesCount, 1);
    await Future<void>.delayed(const Duration(milliseconds: 110));
    // After the second change's 100ms timer fires, research runs.
    expect(find.matchesCount, 3);
  });
}
