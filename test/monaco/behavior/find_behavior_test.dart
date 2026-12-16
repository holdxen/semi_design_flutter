// Upstream-derived behavior tests for find / replace (MON-F-18, MON-CORE-03).
//
// Every expectation is read from test/monaco/behavior/reference/find.json,
// which is captured from Monaco 0.57 in headless Chromium by
// tool/monaco_behavior/capture_behavior.mjs. The tests drive only the public
// Dart API (`MonacoEditorController` + `FindController` / `FindOptions`) and
// compare user-visible results: match ranges/text, selected ranges, document
// text and replacement counts. JS API shapes and private members are never
// observed here.
//
// Scenarios listed in known_gaps.json still hold their full assertions; they
// are skipped by default so the main suite stays runnable before the gap is
// closed. Run `MONACO_BEHAVIOR_RUN_GAPS=1 flutter test test/monaco/behavior`
// to execute them unchanged and watch them fail.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';

import 'behavior_reference.dart';

const String _family = 'find';

void main() {
  final BehaviorReference reference = loadBehaviorReference(_family);
  final List<BehaviorScenarioSpec> specs = loadBehaviorScenarios(_family);
  final Map<String, BehaviorKnownGap> gaps = loadBehaviorKnownGaps();
  final bool runGaps = runKnownBehaviorGaps;

  group('find behavior reference integrity', () {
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
      final Map<String, BehaviorScenarioSpec> specById =
          <String, BehaviorScenarioSpec>{
            for (final BehaviorScenarioSpec spec in specs) spec.id: spec,
          };
      expect(
        reference.scenarios.keys.toSet(),
        specById.keys.toSet(),
        reason: 'reference and scenarios file must list the same ids',
      );
      for (final MapEntry<String, BehaviorReferenceScenario> entry
          in reference.scenarios.entries) {
        final BehaviorScenarioSpec spec = specById[entry.key]!;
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

    test('known gaps point at captured scenarios and carry evidence', () {
      // known_gaps.json is shared by all behavior families; this test owns the
      // find scenarios only, while options/keybindings tests validate their
      // own ids against their reference files.
      for (final BehaviorKnownGap gap in gaps.values.where(
        (BehaviorKnownGap gap) => reference.scenarios.containsKey(gap.id),
      )) {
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

  group('find behavior (upstream Monaco 0.57 reference)', () {
    for (final MapEntry<String, BehaviorReferenceScenario> entry
        in reference.scenarios.entries) {
      final String id = entry.key;
      final BehaviorReferenceScenario scenario = entry.value;
      final BehaviorKnownGap? gap = gaps[id];
      test(
        id,
        () => _runFindScenario(scenario),
        skip: gap != null && !runGaps
            ? 'TODO(${gap.todo}): ${gap.flutter}'
            : false,
      );
    }
  });

  // The test count is derived from the reference, so adding a scenario
  // automatically adds a test (and, if it exposes a gap, makes the suite fail
  // until the gap is recorded or fixed).
  test(
    'captured scenarios cover matches, navigation and both replace paths',
    () {
      final Set<String> ops = <String>{
        for (final BehaviorReferenceScenario scenario
            in reference.scenarios.values)
          for (final BehaviorStepExpectation step in scenario.expected.steps)
            step.op,
      };
      expect(
        ops,
        containsAll(<String>[
          'findNext',
          'findPrevious',
          'replace',
          'replaceAll',
        ]),
        reason: 'the find slice must exercise every captured operation',
      );
      expect(
        reference.scenarios.values
            .where((BehaviorReferenceScenario s) => s.expected.steps.isEmpty)
            .length,
        greaterThanOrEqualTo(1),
        reason: 'match discovery scenarios must be present',
      );
      expect(
        reference.scenarios.values
            .where((BehaviorReferenceScenario s) => s.expected.matches == null)
            .length,
        greaterThanOrEqualTo(1),
        reason: 'the count-only match-limit scenario must be present',
      );
      expect(reference.scenarios.length, greaterThanOrEqualTo(20));
    },
  );
}

void _runFindScenario(BehaviorReferenceScenario scenario) {
  final BehaviorScenarioSpec input = scenario.input;
  final BehaviorExpected expected = scenario.expected;

  final MonacoEditorController editor = MonacoEditorController(
    text: input.text,
    languageId: 'plaintext',
  );
  addTearDown(editor.dispose);

  // The initial selection is set before the find controller is constructed, so
  // a scenario that selects an existing match starts from that selection just
  // like the upstream editor did.
  final BehaviorRange initial = input.selection;
  editor.setSelections(<Selection>[
    Selection(
      initial.startLineNumber,
      initial.startColumn,
      initial.endLineNumber,
      initial.endColumn,
    ),
  ]);

  final FindController find = FindController(
    editor,
    options: FindOptions(
      searchString: input.searchString,
      replaceString: input.replaceString,
      matchCase: input.matchCase,
      wholeWord: input.wholeWord,
      regex: input.isRegex,
    ),
    loop: input.loop,
  );
  addTearDown(find.dispose);

  final BehaviorRange? scope = input.scope;
  if (scope != null) {
    find.setSearchScope(
      Range(
        scope.startLineNumber,
        scope.startColumn,
        scope.endLineNumber,
        scope.endColumn,
      ),
    );
  }

  expect(
    find.matchCount,
    expected.matchCount,
    reason: '${scenario.id}: match count',
  );
  final List<BehaviorMatch>? expectedMatches = expected.matches;
  if (expectedMatches != null) {
    final List<BehaviorMatch> actualMatches = <BehaviorMatch>[
      for (final match in find.matches)
        BehaviorMatch(
          BehaviorRange(
            match.range.startLineNumber,
            match.range.startColumn,
            match.range.endLineNumber,
            match.range.endColumn,
          ),
          editor.model.getValueInRange(match.range),
        ),
    ];
    expect(
      actualMatches,
      expectedMatches,
      reason: '${scenario.id}: matches (range + matched text)',
    );
  }

  for (final (int index, BehaviorStepExpectation step)
      in expected.steps.indexed) {
    final String reason = '${scenario.id} step ${index + 1} (${step.op})';
    switch (step.op) {
      case 'findNext':
        find.findNext();
        break;
      case 'findPrevious':
        find.findPrevious();
        break;
      case 'replace':
        find.replace();
        break;
      case 'replaceAll':
        final int replaced = find.replaceAll();
        expect(
          replaced,
          step.replaceCount,
          reason: '$reason: replaceAll return count',
        );
        break;
      default:
        fail('$reason: unsupported step op in the Flutter runner');
    }

    expect(
      find.matchCount,
      step.matchCount,
      reason: '$reason: match count after the step',
    );
    final String? expectedText = step.text;
    if (expectedText != null) {
      expect(editor.value, expectedText, reason: '$reason: document text');
    }
    final Selection actualSelection = editor.primarySelection;
    expect(
      BehaviorRange(
        actualSelection.startLineNumber,
        actualSelection.startColumn,
        actualSelection.endLineNumber,
        actualSelection.endColumn,
      ),
      step.selection,
      reason: '$reason: selected range',
    );
  }
}
