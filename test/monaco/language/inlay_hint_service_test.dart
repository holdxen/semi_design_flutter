import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/inlay_hint.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _Provider implements InlayHintProvider {
  _Provider(this.label);
  final String label;

  @override
  Future<List<MonacoInlayHint>?> provideInlayHints(
    Document model,
    Range range,
    CancellationToken token,
  ) async =>
      <MonacoInlayHint>[
        MonacoInlayHint(
          position: const Position(1, 4),
          label: label,
          kind: InlayHintKind.type,
        ),
      ];
}

class _Failing implements InlayHintProvider {
  @override
  Future<List<MonacoInlayHint>?> provideInlayHints(
    Document model,
    Range range,
    CancellationToken token,
  ) async =>
      throw StateError('fail');
}

void main() {
  test('inlay hint service merges providers by priority and skips failures', () async {
    final InlayHintService service = InlayHintService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Failing(),
      priority: 10,
    );
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Provider('low'),
      priority: 1,
    );
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Provider('high'),
      priority: 5,
    );
    final MonacoEditorController controller =
        MonacoEditorController(text: 'var x', languageId: 'dart');
    final List<MonacoInlayHint> hints = await service.provideHints(
      controller: controller,
      range: Range(1, 1, 1, 6),
    );
    expect(hints.map((MonacoInlayHint h) => h.label),
        <String>['high', 'low']);
    controller.dispose();
  });
}
