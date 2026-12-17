// Navigation provider adapters: definition / references / document
// highlights / rename bound to the existing provider interfaces and their
// feature services.
//
// The expected ranges are the upstream ranges captured in
// `test/monaco/languages/css/reference/upstream_css_reference.json`
// (`navigation` section); the adapters only translate types (and keep the
// providers version-guarded like the other CSS adapters).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_highlight.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart' show MonacoTextEdit;
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/language/rename.dart';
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
    test('CssLocation -> MonacoLocation keeps the range and null uri', () {
      final CssLocation source = CssLocation(range: Range(1, 1, 1, 5));
      final MonacoLocation location = cssToMonacoLocation(source);
      expect(location.range, Range(1, 1, 1, 5));
      expect(location.uri, isNull);
      expect(source.uri, isNull);
    });

    test('CssDocumentHighlightKind maps to DocumentHighlightKind', () {
      expect(
        cssToDocumentHighlightKind(CssDocumentHighlightKind.text),
        DocumentHighlightKind.text,
      );
      expect(
        cssToDocumentHighlightKind(CssDocumentHighlightKind.read),
        DocumentHighlightKind.read,
      );
      expect(
        cssToDocumentHighlightKind(CssDocumentHighlightKind.write),
        DocumentHighlightKind.write,
      );
    });

    test('CssDocumentHighlight -> DocumentHighlight keeps range and kind', () {
      final CssDocumentHighlight source = CssDocumentHighlight(
        range: Range(1, 5, 1, 10),
        kind: CssDocumentHighlightKind.write,
      );
      final DocumentHighlight highlight = cssToDocumentHighlight(source);
      expect(highlight.range, Range(1, 5, 1, 10));
      expect(highlight.kind, DocumentHighlightKind.write);
    });
  });

  group('DefinitionProvider', () {
    test('provides the definition range for a tag selector', () async {
      final CssDefinitionProvider provider = CssDefinitionProvider(service);
      final Document model = Document.create(
        'body { color: red; }\nbody { color: blue; }\n',
      );
      final List<MonacoLocation>? locations = await provider.provideDefinition(
        model,
        const Position(2, 2),
        token,
      );
      expect(locations, isNotNull);
      expect(locations!.single.range, Range(1, 1, 1, 5));
      expect(locations.single.uri, isNull);
    });

    test('returns null when the position resolves no symbol', () async {
      final CssDefinitionProvider provider = CssDefinitionProvider(service);
      final Document model = Document.create('.foo { color: red; }\n');
      expect(
        await provider.provideDefinition(model, const Position(1, 3), token),
        isNull,
      );
    });

    test('is version-guarded and respects cancellation', () async {
      final CssDefinitionProvider provider = CssDefinitionProvider(service);
      final Document model = Document.create('a { color: red; }');
      final CancellationTokenSource source = CancellationTokenSource()
        ..cancel();
      expect(
        await provider.provideDefinition(model, const Position(1, 1), source.token),
        isNull,
      );
    });

    test('provides locations through DefinitionService', () async {
      final DefinitionService definitions = DefinitionService();
      definitions.registry.register(
        selector: const LanguageSelector.language('css'),
        provider: CssDefinitionProvider(service),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'body { color: red; }\nbody { color: blue; }\n',
        languageId: 'css',
      );
      final List<MonacoLocation> locations = await definitions.findDefinitions(
        controller: controller,
        position: const Position(2, 2),
      );
      expect(locations, hasLength(1));
      expect(locations.single.range, Range(1, 1, 1, 5));
      controller.dispose();
    });
  });

  group('ReferenceProvider', () {
    test('references are the highlight ranges (declaration included)', () async {
      final CssReferenceProvider provider = CssReferenceProvider(service);
      final Document model = Document.create(
        '.foo { color: red; }\n.foo { color: blue; }\n',
      );
      final List<MonacoLocation>? included = await provider.provideReferences(
        model,
        const Position(2, 3),
        token,
        includeDeclaration: true,
      );
      final List<MonacoLocation>? excluded = await provider.provideReferences(
        model,
        const Position(2, 3),
        token,
        includeDeclaration: false,
      );
      expect(included, hasLength(2));
      expect(included!.first.range, Range(1, 1, 1, 5));
      expect(included.last.range, Range(2, 1, 2, 5));
      // Upstream derives references from document highlights, so the declaration
      // is always part of the result.
      expect(excluded, hasLength(2));
      expect(
        excluded!.map((MonacoLocation l) => l.range),
        included.map((MonacoLocation l) => l.range),
      );
    });

    test('respects cancellation', () async {
      final CssReferenceProvider provider = CssReferenceProvider(service);
      final Document model = Document.create('a { color: red; }');
      final CancellationTokenSource source = CancellationTokenSource()
        ..cancel();
      expect(
        await provider.provideReferences(
          model,
          const Position(1, 1),
          source.token,
          includeDeclaration: true,
        ),
        isNull,
      );
    });
  });

  group('DocumentHighlightProvider', () {
    test('maps upstream highlight kinds to DocumentHighlightKind', () async {
      final CssDocumentHighlightProvider provider =
          CssDocumentHighlightProvider(service);
      final Document model = Document.create(
        ':root { --main: #fff; }\na { color: var(--main); }\n',
      );
      final List<DocumentHighlight>? highlights =
          await provider.provideDocumentHighlights(
        model,
        const Position(1, 10),
        token,
      );
      expect(highlights, hasLength(2));
      expect(highlights!.first.kind, DocumentHighlightKind.write);
      expect(highlights.last.kind, DocumentHighlightKind.read);
    });

    test('provides empty results for positions outside the AST', () async {
      final CssDocumentHighlightProvider provider =
          CssDocumentHighlightProvider(service);
      final Document model = Document.create('/* c */ a { color: red; }');
      expect(
        await provider.provideDocumentHighlights(
          model,
          const Position(1, 2),
          token,
        ),
        isEmpty,
      );
    });

    test('respects cancellation', () async {
      final CssDocumentHighlightProvider provider =
          CssDocumentHighlightProvider(service);
      final Document model = Document.create('a { color: red; }');
      final CancellationTokenSource source = CancellationTokenSource()
        ..cancel();
      expect(
        await provider.provideDocumentHighlights(
          model,
          const Position(1, 1),
          source.token,
        ),
        isNull,
      );
    });
  });

  group('RenameProvider', () {
    test('prepareRename returns the highlight node range', () async {
      final CssRenameProvider provider = CssRenameProvider(service);
      final Document model = Document.create(
        '.foo { color: red; }\n.foo { color: blue; }\n',
      );
      final RenamePrepareResult? result = await provider.prepareRename(
        model,
        const Position(2, 3),
        token,
      );
      expect(result, isNotNull);
      expect(result!.range, Range(2, 1, 2, 5));
      expect(result.placeholder, isNull);
      expect(result.rejectReason, isNull);
    });

    test('prepareRename returns null without a highlight node', () async {
      final CssRenameProvider provider = CssRenameProvider(service);
      final Document model = Document.create('/* c */ a { color: red; }');
      expect(
        await provider.prepareRename(model, const Position(1, 2), token),
        isNull,
      );
    });

    test('provideRenameEdits replaces every highlighted range', () async {
      final CssRenameProvider provider = CssRenameProvider(service);
      final Document model = Document.create(
        '.foo { color: red; }\n.foo { color: blue; }\n',
      );
      final List<MonacoTextEdit>? edits = await provider.provideRenameEdits(
        model,
        const Position(2, 3),
        'renamed',
        token,
      );
      expect(edits, hasLength(2));
      expect(edits!.first.range, Range(1, 1, 1, 5));
      for (final MonacoTextEdit edit in edits) {
        expect(edit.newText, 'renamed');
      }
    });

    test('provides rename edits through RenameService', () async {
      final RenameService renames = RenameService();
      renames.registry.register(
        selector: const LanguageSelector.language('css'),
        provider: CssRenameProvider(service),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: '.foo { color: red; }\n.foo { color: blue; }\n',
        languageId: 'css',
      );
      final List<MonacoTextEdit>? edits = await renames.provideRename(
        controller: controller,
        position: const Position(2, 3),
        newName: 'bar',
      );
      expect(edits, hasLength(2));
      final RenamePrepareResult? prepared = await renames.prepareRename(
        controller: controller,
        position: const Position(2, 3),
      );
      expect(prepared?.range, Range(2, 1, 2, 5));
      controller.dispose();
    });

    test('respects cancellation', () async {
      final CssRenameProvider provider = CssRenameProvider(service);
      final Document model = Document.create('a { color: red; }');
      final CancellationTokenSource source = CancellationTokenSource()
        ..cancel();
      expect(
        await provider.provideRenameEdits(
          model,
          const Position(1, 1),
          'x',
          source.token,
        ),
        isNull,
      );
      expect(
        await provider.prepareRename(model, const Position(1, 1), source.token),
        isNull,
      );
    });
  });
}
