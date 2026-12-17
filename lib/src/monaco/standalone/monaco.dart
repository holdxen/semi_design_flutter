// Standalone Monaco-style facade over the Flutter editor pieces.
//
// It owns global model/command/keybinding/theme/marker registration and creates
// controllers that inherit registered commands. Widgets still take an explicit
// controller, so the facade is optional (the `Monaco.instance` global exists
// for hosts that want the upstream singleton shape).
//
// The 38 upstream standalone exports are mapped as follows:
//   * create/createModel/createDiffEditor/... -> methods here;
//   * onDid* events -> `MonacoEvent` fields;
//   * ICommandDescriptor / IKeybindingRule / ILinkOpener / ICodeEditorOpener ->
//     Dart value types (Dart has no TypeScript interface declarations);
//   * createWebWorker/colorizeElement (DOM-only hooks) -> explicit
//     UnsupportedError; colorize/tokenize return Dart tokens / HTML strings.
import 'dart:convert' show HtmlEscape;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;

import '../commands/keybinding.dart';
import '../controller/clipboard.dart';
import '../controller/editor_options.dart';
import '../controller/monaco_editor_controller.dart';
import '../editor_view/monaco_builtin_themes.dart'
    show MonacoTheme, MonacoThemes;
import '../language/formatting.dart';
import '../language/language_configuration.dart';
import '../language/marker_service.dart';
import '../language/tokenization/tokenization.dart';
import '../languages/builtin_tokenizers.dart';
import '../textbuffer/document.dart';
import '../textbuffer/range.dart';
import '../textmate/textmate.dart' show RawTheme;

export '../language/tokenization/tokenization.dart';
export '../languages/languages.dart';

/// A disposable returned by event subscriptions and command registration.
class MonacoSubscription {
  MonacoSubscription(this._dispose);

  final void Function() _dispose;
  bool _disposed = false;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _dispose();
  }
}

/// A tiny listenable event, mirroring Monaco's `IEvent<T>`.
class MonacoEvent<T> {
  final List<void Function(T)> _listeners = <void Function(T)>[];

  MonacoSubscription listen(void Function(T) listener) {
    _listeners.add(listener);
    return MonacoSubscription(() => _listeners.remove(listener));
  }

  void emit(T value) {
    for (final void Function(T) listener in List<void Function(T)>.of(
      _listeners,
    )) {
      listener(value);
    }
  }
}

/// Upstream `ICommandDescriptor` shape.
class MonacoCommandDescriptor {
  const MonacoCommandDescriptor({
    required this.id,
    required this.handler,
    this.allowReadOnly = false,
  });

  final String id;
  final MonacoEditorCommandHandler handler;
  final bool allowReadOnly;
}

/// Upstream `ILinkOpener` (Dart callback).
typedef MonacoLinkOpener = bool Function(String link);

/// Upstream `ICodeEditorOpener` (Dart callback).
typedef MonacoCodeEditorOpener = bool Function(
  MonacoModel source,
  MonacoModel target,
  Range? selection,
);

/// One model owned by [MonacoModelService].
///
/// Mirrors the lifecycle of an upstream `ITextModel`:
///   * [id] is the model URI and identity (`getModel(id)`);
///   * [languageId] behaves like `ITextModel.setLanguage`: writing the same id
///     is a no-op, a change notifies the owning service and therefore
///     `Monaco.onDidChangeModelLanguage`;
///   * [dispose] removes the model from its service, fires
///     `onWillDisposeModel` once and releases an owned [Document]. This works
///     even when the model was not destroyed through the service, like
///     upstream `model.dispose()`.
class MonacoModel {
  MonacoModel({
    required this.id,
    required this.document,
    required String languageId,
    bool ownsDocument = false,
    void Function(MonacoModel model)? onDispose,
    void Function(
      MonacoModel model,
      String oldLanguageId,
      String newLanguageId,
    )?
    onLanguageChanged,
  }) : _ownsDocument = ownsDocument,
       _onDispose = onDispose,
       _onLanguageChanged = onLanguageChanged,
       _languageId = languageId;

  final String id;
  final Document document;
  final bool _ownsDocument;
  final void Function(MonacoModel model)? _onDispose;
  final void Function(
    MonacoModel model,
    String oldLanguageId,
    String newLanguageId,
  )?
  _onLanguageChanged;
  String _languageId;
  bool _disposed = false;

  bool get isDisposed => _disposed;

  /// User-facing URI; Monaco uses the model URI as its identity.
  String get uri => id;

  /// Upstream `ITextModel.getLanguageId` / `setLanguage`.
  String get languageId => _languageId;

  set languageId(String value) {
    if (_languageId == value) return;
    final String oldLanguageId = _languageId;
    _languageId = value;
    _onLanguageChanged?.call(this, oldLanguageId, value);
  }

  void dispose() {
    if (_disposed) return;
    final void Function(MonacoModel model)? onDispose = _onDispose;
    if (onDispose != null) {
      // Route through the owning service so the model is removed from the
      // service and `onWillDisposeModel` fires exactly once.
      onDispose(this);
      return;
    }
    _markDisposed();
    _disposeOwnedDocument();
  }

  void _markDisposed() {
    _disposed = true;
  }

  void _disposeOwnedDocument() {
    if (_ownsDocument) document.dispose();
  }
}

class MonacoModelService {
  final Map<String, MonacoModel> _models = <String, MonacoModel>{};
  final List<void Function(MonacoModel)> _onCreate =
      <void Function(MonacoModel)>[];
  final List<void Function(MonacoModel)> _onWillDispose =
      <void Function(MonacoModel)>[];
  final List<void Function(MonacoModel, String)> _onLanguage =
      <void Function(MonacoModel, String)>[];

  void addCreateListener(void Function(MonacoModel) listener) =>
      _onCreate.add(listener);
  void addWillDisposeListener(void Function(MonacoModel) listener) =>
      _onWillDispose.add(listener);
  void addLanguageListener(void Function(MonacoModel, String) listener) =>
      _onLanguage.add(listener);

  /// Creates a model and registers it under [id] (the model URI).
  ///
  /// Upstream `ModelService.createModel` throws when a model with the same URI
  /// already exists (`ModelService: Cannot add model because it already
  /// exists!`); [StateError] is the Dart equivalent.
  MonacoModel createModel({
    required String id,
    String text = '',
    String languageId = 'plaintext',
    Document? document,
  }) {
    if (_models.containsKey(id)) {
      throw StateError(
        'ModelService: Cannot add model because it already exists! ($id)',
      );
    }
    final MonacoModel model = MonacoModel(
      id: id,
      document: document ?? Document.create(text),
      languageId: languageId,
      ownsDocument: document == null,
      onDispose: _handleModelDisposed,
      onLanguageChanged: _handleLanguageChanged,
    );
    _models[id] = model;
    for (final void Function(MonacoModel) listener
        in List<void Function(MonacoModel)>.of(_onCreate)) {
      listener(model);
    }
    return model;
  }

  MonacoModel? getModel(String id) => _models[id];
  Iterable<MonacoModel> get models => _models.values;

  /// Upstream `setModelLanguage` / `ITextModel.setLanguage`: a same-language
  /// write is a no-op and does not fire a language-change event.
  void setModelLanguage(MonacoModel model, String languageId) {
    model.languageId = languageId;
  }

  /// Destroys the model registered under [id] (upstream `destroyModel`):
  /// removes it, disposes it and fires `onWillDisposeModel` once.
  void removeModel(String id) {
    final MonacoModel? model = _models[id];
    if (model == null) return;
    model.dispose();
  }

  void _handleModelDisposed(MonacoModel model) {
    final bool registered = identical(_models[model.id], model);
    if (registered) _models.remove(model.id);
    model._markDisposed();
    try {
      if (registered) {
        for (final void Function(MonacoModel) listener
            in List<void Function(MonacoModel)>.of(_onWillDispose)) {
          listener(model);
        }
      }
    } finally {
      model._disposeOwnedDocument();
    }
  }

  void _handleLanguageChanged(
    MonacoModel model,
    String oldLanguageId,
    String newLanguageId,
  ) {
    // A model that was already removed/disposed keeps its own language value
    // but no longer emits service-level events (upstream removes the model's
    // listeners when it is disposed).
    if (!identical(_models[model.id], model)) return;
    for (final void Function(MonacoModel, String) listener
        in List<void Function(MonacoModel, String)>.of(_onLanguage)) {
      listener(model, newLanguageId);
    }
  }

  void dispose() {
    for (final String id in List<String>.of(_models.keys)) {
      removeModel(id);
    }
    _models.clear();
    _onCreate.clear();
    _onWillDispose.clear();
    _onLanguage.clear();
  }
}

/// A created diff editor pair. In this Flutter port the widget side is
/// `EditableDiffEditor` / `SemiDiffEditor`; the facade only owns the two
/// controllers/models and their disposal.
class MonacoDiffEditor {
  MonacoDiffEditor({
    required this.original,
    required this.modified,
    required this.originalController,
    required this.modifiedController,
  });

  final MonacoModel original;
  final MonacoModel modified;
  final MonacoEditorController originalController;
  final MonacoEditorController modifiedController;
  bool _disposed = false;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    originalController.dispose();
    modifiedController.dispose();
  }
}

class MonacoMultiFileDiffEditor {
  MonacoMultiFileDiffEditor(this.editors);

  final List<MonacoDiffEditor> editors;

  void dispose() {
    for (final MonacoDiffEditor editor in editors) {
      editor.dispose();
    }
  }
}

/// One token from [Monaco.tokenize].
///
/// For tokens produced by a registered language tokenizer (the real path):
/// * [type] is the canonical token class with the language postfix stripped
///   (`keyword`, `delimiter.parenthesis`, `string.key`, ...), or `text` for
///   unscoped text;
/// * [scope] is the upstream scoped token type including the postfix
///   (`keyword.ts`, `delimiter.parenthesis.ts`, `tag.css`, ...), or null for
///   unscoped text;
/// * [language] is the token's language postfix (`ts`, `css`, ...), or null
///   for unscoped text. Embedded-language tokens (CSS inside HTML `<style>`)
///   keep their own postfix, which also appears in [type] (`tag.css`);
/// * [isFallback] is false.
///
/// For tokens produced by the generic regex fallback (no tokenizer is
/// registered for the requested language): [type] is the generic
/// keyword/identifier/number/string/delimiter/text classification, [scope] and
/// [language] are null, and [isFallback] is **true**. Such tokens are a
/// best-effort fallback, not a language tokenizer; use
/// [Monaco.tokenizeResult] to inspect the source explicitly.
class MonacoToken {
  const MonacoToken({
    required this.text,
    required this.startIndex,
    required this.endIndex,
    required this.type,
    this.scope,
    this.language,
    this.isFallback = false,
  });

  final String text;
  final int startIndex;
  final int endIndex;
  final String type;

  /// Upstream scoped token type (`keyword.ts`, `string.key.json`, ...), or
  /// null for unscoped text and for fallback tokens.
  final String? scope;

  /// Language postfix of the token (`ts`, `js`, `css`, `json`, `html`), or null
  /// for unscoped text and for fallback tokens.
  final String? language;

  /// True when this token came from the generic regex fallback rather than a
  /// registered language tokenizer.
  final bool isFallback;

  @override
  String toString() =>
      '$startIndex-$endIndex:$type${scope == null ? '' : '[$scope]'}'
      '${isFallback ? '(fallback)' : ''}';
}

/// Where [Monaco.tokenizeResult]'s tokens came from.
enum MonacoTokenizationSource {
  /// A real language tokenizer registered in [Monaco.tokenizers] produced the
  /// tokens. This includes `plaintext`, whose real tokenizer emits no scopes
  /// (one `text` token per non-empty line), matching upstream `nullTokenize`.
  languageTokenizer,

  /// No tokenizer is registered for the language, so the generic regex
  /// fallback produced the tokens. Every token has
  /// [MonacoToken.isFallback] set to true.
  fallbackRegex,
}

/// Source-aware result of [Monaco.tokenizeResult].
class MonacoTokenizationResult {
  const MonacoTokenizationResult({
    required this.languageId,
    required this.source,
    required this.tokens,
  });

  final String languageId;
  final MonacoTokenizationSource source;
  final List<MonacoToken> tokens;

  /// Whether the generic regex fallback was used (no registered tokenizer).
  bool get usedFallback => source == MonacoTokenizationSource.fallbackRegex;
}

/// Upstream `createMonacoEditorAPI()` result shape: a thin namespace over
/// [Monaco] with the editor namespace's most used entry points.
class MonacoEditorAPI {
  MonacoEditorAPI(this._monaco);

  final Monaco _monaco;

  MonacoModel createModel({
    required String id,
    String text = '',
    String languageId = 'plaintext',
    Document? document,
  }) => _monaco.createModel(
    id: id,
    text: text,
    languageId: languageId,
    document: document,
  );

  MonacoModel? getModel(String id) => _monaco.getModel(id);
  Iterable<MonacoModel> getModels() => _monaco.getModels();
  void setModelLanguage(MonacoModel model, String languageId) =>
      _monaco.setModelLanguage(model, languageId);

  void setModelMarkers(
    MonacoModel model,
    String owner,
    List<MarkerData> markers,
  ) => _monaco.setModelMarkers(model, owner, markers);

  void removeAllMarkers({MonacoModel? model, String? owner}) =>
      _monaco.removeAllMarkers(model: model, owner: owner);

  List<MarkerData> getModelMarkers(
    MonacoModel model, {
    String? owner,
    MarkerSeverity? severity,
    Set<MarkerSeverity>? severities,
    int? take,
  }) => _monaco.getModelMarkers(
    model,
    owner: owner,
    severity: severity,
    severities: severities,
    take: take,
  );

  /// Model/marker events, matching the upstream `monaco.editor` namespace.
  MonacoEvent<MonacoModel> get onDidCreateModel => _monaco.onDidCreateModel;
  MonacoEvent<MonacoModel> get onWillDisposeModel => _monaco.onWillDisposeModel;
  MonacoEvent<(MonacoModel, String)> get onDidChangeModelLanguage =>
      _monaco.onDidChangeModelLanguage;
  MonacoEvent<MonacoModel?> get onDidChangeMarkers =>
      _monaco.onDidChangeMarkers;

  MonacoEditorController create({
    String? text,
    String? languageId,
    MonacoEditorOptions? options,
    Document? model,
  }) => _monaco.createEditor(
    text: text,
    languageId: languageId,
    options: options,
    model: model,
  );

  MonacoDiffEditor createDiffEditor({
    required MonacoModel original,
    required MonacoModel modified,
    MonacoEditorOptions? options,
  }) => _monaco.createDiffEditor(
    original: original,
    modified: modified,
    options: options,
  );

  MonacoTheme defineTheme({
    required String id,
    required String base,
    Map<String, Color> colors = const <String, Color>{},
    Map<String, Color> semanticTokenColors = const <String, Color>{},
    RawTheme? tokenTheme,
  }) => _monaco.defineTheme(
    id: id,
    base: base,
    colors: colors,
    semanticTokenColors: semanticTokenColors,
    tokenTheme: tokenTheme,
  );

  void setTheme(String id) => _monaco.setTheme(id);

  MonacoSubscription addCommand(MonacoCommandDescriptor descriptor) =>
      _monaco.addCommand(descriptor);

  void registerCommand(
    String id,
    MonacoEditorCommandHandler handler, {
    bool allowReadOnly = false,
  }) => _monaco.registerCommand(id, handler, allowReadOnly: allowReadOnly);
}

class Monaco {
  /// Convenience global instance; callers may also construct their own.
  static final Monaco instance = Monaco();

  final MonacoModelService models = MonacoModelService();
  final MarkerService markers = MarkerService();

  /// Registry of real language tokenizers (`languageId -> support`).
  ///
  /// Built-ins (JSON/JSONC, plaintext, TypeScript, JavaScript, CSS, HTML) are
  /// registered by the constructor. Register a custom language with
  /// [registerTokenizer] (or `tokenizers.register(...)`); a language without
  /// a registered tokenizer is tokenized by the generic regex fallback, which
  /// [tokenizeResult] reports as [MonacoTokenizationSource.fallbackRegex] and
  /// whose tokens carry `isFallback: true`.
  final LanguageTokenizationRegistry tokenizers =
      LanguageTokenizationRegistry();
  final Map<String, ({MonacoEditorCommandHandler handler, bool allowReadOnly})>
  _commands =
      <String, ({MonacoEditorCommandHandler handler, bool allowReadOnly})>{};
  final List<KeybindingRule> _keybindingRules = <KeybindingRule>[];
  final ValueNotifier<int> _keybindingRevision = ValueNotifier<int>(0);
  final List<MonacoEditorController> _editors = <MonacoEditorController>[];
  final Set<MonacoEditorController> _attachedEditors =
      <MonacoEditorController>{};
  final List<MonacoDiffEditor> _diffEditors = <MonacoDiffEditor>[];
  final List<MonacoLinkOpener> _linkOpeners = <MonacoLinkOpener>[];
  final List<MonacoCodeEditorOpener> _editorOpeners =
      <MonacoCodeEditorOpener>[];
  MonacoModel? _disposingModel;

  final MonacoEvent<MonacoEditorController> onDidCreateEditor =
      MonacoEvent<MonacoEditorController>();
  final MonacoEvent<MonacoDiffEditor> onDidCreateDiffEditor =
      MonacoEvent<MonacoDiffEditor>();
  final MonacoEvent<MonacoModel> onDidCreateModel = MonacoEvent<MonacoModel>();
  final MonacoEvent<MonacoModel> onWillDisposeModel =
      MonacoEvent<MonacoModel>();
  final MonacoEvent<(MonacoModel, String)> onDidChangeModelLanguage =
      MonacoEvent<(MonacoModel, String)>();
  final MonacoEvent<MonacoModel?> onDidChangeMarkers =
      MonacoEvent<MonacoModel?>();

  Monaco() {
    registerBuiltinTokenizers(tokenizers);
    models.addCreateListener(onDidCreateModel.emit);
    models.addWillDisposeListener(onWillDisposeModel.emit);
    models.addLanguageListener((MonacoModel model, String language) {
      for (final MonacoEditorController controller in <MonacoEditorController>{
        ..._editors,
        ..._attachedEditors,
      }) {
        if (identical(controller.model, model.document)) {
          controller.languageId = language;
        }
      }
      onDidChangeModelLanguage.emit((model, language));
    });
    markers.addChangeListener(_handleMarkerChange);
  }

  /// Maps a marker resource key back to its model. Markers published through
  /// this facade are keyed by [MonacoModel.document] (the accepted
  /// `Document`-key shape), so resources are matched by document identity.
  /// Other keys (a bare URI string, a `Uri`, or a non-model `Document`) are
  /// still valid resources, but their change events report null.
  MonacoModel? _modelForResource(Object resource) {
    if (_disposingModel != null &&
        identical(_disposingModel!.document, resource)) {
      return _disposingModel;
    }
    for (final MonacoModel model in models.models) {
      if (identical(model.document, resource)) return model;
    }
    return null;
  }

  /// Forwards marker changes to [onDidChangeMarkers], one event per affected
  /// resource. The payload is the owning [MonacoModel], or null when the
  /// resource is not one of this facade's models. Unlike upstream's
  /// `readonly URI[]` payload (an accepted API-shape difference), the event
  /// still fires only for actual changes and never twice for one operation.
  void _handleMarkerChange(MarkerChange change) {
    for (final Object resource in change.resources) {
      onDidChangeMarkers.emit(_modelForResource(resource));
    }
  }

  MonacoTheme defineTheme({
    required String id,
    required String base,
    Map<String, Color> colors = const <String, Color>{},
    Map<String, Color> semanticTokenColors = const <String, Color>{},
    RawTheme? tokenTheme,
  }) => MonacoThemes.defineTheme(
    id: id,
    base: base,
    colors: colors,
    semanticTokenColors: semanticTokenColors,
    tokenTheme: tokenTheme,
  );

  void setTheme(String id) => MonacoThemes.setTheme(id);

  /// Toggles between the current theme and its high-contrast counterpart;
  /// subsequent calls restore the previously active theme. Dart equivalent of
  /// the upstream `editor.action.toggleHighContrast` action.
  void toggleHighContrast() => MonacoThemes.toggleHighContrast();

  /// Enables/disables automatic high-contrast theme switching from a
  /// platform/host high-contrast signal.
  void setAutoDetectHighContrast(bool autoDetect) =>
      MonacoThemes.setAutoDetectHighContrast(autoDetect);

  /// Reports a host/platform high-contrast state; while auto-detection is
  /// enabled this switches the active theme to its high-contrast counterpart
  /// (or back) while preserving the dark/light base.
  void setHighContrastActive(bool active) =>
      MonacoThemes.setHighContrastActive(active);

  bool get isHighContrastActive => MonacoThemes.highContrastActive;

  bool get autoDetectHighContrast => MonacoThemes.autoDetectHighContrast;

  /// Font metrics are re-measured by the widgets on rebuild; the facade hook is
  /// kept for API parity and does not need to invalidate a global cache.
  void remeasureFonts() {}

  List<KeybindingRule> get keybindingRules =>
      List<KeybindingRule>.unmodifiable(_keybindingRules);

  /// Changes whenever a global keybinding is added or removed.
  ValueListenable<int> get keybindingRevision => _keybindingRevision;

  void registerCommand(
    String id,
    MonacoEditorCommandHandler handler, {
    bool allowReadOnly = false,
  }) {
    _commands[id] = (handler: handler, allowReadOnly: allowReadOnly);
    for (final MonacoEditorController controller in <MonacoEditorController>{
      ..._editors,
      ..._attachedEditors,
    }) {
      controller.registerCommand(id, handler, allowReadOnly: allowReadOnly);
    }
  }

  /// Registers a command and optionally its keybindings in one call.
  MonacoSubscription addEditorAction({
    required String id,
    required MonacoEditorCommandHandler handler,
    bool allowReadOnly = false,
    Iterable<KeybindingRule>? keybindings,
  }) {
    registerCommand(id, handler, allowReadOnly: allowReadOnly);
    if (keybindings != null) addKeybindingRules(keybindings);
    return MonacoSubscription(() {
      _commands.remove(id);
    });
  }

  /// Upstream `addCommand` shape.
  MonacoSubscription addCommand(MonacoCommandDescriptor descriptor) {
    registerCommand(
      descriptor.id,
      descriptor.handler,
      allowReadOnly: descriptor.allowReadOnly,
    );
    return MonacoSubscription(() {
      _commands.remove(descriptor.id);
    });
  }

  MonacoSubscription addKeybindingRule(KeybindingRule rule) {
    final KeybindingRule effective = _withGlobalWeight(rule);
    _keybindingRules.add(effective);
    _keybindingRevision.value++;
    return MonacoSubscription(() {
      if (_keybindingRules.remove(effective)) _keybindingRevision.value++;
    });
  }

  MonacoSubscription addKeybindingRules(Iterable<KeybindingRule> rules) {
    final List<KeybindingRule> added = <KeybindingRule>[
      for (final KeybindingRule rule in rules) _withGlobalWeight(rule),
    ];
    _keybindingRules.addAll(added);
    if (added.isNotEmpty) _keybindingRevision.value++;
    return MonacoSubscription(() {
      bool changed = false;
      for (final KeybindingRule rule in added) {
        changed = _keybindingRules.remove(rule) || changed;
      }
      if (changed) _keybindingRevision.value++;
    });
  }

  KeybindingRule _withGlobalWeight(KeybindingRule rule) => KeybindingRule(
    rule.chord,
    rule.commandId,
    when: rule.when,
    weight: rule.weight < 1000 ? 1000 : rule.weight,
    nextChord: rule.nextChord,
  );

  /// Connect a widget-owned or host-owned controller to this facade's globals.
  void attachEditor(MonacoEditorController controller) {
    _attachedEditors.add(controller);
    for (final MapEntry<
          String,
          ({MonacoEditorCommandHandler handler, bool allowReadOnly})
        >
        entry
        in _commands.entries) {
      controller.registerCommand(
        entry.key,
        entry.value.handler,
        allowReadOnly: entry.value.allowReadOnly,
      );
    }
    MonacoModel? model;
    for (final MonacoModel candidate in models.models) {
      if (identical(candidate.document, controller.model)) {
        model = candidate;
        break;
      }
    }
    if (model != null) controller.languageId = model.languageId;
  }

  void detachEditor(MonacoEditorController controller) {
    _attachedEditors.remove(controller);
  }

  MonacoModel createModel({
    required String id,
    String text = '',
    String languageId = 'plaintext',
    Document? document,
  }) => models.createModel(
    id: id,
    text: text,
    languageId: languageId,
    document: document,
  );

  MonacoModel? getModel(String id) => models.getModel(id);
  Iterable<MonacoModel> getModels() => models.models;

  void setModelLanguage(MonacoModel model, String languageId) =>
      models.setModelLanguage(model, languageId);

  void setModelMarkers(
    MonacoModel model,
    String owner,
    List<MarkerData> markers,
  ) {
    this.markers.setMarkers(model.document, owner, markers);
  }

  /// Upstream `removeAllMarkers(owner)` clears that owner across every
  /// resource. With a [model] it only clears that model (all owners unless
  /// [owner] is given); with neither it clears every marker. No event fires
  /// when nothing changed.
  void removeAllMarkers({MonacoModel? model, String? owner}) {
    if (model != null) {
      markers.removeAll(model.document, owner: owner);
    } else if (owner != null) {
      markers.removeOwner(owner);
    } else {
      markers.clear();
    }
  }

  /// Upstream `getModelMarkers(filter)`: markers for [model], optionally
  /// filtered by [owner], a single [severity], a set of [severities] or a
  /// [take] limit.
  List<MarkerData> getModelMarkers(
    MonacoModel model, {
    String? owner,
    MarkerSeverity? severity,
    Set<MarkerSeverity>? severities,
    int? take,
  }) => markers.markersFor(
    model.document,
    owner: owner,
    severity: severity,
    severities: severities,
    take: take,
  );

  /// Upstream `destroyModel(uri)` + standalone cleanup: disposes the model
  /// (firing `onWillDisposeModel` once, after it left the service) and clears
  /// its markers. The marker change event still identifies the disposed model
  /// while the cleanup runs.
  void disposeModel(MonacoModel model) {
    if (identical(models.getModel(model.id), model)) {
      models.removeModel(model.id);
    } else if (!model.isDisposed) {
      // A stale or foreign model: never destroy a different model that
      // happens to own the same URI now.
      model.dispose();
    }
    final MonacoModel? previous = _disposingModel;
    _disposingModel = model;
    try {
      markers.removeAll(model.document);
    } finally {
      _disposingModel = previous;
    }
    if (!model.isDisposed) model.dispose();
  }

  MonacoEditorController createEditor({
    String? text,
    String? languageId,
    MonacoEditorOptions? options,
    Document? model,
    MonacoClipboard? clipboard,
    LanguageConfigurationRegistry? languageConfigurations,
    DocumentFormattingService? formattingService,
    DocumentRangeFormattingService? rangeFormattingService,
  }) {
    // Upstream editor creation with an existing model keeps the model's
    // language; an explicit `languageId` still wins.
    final String resolvedLanguageId =
        languageId ??
        (model == null ? null : _modelForResource(model)?.languageId) ??
        'plaintext';
    final MonacoEditorController controller = MonacoEditorController(
      text: text,
      languageId: resolvedLanguageId,
      options: options ?? MonacoEditorOptions.defaults,
      model: model,
      clipboard: clipboard,
      languageConfigurations: languageConfigurations,
      formattingService: formattingService,
      rangeFormattingService: rangeFormattingService,
    );
    for (final MapEntry<
          String,
          ({MonacoEditorCommandHandler handler, bool allowReadOnly})
        >
        entry
        in _commands.entries) {
      controller.registerCommand(
        entry.key,
        entry.value.handler,
        allowReadOnly: entry.value.allowReadOnly,
      );
    }
    _editors.add(controller);
    onDidCreateEditor.emit(controller);
    return controller;
  }

  List<MonacoEditorController> getEditors() =>
      List<MonacoEditorController>.unmodifiable(_editors);

  void disposeEditor(MonacoEditorController controller) {
    _editors.remove(controller);
    controller.dispose();
  }

  MonacoDiffEditor createDiffEditor({
    required MonacoModel original,
    required MonacoModel modified,
    MonacoEditorOptions? options,
  }) {
    final MonacoEditorController originalController = createEditor(
      model: original.document,
      languageId: original.languageId,
      options: options,
    );
    final MonacoEditorController modifiedController = createEditor(
      model: modified.document,
      languageId: modified.languageId,
      options: options,
    );
    final MonacoDiffEditor editor = MonacoDiffEditor(
      original: original,
      modified: modified,
      originalController: originalController,
      modifiedController: modifiedController,
    );
    _diffEditors.add(editor);
    onDidCreateDiffEditor.emit(editor);
    return editor;
  }

  List<MonacoDiffEditor> getDiffEditors() =>
      List<MonacoDiffEditor>.unmodifiable(_diffEditors);

  MonacoMultiFileDiffEditor createMultiFileDiffEditor({
    required List<MonacoModel> originalModels,
    required List<MonacoModel> modifiedModels,
    MonacoEditorOptions? options,
  }) {
    final int count = originalModels.length < modifiedModels.length
        ? originalModels.length
        : modifiedModels.length;
    return MonacoMultiFileDiffEditor(<MonacoDiffEditor>[
      for (int i = 0; i < count; i++)
        createDiffEditor(
          original: originalModels[i],
          modified: modifiedModels[i],
          options: options,
        ),
    ]);
  }

  /// DOM-specific in upstream; Flutter has no DOM worker implementation.
  Never createWebWorker() => throw UnsupportedError(
    'createWebWorker is not supported by the Flutter editor port; '
    'use a Dart isolate or a custom language service.',
  );

  /// DOM-specific in upstream; unavailable without a browser DOM.
  Never colorizeElement() => throw UnsupportedError(
    'colorizeElement needs a browser DOM element; use tokenize/colorize '
    'strings in Flutter.',
  );

  /// Escaped HTML view of a line/string, useful for non-widget hosts.
  ///
  /// Every token becomes `<span class="mtk-<type>">...</span>`, where `<type>`
  /// is the canonical token class ([MonacoToken.type]): real tokenizer classes
  /// such as `keyword`, `delimiter.parenthesis`, `string.key`, `tag`,
  /// `attribute.value.hex`, or the fallback's generic classes. Un-tokenized
  /// gaps (line breaks in real tokenizer output) are emitted as escaped plain
  /// text, so the returned HTML reproduces the input text when stripped.
  ///
  /// Fallback tokens (no language tokenizer registered, and `allowFallback`
  /// left true) additionally carry the `mtk-fallback` class, so consumers can
  /// tell a best-effort regex class from a real language token.
  String colorize(
    String text, {
    String languageId = 'plaintext',
    bool allowFallback = true,
  }) {
    final List<MonacoToken> tokens = tokenizeResult(
      text,
      languageId: languageId,
      allowFallback: allowFallback,
    ).tokens;
    final StringBuffer out = StringBuffer();
    int cursor = 0;
    for (final MonacoToken token in tokens) {
      if (token.startIndex > cursor) {
        out.write(
          const HtmlEscape().convert(text.substring(cursor, token.startIndex)),
        );
      }
      final String classes = token.isFallback
          ? 'mtk-${token.type} mtk-fallback'
          : 'mtk-${token.type}';
      out.write('<span class="$classes">');
      out.write(const HtmlEscape().convert(token.text));
      out.write('</span>');
      cursor = token.endIndex;
    }
    if (cursor < text.length) {
      out.write(const HtmlEscape().convert(text.substring(cursor)));
    }
    return out.toString();
  }

  String colorizeModelLine(
    MonacoModel model,
    int lineNumber, {
    int tabSize = 4,
  }) {
    final int line = lineNumber.clamp(1, model.document.getLineCount());
    return colorize(
      model.document.getLineContent(line),
      languageId: model.languageId,
    );
  }

  /// Registers a real language tokenizer for [languageId] (or replaces the
  /// existing one). Also available as `tokenizers.register(...)`.
  void registerTokenizer(String languageId, TokenizationSupport support) =>
      tokenizers.register(languageId, support);

  /// Unregisters the tokenizer for [languageId]; returns true when one was
  /// registered. After unregistering, [tokenize] for that language falls back
  /// explicitly (or throws with `allowFallback: false`).
  bool unregisterTokenizer(String languageId) =>
      tokenizers.unregister(languageId) != null;

  /// Whether a real language tokenizer is registered for [languageId].
  bool hasTokenizer(String languageId) => tokenizers.isRegistered(languageId);

  /// Tokenizes [text] and reports which implementation produced the tokens.
  ///
  /// A registered tokenizer (see [tokenizers], [registerTokenizer]) is used
  /// for [languageId]; the result source is
  /// [MonacoTokenizationSource.languageTokenizer] and tokens are per-line
  /// (never spanning `\n`), carrying both the canonical `type` and the
  /// upstream `scope`/`language`.
  ///
  /// When no tokenizer is registered and [allowFallback] is true (the
  /// default), the legacy generic regex runs. Its tokens are explicitly
  /// marked [MonacoToken.isFallback] == true and the result source is
  /// [MonacoTokenizationSource.fallbackRegex]; it must not be mistaken for a
  /// language tokenizer. Pass `allowFallback: false` to fail instead.
  MonacoTokenizationResult tokenizeResult(
    String text, {
    String languageId = 'plaintext',
    bool allowFallback = true,
  }) {
    final TokenizedDocument? document = tokenizers.tokenize(
      text,
      languageId: languageId,
    );
    if (document != null) {
      final List<MonacoToken> tokens = <MonacoToken>[];
      for (final TokenizedToken token in document.flatTokens) {
        tokens.add(
          MonacoToken(
            text: text.substring(token.startIndex, token.endIndex),
            startIndex: token.startIndex,
            endIndex: token.endIndex,
            type: token.type,
            scope: token.scope.isEmpty ? null : token.scope,
            language: token.language.isEmpty ? null : token.language,
          ),
        );
      }
      return MonacoTokenizationResult(
        languageId: languageId,
        source: MonacoTokenizationSource.languageTokenizer,
        tokens: tokens,
      );
    }
    if (!allowFallback) {
      throw StateError(
        'No language tokenizer is registered for "$languageId"; '
        'register one with Monaco.registerTokenizer or allow the fallback.',
      );
    }
    return MonacoTokenizationResult(
      languageId: languageId,
      source: MonacoTokenizationSource.fallbackRegex,
      tokens: _tokenizeWithGenericRegex(text),
    );
  }

  /// Tokenizes [text] with the real language tokenizer registered for
  /// [languageId].
  ///
  /// Tokens are document-relative; real tokenizer tokens are per-line and
  /// never span `\n`, while fallback tokens follow the legacy regex (a
  /// whitespace run may include line breaks). Plaintext is a registered real
  /// tokenizer (one `text` token per non-empty line, matching upstream
  /// `nullTokenize`), so it is never reported as fallback.
  ///
  /// When no tokenizer is registered, [allowFallback] (default true) selects
  /// the explicitly-marked generic regex fallback: every returned token has
  /// [MonacoToken.isFallback] == true. Use [tokenizeResult] to inspect
  /// [MonacoTokenizationSource], or pass `allowFallback: false` to throw a
  /// [StateError] instead of falling back. Full TextMate tokenization for
  /// widget hosts remains available through [SyntaxHighlighter].
  List<MonacoToken> tokenize(
    String text, {
    String languageId = 'plaintext',
    bool allowFallback = true,
  }) => tokenizeResult(
    text,
    languageId: languageId,
    allowFallback: allowFallback,
  ).tokens;

  /// Generic regex fallback used only when no language tokenizer is
  /// registered. Kept for compatibility with language ids that have no ported
  /// tokenizer yet (for example `dart`); every token is marked
  /// [MonacoToken.isFallback] == true.
  List<MonacoToken> _tokenizeWithGenericRegex(String text) {
    const Set<String> keywords = <String>{
      'abstract',
      'async',
      'await',
      'break',
      'case',
      'catch',
      'class',
      'const',
      'continue',
      'default',
      'do',
      'else',
      'enum',
      'extends',
      'false',
      'final',
      'finally',
      'for',
      'if',
      'implements',
      'import',
      'in',
      'is',
      'new',
      'null',
      'return',
      'static',
      'super',
      'switch',
      'this',
      'throw',
      'true',
      'try',
      'var',
      'void',
      'while',
      'with',
    };
    final List<MonacoToken> tokens = <MonacoToken>[];
    final RegExp pattern = RegExp(
      r'\s+|"(?:\\.|[^"\\])*"|\x27(?:\\.|[^\x27\\])*\x27|\d+(?:\.\d+)?|[A-Za-z_$][\w$]*|.',
    );
    for (final RegExpMatch match in pattern.allMatches(text)) {
      final String token = match.group(0)!;
      final int start = match.start;
      final int end = match.end;
      String type;
      if (token.trim().isEmpty) {
        type = 'text';
      } else if (token.startsWith('"') || token.startsWith("'")) {
        type = 'string';
      } else if (RegExp(r'^\d').hasMatch(token)) {
        type = 'number';
      } else if (RegExp(r'^[A-Za-z_$]').hasMatch(token)) {
        type = keywords.contains(token) ? 'keyword' : 'identifier';
      } else {
        type = 'delimiter';
      }
      tokens.add(
        MonacoToken(
          text: token,
          startIndex: start,
          endIndex: end,
          type: type,
          isFallback: true,
        ),
      );
    }
    return tokens;
  }

  void registerLinkOpener(MonacoLinkOpener opener) {
    _linkOpeners.add(opener);
  }

  void registerEditorOpener(MonacoCodeEditorOpener opener) {
    _editorOpeners.add(opener);
  }

  bool openLink(String link) {
    for (final MonacoLinkOpener opener in _linkOpeners) {
      if (opener(link)) return true;
    }
    return false;
  }

  bool openEditor(MonacoModel source, MonacoModel target, {Range? selection}) {
    for (final MonacoCodeEditorOpener opener in _editorOpeners) {
      if (opener(source, target, selection)) return true;
    }
    return false;
  }

  MonacoEditorAPI createMonacoEditorAPI() => MonacoEditorAPI(this);

  void dispose() {
    for (final MonacoEditorController controller
        in List<MonacoEditorController>.of(_editors)) {
      controller.dispose();
    }
    _editors.clear();
    _attachedEditors.clear();
    for (final MonacoDiffEditor editor in List<MonacoDiffEditor>.of(
      _diffEditors,
    )) {
      editor.dispose();
    }
    _diffEditors.clear();
    models.dispose();
    markers.dispose();
    _commands.clear();
    _keybindingRules.clear();
    _linkOpeners.clear();
    _editorOpeners.clear();
  }
}
