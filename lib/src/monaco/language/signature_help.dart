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
    this.activeParameter,
  });

  final String label;
  final String? documentation;
  final List<ParameterInformation> parameters;

  /// Upstream `SignatureInformation.activeParameter` (optional): lets a
  /// provider pick the active parameter per overload. When null, the
  /// top-level [SignatureHelp.activeParameter] applies.
  final int? activeParameter;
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

  /// The signature selected by [activeSignature], or null when empty.
  SignatureInformation? get activeSignatureInfo {
    if (signatures.isEmpty) return null;
    return signatures[activeSignature.clamp(0, signatures.length - 1)];
  }

  /// Effective active parameter: the selected signature's own
  /// `activeParameter` when set, otherwise [activeParameter]; clamped to the
  /// signature's parameter range so a provider can never index out of bounds.
  int get effectiveActiveParameter {
    final SignatureInformation? signature = activeSignatureInfo;
    if (signature == null) return 0;
    final int value = signature.activeParameter ?? activeParameter;
    if (signature.parameters.isEmpty) return value < 0 ? 0 : value;
    return value.clamp(0, signature.parameters.length - 1);
  }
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
    // Candidate-scoring selection: upstream's provide walk is
    // `registry.ordered(model)` (`provideSignatureHelp.ts:32`), so a glob /
    // relative-pattern / `scheme` selector and the 50 MB synchronization gate
    // (`languageSelector.ts:66-68,78-86,108-126`) apply here too.
    for (final SignatureHelpProvider provider in registry
        .providersForCandidate(controller.languageFeatureCandidate)) {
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
      _charactersFor(registry.providersFor(languageId), trigger: true);

  /// All trigger and retrigger characters (`triggerChars` ∪ `retriggerChars`
  /// in `ParameterHintsModel.onModelChanged`).
  Set<String> retriggerCharactersFor(String languageId) =>
      _charactersFor(registry.providersFor(languageId), trigger: false);

  /// Candidate-scored counterpart of [triggerCharactersFor]: upstream builds
  /// the sets from `providers.ordered(model)`
  /// (`parameterHintsModel.ts:261`, `:250-275`), so the selector's `scheme` /
  /// `pattern` filters and the synchronization gate apply. The production
  /// trigger gate (`semi_code_editor.dart` `_scheduleSignatureHelp`) uses
  /// these; the language-id-only methods above stay for existing callers.
  Set<String> triggerCharactersForCandidate(
    LanguageFeatureCandidate candidate,
  ) => _charactersFor(registry.providersForCandidate(candidate), trigger: true);

  /// Candidate-scored counterpart of [retriggerCharactersFor].
  Set<String> retriggerCharactersForCandidate(
    LanguageFeatureCandidate candidate,
  ) =>
      _charactersFor(registry.providersForCandidate(candidate), trigger: false);

  Set<String> _charactersFor(
    Iterable<SignatureHelpProvider> providers, {
    required bool trigger,
  }) {
    final Set<String> result = <String>{};
    for (final SignatureHelpProvider provider in providers) {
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
