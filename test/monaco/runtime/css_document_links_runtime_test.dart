// Runtime/host wiring for CSS / SCSS / LESS document links (MON-F-56).
//
// Upstream CSS language server reference:
//   * `extensions/css-language-features/server/src/cssServer.ts:261-271`
//     (`connection.onDocumentLinks` -> `findDocumentLinks2(document,
//     stylesheet, getDocumentContext(document.uri, workspaceFolders))`)
//   * `cssServer.ts:55-85` (workspace folders from `initialize`, rootPath
//     fallback)
//   * `utils/documentContext.ts` (`getDocumentContext`; port
//     `CssWorkspaceDocumentContext`)
//   * `vscode-css-languageservice` `cssLanguageService.js:59-63,93,98,103`
//     (`configure({ importAliases })`, `fileSystemProvider`)
//
// Covered:
//   * built-in css/scss/less provider registration through the runtime's
//     `MonacoLanguageServiceSet.documentLinks` registry (priority, opt-out,
//     live `configureCssDocumentLinks` rebuild, dispose cleanup, higher
//     priority provider override);
//   * per-model URI resolution through `MonacoLanguageRuntime.uriForModel`
//     (attached controller, `registerModel` registration, explicit
//     `registerModelUri`/`setModelUri`, `options.uriResolver`, no-URI
//     `file:///untitled.<languageId>` fallback);
//   * workspace folders (`workspaceRoot` default + `cssWorkspaceFolders`
//     override/normalization), `cssImportAliases` exact + prefix aliases,
//     `cssFileSystemProvider` SCSS path variations + `sass:` drop, and the
//     configure mutator for aliases/fileSystemProvider/workspaceFolders;
//   * model dispose/unregister guards and URI mapping cleanup.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_link.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css_document_links.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css_provider_bindings.dart';
import 'package:semi_design_flutter/src/monaco/runtime/runtime.dart';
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

class _FixedLinkProvider implements DocumentLinkProvider {
  _FixedLinkProvider(this.links);

  final List<MonacoDocumentLink> links;

  @override
  Future<List<MonacoDocumentLink>?> provideDocumentLinks(
    Document model,
    CancellationToken token,
  ) async => links;
}

MonacoEditorController _detachedController(Document model, String languageId) {
  return MonacoEditorController(model: model, languageId: languageId);
}

void main() {
  group('runtime CSS document-link registration', () {
    test('registers css/scss/less providers by default', () async {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
        options: const MonacoLanguageRuntimeOptions(
          workspaceRoot: '/workspace/project',
        ),
      );
      addTearDown(runtime.dispose);
      final CssDocumentLinksRuntimeBinding binding = runtime.cssDocumentLinks!;
      expect(binding.languageIds, const <String>['css', 'scss', 'less']);
      for (final String languageId in const <String>['css', 'scss', 'less']) {
        final List<DocumentLinkProvider> providers = runtime
            .services
            .documentLinks
            .registry
            .providersFor(languageId);
        expect(providers.whereType<CssDocumentLinkProvider>(), hasLength(1));
        final CssDocumentLinkProvider provider = binding.providerFor(
          languageId,
        )!;
        expect(providers, contains(provider));
        // The provider is bound to the runtime URI resolver, not a fixed URI.
        expect(provider.uriOf, isNotNull);
        expect(provider.documentUri, isNull);
        expect(provider.workspaceFolders, <String>[
          'file:///workspace/project/',
        ]);
        expect(provider.service.languageId, languageId);
        final LanguageFeatureEntry<DocumentLinkProvider> entry = runtime
            .services
            .documentLinks
            .registry
            .orderedEntriesFor(languageId)
            .single;
        expect(entry.priority, 0);
        // Upstream `css-language-features` is a builtin extension, so its
        // document selectors carry `isBuiltin: true`.
        expect(entry.isBuiltin, isTrue);
        expect(entry.provider, same(provider));
      }
      expect(
        runtime.services.documentLinks.registry.hasProvidersFor('html'),
        isFalse,
      );
    });

    test('disable option registers nothing and configure throws', () async {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
        options: const MonacoLanguageRuntimeOptions(
          enableCssDocumentLinks: false,
        ),
      );
      addTearDown(runtime.dispose);
      expect(runtime.cssDocumentLinks, isNull);
      for (final String languageId in const <String>['css', 'scss', 'less']) {
        expect(
          runtime.services.documentLinks.registry.hasProvidersFor(languageId),
          isFalse,
        );
      }
      expect(
        () => runtime.configureCssDocumentLinks(
          importAliases: const <String, String>{'vars': 'theme/vars.scss'},
        ),
        throwsStateError,
      );
    });

    test('cssPriority controls registered priority', () async {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
        options: const MonacoLanguageRuntimeOptions(cssPriority: 5),
      );
      addTearDown(runtime.dispose);
      for (final String languageId in const <String>['css', 'scss', 'less']) {
        expect(
          runtime.services.documentLinks.registry
              .orderedEntriesFor(languageId)
              .single
              .priority,
          5,
        );
      }
    });

    test('builtin CSS link providers sort after equal-priority non-builtin '
        'providers registered before the runtime', () async {
      // Upstream `LanguageFilter.isBuiltin` (`languageSelector.ts:20-24`) is
      // stamped from `extension.isBuiltin` (`extHostTypeConverters.ts:190-206`)
      // and de-prioritises builtin providers at equal priority
      // (`languageFeatureRegistry.ts:217-223`). The CSS link providers stand
      // in for the builtin `css-language-features` extension.
      final MonacoLanguageServiceSet services = MonacoLanguageServiceSet();
      final _FixedLinkProvider nonBuiltin = _FixedLinkProvider(
        const <MonacoDocumentLink>[],
      );
      services.documentLinks.registry.register(
        selector: const LanguageSelector.language('css'),
        provider: nonBuiltin,
        priority: 0,
      );
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
        services: services,
      );
      addTearDown(runtime.dispose);

      final List<LanguageFeatureEntry<DocumentLinkProvider>> entries = runtime
          .services
          .documentLinks
          .registry
          .orderedEntriesFor('css');
      expect(entries, hasLength(2));
      expect(entries.first.provider, same(nonBuiltin));
      expect(entries.first.isBuiltin, isFalse);
      expect(entries.first.priority, 0);
      expect(
        entries.last.provider,
        same(runtime.cssDocumentLinks!.providerFor('css')),
      );
      expect(entries.last.isBuiltin, isTrue);
      expect(entries.last.priority, 0);
      expect(runtime.cssDocumentLinks!.isBuiltin, isTrue);
    });

    test('cssBuiltin: false opts the CSS link providers out of builtin', () {
      final MonacoLanguageServiceSet services = MonacoLanguageServiceSet();
      final _FixedLinkProvider nonBuiltin = _FixedLinkProvider(
        const <MonacoDocumentLink>[],
      );
      services.documentLinks.registry.register(
        selector: const LanguageSelector.language('css'),
        provider: nonBuiltin,
        priority: 0,
      );
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
        options: const MonacoLanguageRuntimeOptions(cssBuiltin: false),
        services: services,
      );
      addTearDown(runtime.dispose);

      expect(runtime.cssDocumentLinks!.isBuiltin, isFalse);
      final List<LanguageFeatureEntry<DocumentLinkProvider>> entries = runtime
          .services
          .documentLinks
          .registry
          .orderedEntriesFor('css');
      expect(entries, hasLength(2));
      expect(entries.every((entry) => !entry.isBuiltin), isTrue);
      // Both are non-builtin now, so the runtime's later registration wins the
      // time tie-break (no builtin de-prioritisation).
      expect(
        entries.first.provider,
        same(runtime.cssDocumentLinks!.providerFor('css')),
      );
      expect(entries.last.provider, same(nonBuiltin));
      for (final String languageId in const <String>['scss', 'less']) {
        expect(
          runtime.services.documentLinks.registry
              .orderedEntriesFor(languageId)
              .single
              .isBuiltin,
          isFalse,
        );
      }
    });

    test('a higher-priority provider wins an overlapping CSS link', () async {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
        options: const MonacoLanguageRuntimeOptions(),
      );
      addTearDown(runtime.dispose);
      final MonacoEditorController controller = runtime.createController(
        text: '@import "theme.css";\n',
        languageId: 'css',
        uri: 'file:///project/styles/main.css',
      );
      addTearDown(controller.dispose);
      final MonacoDocumentLink override = MonacoDocumentLink(
        range: Range(1, 9, 1, 20),
        target: 'file:///override/theme.css',
      );
      final MonacoDisposable registration = runtime
          .services
          .documentLinks
          .registry
          .register(
            selector: const LanguageSelector.language('css'),
            provider: _FixedLinkProvider(<MonacoDocumentLink>[override]),
            priority: 100,
          );
      addTearDown(registration);
      final List<MonacoDocumentLink> links = await runtime
          .services
          .documentLinks
          .provideLinks(controller: controller);
      expect(links.single.target, 'file:///override/theme.css');
    });

    test('dispose unregisters the CSS link providers', () async {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime();
      final MonacoEditorController controller = runtime.createController(
        text: 'a {}\n',
        languageId: 'css',
      );
      addTearDown(controller.dispose);
      expect(
        runtime.services.documentLinks.registry.hasProvidersFor('css'),
        isTrue,
      );
      final CssDocumentLinksRuntimeBinding cssBinding =
          runtime.cssDocumentLinks!;
      await runtime.dispose();
      expect(runtime.cssDocumentLinks, isNull);
      expect(cssBinding.isDisposed, isTrue);
      for (final String languageId in const <String>['css', 'scss', 'less']) {
        expect(
          runtime.services.documentLinks.registry.hasProvidersFor(languageId),
          isFalse,
        );
      }
      expect(
        () => runtime.configureCssDocumentLinks(
          importAliases: const <String, String>{},
        ),
        throwsStateError,
      );
      // Idempotent.
      cssBinding.dispose();
      expect(
        () => cssBinding.configure(importAliases: const <String, String>{}),
        throwsStateError,
      );
    });
  });

  group('attached model URI', () {
    test('uriForModel feeds link targets and workspaceRoot folder', () async {
      final _MemoryFileSystem fs = _MemoryFileSystem(<String>{
        'file:///workspace/project/styles/theme.css',
        'file:///workspace/project/styles/images/bg.png',
      });
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
        options: MonacoLanguageRuntimeOptions(
          workspaceRoot: '/workspace/project',
          cssFileSystemProvider: fs,
        ),
      );
      final MonacoEditorController controller = runtime.createController(
        text:
            '@import "theme.css";\n'
            '.a { background: url("images/bg.png"); }\n',
        languageId: 'css',
        documentName: 'styles/main.css',
      );
      addTearDown(() async {
        await runtime.dispose();
        controller.dispose();
      });
      const String documentUri = 'file:///workspace/project/styles/main.css';
      expect(runtime.uriForModel(controller.model), documentUri);
      expect(
        runtime.cssDocumentLinks!.providerFor('css')!.uriOf!(controller.model),
        documentUri,
      );
      final List<MonacoDocumentLink> links = await runtime
          .services
          .documentLinks
          .provideLinks(controller: controller);
      expect(
        links.map((MonacoDocumentLink link) => link.target).toList(),
        <String>[
          'file:///workspace/project/styles/theme.css',
          'file:///workspace/project/styles/images/bg.png',
        ],
      );
    });

    test(
      'cssWorkspaceFolders override workspaceRoot and are normalized',
      () async {
        final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
          options: const MonacoLanguageRuntimeOptions(
            workspaceRoot: '/workspace/project',
            cssWorkspaceFolders: <String>['file:///first', '/workspace/second'],
          ),
        );
        final MonacoEditorController controller = runtime.createController(
          text: '@import "/assets/a.css";\n',
          languageId: 'css',
          uri: 'file:///workspace/second/styles/main.css',
        );
        addTearDown(() async {
          await runtime.dispose();
          controller.dispose();
        });
        expect(runtime.cssDocumentLinks!.workspaceFolders, const <String>[
          'file:///first/',
          'file:///workspace/second/',
        ]);
        final List<MonacoDocumentLink> links = await runtime
            .services
            .documentLinks
            .provideLinks(controller: controller);
        expect(links.single.target, 'file:///workspace/second/assets/a.css');
      },
    );

    test('no workspace root means no workspace folders', () async {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime();
      addTearDown(runtime.dispose);
      expect(runtime.cssDocumentLinks!.workspaceFolders, isEmpty);
      expect(runtime.workspaceRootUri, isNull);
    });

    test('no URI falls back to file:///untitled.<languageId>', () async {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime();
      final Document model = Document.create('@import "theme.css";\n');
      final MonacoEditorController controller = _detachedController(
        model,
        'css',
      );
      addTearDown(() async {
        await runtime.dispose();
        controller.dispose();
        model.dispose();
      });
      expect(runtime.uriForModel(model), isNull);
      final CssDocumentLinkProvider provider = runtime.cssDocumentLinks!
          .providerFor('css')!;
      expect(provider.documentUri, isNull);
      expect(provider.uriOf!(model), isNull);
      final List<MonacoDocumentLink> links = await runtime
          .services
          .documentLinks
          .provideLinks(controller: controller);
      expect(links.single.target, 'file:///theme.css');
    });
  });

  group('explicit / registered model URI registry', () {
    test('registerModelUri / setModelUri / unregisterModelUri', () async {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime();
      final Document model = Document.create('@import "theme.css";\n');
      final MonacoEditorController controller = _detachedController(
        model,
        'css',
      );
      addTearDown(() async {
        await runtime.dispose();
        controller.dispose();
        model.dispose();
      });
      expect(runtime.uriForModel(model), isNull);
      expect(
        runtime.registerModelUri(model, '  file:///explicit/styles/main.css  '),
        'file:///explicit/styles/main.css',
      );
      expect(runtime.uriForModel(model), 'file:///explicit/styles/main.css');
      List<MonacoDocumentLink> links = await runtime.services.documentLinks
          .provideLinks(controller: controller);
      expect(links.single.target, 'file:///explicit/styles/theme.css');

      expect(
        runtime.setModelUri(model, 'file:///other/main.css'),
        'file:///other/main.css',
      );
      expect(runtime.uriForModel(model), 'file:///other/main.css');
      links = await runtime.services.documentLinks.provideLinks(
        controller: controller,
      );
      expect(links.single.target, 'file:///other/theme.css');

      expect(runtime.setModelUri(model, null), isNull);
      expect(runtime.uriForModel(model), isNull);
      links = await runtime.services.documentLinks.provideLinks(
        controller: controller,
      );
      expect(links.single.target, 'file:///theme.css');

      expect(
        runtime.registerModelUri(model, 'file:///again/styles/main.css'),
        'file:///again/styles/main.css',
      );
      expect(runtime.unregisterModelUri(model), isTrue);
      expect(runtime.unregisterModelUri(model), isFalse);
      expect(runtime.uriForModel(model), isNull);
    });

    test('registerModel URI is visible through uriForModel', () async {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime();
      final Document model = Document.create('@import "theme.css";\n');
      final MonacoEditorController controller = _detachedController(
        model,
        'css',
      );
      addTearDown(() async {
        await runtime.dispose();
        controller.dispose();
        model.dispose();
      });
      expect(
        runtime.registerModel(
          model,
          uri: 'file:///registered/styles/main.css',
          languageId: 'css',
        ),
        'file:///registered/styles/main.css',
      );
      expect(runtime.uriForModel(model), 'file:///registered/styles/main.css');
      expect(
        runtime.uriForRegisteredModel(model),
        'file:///registered/styles/main.css',
      );
      List<MonacoDocumentLink> links = await runtime.services.documentLinks
          .provideLinks(controller: controller);
      expect(links.single.target, 'file:///registered/styles/theme.css');
      expect(runtime.unregisterModel(model), isTrue);
      expect(runtime.uriForModel(model), isNull);
      expect(runtime.uriForRegisteredModel(model), isNull);
      links = await runtime.services.documentLinks.provideLinks(
        controller: controller,
      );
      expect(links.single.target, 'file:///theme.css');
    });

    test(
      'explicit URI before attach is consumed by createController',
      () async {
        final MonacoLanguageRuntime runtime = MonacoLanguageRuntime();
        final Document model = Document.create('@import "theme.css";\n');
        runtime.setModelUri(model, 'file:///pre/styles/main.css');
        final MonacoEditorController controller = runtime.createController(
          model: model,
          languageId: 'css',
        );
        addTearDown(() async {
          await runtime.dispose();
          controller.dispose();
          model.dispose();
        });
        expect(controller.documentUri, 'file:///pre/styles/main.css');
        expect(
          runtime.bindingForModel(model)!.uri,
          'file:///pre/styles/main.css',
        );
        expect(runtime.uriForModel(model), 'file:///pre/styles/main.css');
        final List<MonacoDocumentLink> links = await runtime
            .services
            .documentLinks
            .provideLinks(controller: controller);
        expect(links.single.target, 'file:///pre/styles/theme.css');
      },
    );

    test('uriResolver option is consulted for an untracked model', () async {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
        options: MonacoLanguageRuntimeOptions(
          uriResolver: (Document model, String? documentName) =>
              'file:///resolved/styles/main.css',
        ),
      );
      final Document model = Document.create('@import "theme.css";\n');
      final MonacoEditorController controller = _detachedController(
        model,
        'css',
      );
      addTearDown(() async {
        await runtime.dispose();
        controller.dispose();
        model.dispose();
      });
      expect(runtime.uriForModel(model), 'file:///resolved/styles/main.css');
      final List<MonacoDocumentLink> links = await runtime
          .services
          .documentLinks
          .provideLinks(controller: controller);
      expect(links.single.target, 'file:///resolved/styles/theme.css');
    });

    test('URI guards: attached, registered, duplicate, empty', () async {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime();
      final MonacoEditorController attached = runtime.createController(
        text: 'a {}\n',
        languageId: 'css',
      );
      final Document registered = Document.create('b {}\n');
      final Document first = Document.create('c {}\n');
      final Document second = Document.create('d {}\n');
      addTearDown(() async {
        await runtime.dispose();
        attached.dispose();
        registered.dispose();
        first.dispose();
        second.dispose();
      });
      expect(
        () =>
            runtime.registerModelUri(attached.model, 'file:///x/attached.css'),
        throwsStateError,
      );
      runtime.registerModel(
        registered,
        uri: 'file:///reg/registered.css',
        languageId: 'css',
      );
      expect(
        () => runtime.registerModelUri(registered, 'file:///x/registered.css'),
        throwsStateError,
      );
      expect(
        runtime.registerModelUri(first, 'file:///dup/a.css'),
        'file:///dup/a.css',
      );
      expect(
        () => runtime.registerModelUri(second, 'file:///DUP/A.CSS'),
        throwsStateError,
      );
      expect(
        () => runtime.registerModelUri(second, 'file:///reg/registered.css'),
        throwsStateError,
      );
      expect(
        () => runtime.registerModelUri(second, '   '),
        throwsArgumentError,
      );
      // Re-mapping the same model to a new URI is allowed.
      expect(
        runtime.registerModelUri(first, 'file:///dup/b.css'),
        'file:///dup/b.css',
      );
      expect(runtime.uriForModel(first), 'file:///dup/b.css');
      expect(
        runtime.setModelUri(second, 'file:///dup/c.css'),
        'file:///dup/c.css',
      );
      await runtime.dispose();
      expect(
        () => runtime.registerModelUri(second, 'file:///after/dispose.css'),
        throwsStateError,
      );
      expect(runtime.uriForModel(first), isNull);
      expect(runtime.uriForModel(second), isNull);
    });

    test('model dispose drops explicit / registered URI mappings', () async {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime();
      final Document explicit = Document.create('a {}\n');
      final Document registered = Document.create('b {}\n');
      runtime.registerModelUri(explicit, 'file:///explicit/a.css');
      runtime.registerModel(
        registered,
        uri: 'file:///registered/b.css',
        languageId: 'css',
      );
      expect(runtime.uriForModel(explicit), 'file:///explicit/a.css');
      expect(runtime.uriForModel(registered), 'file:///registered/b.css');
      explicit.dispose();
      expect(runtime.uriForModel(explicit), isNull);
      expect(
        () => runtime.registerModelUri(explicit, 'file:///explicit/b.css'),
        throwsStateError,
      );
      registered.dispose();
      expect(runtime.uriForRegisteredModel(registered), isNull);
      expect(runtime.uriForModel(registered), isNull);
      expect(runtime.registeredModels, isEmpty);
      await runtime.dispose();
    });
  });

  group('SCSS / LESS and CSS settings', () {
    test(
      'SCSS path variations via cssFileSystemProvider, sass: dropped',
      () async {
        final _MemoryFileSystem fs = _MemoryFileSystem(<String>{
          'file:///workspace/project/styles/_theme.scss',
        });
        final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
          options: MonacoLanguageRuntimeOptions(
            workspaceRoot: '/workspace/project',
            cssFileSystemProvider: fs,
          ),
        );
        final MonacoEditorController controller = runtime.createController(
          text: '@use "theme";\n@use "sass:math";\n',
          languageId: 'scss',
          documentName: 'styles/main.scss',
        );
        addTearDown(() async {
          await runtime.dispose();
          controller.dispose();
        });
        expect(
          runtime.uriForModel(controller.model),
          'file:///workspace/project/styles/main.scss',
        );
        final List<MonacoDocumentLink> links = await runtime
            .services
            .documentLinks
            .provideLinks(controller: controller);
        expect(links, hasLength(1));
        expect(
          links.single.target,
          'file:///workspace/project/styles/_theme.scss',
        );
        expect(fs.statCalls, isNotEmpty);
      },
    );

    test('cssImportAliases exact and prefix aliases', () async {
      final _MemoryFileSystem fs = _MemoryFileSystem(<String>{
        'file:///workspace/project/theme/vars.scss',
        'file:///workspace/project/src/imports/a.css',
      });
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
        options: MonacoLanguageRuntimeOptions(
          workspaceRoot: '/workspace/project',
          cssFileSystemProvider: fs,
          cssImportAliases: const <String, String>{
            'vars': 'theme/vars.scss',
            '@imports/': 'src/imports/',
          },
        ),
      );
      final MonacoEditorController controller = runtime.createController(
        text: '@import "vars";\n@import "@imports/a.css";\n',
        languageId: 'css',
        documentName: 'styles/main.css',
      );
      addTearDown(() async {
        await runtime.dispose();
        controller.dispose();
      });
      final List<MonacoDocumentLink> links = await runtime
          .services
          .documentLinks
          .provideLinks(controller: controller);
      expect(
        links.map((MonacoDocumentLink link) => link.target).toList(),
        <String>[
          'file:///workspace/project/theme/vars.scss',
          'file:///workspace/project/src/imports/a.css',
        ],
      );
      expect(
        runtime.cssDocumentLinks!.importAliases.keys,
        containsAll(<String>['vars', '@imports/']),
      );
    });

    test('configureCssDocumentLinks replaces importAliases', () async {
      final _MemoryFileSystem fs = _MemoryFileSystem(<String>{
        'file:///workspace/project/theme/vars.scss',
        'file:///workspace/project/other/vars.scss',
      });
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
        options: MonacoLanguageRuntimeOptions(
          workspaceRoot: '/workspace/project',
          cssFileSystemProvider: fs,
          cssImportAliases: const <String, String>{'vars': 'theme/vars.scss'},
        ),
      );
      final MonacoEditorController controller = runtime.createController(
        text: '@import "vars";\n',
        languageId: 'css',
        documentName: 'styles/main.css',
      );
      addTearDown(() async {
        await runtime.dispose();
        controller.dispose();
      });
      Future<String?> target() async {
        final List<MonacoDocumentLink> links = await runtime
            .services
            .documentLinks
            .provideLinks(controller: controller);
        return links.single.target;
      }

      expect(await target(), 'file:///workspace/project/theme/vars.scss');
      final CssDocumentLinkProvider before = runtime.cssDocumentLinks!
          .providerFor('css')!;
      runtime.configureCssDocumentLinks(
        importAliases: const <String, String>{'vars': 'other/vars.scss'},
      );
      final CssDocumentLinkProvider after = runtime.cssDocumentLinks!
          .providerFor('css')!;
      expect(after, isNot(same(before)));
      expect(
        runtime.services.documentLinks.registry
            .providersFor('css')
            .whereType<CssDocumentLinkProvider>(),
        hasLength(1),
      );
      expect(runtime.cssDocumentLinks!.importAliases, const <String, String>{
        'vars': 'other/vars.scss',
      });
      expect(await target(), 'file:///workspace/project/other/vars.scss');

      // An empty map clears the aliases (passing null would leave them).
      runtime.configureCssDocumentLinks(
        importAliases: const <String, String>{},
      );
      expect(runtime.cssDocumentLinks!.importAliases, isEmpty);
      expect(await target(), 'file:///workspace/project/styles/vars');
    });

    test(
      'configureCssDocumentLinks replaces and clears fileSystemProvider',
      () async {
        final _MemoryFileSystem fs = _MemoryFileSystem(<String>{
          'file:///workspace/project/styles/_theme.scss',
        });
        final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
          options: const MonacoLanguageRuntimeOptions(
            workspaceRoot: '/workspace/project',
          ),
        );
        final MonacoEditorController controller = runtime.createController(
          text: '@use "theme";\n',
          languageId: 'scss',
          documentName: 'styles/main.scss',
        );
        addTearDown(() async {
          await runtime.dispose();
          controller.dispose();
        });
        Future<String?> target() async {
          final List<MonacoDocumentLink> links = await runtime
              .services
              .documentLinks
              .provideLinks(controller: controller);
          return links.single.target;
        }

        expect(await target(), 'file:///workspace/project/styles/theme');
        runtime.configureCssDocumentLinks(fileSystemProvider: fs);
        expect(runtime.cssDocumentLinks!.fileSystemProvider, same(fs));
        expect(await target(), 'file:///workspace/project/styles/_theme.scss');
        runtime.configureCssDocumentLinks(clearFileSystemProvider: true);
        expect(runtime.cssDocumentLinks!.fileSystemProvider, isNull);
        expect(await target(), 'file:///workspace/project/styles/theme');
        expect(
          () => runtime.configureCssDocumentLinks(
            fileSystemProvider: fs,
            clearFileSystemProvider: true,
          ),
          throwsArgumentError,
        );
      },
    );

    test('configureCssDocumentLinks replaces workspaceFolders', () async {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
        options: const MonacoLanguageRuntimeOptions(
          workspaceRoot: '/workspace/project',
        ),
      );
      final MonacoEditorController controller = runtime.createController(
        text: '@import "/assets/a.css";\n',
        languageId: 'css',
        uri: 'file:///workspace/project/sub/styles/main.css',
      );
      addTearDown(() async {
        await runtime.dispose();
        controller.dispose();
      });
      Future<String?> target() async {
        final List<MonacoDocumentLink> links = await runtime
            .services
            .documentLinks
            .provideLinks(controller: controller);
        return links.single.target;
      }

      expect(await target(), 'file:///workspace/project/assets/a.css');
      runtime.configureCssDocumentLinks(
        workspaceFolders: const <String>['/workspace/project/sub'],
      );
      expect(runtime.cssDocumentLinks!.workspaceFolders, const <String>[
        'file:///workspace/project/sub/',
      ]);
      expect(await target(), 'file:///workspace/project/sub/assets/a.css');
    });
  });

  group('CssDocumentLinksRuntimeBinding direct use', () {
    test('registers selected language ids, priority and disposes', () async {
      final DocumentLinkService links = DocumentLinkService();
      final CssDocumentLinksRuntimeBinding binding =
          CssDocumentLinksRuntimeBinding(
            documentLinks: links,
            uriOf: (Document model) => 'file:///direct/styles/main.css',
            workspaceFolders: const <String>['file:///direct'],
            languageIds: const <String>['css'],
            priority: 7,
          );
      final Document model = Document.create('@import "theme.css";\n');
      final MonacoEditorController controller = _detachedController(
        model,
        'css',
      );
      addTearDown(() {
        controller.dispose();
        model.dispose();
        binding.dispose();
      });
      expect(binding.providers.keys, const <String>['css']);
      expect(links.registry.hasProvidersFor('css'), isTrue);
      expect(links.registry.hasProvidersFor('scss'), isFalse);
      final LanguageFeatureEntry<DocumentLinkProvider> entry = links.registry
          .orderedEntriesFor('css')
          .single;
      expect(entry.priority, 7);
      expect(entry.provider, same(binding.providerFor('css')));
      final List<MonacoDocumentLink> result = await links.provideLinks(
        controller: controller,
      );
      expect(result.single.target, 'file:///direct/styles/theme.css');
      binding.dispose();
      expect(links.registry.hasProvidersFor('css'), isFalse);
      expect(binding.isDisposed, isTrue);
      binding.dispose();
    });
  });
}
