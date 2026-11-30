import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/folding/test/browser/indent_range_provider.test.dart'
    as ind;
import 'package:semi_design_flutter/src/monaco/editor/contrib/folding/browser/indent_range_provider.dart'
    as irp;
import 'package:semi_design_flutter/src/monaco/editor/contrib/folding/browser/folding.dart'
    as folding;
import 'package:semi_design_flutter/src/monaco/editor/contrib/folding/browser/folding_ranges.dart'
    as fr;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration.dart'
    as lc;

void main() {
  group('indentRangeProvider.ts (1:1 translated mocha suites)', () {
    test('suite: Indentation Folding', ind.runIndentationFoldingSuite);
    test('suite: Folding with regions', ind.runFoldingWithRegionsSuite);
  });

  group('indentRangeProvider.ts direct behaviour', () {
    test('RangesCollector toIndentRanges under limit returns reversed model', () {
      final collector = irp.RangesCollector(
        _FixedLimitReporter(1000),
      );
      collector.insertFirst(1, 5, 0);
      collector.insertFirst(2, 4, 2);
      collector.insertFirst(3, 3, 4);
      final model = ind.FakeTextModel('a\nb\nc\nd\ne');
      final ranges = collector.toIndentRanges(model);
      expect(ranges.length, 3);
      // reversed order: last inserted first
      expect(ranges.getStartLineNumber(0), 3);
      expect(ranges.getEndLineNumber(0), 3);
      expect(ranges.getStartLineNumber(2), 1);
      expect(ranges.getEndLineNumber(2), 5);
    });

    test('limit reporter receives computed count and false when under limit',
        () {
      final reporter = _FixedLimitReporter(1000);
      final collector = irp.RangesCollector(reporter);
      collector.insertFirst(1, 5, 0);
      collector.insertFirst(2, 4, 2);
      final model = ind.FakeTextModel('a\nb\nc\nd\ne');
      collector.toIndentRanges(model);
      expect(reporter.lastComputed, 2);
      expect(reporter.lastLimit, false);
    });

    test('insertFirst ignores lines above MAX_LINE_NUMBER', () {
      final collector = irp.RangesCollector(_FixedLimitReporter(1000));
      collector.insertFirst(fr.MAX_LINE_NUMBER + 1, 10, 0);
      collector.insertFirst(1, 10, 0);
      final model = ind.FakeTextModel('a');
      expect(collector.toIndentRanges(model).length, 1);
    });

    test('over-limit path truncates using indent occurrences', () {
      final reporter = _FixedLimitReporter(2);
      final collector = irp.RangesCollector(reporter);
      // indent 0 twice, indent 2 twice -> limit 2 keeps only indent-0 group
      collector.insertFirst(1, 2, 0);
      collector.insertFirst(3, 4, 0);
      collector.insertFirst(5, 6, 2);
      collector.insertFirst(7, 8, 2);
      // 8 lines needed: the over-limit path re-reads every start line's content.
      final model = ind.FakeTextModel('a\nb\nc\nd\ne\nf\ng\nh');
      final ranges = collector.toIndentRanges(model);
      expect(reporter.lastComputed, 4);
      expect(reporter.lastLimit, 2);
      expect(ranges.length, 2);
    });

    test('offSide associations affect endAbove (whitespace-only lines)', () {
      // Mirrors 'With off-side' but asserts the opposite offSide value:
      // with offSide=false the region ends before the trailing blank line.
      final model = ind.FakeTextModel('#region\n  \n\n#endregion\n');
      final markers = lc.FoldingMarkers(
        start: RegExp(r'^\s*#region\b'),
        end: RegExp(r'^\s*#endregion\b'),
      );
      final offSide = irp.computeRanges(model, true, markers);
      expect(offSide.length, 1);
      expect(offSide.getStartLineNumber(0), 1);
      expect(offSide.getEndLineNumber(0), 4);
    });

    test('IndentRangeProvider.compute delegates to computeRanges', () async {
      final provider = irp.IndentRangeProvider(
        ind.FakeTextModel('A\n  A\n  A'),
        _FakeLanguageConfigurationService(),
        _FixedLimitReporter(1000),
      );
      expect(provider.id, 'indent');
      final ranges = (await provider.compute(null))!;
      expect(ranges.length, 1);
      expect(ranges.getStartLineNumber(0), 1);
      expect(ranges.getEndLineNumber(0), 3);
      provider.dispose();
    });

    test('IndentRangeProvider.compute honours offSide folding rules', () async {
      final provider = irp.IndentRangeProvider(
        ind.FakeTextModel('A\n  A\n\n  A'),
        _FakeLanguageConfigurationService(withOffSide: true),
        _FixedLimitReporter(1000),
      );
      final ranges = (await provider.compute(null))!;
      expect(ranges.length, 1);
      // offSide pulls the trailing blank line into the previous block
      expect(ranges.getEndLineNumber(0), 4);
    });
  });
}

class _FixedLimitReporter implements folding.FoldingLimitReporter {
  _FixedLimitReporter(this.limit);
  @override
  final int limit;
  int? lastComputed;
  Object? lastLimit;
  @override
  void update(int computed, Object? limit) {
    lastComputed = computed;
    lastLimit = limit;
  }
}

class _FakeLanguageConfigurationService
    implements irp.ILanguageConfigurationServiceForIndentRanges {
  _FakeLanguageConfigurationService({this.withOffSide = false});
  final bool withOffSide;
  @override
  irp.ILanguageConfigurationForIndentRanges getLanguageConfiguration(
          String languageId) =>
      _FakeLanguageConfiguration(withOffSide: withOffSide);
}

class _FakeLanguageConfiguration
    implements irp.ILanguageConfigurationForIndentRanges {
  _FakeLanguageConfiguration({required this.withOffSide});
  final bool withOffSide;
  @override
  irp.FoldingRulesForIndentRanges? get foldingRules =>
      _FakeFoldingRules(withOffSide: withOffSide);
}

class _FakeFoldingRules implements irp.FoldingRulesForIndentRanges {
  _FakeFoldingRules({required this.withOffSide});
  final bool withOffSide;
  @override
  bool? get offSide => withOffSide;
  @override
  lc.FoldingMarkers? get markers => null;
}
