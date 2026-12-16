// Upstream-derived behavior tests for editor options (MON-CORE-05).
//
// Every expectation is read from test/monaco/behavior/reference/options.json,
// which is captured from Monaco 0.57 in headless Chromium (macOS platform)
// by tool/monaco_behavior/capture_behavior.mjs. The scenarios use only the
// `plaintext` and `dart` languages; the Dart language configuration comes from
// the upstream VS Code checkout at capture time.
//
// Driver mapping (public Dart API):
//   - document/options -> MonacoEditorController + MonacoEditorOptions
//   - command steps    -> MonacoEditorController.executeCommand
//   - enter steps      -> executeCommand('editor.action.insertNewline')
//                         (what EditorInputBridge does for the Enter action)
//   - type steps       -> SemiCodeEditor + platform text input
//                         (tester.testTextInput.updateEditingValue), because
//                         single-cursor auto-closing / overtype / surround are
//                         applied by the input bridge, not by applyTextInput.
//
// Scenarios listed in known_gaps.json still hold their full assertions; they
// are skipped by default so the main suite stays runnable before the gap is
// closed. Run `MONACO_BEHAVIOR_RUN_GAPS=1 flutter test test/monaco/behavior`
// to execute them unchanged and watch them fail.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';

import 'behavior_reference.dart';

const String _family = 'options';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, height: 240, child: child),
    ),
  ),
);

MonacoEditorOptions _optionsFrom(Map<String, Object?> values) {
  final MonacoEditorOptions defaults = MonacoEditorOptions.defaults;
  String enumName(String key, String fallback) =>
      values[key] as String? ?? fallback;
  return MonacoEditorOptions(
    tabSize: values['tabSize'] as int? ?? defaults.tabSize,
    insertSpaces: values['insertSpaces'] as bool? ?? defaults.insertSpaces,
    detectIndentation:
        values['detectIndentation'] as bool? ?? defaults.detectIndentation,
    autoIndent: MonacoAutoIndent.values.byName(
      enumName('autoIndent', defaults.autoIndent.name),
    ),
    autoClosingBrackets: MonacoAutoClosingBehavior.values.byName(
      enumName('autoClosingBrackets', defaults.autoClosingBrackets.name),
    ),
    autoClosingQuotes: MonacoAutoClosingBehavior.values.byName(
      enumName('autoClosingQuotes', defaults.autoClosingQuotes.name),
    ),
    autoClosingOvertype: MonacoAutoClosingOvertype.values.byName(
      enumName('autoClosingOvertype', defaults.autoClosingOvertype.name),
    ),
    autoSurround: MonacoAutoSurround.values.byName(
      enumName('autoSurround', defaults.autoSurround.name),
    ),
    trimAutoWhitespace:
        values['trimAutoWhitespace'] as bool? ?? defaults.trimAutoWhitespace,
    wordSeparators:
        values['wordSeparators'] as String? ?? defaults.wordSeparators,
    // `autoClosingDelete` is exposed through extraOptions on the Dart side.
    extraOptions: <String, Object?>{
      'autoClosingDelete': values['autoClosingDelete'] as String? ?? 'auto',
    },
  );
}

void _expectSelection(Selection actual, BehaviorRange expected, String reason) {
  expect(
    BehaviorRange(
      actual.startLineNumber,
      actual.startColumn,
      actual.endLineNumber,
      actual.endColumn,
    ),
    expected,
    reason: reason,
  );
}

void main() {
  final OptionsReference reference = loadOptionsReference();
  final List<OptionsScenarioSpec> specs = loadOptionsScenarios();
  final Map<String, BehaviorKnownGap> gaps = loadBehaviorKnownGaps();
  final bool runGaps = runKnownBehaviorGaps;

  group('options behavior reference integrity', () {
    test('reference pins the upstream baseline from the closure plan', () {
      expect(reference.family, _family);
      expect(reference.upstream['monacoVersion'], '0.57.0');
      expect(reference.upstream['monacoCommit'], '85549d055d7');
      expect(reference.upstream['vscodeCommit'], 'bfbf12b35b9');
      expect(reference.upstream['platform'], 'mac');
      expect(reference.generatedAt, isNotEmpty);
      expect(reference.scenarios, isNotEmpty);
    });

    test('scenario inputs match the captured reference (no stale capture)', () {
      final Map<String, OptionsScenarioSpec> specById =
          <String, OptionsScenarioSpec>{
            for (final OptionsScenarioSpec spec in specs) spec.id: spec,
          };
      expect(
        reference.scenarios.keys.toSet(),
        specById.keys.toSet(),
        reason: 'reference and scenarios file must list the same ids',
      );
      for (final MapEntry<String, OptionsReferenceScenario> entry
          in reference.scenarios.entries) {
        final OptionsScenarioSpec spec = specById[entry.key]!;
        expect(
          entry.value.description,
          spec.description,
          reason: '${entry.key}: description drifted from the scenario file',
        );
        expect(
          entry.value.input.toInputJson(),
          spec.toInputJson(),
          reason:
              '${entry.key}: reference input differs from the scenario file; '
              're-run capture_behavior.mjs instead of editing the reference',
        );
      }
    });

    test('known gaps for this family point at captured scenarios', () {
      for (final BehaviorKnownGap gap in gaps.values) {
        if (!reference.scenarios.containsKey(gap.id)) continue;
        expect(gap.todo, isNotEmpty, reason: '${gap.id}: todo is required');
        expect(
          gap.upstream,
          isNotEmpty,
          reason: '${gap.id}: upstream evidence is required',
        );
        expect(
          gap.flutter,
          isNotEmpty,
          reason: '${gap.id}: Flutter side location is required',
        );
        expect(
          gap.observed,
          isNotEmpty,
          reason: '${gap.id}: observed mismatch is required',
        );
      }
    });
  });

  group('options behavior (upstream Monaco 0.57 reference)', () {
    for (final MapEntry<String, OptionsReferenceScenario> entry
        in reference.scenarios.entries) {
      final String id = entry.key;
      final OptionsReferenceScenario scenario = entry.value;
      final BehaviorKnownGap? gap = gaps[id];
      testWidgets(id, (WidgetTester tester) async {
        if (gap != null && !runGaps) {
          markTestSkipped('TODO(${gap.todo}): ${gap.flutter}');
          return;
        }
        await _runOptionsScenario(tester, scenario);
      });
    }
  });

  test('captured scenarios cover indentation, detection and auto-closing', () {
    final Set<String> ops = <String>{
      for (final OptionsReferenceScenario scenario
          in reference.scenarios.values)
        for (final OptionsStepExpectation step in scenario.expected.steps)
          step.op,
    };
    expect(ops, containsAll(<String>['type', 'command', 'enter']));
    expect(
      reference.scenarios.values
          .map((OptionsReferenceScenario s) => s.input.languageId)
          .toSet(),
      containsAll(<String>['plaintext', 'dart']),
    );
    final Set<String> autoIndent = <String>{
      for (final OptionsReferenceScenario s in reference.scenarios.values)
        s.input.options['autoIndent'] as String,
    };
    expect(autoIndent, containsAll(<String>['none', 'keep', 'full']));
    final Set<String> closing = <String>{
      for (final OptionsReferenceScenario s in reference.scenarios.values)
        s.input.options['autoClosingBrackets'] as String,
    };
    expect(closing, containsAll(<String>['always', 'never']));
    final Set<String> overtype = <String>{
      for (final OptionsReferenceScenario s in reference.scenarios.values)
        s.input.options['autoClosingOvertype'] as String,
    };
    expect(overtype, containsAll(<String>['auto', 'always']));
    final Set<String> surround = <String>{
      for (final OptionsReferenceScenario s in reference.scenarios.values)
        s.input.options['autoSurround'] as String,
    };
    expect(surround, containsAll(<String>['languageDefined', 'never']));
    expect(
      reference.scenarios.values.any(
        (OptionsReferenceScenario s) =>
            s.input.options['detectIndentation'] == true,
      ),
      isTrue,
    );
    expect(
      reference.scenarios.values.any(
        (OptionsReferenceScenario s) =>
            s.input.options['detectIndentation'] == false,
      ),
      isTrue,
    );
    expect(
      reference.scenarios.values.any(
        (OptionsReferenceScenario s) =>
            s.input.options['insertSpaces'] == false,
      ),
      isTrue,
    );
    expect(reference.scenarios.length, greaterThanOrEqualTo(20));
  });
}

Future<void> _runOptionsScenario(
  WidgetTester tester,
  OptionsReferenceScenario scenario,
) async {
  final OptionsScenarioSpec input = scenario.input;
  final OptionsExpected expected = scenario.expected;

  final MonacoEditorController controller = MonacoEditorController(
    text: input.text,
    languageId: input.languageId,
    options: _optionsFrom(input.options),
  );
  addTearDown(controller.dispose);
  final FocusNode focus = FocusNode();
  addTearDown(focus.dispose);

  final BehaviorRange initial = input.selection;
  controller.setSelections(<Selection>[
    Selection(
      initial.startLineNumber,
      initial.startColumn,
      initial.endLineNumber,
      initial.endColumn,
    ),
  ]);

  await tester.pumpWidget(
    _host(SemiCodeEditor(controller: controller, focusNode: focus)),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();

  expect(
    controller.tabSize,
    expected.initial.tabSize,
    reason: '${scenario.id}: effective tabSize',
  );
  expect(
    controller.insertSpaces,
    expected.initial.insertSpaces,
    reason: '${scenario.id}: effective insertSpaces',
  );
  expect(
    controller.value,
    expected.initial.document,
    reason: '${scenario.id}: initial document text',
  );
  _expectSelection(
    controller.primarySelection,
    expected.initial.selection,
    '${scenario.id}: initial selection',
  );

  expect(
    expected.steps.length,
    input.steps.length,
    reason: '${scenario.id}: expected steps must mirror the input steps',
  );

  for (final (int index, OptionsStepExpectation step)
      in expected.steps.indexed) {
    final String reason = '${scenario.id} step ${index + 1} (${step.op})';
    switch (step.op) {
      case 'type':
        final String typed = step.typed!;
        final Selection selection = controller.primarySelection;
        final int start = controller.model.getOffsetAt(
          selection.startLineNumber,
          selection.startColumn,
        );
        final int end = controller.model.getOffsetAt(
          selection.endLineNumber,
          selection.endColumn,
        );
        final String next = controller.value.replaceRange(start, end, typed);
        tester.testTextInput.updateEditingValue(
          TextEditingValue(
            text: next,
            selection: TextSelection.collapsed(offset: start + typed.length),
          ),
        );
        await tester.pump();
        break;
      case 'enter':
        controller.executeCommand('editor.action.insertNewline');
        await tester.pump();
        break;
      case 'command':
        controller.executeCommand(step.id!);
        await tester.pump();
        break;
      default:
        fail('$reason: unsupported step op in the Flutter runner');
    }
    expect(controller.value, step.document, reason: '$reason: document text');
    _expectSelection(
      controller.primarySelection,
      step.selection,
      '$reason: selected range',
    );
  }
}
