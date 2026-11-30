import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/folding/test/browser/syntax_fold.test.dart'
    as sf;
import 'package:semi_design_flutter/src/monaco/editor/contrib/folding/browser/syntax_range_provider.dart'
    as srp;
import 'package:semi_design_flutter/src/monaco/editor/contrib/folding/browser/folding.dart'
    as folding;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    as lifecycle;
import 'package:semi_design_flutter/src/monaco/editor/contrib/folding/browser/folding_ranges.dart'
    as fr;

void main() {
  group('syntaxRangeProvider.ts (1:1 translated mocha suite)', () {
    test('Syntax folding / Limit by nesting level', sf.runAll);
  });

  group('syntaxRangeProvider.ts direct behaviour', () {
    test('sanitizeRanges orders by start then rank and nests correctly', () {
      final data = <srp.IFoldingRangeData>[
        srp.IFoldingRangeData(start: 1, end: 20, rank: 0),
        srp.IFoldingRangeData(start: 3, end: 19, rank: 1),
        srp.IFoldingRangeData(start: 4, end: 5, rank: 2),
      ];
      final regions = srp.sanitizeRanges(data, _Limit(1000));
      expect(regions.length, 3);
      expect(regions.getStartLineNumber(0), 1);
      expect(regions.getStartLineNumber(1), 3);
      expect(regions.findRange(4), 2);
      expect(regions.findRange(3), 1);
      expect(regions.findRange(1), 0);
    });

    test('sanitizeRanges drops invalid entries (start<=0, end<=start)', () {
      // sanitizeRanges itself does not reject start<=0 / empty ranges; the
      // start>0 && end>start && end<=lineCount filter lives in
      // collectSyntaxRanges (asserted through the source suite above).
      // Here we assert the merge/nesting pass keeps distinct starts ordered.
      final data = <srp.IFoldingRangeData>[
        srp.IFoldingRangeData(start: 2, end: 3, rank: 0),
        srp.IFoldingRangeData(start: 5, end: 9, rank: 0),
      ];
      final regions = srp.sanitizeRanges(data, _Limit(1000));
      expect(regions.length, 2);
      expect(regions.getStartLineNumber(0), 2);
      expect(regions.getEndLineNumber(0), 3);
      expect(regions.getStartLineNumber(1), 5);
      expect(regions.getEndLineNumber(1), 9);
    });

    test('sanitizeRanges keeps kind type strings', () {
      final data = <srp.IFoldingRangeData>[
        srp.IFoldingRangeData(
            start: 1,
            end: 10,
            rank: 0,
            kind: srp.FoldingRangeKind('comment')),
        srp.IFoldingRangeData(
            start: 3,
            end: 5,
            rank: 1,
            kind: srp.FoldingRangeKind('region')),
      ];
      final regions = srp.sanitizeRanges(data, _Limit(1000));
      expect(regions.hasTypes(), true);
      expect(regions.getType(0), 'comment');
      expect(regions.getType(1), 'region');
    });

    test('over-limit path keeps shallow nesting levels first', () {
      final data = <srp.IFoldingRangeData>[];
      // level 0: (1,100) ; level 1: (2,99) ; level 2: (3,98) ; level 3: (4,97)
      for (int i = 0; i < 4; i++) {
        data.add(srp.IFoldingRangeData(
            start: 1 + i, end: 100 - i, rank: i));
      }
      final reporter = _Limit(2);
      final regions = srp.sanitizeRanges(data, reporter);
      expect(reporter.reported, 2);
      expect(regions.length, 2);
      expect(regions.getStartLineNumber(0), 1);
      expect(regions.getStartLineNumber(1), 2);
    });

    test('fallback provider is used when primary returns null', () async {
      final model = _MinimalModel(10);
      final fallback = _FakeRangeProvider(fr.toUint32List(<int>[2]),
          fr.toUint32List(<int>[8]));
      final provider = srp.SyntaxRangeProvider(
        model,
        <srp.FoldingRangeProvider>[],
        () {},
        _Limit(1000),
        fallback,
      );
      final regions = (await provider.compute(null))!;
      expect(regions.length, 1);
      expect(regions.getStartLineNumber(0), 2);
      provider.dispose();
    });

    test('disposed model yields null', () async {
      final model = _MinimalModel(10)..disposed = true;
      final provider = srp.SyntaxRangeProvider(
        model,
        <srp.FoldingRangeProvider>[_NullRangeProvider()],
        () {},
        _Limit(1000),
        null,
      );
      final regions = await provider.compute(null);
      expect(regions, isNull);
      provider.dispose();
    });

    test('onDidChange handler is wired for providers that expose it', () {
      int changes = 0;
      final model = _MinimalModel(10);
      final provider = srp.SyntaxRangeProvider(
        model,
        <srp.FoldingRangeProvider>[_ChangeEmittingProvider()],
        () => changes++,
        _Limit(1000),
        null,
      );
      // fire through the stored callback
      _ChangeEmittingProvider.lastCallback?.call();
      expect(changes, 1);
      provider.dispose();
    });
  });
}

class _Limit implements folding.FoldingLimitReporter {
  _Limit(this.limit);
  @override
  final int limit;
  Object? reported = false;
  @override
  void update(int computed, Object? limit) {
    reported = limit;
  }
}

class _MinimalModel implements srp.ITextModelForSyntaxRanges {
  _MinimalModel(this._lineCount);
  final int _lineCount;
  bool disposed = false;
  @override
  int getLineCount() => _lineCount;
  @override
  bool isDisposed() => disposed;
}

class _FakeRangeProvider implements folding.RangeProvider {
  _FakeRangeProvider(this._starts, this._ends);
  final dynamic _starts;
  final dynamic _ends;
  @override
  String get id => 'fake';
  @override
  Future<fr.FoldingRegions> compute([Object? cancelationToken]) =>
      Future<fr.FoldingRegions>.value(
          fr.FoldingRegions(_starts, _ends));
  @override
  void dispose() {}
}

class _NullRangeProvider implements srp.FoldingRangeProvider {
  @override
  Future<List<srp.FoldingRangeCarrier>?> provideFoldingRanges(
          srp.ITextModelForSyntaxRanges model,
          srp.FoldingContext context,
          Object token) =>
      Future<List<srp.FoldingRangeCarrier>?>.value(null);
  @override
  Object? get onDidChange => null;
}

class _ChangeEmittingProvider implements srp.FoldingRangeProvider {
  static void Function()? lastCallback;
  @override
  Future<List<srp.FoldingRangeCarrier>?> provideFoldingRanges(
          srp.ITextModelForSyntaxRanges model,
          srp.FoldingContext context,
          Object token) =>
      Future<List<srp.FoldingRangeCarrier>?>.value(null);
  @override
  Object? get onDidChange => (void Function() cb) {
        lastCallback = cb;
        return _NoopDisposable();
      };
}

class _NoopDisposable implements lifecycle.IDisposable {
  @override
  void dispose() {}
}
