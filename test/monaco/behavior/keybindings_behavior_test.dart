// Upstream-derived behavior tests for default keybinding resolution
// (MON-CORE-07 keybinding resolution, MON-CORE-08 context keys / when clauses).
//
// Every expectation is read from test/monaco/behavior/reference/keybindings.json,
// which is captured from Monaco 0.57 by resolving the real default keybinding
// table through KeybindingResolver on macOS, Windows and Linux pages (matching
// User-Agent). The Flutter side builds the same resolver from
// `defaultMonacoKeybindings(os:)`, resolves the same chord(s) against an
// explicit `ContextKeyService`, and compares only the resolved command id.
//
// Scenarios listed in known_gaps.json still hold their full assertions; they
// are skipped by default so the main suite stays runnable before the gap is
// closed. Run `MONACO_BEHAVIOR_RUN_GAPS=1 flutter test test/monaco/behavior`
// to execute them unchanged and watch them fail.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';

import 'behavior_reference.dart';

const String _family = 'keybindings';

const Map<String, EditorKey> _keys = <String, EditorKey>{
  'A': EditorKey.keyA,
  'B': EditorKey.keyB,
  'C': EditorKey.keyC,
  'D': EditorKey.keyD,
  'E': EditorKey.keyE,
  'F': EditorKey.keyF,
  'H': EditorKey.keyH,
  'I': EditorKey.keyI,
  'J': EditorKey.keyJ,
  'K': EditorKey.keyK,
  'L': EditorKey.keyL,
  'N': EditorKey.keyN,
  'O': EditorKey.keyO,
  'P': EditorKey.keyP,
  'T': EditorKey.keyT,
  'U': EditorKey.keyU,
  'V': EditorKey.keyV,
  'X': EditorKey.keyX,
  'Y': EditorKey.keyY,
  'Z': EditorKey.keyZ,
  'LeftArrow': EditorKey.arrowLeft,
  'RightArrow': EditorKey.arrowRight,
  'UpArrow': EditorKey.arrowUp,
  'DownArrow': EditorKey.arrowDown,
  'Home': EditorKey.home,
  'End': EditorKey.end,
  'PageUp': EditorKey.pageUp,
  'PageDown': EditorKey.pageDown,
  'Backspace': EditorKey.backspace,
  'Del': EditorKey.delete,
  'Enter': EditorKey.enter,
  'Tab': EditorKey.tab,
  'Escape': EditorKey.escape,
  'F3': EditorKey.f3,
  '[': EditorKey.bracketLeft,
  ']': EditorKey.bracketRight,
  '\\': EditorKey.backslash,
  '/': EditorKey.slash,
};

MonacoOperatingSystem _os(String value) => switch (value) {
  'mac' => MonacoOperatingSystem.mac,
  'windows' => MonacoOperatingSystem.windows,
  'linux' => MonacoOperatingSystem.linux,
  _ => throw StateError('Unknown scenario os "$value"'),
};

EditorKeyChord _chord(KeybindingsChordSpec spec) {
  final EditorKey? key = _keys[spec.key];
  if (key == null) {
    throw StateError('Unknown key label "${spec.key}" in the Flutter runner');
  }
  return EditorKeyChord(
    key,
    ctrl: spec.ctrl,
    shift: spec.shift,
    alt: spec.alt,
    meta: spec.meta,
  );
}

void main() {
  final KeybindingsReference reference = loadKeybindingsReference();
  final List<KeybindingsScenarioSpec> specs = loadKeybindingsScenarios();
  final Map<String, BehaviorKnownGap> gaps = loadBehaviorKnownGaps();
  final bool runGaps = runKnownBehaviorGaps;

  group('keybindings behavior reference integrity', () {
    test('reference pins the upstream baseline and platform pages', () {
      expect(reference.family, _family);
      expect(reference.upstream['monacoVersion'], '0.57.0');
      expect(reference.upstream['monacoCommit'], '85549d055d7');
      expect(reference.upstream['vscodeCommit'], 'bfbf12b35b9');
      expect(reference.upstream['platform'], 'mac+windows+linux');
      expect(reference.upstream['platforms'], <String>[
        'mac',
        'windows',
        'linux',
      ]);
      expect(reference.generatedAt, isNotEmpty);
      expect(reference.scenarios, isNotEmpty);
    });

    test('scenario inputs match the captured reference (no stale capture)', () {
      final Map<String, KeybindingsScenarioSpec> specById =
          <String, KeybindingsScenarioSpec>{
            for (final KeybindingsScenarioSpec spec in specs) spec.id: spec,
          };
      expect(
        reference.scenarios.keys.toSet(),
        specById.keys.toSet(),
        reason: 'reference and scenarios file must list the same ids',
      );
      for (final MapEntry<String, KeybindingsReferenceScenario> entry
          in reference.scenarios.entries) {
        final KeybindingsScenarioSpec spec = specById[entry.key]!;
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

  group('keybindings behavior (upstream Monaco 0.57 reference)', () {
    for (final MapEntry<String, KeybindingsReferenceScenario> entry
        in reference.scenarios.entries) {
      final String id = entry.key;
      final KeybindingsReferenceScenario scenario = entry.value;
      final BehaviorKnownGap? gap = gaps[id];
      test(
        id,
        () => _runKeybindingsScenario(scenario),
        skip: gap != null && !runGaps
            ? 'TODO(${gap.todo}): ${gap.flutter}'
            : false,
      );
    }
  });

  test('captured scenarios cover platforms, outcomes and chord sequences', () {
    final Set<String> platforms = <String>{
      for (final KeybindingsReferenceScenario s in reference.scenarios.values)
        s.input.os,
    };
    expect(platforms, containsAll(<String>['mac', 'windows', 'linux']));
    final Set<String> outcomes = <String>{
      for (final KeybindingsReferenceScenario s in reference.scenarios.values)
        s.expected.result,
    };
    expect(
      outcomes,
      containsAll(<String>['command', 'none', 'moreChordsNeeded']),
    );
    expect(
      reference.scenarios.values.any(
        (KeybindingsReferenceScenario s) =>
            s.input.chords.length == 2 &&
            s.expected.result == 'command' &&
            s.expected.command != null,
      ),
      isTrue,
      reason: 'at least one two-chord sequence must resolve to a command',
    );
    expect(
      reference.scenarios.values.any(
        (KeybindingsReferenceScenario s) =>
            s.input.chords.length == 1 && s.expected.result == 'none',
      ),
      isTrue,
      reason: 'at least one chord must be unbound on its platform',
    );
    expect(reference.scenarios.length, greaterThanOrEqualTo(20));
  });
}

void _runKeybindingsScenario(KeybindingsReferenceScenario scenario) {
  final KeybindingsScenarioSpec input = scenario.input;
  final KeybindingsExpected expected = scenario.expected;
  final KeybindingResolver resolver = KeybindingResolver(
    defaultMonacoKeybindings(os: _os(input.os)),
  );
  final ContextKeyService context = ContextKeyService(
    Map<String, Object?>.from(input.context),
  );
  final List<EditorKeyChord> chords = <EditorKeyChord>[
    for (final KeybindingsChordSpec chord in input.chords) _chord(chord),
  ];
  final String id = scenario.id;

  void expectResult(String? actual) {
    switch (expected.result) {
      case 'command':
        expect(actual, expected.command, reason: '$id: resolved command');
        break;
      case 'none':
        expect(actual, isNull, reason: '$id: expected no matching command');
        break;
      case 'moreChordsNeeded':
        expect(
          actual,
          isNull,
          reason: '$id: an incomplete chord sequence must not resolve yet',
        );
        expect(
          resolver.startsSequence(chords[0], context),
          isTrue,
          reason: '$id: the first chord must start a chord sequence',
        );
        break;
      default:
        fail('$id: unsupported expected result "${expected.result}"');
    }
  }

  if (chords.length == 1) {
    final String? actual = resolver.resolve(chords[0], context);
    expectResult(actual);
    if (expected.result == 'none') {
      expect(
        resolver.startsSequence(chords[0], context),
        isFalse,
        reason: '$id: an unbound chord must not start a chord sequence',
      );
    }
  } else {
    final String? actual = resolver.resolveSequence(chords, context);
    expectResult(actual);
    if (expected.result == 'command') {
      expect(
        resolver.startsSequence(chords[0], context),
        isTrue,
        reason: '$id: a two-chord command must start with a sequence prefix',
      );
    }
  }
}
