import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/signature_help.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

class _Provider implements SignatureHelpProvider {
  @override
  Future<SignatureHelp?> provideSignatureHelp(
    Document model,
    Position position,
    CancellationToken token,
  ) async =>
      const SignatureHelp(signatures: <SignatureInformation>[
        SignatureInformation(
          label: 'foo(int a, String b)',
          parameters: <ParameterInformation>[
            ParameterInformation(label: 'int a'),
            ParameterInformation(label: 'String b'),
          ],
        ),
      ]);
}

class _FailingProvider implements SignatureHelpProvider {
  @override
  Future<SignatureHelp?> provideSignatureHelp(
    Document model,
    Position position,
    CancellationToken token,
  ) async =>
      throw StateError('boom');
}

void main() {
  test('signature help service returns provider result', () async {
    final SignatureHelpService service = SignatureHelpService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Provider(),
    );
    final MonacoEditorController controller =
        MonacoEditorController(text: 'foo(', languageId: 'dart');
    final SignatureHelp? result = await service.provideSignatureHelp(
      controller: controller,
      position: const Position(1, 5),
    );
    expect(result!.signatures.single.parameters, hasLength(2));
    controller.dispose();
  });

  test('failing signature provider is skipped', () async {
    final SignatureHelpService service = SignatureHelpService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _FailingProvider(),
      priority: 10,
    );
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Provider(),
    );
    final MonacoEditorController controller =
        MonacoEditorController(text: 'foo(', languageId: 'dart');
    final SignatureHelp? result = await service.provideSignatureHelp(
      controller: controller,
      position: const Position(1, 5),
    );
    expect(result!.signatures.single.label, 'foo(int a, String b)');
    controller.dispose();
  });
}
