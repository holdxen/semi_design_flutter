// P0 of docs/monaco_flutter_引擎接管方案.md §4: the dual-track switch.
//
// The component layer (`lib/monaco_flutter/**`) and the ported engine
// (`lib/src/monaco/**`) both implement the same capabilities today. P0 freezes
// that duplication behind one enum so every later stage (P1..P6) can move a
// single feature over to the engine, be verified against a snapshot baseline,
// and be rolled back by flipping a flag instead of reverting code.

/// Which implementation of the editor backs a [MonacoEditor].
///
/// Migration order is fixed by data dependency and must be honoured when
/// composing [EngineFeature] sets:
/// `model -> viewModel -> view -> input -> contribs`.
///
/// - [compat] — M0..M7 component layer only (the pre-P0 status quo).
/// - [hybrid] — per-feature graduation; see [EngineAdoptionConfig.features].
/// - [engine] — every graduated feature runs on the engine.
enum EngineAdoption {
  /// Component-layer implementations only. This is the default until P1 lands,
  /// and the mode the snapshot baseline is recorded in.
  compat,

  /// Per-feature graduation, driven by [EngineAdoptionConfig.features].
  hybrid,

  /// All graduated features on the engine. Features that have not been
  /// graduated yet still fall back to the component layer (they are simply not
  /// listed in [EngineAdoptionConfig.features]).
  engine,
}

/// One capability that can independently move from the component layer to the
/// engine. The enum order **is** the required graduation order: a feature may
/// only be enabled when every feature declared before it is enabled too,
/// because each one consumes the state the previous one produces.
enum EngineFeature {
  /// P1: `TextModel` + `ModelService` + `UndoRedoService` + decorations +
  /// `CursorsController` selections.
  model,

  /// P2: `ViewModel` layout, coordinates, and word wrap.
  viewModel,

  /// P3: `CodeEditorWidget` driven through a Flutter `IView` implementation.
  view,

  /// P4: `TextAreaInput` IME plus engine keyboard/mouse command dispatch.
  input,

  /// P5: engine contributions (find, suggest, hover, folding, sticky scroll…).
  contribs,
}

/// Immutable resolution of [EngineAdoption] + explicit feature overrides.
///
/// The widget and controller never read [EngineAdoption] directly: they ask
/// `config.uses(EngineFeature.x)`, so the "is this feature on?" question has
/// exactly one answer for the whole object graph.
class EngineAdoptionConfig {
  const EngineAdoptionConfig._({
    required this.adoption,
    required this.features,
  });

  /// Builds the effective configuration.
  ///
  /// [features] is only honoured for [EngineAdoption.hybrid]: passing it with
  /// [EngineAdoption.compat] or [EngineAdoption.engine] is a programming error,
  /// because those modes derive their feature set entirely from [adoption].
  ///
  /// Implicit dependencies are filled in: enabling [EngineFeature.view]
  /// implies [EngineFeature.model] and [EngineFeature.viewModel], because the
  /// view cannot exist without the model and view model underneath it.
  factory EngineAdoptionConfig.resolve({
    EngineAdoption adoption = EngineAdoption.compat,
    Set<EngineFeature> features = const <EngineFeature>{},
  }) {
    if (adoption != EngineAdoption.hybrid && features.isNotEmpty) {
      throw ArgumentError.value(
        features,
        'features',
        'only EngineAdoption.hybrid accepts an explicit feature set '
            '(got $adoption)',
      );
    }
    final Set<EngineFeature> effective;
    switch (adoption) {
      case EngineAdoption.compat:
        effective = const <EngineFeature>{};
      case EngineAdoption.engine:
        effective = EngineFeature.values.toSet();
      case EngineAdoption.hybrid:
        effective = _withDependencies(features);
    }
    return EngineAdoptionConfig._(adoption: adoption, features: effective);
  }

  /// The compat-only configuration ([EngineAdoption.compat], no features).
  static const EngineAdoptionConfig compat = EngineAdoptionConfig._(
    adoption: EngineAdoption.compat,
    features: <EngineFeature>{},
  );

  /// The full-engine configuration.
  static final EngineAdoptionConfig engine = EngineAdoptionConfig._(
    adoption: EngineAdoption.engine,
    features: EngineFeature.values.toSet(),
  );

  /// The configuration recommended once all graduated features are trusted.
  ///
  /// **Not** the constructor default: flipping the default changes behaviour for
  /// every existing caller (undo granularity becomes VS Code's typing-coalesced
  /// one), so adoption is opt-in per editor until the plan's P6 step explicitly
  /// sanctions the switch.
  static final EngineAdoptionConfig recommended = EngineAdoptionConfig._(
    adoption: EngineAdoption.hybrid,
    features: Set<EngineFeature>.unmodifiable(<EngineFeature>{
      EngineFeature.model,
      EngineFeature.viewModel,
    }),
  );

  final EngineAdoption adoption;

  /// The effective, dependency-closed feature set.
  final Set<EngineFeature> features;

  /// Whether [feature] runs on the engine.
  bool uses(EngineFeature feature) => features.contains(feature);

  /// The first feature that is still on the component layer, or `null` when
  /// the configuration is fully on the engine.
  ///
  /// Used by the snapshot tests to label which implementation produced a
  /// snapshot.
  EngineFeature? get firstComponentLayerFeature {
    for (final EngineFeature f in EngineFeature.values) {
      if (!features.contains(f)) return f;
    }
    return null;
  }

  /// Closes [requested] over the dependency chain.
  ///
  /// Walks [EngineFeature.values] in declaration order (which is the required
  /// graduation order) and keeps a feature only if every earlier feature is
  /// also requested. Silently dropping out-of-order features would hide
  /// configuration bugs, so it throws instead.
  static Set<EngineFeature> _withDependencies(Set<EngineFeature> requested) {
    final Set<EngineFeature> result = <EngineFeature>{};
    for (final EngineFeature feature in EngineFeature.values) {
      if (!requested.contains(feature)) continue;
      for (final EngineFeature prerequisite in EngineFeature.values) {
        if (prerequisite == feature) break;
        if (!requested.contains(prerequisite)) {
          throw ArgumentError.value(
            requested,
            'features',
            'EngineFeature.${feature.name} requires '
                'EngineFeature.${prerequisite.name} (graduation order is '
                '${EngineFeature.values.map((EngineFeature f) => f.name).join(' -> ')})',
          );
        }
      }
      result.add(feature);
    }
    return Set<EngineFeature>.unmodifiable(result);
  }

  @override
  String toString() => 'EngineAdoptionConfig(${adoption.name}, '
      'features: ${features.map((EngineFeature f) => f.name).join(', ')})';
}
