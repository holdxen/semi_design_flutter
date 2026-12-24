// Extended LSP → language-provider bridge (part of `lsp_language_features.dart`).
//
// This part file holds the providers added beyond the original 18:
// code lens (+ resolve), inlay hints (+ resolve), semantic tokens (full, delta
// and range), document color (+ color presentations), linked editing and
// workspace symbols. It is a `part` so the providers can share the library's
// private `_send`/`_sendRaw` request plumbing and URI/capability helpers.
//
// Outcome contract (same as the providers in the main library):
//  * client not running / document untracked / cancelled / stale → `null`;
//  * server error / timeout / malformed response → `LspFeatureException`;
//  * an empty server array stays an empty list;
//  * capability-gated methods (all new providers and every resolve) send no
//    request when the server did not advertise the capability.

part of 'lsp_language_features.dart';

// ---------------------------------------------------------------------------
// Code lens
// ---------------------------------------------------------------------------

/// [CodeLensProvider] + [CodeLensResolveProvider] backed by
/// `textDocument/codeLens` / `codeLens/resolve`.
///
/// `provideCodeLenses` maps the rich [LspCodeLens] list to the existing
/// [MonacoCodeLens] type and remembers each lens's `data`/original JSON by
/// identity so the existing `CodeLensService.resolveCodeLenses` flow can call
/// [resolveCodeLens] without losing `data`. Hosts that keep rich lenses
/// themselves can use [provideCodeLensesDetailed] and
/// [resolveCodeLensDetailed] instead.
///
/// [onDidChangeCodeLens] re-emits the server's `workspace/codeLens/refresh`
/// request; the client answers that request with `null`. Hosts should re-query
/// the lenses when it fires.
class LspCodeLensProvider implements CodeLensProvider, CodeLensResolveProvider {
  LspCodeLensProvider(this._features);

  final LspLanguageFeatures _features;

  /// `data`/JSON for lenses returned by the most recent [provideCodeLenses].
  /// Cleared on every new call; rich callers keep [LspCodeLens] directly.
  final Map<MonacoCodeLens, LspCodeLens> _lensesByMonaco =
      Map<MonacoCodeLens, LspCodeLens>.identity();

  /// Whether the server advertised `codeLensProvider.resolveProvider: true`.
  bool get supportsResolve => _features.supportsCodeLensResolve;

  /// Server-requested refresh (`workspace/codeLens/refresh`).
  Stream<void> get onDidChangeCodeLens => _features.onDidChangeCodeLens;

  /// Rich lenses (with `data`/`raw`), or `null` when unavailable/cancelled/
  /// stale. Requires `codeLensProvider`.
  Future<List<LspCodeLens>?> provideCodeLensesDetailed(
    Document model,
    CancellationToken token,
  ) {
    if (!_features.supports(LspLanguageFeature.codeLens)) {
      return Future<List<LspCodeLens>?>.value();
    }
    return _features._send<List<LspCodeLens>>(
      feature: LspLanguageFeature.codeLens,
      model: model,
      token: token,
      params: (String uri) => <String, Object?>{
        'textDocument': _textDocument(uri),
      },
      decode: (Object? result) =>
          result == null ? null : lspCodeLensesFromJson(result),
    );
  }

  @override
  Future<List<MonacoCodeLens>?> provideCodeLenses(
    Document model,
    CancellationToken token,
  ) async {
    final List<LspCodeLens>? lenses = await provideCodeLensesDetailed(
      model,
      token,
    );
    if (lenses == null) return null;
    _lensesByMonaco.clear();
    final List<MonacoCodeLens> result = <MonacoCodeLens>[];
    for (final LspCodeLens lens in lenses) {
      final MonacoCodeLens mapped = lens.toMonacoCodeLens();
      _lensesByMonaco[mapped] = lens;
      result.add(mapped);
    }
    return result;
  }

  /// `codeLens/resolve` for a rich lens. Sends the lens's original JSON and
  /// overlays the resolved fields (typically `command`).
  Future<LspCodeLens?> resolveCodeLensDetailed(
    Document model,
    LspCodeLens lens,
    CancellationToken token,
  ) {
    if (!supportsResolve) return Future<LspCodeLens?>.value();
    final Map<String, Object?> params = lspCodeLensToJson(lens);
    return _features._send<LspCodeLens>(
      feature: LspLanguageFeature.codeLens,
      method: 'codeLens/resolve',
      model: model,
      token: token,
      params: (String _) => params,
      decode: (Object? result) => result == null
          ? null
          : lspCodeLensFromJson(
              lspMergeResolveJson(params, result, 'CodeLens'),
            ),
    );
  }

  /// [CodeLensResolveProvider.resolveCodeLens]: resolves [lens] using the
  /// `data` remembered from [provideCodeLenses] (or the lens's own range/
  /// command when it did not come from this provider).
  @override
  Future<MonacoCodeLens?> resolveCodeLens(
    Document model,
    MonacoCodeLens lens,
    CancellationToken token,
  ) async {
    final LspCodeLens source =
        _lensesByMonaco[lens] ??
        LspCodeLens(
          range: lens.range,
          command: lens.command == null
              ? null
              : LspCommand(
                  command: lens.command!.id,
                  title: lens.command!.title,
                  arguments: lens.command!.arguments,
                ),
        );
    final LspCodeLens? resolved = await resolveCodeLensDetailed(
      model,
      source,
      token,
    );
    return resolved?.toMonacoCodeLens();
  }
}

// ---------------------------------------------------------------------------
// Inlay hints
// ---------------------------------------------------------------------------

/// [InlayHintProvider] backed by `textDocument/inlayHint`, plus
/// `inlayHint/resolve` ([resolveInlayHint]).
///
/// [InlayHintChangeProvider] is the port's capability interface for upstream's
/// optional `InlayHintsProvider.onDidChangeInlayHints`; this class forwards the
/// server's `workspace/inlayHint/refresh` stream through it, so
/// `InlayHintService.listenForChanges` (and therefore the editor's debounced
/// re-provide pass) reacts to server-initiated refreshes without the host
/// having to subscribe itself.
class LspInlayHintProvider
    implements InlayHintProvider, InlayHintChangeProvider {
  LspInlayHintProvider(this._features);

  final LspLanguageFeatures _features;

  /// Whether the server advertised `inlayHintProvider.resolveProvider: true`.
  bool get supportsResolve => _features.supportsInlayHintResolve;

  /// Server-requested refresh (`workspace/inlayHint/refresh`).
  ///
  /// 1:1: `InlayHintsProvider.onDidChangeInlayHints?: Event<void>` — the LSP
  /// `LspLanguageFeatures.onDidChangeInlayHints` broadcast, unmodified.
  @override
  Stream<void> get onDidChangeInlayHints => _features.onDidChangeInlayHints;

  /// Rich hints (with `tooltip`, `textEdits`, `data`, padding flags), or
  /// `null` when unavailable/cancelled/stale. Requires `inlayHintProvider`.
  Future<List<LspInlayHint>?> provideInlayHintsDetailed(
    Document model,
    Range range,
    CancellationToken token,
  ) {
    if (!_features.supports(LspLanguageFeature.inlayHint)) {
      return Future<List<LspInlayHint>?>.value();
    }
    return _features._send<List<LspInlayHint>>(
      feature: LspLanguageFeature.inlayHint,
      model: model,
      token: token,
      params: (String uri) => <String, Object?>{
        'textDocument': _textDocument(uri),
        'range': monacoRangeToLspRange(range).toJson(),
      },
      decode: (Object? result) =>
          result == null ? null : lspInlayHintsFromJson(result),
    );
  }

  @override
  Future<List<MonacoInlayHint>?> provideInlayHints(
    Document model,
    Range range,
    CancellationToken token,
  ) async {
    final List<LspInlayHint>? hints = await provideInlayHintsDetailed(
      model,
      range,
      token,
    );
    if (hints == null) return null;
    return <MonacoInlayHint>[
      for (final LspInlayHint hint in hints) hint.toMonacoInlayHint(),
    ];
  }

  /// `inlayHint/resolve` for a hint previously returned by
  /// [provideInlayHintsDetailed]. Sends the hint's original JSON (including
  /// `data`) and overlays `tooltip`/`textEdits`/`label` from the response.
  Future<LspInlayHint?> resolveInlayHint(
    Document model,
    LspInlayHint hint,
    CancellationToken token,
  ) {
    if (!supportsResolve) return Future<LspInlayHint?>.value();
    final Map<String, Object?> params = lspInlayHintToJson(hint);
    return _features._send<LspInlayHint>(
      feature: LspLanguageFeature.inlayHint,
      method: 'inlayHint/resolve',
      model: model,
      token: token,
      params: (String _) => params,
      decode: (Object? result) => result == null
          ? null
          : lspInlayHintFromJson(
              lspMergeResolveJson(params, result, 'InlayHint'),
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// Semantic tokens
// ---------------------------------------------------------------------------

class _SemanticTokensState {
  const _SemanticTokensState({
    required this.resultId,
    required this.data,
    required this.generation,
  });

  final String resultId;
  final List<int> data;

  /// [LspClient.generation] the result came from; a reconnect invalidates the
  /// cached `resultId` (delta state is per server session).
  final int generation;
}

/// [SemanticTokensProvider] + [DocumentRangeSemanticTokensProvider] backed by
/// `textDocument/semanticTokens/{full,full/delta,range}`.
///
/// * The legend is read from `semanticTokensProvider.legend` on every access,
///   so a reconnect with different capabilities is picked up automatically.
/// * Full results are decoded into 0-based [SemanticToken]s; the raw integer
///   array + `resultId` are cached per tracked URI. The [SemanticTokens]
///   returned by the provider also keeps the response's `resultId` and
///   `rawData` (`LspSemanticTokensResult.toSemanticTokens`), so
///   `SemanticTokensService.lastResultId` reflects the LSP response.
/// * When the server advertised `full.delta: true`, a second request for the
///   same document sends `textDocument/semanticTokens/full/delta` with the
///   cached `previousResultId`, applies `edits` to the cached array and decodes
///   the result. A failed/empty delta falls back to a full request.
/// * [onDidChangeSemanticTokens] re-emits `workspace/semanticTokens/refresh`;
///   hosts should re-query (and may call [resetDeltaState] to force a full
///   request).
/// * The optional upstream capability members are exposed through the port's
///   capability interfaces: this class also `implements`
///   [SemanticTokensDeltaProvider] (`lastResultId` /
///   `releaseDocumentSemanticTokens`) and
///   [DocumentRangeSemanticTokensChangeNotifier] (`onDidChange`), both as pure
///   bridges over the LSP request path above.
class LspSemanticTokensProvider
    implements
        SemanticTokensProvider,
        DocumentRangeSemanticTokensProvider,
        SemanticTokensDeltaProvider,
        DocumentRangeSemanticTokensChangeNotifier {
  LspSemanticTokensProvider(this._features);

  final LspLanguageFeatures _features;
  final Map<String, _SemanticTokensState> _states =
      <String, _SemanticTokensState>{};

  /// Whether `semanticTokensProvider.full` is available.
  bool get supportsFull => _features.supportsSemanticTokensFull;

  /// Whether `semanticTokensProvider.full.delta` is available.
  bool get supportsDelta => _features.supportsSemanticTokensDelta;

  /// Whether `semanticTokensProvider.range` is available.
  bool get supportsRange => _features.supportsSemanticTokensRange;

  /// Server-requested refresh (`workspace/semanticTokens/refresh`).
  Stream<void> get onDidChangeSemanticTokens =>
      _features.onDidChangeSemanticTokens;

  @override
  SemanticTokensLegend get legend => _features.semanticTokensLegend;

  /// Drops cached delta state for [uri] (or all documents when omitted), so
  /// the next request is a full one.
  void resetDeltaState([String? uri]) {
    if (uri == null) {
      _states.clear();
    } else {
      _states.remove(uri);
    }
  }

  void _store(String uri, LspSemanticTokensResult result) {
    if (result.resultId != null) {
      _states[uri] = _SemanticTokensState(
        resultId: result.resultId!,
        data: List<int>.unmodifiable(result.rawData),
        generation: _features.client.generation,
      );
    } else {
      _states.remove(uri);
    }
  }

  /// Full/delta request with result metadata (raw data, resultId, edits).
  Future<LspSemanticTokensResult?> provideSemanticTokensDetailed(
    Document model,
    CancellationToken token,
  ) async {
    if (!supportsFull) return null;
    final String? uri = _features.uriForDocument(model);
    if (uri == null || token.isCancelled || !_features.client.isRunning) {
      return null;
    }
    _SemanticTokensState? previous = _states[uri];
    if (previous != null &&
        previous.generation != _features.client.generation) {
      // A reconnect started a new server session: the cached resultId is
      // meaningless there, so request a full result instead of a delta.
      _states.remove(uri);
      previous = null;
    }
    if (supportsDelta && previous != null) {
      final _SemanticTokensState previousState = previous;
      bool fallBackToFull = false;
      try {
        final LspSemanticTokensResult? delta = await _features
            ._send<LspSemanticTokensResult>(
              feature: LspLanguageFeature.semanticTokens,
              method: 'textDocument/semanticTokens/full/delta',
              model: model,
              token: token,
              params: (String _) => <String, Object?>{
                'textDocument': _textDocument(uri),
                'previousResultId': previousState.resultId,
              },
              decode: (Object? result) => result == null
                  ? null
                  : lspSemanticTokensDeltaFromJson(
                      result,
                      previousData: previousState.data,
                      legend: legend,
                    ),
            );
        if (delta != null) {
          _store(uri, delta);
          return delta;
        }
        // `null` may mean cancelled, stale or a null server result. Only
        // cancellation/staleness stops here; a null delta response falls back
        // to a full request.
        if (token.isCancelled ||
            !_features.client.isRunning ||
            _features.uriForDocument(model) != uri) {
          return null;
        }
        fallBackToFull = true;
      } on LspFeatureException {
        // Delta failure (server lost its cache, malformed delta, …): fall back
        // to a full request unless the request was cancelled / connection lost.
        if (token.isCancelled || !_features.client.isRunning) rethrow;
        fallBackToFull = true;
      }
      if (fallBackToFull) resetDeltaState(uri);
    }

    final LspSemanticTokensResult? full = await _features
        ._send<LspSemanticTokensResult>(
          feature: LspLanguageFeature.semanticTokens,
          model: model,
          token: token,
          params: (String _) => <String, Object?>{
            'textDocument': _textDocument(uri),
          },
          decode: (Object? result) => result == null
              ? null
              : lspSemanticTokensFullFromJson(result, legend),
        );
    if (full != null) _store(uri, full);
    return full;
  }

  @override
  Future<SemanticTokens?> provideDocumentSemanticTokens(
    Document model,
    CancellationToken token,
  ) async {
    final LspSemanticTokensResult? result = await provideSemanticTokensDetailed(
      model,
      token,
    );
    return result?.toSemanticTokens();
  }

  /// Range request with metadata; requires `semanticTokensProvider.range`.
  Future<LspSemanticTokensResult?> provideRangeSemanticTokensDetailed(
    Document model,
    Range range,
    CancellationToken token,
  ) {
    if (!supportsRange) return Future<LspSemanticTokensResult?>.value();
    return _features._send<LspSemanticTokensResult>(
      feature: LspLanguageFeature.semanticTokens,
      method: 'textDocument/semanticTokens/range',
      model: model,
      token: token,
      params: (String uri) => <String, Object?>{
        'textDocument': _textDocument(uri),
        'range': monacoRangeToLspRange(range).toJson(),
      },
      decode: (Object? result) => result == null
          ? null
          : lspSemanticTokensRangeFromJson(result, legend),
    );
  }

  @override
  Future<SemanticTokens?> provideDocumentRangeSemanticTokens(
    Document model,
    Range range,
    CancellationToken token,
  ) async {
    final LspSemanticTokensResult? result =
        await provideRangeSemanticTokensDetailed(model, range, token);
    return result?.toSemanticTokens();
  }

  // -------------------------------------------------------------------------
  // Optional capability bridges
  //
  // Upstream's `DocumentSemanticTokensProvider` has three optional members
  // beyond the required `getLegend`/`provideDocumentSemanticTokens`
  // (`languages.ts:2558`): the `lastResultId` argument,
  // `releaseDocumentSemanticTokens(resultId)` and `onDidChange`. The LSP
  // adapter already implements the protocol-level delta flow per document, so
  // these members are `implements` + forwarding only: they add the port's
  // Dart-side capability shape without changing which LSP requests are sent.
  // -------------------------------------------------------------------------

  /// 1:1: `DocumentSemanticTokensProvider.provideDocumentSemanticTokens(model,
  /// lastResultId, token)`.
  ///
  /// The adapter caches the previous `resultId` per document itself (the
  /// `textDocument/semanticTokens/full/delta` step in
  /// [provideSemanticTokensDetailed]), so [lastResultId] needs no forwarding:
  /// the same document always makes the same delta/full decision. The returned
  /// object is a full [SemanticTokens] (any delta edits already applied), which
  /// is the shape [SemanticTokensService] accepts from a delta-capable
  /// provider; it carries the server response's `resultId` and `rawData`, so
  /// the service records `lastResultId` and can pass it back to
  /// [releaseDocumentSemanticTokens] (and to the next request) as upstream's
  /// `ModelSemanticColoring` / `DocumentSemanticTokensAdapter` do.
  @override
  Future<Object?> provideDocumentSemanticTokensWithResultId(
    Document model,
    String? lastResultId,
    CancellationToken token,
  ) => provideDocumentSemanticTokens(model, token);

  /// 1:1: `DocumentSemanticTokensProvider.releaseDocumentSemanticTokens(resultId)`.
  ///
  /// Upstream only drops the provider's cached previous result, so the *next*
  /// request for that document is a full one (`DocumentSemanticTokensAdapter.
  /// releaseDocumentSemanticColoring` -> `_previousResults.delete(resultId)`).
  /// The adapter's cache is keyed by document URI, so the matching entry is
  /// found by its stored `resultId`; an unknown or null id releases nothing,
  /// exactly like deleting a missing map entry. No LSP request is sent.
  /// `SemanticTokensService.releaseLastResult()` reaches this with the
  /// `resultId` projected by [LspSemanticTokensResult.toSemanticTokens].
  @override
  void releaseDocumentSemanticTokens(String? resultId) {
    if (resultId == null) return;
    _states.removeWhere(
      (String _, _SemanticTokensState state) => state.resultId == resultId,
    );
  }

  /// 1:1: `onDidChange?: Event<void>` on both
  /// `DocumentSemanticTokensProvider` and
  /// `DocumentRangeSemanticTokensProvider`.
  ///
  /// The port's LSP event surface is the broadcast
  /// [onDidChangeSemanticTokens] stream; this bridge adapts it to upstream's
  /// `(listener) => disposable` shape. One shared subscription is opened
  /// lazily for the first listener and cancelled when the last one is
  /// disposed, so no listener means no subscription.
  @override
  MonacoDisposable Function(void Function() listener)? get onDidChange =>
      _onDidChange;

  final Set<void Function()> _changeListeners = <void Function()>{};
  StreamSubscription<void>? _changeSubscription;

  MonacoDisposable _onDidChange(void Function() listener) {
    _changeListeners.add(listener);
    _changeSubscription ??= onDidChangeSemanticTokens.listen((void _) {
      for (final void Function() each
          in List<void Function()>.of(_changeListeners)) {
        each();
      }
    });
    bool disposed = false;
    return () {
      if (disposed) return;
      disposed = true;
      _changeListeners.remove(listener);
      if (_changeListeners.isEmpty) {
        final StreamSubscription<void>? subscription = _changeSubscription;
        _changeSubscription = null;
        unawaited(subscription?.cancel());
      }
    };
  }
}

// ---------------------------------------------------------------------------
// Document color + color presentations
// ---------------------------------------------------------------------------

/// [DocumentColorProvider] backed by `textDocument/documentColor`, plus
/// `textDocument/colorPresentation` ([provideColorPresentations]).
///
/// `language/color.dart` has no color-presentation provider interface, so
/// [provideColorPresentations] returns the LSP adapter type
/// [LspColorPresentation] (label + `textEdit` + `additionalTextEdits`).
class LspDocumentColorProvider implements DocumentColorProvider {
  LspDocumentColorProvider(this._features);

  final LspLanguageFeatures _features;

  /// Whether the server advertised `colorProvider`.
  bool get supportsColor =>
      _features.supports(LspLanguageFeature.documentColor);

  /// Backing `colorProvider` capability presence.
  bool get supportsPresentations => supportsColor;

  @override
  Future<List<MonacoColorInformation>?> provideDocumentColors(
    Document model,
    CancellationToken token,
  ) {
    if (!supportsColor) return Future<List<MonacoColorInformation>?>.value();
    return _features._send<List<MonacoColorInformation>>(
      feature: LspLanguageFeature.documentColor,
      model: model,
      token: token,
      params: (String uri) => <String, Object?>{
        'textDocument': _textDocument(uri),
      },
      decode: (Object? result) =>
          result == null ? null : lspDocumentColorsFromJson(result),
    );
  }

  /// `textDocument/colorPresentation` for [color] in [range].
  ///
  /// Sends `{textDocument, color, range}` (color channels as `0..1` doubles,
  /// range 0-based) and returns the presentations. `null` when unavailable/
  /// cancelled/stale; malformed entries are skipped; errors throw
  /// [LspFeatureException].
  Future<List<LspColorPresentation>?> provideColorPresentations(
    Document model,
    MonacoColor color,
    Range range,
    CancellationToken token,
  ) {
    if (!supportsPresentations) {
      return Future<List<LspColorPresentation>?>.value();
    }
    return _features._send<List<LspColorPresentation>>(
      feature: LspLanguageFeature.documentColor,
      method: 'textDocument/colorPresentation',
      model: model,
      token: token,
      params: (String uri) => <String, Object?>{
        'textDocument': _textDocument(uri),
        'color': monacoColorToLspColor(color),
        'range': monacoRangeToLspRange(range).toJson(),
      },
      decode: (Object? result) =>
          result == null ? null : lspColorPresentationsFromJson(result),
    );
  }
}

// ---------------------------------------------------------------------------
// Linked editing
// ---------------------------------------------------------------------------

/// [LinkedEditingRangeProvider] backed by
/// `textDocument/linkedEditingRange`.
///
/// The server's `wordPattern` JS regex source is kept on
/// `LinkedEditingRanges.wordPatternSource` and compiled into `wordPattern`
/// when supported (see [lspLinkedEditingRangesFromJson]).
class LspLinkedEditingProvider implements LinkedEditingRangeProvider {
  LspLinkedEditingProvider(this._features);

  final LspLanguageFeatures _features;

  /// Whether the server advertised `linkedEditingRangeProvider`.
  bool get supportsLinkedEditing =>
      _features.supports(LspLanguageFeature.linkedEditing);

  @override
  Future<LinkedEditingRanges?> provideLinkedEditingRanges(
    Document model,
    Position position,
    CancellationToken token,
  ) {
    if (!supportsLinkedEditing) {
      return Future<LinkedEditingRanges?>.value();
    }
    return _features._send<LinkedEditingRanges>(
      feature: LspLanguageFeature.linkedEditing,
      model: model,
      token: token,
      params: (String uri) => _textDocumentPosition(uri, position),
      decode: lspLinkedEditingRangesFromJson,
    );
  }
}

// ---------------------------------------------------------------------------
// Workspace symbols
// ---------------------------------------------------------------------------

/// [WorkspaceSymbolProvider] backed by `workspace/symbol`, plus
/// `workspaceSymbol/resolve` when the server advertises
/// `workspaceSymbolProvider.resolveProvider: true` (LSP 3.17
/// `WorkspaceSymbolOptions`; the request method is `workspaceSymbol/resolve`,
/// not `workspace/symbol/resolve`).
///
/// Workspace symbols are not bound to one document; the provider only sends
/// the query (`{query}`). `location` from `Location` or the LSP 3.17
/// `{uri}`-only form maps to [WorkspaceSymbol]; the uri-only form falls back to
/// `Range(1, 1, 1, 1)` because the existing [MonacoLocation] requires a range
/// and sets [WorkspaceSymbol.hasRange] to `false` so `workspaceSymbol/resolve`
/// sends `{uri}` only. `tags` and the opaque `data` survive the round trip.
///
/// Upstream vscode-languageclient `WorkspaceSymbolFeature` only defines
/// `resolveWorkspaceSymbol` when `resolveProvider === true`; this provider
/// implements [WorkspaceSymbolResolveCapability] so
/// `WorkspaceSymbolItem.canResolve` mirrors that runtime capability (the port
/// re-reads server capabilities on every call, whereas the class shape is
/// fixed).
class LspWorkspaceSymbolProvider
    implements
        WorkspaceSymbolProvider,
        WorkspaceSymbolResolveProvider,
        WorkspaceSymbolResolveCapability {
  LspWorkspaceSymbolProvider(this._features);

  final LspLanguageFeatures _features;

  /// Whether the server advertised `workspaceSymbolProvider`.
  bool get supportsWorkspaceSymbols =>
      _features.supports(LspLanguageFeature.workspaceSymbol);

  /// Whether the server advertised `workspaceSymbolProvider.resolveProvider:
  /// true`.
  bool get supportsResolve => _features.supportsWorkspaceSymbolResolve;

  @override
  bool get supportsWorkspaceSymbolResolve => supportsResolve;

  @override
  Future<List<WorkspaceSymbol>?> provideWorkspaceSymbols(
    String query,
    CancellationToken token,
  ) {
    if (!supportsWorkspaceSymbols) {
      return Future<List<WorkspaceSymbol>?>.value();
    }
    return _features._sendRaw<List<WorkspaceSymbol>>(
      method: LspLanguageFeature.workspaceSymbol.requestMethod,
      token: token,
      params: <String, Object?>{'query': query},
      decode: lspWorkspaceSymbolsFromJson,
    );
  }

  /// `workspaceSymbol/resolve` for a symbol returned by
  /// [provideWorkspaceSymbols] (normally the cached original symbol, so its
  /// `data`/`tags`/`location` are the server's).
  ///
  /// Re-encodes the symbol with [lspWorkspaceSymbolToJson] (uri-only locations
  /// stay `{uri}` only), sends `workspaceSymbol/resolve`, and overlays the
  /// resolved fields on the request object so an answer that omits `data`,
  /// `tags` or `containerName` keeps the unresolved values. Returns `null`
  /// without a request when the server did not advertise
  /// `workspaceSymbolProvider.resolveProvider: true`, the token is cancelled,
  /// the client is not running, the server answers `null` or `-32800`, or
  /// local cancellation fires (`$/cancelRequest` is sent). Server errors and
  /// malformed responses throw [LspFeatureException] with method
  /// `workspaceSymbol/resolve`.
  @override
  Future<WorkspaceSymbol?> resolveWorkspaceSymbol(
    WorkspaceSymbol symbol,
    CancellationToken token,
  ) {
    if (!supportsResolve) return Future<WorkspaceSymbol?>.value();
    final Map<String, Object?> params = lspWorkspaceSymbolToJson(symbol);
    return _features._sendRaw<WorkspaceSymbol>(
      method: 'workspaceSymbol/resolve',
      token: token,
      params: params,
      decode: (Object? result) => result == null
          ? null
          : lspWorkspaceSymbolFromJson(
              lspMergeResolveJson(params, result, 'WorkspaceSymbol'),
            ),
    );
  }
}
