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

// ---------------------------------------------------------------------------
// Options family (editor option behavior)
// ---------------------------------------------------------------------------

/// One step of an options scenario: a typed character, Enter, or a command id.
final class OptionsStepSpec {
  const OptionsStepSpec({required this.op, this.text, this.id});

  factory OptionsStepSpec.fromJson(Object? json, String what) {
    final Map<String, Object?> map = _object(json, what);
    final String op = _string(map['op'], '$what.op');
    switch (op) {
      case 'type':
        return OptionsStepSpec(
          op: op,
          text: _string(map['text'], '$what.text'),
        );
      case 'command':
        return OptionsStepSpec(op: op, id: _string(map['id'], '$what.id'));
      case 'enter':
        return OptionsStepSpec(op: op);
      default:
        throw StateError('$what: unknown options step op "$op"');
    }
  }

  final String op;
  final String? text;
  final String? id;

  Map<String, Object?> toJson() => <String, Object?>{
    'op': op,
    if (text != null) 'text': text,
    if (id != null) 'id': id,
  };
}

/// Scenario input for the options family (echoed into the reference).
final class OptionsScenarioSpec {
  const OptionsScenarioSpec({
    required this.id,
    required this.description,
    required this.text,
    required this.languageId,
    required this.options,
    required this.selection,
    required this.steps,
  });

  factory OptionsScenarioSpec.fromJson(
    Object? json, {
    required String id,
    required String description,
  }) {
    final String what = 'scenario "$id"';
    final Map<String, Object?> map = _object(json, what);
    return OptionsScenarioSpec(
      id: id,
      description: description,
      text: _string(map['text'], '$what.text'),
      languageId: _string(map['languageId'], '$what.languageId'),
      options: _object(map['options'], '$what.options'),
      selection: BehaviorRange.fromJson(map['selection'], '$what.selection'),
      steps: <OptionsStepSpec>[
        for (final (int i, Object? step) in _list(
          map['steps'],
          '$what.steps',
        ).indexed)
          OptionsStepSpec.fromJson(step, '$what.steps[$i]'),
      ],
    );
  }

  final String id;
  final String description;
  final String text;
  final String languageId;
  final Map<String, Object?> options;
  final BehaviorRange selection;
  final List<OptionsStepSpec> steps;

  Map<String, Object?> toInputJson() => <String, Object?>{
    'text': text,
    'languageId': languageId,
    'options': options,
    'selection': selection.toJson(),
    'steps': <Object?>[for (final OptionsStepSpec step in steps) step.toJson()],
  };
}

/// Model state captured before any step (effective options + document state).
final class OptionsInitialExpectation {
  const OptionsInitialExpectation({
    required this.tabSize,
    required this.insertSpaces,
    required this.document,
    required this.selection,
  });

  factory OptionsInitialExpectation.fromJson(Object? json, String what) {
    final Map<String, Object?> map = _object(json, what);
    return OptionsInitialExpectation(
      tabSize: _int(map['tabSize'], '$what.tabSize'),
      insertSpaces: _bool(map['insertSpaces'], '$what.insertSpaces'),
      document: _string(map['document'], '$what.document'),
      selection: BehaviorRange.fromJson(map['selection'], '$what.selection'),
    );
  }

  final int tabSize;
  final bool insertSpaces;
  final String document;
  final BehaviorRange selection;
}

/// Expected result of one options step.
final class OptionsStepExpectation {
  const OptionsStepExpectation({
    required this.op,
    required this.document,
    required this.selection,
    this.typed,
    this.id,
  });

  factory OptionsStepExpectation.fromJson(Object? json, String what) {
    final Map<String, Object?> map = _object(json, what);
    final Object? typed = map['typed'];
    final Object? id = map['id'];
    return OptionsStepExpectation(
      op: _string(map['op'], '$what.op'),
      document: _string(map['document'], '$what.document'),
      selection: BehaviorRange.fromJson(map['selection'], '$what.selection'),
      typed: typed == null ? null : _string(typed, '$what.typed'),
      id: id == null ? null : _string(id, '$what.id'),
    );
  }

  final String op;
  final String document;
  final BehaviorRange selection;
  final String? typed;
  final String? id;

  @override
  String toString() =>
      'OptionsStepExpectation($op, id: ${id ?? '-'}, typed: ${typed ?? '-'}, '
      'document: ${jsonEncode(document)}, selection: $selection)';
}

/// Canonical upstream expectation for one options scenario.
final class OptionsExpected {
  const OptionsExpected({required this.initial, required this.steps});

  factory OptionsExpected.fromJson(Object? json, String what) {
    final Map<String, Object?> map = _object(json, what);
    return OptionsExpected(
      initial: OptionsInitialExpectation.fromJson(
        map['initial'],
        '$what.initial',
      ),
      steps: <OptionsStepExpectation>[
        for (final (int i, Object? step) in _list(
          map['steps'],
          '$what.steps',
        ).indexed)
          OptionsStepExpectation.fromJson(step, '$what.steps[$i]'),
      ],
    );
  }

  final OptionsInitialExpectation initial;
  final List<OptionsStepExpectation> steps;
}

/// One scenario in a captured options reference file.
final class OptionsReferenceScenario {
  const OptionsReferenceScenario({
    required this.id,
    required this.description,
    required this.input,
    required this.expected,
  });

  final String id;
  final String description;
  final OptionsScenarioSpec input;
  final OptionsExpected expected;
}

/// Captured upstream options reference document.
final class OptionsReference {
  const OptionsReference({
    required this.family,
    required this.generatedAt,
    required this.upstream,
    required this.scenarios,
  });

  final String family;
  final String generatedAt;
  final Map<String, Object?> upstream;
  final Map<String, OptionsReferenceScenario> scenarios;
}

/// Loads `test/monaco/behavior/reference/options.json`.
OptionsReference loadOptionsReference() {
  final String path = '$behaviorReferenceDir/options.json';
  final Map<String, Object?> doc = _readJsonObject(path);
  if (doc['schema'] != _referenceSchema) {
    throw StateError('$path: unexpected schema ${doc['schema']}');
  }
  if (doc['family'] != 'options') {
    throw StateError('$path: family is ${doc['family']}, expected options');
  }
  final Map<String, Object?> rawScenarios = _object(
    doc['scenarios'],
    '$path.scenarios',
  );
  final Map<String, OptionsReferenceScenario> scenarios =
      <String, OptionsReferenceScenario>{};
  for (final MapEntry<String, Object?> entry in rawScenarios.entries) {
    final String id = entry.key;
    final Map<String, Object?> scenario = _object(
      entry.value,
      '$path.scenarios[$id]',
    );
    final String description = _string(
      scenario['description'],
      '$path.$id.description',
    );
    scenarios[id] = OptionsReferenceScenario(
      id: id,
      description: description,
      input: OptionsScenarioSpec.fromJson(
        scenario['input'],
        id: id,
        description: description,
      ),
      expected: OptionsExpected.fromJson(
        scenario['expected'],
        '$path.scenarios[$id].expected',
      ),
    );
  }
  return OptionsReference(
    family: 'options',
    generatedAt: _string(doc['generatedAt'], '$path.generatedAt'),
    upstream: _object(doc['upstream'], '$path.upstream'),
    scenarios: scenarios,
  );
}

/// Loads `test/monaco/behavior/scenarios/options.json`.
List<OptionsScenarioSpec> loadOptionsScenarios() {
  final String path = '$behaviorScenarioDir/options.json';
  final Map<String, Object?> doc = _readJsonObject(path);
  if (doc['schema'] != _scenarioSchema) {
    throw StateError('$path: unexpected schema ${doc['schema']}');
  }
  if (doc['family'] != 'options') {
    throw StateError('$path: family is ${doc['family']}, expected options');
  }
  final List<Object?> raw = _list(doc['scenarios'], '$path.scenarios');
  return <OptionsScenarioSpec>[
    for (final (int i, Object? entry) in raw.indexed)
      _optionsSpecFromRaw(entry, '$path.scenarios[$i]'),
  ];
}

OptionsScenarioSpec _optionsSpecFromRaw(Object? raw, String what) {
  final Map<String, Object?> map = _object(raw, what);
  final String id = _string(map['id'], '$what.id');
  return OptionsScenarioSpec.fromJson(
    map,
    id: id,
    description: _string(map['description'], '$what.description'),
  );
}

// ---------------------------------------------------------------------------
// Keybindings family (default keybinding resolution)
// ---------------------------------------------------------------------------

/// One chord: an upstream key label plus explicit modifier flags.
final class KeybindingsChordSpec {
  const KeybindingsChordSpec({
    required this.key,
    required this.ctrl,
    required this.shift,
    required this.alt,
    required this.meta,
  });

  factory KeybindingsChordSpec.fromJson(Object? json, String what) {
    final Map<String, Object?> map = _object(json, what);
    return KeybindingsChordSpec(
      key: _string(map['key'], '$what.key'),
      ctrl: _bool(map['ctrl'], '$what.ctrl'),
      shift: _bool(map['shift'], '$what.shift'),
      alt: _bool(map['alt'], '$what.alt'),
      meta: _bool(map['meta'], '$what.meta'),
    );
  }

  final String key;
  final bool ctrl;
  final bool shift;
  final bool alt;
  final bool meta;

  Map<String, Object?> toJson() => <String, Object?>{
    'key': key,
    'ctrl': ctrl,
    'shift': shift,
    'alt': alt,
    'meta': meta,
  };
}

/// Scenario input for the keybindings family (echoed into the reference).
final class KeybindingsScenarioSpec {
  const KeybindingsScenarioSpec({
    required this.id,
    required this.description,
    required this.os,
    required this.chords,
    required this.context,
  });

  factory KeybindingsScenarioSpec.fromJson(
    Object? json, {
    required String id,
    required String description,
  }) {
    final String what = 'scenario "$id"';
    final Map<String, Object?> map = _object(json, what);
    return KeybindingsScenarioSpec(
      id: id,
      description: description,
      os: _string(map['os'], '$what.os'),
      chords: <KeybindingsChordSpec>[
        for (final (int i, Object? chord) in _list(
          map['chords'],
          '$what.chords',
        ).indexed)
          KeybindingsChordSpec.fromJson(chord, '$what.chords[$i]'),
      ],
      context: _object(map['context'], '$what.context'),
    );
  }

  final String id;
  final String description;
  final String os;
  final List<KeybindingsChordSpec> chords;
  final Map<String, Object?> context;

  Map<String, Object?> toInputJson() => <String, Object?>{
    'os': os,
    'chords': <Object?>[
      for (final KeybindingsChordSpec chord in chords) chord.toJson(),
    ],
    'context': context,
  };
}

/// Canonical upstream resolution result for one keybinding scenario.
final class KeybindingsExpected {
  const KeybindingsExpected({
    required this.result,
    required this.command,
    required this.dispatchChords,
  });

  factory KeybindingsExpected.fromJson(Object? json, String what) {
    final Map<String, Object?> map = _object(json, what);
    final Object? command = map['command'];
    final List<String> dispatchChords = <String>[];
    final Object? rawDispatch = map['dispatchChords'];
    if (rawDispatch is List) {
      for (final (int i, Object? chord) in rawDispatch.indexed) {
        dispatchChords.add(_string(chord, '$what.dispatchChords[$i]'));
      }
    }
    return KeybindingsExpected(
      result: _string(map['result'], '$what.result'),
      command: command == null ? null : _string(command, '$what.command'),
      dispatchChords: dispatchChords,
    );
  }

  /// `command`, `none` or `moreChordsNeeded`.
  final String result;
  final String? command;
  final List<String> dispatchChords;

  @override
  String toString() =>
      'KeybindingsExpected($result, command: ${command ?? '-'}, '
      'dispatch: ${dispatchChords.join(' ')})';
}

/// One scenario in a captured keybindings reference file.
final class KeybindingsReferenceScenario {
  const KeybindingsReferenceScenario({
    required this.id,
    required this.description,
    required this.input,
    required this.expected,
  });

  final String id;
  final String description;
  final KeybindingsScenarioSpec input;
  final KeybindingsExpected expected;
}

/// Captured upstream keybindings reference document.
final class KeybindingsReference {
  const KeybindingsReference({
    required this.family,
    required this.generatedAt,
    required this.upstream,
    required this.scenarios,
  });

  final String family;
  final String generatedAt;
  final Map<String, Object?> upstream;
  final Map<String, KeybindingsReferenceScenario> scenarios;
}

/// Loads `test/monaco/behavior/reference/keybindings.json`.
KeybindingsReference loadKeybindingsReference() {
  final String path = '$behaviorReferenceDir/keybindings.json';
  final Map<String, Object?> doc = _readJsonObject(path);
  if (doc['schema'] != _referenceSchema) {
    throw StateError('$path: unexpected schema ${doc['schema']}');
  }
  if (doc['family'] != 'keybindings') {
    throw StateError('$path: family is ${doc['family']}, expected keybindings');
  }
  final Map<String, Object?> rawScenarios = _object(
    doc['scenarios'],
    '$path.scenarios',
  );
  final Map<String, KeybindingsReferenceScenario> scenarios =
      <String, KeybindingsReferenceScenario>{};
  for (final MapEntry<String, Object?> entry in rawScenarios.entries) {
    final String id = entry.key;
    final Map<String, Object?> scenario = _object(
      entry.value,
      '$path.scenarios[$id]',
    );
    final String description = _string(
      scenario['description'],
      '$path.$id.description',
    );
    scenarios[id] = KeybindingsReferenceScenario(
      id: id,
      description: description,
      input: KeybindingsScenarioSpec.fromJson(
        scenario['input'],
        id: id,
        description: description,
      ),
      expected: KeybindingsExpected.fromJson(
        scenario['expected'],
        '$path.scenarios[$id].expected',
      ),
    );
  }
  return KeybindingsReference(
    family: 'keybindings',
    generatedAt: _string(doc['generatedAt'], '$path.generatedAt'),
    upstream: _object(doc['upstream'], '$path.upstream'),
    scenarios: scenarios,
  );
}

/// Loads `test/monaco/behavior/scenarios/keybindings.json`.
List<KeybindingsScenarioSpec> loadKeybindingsScenarios() {
  final String path = '$behaviorScenarioDir/keybindings.json';
  final Map<String, Object?> doc = _readJsonObject(path);
  if (doc['schema'] != _scenarioSchema) {
    throw StateError('$path: unexpected schema ${doc['schema']}');
  }
  if (doc['family'] != 'keybindings') {
    throw StateError('$path: family is ${doc['family']}, expected keybindings');
  }
  final List<Object?> raw = _list(doc['scenarios'], '$path.scenarios');
  return <KeybindingsScenarioSpec>[
    for (final (int i, Object? entry) in raw.indexed)
      _keybindingsSpecFromRaw(entry, '$path.scenarios[$i]'),
  ];
}

KeybindingsScenarioSpec _keybindingsSpecFromRaw(Object? raw, String what) {
  final Map<String, Object?> map = _object(raw, what);
  final String id = _string(map['id'], '$what.id');
  return KeybindingsScenarioSpec.fromJson(
    map,
    id: id,
    description: _string(map['description'], '$what.description'),
  );
}

// ---------------------------------------------------------------------------
// Diff family (MON-CORE-10: diff algorithms)
// ---------------------------------------------------------------------------

/// A 1-based half-open line range `[startLineNumber, endLineNumberExclusive)`.
///
/// Matches upstream `LineRange` and Dart `LineRange` exactly, so no translation
/// is needed.
final class DiffLineRange {
  const DiffLineRange(this.startLineNumber, this.endLineNumberExclusive);

  factory DiffLineRange.fromJson(Object? json, String what) {
    final Map<String, Object?> map = _object(json, what);
    return DiffLineRange(
      _int(map['startLineNumber'], '$what.startLineNumber'),
      _int(map['endLineNumberExclusive'], '$what.endLineNumberExclusive'),
    );
  }

  final int startLineNumber;
  final int endLineNumberExclusive;

  Map<String, Object?> toJson() => <String, Object?>{
    'startLineNumber': startLineNumber,
    'endLineNumberExclusive': endLineNumberExclusive,
  };

  @override
  bool operator ==(Object other) =>
      other is DiffLineRange &&
      other.startLineNumber == startLineNumber &&
      other.endLineNumberExclusive == endLineNumberExclusive;

  @override
  int get hashCode => Object.hash(startLineNumber, endLineNumberExclusive);

  @override
  String toString() => '[$startLineNumber,$endLineNumberExclusive)';
}

/// One character-level mapping inside a line change.
final class DiffRangeMapping {
  const DiffRangeMapping(this.originalRange, this.modifiedRange);

  factory DiffRangeMapping.fromJson(Object? json, String what) {
    final Map<String, Object?> map = _object(json, what);
    return DiffRangeMapping(
      BehaviorRange.fromJson(map['originalRange'], '$what.originalRange'),
      BehaviorRange.fromJson(map['modifiedRange'], '$what.modifiedRange'),
    );
  }

  final BehaviorRange originalRange;
  final BehaviorRange modifiedRange;

  Map<String, Object?> toJson() => <String, Object?>{
    'originalRange': originalRange.toJson(),
    'modifiedRange': modifiedRange.toJson(),
  };
}

/// One detailed line change: line ranges plus inner character changes.
final class DiffLineChange {
  const DiffLineChange({
    required this.original,
    required this.modified,
    required this.innerChanges,
  });

  factory DiffLineChange.fromJson(Object? json, String what) {
    final Map<String, Object?> map = _object(json, what);
    return DiffLineChange(
      original: DiffLineRange.fromJson(map['original'], '$what.original'),
      modified: DiffLineRange.fromJson(map['modified'], '$what.modified'),
      innerChanges: <DiffRangeMapping>[
        for (final (int i, Object? entry) in _list(
          map['innerChanges'],
          '$what.innerChanges',
        ).indexed)
          DiffRangeMapping.fromJson(entry, '$what.innerChanges[$i]'),
      ],
    );
  }

  final DiffLineRange original;
  final DiffLineRange modified;
  final List<DiffRangeMapping> innerChanges;

  Map<String, Object?> toJson() => <String, Object?>{
    'original': original.toJson(),
    'modified': modified.toJson(),
    'innerChanges': <Object?>[
      for (final DiffRangeMapping mapping in innerChanges) mapping.toJson(),
    ],
  };
}

/// A moved block reported by upstream `computeMovedLines`.
final class DiffMovedText {
  const DiffMovedText({
    required this.original,
    required this.modified,
    required this.changes,
  });

  factory DiffMovedText.fromJson(Object? json, String what) {
    final Map<String, Object?> map = _object(json, what);
    return DiffMovedText(
      original: DiffLineRange.fromJson(map['original'], '$what.original'),
      modified: DiffLineRange.fromJson(map['modified'], '$what.modified'),
      changes: <DiffLineChange>[
        for (final (int i, Object? entry) in _list(
          map['changes'],
          '$what.changes',
        ).indexed)
          DiffLineChange.fromJson(entry, '$what.changes[$i]'),
      ],
    );
  }

  final DiffLineRange original;
  final DiffLineRange modified;
  final List<DiffLineChange> changes;

  Map<String, Object?> toJson() => <String, Object?>{
    'original': original.toJson(),
    'modified': modified.toJson(),
    'changes': <Object?>[
      for (final DiffLineChange change in changes) change.toJson(),
    ],
  };
}

/// One base-LCS change (0-based element offsets into the two strings).
final class DiffCharChange {
  const DiffCharChange({
    required this.originalStart,
    required this.originalLength,
    required this.modifiedStart,
    required this.modifiedLength,
  });

  factory DiffCharChange.fromJson(Object? json, String what) {
    final Map<String, Object?> map = _object(json, what);
    return DiffCharChange(
      originalStart: _int(map['originalStart'], '$what.originalStart'),
      originalLength: _int(map['originalLength'], '$what.originalLength'),
      modifiedStart: _int(map['modifiedStart'], '$what.modifiedStart'),
      modifiedLength: _int(map['modifiedLength'], '$what.modifiedLength'),
    );
  }

  final int originalStart;
  final int originalLength;
  final int modifiedStart;
  final int modifiedLength;

  Map<String, Object?> toJson() => <String, Object?>{
    'originalStart': originalStart,
    'originalLength': originalLength,
    'modifiedStart': modifiedStart,
    'modifiedLength': modifiedLength,
  };
}

/// Canonical expectation for one diff scenario.
///
/// `default`/`legacy` scenarios capture `LinesDiff` (line changes, inner
/// character mappings, moved lines, timeout); `lcs` scenarios capture the
/// `DiffChange` list of the base `stringDiff` implementation.
sealed class DiffExpected {
  const DiffExpected();

  factory DiffExpected.fromJson(
    Object? json,
    String what, {
    required String algorithm,
  }) {
    switch (algorithm) {
      case 'lcs':
        return LcsDiffExpected.fromJson(json, what);
      case 'default':
      case 'legacy':
        return LinesDiffExpected.fromJson(json, what);
      default:
        throw StateError('$what: unsupported diff algorithm "$algorithm"');
    }
  }

  Map<String, Object?> toJson();
}

/// Upstream `LinesDiff` expectation (default/legacy computers).
final class LinesDiffExpected extends DiffExpected {
  const LinesDiffExpected({
    required this.changes,
    required this.moves,
    required this.hitTimeout,
  });

  factory LinesDiffExpected.fromJson(Object? json, String what) {
    final Map<String, Object?> map = _object(json, what);
    return LinesDiffExpected(
      changes: <DiffLineChange>[
        for (final (int i, Object? entry) in _list(
          map['changes'],
          '$what.changes',
        ).indexed)
          DiffLineChange.fromJson(entry, '$what.changes[$i]'),
      ],
      moves: <DiffMovedText>[
        for (final (int i, Object? entry) in _list(
          map['moves'],
          '$what.moves',
        ).indexed)
          DiffMovedText.fromJson(entry, '$what.moves[$i]'),
      ],
      hitTimeout: _bool(map['hitTimeout'], '$what.hitTimeout'),
    );
  }

  final List<DiffLineChange> changes;
  final List<DiffMovedText> moves;
  final bool hitTimeout;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'changes': <Object?>[
      for (final DiffLineChange change in changes) change.toJson(),
    ],
    'moves': <Object?>[for (final DiffMovedText move in moves) move.toJson()],
    'hitTimeout': hitTimeout,
  };
}

/// Upstream `stringDiff` expectation (base Myers LCS).
final class LcsDiffExpected extends DiffExpected {
  const LcsDiffExpected({required this.changes});

  factory LcsDiffExpected.fromJson(Object? json, String what) {
    final Map<String, Object?> map = _object(json, what);
    return LcsDiffExpected(
      changes: <DiffCharChange>[
        for (final (int i, Object? entry) in _list(
          map['changes'],
          '$what.changes',
        ).indexed)
          DiffCharChange.fromJson(entry, '$what.changes[$i]'),
      ],
    );
  }

  final List<DiffCharChange> changes;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'changes': <Object?>[
      for (final DiffCharChange change in changes) change.toJson(),
    ],
  };
}

/// Scenario input for the diff family (echoed into the reference).
final class DiffScenarioSpec {
  const DiffScenarioSpec({
    required this.id,
    required this.description,
    required this.algorithm,
    required this.original,
    required this.modified,
    required this.options,
  });

  factory DiffScenarioSpec.fromJson(
    Object? json, {
    required String id,
    required String description,
  }) {
    final String what = 'scenario "$id"';
    final Map<String, Object?> map = _object(json, what);
    return DiffScenarioSpec(
      id: id,
      description: description,
      algorithm: _string(map['algorithm'], '$what.algorithm'),
      original: _string(map['original'], '$what.original'),
      modified: _string(map['modified'], '$what.modified'),
      options: _object(map['options'], '$what.options'),
    );
  }

  final String id;
  final String description;
  final String algorithm;
  final String original;
  final String modified;
  final Map<String, Object?> options;

  Map<String, Object?> toInputJson() => <String, Object?>{
    'algorithm': algorithm,
    'original': original,
    'modified': modified,
    'options': options,
  };
}

/// One scenario in a captured diff reference file.
final class DiffReferenceScenario {
  const DiffReferenceScenario({
    required this.id,
    required this.description,
    required this.input,
    required this.expected,
  });

  final String id;
  final String description;
  final DiffScenarioSpec input;
  final DiffExpected expected;
}

/// Captured upstream diff reference document.
final class DiffReference {
  const DiffReference({
    required this.family,
    required this.generatedAt,
    required this.upstream,
    required this.scenarios,
  });

  final String family;
  final String generatedAt;
  final Map<String, Object?> upstream;
  final Map<String, DiffReferenceScenario> scenarios;
}

/// Loads `test/monaco/behavior/reference/diff.json`.
DiffReference loadDiffReference() {
  final String path = '$behaviorReferenceDir/diff.json';
  final Map<String, Object?> doc = _readJsonObject(path);
  if (doc['schema'] != _referenceSchema) {
    throw StateError('$path: unexpected schema ${doc['schema']}');
  }
  if (doc['family'] != 'diff') {
    throw StateError('$path: family is ${doc['family']}, expected diff');
  }
  final Map<String, Object?> rawScenarios = _object(
    doc['scenarios'],
    '$path.scenarios',
  );
  final Map<String, DiffReferenceScenario> scenarios =
      <String, DiffReferenceScenario>{};
  for (final MapEntry<String, Object?> entry in rawScenarios.entries) {
    final String id = entry.key;
    final Map<String, Object?> scenario = _object(
      entry.value,
      '$path.scenarios[$id]',
    );
    final String description = _string(
      scenario['description'],
      '$path.$id.description',
    );
    final DiffScenarioSpec input = DiffScenarioSpec.fromJson(
      scenario['input'],
      id: id,
      description: description,
    );
    scenarios[id] = DiffReferenceScenario(
      id: id,
      description: description,
      input: input,
      expected: DiffExpected.fromJson(
        scenario['expected'],
        '$path.scenarios[$id].expected',
        algorithm: input.algorithm,
      ),
    );
  }
  return DiffReference(
    family: 'diff',
    generatedAt: _string(doc['generatedAt'], '$path.generatedAt'),
    upstream: _object(doc['upstream'], '$path.upstream'),
    scenarios: scenarios,
  );
}

/// Loads `test/monaco/behavior/scenarios/diff.json`.
List<DiffScenarioSpec> loadDiffScenarios() {
  final String path = '$behaviorScenarioDir/diff.json';
  final Map<String, Object?> doc = _readJsonObject(path);
  if (doc['schema'] != _scenarioSchema) {
    throw StateError('$path: unexpected schema ${doc['schema']}');
  }
  if (doc['family'] != 'diff') {
    throw StateError('$path: family is ${doc['family']}, expected diff');
  }
  final List<Object?> raw = _list(doc['scenarios'], '$path.scenarios');
  return <DiffScenarioSpec>[
    for (final (int i, Object? entry) in raw.indexed)
      _diffSpecFromRaw(entry, '$path.scenarios[$i]'),
  ];
}

DiffScenarioSpec _diffSpecFromRaw(Object? raw, String what) {
  final Map<String, Object?> map = _object(raw, what);
  final String id = _string(map['id'], '$what.id');
  return DiffScenarioSpec.fromJson(
    map,
    id: id,
    description: _string(map['description'], '$what.description'),
  );
}

// ---------------------------------------------------------------------------
// Tokenization family (MON-CORE-09: tokenization engine / monaco.editor.tokenize)
// ---------------------------------------------------------------------------

/// One canonical token: a `[startIndex, endIndex)` UTF-16 range and its type.
///
/// `type` is the upstream token class with the scenario language's postfix
/// stripped (see `tool/monaco_behavior/families/tokenization.mjs`); embedded
/// language tokens keep their own postfix, and upstream's unscoped token is
/// recorded as `text`.
final class TokenizationToken {
  const TokenizationToken({
    required this.startIndex,
    required this.endIndex,
    required this.type,
  });

  factory TokenizationToken.fromJson(Object? json, String what) {
    final Map<String, Object?> map = _object(json, what);
    return TokenizationToken(
      startIndex: _int(map['startIndex'], '$what.startIndex'),
      endIndex: _int(map['endIndex'], '$what.endIndex'),
      type: _string(map['type'], '$what.type'),
    );
  }

  final int startIndex;
  final int endIndex;
  final String type;

  Map<String, Object?> toJson() => <String, Object?>{
    'startIndex': startIndex,
    'endIndex': endIndex,
    'type': type,
  };

  @override
  bool operator ==(Object other) =>
      other is TokenizationToken &&
      other.startIndex == startIndex &&
      other.endIndex == endIndex &&
      other.type == type;

  @override
  int get hashCode => Object.hash(startIndex, endIndex, type);

  @override
  String toString() => '$startIndex-$endIndex:$type';
}

/// Tokens of one 1-based line.
final class TokenizationLine {
  const TokenizationLine({required this.lineNumber, required this.tokens});

  factory TokenizationLine.fromJson(Object? json, String what) {
    final Map<String, Object?> map = _object(json, what);
    return TokenizationLine(
      lineNumber: _int(map['lineNumber'], '$what.lineNumber'),
      tokens: <TokenizationToken>[
        for (final (int i, Object? entry) in _list(
          map['tokens'],
          '$what.tokens',
        ).indexed)
          TokenizationToken.fromJson(entry, '$what.tokens[$i]'),
      ],
    );
  }

  final int lineNumber;
  final List<TokenizationToken> tokens;

  Map<String, Object?> toJson() => <String, Object?>{
    'lineNumber': lineNumber,
    'tokens': <Object?>[for (final TokenizationToken token in tokens) token.toJson()],
  };
}

/// Canonical upstream tokenization expectation.
final class TokenizationExpected {
  const TokenizationExpected({required this.lines});

  factory TokenizationExpected.fromJson(Object? json, String what) {
    final Map<String, Object?> map = _object(json, what);
    return TokenizationExpected(
      lines: <TokenizationLine>[
        for (final (int i, Object? entry) in _list(
          map['lines'],
          '$what.lines',
        ).indexed)
          TokenizationLine.fromJson(entry, '$what.lines[$i]'),
      ],
    );
  }

  final List<TokenizationLine> lines;

  Map<String, Object?> toJson() => <String, Object?>{
    'lines': <Object?>[for (final TokenizationLine line in lines) line.toJson()],
  };
}

/// Scenario input for the tokenization family (echoed into the reference).
final class TokenizationScenarioSpec {
  const TokenizationScenarioSpec({
    required this.id,
    required this.description,
    required this.languageId,
    required this.text,
  });

  factory TokenizationScenarioSpec.fromJson(
    Object? json, {
    required String id,
    required String description,
  }) {
    final String what = 'scenario "$id"';
    final Map<String, Object?> map = _object(json, what);
    return TokenizationScenarioSpec(
      id: id,
      description: description,
      languageId: _string(map['languageId'], '$what.languageId'),
      text: _string(map['text'], '$what.text'),
    );
  }

  final String id;
  final String description;
  final String languageId;
  final String text;

  Map<String, Object?> toInputJson() => <String, Object?>{
    'languageId': languageId,
    'text': text,
  };
}

/// One scenario in a captured tokenization reference file.
final class TokenizationReferenceScenario {
  const TokenizationReferenceScenario({
    required this.id,
    required this.description,
    required this.input,
    required this.expected,
  });

  final String id;
  final String description;
  final TokenizationScenarioSpec input;
  final TokenizationExpected expected;
}

/// Captured upstream tokenization reference document.
final class TokenizationReference {
  const TokenizationReference({
    required this.family,
    required this.generatedAt,
    required this.upstream,
    required this.scenarios,
  });

  final String family;
  final String generatedAt;
  final Map<String, Object?> upstream;
  final Map<String, TokenizationReferenceScenario> scenarios;
}

/// Loads `test/monaco/behavior/reference/tokenization.json`.
TokenizationReference loadTokenizationReference() {
  final String path = '$behaviorReferenceDir/tokenization.json';
  final Map<String, Object?> doc = _readJsonObject(path);
  if (doc['schema'] != _referenceSchema) {
    throw StateError('$path: unexpected schema ${doc['schema']}');
  }
  if (doc['family'] != 'tokenization') {
    throw StateError(
      '$path: family is ${doc['family']}, expected tokenization',
    );
  }
  final Map<String, Object?> rawScenarios = _object(
    doc['scenarios'],
    '$path.scenarios',
  );
  final Map<String, TokenizationReferenceScenario> scenarios =
      <String, TokenizationReferenceScenario>{};
  for (final MapEntry<String, Object?> entry in rawScenarios.entries) {
    final String id = entry.key;
    final Map<String, Object?> scenario = _object(
      entry.value,
      '$path.scenarios[$id]',
    );
    final String description = _string(
      scenario['description'],
      '$path.$id.description',
    );
    scenarios[id] = TokenizationReferenceScenario(
      id: id,
      description: description,
      input: TokenizationScenarioSpec.fromJson(
        scenario['input'],
        id: id,
        description: description,
      ),
      expected: TokenizationExpected.fromJson(
        scenario['expected'],
        '$path.scenarios[$id].expected',
      ),
    );
  }
  return TokenizationReference(
    family: 'tokenization',
    generatedAt: _string(doc['generatedAt'], '$path.generatedAt'),
    upstream: _object(doc['upstream'], '$path.upstream'),
    scenarios: scenarios,
  );
}

/// Loads `test/monaco/behavior/scenarios/tokenization.json`.
List<TokenizationScenarioSpec> loadTokenizationScenarios() {
  final String path = '$behaviorScenarioDir/tokenization.json';
  final Map<String, Object?> doc = _readJsonObject(path);
  if (doc['schema'] != _scenarioSchema) {
    throw StateError('$path: unexpected schema ${doc['schema']}');
  }
  if (doc['family'] != 'tokenization') {
    throw StateError(
      '$path: family is ${doc['family']}, expected tokenization',
    );
  }
  final List<Object?> raw = _list(doc['scenarios'], '$path.scenarios');
  return <TokenizationScenarioSpec>[
    for (final (int i, Object? entry) in raw.indexed)
      _tokenizationSpecFromRaw(entry, '$path.scenarios[$i]'),
  ];
}

TokenizationScenarioSpec _tokenizationSpecFromRaw(Object? raw, String what) {
  final Map<String, Object?> map = _object(raw, what);
  final String id = _string(map['id'], '$what.id');
  return TokenizationScenarioSpec.fromJson(
    map,
    id: id,
    description: _string(map['description'], '$what.description'),
  );
}
