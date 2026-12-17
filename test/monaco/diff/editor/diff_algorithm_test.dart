// Upstream-derived tests for `diffEditor.diffAlgorithm`
// (`lib/src/monaco/diff/editor/diff_editor_options.dart`,
// `lib/src/monaco/diff/lines_diff_computers.dart`,
// `lib/src/monaco/diff/editor/diff_view_model.dart`).
//
// Expectations come from VS Code `bfbf12b35b9` (1.148.0):
//   * `common/config/diffEditor.ts` `diffEditorDefaultOptions.diffAlgorithm =
//     'advanced'`;
//   * `browser/widget/diffEditor/diffEditorOptions.ts`
//     `validateDiffEditorOptions`:
//     `validateStringSetOption(options.diffAlgorithm, defaults.diffAlgorithm,
//     ['legacy','advanced','advanced-external','advanced-wasm'],
//     { smart: 'legacy', experimental: 'advanced' })`;
//   * `common/config/editorOptions.ts` `stringSet(value, defaultValue,
//     allowedValues, renamedValues)`: renamed values first, then the allowed
//     set, otherwise the default;
//   * `common/diff/linesDiffComputers.ts` (`getLegacy` / `getDefault` /
//     `getAdvancedExternal` / `getAdvancedWasm`) and
//     `common/services/editorWebWorker.ts` `resolveLinesDiffComputer`, which maps
//     `legacy` → `getLegacy()`, `advanced` → `getDefault()`,
//     `advanced-external` → `getAdvancedExternal()`,
//     `advanced-wasm` → `getAdvancedWasm()`.
//
// The port has no editor web worker / WASM build, so the two external computers
// fall back to `getDefault()` (documented in `LinesDiffComputers`).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/diff.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_options.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_view_model.dart';

void main() {
  group('DiffAlgorithm.parse (upstream stringSet + renamed values)', () {
    test('defaults to advanced when the option is absent', () {
      expect(DiffAlgorithm.parse(null), DiffAlgorithm.advanced);
      expect(DiffEditorOptions().diffAlgorithm, DiffAlgorithm.advanced);
    });

    test('accepts the four documented option names', () {
      expect(DiffAlgorithm.parse('legacy'), DiffAlgorithm.legacy);
      expect(DiffAlgorithm.parse('advanced'), DiffAlgorithm.advanced);
      expect(
        DiffAlgorithm.parse('advanced-external'),
        DiffAlgorithm.advancedExternal,
      );
      expect(DiffAlgorithm.parse('advanced-wasm'), DiffAlgorithm.advancedWasm);
    });

    test('renames smart -> legacy and experimental -> advanced', () {
      // `renamedValues` in the validateDiffEditorOptions call.
      expect(DiffAlgorithm.parse('smart'), DiffAlgorithm.legacy);
      expect(DiffAlgorithm.parse('experimental'), DiffAlgorithm.advanced);
    });

    test('falls back to the default for any other value', () {
      for (final String value in <String>[
        '',
        'unknown',
        'Advanced',
        'default',
        'legacy ',
      ]) {
        expect(
          DiffAlgorithm.parse(value),
          DiffAlgorithm.advanced,
          reason: 'stringSet returns the default for "$value"',
        );
      }
    });

    test('upstreamName round-trips the option names', () {
      expect(DiffAlgorithm.legacy.upstreamName, 'legacy');
      expect(DiffAlgorithm.advanced.upstreamName, 'advanced');
      expect(DiffAlgorithm.advancedExternal.upstreamName, 'advanced-external');
      expect(DiffAlgorithm.advancedWasm.upstreamName, 'advanced-wasm');
    });
  });

  group('LinesDiffComputers.resolve (upstream resolveLinesDiffComputer)', () {
    test('legacy resolves to LegacyLinesDiffComputer', () {
      expect(
        LinesDiffComputers.resolve(DiffAlgorithm.legacy),
        isA<LegacyLinesDiffComputer>(),
      );
    });

    test('advanced resolves to DefaultLinesDiffComputer', () {
      expect(
        LinesDiffComputers.resolve(DiffAlgorithm.advanced),
        isA<DefaultLinesDiffComputer>(),
      );
    });

    test('advanced-external and advanced-wasm fall back to the default', () {
      // The port has no editor web worker / WASM module; documented deviation
      // (upstream would build `ExternalLinesDiffComputer`).
      expect(
        LinesDiffComputers.resolve(DiffAlgorithm.advancedExternal),
        isA<DefaultLinesDiffComputer>(),
      );
      expect(
        LinesDiffComputers.resolve(DiffAlgorithm.advancedWasm),
        isA<DefaultLinesDiffComputer>(),
      );
    });
  });

  group('DiffModel.compute uses the selected computer', () {
    // A fixture where the two computers genuinely differ: moving "b" above "c"
    // is reported without inner changes by the legacy computer and with inner
    // changes by the default (advanced) computer.
    const List<String> original = <String>['a', 'b', 'c', 'd', 'e'];
    const List<String> modified = <String>['a', 'c', 'b', 'd', 'e'];

    LinesDiff run(ILinesDiffComputer computer) => computer.computeDiff(
      original,
      modified,
      const ILinesDiffComputerOptions(
        ignoreTrimWhitespace: true,
        maxComputationTimeMs: 5000,
        computeMoves: false,
        extendToSubwords: false,
      ),
    );

    test('legacy selects LegacyLinesDiffComputer (no inner changes)', () {
      final DiffModel model = DiffModel.compute(
        originalLines: original,
        modifiedLines: modified,
        diffAlgorithm: DiffAlgorithm.legacy,
      );
      final List<DetailedLineRangeMapping> expected = run(
        LegacyLinesDiffComputer(),
      ).changes;
      expect(model.changes.length, expected.length);
      for (int i = 0; i < expected.length; i++) {
        expect(
          model.changes[i].original.startLineNumber,
          expected[i].original.startLineNumber,
        );
        expect(
          model.changes[i].modified.startLineNumber,
          expected[i].modified.startLineNumber,
        );
        expect(model.changes[i].innerChanges, isNull);
      }
    });

    test('advanced selects DefaultLinesDiffComputer (inner changes)', () {
      final DiffModel model = DiffModel.compute(
        originalLines: original,
        modifiedLines: modified,
        diffAlgorithm: DiffAlgorithm.advanced,
      );
      final List<DetailedLineRangeMapping> expected = run(
        DefaultLinesDiffComputer(),
      ).changes;
      expect(model.changes.length, expected.length);
      for (int i = 0; i < expected.length; i++) {
        expect(
          model.changes[i].innerChanges?.length,
          expected[i].innerChanges?.length,
        );
      }
      expect(model.changes.first.innerChanges, isNotNull);
    });

    test('the default is advanced (upstream diffEditorDefaultOptions)', () {
      final DiffModel implicit = DiffModel.compute(
        originalLines: original,
        modifiedLines: modified,
      );
      final DiffModel advanced = DiffModel.compute(
        originalLines: original,
        modifiedLines: modified,
        diffAlgorithm: DiffAlgorithm.advanced,
      );
      expect(implicit.changes.length, advanced.changes.length);
      // `RangeMapping` has no value equality, so compare the coordinates.
      final List<RangeMapping> implicitInner =
          implicit.changes.first.innerChanges!;
      final List<RangeMapping> advancedInner =
          advanced.changes.first.innerChanges!;
      expect(implicitInner.length, advancedInner.length);
      for (int i = 0; i < implicitInner.length; i++) {
        expect(
          implicitInner[i].originalRange.startLineNumber,
          advancedInner[i].originalRange.startLineNumber,
        );
        expect(
          implicitInner[i].modifiedRange.endColumn,
          advancedInner[i].modifiedRange.endColumn,
        );
      }
    });

    test('an invalid option value still computes the advanced diff', () {
      final DiffModel fromInvalid = DiffModel.compute(
        originalLines: original,
        modifiedLines: modified,
        diffAlgorithm: DiffAlgorithm.parse('experimental'),
      );
      final DiffModel advanced = DiffModel.compute(
        originalLines: original,
        modifiedLines: modified,
        diffAlgorithm: DiffAlgorithm.advanced,
      );
      expect(fromInvalid.changes.length, advanced.changes.length);
      expect(fromInvalid.changes.first.innerChanges, isNotNull);
    });
  });
}
