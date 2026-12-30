import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _DefinitionProvider implements DefinitionProvider {
  _DefinitionProvider(this.line);
  final int line;

  @override
  Future<List<MonacoLocation>?> provideDefinition(
    Document model,
    Position position,
    CancellationToken token,
  ) async =>
      <MonacoLocation>[
        MonacoLocation(range: Range(line, 1, line, 4)),
      ];
}

class _ReferenceProvider implements ReferenceProvider {
  @override
  Future<List<MonacoLocation>?> provideReferences(
    Document model,
    Position position,
    CancellationToken token, {
    required bool includeDeclaration,
  }) async =>
      <MonacoLocation>[
        MonacoLocation(range: Range(1, 1, 1, 4)),
        if (includeDeclaration) MonacoLocation(range: Range(2, 1, 2, 4)),
      ];
}

class _Failing implements DefinitionProvider, ReferenceProvider {
  @override
  Future<List<MonacoLocation>?> provideDefinition(
          Document model, Position position, CancellationToken token) async =>
      throw StateError('fail');

  @override
  Future<List<MonacoLocation>?> provideReferences(
          Document model, Position position, CancellationToken token,
          {required bool includeDeclaration}) async =>
      throw StateError('fail');
}

class _LocationProvider
    implements
        DeclarationProvider,
        ImplementationProvider,
        TypeDefinitionProvider {
  _LocationProvider({this.uri, this.line = 1, this.result});

  final String? uri;
  final int line;

  /// When non-null this exact list is returned (including an empty list);
  /// otherwise a single location at [line] with [uri] is returned.
  final List<MonacoLocation>? result;
  int calls = 0;

  List<MonacoLocation> _locations() {
    calls++;
    final List<MonacoLocation>? explicit = result;
    if (explicit != null) return explicit;
    return <MonacoLocation>[
      MonacoLocation(range: Range(line, 1, line, 4), uri: uri),
    ];
  }

  @override
  Future<List<MonacoLocation>?> provideDeclaration(
    Document model,
    Position position,
    CancellationToken token,
  ) async => _locations();

  @override
  Future<List<MonacoLocation>?> provideImplementation(
    Document model,
    Position position,
    CancellationToken token,
  ) async => _locations();

  @override
  Future<List<MonacoLocation>?> provideTypeDefinition(
    Document model,
    Position position,
    CancellationToken token,
  ) async => _locations();
}

class _FailingGoto
    implements
        DeclarationProvider,
        ImplementationProvider,
        TypeDefinitionProvider {
  @override
  Future<List<MonacoLocation>?> provideDeclaration(
    Document model,
    Position position,
    CancellationToken token,
  ) async => throw StateError('declaration failed');

  @override
  Future<List<MonacoLocation>?> provideImplementation(
    Document model,
    Position position,
    CancellationToken token,
  ) async => throw StateError('implementation failed');

  @override
  Future<List<MonacoLocation>?> provideTypeDefinition(
    Document model,
    Position position,
    CancellationToken token,
  ) async => throw StateError('type definition failed');
}

/// Returns a location but cancels the request while "working".
class _CancellingGoto implements DeclarationProvider, ImplementationProvider {
  _CancellingGoto(this.source);

  final CancellationTokenSource source;

  @override
  Future<List<MonacoLocation>?> provideDeclaration(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    source.cancel();
    return <MonacoLocation>[MonacoLocation(range: Range(9, 1, 9, 4))];
  }

  @override
  Future<List<MonacoLocation>?> provideImplementation(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    source.cancel();
    return <MonacoLocation>[MonacoLocation(range: Range(9, 1, 9, 4))];
  }
}

MonacoEditorController _controller({String languageId = 'dart'}) =>
    MonacoEditorController(text: 'foo\nbar\nbaz', languageId: languageId);

void main() {
  test('definition service merges providers and skips failures', () async {
    final DefinitionService service = DefinitionService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Failing(),
      priority: 5,
    );
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _DefinitionProvider(2),
    );
    final MonacoEditorController controller =
        MonacoEditorController(text: 'foo\nbar', languageId: 'dart');
    final List<MonacoLocation> locations = await service.findDefinitions(
      controller: controller,
      position: const Position(1, 1),
    );
    expect(locations.single.range.startLineNumber, 2);
    controller.dispose();
  });

  test('reference service honors includeDeclaration', () async {
    final ReferenceService service = ReferenceService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _ReferenceProvider(),
    );
    final MonacoEditorController controller =
        MonacoEditorController(text: 'foo\nfoo', languageId: 'dart');
    final List<MonacoLocation> all = await service.findReferences(
      controller: controller,
      position: const Position(1, 1),
    );
    expect(all, hasLength(2));
    final List<MonacoLocation> withoutDeclaration =
        await service.findReferences(
      controller: controller,
      position: const Position(1, 1),
      includeDeclaration: false,
    );
    expect(withoutDeclaration, hasLength(1));
    controller.dispose();
  });

  group('declaration', () {
    test(
      'merges all matching providers in priority order, skipping failures',
      () async {
        final DeclarationService service = DeclarationService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _FailingGoto(),
          priority: 10,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _LocationProvider(uri: 'file:///high.dart', line: 3),
          priority: 5,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _LocationProvider(uri: 'file:///low.dart', line: 2),
          priority: 1,
        );
        // A provider for another language must not be consulted.
        service.registry.register(
          selector: const LanguageSelector.language('json'),
          provider: _LocationProvider(uri: 'file:///json.json', line: 7),
          priority: 99,
        );
        final MonacoEditorController controller = _controller();
        final List<MonacoLocation> locations = await service.findDeclarations(
          controller: controller,
          position: const Position(1, 1),
        );
        expect(
          locations.map((MonacoLocation location) => location.uri),
          <String?>['file:///high.dart', 'file:///low.dart'],
        );
        expect(
          locations.map(
            (MonacoLocation location) => location.range.startLineNumber,
          ),
          <int>[3, 2],
        );
        controller.dispose();
      },
    );

    test('empty result when no provider matches', () async {
      final DeclarationService service = DeclarationService();
      final MonacoEditorController controller = _controller(languageId: 'json');
      expect(
        await service.findDeclarations(
          controller: controller,
          position: const Position(1, 1),
        ),
        isEmpty,
      );
      controller.dispose();
    });

    test(
      'cancelled token skips providers and drops in-flight results',
      () async {
        final DeclarationService service = DeclarationService();
        final _LocationProvider provider = _LocationProvider(line: 2);
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: provider,
        );
        final MonacoEditorController controller = _controller();

        final CancellationTokenSource cancelled = CancellationTokenSource()
          ..cancel();
        expect(
          await service.findDeclarations(
            controller: controller,
            position: const Position(1, 1),
            token: cancelled.token,
          ),
          isEmpty,
        );
        expect(provider.calls, 0);

        // A provider that cancels while working contributes nothing, and no
        // lower-priority provider is asked afterwards.
        final DeclarationService cancelling = DeclarationService();
        final CancellationTokenSource source = CancellationTokenSource();
        final _LocationProvider fallback = _LocationProvider(line: 8);
        cancelling.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _CancellingGoto(source),
          // Candidate scoring (`goToSymbol.ts:34-37` → `ordered(model)`):
          // a default registration scores the selector's 10, so an explicit
          // priority must exceed it to keep this cancelling provider first
          // (`language_features.dart` `_effectiveScore`).
          priority: 100,
        );
        cancelling.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: fallback,
        );
        expect(
          await cancelling.findDeclarations(
            controller: controller,
            position: const Position(1, 1),
            token: source.token,
          ),
          isEmpty,
        );
        expect(fallback.calls, 0);
        controller.dispose();
      },
    );
  });

  group('implementation', () {
    test('merges provider results and handles empty/null results', () async {
      final ImplementationService service = ImplementationService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _LocationProvider(
          result: <MonacoLocation>[
            MonacoLocation(range: Range(3, 1, 3, 4), uri: 'file:///a.dart'),
          ],
        ),
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _LocationProvider(result: const <MonacoLocation>[]),
        priority: 4,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _LocationProvider(uri: 'file:///b.dart', line: 6),
        priority: 1,
      );
      final MonacoEditorController controller = _controller();
      final List<MonacoLocation> locations = await service.findImplementations(
        controller: controller,
        position: const Position(1, 1),
      );
      expect(
        locations.map((MonacoLocation location) => location.uri),
        <String?>['file:///a.dart', 'file:///b.dart'],
      );
      controller.dispose();
    });

    test(
      'failing provider does not hide lower-priority implementations',
      () async {
        final ImplementationService service = ImplementationService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _FailingGoto(),
          priority: 10,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _LocationProvider(uri: 'file:///impl.dart', line: 4),
        );
        final MonacoEditorController controller = _controller();
        final List<MonacoLocation> locations = await service
            .findImplementations(
              controller: controller,
              position: const Position(1, 1),
            );
        expect(locations.single.uri, 'file:///impl.dart');
        controller.dispose();
      },
    );

    test('cancelled token stops the request', () async {
      final ImplementationService service = ImplementationService();
      final CancellationTokenSource source = CancellationTokenSource();
      final _LocationProvider fallback = _LocationProvider(line: 4);
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _CancellingGoto(source),
        // Candidate scoring: keep the cancelling provider first (see the
        // declaration test above).
        priority: 100,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: fallback,
      );
      final MonacoEditorController controller = _controller();
      expect(
        await service.findImplementations(
          controller: controller,
          position: const Position(1, 1),
          token: source.token,
        ),
        isEmpty,
      );
      expect(fallback.calls, 0);
      controller.dispose();
    });
  });

  group('typeDefinition', () {
    test('returns type definitions with URI and line', () async {
      final TypeDefinitionService service = TypeDefinitionService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _LocationProvider(
          result: <MonacoLocation>[
            MonacoLocation(range: Range(2, 5, 2, 8), uri: 'file:///type.dart'),
          ],
        ),
      );
      final MonacoEditorController controller = _controller();
      final List<MonacoLocation> locations = await service.findTypeDefinitions(
        controller: controller,
        position: const Position(1, 1),
      );
      expect(locations.single.uri, 'file:///type.dart');
      expect(locations.single.range.startLineNumber, 2);
      expect(locations.single.range.startColumn, 5);
      controller.dispose();
    });

    test('empty and failing providers yield no locations', () async {
      final TypeDefinitionService service = TypeDefinitionService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _FailingGoto(),
        priority: 3,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _LocationProvider(result: const <MonacoLocation>[]),
      );
      final MonacoEditorController controller = _controller();
      expect(
        await service.findTypeDefinitions(
          controller: controller,
          position: const Position(1, 1),
        ),
        isEmpty,
      );
      controller.dispose();
    });
  });
}
