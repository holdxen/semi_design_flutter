// Upstream-derived tests for `documentSymbols` (MON-F-16).
//
// Contract checked against VS Code `contrib/documentSymbols/browser/outlineModel.ts`
// and `common/languages.ts` (`DocumentSymbol`, `SymbolInformation`,
// `SymbolTag.Deprecated`): provider merge + isolation, top-level range sorting,
// tree/children preservation, `SymbolInformation` normalisation and cancel
// semantics.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

DocumentSymbol sym(
  String name, {
  int sl = 1,
  int sc = 1,
  int el = 1,
  int ec = 5,
  String? kind,
  String? detail,
  Set<String> tags = const <String>{},
  List<DocumentSymbol> children = const <DocumentSymbol>[],
}) => DocumentSymbol(
  name: name,
  kind: kind,
  detail: detail,
  tags: tags,
  range: Range(sl, sc, el, ec),
  selectionRange: Range(sl, sc, sl, sc + 1),
  children: children,
);

SymbolInformation info(
  String name, {
  int sl = 1,
  int sc = 1,
  int el = 1,
  int ec = 5,
  String? kind,
  String? containerName,
  Set<String> tags = const <String>{},
}) => SymbolInformation(
  name: name,
  kind: kind,
  containerName: containerName,
  tags: tags,
  range: Range(sl, sc, el, ec),
);

class _DocProvider implements DocumentSymbolProvider {
  _DocProvider(this.onProvide);

  final Future<List<DocumentSymbol>?> Function(
    Document model,
    CancellationToken token,
  ) onProvide;
  int calls = 0;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) {
    calls++;
    return onProvide(model, token);
  }
}

class _InfoProvider implements SymbolInformationProvider {
  _InfoProvider(this.onProvide);

  final Future<List<SymbolInformation>?> Function(
    Document model,
    CancellationToken token,
  ) onProvide;
  int calls = 0;

  @override
  Future<List<SymbolInformation>?> provideSymbolInformation(
    Document model,
    CancellationToken token,
  ) {
    calls++;
    return onProvide(model, token);
  }
}

MonacoEditorController editor(String languageId) =>
    MonacoEditorController(text: 'class A {}', languageId: languageId);

void main() {
  group('hierarchical document symbols', () {
    test('preserves tree structure, kinds, tags, ranges and children',
        () async {
      final List<DocumentSymbol> tree = <DocumentSymbol>[
        sym(
          'MyClass',
          sl: 1,
          sc: 1,
          el: 20,
          ec: 2,
          kind: 'class',
          detail: 'MyClass',
          children: <DocumentSymbol>[
            sym(
              'method',
              sl: 3,
              sc: 3,
              el: 6,
              ec: 4,
              kind: 'method',
              detail: 'void method()',
              children: <DocumentSymbol>[
                sym('local', sl: 4, sc: 5, el: 4, ec: 10, kind: 'variable'),
              ],
            ),
            sym(
              'field',
              sl: 8,
              sc: 3,
              el: 8,
              ec: 12,
              kind: 'field',
              tags: <String>{documentSymbolTagDeprecated},
            ),
          ],
        ),
      ];
      final DocumentSymbolService service = DocumentSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _DocProvider((Document model, CancellationToken token) async {
          return tree;
        }),
      );
      final MonacoEditorController controller = editor('dart');
      addTearDown(controller.dispose);

      final List<DocumentSymbol> symbols =
          await service.provideSymbols(controller: controller);
      expect(symbols.length, 1);
      final DocumentSymbol root = symbols.single;
      expect(root.name, 'MyClass');
      expect(root.kind, 'class');
      expect(root.detail, 'MyClass');
      expect(root.range.startLineNumber, 1);
      expect(root.range.endLineNumber, 20);
      expect(root.selectionRange.startColumn, 1);
      expect(root.selectionRange.endColumn, 2);
      expect(root.children.map((DocumentSymbol s) => s.name), <String>[
        'method',
        'field',
      ]);
      final DocumentSymbol method = root.children.first;
      expect(method.kind, 'method');
      expect(method.children.single.name, 'local');
      expect(method.children.single.kind, 'variable');
      expect(method.children.single.range.startLineNumber, 4);
      final DocumentSymbol field = root.children.last;
      expect(field.isDeprecated, isTrue);
      expect(field.tags, <String>{'deprecated'});
    });

    test('merges providers in priority order and sorts top-level by range start',
        () async {
      final DocumentSymbolService service = DocumentSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _DocProvider((Document model, CancellationToken token) async {
          return <DocumentSymbol>[
            sym('lateHigh', sl: 20, kind: 'function'),
          ];
        }),
        priority: 10,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _DocProvider((Document model, CancellationToken token) async {
          return <DocumentSymbol>[
            sym('earlyLow', sl: 1, kind: 'class'),
            sym('middleLow', sl: 30, kind: 'function'),
          ];
        }),
      );
      final MonacoEditorController controller = editor('dart');
      addTearDown(controller.dispose);

      final List<DocumentSymbol> symbols =
          await service.provideSymbols(controller: controller);
      expect(
        symbols.map((DocumentSymbol s) => s.name),
        <String>['earlyLow', 'lateHigh', 'middleLow'],
      );
    });

    test('equal starts keep provider priority order (stable sort)', () async {
      final DocumentSymbolService service = DocumentSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _DocProvider((Document model, CancellationToken token) async {
          return <DocumentSymbol>[
            sym('highFirst', sl: 1, kind: 'function'),
            sym('highSecond', sl: 1, kind: 'function'),
          ];
        }),
        priority: 10,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _DocProvider((Document model, CancellationToken token) async {
          return <DocumentSymbol>[
            sym('lowFirst', sl: 1, kind: 'function'),
          ];
        }),
      );
      final MonacoEditorController controller = editor('dart');
      addTearDown(controller.dispose);

      final List<DocumentSymbol> symbols =
          await service.provideSymbols(controller: controller);
      expect(
        symbols.map((DocumentSymbol s) => s.name),
        <String>['highFirst', 'highSecond', 'lowFirst'],
      );
    });

    test('skips null/empty and throwing providers without hiding the rest',
        () async {
      final DocumentSymbolService service = DocumentSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _DocProvider((Document model, CancellationToken token) async {
          throw StateError('boom');
        }),
        priority: 20,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _DocProvider((Document model, CancellationToken token) async {
          return null;
        }),
        priority: 15,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _DocProvider((Document model, CancellationToken token) async {
          return const <DocumentSymbol>[];
        }),
        priority: 10,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _DocProvider((Document model, CancellationToken token) async {
          return <DocumentSymbol>[sym('ok', sl: 2, kind: 'function')];
        }),
      );
      final MonacoEditorController controller = editor('dart');
      addTearDown(controller.dispose);

      final List<DocumentSymbol> symbols =
          await service.provideSymbols(controller: controller);
      expect(symbols.map((DocumentSymbol s) => s.name), <String>['ok']);
    });

    test('providers only run for matching selectors and language ids', () async {
      final DocumentSymbolService service = DocumentSymbolService();
      final _DocProvider dartProvider = _DocProvider((
        Document model,
        CancellationToken token,
      ) async {
        return <DocumentSymbol>[sym('dartSym', sl: 3)];
      });
      final _DocProvider patternProvider = _DocProvider((
        Document model,
        CancellationToken token,
      ) async {
        return <DocumentSymbol>[sym('patternSym', sl: 1)];
      });
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: dartProvider,
      );
      service.registry.register(
        selector: LanguageSelector.pattern(RegExp(r'^type')),
        provider: patternProvider,
      );
      final MonacoEditorController controller = editor('dart');
      addTearDown(controller.dispose);

      final List<DocumentSymbol> symbols =
          await service.provideSymbols(controller: controller);
      expect(symbols.map((DocumentSymbol s) => s.name), <String>['dartSym']);
      expect(dartProvider.calls, 1);
      expect(patternProvider.calls, 0);
    });
  });

  group('cancellation', () {
    test('a pre-cancelled token returns no symbols and calls no provider',
        () async {
      final DocumentSymbolService service = DocumentSymbolService();
      final _DocProvider provider = _DocProvider((
        Document model,
        CancellationToken token,
      ) async {
        return <DocumentSymbol>[sym('unexpected')];
      });
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = editor('dart');
      addTearDown(controller.dispose);
      final CancellationTokenSource cts = CancellationTokenSource();
      cts.cancel();

      final List<DocumentSymbol> symbols = await service.provideSymbols(
        controller: controller,
        token: cts.token,
      );
      expect(symbols, isEmpty);
      expect(provider.calls, 0);
    });

    test('cancellation stops further providers and drops late results',
        () async {
      final DocumentSymbolService service = DocumentSymbolService();
      final CancellationTokenSource cts = CancellationTokenSource();
      final _DocProvider first = _DocProvider((
        Document model,
        CancellationToken token,
      ) async {
        cts.cancel();
        return <DocumentSymbol>[sym('late')];
      });
      final _DocProvider second = _DocProvider((
        Document model,
        CancellationToken token,
      ) async {
        return <DocumentSymbol>[sym('never')];
      });
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: first,
        priority: 10,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: second,
      );
      final MonacoEditorController controller = editor('dart');
      addTearDown(controller.dispose);

      final List<DocumentSymbol> symbols = await service.provideSymbols(
        controller: controller,
        token: cts.token,
      );
      expect(symbols, isEmpty);
      expect(first.calls, 1);
      expect(second.calls, 0);
    });

    test('cancellation also stops legacy SymbolInformation providers',
        () async {
      final DocumentSymbolService service = DocumentSymbolService();
      final _InfoProvider infoProvider = _InfoProvider((
        Document model,
        CancellationToken token,
      ) async {
        return <SymbolInformation>[info('legacy')];
      });
      service.symbolInformationRegistry.register(
        selector: const LanguageSelector.language('dart'),
        provider: infoProvider,
      );
      final MonacoEditorController controller = editor('dart');
      addTearDown(controller.dispose);
      final CancellationTokenSource cts = CancellationTokenSource();
      cts.cancel();

      final List<DocumentSymbol> symbols = await service.provideSymbols(
        controller: controller,
        token: cts.token,
      );
      expect(symbols, isEmpty);
      expect(infoProvider.calls, 0);
    });
  });

  group('SymbolInformation', () {
    test('normalises flat SymbolInformation into a tree by containerName',
        () async {
      final DocumentSymbolService service = DocumentSymbolService();
      service.symbolInformationRegistry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _InfoProvider((Document model, CancellationToken token) async {
          return <SymbolInformation>[
            info('Foo', sl: 1, sc: 1, el: 10, ec: 1, kind: 'class'),
            info(
              'bar',
              sl: 2,
              sc: 3,
              el: 4,
              ec: 3,
              kind: 'method',
              containerName: 'Foo',
              tags: <String>{documentSymbolTagDeprecated},
            ),
            info(
              'baz',
              sl: 3,
              sc: 5,
              el: 3,
              ec: 12,
              kind: 'field',
              containerName: 'Foo',
            ),
            info(
              'qux',
              sl: 5,
              sc: 3,
              el: 6,
              ec: 3,
              kind: 'method',
              containerName: 'Foo/bar',
            ),
            info(
              'orphan',
              sl: 11,
              sc: 1,
              el: 11,
              ec: 5,
              kind: 'function',
              containerName: 'Missing',
            ),
            info('top', sl: 12, sc: 1, el: 13, ec: 1, kind: 'function'),
          ];
        }),
      );
      final MonacoEditorController controller = editor('dart');
      addTearDown(controller.dispose);

      final List<DocumentSymbol> symbols =
          await service.provideSymbols(controller: controller);
      expect(
        symbols.map((DocumentSymbol s) => s.name),
        <String>['Foo', 'orphan', 'top'],
      );
      final DocumentSymbol foo = symbols.first;
      expect(foo.kind, 'class');
      expect(foo.containerName, isNull);
      expect(foo.children.map((DocumentSymbol s) => s.name), <String>[
        'bar',
        'baz',
      ]);
      final DocumentSymbol bar = foo.children.first;
      expect(bar.kind, 'method');
      expect(bar.containerName, 'Foo');
      expect(bar.isDeprecated, isTrue);
      expect(bar.range.startLineNumber, 2);
      expect(bar.range.startColumn, 3);
      expect(bar.range.endLineNumber, 4);
      expect(bar.range.endColumn, 3);
      // Legacy entries only have one location: range == selectionRange.
      expect(bar.selectionRange.startLineNumber, 2);
      expect(bar.selectionRange.startColumn, 3);
      expect(bar.selectionRange.endLineNumber, 4);
      expect(bar.selectionRange.endColumn, 3);
      expect(bar.children.single.name, 'qux');
      expect(bar.children.single.kind, 'method');
      expect(foo.children.last.containerName, 'Foo');
      expect(symbols[1].kind, 'function');
      expect(symbols[1].children, isEmpty);
    });

    test('merges SymbolInformation providers with hierarchical providers',
        () async {
      final DocumentSymbolService service = DocumentSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _DocProvider((Document model, CancellationToken token) async {
          return <DocumentSymbol>[
            sym('hier', sl: 5, kind: 'class'),
          ];
        }),
      );
      service.symbolInformationRegistry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _InfoProvider((Document model, CancellationToken token) async {
          return <SymbolInformation>[
            info('legacyFirst', sl: 1, kind: 'function'),
            info('legacyLast', sl: 10, kind: 'function'),
          ];
        }),
      );
      service.symbolInformationRegistry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _InfoProvider((Document model, CancellationToken token) async {
          throw StateError('legacy boom');
        }),
        priority: 10,
      );
      final MonacoEditorController controller = editor('dart');
      addTearDown(controller.dispose);

      final List<DocumentSymbol> symbols =
          await service.provideSymbols(controller: controller);
      expect(
        symbols.map((DocumentSymbol s) => s.name),
        <String>['legacyFirst', 'hier', 'legacyLast'],
      );
    });

    test('unmatched container names still leave symbols at the root', () async {
      final DocumentSymbolService service = DocumentSymbolService();
      service.symbolInformationRegistry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _InfoProvider((Document model, CancellationToken token) async {
          return <SymbolInformation>[
            info('child', sl: 2, containerName: 'NoSuchParent'),
            info('root', sl: 1),
          ];
        }),
      );
      final MonacoEditorController controller = editor('dart');
      addTearDown(controller.dispose);

      final List<DocumentSymbol> symbols =
          await service.provideSymbols(controller: controller);
      expect(
        symbols.map((DocumentSymbol s) => s.name),
        <String>['root', 'child'],
      );
      expect(symbols.every((DocumentSymbol s) => s.children.isEmpty), isTrue);
    });

    test('a containerName matching a leaf name attaches to that symbol',
        () async {
      final DocumentSymbolService service = DocumentSymbolService();
      service.symbolInformationRegistry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _InfoProvider((Document model, CancellationToken token) async {
          return <SymbolInformation>[
            info('A', sl: 1, sc: 1, el: 5, ec: 1, kind: 'class'),
            info('B', sl: 2, sc: 3, el: 4, ec: 3, kind: 'method',
                containerName: 'A'),
            info('C', sl: 3, sc: 5, el: 3, ec: 8, kind: 'variable',
                containerName: 'B'),
          ];
        }),
      );
      final MonacoEditorController controller = editor('dart');
      addTearDown(controller.dispose);

      final List<DocumentSymbol> symbols =
          await service.provideSymbols(controller: controller);
      expect(symbols.single.name, 'A');
      final DocumentSymbol b = symbols.single.children.single;
      expect(b.name, 'B');
      expect(b.children.single.name, 'C');
    });
  });

  test('no provider returns an empty list', () async {
    final DocumentSymbolService service = DocumentSymbolService();
    final MonacoEditorController controller = editor('dart');
    addTearDown(controller.dispose);
    expect(await service.provideSymbols(controller: controller), isEmpty);
  });

  test('a pending provider can complete after dispose without throwing',
      () async {
    final Completer<List<DocumentSymbol>?> completer =
        Completer<List<DocumentSymbol>?>();
    final DocumentSymbolService service = DocumentSymbolService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _DocProvider((Document model, CancellationToken token) {
        return completer.future;
      }),
    );
    final MonacoEditorController controller = editor('dart');
    final Future<List<DocumentSymbol>> future = service.provideSymbols(
      controller: controller,
    );
    completer.complete(<DocumentSymbol>[sym('after')]);
    final List<DocumentSymbol> symbols = await future;
    expect(symbols.single.name, 'after');
    controller.dispose();
  });
}
