// Upstream-derived behavior tests for the diff algorithms (MON-CORE-10).
//
// Every expectation is read from test/monaco/behavior/reference/diff.json,
// which is captured from Monaco 0.57's real diff stack in headless Chromium
// (macOS platform):
//   * `DefaultLinesDiffComputer` (modern line diff, moves, inner changes);
//   * `LegacyLinesDiffComputer` (legacy diff computer);
//   * `stringDiff` / `LcsDiff` (base Myers LCS).
//
// The Flutter side calls the diff subsystem's public entry
// (`package:semi_design_flutter/src/monaco/diff/diff.dart`) directly and
// compares only the canonical result: line ranges, inner character mappings,
// moved-text mappings, timeout flag and LCS change offsets. No JS API shape,
// class name or private member is compared.
//
// Scenarios listed in known_gaps.json still hold their full assertions; they
// are skipped by default so the main suite stays runnable before the gap is
// closed. Run `MONACO_BEHAVIOR_RUN_GAPS=1 flutter test test/monaco/behavior`
// to execute them unchanged and watch them fail.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/diff.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'behavior_reference.dart';

const String _family = 'diff';

BehaviorRange _rangeOut(Range range) => BehaviorRange(
  range.startLineNumber,
  range.startColumn,
  range.endLineNumber,
  range.endColumn,
);

Map<String, Object?> _changeOut(DetailedLineRangeMapping change) =>
    <String, Object?>{
      'original': <String, Object?>{
        'startLineNumber': change.original.startLineNumber,
        'endLineNumberExclusive': change.original.endLineNumberExclusive,
      },
      'modified': <String, Object?>{
        'startLineNumber': change.modified.startLineNumber,
        'endLineNumberExclusive': change.modified.endLineNumberExclusive,
      },
      'innerChanges': <Object?>[
        for (final RangeMapping mapping
            in change.innerChanges ?? const <RangeMapping>[])
          <String, Object?>{
            'originalRange': _rangeOut(mapping.originalRange).toJson(),
            'modifiedRange': _rangeOut(mapping.modifiedRange).toJson(),
          },
      ],
    };

Map<String, Object?> _runLinesDiff(DiffScenarioSpec input) {
  final ILinesDiffComputer computer = switch (input.algorithm) {
    'default' => DefaultLinesDiffComputer(),
    'legacy' => LegacyLinesDiffComputer(),
    _ => throw StateError('Unsupported lines-diff algorithm "${input.algorithm}"'),
  };
  final Map<String, Object?> options = input.options;
  final LinesDiff result = computer.computeDiff(
    input.original.split('\n'),
    input.modified.split('\n'),
    ILinesDiffComputerOptions(
      ignoreTrimWhitespace: options['ignoreTrimWhitespace']! as bool,
      maxComputationTimeMs: options['maxComputationTimeMs']! as int,
      computeMoves: options['computeMoves']! as bool,
      extendToSubwords: options['extendToSubwords']! as bool,
    ),
  );
  return <String, Object?>{
    'changes': <Object?>[
      for (final DetailedLineRangeMapping change in result.changes)
        _changeOut(change),
    ],
    'moves': <Object?>[
      for (final MovedText move in result.moves)
        <String, Object?>{
          'original': <String, Object?>{
            'startLineNumber': move.lineRangeMapping.original.startLineNumber,
            'endLineNumberExclusive':
                move.lineRangeMapping.original.endLineNumberExclusive,
          },
          'modified': <String, Object?>{
            'startLineNumber': move.lineRangeMapping.modified.startLineNumber,
            'endLineNumberExclusive':
                move.lineRangeMapping.modified.endLineNumberExclusive,
          },
          'changes': <Object?>[
            for (final DetailedLineRangeMapping change in move.changes)
              _changeOut(change),
          ],
        },
    ],
    'hitTimeout': result.hitTimeout,
  };
}

Map<String, Object?> _runLcsDiff(DiffScenarioSpec input) {
  // Upstream `stringDiff` is `new LcsDiff(new StringDiffSequence(...), ...)`.
  // The Dart `LcsDiff` with `StringDiffSequence` is the same code-unit Myers
  // implementation; it is used here directly so the comparison is against the
  // algorithm, not the Dart `stringDiff` convenience wrapper (which deliberately
  // avoids splitting surrogate pairs on top of LCS).
  final List<DiffChange> changes = LcsDiff(
    StringDiffSequence(input.original),
    StringDiffSequence(input.modified),
  ).computeDiff(input.options['pretty']! as bool).changes;
  return <String, Object?>{
    'changes': <Object?>[
      for (final DiffChange change in changes)
        <String, Object?>{
          'originalStart': change.originalStart,
          'originalLength': change.originalLength,
          'modifiedStart': change.modifiedStart,
          'modifiedLength': change.modifiedLength,
        },
    ],
  };
}

Map<String, Object?> _actualDiffResult(DiffScenarioSpec input) {
  switch (input.algorithm) {
    case 'lcs':
      return _runLcsDiff(input);
    case 'default':
    case 'legacy':
      return _runLinesDiff(input);
    default:
      throw StateError('Unsupported diff algorithm "${input.algorithm}"');
  }
}

void main() {
  final DiffReference reference = loadDiffReference();
  final List<DiffScenarioSpec> specs = loadDiffScenarios();
  final Map<String, BehaviorKnownGap> gaps = loadBehaviorKnownGaps();
  final bool runGaps = runKnownBehaviorGaps;

  group('diff behavior reference integrity', () {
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
      final Map<String, DiffScenarioSpec> specById =
          <String, DiffScenarioSpec>{
            for (final DiffScenarioSpec spec in specs) spec.id: spec,
          };
      expect(
        reference.scenarios.keys.toSet(),
        specById.keys.toSet(),
        reason: 'reference and scenarios file must list the same ids',
      );
      for (final MapEntry<String, DiffReferenceScenario> entry
          in reference.scenarios.entries) {
        final DiffScenarioSpec spec = specById[entry.key]!;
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

  group('diff behavior (upstream Monaco 0.57 reference)', () {
    for (final MapEntry<String, DiffReferenceScenario> entry
        in reference.scenarios.entries) {
      final String id = entry.key;
      final DiffReferenceScenario scenario = entry.value;
      final BehaviorKnownGap? gap = gaps[id];
      test(
        id,
        () {
          final Map<String, Object?> actual = _actualDiffResult(
            scenario.input,
          );
          expect(
            actual,
            scenario.expected.toJson(),
            reason:
                '$id: diff result differs from upstream (${scenario.input.algorithm})',
          );
        },
        skip: gap != null && !runGaps
            ? 'TODO(${gap.todo}): ${gap.flutter}'
            : false,
      );
    }
  });

  test('captured scenarios cover algorithms, moves, whitespace and boundaries', () {
    expect(reference.scenarios.length, greaterThanOrEqualTo(10));
    expect(reference.scenarios.length, lessThanOrEqualTo(15));

    final Set<String> algorithms = <String>{
      for (final DiffReferenceScenario s in reference.scenarios.values)
        s.input.algorithm,
    };
    expect(algorithms, containsAll(<String>['default', 'legacy', 'lcs']));

    final Iterable<LinesDiffExpected> linesExpected = reference
        .scenarios
        .values
        .map((DiffReferenceScenario s) => s.expected)
        .whereType<LinesDiffExpected>();
    final Iterable<LcsDiffExpected> lcsExpected = reference
        .scenarios
        .values
        .map((DiffReferenceScenario s) => s.expected)
        .whereType<LcsDiffExpected>();

    expect(
      linesExpected.any((LinesDiffExpected e) => e.changes.isNotEmpty),
      isTrue,
      reason: 'at least one lines-diff scenario must report changes',
    );
    expect(
      linesExpected.any((LinesDiffExpected e) => e.changes.isEmpty),
      isTrue,
      reason: 'at least one lines-diff scenario must report no changes',
    );
    expect(
      linesExpected.any(
        (LinesDiffExpected e) =>
            e.changes.any((DiffLineChange c) => c.innerChanges.isNotEmpty),
      ),
      isTrue,
      reason: 'at least one lines-diff change must include inner changes',
    );
    expect(
      linesExpected.any((LinesDiffExpected e) => e.moves.isNotEmpty),
      isTrue,
      reason: 'at least one scenario must exercise moved-line detection',
    );
    expect(
      lcsExpected.any((LcsDiffExpected e) => e.changes.isNotEmpty),
      isTrue,
      reason: 'at least one LCS scenario must report character changes',
    );

    final Set<bool> ignoreTrimWhitespace = <bool>{
      for (final DiffReferenceScenario s in reference.scenarios.values)
        if (s.input.algorithm != 'lcs')
          s.input.options['ignoreTrimWhitespace']! as bool,
    };
    expect(
      ignoreTrimWhitespace,
      containsAll(<bool>[true, false]),
      reason: 'both ignoreTrimWhitespace settings must be covered',
    );

    expect(
      reference.scenarios.values.any(
        (DiffReferenceScenario s) =>
            s.input.algorithm == 'default' &&
            s.input.original.isEmpty &&
            s.input.modified.isNotEmpty,
      ),
      isTrue,
      reason: 'the empty-original boundary must be covered',
    );
  });
}
