// Replay test for batch787: viewModelDecorations.test.ts (test-file port).
// Translates the 3 official cases with headless fakes; asserts the recorded
// fingerprint matches the TS truth generated from the real test body.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/browser/view_model/view_model_decorations.test.dart'
    as t;

void main() {
  final Map<String, Object?> truthDoc = jsonDecode(
      File('tool/ts2dart/batch787_truth.json').readAsStringSync())
      as Map<String, Object?>;
  final Map<String, Map<String, Object?>> expected =
      <String, Map<String, Object?>>{};
  for (final Object? raw in truthDoc['cases'] as List<Object?>) {
    final List<Object?> pair = raw as List<Object?>;
    expected[pair[0] as String] = pair[1] as Map<String, Object?>;
  }

  Object? norm(Object? v) {
    if (v == null) return null;
    if (v is String || v is num || v is bool) return v;
    if (v is List) return v.map((Object? e) => norm(e)).toList();
    if (v is Map<String, Object?>) {
      return v.map((String k, Object? value) => MapEntry<String, Object?>(k, norm(value)));
    }
    return v.toString();
  }

  Map<String, Object?> payload(t.ViewModelDecorationsTestEnv env) =>
      <String, Object?>{
        'journal': <Object?>[],
        'result': norm(<String, Object?>{
          'text': env.text,
          'opts': env.opts,
          'decorations': env.decorations,
          'lineContents': env.lineContents,
          'queries': <String, Object?>{
            'viewport': env.queryViewport,
            'renderLines': env.queryRenderLines,
          },
        }),
      };

  // createOpts(id) helper from the TS test body.
  t.DecorationOptions createOpts(String id) => t.DecorationOptions(
        description: 'test',
        className: id,
        inlineClassName: 'i-$id',
        beforeContentClassName: 'b-$id',
        afterContentClassName: 'a-$id',
      );

  t.RangeCarrier range(int sl, int sc, int el, int ec) =>
      t.RangeCarrier(sl, sc, el, ec);

  group('batch787 replay', () {
    test('getDecorationsViewportData', () {
      final t.ViewModelDecorationsTestEnv env = t.ViewModelDecorationsTestEnv();
      final List<String> text = <String>[
        'hello world, this is a buffer that will be wrapped',
      ];
      final Map<String, Object?> opts = <String, Object?>{
        'wordWrap': 'wordWrapColumn',
        'wordWrapColumn': 13,
      };
      env.testViewModel(text, opts, (Object vm, Object model, Object config) {
        final dynamic viewModel = vm;
        // 5 line-content assertions from the TS body.
        env.strictEqual(viewModel.getLineContent(1), 'hello world, ');
        env.strictEqual(viewModel.getLineContent(2), 'this is a ');
        env.strictEqual(viewModel.getLineContent(3), 'buffer that ');
        env.strictEqual(viewModel.getLineContent(4), 'will be ');
        env.strictEqual(viewModel.getLineContent(5), 'wrapped');

        (model as dynamic).changeDecorations((Object accessor) {
          final dynamic a = accessor;
          a.addDecoration(range(1, 2, 1, 3), createOpts('dec1'));
          a.addDecoration(range(1, 2, 1, 14), createOpts('dec2'));
          a.addDecoration(range(1, 2, 1, 15), createOpts('dec3'));
          a.addDecoration(range(1, 2, 1, 36), createOpts('dec4'));
          a.addDecoration(range(1, 2, 1, 51), createOpts('dec5'));
          a.addDecoration(range(1, 14, 1, 14), createOpts('dec6'));
          a.addDecoration(range(1, 14, 1, 16), createOpts('dec7'));
          a.addDecoration(range(1, 14, 1, 36), createOpts('dec8'));
          a.addDecoration(range(1, 14, 1, 51), createOpts('dec9'));
          a.addDecoration(range(1, 16, 1, 18), createOpts('dec10'));
          a.addDecoration(range(1, 16, 1, 36), createOpts('dec11'));
          a.addDecoration(range(1, 16, 1, 51), createOpts('dec12'));
          a.addDecoration(range(1, 36, 1, 36), createOpts('dec13'));
          a.addDecoration(range(1, 36, 1, 51), createOpts('dec14'));
          a.addDecoration(range(1, 40, 1, 51), createOpts('dec15'));
        });

        final List<Object?> actualDecorations =
            (viewModel.getDecorationsInViewport(range(2, viewModel.getLineMinColumn(2), 3, viewModel.getLineMaxColumn(3))) as List<dynamic>)
                .map((dynamic d) => (d as t.ViewModelDecoration).options.className)
                .where((Object? c) => c != null && (c as String).isNotEmpty)
                .toList();
        env.deepStrictEqual(actualDecorations, <String>[
          'dec1', 'dec2', 'dec3', 'dec4', 'dec5', 'dec6', 'dec7', 'dec8',
          'dec9', 'dec10', 'dec11', 'dec12', 'dec13', 'dec14',
        ]);

        // Three inline-decoration queries from the TS test body:
        // view line 1 (1,1 -> 2,11), lines 2 and 3 (2,1 -> 3,13).
        env.deepStrictEqual(
          (viewModel.getViewportViewLineRenderingData(
                    range(1, viewModel.getLineMinColumn(1), 2,
                        viewModel.getLineMaxColumn(2)),
                    1,
                  ) as Map<String, Object?>)['inlineDecorations'],
          <Object?>[],
        );
        env.deepStrictEqual(
          (viewModel.getViewportViewLineRenderingData(
                    range(2, viewModel.getLineMinColumn(2), 3,
                        viewModel.getLineMaxColumn(3)),
                    2,
                  ) as Map<String, Object?>)['inlineDecorations'],
          <Object?>[],
        );
        env.deepStrictEqual(
          (viewModel.getViewportViewLineRenderingData(
                    range(2, viewModel.getLineMinColumn(2), 3,
                        viewModel.getLineMaxColumn(3)),
                    3,
                  ) as Map<String, Object?>)['inlineDecorations'],
          <Object?>[],
        );
      });
      expect(payload(env), expected['getDecorationsViewportData']);
    });

    test('issue #17208: Problem scrolling in 1.8.0', () {
      final t.ViewModelDecorationsTestEnv env = t.ViewModelDecorationsTestEnv();
      final List<String> text = <String>[
        'hello world, this is a buffer that will be wrapped',
      ];
      final Map<String, Object?> opts = <String, Object?>{
        'wordWrap': 'wordWrapColumn',
        'wordWrapColumn': 13,
      };
      env.testViewModel(text, opts, (Object vm, Object model, Object config) {
        final dynamic viewModel = vm;
        env.strictEqual(viewModel.getLineContent(1), 'hello world, ');
        env.strictEqual(viewModel.getLineContent(2), 'this is a ');
        env.strictEqual(viewModel.getLineContent(3), 'buffer that ');
        env.strictEqual(viewModel.getLineContent(4), 'will be ');
        env.strictEqual(viewModel.getLineContent(5), 'wrapped');
        (model as dynamic).changeDecorations((Object accessor) {
          (accessor as dynamic).addDecoration(
            range(1, 50, 1, 51),
            t.DecorationOptions(description: 'test', beforeContentClassName: 'dec1'),
          );
        });
        final List<Object?> decorations =
            (viewModel.getDecorationsInViewport(range(2, viewModel.getLineMinColumn(2), 3, viewModel.getLineMaxColumn(3))) as List<dynamic>)
                .where((dynamic d) => (d as t.ViewModelDecoration).options.beforeContentClassName != null)
                .toList();
        env.deepStrictEqual(decorations, <Object?>[]);
        env.deepStrictEqual(
          (viewModel.getViewportViewLineRenderingData(
                    range(2, viewModel.getLineMinColumn(2), 3, viewModel.getLineMaxColumn(3)),
                    2,
                  ) as Map<String, Object?>)['inlineDecorations'],
          <Object?>[],
        );
        env.deepStrictEqual(
          (viewModel.getViewportViewLineRenderingData(
                    range(2, viewModel.getLineMinColumn(2), 3, viewModel.getLineMaxColumn(3)),
                    3,
                  ) as Map<String, Object?>)['inlineDecorations'],
          <Object?>[],
        );
      });
      expect(payload(env), expected['issue #17208: Problem scrolling in 1.8.0']);
    });

    test('issue #37401: Allow both before and after decorations on empty line', () {
      final t.ViewModelDecorationsTestEnv env = t.ViewModelDecorationsTestEnv();
      env.testViewModel(<String>[''], <String, Object?>{},
          (Object vm, Object model, Object config) {
        final dynamic viewModel = vm;
        (model as dynamic).changeDecorations((Object accessor) {
          (accessor as dynamic).addDecoration(
            range(1, 1, 1, 1),
            t.DecorationOptions(
              description: 'test',
              beforeContentClassName: 'before1',
              afterContentClassName: 'after1',
            ),
          );
        });
        env.deepStrictEqual(
          (viewModel.getViewportViewLineRenderingData(range(1, 1, 1, 1), 1)
              as Map<String, Object?>)['inlineDecorations'],
          <Object?>[],
        );
      });
      expect(payload(env),
          expected['issue #37401: Allow both before and after decorations on empty line']);
    });
  });
}
