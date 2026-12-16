// Loader and typed model for the Upstream -> Flutter behavior reference harness.
//
// The behavior references under test/monaco/behavior/reference/ are captured
// from the upstream Monaco Editor by tool/monaco_behavior/capture_behavior.mjs
// and must never be hand-edited. This file only parses those snapshots and the
// matching scenario specifications; it contains no expectations of its own.
//
// See docs/monaco_behavior_harness.md for the schema and the workflow for
// adding a scenario or a new behavior family.

import 'dart:convert';
import 'dart:io';

const String behaviorScenarioDir = 'test/monaco/behavior/scenarios';
const String behaviorReferenceDir = 'test/monaco/behavior/reference';
const String behaviorKnownGapsPath = 'test/monaco/behavior/known_gaps.json';

const String _scenarioSchema = 'monaco-behavior-scenarios/v1';
const String _referenceSchema = 'monaco-behavior-reference/v1';
const String _knownGapsSchema = 'monaco-behavior-known-gaps/v1';

Map<String, Object?> _readJsonObject(String path) {
  final File file = File(path);
  if (!file.existsSync()) {
    throw StateError(
      'Missing $path. Run `node tool/monaco_behavior/capture_behavior.mjs` first.',
    );
  }
  final Object? decoded = jsonDecode(file.readAsStringSync());
  if (decoded is! Map) {
    throw StateError('$path: expected a JSON object at the top level');
  }
  return Map<String, Object?>.from(decoded);
}

Map<String, Object?> _object(Object? value, String what) {
  if (value is! Map) {
    throw StateError('$what: expected an object, got ${value.runtimeType}');
  }
  return Map<String, Object?>.from(value);
}

List<Object?> _list(Object? value, String what) {
  if (value is! List) {
    throw StateError('$what: expected a list, got ${value.runtimeType}');
  }
  return List<Object?>.from(value);
}

String _string(Object? value, String what) {
  if (value is! String) {
    throw StateError('$what: expected a string, got ${value.runtimeType}');
  }
  return value;
}

int _int(Object? value, String what) {
  if (value is! int) {
    throw StateError('$what: expected an integer, got ${value.runtimeType}');
  }
  return value;
}

bool _bool(Object? value, String what) {
  if (value is! bool) {
    throw StateError('$what: expected a boolean, got ${value.runtimeType}');
  }
  return value;
}

/// A canonical line/column range captured from upstream.
///
/// Columns are UTF-16 code-unit based and 1-based, exactly like Monaco's
/// `Range` and the Flutter `Range` type, so no translation is needed.
final class BehaviorRange {
  const BehaviorRange(
    this.startLineNumber,
    this.startColumn,
    this.endLineNumber,
    this.endColumn,
  );

  factory BehaviorRange.fromJson(Object? json, String what) {
    final Map<String, Object?> map = _object(json, what);
    return BehaviorRange(
      _int(map['startLineNumber'], '$what.startLineNumber'),
      _int(map['startColumn'], '$what.startColumn'),
      _int(map['endLineNumber'], '$what.endLineNumber'),
      _int(map['endColumn'], '$what.endColumn'),
    );
  }

  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;

  Map<String, Object?> toJson() => <String, Object?>{
    'startLineNumber': startLineNumber,
    'startColumn': startColumn,
    'endLineNumber': endLineNumber,
    'endColumn': endColumn,
  };

  @override
  bool operator ==(Object other) =>
      other is BehaviorRange &&
      other.startLineNumber == startLineNumber &&
      other.startColumn == startColumn &&
      other.endLineNumber == endLineNumber &&
      other.endColumn == endColumn;

  @override
  int get hashCode =>
      Object.hash(startLineNumber, startColumn, endLineNumber, endColumn);

  @override
  String toString() =>
      '$startLineNumber:$startColumn-$endLineNumber:$endColumn';
}

/// One captured match: its range plus the exact matched text.
final class BehaviorMatch {
  const BehaviorMatch(this.range, this.text);

  factory BehaviorMatch.fromJson(Object? json, String what) {
    final Map<String, Object?> map = _object(json, what);
    return BehaviorMatch(
      BehaviorRange.fromJson(map, what),
      _string(map['text'], '$what.text'),
    );
  }

  final BehaviorRange range;
  final String text;

  @override
  bool operator ==(Object other) =>
      other is BehaviorMatch && other.range == range && other.text == text;

  @override
  int get hashCode => Object.hash(range, text);

  @override
  String toString() => '$range "$text"';
}

/// Expected result of one find-controller operation.
///
/// Navigation steps assert `selection` and `matchCount`. Text-changing steps
/// additionally assert `text`; `replaceAll` also asserts the number of
/// replacements upstream performed.
final class BehaviorStepExpectation {
  const BehaviorStepExpectation({
    required this.op,
    required this.matchCount,
    required this.selection,
    this.text,
    this.replaceCount,
  });

  factory BehaviorStepExpectation.fromJson(Object? json, String what) {
    final Map<String, Object?> map = _object(json, what);
    final String op = _string(map['op'], '$what.op');
    final Object? text = map['text'];
    final Object? replaceCount = map['replaceCount'];
    return BehaviorStepExpectation(
      op: op,
      matchCount: _int(map['matchCount'], '$what.matchCount'),
      selection: BehaviorRange.fromJson(map['selection'], '$what.selection'),
      text: text == null ? null : _string(text, '$what.text'),
      replaceCount: replaceCount == null
          ? null
          : _int(replaceCount, '$what.replaceCount'),
    );
  }

  final String op;
  final int matchCount;
  final BehaviorRange selection;
  final String? text;
  final int? replaceCount;

  @override
  String toString() =>
      'BehaviorStepExpectation($op, matchCount: $matchCount, '
      'selection: $selection, text: ${text == null ? '-' : jsonEncode(text)}, '
      'replaceCount: ${replaceCount ?? '-'})';
}

/// Canonical upstream expectation for one scenario.
final class BehaviorExpected {
  const BehaviorExpected({
    required this.matchCount,
    required this.matches,
    required this.steps,
  });

  factory BehaviorExpected.fromJson(Object? json, String what) {
    final Map<String, Object?> map = _object(json, what);
    final Object? rawMatches = map['matches'];
    final Object? rawSteps = map['steps'];
    return BehaviorExpected(
      matchCount: _int(map['matchCount'], '$what.matchCount'),
      matches: rawMatches == null
          ? null
          : <BehaviorMatch>[
              for (final (int i, Object? m) in _list(
                rawMatches,
                '$what.matches',
              ).indexed)
                BehaviorMatch.fromJson(m, '$what.matches[$i]'),
            ],
      steps: <BehaviorStepExpectation>[
        for (final (int i, Object? s) in _list(rawSteps, '$what.steps').indexed)
          BehaviorStepExpectation.fromJson(s, '$what.steps[$i]'),
      ],
    );
  }

  final int matchCount;

  /// Ordered matches; null when the scenario only captured the count.
  final List<BehaviorMatch>? matches;

  final List<BehaviorStepExpectation> steps;
}

/// Scenario inputs shared by the capture tool and the Flutter tests.
///
/// Every field is explicit in the scenario JSON (including option defaults), so
/// both sides interpret the same document without hidden defaulting. The
/// reference echoes this object as `input`; the integrity test asserts the echo
/// and the scenario file are identical, which catches a stale reference.
final class BehaviorScenarioSpec {
  const BehaviorScenarioSpec({
    required this.id,
    required this.description,
    required this.text,
    required this.searchString,
    required this.matchCase,
    required this.wholeWord,
    required this.isRegex,
    required this.replaceString,
    required this.loop,
    required this.selection,
    required this.scope,
    required this.steps,
    required this.matchDetail,
  });

  factory BehaviorScenarioSpec.fromJson(
    Object? json, {
    required String id,
    required String description,
  }) {
    final String what = 'scenario "$id"';
    final Map<String, Object?> map = _object(json, what);
    final Map<String, Object?> options = _object(
      map['options'],
      '$what.options',
    );
    final Object? scope = map['scope'];
    return BehaviorScenarioSpec(
      id: id,
      description: description,
      text: _string(map['text'], '$what.text'),
      searchString: _string(
        options['searchString'],
        '$what.options.searchString',
      ),
      matchCase: _bool(options['matchCase'], '$what.options.matchCase'),
      wholeWord: _bool(options['wholeWord'], '$what.options.wholeWord'),
      isRegex: _bool(options['isRegex'], '$what.options.isRegex'),
      replaceString: _string(
        options['replaceString'],
        '$what.options.replaceString',
      ),
      loop: _bool(options['loop'], '$what.options.loop'),
      selection: BehaviorRange.fromJson(map['selection'], '$what.selection'),
      scope: scope == null
          ? null
          : BehaviorRange.fromJson(scope, '$what.scope'),
      steps: <String>[
        for (final (int i, Object? step) in _list(
          map['steps'],
          '$what.steps',
        ).indexed)
          _string(step, '$what.steps[$i]'),
      ],
      matchDetail: _string(map['matchDetail'], '$what.matchDetail'),
    );
  }

  final String id;
  final String description;
  final String text;
  final String searchString;
  final bool matchCase;
  final bool wholeWord;
  final bool isRegex;
  final String replaceString;
  final bool loop;
  final BehaviorRange selection;
  final BehaviorRange? scope;
  final List<String> steps;
  final String matchDetail;

  Map<String, Object?> toInputJson() => <String, Object?>{
    'text': text,
    'options': <String, Object?>{
      'searchString': searchString,
      'matchCase': matchCase,
      'wholeWord': wholeWord,
      'isRegex': isRegex,
      'replaceString': replaceString,
      'loop': loop,
    },
    'scope': scope?.toJson(),
    'selection': selection.toJson(),
    'steps': steps,
    'matchDetail': matchDetail,
  };
}

/// One scenario in a captured reference file.
final class BehaviorReferenceScenario {
  const BehaviorReferenceScenario({
    required this.id,
    required this.description,
    required this.input,
    required this.expected,
  });

  final String id;
  final String description;
  final BehaviorScenarioSpec input;
  final BehaviorExpected expected;
}

/// A captured upstream reference document (one per behavior family).
final class BehaviorReference {
  const BehaviorReference({
    required this.family,
    required this.generatedAt,
    required this.upstream,
    required this.scenarios,
  });

  final String family;
  final String generatedAt;
  final Map<String, Object?> upstream;
  final Map<String, BehaviorReferenceScenario> scenarios;
}

/// A recorded Flutter-vs-upstream gap. The scenario stays in the reference and
/// keeps its full assertions; it is skipped by default only so the main suite
/// stays runnable before the gap is closed, and runs (and fails) with
/// `MONACO_BEHAVIOR_RUN_GAPS=1`.
final class BehaviorKnownGap {
  const BehaviorKnownGap({
    required this.id,
    required this.todo,
    required this.upstream,
    required this.flutter,
    required this.observed,
  });

  final String id;
  final String todo;
  final String upstream;
  final String flutter;
  final String observed;
}

/// Loads `test/monaco/behavior/reference/<family>.json`.
BehaviorReference loadBehaviorReference(String family) {
  final String path = '$behaviorReferenceDir/$family.json';
  final Map<String, Object?> doc = _readJsonObject(path);
  final String what = path;
  if (doc['schema'] != _referenceSchema) {
    throw StateError(
      '$what: unexpected schema ${doc['schema']} (expected $_referenceSchema)',
    );
  }
  if (doc['family'] != family) {
    throw StateError('$what: family is ${doc['family']}, expected $family');
  }
  final Map<String, Object?> rawScenarios = _object(
    doc['scenarios'],
    '$what.scenarios',
  );
  final Map<String, BehaviorReferenceScenario> scenarios =
      <String, BehaviorReferenceScenario>{};
  for (final MapEntry<String, Object?> entry in rawScenarios.entries) {
    final String id = entry.key;
    final Map<String, Object?> scenario = _object(
      entry.value,
      '$what.scenarios[$id]',
    );
    scenarios[id] = BehaviorReferenceScenario(
      id: id,
      description: _string(scenario['description'], '$what.$id.description'),
      input: BehaviorScenarioSpec.fromJson(
        scenario['input'],
        id: id,
        description: _string(scenario['description'], '$what.$id.description'),
      ),
      expected: BehaviorExpected.fromJson(
        scenario['expected'],
        '$what.scenarios[$id].expected',
      ),
    );
  }
  return BehaviorReference(
    family: family,
    generatedAt: _string(doc['generatedAt'], '$what.generatedAt'),
    upstream: _object(doc['upstream'], '$what.upstream'),
    scenarios: scenarios,
  );
}

/// Loads `test/monaco/behavior/scenarios/<family>.json`.
List<BehaviorScenarioSpec> loadBehaviorScenarios(String family) {
  final String path = '$behaviorScenarioDir/$family.json';
  final Map<String, Object?> doc = _readJsonObject(path);
  final String what = path;
  if (doc['schema'] != _scenarioSchema) {
    throw StateError(
      '$what: unexpected schema ${doc['schema']} (expected $_scenarioSchema)',
    );
  }
  if (doc['family'] != family) {
    throw StateError('$what: family is ${doc['family']}, expected $family');
  }
  final List<Object?> rawScenarios = _list(doc['scenarios'], '$what.scenarios');
  final List<BehaviorScenarioSpec> scenarios = <BehaviorScenarioSpec>[];
  for (final (int i, Object? raw) in rawScenarios.indexed) {
    final Map<String, Object?> scenario = _object(raw, '$what.scenarios[$i]');
    final String id = _string(scenario['id'], '$what.scenarios[$i].id');
    scenarios.add(
      BehaviorScenarioSpec.fromJson(
        scenario,
        id: id,
        description: _string(
          scenario['description'],
          '$what.scenarios[$i].description',
        ),
      ),
    );
  }
  return scenarios;
}

/// Loads `test/monaco/behavior/known_gaps.json` and returns it keyed by id.
Map<String, BehaviorKnownGap> loadBehaviorKnownGaps() {
  final Map<String, Object?> doc = _readJsonObject(behaviorKnownGapsPath);
  if (doc['schema'] != _knownGapsSchema) {
    throw StateError(
      '$behaviorKnownGapsPath: unexpected schema ${doc['schema']} '
      '(expected $_knownGapsSchema)',
    );
  }
  final Map<String, Object?> rawGaps = _object(doc['gaps'], 'known_gaps.gaps');
  final Map<String, BehaviorKnownGap> gaps = <String, BehaviorKnownGap>{};
  for (final MapEntry<String, Object?> entry in rawGaps.entries) {
    final String what = 'known_gaps.gaps[${entry.key}]';
    final Map<String, Object?> gap = _object(entry.value, what);
    gaps[entry.key] = BehaviorKnownGap(
      id: entry.key,
      todo: _string(gap['todo'], '$what.todo'),
      upstream: _string(gap['upstream'], '$what.upstream'),
      flutter: _string(gap['flutter'], '$what.flutter'),
      observed: _string(gap['observed'], '$what.observed'),
    );
  }
  return gaps;
}

/// True when the caller explicitly asked known-gap scenarios to run.
///
/// Default runs skip them (with the gap's TODO in the skip reason) so the
/// suite stays green before fixes land; `MONACO_BEHAVIOR_RUN_GAPS=1` runs the
/// same unchanged assertions so the gaps can be observed failing.
bool get runKnownBehaviorGaps =>
    Platform.environment['MONACO_BEHAVIOR_RUN_GAPS'] == '1';
