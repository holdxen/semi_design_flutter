// Serialized diff editor view state (`modelState`).
//
// 1:1 reference: VS Code `src/vs/editor/browser/widget/diffEditor/`
// (`bfbf12b35b9`, 1.148.0):
//
//   * `diffEditorWidget.ts` `saveViewState()`:
//
//     ```ts
//     public override saveViewState(): IDiffEditorViewState {
//       const originalViewState = this._editors.original.saveViewState();
//       const modifiedViewState = this._editors.modified.saveViewState();
//       return {
//         original: originalViewState,
//         modified: modifiedViewState,
//         modelState: this._diffModel.get()?.serializeState(),
//       };
//     }
//     ```
//
//     and `restoreViewState()`, which restores both inner editors first and then
//     `this._diffModel.get()?.restoreSerializedState(diffEditorState.modelState)`;
//   * `diffEditorViewModel.ts`:
//
//     ```ts
//     public serializeState(): SerializedState {
//       const regions = this._unchangedRegions.get();
//       return {
//         collapsedRegions: regions?.regions.map(r => ({ range: r.getHiddenModifiedRange(undefined).serialize() }))
//       };
//     }
//
//     public restoreSerializedState(state: SerializedState): void {
//       const ranges = state.collapsedRegions?.map(r => LineRange.deserialize(r.range));
//       const regions = this._unchangedRegions.get();
//       if (!regions || !ranges) { return; }
//       // for each region, the first serialized range that intersects its
//       // modifiedUnchangedRange becomes its hidden modified range
//       r.setHiddenModifiedRange(range, tx);
//     }
//
//     interface SerializedState { collapsedRegions: { range: ISerializedLineRange }[] | undefined; }
//     ```
//
//   * `common/core/ranges/lineRange.ts` `LineRange.serialize()` returns
//     `{ startLineNumber, endLineNumberExclusive }`.
//
// The Dart port keeps the same shape. The unchanged-region state itself lives in
// the `SemiDiffEditor` widget (it owns the aligned display rows), so a mounted
// widget publishes it through [DiffEditorModelStateHandle]; the headless
// `MonacoDiffEditor` facade passes the handle to `saveViewState` /
// `restoreViewState` and through it exposes the upstream widget methods
// `collapseAllUnchangedRegions()` / `showAllUnchangedRegions()`
// (`diffEditorWidget.ts`).

import '../line_range.dart' show LineRange;

/// 1:1: `ISerializedLineRange` (`{ startLineNumber, endLineNumberExclusive }`).
class DiffSerializedLineRange {
  const DiffSerializedLineRange({
    required this.startLineNumber,
    required this.endLineNumberExclusive,
  });

  /// 1:1: `LineRange.serialize()`.
  factory DiffSerializedLineRange.fromLineRange(LineRange range) =>
      DiffSerializedLineRange(
        startLineNumber: range.startLineNumber,
        endLineNumberExclusive: range.endLineNumberExclusive,
      );

  /// 1:1: `LineRange.deserialize()`.
  factory DiffSerializedLineRange.fromJson(Map<String, Object?> json) =>
      DiffSerializedLineRange(
        startLineNumber: json['startLineNumber']! as int,
        endLineNumberExclusive: json['endLineNumberExclusive']! as int,
      );

  final int startLineNumber;
  final int endLineNumberExclusive;

  /// 1:1: `ISerializedLineRange`.
  Map<String, Object?> toJson() => <String, Object?>{
    'startLineNumber': startLineNumber,
    'endLineNumberExclusive': endLineNumberExclusive,
  };

  /// The line range this serialized value stands for.
  LineRange toLineRange() =>
      LineRange(startLineNumber, endLineNumberExclusive);

  @override
  bool operator ==(Object other) =>
      other is DiffSerializedLineRange &&
      other.startLineNumber == startLineNumber &&
      other.endLineNumberExclusive == endLineNumberExclusive;

  @override
  int get hashCode => Object.hash(startLineNumber, endLineNumberExclusive);

  @override
  String toString() =>
      'DiffSerializedLineRange($startLineNumber, $endLineNumberExclusive)';
}

/// 1:1: `SerializerizedState.collapsedRegions` entries (`{ range }`):
/// one collapsed unchanged region, as the hidden **modified** line range
/// upstream's `UnchangedRegion.getHiddenModifiedRange` reports.
class DiffCollapsedRegion {
  const DiffCollapsedRegion({required this.range});

  factory DiffCollapsedRegion.fromJson(Map<String, Object?> json) =>
      DiffCollapsedRegion(
        range: DiffSerializedLineRange.fromJson(
          (json['range']! as Map<Object?, Object?>).cast<String, Object?>(),
        ),
      );

  final DiffSerializedLineRange range;

  Map<String, Object?> toJson() => <String, Object?>{'range': range.toJson()};

  @override
  bool operator ==(Object other) =>
      other is DiffCollapsedRegion && other.range == range;

  @override
  int get hashCode => range.hashCode;

  @override
  String toString() => 'DiffCollapsedRegion($range)';
}

/// `DiffEditorViewModel.serializeState()`'s return value, stored by
/// `IDiffEditorViewState.modelState`.
class DiffEditorModelState {
  const DiffEditorModelState({this.collapsedRegions});

  /// Builds the state from the hidden modified ranges of the collapsed regions.
  factory DiffEditorModelState.fromHiddenModifiedRanges(
    Iterable<LineRange> ranges,
  ) => DiffEditorModelState(
    collapsedRegions: <DiffCollapsedRegion>[
      for (final LineRange range in ranges)
        DiffCollapsedRegion(
          range: DiffSerializedLineRange.fromLineRange(range),
        ),
    ],
  );

  factory DiffEditorModelState.fromJson(Map<String, Object?> json) {
    final Object? regions = json['collapsedRegions'];
    return DiffEditorModelState(
      collapsedRegions: regions == null
          ? null
          : <DiffCollapsedRegion>[
              for (final Object? region in regions as List<Object?>)
                DiffCollapsedRegion.fromJson(
                  (region! as Map<Object?, Object?>).cast<String, Object?>(),
                ),
            ],
    );
  }

  /// 1:1: `SerializedState.collapsedRegions` (`undefined` when no diff model is
  /// loaded upstream; `null` here when nothing is collapsed).
  final List<DiffCollapsedRegion>? collapsedRegions;

  /// 1:1: `state.collapsedRegions?.map(r => LineRange.deserialize(r.range))`.
  List<LineRange> get collapsedLineRanges => <LineRange>[
    for (final DiffCollapsedRegion region
        in collapsedRegions ?? const <DiffCollapsedRegion>[])
      region.range.toLineRange(),
  ];

  /// 1:1: the object returned by `serializeState()`.
  Map<String, Object?> toJson() => <String, Object?>{
    'collapsedRegions': collapsedRegions
        ?.map((DiffCollapsedRegion region) => region.toJson())
        .toList(),
  };

  @override
  bool operator ==(Object other) =>
      other is DiffEditorModelState &&
      _sameRegions(other.collapsedRegions, collapsedRegions);

  static bool _sameRegions(
    List<DiffCollapsedRegion>? a,
    List<DiffCollapsedRegion>? b,
  ) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return false;
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(
    collapsedRegions ?? const <DiffCollapsedRegion>[],
  );

  @override
  String toString() => 'DiffEditorModelState(collapsedRegions: '
      '${collapsedRegions ?? const <DiffCollapsedRegion>[]})';
}

/// Bridge between a mounted `SemiDiffEditor` and the headless
/// `MonacoDiffEditor` facade for the unchanged-region state.
///
/// Mirrors the way the port's other view-state handles work
/// (`SemiCodeEditorHandle` / `EditorScrollState`): the widget owns the state, the
/// facade pulls it when `saveViewState` runs and pushes it back on
/// `restoreViewState`. Pass the facade's [modelStateHandle] to the hosting
/// `SemiDiffEditor` (`modelStateHandle: diff.modelStateHandle`).
///
/// While unattached the facade's `saveViewState` reports `modelState: null`
/// (there is no view model to serialize headlessly, upstream
/// `this._diffModel.get()?.serializeState()` is `undefined` without a diff model
/// too) and `restoreViewState` ignores `modelState`.
class DiffEditorModelStateHandle {
  DiffEditorModelState? Function()? _serialize;
  void Function(DiffEditorModelState? state)? _restore;
  void Function()? _collapseAll;
  void Function()? _showAll;

  /// Whether a `SemiDiffEditor` is currently mounted with this handle.
  bool get isAttached => _serialize != null;

  /// Called by the widget when it mounts.
  void attach({
    required DiffEditorModelState? Function() serialize,
    required void Function(DiffEditorModelState? state) restore,
    required void Function() collapseAllUnchangedRegions,
    required void Function() showAllUnchangedRegions,
  }) {
    _serialize = serialize;
    _restore = restore;
    _collapseAll = collapseAllUnchangedRegions;
    _showAll = showAllUnchangedRegions;
  }

  /// Called by the widget when it unmounts (or receives another handle).
  void detach() {
    _serialize = null;
    _restore = null;
    _collapseAll = null;
    _showAll = null;
  }

  /// `DiffEditorViewModel.serializeState()` of the mounted widget, or `null`
  /// while no widget is attached.
  DiffEditorModelState? saveModelState() => _serialize?.call();

  /// `DiffEditorViewModel.restoreSerializedState()`. Returns whether a mounted
  /// widget consumed the state (upstream silently ignores it without a model).
  bool restoreModelState(DiffEditorModelState? state) {
    final void Function(DiffEditorModelState?)? restore = _restore;
    if (restore == null) return false;
    restore(state);
    return true;
  }

  /// `DiffEditorWidget.collapseAllUnchangedRegions()` (`diffEditor.collapseAllUnchangedRegions`).
  bool collapseAllUnchangedRegions() {
    final void Function()? collapseAll = _collapseAll;
    if (collapseAll == null) return false;
    collapseAll();
    return true;
  }

  /// `DiffEditorWidget.showAllUnchangedRegions()` (`diffEditor.showAllUnchangedRegions`).
  bool showAllUnchangedRegions() {
    final void Function()? showAll = _showAll;
    if (showAll == null) return false;
    showAll();
    return true;
  }
}
