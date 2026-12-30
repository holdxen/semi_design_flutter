// Upstream-derived widget tests for the candidate-scored sticky folding
// source gate in `SemiCodeEditor._stickyFoldingSource` (MON-F-52 residual).
//
// Upstream references (VS Code bfbf12b35b9 = 1.148.0):
//  * `src/vs/editor/contrib/stickyScroll/browser/stickyScrollModelProvider.ts:402-408`
//    (`StickyModelFromCandidateSyntaxFoldingProvider._updateProvider`): the
//    candidate is installed only when `FoldingController
//    .getFoldingRangeProviders(...)` selects providers, and `:414-416` turns
//    "no `SyntaxRangeProvider`" into a `null` model -> INVALID;
//  * `src/vs/editor/contrib/folding/browser/folding.ts:78-81` — that lookup
//    is `languageFeaturesService.foldingRangeProvider.ordered(model)`, so
//    the gate answers with the *model* (URI + language id + sync state), not
//    with the language id alone;
//  * `src/vs/editor/common/languageFeatureRegistry.ts:92-94`
//    (`has(model)` = `all(model).length > 0`) and `:171-189` (`_updateScores`),
//    `languageSelector.ts:78-86` (`scheme`), `:108-126` (glob).
//
// The port's `SemiCodeEditor._stickyFoldingSource` used
// `registry.hasProvidersFor(languageId)` inside `resolveStickyFoldingSource`,
// so a glob-scoped folding registration (whose language id never matches) was
// treated as "no provider" and the sticky chain fell back to indentation even
// though the provider answered for this document. The first test below is
// RED on that baseline.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';

Widget _host(Widget child, {double width = 500, double height = 240}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    );

const ValueKey<String> _stickyScrollKey = ValueKey<String>(
  'monaco-sticky-scroll',
);

Finder _stickyRow(int line) =>
    find.byKey(ValueKey<String>('monaco-sticky-line-$line'));

/// Every `monaco-sticky-line-N` row key, ignoring the row background, text and
/// fold-icon keys that share the prefix.
Finder _stickyRows() => find.byWidgetPredicate((Widget widget) {
  if (widget.key is! ValueKey<String>) return false;
  final String value = (widget.key! as ValueKey<String>).value;
  return value.startsWith('monaco-sticky-line-') &&
      !value.startsWith('monaco-sticky-line-bg-') &&
      !value.startsWith('monaco-sticky-line-text-') &&
      !value.startsWith('monaco-sticky-line-fold-');
});

Finder _rowText(int rowLine, String text) =>
    find.descendant(of: _stickyRow(rowLine), matching: find.text(text));

Finder _foldToggle(int startLine) =>
    find.byKey(ValueKey<String>('monaco-fold-toggle-$startLine'));

/// 9 lines: root (1..7 indentation scope) > child (2..6).
const String _nestedText =
    'root\n  child\n    a\n    b\n    c\n    d\n    e\n  end\nend';

const String _matchingUri = 'file:///work/lib/main.dart';

class _FixedFoldingProvider implements FoldingRangeProvider {
  _FixedFoldingProvider(this.ranges);

  final List<MonacoFoldingRange> ranges;
  int calls = 0;

  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    return ranges;
  }
}

/// Past the zero-duration `_scheduleFoldingRanges` timer and its async
/// `provideFoldingRangesOrNull` result.
Future<void> _settleFolds(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 1));
  await tester.pump();
}

/// Past the 300 ms `StickyModelProvider` delayer.
Future<void> _settleChain(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  testWidgets(
    'RED-before: a glob-scoped folding provider matching the document keeps '
    'the sticky folding source present instead of the indentation fallback',
    (WidgetTester tester) async {
      // The provider answers with an array (here `[]`), so the sticky
      // candidate's `SyntaxRangeProvider` is VALID (`sanitizeRanges([])` is a
      // valid empty `FoldingRegions`) and the chain must stop: no indentation
      // rows. Before the fix `resolveStickyFoldingSource` asked
      // `hasProvidersFor('dart')`, which a glob-only registration never
      // matches, so the source read ABSENT and the indentation model won.
      final FoldingRangeService service = FoldingRangeService();
      final _FixedFoldingProvider glob = _FixedFoldingProvider(
        const <MonacoFoldingRange>[],
      );
      service.registry.register(
        selector: const LanguageSelector.globPattern('**/main.dart'),
        provider: glob,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: _nestedText,
        languageId: 'dart',
        documentUri: _matchingUri,
        options: MonacoEditorOptions(stickyScroll: true),
      );
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(controller.dispose);
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            scrollState: scroll,
            foldingRangeService: service,
          ),
        ),
      );
      await _settleFolds(tester);
      scroll.setScrollPosition(top: 100);
      await tester.pump();
      await _settleChain(tester);

      expect(glob.calls, 1, reason: 'the candidate walk asked the provider');
      expect(find.byKey(_stickyScrollKey), findsNothing);
      expect(
        _stickyRows(),
        findsNothing,
        reason:
            'the present (empty) folding source is VALID, so the sticky chain '
            'never reaches the indentation candidate',
      );
      // The normal folding model also received the empty array: no indent
      // fold toggle on the root line.
      expect(_foldToggle(1), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a scheme-scoped folding provider that excludes the document leaves the '
    'indentation fallback in place although the language id matches',
    (WidgetTester tester) async {
      final FoldingRangeService service = FoldingRangeService();
      final _FixedFoldingProvider stale = _FixedFoldingProvider(<
        MonacoFoldingRange
      >[const MonacoFoldingRange(startLine: 1, endLine: 3)]);
      service.registry.register(
        selector: const LanguageSelector.filter(
          language: 'dart',
          scheme: 'untitled',
        ),
        provider: stale,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: _nestedText,
        languageId: 'dart',
        documentUri: _matchingUri,
        options: MonacoEditorOptions(stickyScroll: true),
      );
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(controller.dispose);
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            scrollState: scroll,
            foldingRangeService: service,
          ),
        ),
      );
      await _settleFolds(tester);
      scroll.setScrollPosition(top: 100);
      await tester.pump();
      await _settleChain(tester);

      // No provider scores for this model -> no syntax source at all, so the
      // sticky chain uses indentation (rows 1 and 2 of `_nestedText`).
      expect(_stickyRows(), findsNWidgets(2));
      expect(_rowText(1, 'root'), findsOneWidget);
      expect(_rowText(2, '  child'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'an explicit host folding model still wins over a non-matching '
    'candidate',
    (WidgetTester tester) async {
      final FoldingRangeService service = FoldingRangeService();
      service.registry.register(
        selector: const LanguageSelector.filter(
          language: 'dart',
          scheme: 'untitled',
        ),
        provider: _FixedFoldingProvider(const <MonacoFoldingRange>[]),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: _nestedText,
        languageId: 'dart',
        documentUri: _matchingUri,
        options: MonacoEditorOptions(stickyScroll: true),
      );
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(controller.dispose);
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            scrollState: scroll,
            foldingRangeService: service,
            foldingRegions: const <FoldingRegion>[],
          ),
        ),
      );
      await _settleFolds(tester);
      scroll.setScrollPosition(top: 100);
      await tester.pump();
      await _settleChain(tester);

      expect(find.byKey(_stickyScrollKey), findsNothing);
      expect(_stickyRows(), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
