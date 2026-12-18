// `IDocumentDiffProvider` / verification / fallback, derived from upstream
// `bfbf12b35b9`:
//
//   * `src/vs/editor/common/diff/documentDiffProvider.ts` — the contract,
//     `IDocumentDiffProviderOptions`, `IDocumentDiff`, `nullDocumentDiff`;
//   * `src/vs/editor/browser/widget/diffEditor/diffProviderFactoryService.ts`
//     — `WorkerBasedDocumentDiffProvider` (empty-original fast path, static
//     uri/context cache, `_shouldVerify` sampling, `setOptions`/`onDidChange`);
//   * `src/vs/editor/common/diff/linesDiffWithFallback.ts` — package error /
//     invalid fallback to the built-in computer;
//   * `src/vs/editor/common/diff/verifyLinesDiff.ts` — `verifyLinesDiff`
//     heuristic (applying the inner changes reproduces the modified text).
//
// The port has no web worker: `DocumentDiffProvider.computeDiff` computes
// synchronously and returns an already-completed future.

import 'dart:math' show Random;

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/diff/lines_diff_computer.dart';
import 'package:semi_design_flutter/src/monaco/diff/lines_diff_computers.dart';
import 'package:semi_design_flutter/src/monaco/diff/lines_diff_with_fallback.dart';
import 'package:semi_design_flutter/src/monaco/diff/range_mapping.dart';

Monaco _monaco() {
  final Monaco monaco = Monaco();
  addTearDown(monaco.dispose);
  return monaco;
}

({MonacoModel original, MonacoModel modified}) _models(
  Monaco monaco,
  String suffix,
  String originalText,
  String modifiedText,
) => (
  original: monaco.createModel(id: '$suffix-original.txt', text: originalText),
  modified: monaco.createModel(id: '$suffix-modified.txt', text: modifiedText),
);

const IDocumentDiffProviderOptions _defaultOptions =
    IDocumentDiffProviderOptions(
      ignoreTrimWhitespace: true,
      maxComputationTimeMs: 5000,
      computeMoves: false,
    );

/// A package computer that throws (the `advanced-external` / `advanced-wasm`
/// backend failing to load / throwing).
class _ThrowingComputer implements ILinesDiffComputer {
  @override
  LinesDiff computeDiff(
    List<String> originalLines,
    List<String> modifiedLines,
    ILinesDiffComputerOptions options,
  ) => throw StateError('package diff failed');
}

/// A package computer that returns an invalid diff: replacing original
/// `(1,1)..(1,2)` with the *empty* modified range `(1,2)..(1,2)` cannot turn
/// `'a'` into `'b'`.
class _InvalidComputer implements ILinesDiffComputer {
  @override
  LinesDiff computeDiff(
    List<String> originalLines,
    List<String> modifiedLines,
    ILinesDiffComputerOptions options,
  ) => LinesDiff(<DetailedLineRangeMapping>[
    DetailedLineRangeMapping(
      LineRange(1, 2),
      LineRange(1, 2),
      <RangeMapping>[RangeMapping(Range(1, 1, 1, 2), Range(1, 2, 1, 2))],
    ),
  ], <MovedText>[], false);
}

void main() {
  group('verifyLinesDiff', () {
    test('accepts a correct diff and rejects a corrupted one', () {
      final LinesDiff valid = LinesDiffComputers.getDefault().computeDiff(
        <String>['a', 'b', 'c'],
        <String>['a', 'x', 'c'],
        const ILinesDiffComputerOptions(
          ignoreTrimWhitespace: false,
          maxComputationTimeMs: 5000,
          computeMoves: false,
        ),
      );
      expect(
        verifyLinesDiff(
          valid,
          <String>['a', 'b', 'c'],
          <String>['a', 'x', 'c'],
          false,
        ),
        LinesDiffValidity.valid,
      );

      final LinesDiff invalid = _InvalidComputer().computeDiff(
        <String>['a'],
        <String>['b'],
        const ILinesDiffComputerOptions(
          ignoreTrimWhitespace: false,
          maxComputationTimeMs: 5000,
          computeMoves: false,
        ),
      );
      expect(
        verifyLinesDiff(invalid, <String>['a'], <String>['b'], false),
        LinesDiffValidity.invalid,
      );
    });

    test('accepts a diff whose inner change spans model lines', () {
      final LinesDiff deletion = LinesDiffComputers.getDefault().computeDiff(
        <String>['a', 'b', 'c'],
        <String>['a', 'c'],
        const ILinesDiffComputerOptions(
          ignoreTrimWhitespace: false,
          maxComputationTimeMs: 5000,
          computeMoves: false,
        ),
      );
      expect(
        verifyLinesDiff(
          deletion,
          <String>['a', 'b', 'c'],
          <String>['a', 'c'],
          false,
        ),
        LinesDiffValidity.valid,
      );
    });

    test('reports unverified when a change has no inner changes', () {
      final LinesDiff diff = LinesDiff(<DetailedLineRangeMapping>[
        DetailedLineRangeMapping(LineRange(1, 2), LineRange(1, 3), null),
      ], <MovedText>[], false);
      expect(
        verifyLinesDiff(diff, <String>['a'], <String>['a', 'b'], false),
        LinesDiffValidity.unverified,
      );
    });

    test('ignoreTrimWhitespace compares lines after trimming', () {
      // `'a '` vs `'a'` with ignoreTrimWhitespace: the computer returns no
      // changes, so verifying with the exact comparison fails and verifying
      // with the trimmed comparison passes.
      final LinesDiff whitespaceBlind = LinesDiffComputers.getDefault()
          .computeDiff(
            <String>['a '],
            <String>['a'],
            const ILinesDiffComputerOptions(
              ignoreTrimWhitespace: true,
              maxComputationTimeMs: 5000,
              computeMoves: false,
            ),
          );
      expect(whitespaceBlind.changes, isEmpty);
      expect(
        verifyLinesDiff(whitespaceBlind, <String>['a '], <String>['a'], true),
        LinesDiffValidity.valid,
      );
      expect(
        verifyLinesDiff(whitespaceBlind, <String>['a '], <String>['a'], false),
        LinesDiffValidity.invalid,
      );
    });
  });

  group('resolveLinesDiffComputerWithFallback', () {
    test('falls back to the built-in computer when the package throws', () async {
      final LinesDiffWithFallbackComputer computer =
          await resolveLinesDiffComputerWithFallback(
            DiffAlgorithm.advancedWasm,
            resolve: (DiffAlgorithm algorithm) => _ThrowingComputer(),
          );
      final ILinesDiffWithFallback computed = computer(
        <String>['a'],
        <String>['b'],
        const ILinesDiffComputerOptions(
          ignoreTrimWhitespace: true,
          maxComputationTimeMs: 5000,
          computeMoves: false,
        ),
        true,
      );
      expect(computed.fallback, DiffFallbackReason.error);
      expect(computed.result.changes, hasLength(1));
      expect(computed.validity, LinesDiffValidity.valid);
    });

    test('falls back when a sampled verification finds the package diff invalid',
        () async {
      final LinesDiffWithFallbackComputer computer =
          await resolveLinesDiffComputerWithFallback(
            DiffAlgorithm.advancedExternal,
            resolve: (DiffAlgorithm algorithm) => _InvalidComputer(),
          );
      final ILinesDiffWithFallback computed = computer(
        <String>['a'],
        <String>['b'],
        const ILinesDiffComputerOptions(
          ignoreTrimWhitespace: false,
          maxComputationTimeMs: 5000,
          computeMoves: false,
        ),
        true,
      );
      expect(computed.fallback, DiffFallbackReason.invalid);
      final LinesDiff result = computed.result;
      expect(result.changes, hasLength(1));
      // The built-in diff is used as is and verifies.
      expect(computed.validity, LinesDiffValidity.valid);
      expect(
        verifyLinesDiff(
          result,
          <String>['a'],
          <String>['b'],
          false,
        ),
        LinesDiffValidity.valid,
      );
    });

    test('does not verify without the verify flag', () async {
      final LinesDiffWithFallbackComputer computer =
          await resolveLinesDiffComputerWithFallback(
            DiffAlgorithm.advancedExternal,
            resolve: (DiffAlgorithm algorithm) => _InvalidComputer(),
          );
      final ILinesDiffWithFallback computed = computer(
        <String>['a'],
        <String>['b'],
        const ILinesDiffComputerOptions(
          ignoreTrimWhitespace: false,
          maxComputationTimeMs: 5000,
          computeMoves: false,
        ),
        false,
      );
      expect(computed.validity, isNull);
      expect(computed.fallback, isNull);
      expect(computed.result.hitTimeout, isFalse);
    });

    test('rethrows a built-in algorithm resolution failure (no fallback '
        'for non-package)', () {
      expectLater(
        resolveLinesDiffComputerWithFallback(
          DiffAlgorithm.advanced,
          resolve: (DiffAlgorithm algorithm) => throw StateError('resolve'),
        ),
        throwsStateError,
      );
    });

    test('a package resolution failure falls back to the built-in computer',
        () async {
      final LinesDiffWithFallbackComputer computer =
          await resolveLinesDiffComputerWithFallback(
            DiffAlgorithm.advancedWasm,
            resolve: (DiffAlgorithm algorithm) => throw StateError('load'),
          );
      final ILinesDiffWithFallback computed = computer(
        <String>['a'],
        <String>['b'],
        const ILinesDiffComputerOptions(
          ignoreTrimWhitespace: true,
          maxComputationTimeMs: 5000,
          computeMoves: false,
        ),
        false,
      );
      expect(computed.fallback, DiffFallbackReason.error);
      expect(computed.result.changes, hasLength(1));
    });
  });

  group('DocumentDiffProvider', () {
    test('computes the modern diff and reports identical only for equal models',
        () async {
      final Monaco monaco = _monaco();
      final ({MonacoModel original, MonacoModel modified}) pair = _models(
        monaco,
        'p1',
        'a\nc',
        'a\nb\nc',
      );
      final DocumentDiffProvider provider = DocumentDiffProvider();
      addTearDown(provider.dispose);
      final DocumentDiff result = await provider.computeDiff(
        pair.original,
        pair.modified,
        _defaultOptions,
      );
      expect(result.changes, hasLength(1));
      expect(result.changes.single.original.startLineNumber, 2);
      expect(result.changes.single.original.length, 0);
      expect(result.changes.single.modified.startLineNumber, 2);
      expect(result.changes.single.modified.length, 1);
      expect(result.identical, isFalse);
      expect(result.quitEarly, isFalse);
      expect(result.moves, isEmpty);
      // Verification is sampled: the default sample rate is 0.
      expect(result.validity, isNull);
      expect(result.fallback, isNull);
    });

    test('byte-wise identical models report identical with no changes',
        () async {
      final Monaco monaco = _monaco();
      final ({MonacoModel original, MonacoModel modified}) pair = _models(
        monaco,
        'p2',
        'a\nb',
        'a\nb',
      );
      final DocumentDiffProvider provider = DocumentDiffProvider();
      addTearDown(provider.dispose);
      final DocumentDiff result = await provider.computeDiff(
        pair.original,
        pair.modified,
        _defaultOptions,
      );
      expect(result.changes, isEmpty);
      expect(result.identical, isTrue);
    });

    test('empty original takes the fast path with one insertion mapping',
        () async {
      final Monaco monaco = _monaco();
      final ({MonacoModel original, MonacoModel modified}) pair = _models(
        monaco,
        'p3',
        '',
        'a\nb',
      );
      final DocumentDiffProvider provider = DocumentDiffProvider();
      addTearDown(provider.dispose);
      final DocumentDiff result = await provider.computeDiff(
        pair.original,
        pair.modified,
        _defaultOptions,
      );
      // `[new DetailedLineRangeMapping(new LineRange(1, 2),
      //   new LineRange(1, modified.getLineCount() + 1), [new RangeMapping(
      //     original.getFullModelRange(), modified.getFullModelRange())])]`.
      expect(result.changes, hasLength(1));
      expect(result.changes.single.original.startLineNumber, 1);
      expect(result.changes.single.original.endLineNumberExclusive, 2);
      expect(result.changes.single.modified.startLineNumber, 1);
      expect(result.changes.single.modified.endLineNumberExclusive, 3);
      final RangeMapping inner = result.changes.single.innerChanges!.single;
      expect(inner.originalRange.startLineNumber, 1);
      expect(inner.originalRange.endColumn, 1);
      expect(inner.modifiedRange.endLineNumber, 2);
      expect(inner.modifiedRange.endColumn, 2);
      expect(result.identical, isFalse);
      expect(result.validity, isNull);
    });

    test('caches by uri pair + alternative version ids', () async {
      final Monaco monaco = _monaco();
      final ({MonacoModel original, MonacoModel modified}) pair = _models(
        monaco,
        'p4',
        'a\nc',
        'a\nb\nc',
      );
      final DocumentDiffProvider provider = DocumentDiffProvider();
      addTearDown(provider.dispose);
      final DocumentDiff first = await provider.computeDiff(
        pair.original,
        pair.modified,
        _defaultOptions,
      );
      final DocumentDiff second = await provider.computeDiff(
        pair.original,
        pair.modified,
        _defaultOptions,
      );
      // The static cache returns the very same result object.
      expect(identical(first, second), isTrue);

      // Editing a model bumps its alternative version id, so the context no
      // longer matches.
      pair.modified.document.setValue('a\nb\nc\nd');
      final DocumentDiff third = await provider.computeDiff(
        pair.original,
        pair.modified,
        _defaultOptions,
      );
      expect(identical(third, first), isFalse);
      expect(third.changes, isNotEmpty);
    });

    test('a cancelled computation reports quitEarly with no changes', () async {
      final Monaco monaco = _monaco();
      final ({MonacoModel original, MonacoModel modified}) pair = _models(
        monaco,
        'p5',
        'a\nc',
        'a\nb\nc',
      );
      final DocumentDiffProvider provider = DocumentDiffProvider();
      addTearDown(provider.dispose);
      final CancellationTokenSource source = CancellationTokenSource()..cancel();
      addTearDown(source.dispose);
      final DocumentDiff result = await provider.computeDiff(
        pair.original,
        pair.modified,
        _defaultOptions,
        source.token,
      );
      // `{ changes: [], identical: false, quitEarly: true, moves: [] }`.
      expect(result.changes, isEmpty);
      expect(result.identical, isFalse);
      expect(result.quitEarly, isTrue);
      expect(result.moves, isEmpty);
    });

    test('sampled verification fills validity', () async {
      final Monaco monaco = _monaco();
      final ({MonacoModel original, MonacoModel modified}) pair = _models(
        monaco,
        'p6',
        'a\nc',
        'a\nb\nc',
      );
      final DocumentDiffProvider provider = DocumentDiffProvider(
        verifySampleRate: 1.0,
        random: Random(1),
      );
      addTearDown(provider.dispose);
      final DocumentDiff result = await provider.computeDiff(
        pair.original,
        pair.modified,
        _defaultOptions,
      );
      expect(result.validity, LinesDiffValidity.valid);
      expect(result.fallback, isNull);
    });

    test('setOptions fires onDidChange only when the algorithm changes', () {
      final DocumentDiffProvider provider = DocumentDiffProvider();
      addTearDown(provider.dispose);
      int changes = 0;
      provider.onDidChange.addListener(() => changes++);
      provider.setOptions(diffAlgorithm: DiffAlgorithm.advanced);
      expect(changes, 0);
      provider.setOptions(diffAlgorithm: DiffAlgorithm.legacy);
      expect(provider.diffAlgorithm, DiffAlgorithm.legacy);
      expect(changes, 1);
    });

    test('a throwing package computer surfaces the builtin fallback', () async {
      final Monaco monaco = _monaco();
      final ({MonacoModel original, MonacoModel modified}) pair = _models(
        monaco,
        'p7',
        'a',
        'b',
      );
      final DocumentDiffProvider provider = DocumentDiffProvider(
        diffAlgorithm: DiffAlgorithm.advancedExternal,
        verifySampleRate: 1.0,
        random: Random(2),
        resolveComputer: (DiffAlgorithm algorithm) => _ThrowingComputer(),
      );
      addTearDown(provider.dispose);
      final DocumentDiff result = await provider.computeDiff(
        pair.original,
        pair.modified,
        _defaultOptions,
      );
      expect(result.fallback, DiffFallbackReason.error);
      expect(result.changes, hasLength(1));
      expect(result.validity, LinesDiffValidity.valid);
    });
  });
}
