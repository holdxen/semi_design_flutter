// Folding ranges from language feature providers, derived from upstream
// `src/vs/editor/contrib/folding/browser/folding.ts`
// (`FoldingController.getRangeProvider`, `onDidChangeModelContent`,
// `onFoldingStrategyChanged`, `SyntaxRangeProvider`, `RangesCollector`).
//
// When a host supplies a `FoldingRangeService` and no explicit `foldingRegions`
// list, the registered providers own the fold model (the `IndentRangeProvider`
// fallback used when none matches is covered by `folding_strategy_test.dart`).
// These tests pin that wiring: discovery, refresh on content/language/provider
// changes, stale-result guarding, the `foldingMaximumRegions` nesting-level
// truncation and the collapsed-state merge rules of `FoldingModel.update` /
// `FoldingRegions.sanitizeAndMerge`.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, height: 240, child: child),
    ),
  ),
);

int _rowCount(WidgetTester tester) =>
    tester.widgetList(find.byType(EditorLineWidget)).length;

Finder _foldToggle(int startLine) =>
    find.byKey(ValueKey<String>('monaco-fold-toggle-$startLine'));

/// A provider with a mutable range list, so a test can change the answer
/// between refreshes the way a language server does.
class _MutableFoldingProvider implements FoldingRangeProvider {
  _MutableFoldingProvider(this.ranges);

  List<MonacoFoldingRange> ranges;
  int calls = 0;

  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    if (token.isCancelled) return null;
    return ranges;
  }
}

/// A provider whose answers a test completes by hand, to exercise the request
/// guard while a newer query is in flight.
class _PendingFoldingProvider implements FoldingRangeProvider {
  final List<Completer<List<MonacoFoldingRange>?>> pending =
      <Completer<List<MonacoFoldingRange>?>>[];

  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) {
    final Completer<List<MonacoFoldingRange>?> completer =
        Completer<List<MonacoFoldingRange>?>();
    pending.add(completer);
    return completer.future;
  }
}

/// A provider that folds every second line of the current document, so a
/// content edit changes its answer without the test touching the provider.
class _EvenLinesFoldingProvider implements FoldingRangeProvider {
  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) async {
    final int lineCount = model.getLineCount();
    return <MonacoFoldingRange>[
      for (int line = 1; line + 1 <= lineCount; line += 2)
        MonacoFoldingRange(startLine: line, endLine: line + 1),
    ];
  }
}

class _Harness {
  _Harness(
    this.tester, {
    String text = 'a\nb\nc\nd\ne\nf',
    String languageId = 'plaintext',
    MonacoEditorOptions? options,
  }) : controller = MonacoEditorController(
         text: text,
         languageId: languageId,
         options: options,
       ),
       service = FoldingRangeService() {
    addTearDown(controller.dispose);
  }

  final WidgetTester tester;
  final MonacoEditorController controller;
  final FoldingRangeService service;

  Future<void> pump({List<FoldingRegion>? foldingRegions}) async {
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          foldingRangeService: service,
          foldingRegions: foldingRegions,
        ),
      ),
    );
    await _settle(tester);
  }
}

/// Runs the port's zero-delay folding refresh plus the provider's async
/// completion (the upstream delayer would fire on this same turn).
Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 1));
  await tester.pump();
}

void main() {
  testWidgets('provider ranges drive the gutter without an explicit list', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(tester);
    final _MutableFoldingProvider provider = _MutableFoldingProvider(
      <MonacoFoldingRange>[
        MonacoFoldingRange(startLine: 1, endLine: 4),
        MonacoFoldingRange(startLine: 5, endLine: 6),
      ],
    );
    harness.service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    await harness.pump();

    expect(provider.calls, 1, reason: 'mounting queries the provider once');
    expect(_foldToggle(1), findsOneWidget);
    expect(_foldToggle(5), findsOneWidget);
    expect(_rowCount(tester), 6);

    expect(harness.controller.executeCommand('editor.foldAll'), isTrue);
    await tester.pump();
    expect(_rowCount(tester), 2, reason: 'fold heads 1 and 5 remain');
  });

  testWidgets('an explicit foldingRegions list wins over the providers', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(tester);
    final _MutableFoldingProvider provider = _MutableFoldingProvider(
      <MonacoFoldingRange>[MonacoFoldingRange(startLine: 3, endLine: 5)],
    );
    harness.service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    await harness.pump(
      foldingRegions: const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 2),
      ],
    );

    expect(
      provider.calls,
      0,
      reason:
          'upstream `restoreViewState`/explicit host model: providers are not '
          'consulted when the host owns the folding model',
    );
    expect(_foldToggle(1), findsOneWidget);
    expect(_foldToggle(3), findsNothing);
  });

  testWidgets('a provider registered after mount refreshes the model', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(tester);
    await harness.pump();
    expect(find.byKey(const ValueKey<String>('monaco-fold-toggle-1')), findsNothing);

    harness.service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _MutableFoldingProvider(<MonacoFoldingRange>[
        MonacoFoldingRange(startLine: 1, endLine: 2),
      ]),
    );
    await _settle(tester);

    expect(_foldToggle(1), findsOneWidget);
  });

  testWidgets('content changes re-query the provider', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(tester);
    harness.service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _EvenLinesFoldingProvider(),
    );
    await harness.pump();
    expect(_foldToggle(1), findsOneWidget);
    expect(_foldToggle(3), findsOneWidget);
    expect(_foldToggle(5), findsOneWidget);

    harness.controller.value = 'a\nb\nc\nd\ne\nf\ng\nh';
    await _settle(tester);

    expect(
      _foldToggle(1),
      findsOneWidget,
      reason: 'the new document still folds lines 1..2',
    );
    expect(_foldToggle(3), findsOneWidget);
    expect(_foldToggle(5), findsOneWidget);
    expect(
      _foldToggle(7),
      findsOneWidget,
      reason: 'the provider saw the longer document (lines 7..8)',
    );
  });

  testWidgets('language changes re-query the providers', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(tester);
    final _MutableFoldingProvider plaintext = _MutableFoldingProvider(
      <MonacoFoldingRange>[MonacoFoldingRange(startLine: 1, endLine: 2)],
    );
    final _MutableFoldingProvider json = _MutableFoldingProvider(
      <MonacoFoldingRange>[MonacoFoldingRange(startLine: 3, endLine: 5)],
    );
    harness.service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: plaintext,
    );
    harness.service.registry.register(
      selector: const LanguageSelector.language('json'),
      provider: json,
    );
    await harness.pump();
    expect(_foldToggle(1), findsOneWidget);

    harness.controller.languageId = 'json';
    await _settle(tester);

    expect(plaintext.calls, 1);
    expect(json.calls, 1, reason: 'the language switch re-queried json');
    expect(_foldToggle(3), findsOneWidget);
    expect(_foldToggle(1), findsNothing);
  });

  testWidgets('a stale provider answer is dropped by the request guard', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(tester);
    final _PendingFoldingProvider provider = _PendingFoldingProvider();
    harness.service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    await harness.pump();
    expect(provider.pending, hasLength(1));

    // A second query supersedes the first while it is still in flight.
    harness.controller.value = 'a\nb\nc\nd\ne\nf\ng';
    await _settle(tester);
    expect(provider.pending, hasLength(2));

    provider.pending[0].complete(<MonacoFoldingRange>[
      MonacoFoldingRange(startLine: 1, endLine: 6),
    ]);
    await tester.pump();
    expect(
      _foldToggle(1),
      findsNothing,
      reason: 'the superseded answer must not reach the fold model',
    );

    provider.pending[1].complete(<MonacoFoldingRange>[
      MonacoFoldingRange(startLine: 3, endLine: 5),
    ]);
    await tester.pump();
    expect(_foldToggle(3), findsOneWidget);
  });

  testWidgets('foldingMaximumRegions truncates by nesting level', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(
      tester,
      text: 'a\nb\nc\nd\ne\nf\ng',
      options: MonacoEditorOptions(foldingMaximumRegions: 2),
    );
    final _MutableFoldingProvider provider = _MutableFoldingProvider(
      <MonacoFoldingRange>[
        MonacoFoldingRange(startLine: 1, endLine: 2),
        MonacoFoldingRange(startLine: 3, endLine: 4),
        MonacoFoldingRange(startLine: 5, endLine: 6),
      ],
    );
    harness.service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    await harness.pump();

    expect(_foldToggle(1), findsOneWidget);
    expect(_foldToggle(3), findsOneWidget);
    expect(
      _foldToggle(5),
      findsNothing,
      reason: 'upstream keeps the first `foldingMaximumRegions` ranges',
    );

    expect(harness.controller.executeCommand('editor.foldAll'), isTrue);
    await tester.pump();
    expect(
      _rowCount(tester),
      5,
      reason:
          'only ranges 1..2 and 3..4 collapse; lines 5..7 stay visible',
    );
  });

  testWidgets('changing foldingMaximumRegions recomputes with the new limit', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(tester, text: 'a\nb\nc\nd\ne\nf\ng');
    final _MutableFoldingProvider provider = _MutableFoldingProvider(
      <MonacoFoldingRange>[
        MonacoFoldingRange(startLine: 1, endLine: 2),
        MonacoFoldingRange(startLine: 3, endLine: 4),
        MonacoFoldingRange(startLine: 5, endLine: 6),
      ],
    );
    harness.service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    await harness.pump();
    expect(provider.calls, 1);
    expect(_foldToggle(5), findsOneWidget);

    harness.controller.options = harness.controller.options.copyWith(
      foldingMaximumRegions: 1,
    );
    await _settle(tester);

    expect(
      provider.calls,
      2,
      reason:
          'upstream `onModelChanged` re-runs the model, so the provider is '
          'queried again with the new collector limit',
    );
    expect(_foldToggle(3), findsNothing);
    expect(_foldToggle(5), findsNothing);

    // Raising the cap re-queries too: the previously capped result cannot
    // restore the dropped ranges by itself.
    harness.controller.options = harness.controller.options.copyWith(
      foldingMaximumRegions: 4,
    );
    await _settle(tester);
    expect(provider.calls, 3);
    expect(_foldToggle(1), findsOneWidget);
    expect(_foldToggle(3), findsOneWidget);
    expect(_foldToggle(5), findsOneWidget);
  });

  testWidgets('a collapsed range stays collapsed across an unchanged refresh', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(tester, text: 'a\nb\nc\nd\ne\nf');
    final _MutableFoldingProvider provider = _MutableFoldingProvider(
      <MonacoFoldingRange>[MonacoFoldingRange(startLine: 1, endLine: 4)],
    );
    harness.service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    await harness.pump();

    harness.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 1)),
    ]);
    expect(harness.controller.executeCommand('editor.fold'), isTrue);
    await tester.pump();
    expect(_rowCount(tester), 3);

    // A content edit outside the fold re-queries the provider with the same
    // answer; `FoldingModel.update` keeps the collapsed state.
    harness.controller.value = 'a\nb\nc\nd\ne\nf!';
    await _settle(tester);

    expect(_rowCount(tester), 3, reason: 'the fold is still collapsed');
  });

  testWidgets(
    'a changed span reopens when a selection starts inside its hidden area',
    (WidgetTester tester) async {
      final _Harness harness = _Harness(tester, text: 'a\nb\nc\nd\ne\nf');
      final _MutableFoldingProvider provider = _MutableFoldingProvider(
        <MonacoFoldingRange>[MonacoFoldingRange(startLine: 1, endLine: 4)],
      );
      harness.service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: provider,
      );
      await harness.pump();

      harness.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      expect(harness.controller.executeCommand('editor.fold'), isTrue);
      await tester.pump();
      expect(_rowCount(tester), 3);

      // The provider now reports a longer span, and the cursor sits in the
      // area it would hide: upstream `sanitizeAndMerge` keeps the range
      // expanded so text is not hidden under the cursor.
      provider.ranges = <MonacoFoldingRange>[
        MonacoFoldingRange(startLine: 1, endLine: 5),
      ];
      harness.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(3, 1)),
      ]);
      harness.controller.value = 'a\nb\nc\nd\ne\nf\n';
      await _settle(tester);

      expect(
        _rowCount(tester),
        7,
        reason: 'the fold reopened: all 7 lines are visible',
      );
    },
  );

  testWidgets(
    'restoreViewState folds provider ranges restored before the refresh',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf',
      );
      addTearDown(controller.dispose);
      final FoldingRangeService service = FoldingRangeService();
      final _MutableFoldingProvider provider = _MutableFoldingProvider(
        <MonacoFoldingRange>[MonacoFoldingRange(startLine: 1, endLine: 4)],
      );
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: provider,
      );
      final SemiCodeEditorHandle handle = SemiCodeEditorHandle();
      addTearDown(handle.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            foldingRangeService: service,
            handle: handle,
          ),
        ),
      );
      // Upstream `FoldingController.restoreViewState` applies the memento to
      // the folding model, which exists before the provider ranges arrive.
      handle.restoreViewState(
        const MonacoEditorViewState(
          selections: <Selection>[],
          scrollTop: 0,
          scrollLeft: 0,
          collapsedFoldStartLines: <int>[1],
        ),
      );
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();

      expect(_foldToggle(1), findsOneWidget);
      expect(
        _rowCount(tester),
        3,
        reason: 'the restored memento collapsed the provider range 1..4',
      );
    },
  );

  testWidgets('switching models recomputes the provider ranges', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(tester);
    final _MutableFoldingProvider provider = _MutableFoldingProvider(
      <MonacoFoldingRange>[MonacoFoldingRange(startLine: 1, endLine: 4)],
    );
    harness.service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    await harness.pump();
    expect(_foldToggle(1), findsOneWidget);

    harness.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 1)),
    ]);
    expect(harness.controller.executeCommand('editor.fold'), isTrue);
    await tester.pump();
    expect(_rowCount(tester), 3);

    // Upstream `onModelChanged` builds a fresh folding model for the new
    // document: the old collapsed range must not hide lines of the new one.
    provider.ranges = <MonacoFoldingRange>[
      MonacoFoldingRange(startLine: 5, endLine: 6),
    ];
    final Document next = Document.create('1\n2\n3\n4\n5\n6\n7\n8\n9\n10');
    addTearDown(next.dispose);
    harness.controller.setModel(next);
    await _settle(tester);

    expect(provider.calls, 2);
    expect(_foldToggle(1), findsNothing);
    expect(_foldToggle(5), findsOneWidget);
    expect(
      _rowCount(tester),
      10,
      reason: 'the new document starts with no collapsed provider ranges',
    );
  });

  testWidgets('folding: false skips the query; enabling it computes folds', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(
      tester,
      options: MonacoEditorOptions(folding: false),
    );
    final _MutableFoldingProvider provider = _MutableFoldingProvider(
      <MonacoFoldingRange>[MonacoFoldingRange(startLine: 1, endLine: 2)],
    );
    harness.service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    await harness.pump();

    expect(
      provider.calls,
      0,
      reason:
          'upstream `onModelChanged` returns early while folding is disabled',
    );
    expect(_foldToggle(1), findsNothing);

    harness.controller.options = harness.controller.options.copyWith(
      folding: true,
    );
    await _settle(tester);
    expect(provider.calls, 1);
    expect(_foldToggle(1), findsOneWidget);
  });
}
