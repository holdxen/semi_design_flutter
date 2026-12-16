// New-symbol-name (rename suggestion) providers and their feature service.
//
// Mirrors upstream `NewSymbolNamesProvider` plus the candidate collection in
// `renameWidget.ts`: matching providers are queried in priority order (for the
// automatic trigger only providers that opt in via
// [AutomaticNewSymbolNameProvider] are asked), results are merged, failing
// providers are ignored, blank names are dropped and duplicates are removed
// keeping the first occurrence.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/range.dart';
import 'language_features.dart';

/// Mirrors upstream `NewSymbolNameTriggerKind`.
enum NewSymbolNameTriggerKind { invoke, automatic }

/// Mirrors upstream `NewSymbolNameTag`.
enum NewSymbolNameTag { aiGenerated }

/// Mirrors upstream `NewSymbolName`: one rename suggestion.
class NewSymbolName {
  const NewSymbolName({
    required this.newSymbolName,
    this.tags = const <NewSymbolNameTag>[],
  });

  final String newSymbolName;
  final List<NewSymbolNameTag> tags;
}

abstract interface class NewSymbolNameProvider {
  Future<List<NewSymbolName>?> provideNewSymbolNames(
    Document model,
    Range range,
    NewSymbolNameTriggerKind triggerKind,
    CancellationToken token,
  );
}

/// Optional capability mirroring upstream's
/// `supportsAutomaticNewSymbolNamesTriggerKind` promise.
///
/// A [NewSymbolNameProvider] that also implements this interface opts into
/// [NewSymbolNameTriggerKind.automatic]; providers that do not are only asked
/// for [NewSymbolNameTriggerKind.invoke].
abstract interface class AutomaticNewSymbolNameProvider {
  Future<bool> supportsAutomaticTriggerKind();
}

class NewSymbolNameService {
  NewSymbolNameService([
    LanguageFeatureRegistry<NewSymbolNameProvider>? registry,
  ]) : registry = registry ?? LanguageFeatureRegistry<NewSymbolNameProvider>();

  final LanguageFeatureRegistry<NewSymbolNameProvider> registry;

  Future<List<NewSymbolName>> provideNewSymbolNames({
    required MonacoEditorController controller,
    required Range range,
    NewSymbolNameTriggerKind triggerKind = NewSymbolNameTriggerKind.invoke,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<NewSymbolName> result = <NewSymbolName>[];
    final Set<String> seenNames = <String>{};
    for (final NewSymbolNameProvider provider in registry.providersFor(
      controller.languageId,
    )) {
      if (effectiveToken.isCancelled) break;
      if (triggerKind == NewSymbolNameTriggerKind.automatic) {
        if (provider is! AutomaticNewSymbolNameProvider) continue;
        bool supportsAutomatic = false;
        try {
          supportsAutomatic = await (provider as AutomaticNewSymbolNameProvider)
              .supportsAutomaticTriggerKind();
        } catch (_) {
          supportsAutomatic = false;
        }
        if (!supportsAutomatic || effectiveToken.isCancelled) continue;
      }
      try {
        final List<NewSymbolName>? names = await provider.provideNewSymbolNames(
          controller.model,
          range,
          triggerKind,
          effectiveToken,
        );
        if (names == null || effectiveToken.isCancelled) continue;
        for (final NewSymbolName name in names) {
          // Upstream rename widget: deduplicate by `newSymbolName` and drop
          // candidates that are blank after trimming.
          if (name.newSymbolName.trim().isEmpty) continue;
          if (seenNames.add(name.newSymbolName)) {
            result.add(name);
          }
        }
      } catch (_) {
        continue;
      }
    }
    return result;
  }
}
