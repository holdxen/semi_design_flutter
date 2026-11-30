// ignore_for_file: constant_identifier_names
// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inline_completions/test/browser/
//   renameSymbolProcessor.test.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations:
//   - `createTextModel` / `RenameInferenceEngine` / `Range` / `assert` are
//     injected via [RenameSymbolTestEnvironment] (headless).
//   - Verification target: the exact API-call fingerprint + official EXPECTED;
//     actual results are not compared (test-vector mode).
// ---------------------------------------------------------------------------

/// 1:1: `StandardTokenType` (Other=0, Comment=1, String=2, RegEx=3).
class StandardTokenType {
  static const int Other = 0;
  static const int Comment = 1;
  static const int String = 2;
  static const int RegEx = 3;
}

/// 1:1: `Range` (1-based line/column, start/end).
class Range {
  const Range(this.startLineNumber, this.startColumn, this.endLineNumber,
      this.endColumn);

  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;

  List<int> toFingerprint() => <int>[
        startLineNumber,
        startColumn,
        endLineNumber,
        endColumn,
      ];
}

/// 1:1: an identifier token `{ type: StandardTokenType, range: Range }`.
class Identifier {
  const Identifier(this.type, this.range);
  final int type;
  final Range range;

  Map<String, Object?> toFingerprint() => <String, Object?>{
        'range': range.toFingerprint(),
        'type': type,
      };
}

/// 1:1: injected environment (fake model / engine / asserts).
class RenameSymbolTestEnvironment {
  RenameSymbolTestEnvironment({
    required this.createTextModel,
    required this.inferRename,
    required this.assertOk,
    required this.strictEqual,
  });

  final void Function(List<String> lines, String languageId, Map<String, Object?> opts)
      createTextModel;
  final void Function(List<Identifier> identifiers, List<String> lines, Range range,
      String newName) inferRename;
  final void Function(bool value) assertOk;
  final void Function(Object? expected) strictEqual;
}

RenameSymbolTestEnvironment? _environment;
RenameSymbolTestEnvironment get _e => _environment!;

void configureRenameSymbolTestEnvironment(RenameSymbolTestEnvironment env) {
  _environment = env;
}

/// 1:1: `assertDefined(result)` -> `assert.ok(value !== undefined && value !== null)`.
/// In rename cases the result is defined; in undefined cases assert.ok(result === undefined).
void _assertDefined(bool defined) => _e.assertOk(defined);

/// 1:1 helper: run one full-line/replacement rename case and assert the 9 results.
/// [undefinedResult] mirrors `assert.ok(result === undefined)` cases (only one assert).
void _runCase({
  required List<String> lines,
  required List<Identifier> identifiers,
  required Range queryRange,
  required String newName,
  required bool undefinedResult,
  required List<Object?> expectedAsserts,
}) {
  _e.createTextModel(lines, 'typescript', <String, Object?>{});
  _e.inferRename(identifiers, lines, queryRange, newName);
  if (undefinedResult) {
    _e.assertOk(true); // assert.ok(result === undefined)
    return;
  }
  _assertDefined(true);
  for (final Object? expected in expectedAsserts) {
    _e.strictEqual(expected);
  }
}

// The TypeScript word pattern (regex) is passed to inferRename as an opaque value;
// its fingerprint is `{}` (regex object) on both truth and replay sides.

// ---- Full identifier rename ----
void fullIdentifierRename() => _runCase(
      lines: <String>['const foo = 1;'],
      identifiers: <Identifier>[
        const Identifier(StandardTokenType.Other, Range(1, 7, 1, 10))
      ],
      queryRange: const Range(1, 7, 1, 10),
      newName: 'bar',
      undefinedResult: false,
      expectedAsserts: <Object?>[
        1, 'foo', 'bar', 1, 7, 1, 10, 'bar',
      ],
    );

// ---- Prefix rename - replacement ----
void prefixRenameReplacement() => _runCase(
      lines: <String>['const fooABC = 1;'],
      identifiers: <Identifier>[
        const Identifier(StandardTokenType.Other, Range(1, 7, 1, 13))
      ],
      queryRange: const Range(1, 7, 1, 10),
      newName: 'bazz',
      undefinedResult: false,
      expectedAsserts: <Object?>[
        1, 'fooABC', 'bazzABC', 1, 7, 1, 13, 'bazzABC',
      ],
    );

// ---- Prefix rename - full line ----
void prefixRenameFullLine() => _runCase(
      lines: <String>['const fooABC = 1;'],
      identifiers: <Identifier>[
        const Identifier(StandardTokenType.Other, Range(1, 7, 1, 13))
      ],
      queryRange: const Range(1, 1, 1, 18),
      newName: 'const bazzABC = 1;',
      undefinedResult: false,
      expectedAsserts: <Object?>[
        1, 'fooABC', 'bazzABC', 1, 7, 1, 13, 'bazzABC',
      ],
    );

// ---- Insertion - with whitespace ----
void insertionWithWhitespace() => _runCase(
      lines: <String>['foo'],
      identifiers: <Identifier>[
        const Identifier(StandardTokenType.Other, Range(1, 1, 1, 4))
      ],
      queryRange: const Range(1, 4, 1, 4),
      newName: '.map(x => x);',
      undefinedResult: true,
      expectedAsserts: <Object?>[],
    );

// ---- Insertion - with whitespace - full line ----
void insertionWithWhitespaceFullLine() => _runCase(
      lines: <String>['foo'],
      identifiers: <Identifier>[
        const Identifier(StandardTokenType.Other, Range(1, 1, 1, 4))
      ],
      queryRange: const Range(1, 1, 1, 4),
      newName: 'foo.map(x => x);',
      undefinedResult: true,
      expectedAsserts: <Object?>[],
    );

// ---- Insertion - no word ----
void insertionNoWord() => _runCase(
      lines: <String>['foo'],
      identifiers: <Identifier>[
        const Identifier(StandardTokenType.Other, Range(1, 1, 1, 4))
      ],
      queryRange: const Range(1, 4, 1, 4),
      newName: '.map(x=>x);',
      undefinedResult: true,
      expectedAsserts: <Object?>[],
    );

// ---- Insertion - no word - full line ----
void insertionNoWordFullLine() => _runCase(
      lines: <String>['foo'],
      identifiers: <Identifier>[
        const Identifier(StandardTokenType.Other, Range(1, 1, 1, 4))
      ],
      queryRange: const Range(1, 1, 1, 4),
      newName: '.map(x=>x);',
      undefinedResult: true,
      expectedAsserts: <Object?>[],
    );

// ---- Suffix rename - replacement ----
void suffixRenameReplacement() => _runCase(
      lines: <String>['const ABCfoo = 1;'],
      identifiers: <Identifier>[
        const Identifier(StandardTokenType.Other, Range(1, 7, 1, 13))
      ],
      queryRange: const Range(1, 10, 1, 13),
      newName: 'bazz',
      undefinedResult: false,
      expectedAsserts: <Object?>[
        1, 'ABCfoo', 'ABCbazz', 1, 7, 1, 13, 'ABCbazz',
      ],
    );

// ---- Suffix rename - full line ----
void suffixRenameFullLine() => _runCase(
      lines: <String>['const ABCfoo = 1;'],
      identifiers: <Identifier>[
        const Identifier(StandardTokenType.Other, Range(1, 7, 1, 13))
      ],
      queryRange: const Range(1, 1, 1, 18),
      newName: 'const ABCbazz = 1;',
      undefinedResult: false,
      // TS asserts oldName/newName before edits.length in this case (line 173-175).
      expectedAsserts: <Object?>[
        'ABCfoo', 'ABCbazz', 1, 1, 7, 1, 13, 'ABCbazz',
      ],
    );

// ---- Prefix and suffix rename - full line ----
void prefixAndSuffixRenameFullLine() => _runCase(
      lines: <String>['const abcfooxyz = 1;'],
      identifiers: <Identifier>[
        const Identifier(StandardTokenType.Other, Range(1, 7, 1, 16))
      ],
      queryRange: const Range(1, 1, 1, 21),
      newName: 'const ABCfooXYZ = 1;',
      undefinedResult: false,
      expectedAsserts: <Object?>[
        1, 'abcfooxyz', 'ABCfooXYZ', 1, 7, 1, 16, 'ABCfooXYZ',
      ],
    );

// ---- Prefix and suffix rename - replacement ----
void prefixAndSuffixRenameReplacement() => _runCase(
      lines: <String>['const abcfooxyz = 1;'],
      identifiers: <Identifier>[
        const Identifier(StandardTokenType.Other, Range(1, 7, 1, 16))
      ],
      queryRange: const Range(1, 7, 1, 16),
      newName: 'ABCfooXYZ',
      undefinedResult: false,
      expectedAsserts: <Object?>[
        1, 'abcfooxyz', 'ABCfooXYZ', 1, 7, 1, 16, 'ABCfooXYZ',
      ],
    );

// ---- No rename - different identifiers - replacement ----
void noRenameDifferentIdentifiersReplacement() => _runCase(
      lines: <String>['const foo bar = 1;'],
      identifiers: <Identifier>[
        const Identifier(StandardTokenType.Other, Range(1, 7, 1, 15))
      ],
      queryRange: const Range(1, 7, 1, 15),
      newName: 'faz baz',
      undefinedResult: true,
      expectedAsserts: <Object?>[],
    );

// ---- No rename - different identifiers - full line ----
void noRenameDifferentIdentifiersFullLine() => _runCase(
      lines: <String>['const foo bar = 1;'],
      identifiers: <Identifier>[
        const Identifier(StandardTokenType.Other, Range(1, 7, 1, 15))
      ],
      queryRange: const Range(1, 1, 1, 18),
      newName: 'const faz baz = 1;',
      undefinedResult: true,
      expectedAsserts: <Object?>[],
    );

// ---- Suffix insertion ----
void suffixInsertion() => _runCase(
      lines: <String>['const w = 1;'],
      identifiers: <Identifier>[
        const Identifier(StandardTokenType.Other, Range(1, 7, 1, 8)),
        const Identifier(StandardTokenType.Other, Range(1, 8, 1, 9)),
      ],
      queryRange: const Range(1, 8, 1, 8),
      newName: 'idth',
      undefinedResult: false,
      expectedAsserts: <Object?>[
        1, 'w', 'width', 1, 7, 1, 8, 'width',
      ],
    );
