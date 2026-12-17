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

/// Upstream `SignatureHelpTriggerKind` (`languages.ts`).
enum SignatureHelpTriggerKind { invoke, triggerCharacter, contentChange }

/// Upstream `SignatureHelpContext`: passed to context-aware providers so they
/// can distinguish an explicit invoke, a trigger character and a retrigger
/// while hints are already visible.
class SignatureHelpContext {
  const SignatureHelpContext({
    this.triggerKind = SignatureHelpTriggerKind.invoke,
    this.triggerCharacter,
    this.isRetrigger = false,
    this.activeSignatureHelp,
  });

  final SignatureHelpTriggerKind triggerKind;
  final String? triggerCharacter;
  final bool isRetrigger;
  final SignatureHelp? activeSignatureHelp;
}

/// Optional provider metadata (`SignatureHelpProvider.signatureHelpTriggerCharacters`
/// / `signatureHelpRetriggerCharacters`). Providers that do not implement it
/// keep the legacy "trigger on any typed character" behaviour.
abstract interface class SignatureHelpTriggerProvider {
  List<String> get signatureHelpTriggerCharacters;
  List<String> get signatureHelpRetriggerCharacters;
}

/// Optional context-aware provider shape. Providers that implement it receive
/// the full [SignatureHelpContext]; legacy providers get the plain call.
abstract interface class SignatureHelpContextProvider {
  Future<SignatureHelp?> provideSignatureHelpWithContext(
    Document model,
    Position position,
    SignatureHelpContext context,
    CancellationToken token,
  );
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
    SignatureHelpContext? context,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final SignatureHelpContext effectiveContext =
        context ?? const SignatureHelpContext();
    for (final SignatureHelpProvider provider in registry.providersFor(
      controller.languageId,
    )) {
      if (effectiveToken.isCancelled) return null;
      try {
        final SignatureHelp? result = provider is SignatureHelpContextProvider
            ? await (provider as SignatureHelpContextProvider)
                  .provideSignatureHelpWithContext(
                    controller.model,
                    position,
                    effectiveContext,
                    effectiveToken,
                  )
            : await provider.provideSignatureHelp(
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

  /// All `signatureHelpTriggerCharacters` of the providers for [languageId].
  /// Upstream adds every trigger character to the retrigger set as well.
  Set<String> triggerCharactersFor(String languageId) =>
      _charactersFor(languageId, trigger: true);

  /// All trigger and retrigger characters (`triggerChars` ∪ `retriggerChars`
  /// in `ParameterHintsModel.onModelChanged`).
  Set<String> retriggerCharactersFor(String languageId) =>
      _charactersFor(languageId, trigger: false);

  Set<String> _charactersFor(String languageId, {required bool trigger}) {
    final Set<String> result = <String>{};
    for (final SignatureHelpProvider provider in registry.providersFor(
      languageId,
    )) {
      if (provider is! SignatureHelpTriggerProvider) continue;
      final SignatureHelpTriggerProvider metadata =
          provider as SignatureHelpTriggerProvider;
      if (trigger) {
        for (final String character
            in metadata.signatureHelpTriggerCharacters) {
          if (character.isNotEmpty) result.add(character[0]);
        }
      } else {
        for (final String character
            in metadata.signatureHelpTriggerCharacters) {
          if (character.isNotEmpty) result.add(character[0]);
        }
        for (final String character
            in metadata.signatureHelpRetriggerCharacters) {
          if (character.isNotEmpty) result.add(character[0]);
        }
      }
    }
    return result;
  }
}
