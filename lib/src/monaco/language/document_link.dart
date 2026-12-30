// Document-link providers and their feature service.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/range.dart';
import 'language_features.dart';

class MonacoDocumentLink {
  const MonacoDocumentLink({required this.range, this.target, this.tooltip});

  final Range range;
  final String? target;
  final String? tooltip;
}

abstract interface class DocumentLinkProvider {
  Future<List<MonacoDocumentLink>?> provideDocumentLinks(
    Document model,
    CancellationToken token,
  );
}

/// Optional `LinkProvider.resolveLink` capability: providers may return links
/// without a target and resolve them lazily when the link is opened.
abstract interface class DocumentLinkResolver {
  Future<MonacoDocumentLink?> resolveDocumentLink(
    MonacoDocumentLink link,
    CancellationToken token,
  );
}

class DocumentLinkService {
  DocumentLinkService([LanguageFeatureRegistry<DocumentLinkProvider>? registry])
    : registry = registry ?? LanguageFeatureRegistry<DocumentLinkProvider>();

  final LanguageFeatureRegistry<DocumentLinkProvider> registry;

  Future<List<MonacoDocumentLink>> provideLinks({
    required MonacoEditorController controller,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    // Upstream `getLinks`: ask all providers in parallel (`ordered(model)`
    // reversed, so higher-priority providers are merged last and win
    // overlaps), then combine their link lists with `LinksList._union`.
    // `providers.ordered(model)` (`getLinks.ts:147`) is candidate-scored
    // (`languageFeatureRegistry.ts:134-136` → `:171-203`) and returned in
    // `_compareByScoreAndTime` order (`:210-232`); the language-id-only
    // `providersFor` kept scheme/glob/unsynchronized registrations the
    // ordered list dropped, and reversed a different set.
    final List<DocumentLinkProvider> providers = registry
        .providersForCandidate(controller.languageFeatureCandidate)
        .reversed
        .toList();
    if (providers.isEmpty || effectiveToken.isCancelled) {
      return const <MonacoDocumentLink>[];
    }
    final List<List<MonacoDocumentLink>?> lists =
        List<List<MonacoDocumentLink>?>.filled(providers.length, null);
    await Future.wait(<Future<void>>[
      for (int i = 0; i < providers.length; i++)
        () async {
          try {
            final List<MonacoDocumentLink>? links = await providers[i]
                .provideDocumentLinks(controller.model, effectiveToken);
            if (links != null) lists[i] = links;
          } catch (_) {
            // Provider failures are isolated: other providers still contribute.
          }
        }(),
    ]);
    // Upstream returns `LinksList.Empty` when the token was cancelled while
    // providers were running.
    if (effectiveToken.isCancelled) return const <MonacoDocumentLink>[];
    List<MonacoDocumentLink> result = <MonacoDocumentLink>[];
    for (final List<MonacoDocumentLink>? links in lists) {
      if (links == null) continue;
      result = _union(result, links);
    }
    return result;
  }

  /// Resolves a target-less [link] through the first provider that implements
  /// [DocumentLinkResolver]. Mirrors `Link.resolve`: the provider receives the
  /// link it produced and the result must carry a target.
  ///
  /// Documented approximation: upstream never re-queries the registry here —
  /// `Link` captures the provider that produced it in `getLinks` and
  /// `Link.resolve` calls `this._provider.resolveLink(...)` directly
  /// (`getLinks.ts:50-67`). The port's [MonacoDocumentLink] carries no
  /// provider reference, so it falls back to asking the registry; when the
  /// caller passes [controller] that registry walk is scoped to the same
  /// candidate set `provideLinks` used (upstream `registry.all(model)`,
  /// `languageFeatureRegistry.ts:104-120`), so a resolver that could not have
  /// produced the link cannot answer it either. [languageId] alone keeps the
  /// legacy language-id-only walk for callers without a controller.
  Future<MonacoDocumentLink?> resolveLink({
    required MonacoDocumentLink link,
    required String languageId,
    MonacoEditorController? controller,
    CancellationToken? token,
  }) async {
    if (link.target != null) return link;
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final Iterable<DocumentLinkProvider> candidates =
        controller == null
            ? registry.providersFor(languageId)
            : registry.providersForCandidate(controller.languageFeatureCandidate);
    for (final DocumentLinkProvider provider in candidates) {
      if (effectiveToken.isCancelled) return null;
      if (provider is! DocumentLinkResolver) continue;
      try {
        final MonacoDocumentLink? resolved =
            await (provider as DocumentLinkResolver).resolveDocumentLink(
              link,
              effectiveToken,
            );
        if (resolved != null &&
            resolved.target != null &&
            !effectiveToken.isCancelled) {
          return resolved;
        }
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  /// 1:1: `LinksList._union` — merge [oldLinks] with [newLinks], removing old
  /// links that intersect or touch a new link (new wins) and keeping the
  /// result ordered by range start.
  static List<MonacoDocumentLink> _union(
    List<MonacoDocumentLink> oldLinks,
    List<MonacoDocumentLink> newLinks,
  ) {
    final List<MonacoDocumentLink> result = <MonacoDocumentLink>[];
    int oldIndex = 0;
    int newIndex = 0;
    final int oldLen = oldLinks.length;
    final int newLen = newLinks.length;
    while (oldIndex < oldLen && newIndex < newLen) {
      final MonacoDocumentLink oldLink = oldLinks[oldIndex];
      final MonacoDocumentLink newLink = newLinks[newIndex];
      if (Range.areIntersectingOrTouching(oldLink.range, newLink.range)) {
        // Remove the old link (the new provider wins overlaps/duplicates).
        oldIndex++;
        continue;
      }
      final int comparison = Range.compareRangesUsingStarts(
        oldLink.range,
        newLink.range,
      );
      if (comparison < 0) {
        result.add(oldLink);
        oldIndex++;
      } else {
        result.add(newLink);
        newIndex++;
      }
    }
    for (; oldIndex < oldLen; oldIndex++) {
      result.add(oldLinks[oldIndex]);
    }
    for (; newIndex < newLen; newIndex++) {
      result.add(newLinks[newIndex]);
    }
    return result;
  }
}
