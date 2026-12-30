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

/// Upstream `arrays.distinct(newNames, v => v.newSymbolName)`: deduplicate by
/// `newSymbolName`, keeping the first occurrence (and its tags) in input order.
List<NewSymbolName> distinctNewSymbolNames(List<NewSymbolName> names) {
  final List<NewSymbolName> result = <NewSymbolName>[];
  final Set<String> seen = <String>{};
  for (final NewSymbolName name in names) {
    if (seen.add(name.newSymbolName)) result.add(name);
  }
  return result;
}

/// Upstream `RenameWidget._updateRenameCandidates`'s validity filter:
///
/// ```
/// validDistinctNames = distinctNames.filter(({ newSymbolName }) =>
///     newSymbolName.trim().length > 0
///     && newSymbolName !== this._inputWithButton.input.value
///     && newSymbolName !== currentName
///     && !this._candidates.has(newSymbolName));
/// ```
///
/// [currentInput] is the text currently in the rename input, [currentName] the
/// text the rename started with, and [alreadyOffered] the names offered by
/// earlier candidate batches (the widget never re-offers them).
List<NewSymbolName> validNewSymbolNameCandidates({
  required List<NewSymbolName> names,
  required String currentName,
  String currentInput = '',
  Set<String> alreadyOffered = const <String>{},
}) {
  final List<NewSymbolName> distinct = distinctNewSymbolNames(names);
  return <NewSymbolName>[
    for (final NewSymbolName name in distinct)
      if (name.newSymbolName.trim().isNotEmpty &&
          name.newSymbolName != currentInput &&
          name.newSymbolName != currentName &&
          !alreadyOffered.contains(name.newSymbolName))
        name,
  ];
}

/// The stateful candidate list of the rename widget (upstream
/// `RenameWidget._candidates`): joins provider batches, filters them and
/// remembers every name it ever offered.
class NewSymbolNameCandidateList {
  NewSymbolNameCandidateList({this.currentName = ''});

  /// The name the rename started with (`currentName` upstream).
  final String currentName;

  final Set<String> _offered = <String>{};

  /// Names already offered to the user (upstream `_candidates`).
  Set<String> get offered => Set<String>.unmodifiable(_offered);

  /// Upstream `_updateRenameCandidates`: takes the provider results of one
  /// batch, keeps the valid distinct names and shows nothing when none are
  /// left (upstream returns early with `validDistinctNames.length < 1`).
  ///
  /// Returns the candidates to display; an empty list means "no update".
  List<NewSymbolName> update({
    required List<NewSymbolName> providerResults,
    required String currentInput,
  }) {
    final List<NewSymbolName> valid = validNewSymbolNameCandidates(
      names: providerResults,
      currentName: currentName,
      currentInput: currentInput,
      alreadyOffered: _offered,
    );
    for (final NewSymbolName name in valid) {
      _offered.add(name.newSymbolName);
    }
    return valid;
  }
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
    // Candidate-scoring selection: upstream feeds the rename widget's
    // suggestion request from `newSymbolNamesProvider.all(model)`
    // (`rename.ts:246`, `languageFeatureRegistry.ts:104-120`: entries with
    // `_score > 0` after `_updateScores(model, false)`), so a glob /
    // relative-pattern / `scheme` selector and the 50 MB synchronization gate
    // (`languageSelector.ts:66-68,78-86,108-126`) apply here too.
    for (final NewSymbolNameProvider provider in registry
        .providersForCandidate(controller.languageFeatureCandidate)) {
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
