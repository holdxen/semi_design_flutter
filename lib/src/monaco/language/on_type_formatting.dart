// On-type formatting providers and their feature service.
//
// Mirrors upstream `getOnTypeFormattingEdits` (format.ts): only the
// highest-priority provider is consulted, and only when the typed character is
// one of its `autoFormatTriggerCharacters`. Lower-priority providers are not a
// fallback; a provider error or a null/empty edit list yields no edits.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import 'formatting.dart' show MonacoFormattingOptions, MonacoTextEdit;
import 'language_features.dart';

abstract interface class OnTypeFormattingEditProvider {
  /// Characters that trigger this provider after being typed, e.g. `}` or `;`.
  List<String> get autoFormatTriggerCharacters;

  Future<List<MonacoTextEdit>?> provideOnTypeFormattingEdits(
    Document model,
    Position position,
    String ch,
    MonacoFormattingOptions options,
    CancellationToken token,
  );
}

class OnTypeFormattingService {
  OnTypeFormattingService([
    LanguageFeatureRegistry<OnTypeFormattingEditProvider>? registry,
  ]) : registry =
           registry ?? LanguageFeatureRegistry<OnTypeFormattingEditProvider>();

  final LanguageFeatureRegistry<OnTypeFormattingEditProvider> registry;

  /// Trigger characters of the highest-priority provider for [languageId].
  ///
  /// Upstream reads the trigger list from `providers[0]` only
  /// (`formatActions.ts:79`: `const [support] =
  /// this._languageFeaturesService.onTypeFormattingEditProvider.ordered(model)`),
  /// so a lower-priority provider's characters never trigger formatting. When
  /// [candidate] is supplied the ordered list comes from the candidate-scored
  /// walk (the port counterpart of `ordered(model)`); without it the legacy
  /// language-id-only walk is kept for callers that only know a language id.
  List<String> triggerCharactersFor(
    String languageId, {
    LanguageFeatureCandidate? candidate,
  }) {
    final List<OnTypeFormattingEditProvider> providers = candidate != null
        ? registry.providersForCandidate(candidate)
        : registry.providersFor(languageId);
    if (providers.isEmpty) return const <String>[];
    return List<String>.unmodifiable(
      providers.first.autoFormatTriggerCharacters,
    );
  }

  /// Returns the edits produced after typing [ch] at [position], or `null`
  /// when no provider applies (no matching provider, character not in the
  /// trigger list, cancelled, failing provider, or no edits).
  Future<List<MonacoTextEdit>?> provideFormatting({
    required MonacoEditorController controller,
    required Position position,
    required String ch,
    MonacoFormattingOptions options = const MonacoFormattingOptions(),
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    if (effectiveToken.isCancelled) return null;
    // Upstream `getOnTypeFormattingEdits` asks
    // `onTypeFormattingEditProvider.ordered(model)` (`format.ts:448`) and
    // `formatActions.ts:79` reads `providers[0]` the same way; the candidate
    // walk scores the model's URI/synchronization state instead of only the
    // language id.
    final List<OnTypeFormattingEditProvider> providers = registry
        .providersForCandidate(controller.languageFeatureCandidate);
    if (providers.isEmpty) return null;
    final OnTypeFormattingEditProvider provider = providers.first;
    if (!provider.autoFormatTriggerCharacters.contains(ch)) return null;
    try {
      final List<MonacoTextEdit>? edits = await provider
          .provideOnTypeFormattingEdits(
            controller.model,
            position,
            ch,
            options,
            effectiveToken,
          );
      if (edits == null || edits.isEmpty || effectiveToken.isCancelled) {
        return null;
      }
      return edits;
    } catch (_) {
      return null;
    }
  }
}
