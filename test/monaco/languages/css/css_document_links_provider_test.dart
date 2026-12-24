// DocumentLinkProvider adapter tests for the CSS / SCSS / LESS core.
//
// The provider binds the existing `DocumentLinkProvider` interface to
// `CssLanguageService.findDocumentLinks2` (the VS Code CSS server path), so it
// exercises the real `DocumentLinkService` union/registration path and the
// document-URI hosting gap: the provider interface receives no URI, so
// `CssDocumentLinkProvider` takes a fixed `documentUri` or a per-model `uriOf`
// resolver.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_link.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css_bindings.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _MemoryFileSystem implements CssFileSystemProvider {
  _MemoryFileSystem(this.files);

  final Set<String> files;
  final List<String> statCalls = <String>[];

  @override
  Future<CssFileStat> stat(String uri) async {
    statCalls.add(uri);
    if (files.contains(uri)) {
      return const CssFileStat(type: CssFileType.file, size: 10);
    }
    return const CssFileStat();
  }
}

CancellationToken _activeToken() => CancellationTokenSource().token;

void main() {
  final CancellationToken token = _activeToken();

  group('conversion helpers', () {
    test('CssDocumentLink -> MonacoDocumentLink keeps range/target', () {
      final CssDocumentLink source = CssDocumentLink(
        range: Range(1, 9, 1, 20),
        target: 'file:///project/styles/theme.css',
      );
      final MonacoDocumentLink link = cssToMonacoDocumentLink(source);
      expect(link.range, Range(1, 9, 1, 20));
      expect(link.target, 'file:///project/styles/theme.css');
      expect(link.tooltip, isNull);
    });
  });

  group('DocumentLinkProvider', () {
    test(
      'feeds DocumentLinkService and resolves through the service',
      () async {
        final CssLanguageService service = CssLanguageService(
          fileSystemProvider: _MemoryFileSystem(<String>{
            'file:///project/styles/theme.css',
            'file:///project/styles/images/bg.png',
          }),
        );
        final CssDocumentLinkProvider provider = CssDocumentLinkProvider(
          service,
          documentUri: 'file:///project/styles/main.css',
          workspaceFolders: const <String>['file:///project'],
        );
        final DocumentLinkService links = DocumentLinkService();
        links.registry.register(
          selector: const LanguageSelector.language('css'),
          provider: provider,
        );
        final MonacoEditorController controller = MonacoEditorController(
          text:
              '@import "theme.css";\n'
              '.a { background: url("images/bg.png"); }\n',
          languageId: 'css',
        );
        final List<MonacoDocumentLink> result = await links.provideLinks(
          controller: controller,
        );
        expect(result, hasLength(2));
        expect(result.first.range, Range(1, 9, 1, 20));
        expect(result.first.target, 'file:///project/styles/theme.css');
        expect(result.last.range, Range(2, 22, 2, 37));
        expect(result.last.target, 'file:///project/styles/images/bg.png');
        controller.dispose();
      },
    );

    test('uses uriOf when it resolves, documentUri otherwise', () async {
      final CssLanguageService service = CssLanguageService();
      final Document model = Document.create('@import "theme.css";\n');
      final CssDocumentLinkProvider viaUriOf = CssDocumentLinkProvider(
        service,
        documentUri: 'file:///fallback/main.css',
        uriOf: (Document model) => 'file:///other/x.css',
      );
      final List<MonacoDocumentLink>? fromUriOf = await viaUriOf
          .provideDocumentLinks(model, token);
      expect(fromUriOf!.single.target, 'file:///other/theme.css');

      final CssDocumentLinkProvider fallback = CssDocumentLinkProvider(
        service,
        documentUri: 'file:///fallback/main.css',
        uriOf: (Document model) => null,
      );
      final List<MonacoDocumentLink>? fromFallback = await fallback
          .provideDocumentLinks(model, token);
      expect(fromFallback!.single.target, 'file:///fallback/theme.css');
    });

    test('defaults to file:///untitled.<languageId> without a URI', () async {
      final CssLanguageService css = CssLanguageService();
      final Document model = Document.create('@import "theme.css";\n');
      final List<MonacoDocumentLink>? cssLinks = await CssDocumentLinkProvider(
        css,
      ).provideDocumentLinks(model, token);
      expect(cssLinks!.single.target, 'file:///theme.css');

      final CssLanguageService scss = CssLanguageService(languageId: 'scss');
      final List<MonacoDocumentLink>? scssLinks = await CssDocumentLinkProvider(
        scss,
      ).provideDocumentLinks(model, token);
      expect(scssLinks!.single.target, 'file:///theme.css');
    });

    test('workspace helper builds a folder-based provider', () async {
      final CssLanguageService service = CssLanguageService();
      final CssDocumentLinkProvider provider = cssWorkspaceDocumentLinkProvider(
        service,
        documentUri: 'file:///project/styles/main.css',
        workspaceFolders: const <String>['file:///project'],
      );
      final Document model = Document.create('@import "/assets/a.css";\n');
      final List<MonacoDocumentLink>? result = await provider
          .provideDocumentLinks(model, token);
      expect(result!.single.target, 'file:///project/assets/a.css');
    });

    test(
      'SCSS provider applies path variations and drops sass: links',
      () async {
        final CssLanguageService service = CssLanguageService(
          languageId: 'scss',
          fileSystemProvider: _MemoryFileSystem(<String>{
            'file:///project/styles/_theme.scss',
          }),
        );
        final CssDocumentLinkProvider provider = CssDocumentLinkProvider(
          service,
          documentUri: 'file:///project/styles/main.scss',
          workspaceFolders: const <String>['file:///project'],
        );
        final Document model = Document.create(
          '@use "theme";\n@use "sass:math";\n',
        );
        final List<MonacoDocumentLink>? result = await provider
            .provideDocumentLinks(model, token);
        expect(result, hasLength(1));
        expect(result!.single.target, 'file:///project/styles/_theme.scss');
      },
    );

    test('honours the service importAliases fallback', () async {
      final CssLanguageService service = CssLanguageService(
        fileSystemProvider: _MemoryFileSystem(<String>{
          'file:///project/theme/vars.scss',
        }),
        importAliases: const <String, String>{'vars': 'theme/vars.scss'},
      );
      final CssDocumentLinkProvider provider = CssDocumentLinkProvider(
        service,
        documentUri: 'file:///project/styles/main.css',
        workspaceFolders: const <String>['file:///project'],
      );
      final Document model = Document.create('@import "vars";\n');
      final List<MonacoDocumentLink>? result = await provider
          .provideDocumentLinks(model, token);
      expect(result!.single.target, 'file:///project/theme/vars.scss');
    });

    test('cancelled token returns null', () async {
      final CancellationTokenSource source = CancellationTokenSource()
        ..cancel();
      final CssDocumentLinkProvider provider = CssDocumentLinkProvider(
        CssLanguageService(),
        documentUri: 'file:///project/styles/main.css',
      );
      final List<MonacoDocumentLink>? result = await provider
          .provideDocumentLinks(
            Document.create('@import "theme.css";\n'),
            source.token,
          );
      expect(result, isNull);
    });
  });
}
