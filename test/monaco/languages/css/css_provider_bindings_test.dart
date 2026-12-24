// Adapter tests: CSS language core results bound to the existing provider
// interfaces, MarkerService and the controller's formatting commands.
//
// These tests exercise the real services (`DocumentSymbolService`,
// `FoldingRangeService`, `DocumentFormattingService`,
// `DocumentRangeFormattingService`, `SelectionRangeService`,
// `DocumentColorService`) proving the pure CSS core can be registered without
// changing the existing services.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/language/selection_range.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css_bindings.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

CancellationToken _activeToken() => CancellationTokenSource().token;

void main() {
  final CssLanguageService service = CssLanguageService();
  final CancellationToken token = _activeToken();

  group('conversion helpers', () {
    test('CssDocumentSymbol -> DocumentSymbol keeps hierarchy, kind and ranges',
        () {
      final CssDocumentSymbol source = service
          .documentSymbols('@media screen {\n  .a { color: red; }\n}\n')
          .single;
      final DocumentSymbol symbol = cssToDocumentSymbol(source);
      expect(symbol.name, '@media screen');
      expect(symbol.kind, 'module');
      expect(symbol.range, source.range);
      expect(symbol.selectionRange, source.selectionRange);
      expect(symbol.children, hasLength(1));
      expect(symbol.children.single.name, '.a');
      expect(symbol.children.single.kind, 'class');
    });

    test('CssSymbolInformation -> SymbolInformation keeps flat shape', () {
      final CssSymbolInformation source = service
          .symbolInformations('a, b { color: red; }\n')
          .first;
      final SymbolInformation symbol = cssToSymbolInformation(source);
      expect(symbol.name, 'a');
      expect(symbol.kind, 'class');
      expect(symbol.range, Range(1, 1, 1, 21));
      expect(symbol.containerName, isNull);
    });

    test('CssFoldingRange -> MonacoFoldingRange maps comment/region kinds', () {
      const CssFoldingRange block = CssFoldingRange(startLine: 1, endLine: 2);
      const CssFoldingRange comment = CssFoldingRange(
        startLine: 1,
        endLine: 3,
        kind: CssFoldingRangeKind.comment,
      );
      const CssFoldingRange region = CssFoldingRange(
        startLine: 2,
        endLine: 5,
        kind: CssFoldingRangeKind.region,
      );
      expect(cssToMonacoFoldingRange(block).kind, isNull);
      expect(
        cssToMonacoFoldingRange(comment).kind,
        FoldingRangeKind.comment,
      );
      expect(cssToMonacoFoldingRange(region).kind, FoldingRangeKind.region);
      final MonacoFoldingRange mapped = cssToMonacoFoldingRange(region);
      expect(mapped.startLine, 2);
      expect(mapped.endLine, 5);
    });

    test('CssTextEdit -> MonacoTextEdit', () {
      final MonacoTextEdit edit = cssToMonacoTextEdit(
        CssTextEdit(range: Range(1, 2, 1, 3), newText: ' '),
      );
      expect(edit.range, Range(1, 2, 1, 3));
      expect(edit.newText, ' ');
    });

    test('CssSelectionRange chain -> SelectionRange list innermost first', () {
      final CssSelectionRange chain = service
          .selectionRanges('a {\n  color: red;\n}\n', const <Position>[
            Position(2, 5),
          ])
          .single;
      final List<SelectionRange> ranges = cssToSelectionRanges(chain);
      expect(ranges.map((SelectionRange r) => r.range.startColumn), <int>[
        3,
        3,
        4,
        3,
        1,
      ]);
    });

    test('CssColor -> MonacoColor converts 0..1 channels to 8-bit ARGB', () {
      final CssColor color = CssDocumentColors.colorFromHex('#11223344')!;
      final MonacoColor monaco = cssToMonacoColor(color);
      expect(monaco.argb, 0x44112233);
      final MonacoColor opaque =
          cssToMonacoColor(CssDocumentColors.colorFromHex('#abc')!);
      expect(opaque.argb, 0xFFAABBCC);
    });

    test('CssColorInformation -> MonacoColorInformation', () {
      final CssColorInformation source = CssColorInformation(
        range: Range(1, 1, 1, 5),
        color: CssDocumentColors.colorFromHex('#ff0000')!,
      );
      final MonacoColorInformation mapped = cssToMonacoColorInformation(source);
      expect(mapped.range, Range(1, 1, 1, 5));
      expect(mapped.color.argb, 0xFFFF0000);
    });

    test('CSS diagnostics -> markers keep string codes and ranges', () {
      final List<MarkerData> markers = cssDiagnosticsToMarkers(
        service.validate('a { colr: red; }'),
      );
      expect(markers, hasLength(1));
      expect(markers.single.code, 'unknownProperties');
      expect(markers.single.source, 'css');
      expect(markers.single.range, Range(1, 5, 1, 9));
    });
  });

  group('DocumentSymbolProvider', () {
    test('provides hierarchical DocumentSymbols through DocumentSymbolService',
        () async {
      final DocumentSymbolService symbols = DocumentSymbolService();
      symbols.registry.register(
        selector: const LanguageSelector.language('css'),
        provider: CssDocumentSymbolProvider(service),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: '@media screen {\n  .a { color: red; }\n}\n',
        languageId: 'css',
      );
      final List<DocumentSymbol> result =
          await symbols.provideSymbols(controller: controller);
      expect(result, hasLength(1));
      expect(result.single.name, '@media screen');
      expect(result.single.kind, 'module');
      expect(result.single.children.single.name, '.a');
      controller.dispose();
    });

    test('flat SymbolInformationProvider matches upstream worker shape',
        () async {
      final CssSymbolInformationProvider provider =
          CssSymbolInformationProvider(service);
      final Document model = Document.create(
        '@media screen {\n  .a { color: red; }\n}\n',
      );
      final List<SymbolInformation>? flat =
          await provider.provideSymbolInformation(model, token);
      expect(flat!.map((SymbolInformation s) => s.name), <String>[
        '@media screen',
        '.a',
      ]);
    });

    test('displayName is structural, absent by default and usable for the '
        'outline label', () async {
      // Upstream `DocumentSymbolProvider.displayName`
      // (`editor/common/languages.ts:1766`) is read by
      // `outlineModel.ts:204` (`provider.displayName ?? 'Unknown Outline
      // Provider'`). CSS symbols come from the CSS language server, so this
      // port has no built-in label: both providers default to null, expose a
      // supplied one structurally, and a registration label is the other way
      // to set it.
      final CssDocumentSymbolProvider hierarchical = CssDocumentSymbolProvider(
        service,
      );
      final CssSymbolInformationProvider flat = CssSymbolInformationProvider(
        service,
      );
      expect(hierarchical.displayName, isNull);
      expect(flat.displayName, isNull);
      expect(documentSymbolProviderDisplayName(hierarchical), isNull);
      expect(documentSymbolProviderDisplayName(flat), isNull);

      final DocumentSymbolService symbols = DocumentSymbolService();
      symbols.registerDocumentSymbolProvider(
        hierarchical,
        selector: const LanguageSelector.language('css'),
      );
      symbols.registerSymbolInformationProvider(
        flat,
        selector: const LanguageSelector.language('css'),
        label: 'CSS Flat',
      );
      expect(
        symbols
            .orderedOutlineProviders('css')
            .map((OutlineProviderEntry e) => e.displayName),
        <String?>['CSS Flat', null],
      );
      expect(
        documentSymbolProviderDisplayName(
          CssDocumentSymbolProvider(service, displayName: 'CSS'),
        ),
        'CSS',
      );
    });

    test('respects cancellation', () async {
      final CssDocumentSymbolProvider provider =
          CssDocumentSymbolProvider(service);
      final Document model = Document.create('a { color: red; }');
      final CancellationTokenSource source = CancellationTokenSource()..cancel();
      expect(await provider.provideDocumentSymbols(model, source.token), isNull);
      expect(
        await CssSymbolInformationProvider(service)
            .provideSymbolInformation(model, source.token),
        isNull,
      );
    });
  });

  group('FoldingRangeProvider', () {
    test('provides MonacoFoldingRanges through FoldingRangeService', () async {
      final FoldingRangeService folding = FoldingRangeService();
      folding.registry.register(
        selector: const LanguageSelector.language('css'),
        provider: CssFoldingRangeProvider(service),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: '/* #region R */\n'
            '@media screen {\n'
            '  .a {\n'
            '    color: red;\n'
            '  }\n'
            '}\n'
            '/* #endregion R */\n',
        languageId: 'css',
      );
      final List<MonacoFoldingRange> ranges =
          await folding.provideFoldingRanges(controller: controller);
      // FoldingRangeService keeps at most one range per start line.
      expect(ranges.map((MonacoFoldingRange r) => r.startLine), <int>[1, 2, 3]);
      expect(ranges[0].kind, FoldingRangeKind.region);
      expect(ranges[0].endLine, 7);
      expect(ranges[1].kind, isNull);
      expect((ranges[1].startLine, ranges[1].endLine), (2, 5));
      expect((ranges[2].startLine, ranges[2].endLine), (3, 4));
      controller.dispose();
    });

    test('rangeLimit is forwarded', () async {
      final CssFoldingRangeProvider provider = CssFoldingRangeProvider(
        service,
        rangeLimit: 1,
      );
      final Document model = Document.create(
        '@media screen {\n  .a {\n    color: red;\n  }\n}\n',
      );
      final List<MonacoFoldingRange>? ranges =
          await provider.provideFoldingRanges(model, token);
      expect(ranges, hasLength(1));
      expect((ranges!.single.startLine, ranges.single.endLine), (1, 4));
    });

    test('respects cancellation', () async {
      final CssFoldingRangeProvider provider = CssFoldingRangeProvider(service);
      final Document model = Document.create('a {\n  color: red;\n}');
      final CancellationTokenSource source = CancellationTokenSource()..cancel();
      expect(await provider.provideFoldingRanges(model, source.token), isNull);
    });
  });

  group('formatting providers', () {
    test('DocumentFormattingProvider feeds the formatDocument command', () async {
      final CssLanguageService formatted = CssLanguageService(
        formattingOptions: const CssFormattingOptions(
          tabSize: 2,
          insertSpaces: true,
        ),
      );
      final DocumentFormattingService formatting = DocumentFormattingService();
      formatting.registry.register(
        selector: const LanguageSelector.language('css'),
        provider: CssFormattingProvider(formatted),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a{color:red;background:blue}',
        languageId: 'css',
        formattingService: formatting,
      );
      expect(controller.executeCommand('editor.action.formatDocument'), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(
        controller.value,
        'a {\n  color: red;\n  background: blue\n}',
      );
      controller.dispose();
    });

    test('DocumentRangeFormattingProvider edits only the selected range',
        () async {
      final DocumentRangeFormattingService formatting =
          DocumentRangeFormattingService();
      formatting.registry.register(
        selector: const LanguageSelector.language('css'),
        provider: CssRangeFormattingProvider(
          service,
          options: const CssFormattingOptions(tabSize: 2, insertSpaces: true),
        ),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a {\n  color: red;\n  background: blue;\n}\n',
        languageId: 'css',
      );
      final List<MonacoTextEdit>? edits = await formatting.provideFormatting(
        controller: controller,
        range: Range(2, 3, 2, 13),
      );
      expect(edits, isNotNull);
      expect(edits, hasLength(1));
      // Upstream range formatting expands to the line and (for a range inside
      // a rule) formats as a declaration fragment; see the captured
      // `rangeFormatting/within_rule` reference.
      expect(edits!.single.newText, '  color: red');
      expect(edits.single.range, Range(2, 1, 2, 13));
      controller.dispose();
    });

    test('formatting providers respect cancellation', () async {
      final Document model = Document.create('a{color:red}');
      final CancellationTokenSource source = CancellationTokenSource()..cancel();
      expect(
        await CssFormattingProvider(service)
            .provideDocumentFormattingEdits(model, source.token),
        isNull,
      );
      expect(
        await CssRangeFormattingProvider(service)
            .provideDocumentRangeFormattingEdits(
              model,
              Range(1, 1, 1, 2),
              source.token,
            ),
        isNull,
      );
    });
  });

  group('SelectionRangeProvider', () {
    test('returns chains innermost-first per position', () async {
      final CssSelectionRangeProvider provider =
          CssSelectionRangeProvider(service);
      final Document model = Document.create('a {\n  color: red;\n}\n');
      final List<List<SelectionRange>>? ranges =
          await provider.provideSelectionRanges(
            model,
            const <Position>[Position(2, 5)],
            token,
          );
      expect(ranges, hasLength(1));
      expect(
        ranges!.single.map((SelectionRange r) => r.range).toList(),
        <Range>[
          Range(2, 3, 2, 8),
          Range(2, 3, 2, 13),
          Range(1, 4, 3, 1),
          Range(1, 3, 3, 2),
          Range(1, 1, 3, 2),
        ],
      );
    });

    test('SelectionRangeService reduces provider ranges to a containment chain',
        () async {
      final SelectionRangeService selection = SelectionRangeService();
      selection.registry.register(
        selector: const LanguageSelector.language('css'),
        provider: CssSelectionRangeProvider(service),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a {\n  color: red;\n}\n',
        languageId: 'css',
      );
      final List<List<Range>> chains = await selection.provideSelectionRanges(
        controller: controller,
        positions: const <Position>[Position(2, 5)],
      );
      expect(chains.single, <Range>[
        Range(2, 3, 2, 8),
        Range(2, 3, 2, 13),
        // `provideSelectionRanges` inserts the line range without and then
        // with leading/trailing whitespace whenever a step wraps onto a new
        // line, and the always-added word provider contributes the document
        // range (`smartSelect.ts`).
        Range(2, 3, 2, 14),
        Range(2, 1, 2, 14),
        Range(1, 4, 3, 1),
        Range(1, 3, 3, 2),
        Range(1, 1, 3, 2),
        Range(1, 1, 4, 1),
      ]);
      controller.dispose();
    });

    test('respects cancellation and empty positions', () async {
      final CssSelectionRangeProvider provider =
          CssSelectionRangeProvider(service);
      final Document model = Document.create('a { color: red; }');
      final CancellationTokenSource source = CancellationTokenSource()..cancel();
      expect(
        await provider.provideSelectionRanges(
          model,
          const <Position>[Position(1, 3)],
          source.token,
        ),
        isNull,
      );
      expect(
        await provider.provideSelectionRanges(
          model,
          const <Position>[],
          token,
        ),
        isEmpty,
      );
    });
  });

  group('DocumentColorProvider', () {
    test('provides colors through DocumentColorService', () async {
      final DocumentColorService colors = DocumentColorService();
      colors.registry.register(
        selector: const LanguageSelector.language('css'),
        provider: CssDocumentColorProvider(service),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a {\n  color: #ff0000;\n  background: rgb(0, 0, 255);\n}\n',
        languageId: 'css',
      );
      final List<MonacoColorInformation> result =
          await colors.provideColors(controller: controller);
      expect(result, hasLength(2));
      expect(result[0].color.argb, 0xFFFF0000);
      expect(result[1].color.argb, 0xFF0000FF);
      expect(result[0].range, Range(2, 10, 2, 17));
      controller.dispose();
    });

    test('color presentations helper exposes upstream presentations', () {
      final CssColorPresentationsProvider presentations =
          CssColorPresentationsProvider(service);
      final List<CssColorPresentation> result = presentations
          .provideColorPresentations(
            CssDocumentColors.colorFromHex('#ff0000')!,
            Range(1, 1, 1, 8),
          );
      expect(result.map((CssColorPresentation p) => p.label), <String>[
        'rgb(255, 0, 0)',
        '#ff0000',
        'hsl(0, 100%, 50%)',
        'hwb(0 0% 0%)',
      ]);
    });

    test('respects cancellation', () async {
      final CssDocumentColorProvider provider = CssDocumentColorProvider(service);
      final Document model = Document.create('a { color: #fff; }');
      final CancellationTokenSource source = CancellationTokenSource()..cancel();
      expect(await provider.provideDocumentColors(model, source.token), isNull);
    });
  });


  group('CompletionProvider', () {
    test('provides CompletionList through CompletionService', () async {
      final CompletionService completion = CompletionService();
      completion.registry.register(
        selector: const LanguageSelector.language('css'),
        provider: CssCompletionProvider(service),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a {\n  color: \n}\n',
        languageId: 'css',
      );
      final CompletionList? list = await completion.provideCompletions(
        controller: controller,
        position: const Position(2, 10),
      );
      expect(list, isNotNull);
      expect(list!.isIncomplete, isTrue);
      expect(
        list.items.map((CompletionItem item) => item.label),
        contains('aliceblue'),
      );
      // The existing `CompletionItemKind` has no `color` member; the adapter
      // maps CSS color items to `value` (documented limitation).
      expect(
        list.items.firstWhere((CompletionItem item) => item.label == 'aliceblue')
            .kind,
        CompletionItemKind.value,
      );
      controller.dispose();
    });

    test('maps item kinds, ranges and raw snippet insert text', () {
      final CssCompletionList list = service.completion(
        'a {  }',
        const Position(1, 7),
      );
      final CompletionItem mapped = cssToCompletionItem(list.items.first);
      expect(mapped.label, 'additive-symbols');
      expect(mapped.kind, CompletionItemKind.property);
      expect(mapped.range, Range(1, 7, 1, 7));
      // The upstream snippet template is kept verbatim (no eager expansion)
      // and flagged through insertTextRules, like Monaco's CompletionAdapter.
      expect(mapped.insertText, r'additive-symbols: $0;');
      expect(
        mapped.insertTextRules,
        CompletionItemInsertTextRule.insertAsSnippet,
      );
      expect(mapped.insertAsSnippet, isTrue);
      expect(mapped.documentation, contains('@counter'));
      expect(mapped.sortText, startsWith('d_'));
    });

    test('forwards CSS custom-property completions', () async {
      final CssCompletionProvider provider = CssCompletionProvider(service);
      const String text =
          'a { --primary: rgb(1, 2, 3); --color: red; color: var(--); }';
      final int varStart = text.lastIndexOf('var(--') + 'var('.length;
      final Document model = Document.create(text);
      final CompletionList? list = await provider.provideCompletionItems(
        model,
        Position(1, varStart + 3),
        token,
      );
      expect(list, isNotNull);
      final CompletionItem variable = list!.items.firstWhere(
        (CompletionItem item) => item.label == '--primary',
      );
      expect(variable.insertText, '--primary');
      expect(variable.range, Range(1, varStart + 1, 1, varStart + 3));
      // `--primary`'s value is not a color string, so it stays a variable;
      // `--color`'s value is a color string, and the adapter maps CSS color
      // items to `value` (the existing enum has no color member).
      expect(variable.kind, CompletionItemKind.variable);
      expect(variable.documentation, 'rgb(1, 2, 3)');
      expect(variable.sortText, isNull);
      expect(variable.insertTextRules, CompletionItemInsertTextRule.none);
      final CompletionItem color = list.items.firstWhere(
        (CompletionItem item) => item.label == '--color',
      );
      expect(color.kind, CompletionItemKind.value);
      expect(color.documentation, 'red');
    });

    test('respects cancellation and version changes', () async {
      final CssCompletionProvider provider = CssCompletionProvider(service);
      final Document model = Document.create('a { color: red; }');
      final CancellationTokenSource source = CancellationTokenSource()
        ..cancel();
      expect(await provider.provideCompletionItems(
        model,
        const Position(1, 5),
        source.token,
      ), isNull);

      final Document model2 = Document.create('a { color: red; }');
      expect(
        await provider.provideCompletionItems(
          model2,
          const Position(1, 5),
          token,
        ),
        isNotNull,
      );
    });
  });

  group('HoverProvider', () {
    test('provides MonacoHover through HoverService', () async {
      final HoverService hovers = HoverService();
      hovers.registry.register(
        selector: const LanguageSelector.language('css'),
        provider: CssHoverProvider(service),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a {\n  color: red;\n}\n',
        languageId: 'css',
      );
      final MonacoHover? hover = await hovers.provideHover(
        controller: controller,
        position: const Position(2, 3),
      );
      expect(hover, isNotNull);
      expect(hover!.contents, contains('Sets the color of an element'));
      expect(hover.range, Range(2, 3, 2, 13));
      controller.dispose();
    });

    test('selector hover is rendered as fenced html + specificity', () async {
      final Document model = Document.create('.foo {}\n');
      final MonacoHover? hover = await CssHoverProvider(service).provideHover(
        model,
        const Position(1, 3),
        token,
      );
      expect(hover, isNotNull);
      expect(hover!.contents, contains('```html'));
      expect(hover.contents, contains('<element class="foo">'));
      expect(hover.contents, contains('(0, 1, 0)'));
    });

    test('returns null without hover and respects cancellation', () async {
      final Document model = Document.create('a {\n  \n}\n');
      expect(
        await CssHoverProvider(service).provideHover(
          model,
          const Position(2, 3),
          token,
        ),
        isNull,
      );
      final CancellationTokenSource source = CancellationTokenSource()
        ..cancel();
      expect(
        await CssHoverProvider(service).provideHover(
          Document.create('a { color: red; }'),
          const Position(1, 5),
          source.token,
        ),
        isNull,
      );
    });
  });

  group('diagnostics publication', () {
    test('CssDiagnosticsPublisher writes/clears builtin:css markers', () {
      final MarkerService markers = MarkerService();
      final CssDiagnosticsPublisher publisher = CssDiagnosticsPublisher(
        service: service,
        markers: markers,
      );
      final Document model = Document.create('a { colr: red; }');
      final List<MarkerData> published = publisher.validate(model);
      expect(published, hasLength(1));
      expect(publisher.owner, 'builtin:css');
      expect(markers.markersFor(model, owner: 'builtin:css'), hasLength(1));

      // Valid document clears the owner's markers.
      model.setValue('a { color: red; }');
      expect(publisher.validate(model), isEmpty);
      expect(markers.markersFor(model, owner: 'builtin:css'), isEmpty);

      // Explicit owner and clear().
      final CssDiagnosticsPublisher custom = CssDiagnosticsPublisher(
        service: service,
        markers: markers,
        owner: 'custom:css',
      );
      model.setValue('a { }');
      expect(custom.validate(model), hasLength(1));
      expect(markers.markersFor(model, owner: 'custom:css'), hasLength(1));
      custom.clear(model);
      expect(markers.markersFor(model, owner: 'custom:css'), isEmpty);
    });

    test('CssDiagnosticsBinding validates on attach and debounces changes',
        () async {
      final MarkerService markers = MarkerService();
      final CssDiagnosticsPublisher publisher = CssDiagnosticsPublisher(
        service: service,
        markers: markers,
      );
      final CssDiagnosticsBinding binding = CssDiagnosticsBinding(
        publisher: publisher,
        debounce: const Duration(milliseconds: 20),
      );
      final Document model = Document.create('a { color: red; }');
      binding.attach(model);
      expect(markers.markersFor(model, owner: 'builtin:css'), isEmpty);

      model.setValue('a { colr: red; }');
      // Debounced: not published synchronously.
      expect(markers.markersFor(model, owner: 'builtin:css'), isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(markers.markersFor(model, owner: 'builtin:css'), hasLength(1));

      // Rapid edits collapse into one validation of the latest text.
      model.setValue('a { color: red; color: blue; }');
      model.setValue('a { color: red; }');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(markers.markersFor(model, owner: 'builtin:css'), isEmpty);

      // Detach clears pending timers and markers.
      model.setValue('a { colr: red; }');
      binding.detach(model);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(markers.markersFor(model, owner: 'builtin:css'), isEmpty);
      binding.dispose();
    });

    test('CssDiagnosticsBinding validateOnAttach false waits for changes', () async {
      final MarkerService markers = MarkerService();
      final CssDiagnosticsPublisher publisher = CssDiagnosticsPublisher(
        service: service,
        markers: markers,
      );
      final CssDiagnosticsBinding binding = CssDiagnosticsBinding(
        publisher: publisher,
        debounce: const Duration(milliseconds: 20),
        validateOnAttach: false,
      );
      final Document model = Document.create('a { colr: red; }');
      binding.attach(model);
      expect(markers.markersFor(model, owner: 'builtin:css'), isEmpty);
      binding.validateNow(model);
      expect(markers.markersFor(model, owner: 'builtin:css'), hasLength(1));
      binding.dispose();
      expect(markers.markersFor(model, owner: 'builtin:css'), isEmpty);
    });

    test('binding separates owners from other diagnostic producers', () async {
      final MarkerService markers = MarkerService();
      final CssDiagnosticsPublisher lspPublisher = CssDiagnosticsPublisher(
        service: service,
        markers: markers,
        owner: 'lsp:css',
      );
      final CssDiagnosticsPublisher builtinPublisher = CssDiagnosticsPublisher(
        service: service,
        markers: markers,
      );
      final Document model = Document.create('a { colr: red; }');
      lspPublisher.validate(model);
      builtinPublisher.validate(model);
      expect(markers.markersFor(model, owner: 'lsp:css'), hasLength(1));
      expect(markers.markersFor(model, owner: 'builtin:css'), hasLength(1));
      builtinPublisher.clear(model);
      expect(markers.markersFor(model, owner: 'lsp:css'), hasLength(1));
      expect(markers.markersFor(model, owner: 'builtin:css'), isEmpty);
    });
  });

  // Upstream `css-language-features` is a builtin extension; the extension
  // host stamps `isBuiltin: extension?.isBuiltin` into its registered document
  // selectors (`extHostTypeConverters.ts:190-206`,
  // `extHostLanguageFeatures.ts:2243-2245`) and equal-priority non-builtin
  // providers sort ahead of builtin ones
  // (`languageFeatureRegistry.ts:217-223`). The only live CSS provider host in
  // this port is the runtime document-link binding (covered in
  // `test/monaco/runtime/css_document_links_runtime_test.dart`); these tests
  // exercise the real service registries the CSS bindings register into.
  group('builtin selector flag', () {
    test(
      'builtin CSS providers sort after equal-priority non-builtin providers',
      () {
        final FoldingRangeService folding = FoldingRangeService();
        final CssFoldingRangeProvider nonBuiltin = CssFoldingRangeProvider(
          service,
        );
        final CssFoldingRangeProvider builtin = CssFoldingRangeProvider(
          service,
        );
        // Non-builtin registered first, builtin registered later: without the
        // flag the later registration would sort first.
        folding.registry.register(
          selector: const LanguageSelector.language('css'),
          provider: nonBuiltin,
        );
        folding.registry.register(
          selector: const LanguageSelector.language('css', isBuiltin: true),
          provider: builtin,
        );
        expect(folding.registry.providersFor('css'), <FoldingRangeProvider>[
          nonBuiltin,
          builtin,
        ]);
        final List<LanguageFeatureEntry<FoldingRangeProvider>> entries = folding
            .registry
            .orderedEntriesFor('css');
        expect(
          entries.map(
            (LanguageFeatureEntry<FoldingRangeProvider> e) => e.isBuiltin,
          ),
          <bool>[false, true],
        );
        expect(
          entries.map(
            (LanguageFeatureEntry<FoldingRangeProvider> e) => e.provider,
          ),
          <FoldingRangeProvider>[nonBuiltin, builtin],
        );

        // Registration-level `isBuiltin: true` is OR'ed with the selector and
        // produces the same de-prioritisation.
        final DocumentSymbolService symbols = DocumentSymbolService();
        final CssDocumentSymbolProvider nonBuiltinSymbols =
            CssDocumentSymbolProvider(service);
        final CssDocumentSymbolProvider builtinSymbols =
            CssDocumentSymbolProvider(service);
        symbols.registry.register(
          selector: const LanguageSelector.language('css'),
          provider: nonBuiltinSymbols,
        );
        symbols.registry.register(
          selector: const LanguageSelector.language('css'),
          provider: builtinSymbols,
          isBuiltin: true,
        );
        expect(symbols.registry.providersFor('css'), <DocumentSymbolProvider>[
          nonBuiltinSymbols,
          builtinSymbols,
        ]);
        expect(
          symbols.registry
              .orderedEntriesFor('css')
              .map(
                (LanguageFeatureEntry<DocumentSymbolProvider> e) => e.isBuiltin,
              ),
          <bool>[false, true],
        );

        // The de-prioritisation is only a tie-break: a higher-priority builtin
        // provider still sorts ahead.
        final DocumentColorService colors = DocumentColorService();
        final CssDocumentColorProvider nonBuiltinColors =
            CssDocumentColorProvider(service);
        final CssDocumentColorProvider builtinColors = CssDocumentColorProvider(
          service,
        );
        colors.registry.register(
          selector: const LanguageSelector.language('css'),
          provider: nonBuiltinColors,
          priority: 0,
        );
        colors.registry.register(
          selector: const LanguageSelector.language('css', isBuiltin: true),
          provider: builtinColors,
          priority: 1,
        );
        expect(colors.registry.providersFor('css'), <DocumentColorProvider>[
          builtinColors,
          nonBuiltinColors,
        ]);
      },
    );
  });
}
