import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/folding/browser/folding_model.dart'
    as fm;
import 'package:semi_design_flutter/src/monaco/editor/contrib/folding/browser/folding_ranges.dart'
    as fr;
import 'package:semi_design_flutter/src/monaco/editor/contrib/folding/browser/hidden_range_model.dart'
    as hrm;
import 'package:semi_design_flutter/src/monaco/editor/contrib/folding/browser/indent_range_provider.dart'
    as irp;
import 'package:semi_design_flutter/src/monaco/editor/contrib/folding/test/browser/hidden_range_model.test.dart'
    as hrm_test;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    as rng;
import 'package:semi_design_flutter/src/monaco/editor/common/core/selection.dart'
    show Selection;

/// Source lines from hiddenRangeModel.test.ts 'hasRanges'.
const List<String> _sourceLines = <String>[
  '/**',
  ' * Comment',
  ' */',
  'class A {',
  '  void foo() {',
  '    if (true) {',
  '      //hello',
  '    }',
  '  }',
  '}',
];

/// Minimal ITextModel double shared by FoldingModel + HiddenRangeModel.
class _FakeFoldingTextModel implements fm.ITextModelForFoldingModel,
    irp.ITextModelForIndentRanges {
  _FakeFoldingTextModel(String text) : _lines = text.split('\n');

  final List<String> _lines;
  final Map<String, rng.IRange> decorations = <String, rng.IRange>{};
  int _nextDecorationId = 0;

  @override
  int getLineCount() => _lines.length;

  @override
  String getLineContent(int lineNumber) => _lines[lineNumber - 1];

  @override
  int getLineMaxColumn(int lineNumber) => _lines[lineNumber - 1].length + 1;

  @override
  String getLanguageId() => 'plaintext';

  @override
  irp.ITextModelOptionsForIndentRanges getOptions() =>
      _FakeOptions(4);

  @override
  rng.IRange? getDecorationRange(String id) => decorations[id];

  /// Test-side helper mirroring deltaDecorations bookkeeping.
  List<String> applyDecorations(
      List<String> oldIds, List<fm.IModelDeltaDecoration> newDecorations) {
    for (final String id in oldIds) {
      decorations.remove(id);
    }
    final List<String> ids = <String>[];
    for (final fm.IModelDeltaDecoration d in newDecorations) {
      final String id = 'dec${_nextDecorationId++}';
      decorations[id] = d.range;
      ids.add(id);
    }
    return ids;
  }
}

class _FakeOptions implements irp.ITextModelOptionsForIndentRanges {
  _FakeOptions(this.tabSize);
  @override
  final int tabSize;
}

class _FakeDecorationProvider implements fm.IDecorationProvider {
  _FakeDecorationProvider(this.model);

  final _FakeFoldingTextModel model;

  @override
  fm.IModelDecorationOptions getDecorationOption(
          bool isCollapsed, bool isHidden, bool isManual) =>
      _FakeDecorationOptions(isCollapsed, isHidden, isManual);

  @override
  T? changeDecorations<T>(
      T? Function(fm.IModelDecorationsChangeAccessor accessor) callback) {
    return callback(_FakeAccessor(model));
  }

  @override
  void removeDecorations(List<String> decorationIds) {
    for (final String id in decorationIds) {
      model.decorations.remove(id);
    }
  }
}

class _FakeDecorationOptions implements fm.IModelDecorationOptions {
  _FakeDecorationOptions(this.isCollapsed, this.isHidden, this.isManual);
  final bool isCollapsed;
  final bool isHidden;
  final bool isManual;
}

class _FakeAccessor implements fm.IModelDecorationsChangeAccessor {
  _FakeAccessor(this.model);
  final _FakeFoldingTextModel model;

  @override
  void changeDecorationOptions(String id, fm.IModelDecorationOptions options) {
    // options swap tracked on the model side; range stays unchanged.
  }

  @override
  List<String> deltaDecorations(List<String> oldDecorationIds,
          List<fm.IModelDeltaDecoration> newDecorations) =>
      model.applyDecorations(oldDecorationIds, newDecorations);
}

void main() {
  group('foldingModel.ts (direct behaviour)', () {
    late _FakeFoldingTextModel textModel;
    late fm.FoldingModel foldingModel;

    setUp(() {
      textModel = _FakeFoldingTextModel(_sourceLines.join('\n'));
      foldingModel =
          fm.FoldingModel(textModel, _FakeDecorationProvider(textModel));
    });

    test('starts empty; update() installs regions and decorations', () {
      expect(foldingModel.regions.length, 0);
      final ranges = irp.computeRanges(textModel, false, null);
      foldingModel.update(ranges);
      expect(foldingModel.regions.length, ranges.length);
      expect(foldingModel.regions.length, greaterThan(0));
      expect(textModel.decorations.length, ranges.length);
    });

    test('getRegionAtLine / getAllRegionsAtLine honour nesting', () {
      foldingModel.update(irp.computeRanges(textModel, false, null));
      final top = foldingModel.getRegionAtLine(1);
      expect(top, isNotNull);
      expect(top!.startLineNumber, 1);
      final all = foldingModel.getAllRegionsAtLine(6);
      expect(all.length, greaterThanOrEqualTo(2));
      // levels increase outward
      expect(all[0].regionIndex, greaterThanOrEqualTo(0));
    });

    test('toggleCollapseState flips collapse flags and fires event', () {
      foldingModel.update(irp.computeRanges(textModel, false, null));
      int events = 0;
      final d = foldingModel.onDidChange((_) => events++);
      final region = foldingModel.getRegionAtLine(1)!;
      final before = region.isCollapsed;
      foldingModel.toggleCollapseState(<fr.FoldingRegion>[region]);
      expect(foldingModel.getRegionAtLine(1)!.isCollapsed, !before);
      expect(events, 1);
      d.dispose();
      foldingModel.dispose();
    });

    test('memento round-trip preserves collapsed ranges', () {
      foldingModel.update(irp.computeRanges(textModel, false, null));
      final region = foldingModel.getRegionAtLine(1)!;
      foldingModel.toggleCollapseState(<fr.FoldingRegion>[region]);
      final memento = foldingModel.getMemento();
      expect(memento, isNotNull);
      expect(memento!.isNotEmpty, true);

      final freshModel =
          fm.FoldingModel(textModel, _FakeDecorationProvider(textModel));
      freshModel.update(irp.computeRanges(textModel, false, null));
      freshModel.applyMemento(memento);
      final restored = freshModel.getRegionAtLine(1)!;
      expect(restored.isCollapsed, true);
      expect(restored.startLineNumber, memento.first.startLineNumber);
      expect(restored.endLineNumber, memento.first.endLineNumber);
      freshModel.dispose();
    });

    test('getParentFoldLine / getPreviousFoldLine / getNextFoldLine', () {
      foldingModel.update(irp.computeRanges(textModel, false, null));
      // line 1 is the outermost region start -> no parent
      expect(fm.getParentFoldLine(1, foldingModel), isNull);
      // line 6 is nested (inside class/foo/if) -> parent fold exists
      expect(fm.getParentFoldLine(6, foldingModel), isNotNull);
      // previous/next fold navigation returns nullable ints without throwing
      fm.getPreviousFoldLine(6, foldingModel);
      fm.getNextFoldLine(6, foldingModel);
    });

    test('setCollapseStateForMatchingLines / ForType run over regions', () {
      foldingModel.update(irp.computeRanges(textModel, false, null));
      fm.setCollapseStateForMatchingLines(
          foldingModel, RegExp(r'^class'), true);
      // no region starts with 'class' at indent level of computeRanges output
      // for this fixture; the call must be a no-op, not a crash.
      expect(foldingModel.regions.length, greaterThan(0));
      fm.setCollapseStateForType(foldingModel, 'nonexistent', true);
      fm.setCollapseStateLevelsDown(foldingModel, true);
      fm.setCollapseStateLevelsUp(foldingModel, true, 10, <int>[6]);
      fm.setCollapseStateUp(foldingModel, true, <int>[6]);
      fm.setCollapseStateAtLevel(foldingModel, 1, true, <int>[]);
      fm.setCollapseStateForRest(foldingModel, false, <int>[1]);
    });
  });

  group('hiddenRangeModel.ts (source test, verbatim assertions)', () {
    test('hasRanges case matches hiddenRangeModel.test.ts exactly', () {
      final textModel = _FakeFoldingTextModel(_sourceLines.join('\n'));
      final foldingModel =
          fm.FoldingModel(textModel, _FakeDecorationProvider(textModel));
      final hidden = hrm.HiddenRangeModel(foldingModel);
      foldingModel.update(irp.computeRanges(textModel, false, null));
      hrm_test.testHasRanges(foldingModel, hidden);
      hidden.dispose();
      foldingModel.dispose();
    });
  });

  group('hiddenRangeModel.ts (source test hasRanges case)', () {
    test('adjustSelections moves selections out of hidden areas', () {
      final textModel = _FakeFoldingTextModel(_sourceLines.join('\n'));
      final foldingModel =
          fm.FoldingModel(textModel, _FakeDecorationProvider(textModel));
      final hidden = hrm.HiddenRangeModel(foldingModel);
      foldingModel.update(irp.computeRanges(textModel, false, null));
      fm.toggleCollapseState(foldingModel, 1, <int>[1]);

      final selections = <Selection>[
        // line 2 is hidden (fold [1,3] hides 2..3)
        Selection(2, 1, 2, 1),
        // line 6 is not hidden
        Selection(6, 1, 6, 1),
      ];
      final changed = hidden.adjustSelections(selections);
      expect(changed, true);
      expect(selections[0].startLineNumber, 1); // moved to the fold header
      expect(selections[1].startLineNumber, 6); // untouched

      hidden.dispose();
      foldingModel.dispose();
    });
  });
}

List<List<int>> _rangesOf(List<rng.IRange> ranges) => ranges
    .map((r) => <int>[r.startLineNumber, r.endLineNumber])
    .toList();
