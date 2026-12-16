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
}
