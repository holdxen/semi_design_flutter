// Signature-help providers and their feature service.
//
// Shapes follow Monaco's `SignatureHelp`/`SignatureInformation`/
// `ParameterInformation`. The widget layer renders the result; this file owns
// provider selection, cancellation and error isolation.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import 'language_features.dart';

class ParameterInformation {
  const ParameterInformation({required this.label, this.documentation});

  final String label;
  final String? documentation;
}

class SignatureInformation {
  const SignatureInformation({
    required this.label,
    this.documentation,
    this.parameters = const <ParameterInformation>[],
  });

  final String label;
  final String? documentation;
  final List<ParameterInformation> parameters;
}

class SignatureHelp {
  const SignatureHelp({
    required this.signatures,
    this.activeSignature = 0,
    this.activeParameter = 0,
  });

  final List<SignatureInformation> signatures;
  final int activeSignature;
  final int activeParameter;
}

abstract interface class SignatureHelpProvider {
  Future<SignatureHelp?> provideSignatureHelp(
    Document model,
    Position position,
    CancellationToken token,
  );
}

class SignatureHelpService {
  SignatureHelpService([
    LanguageFeatureRegistry<SignatureHelpProvider>? registry,
  ]) : registry = registry ?? LanguageFeatureRegistry<SignatureHelpProvider>();

  final LanguageFeatureRegistry<SignatureHelpProvider> registry;

  Future<SignatureHelp?> provideSignatureHelp({
    required MonacoEditorController controller,
    required Position position,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    for (final SignatureHelpProvider provider
        in registry.providersFor(controller.languageId)) {
      if (effectiveToken.isCancelled) return null;
      try {
        final SignatureHelp? result = await provider.provideSignatureHelp(
          controller.model,
          position,
          effectiveToken,
        );
        if (result != null && !effectiveToken.isCancelled) return result;
      } catch (_) {
        continue;
      }
    }
    return null;
  }
}
