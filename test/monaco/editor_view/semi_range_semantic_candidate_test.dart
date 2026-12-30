// Production wiring proof for the document-range semantic-token candidate
// path: a *path-scoped* range provider must be reachable from
// `SemiCodeEditor`'s viewport driver.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/contrib/semanticTokens/browser/viewportSemanticTokens.ts:64`
//    — `for (const provider of this._provider.all(model))`, i.e. the
//    candidate-scored registry, and `:86-111` where the contribution asks
//    `hasDocumentRangeSemanticTokensProvider(registry, model)` (=
//    `providers.has(model)`, `getSemanticTokens.ts:96-98`) before requesting
//    the visible ranges;
//  * `languageFeatureRegistry.ts:171-189` — the candidate is
//    `new MatchCandidate(model.uri, model.getLanguageId(), …)` scored with
//    `shouldSynchronizeModel(model)`;
//  * `languageSelector.ts:78-86,108-126` — `scheme` / glob /
//    `IRelativePattern` filters score against `candidateUri`.
//
// The port has no `model.uri`, so the candidate URI is the host's
// `MonacoEditorController.documentUri`. This test is RED without the
// `semi_code_editor.dart` hunks (saved at `/tmp/wave177-bp-semi.diff`): the
// viewport's `hasProvider` callback still called the language-id-only
// `DocumentRangeSemanticTokensService.hasProvidersFor(languageId)`, which
// cannot see a glob filter, so no range request is ever issued.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/language/document_range_semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const int _semanticColor = 0xFF4EC9B0;

const String _documentUri = 'file:///work/lib/main.dart';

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

/// A palette that ships a semantic-token colour (`"semanticHighlighting":
/// true` + `semanticTokenColors`), so the viewport pass is enabled.
SemiCodeTheme _semanticTheme() => SemiCodeTheme(
  colors: SemiCodeTheme.fromColors(0xFF1E1E1E, 0xFFD4D4D4).colors,
  semanticTokenColors: const <String, int>{'class': _semanticColor},
);

const SemanticTokensLegend _legend = SemanticTokensLegend(
  tokenTypes: <String>['class'],
);

/// A range provider that records every range the viewport asked for.
class _RangeProvider implements DocumentRangeSemanticTokensProvider {
  final List<Range> requestedRanges = <Range>[];

  @override
  SemanticTokensLegend get legend => _legend;

  @override
  Future<SemanticTokens?> provideDocumentRangeSemanticTokens(
    Document model,
    Range range,
    CancellationToken token,
  ) async {
    requestedRanges.add(range);
    final List<SemanticToken> data = <SemanticToken>[];
    for (
      int line = range.startLineNumber;
      line <= range.endLineNumber;
      line++
    ) {
      final String text = model.getLineContent(line);
      if (text.isEmpty) continue;
      data.add(
        SemanticToken(
          line: line - 1,
          character: 0,
          length: text.length,
          tokenType: 'class',
        ),
      );
    }
    return SemanticTokens(data: data);
  }
}

List<SyntaxSpan> _spansForLine(WidgetTester tester, int lineNumber) {
  for (final EditorLineWidget row in tester.widgetList<EditorLineWidget>(
    find.byType(EditorLineWidget),
  )) {
    if (row.line.lineNumber == lineNumber) return row.line.spans;
  }
  fail('no EditorLineWidget row for model line $lineNumber');
}

bool _hasSemanticColor(WidgetTester tester, int lineNumber) => _spansForLine(
  tester,
  lineNumber,
).any((SyntaxSpan span) => span.foreground == _semanticColor);

/// Runs the 100 ms viewport scheduler and the frame its `onDidChange` asks
/// for (`semantic_tokens_viewport_wiring_test.dart`'s helper).
Future<void> _settleViewport(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 120));
  await tester.pump();
}

void main() {
  testWidgets(
    'a glob-scoped range provider answers through the host documentUri '
    '(production wiring)',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'class A0 {}\nclass A1 {}\nclass A2 {}',
        languageId: 'dart',
        documentUri: _documentUri,
        options: MonacoEditorOptions(fontSize: 14, lineHeight: 20),
      );
      final DocumentRangeSemanticTokensService service =
          DocumentRangeSemanticTokensService();
      final _RangeProvider provider = _RangeProvider();
      // Path-scoped only: the legacy language-id gate cannot see this
      // selector at all (`LanguageSelector.matches` has no glob arm).
      service.registry.register(
        selector: const LanguageSelector.globPattern('**/main.dart'),
        provider: provider,
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            rangeSemanticTokensService: service,
            theme: _semanticTheme(),
          ),
        ),
      );
      await _settleViewport(tester);

      expect(
        provider.requestedRanges,
        isNotEmpty,
        reason:
            'the viewport must ask the path-scoped provider for the '
            'visible ranges (upstream `providers.has(model)` + '
            '`provider.all(model)`)',
      );
      expect(_hasSemanticColor(tester, 1), isTrue);
      expect(_hasSemanticColor(tester, 2), isTrue);
    },
  );

  testWidgets(
    'a path-scoped range provider whose glob does not match is never asked',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'class A0 {}\nclass A1 {}\nclass A2 {}',
        languageId: 'dart',
        documentUri: 'file:///work/lib/other.txt',
        options: MonacoEditorOptions(fontSize: 14, lineHeight: 20),
      );
      final DocumentRangeSemanticTokensService service =
          DocumentRangeSemanticTokensService();
      final _RangeProvider provider = _RangeProvider();
      service.registry.register(
        selector: const LanguageSelector.globPattern('**/main.dart'),
        provider: provider,
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            rangeSemanticTokensService: service,
            theme: _semanticTheme(),
          ),
        ),
      );
      await _settleViewport(tester);

      expect(provider.requestedRanges, isEmpty);
      expect(_hasSemanticColor(tester, 1), isFalse);
    },
  );
}
