// Upstream-derived tests for the CodeLens provider contract.
//
// Reference: `src/vs/editor/contrib/codelens/browser/codelens.ts`
// (`getCodeLensModel`, CodeLensModel sorting, `_executeCodeLensProvider`
// resolve passes). VS Code's `contrib/codelens/test` directory does not exist
// in the checked-out source, so expectations are derived from the upstream
// implementation rather than copied from an upstream test file.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/code_lens.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _Provider implements CodeLensProvider {
  _Provider(this.lenses, {this.onProvide});

  final List<MonacoCodeLens>? lenses;
  final Future<List<MonacoCodeLens>?> Function(CancellationToken token)?
  onProvide;
  int calls = 0;

  @override
  Future<List<MonacoCodeLens>?> provideCodeLenses(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    if (onProvide != null) return onProvide!(token);
    return lenses;
  }
}

class _Failing implements CodeLensProvider {
  int calls = 0;

  @override
  Future<List<MonacoCodeLens>?> provideCodeLenses(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    throw StateError('fail');
  }
}

class _ResolvingProvider implements CodeLensProvider, CodeLensResolveProvider {
  _ResolvingProvider(this.lenses, this.resolver);

  final List<MonacoCodeLens>? lenses;
  final Future<MonacoCodeLens?> Function(MonacoCodeLens lens, int call)
  resolver;
  int calls = 0;
  int resolveCalls = 0;
  final List<MonacoCodeLens> resolvedLenses = <MonacoCodeLens>[];

  @override
  Future<List<MonacoCodeLens>?> provideCodeLenses(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    return lenses;
  }

  @override
  Future<MonacoCodeLens?> resolveCodeLens(
    Document model,
    MonacoCodeLens lens,
    CancellationToken token,
  ) async {
    resolvedLenses.add(lens);
    return resolver(lens, resolveCalls++);
  }
}

MonacoCodeLens _lens(int line, int column, {String? id, String? title}) =>
    MonacoCodeLens(
      range: Range(line, column, line, column + 1),
      command: id == null
          ? null
          : MonacoCommand(
              id: id,
              title: title ?? id,
              arguments: <Object?>[line, column],
            ),
    );

void main() {
  test('merges providers and skips failing ones', () async {
    final CodeLensService service = CodeLensService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Failing(),
      priority: 5,
    );
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Provider(<MonacoCodeLens>[
        _lens(1, 1, id: 'refs', title: '1 reference'),
      ]),
    );
    final MonacoEditorController controller = MonacoEditorController(
      text: 'main()',
      languageId: 'dart',
    );
    addTearDown(controller.dispose);
    final List<MonacoCodeLens> lenses = await service.provideCodeLenses(
      controller: controller,
    );
    expect(lenses.single.command!.title, '1 reference');
  });

  test(
    'provider returning null or an empty list contributes no lenses',
    () async {
      final CodeLensService service = CodeLensService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider(null),
        priority: 2,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider(const <MonacoCodeLens>[]),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'main()',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      expect(await service.provideCodeLenses(controller: controller), isEmpty);
    },
  );

  test(
    'sorts by line, then provider rank, then column (upstream order)',
    () async {
      final CodeLensService service = CodeLensService();
      // Lower priority registers first; `providersFor` puts the higher priority
      // (rank 0) first, like upstream `LanguageFeatureRegistry.ordered`.
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider(<MonacoCodeLens>[
          _lens(2, 1, id: 'low-line2'),
          _lens(1, 2, id: 'low-line1'),
        ]),
        priority: 1,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider(<MonacoCodeLens>[
          _lens(2, 3, id: 'high-line2'),
          _lens(1, 5, id: 'high-line1'),
        ]),
        priority: 5,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final List<MonacoCodeLens> lenses = await service.provideCodeLenses(
        controller: controller,
      );
      expect(
        lenses.map((MonacoCodeLens lens) => lens.command!.id).toList(),
        <String>['high-line1', 'low-line1', 'high-line2', 'low-line2'],
      );
    },
  );

  test(
    'cancelled provide returns an empty model (CodeLensModel.Empty)',
    () async {
      final CodeLensService service = CodeLensService();
      final Completer<List<MonacoCodeLens>?> completer =
          Completer<List<MonacoCodeLens>?>();
      final CancellationTokenSource source = CancellationTokenSource();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider(null, onProvide: (_) => completer.future),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'main()',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final Future<List<MonacoCodeLens>> pending = service.provideCodeLenses(
        controller: controller,
        token: source.token,
      );
      source.cancel();
      completer.complete(<MonacoCodeLens>[_lens(1, 1, id: 'late')]);
      expect(await pending, isEmpty);
    },
  );

  test(
    'resolves unresolved lenses with the provider that supplied them',
    () async {
      final CodeLensService service = CodeLensService();
      final _ResolvingProvider owner = _ResolvingProvider(
        <MonacoCodeLens>[_lens(2, 3), _lens(1, 1, id: 'already')],
        (MonacoCodeLens lens, int call) async => MonacoCodeLens(
          range: lens.range,
          command: const MonacoCommand(id: 'resolved', title: 'Resolved'),
        ),
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: owner,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final List<MonacoCodeLens> provided = await service.provideCodeLenses(
        controller: controller,
      );
      final List<MonacoCodeLens> resolved = await service.resolveCodeLenses(
        controller: controller,
        lenses: provided,
      );
      expect(resolved, hasLength(2));
      // Sorted: line 1 first (already has a command, must not be resolved).
      expect(resolved[0].command!.id, 'already');
      expect(resolved[1].command!.id, 'resolved');
      expect(owner.resolveCalls, 1);
      expect(owner.resolvedLenses.single.range.startLineNumber, 2);
    },
  );

  test(
    'a resolving provider never resolves another provider\'s lens',
    () async {
      final CodeLensService service = CodeLensService();
      // Provider A (higher priority) supplies a lens without a resolve
      // capability. Provider B (lower priority) can resolve, but upstream
      // only calls `item.provider.resolveCodeLens`.
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider(<MonacoCodeLens>[_lens(1, 1, id: null)]),
        priority: 5,
      );
      final _ResolvingProvider other = _ResolvingProvider(
        <MonacoCodeLens>[_lens(2, 1)],
        (MonacoCodeLens lens, int call) async => MonacoCodeLens(
          range: lens.range,
          command: const MonacoCommand(id: 'from-b', title: 'From B'),
        ),
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: other,
        priority: 1,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final List<MonacoCodeLens> provided = await service.provideCodeLenses(
        controller: controller,
      );
      final List<MonacoCodeLens> resolved = await service.resolveCodeLenses(
        controller: controller,
        lenses: provided,
      );
      expect(resolved, hasLength(2));
      // A's lens stays unresolved; B's own lens is resolved by B.
      expect(resolved[0].range.startLineNumber, 1);
      expect(resolved[0].command, isNull);
      expect(resolved[1].command!.id, 'from-b');
      expect(other.resolveCalls, 1);
      expect(other.resolvedLenses.single.range.startLineNumber, 2);
    },
  );

  test(
    'resolve null/throw/unavailable keeps the original lens in order',
    () async {
      final CodeLensService service = CodeLensService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider(<MonacoCodeLens>[_lens(1, 1)]),
      );
      // A second provider with a resolve capability but a failing resolver.
      final _ResolvingProvider failing = _ResolvingProvider(
        <MonacoCodeLens>[_lens(2, 1), _lens(3, 1), _lens(4, 1)],
        (MonacoCodeLens lens, int call) async {
          if (lens.range.startLineNumber == 2) return null;
          throw StateError('resolve failed');
        },
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: failing,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final List<MonacoCodeLens> provided = await service.provideCodeLenses(
        controller: controller,
      );
      expect(provided, hasLength(4));
      final List<MonacoCodeLens> resolved = await service.resolveCodeLenses(
        controller: controller,
        lenses: provided,
      );
      // Upstream keeps `symbol || item.symbol`: unresolved lenses remain in the
      // model (the view filters command-less lenses out).
      expect(resolved, hasLength(4));
      expect(
        resolved
            .map((MonacoCodeLens lens) => lens.range.startLineNumber)
            .toList(),
        <int>[1, 2, 3, 4],
      );
      expect(
        resolved.every((MonacoCodeLens lens) => lens.command == null),
        isTrue,
      );
    },
  );

  test(
    'cancelled resolve stops calling providers and keeps the input',
    () async {
      final CodeLensService service = CodeLensService();
      final CancellationTokenSource source = CancellationTokenSource();
      final _ResolvingProvider provider = _ResolvingProvider(
        <MonacoCodeLens>[_lens(1, 1), _lens(2, 1)],
        (MonacoCodeLens lens, int call) async => MonacoCodeLens(
          range: lens.range,
          command: const MonacoCommand(id: 'resolved', title: 'Resolved'),
        ),
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final List<MonacoCodeLens> provided = await service.provideCodeLenses(
        controller: controller,
      );
      source.cancel();
      final List<MonacoCodeLens> resolved = await service.resolveCodeLenses(
        controller: controller,
        lenses: provided,
        token: source.token,
      );
      expect(provider.resolveCalls, 0);
      expect(resolved, hasLength(2));
      expect(
        resolved.every((MonacoCodeLens lens) => lens.command == null),
        isTrue,
      );
    },
  );

  test(
    'resolve preserves the provider-returned lens (range may change)',
    () async {
      final CodeLensService service = CodeLensService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _ResolvingProvider(
          <MonacoCodeLens>[_lens(1, 1)],
          (MonacoCodeLens lens, int call) async => MonacoCodeLens(
            range: Range(2, 3, 2, 8),
            command: const MonacoCommand(
              id: 'repo',
              title: 'Repo',
              arguments: <Object?>['owner', 'name'],
            ),
          ),
        ),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final List<MonacoCodeLens> provided = await service.provideCodeLenses(
        controller: controller,
      );
      final List<MonacoCodeLens> resolved = await service.resolveCodeLenses(
        controller: controller,
        lenses: provided,
      );
      expect(resolved.single.range.startLineNumber, 2);
      expect(resolved.single.range.startColumn, 3);
      expect(resolved.single.command!.arguments, <Object?>['owner', 'name']);
    },
  );

  group('CodeLensCache (contrib/codelens/browser/codeLensCache.ts)', () {
    Document doc(String text) => Document.create(text);

    test('stores only range and command title; ids and arguments are stripped',
        () {
      final CodeLensCache cache = CodeLensCache();
      final Document model = doc('a\nb');
      cache.put(model, <MonacoCodeLens>[
        MonacoCodeLens(
          range: Range(1, 1, 1, 5),
          command: const MonacoCommand(
            id: 'editor.action.rename',
            title: 'Rename Symbol',
            arguments: <Object?>['old'],
          ),
        ),
        MonacoCodeLens(range: Range(2, 1, 2, 4)),
      ]);
      expect(cache.contains(model), isTrue);
      final List<MonacoCodeLens>? cached = cache.get(model);
      expect(cached, isNotNull);
      expect(cached!.length, 2);
      expect(cached[0].range, Range(1, 1, 1, 5));
      expect(cached[0].command!.id, isEmpty);
      expect(cached[0].command!.title, 'Rename Symbol');
      expect(cached[0].command!.arguments, isEmpty);
      expect(cached[1].command, isNull);
    });

    test('a line-count change invalidates the entry (upstream get)', () {
      final CodeLensCache cache = CodeLensCache();
      final Document model = doc('a');
      cache.put(model, <MonacoCodeLens>[
        MonacoCodeLens(
          range: Range(1, 1, 1, 2),
          command: const MonacoCommand(id: 'x', title: 'X'),
        ),
      ]);
      expect(cache.get(model), isNotNull);
      model.setValue('a\nb');
      expect(cache.get(model), isNull);
      expect(cache.contains(model), isTrue);
    });

    test('delete and clear remove entries', () {
      final CodeLensCache cache = CodeLensCache();
      final Document a = doc('a');
      final Document b = doc('b');
      cache.put(a, const <MonacoCodeLens>[]);
      cache.put(b, const <MonacoCodeLens>[]);
      cache.delete(a);
      expect(cache.contains(a), isFalse);
      expect(cache.contains(b), isTrue);
      cache.clear();
      expect(cache.length, 0);
    });

    test('is an LRU cache bounded to 20 entries by default', () {
      final CodeLensCache cache = CodeLensCache();
      expect(cache.capacity, 20);
      final List<Document> models = <Document>[
        for (int i = 0; i < 21; i++) doc('m$i'),
      ];
      for (final Document model in models) {
        cache.put(model, const <MonacoCodeLens>[]);
      }
      expect(cache.length, 20);
      // First inserted is the least recently used and was evicted.
      expect(cache.contains(models.first), isFalse);
      expect(cache.contains(models.last), isTrue);
      // Re-inserting the oldest present entry makes it most recently used.
      cache.put(models[1], const <MonacoCodeLens>[]);
      cache.put(doc('new'), const <MonacoCodeLens>[]);
      expect(cache.contains(models[1]), isTrue);
      expect(cache.contains(models[2]), isFalse);
    });

    test('the service exposes a shared cache and accepts a custom one', () {
      final CodeLensService defaulted = CodeLensService();
      expect(defaulted.cache, isA<CodeLensCache>());
      final CodeLensCache custom = CodeLensCache(capacity: 3);
      final CodeLensService service = CodeLensService(null, custom);
      expect(identical(service.cache, custom), isTrue);
      expect(CodeLensCache.noProviderExpiry, const Duration(seconds: 30));
    });
  });
}
