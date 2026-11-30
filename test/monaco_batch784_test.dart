// Replay test for batch784: stickyScrollProvider.ts.
// Feeds the recorded TS truth into the Dart port with an equivalent headless
// environment and asserts exact payload equality.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/uri.dart'
    show URI;
import 'package:semi_design_flutter/src/monaco/editor/contrib/sticky_scroll/browser/sticky_scroll_element.dart'
    as el;
import 'package:semi_design_flutter/src/monaco/editor/contrib/sticky_scroll/browser/sticky_scroll_provider.dart'
    as sut;

class _HiddenRange {
  _HiddenRange(this.startLineNumber, this.endLineNumber);
  final int startLineNumber;
  final int endLineNumber;
}

class _Env {
  _Env();
  final List<Object?> journal = <Object?>[];
  List<_HiddenRange>? hiddenRanges;

  el.StickyElement makeTreeRoot() {
    final el.StickyElement function1 =
        el.StickyElement(el.StickyRange(10, 11), <el.StickyElement>[], null);
    final el.StickyElement functionOfClass = el.StickyElement(
        el.StickyRange(9, 12), <el.StickyElement>[function1], null);
    final el.StickyElement testClass = el.StickyElement(
        el.StickyRange(7, 12), <el.StickyElement>[functionOfClass], null);
    final el.StickyElement foo =
        el.StickyElement(el.StickyRange(1, 3), <el.StickyElement>[], null);
    final el.StickyElement bar =
        el.StickyElement(el.StickyRange(13, 14), <el.StickyElement>[], null);
    return el.StickyElement(
        null, <el.StickyElement>[foo, testClass, bar], null);
  }

  sut.StickyScrollProviderEnvironment build() =>
      sut.StickyScrollProviderEnvironment(
        register: (Object d) => d,
        newScheduler: (void Function() cb, int delay) => Object(),
        schedule: (Object s) {
          journal.add(<Object?>['schedule']);
        },
        newDisposableStore: () => Object(),
        storeClear: (Object store) {
          journal.add(<Object?>['storeClear']);
        },
        storeAdd: (Object store, Object d) => d,
        onDidChangeConfiguration:
            (Object editor, void Function(Object event) h) => Object(),
        eventHasChanged: (Object event, Object option) => false,
        getOption: (Object editor, Object option) => Object(),
        optionEnabled: (Object option) => true,
        onDidChangeModel: (Object editor, void Function() h) => Object(),
        onDidChangeHiddenAreas: (Object editor, void Function() h) => Object(),
        onDidChangeModelContent: (Object editor, void Function() h) => Object(),
        onDidChangeSymbols: (Object service, void Function() h) => Object(),
        toDisposable: (void Function() fn) => Object(),
        fire: (Object emitter) {
          journal.add(<Object?>['fire']);
        },
        newEmitter: () => Object(),
        dispose: (Object d) {},
        disposeTokenSource: (Object s, bool cancel) {
          journal.add(<Object?>['ctsDispose']);
        },
        newTokenSource: () => Object(),
        tokenIsCancelled: (Object token) => false,
        hasModel: (Object editor) => true,
        getModel: (Object editor) => Object(),
        newModelProvider: (Object editor, void Function() onDidUpdate,
                Object langConfig, Object langFeatures) =>
            Object(),
        modelProviderUpdate: (Object provider, Object token) async {
          // The model is set by the test after provider construction.
          return _model!;
        },
        modelVersion: (Object model) => (model as el.StickyModel).version,
        modelElement: (Object model) => (model as el.StickyModel).element,
        isTooLarge: (Object model) => false,
        getLineHeight: (Object editor, Object position) => 19,
        newPosition: (int line, int col) => <int>[line, col],
        newRange: (int sl, int sc, int el, int ec) => <int>[sl, sc, el, ec],
        isValidRange: (Object model, Object range) => true,
        getHiddenAreas: (Object editor) => hiddenRanges,
        hiddenStart: (Object r) => (r as _HiddenRange).startLineNumber,
        hiddenEnd: (Object r) => (r as _HiddenRange).endLineNumber,
      );

  el.StickyModel? _model;
}

Object? _normalize(Object? v) {
  if (v == null) return null;
  if (v is String || v is num || v is bool) return v;
  if (v is List) return v.map((Object? x) => _normalize(x)).toList();
  if (v is Map<String, Object?>) {
    return v.map((String k, Object? value) =>
        MapEntry<String, Object?>(k, _normalize(value)));
  }
  if (v is sut.StickyLineCandidate) {
    return <String, Object?>{
      'startLineNumber': v.startLineNumber,
      'endLineNumber': v.endLineNumber,
      'top': v.top,
      'height': v.height,
    };
  }
  return v.toString();
}

void main() {
  final Map<String, Object?> truthDoc = jsonDecode(
      File('tool/ts2dart/batch784_truth.json').readAsStringSync())
      as Map<String, Object?>;
  final Map<String, Map<String, Object?>> expected =
      <String, Map<String, Object?>>{};
  for (final Object? raw in truthDoc['cases'] as List<Object?>) {
    final List<Object?> pair = raw as List<Object?>;
    expected[pair[0] as String] = pair[1] as Map<String, Object?>;
  }

  group('batch784 replay', () {
    // Helper: construct provider with a fresh env and a model, await update.
    Future<Map<String, Object?>> replay(
      String name,
      Future<Object?> Function(_Env env, sut.StickyLineCandidateProvider p) fn,
    ) async {
      final _Env e = _Env();
      e._model = el.StickyModel(URI.parse('inmemory://test'), 1, e.makeTreeRoot(), 'outline');
      final sut.StickyScrollProviderEnvironment env = e.build();
      sut.stickyScrollProviderEnvironment = env;
      final sut.StickyLineCandidateProvider p =
          sut.StickyLineCandidateProvider(Object(), Object(), Object(), env);
      await p.update();
      e.journal.clear();
      final Object? value = await fn(e, p);
      return <String, Object?>{
        'journal': e.journal,
        'result': _normalize(value),
      };
    }

    test('range_1_4', () async {
      final Map<String, Object?> actual = await replay('range_1_4',
          (_Env e, sut.StickyLineCandidateProvider p) async =>
              p.getCandidateStickyLinesIntersecting(el.StickyRange(1, 4)));
      expect(actual, expected['range_1_4']);
    });

    test('range_8_10', () async {
      final Map<String, Object?> actual = await replay('range_8_10',
          (_Env e, sut.StickyLineCandidateProvider p) async =>
              p.getCandidateStickyLinesIntersecting(el.StickyRange(8, 10)));
      expect(actual, expected['range_8_10']);
    });

    test('range_10_13', () async {
      final Map<String, Object?> actual = await replay('range_10_13',
          (_Env e, sut.StickyLineCandidateProvider p) async =>
              p.getCandidateStickyLinesIntersecting(el.StickyRange(10, 13)));
      expect(actual, expected['range_10_13']);
    });

    test('range_empty', () async {
      final Map<String, Object?> actual = await replay('range_empty',
          (_Env e, sut.StickyLineCandidateProvider p) async =>
              p.getCandidateStickyLinesIntersecting(el.StickyRange(20, 25)));
      expect(actual, expected['range_empty']);
    });

    test('hidden_ranges', () async {
      final Map<String, Object?> actual = await replay('hidden_ranges',
          (_Env e, sut.StickyLineCandidateProvider p) async {
        e.hiddenRanges = <_HiddenRange>[
          _HiddenRange(7, 11),
        ];
        return p.getCandidateStickyLinesIntersecting(el.StickyRange(8, 10));
      });
      expect(actual, expected['hidden_ranges']);
    });

    test('updateIndex_cases', () async {
      final Map<String, Object?> actual = await replay('updateIndex_cases',
          (_Env e, sut.StickyLineCandidateProvider p) async =>
              <String, Object?>{
                'minus1': p.updateIndex(-1),
                'minus2': p.updateIndex(-2),
                'minus5': p.updateIndex(-5),
                'zero': p.updateIndex(0),
                'three': p.updateIndex(3),
              });
      expect(actual, expected['updateIndex_cases']);
    });
  });
}
