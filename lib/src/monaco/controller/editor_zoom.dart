// Port of VS Code `src/vs/editor/common/config/editorZoom.ts` (MON-F-21
// `fontZoom`).
//
// Upstream keeps a *global* editor zoom level (`EditorZoom`, -5..20, default 0)
// and every editor derives its font metrics from it:
//
//   const editorZoomLevelMultiplier = 1 + (ignoreEditorZoom ? 0
//       : EditorZoom.getZoomLevel() * 0.1);
//
// `contrib/fontZoom` registers three actions that add/subtract one level or
// reset it to 0. In this port the per-controller option `zoomLevel` mirrors the
// same multiplier for host-driven zoom (Ctrl+wheel), and the global level is
// applied on top so the `fontZoom` commands reach every mounted editor.
//
// Deviation: upstream has no per-editor `zoomLevel` option (it only has the
// global service and `mouseWheelZoom`); this port keeps the option as a
// host-facing convenience and adds the global service for command parity.

import 'package:flutter/foundation.dart'
    show ValueListenable, ValueNotifier, visibleForTesting;

/// Global editor zoom (upstream `EditorZoom`).
///
/// ```dart
/// EditorZoom.instance.setZoomLevel(2);
/// ```
class EditorZoom {
  EditorZoom._();

  /// Process-wide instance (upstream exports a singleton `EditorZoom`).
  static final EditorZoom instance = EditorZoom._();

  /// Upstream clamps the level to `[-5, 20]`.
  static const int minZoomLevel = -5;
  static const int maxZoomLevel = 20;

  int _zoomLevel = 0;

  final ValueNotifier<int> _zoomLevelNotifier = ValueNotifier<int>(0);

  /// The current global zoom level; `0` means 100%.
  int get zoomLevel => _zoomLevel;

  /// Notified whenever [setZoomLevel] changes the level, like upstream
  /// `onDidChangeZoomLevel`.
  ValueListenable<int> get onDidChangeZoomLevel => _zoomLevelNotifier;

  /// Sets the global zoom level, clamped to [-5, 20].
  ///
  /// Setting the current level is a no-op (upstream returns before firing).
  void setZoomLevel(int zoomLevel) {
    final int clamped = zoomLevel.clamp(minZoomLevel, maxZoomLevel);
    if (_zoomLevel == clamped) return;
    _zoomLevel = clamped;
    _zoomLevelNotifier.value = clamped;
  }

  /// The scale factor applied to font metrics: `1 + level * 0.1`
  /// (upstream `fontInfo.ts`).
  double get zoomLevelMultiplier => 1 + _zoomLevel * 0.1;

  /// Effective multiplier for an editor whose option `zoomLevel` is
  /// [optionsZoomLevel]: the host option and the global level are summed
  /// before the 10%-per-level factor.
  static double effectiveZoomMultiplier(int optionsZoomLevel) =>
      1 + (optionsZoomLevel + instance.zoomLevel) * 0.1;

  /// Resets to the default for tests. The global state is process-wide,
  /// mirroring upstream, so tests that change it must restore it.
  @visibleForTesting
  void resetForTests() {
    _zoomLevel = 0;
    _zoomLevelNotifier.value = 0;
  }
}

/// Convenience re-export so callers only import the controller layer.
EditorZoom get editorZoom => EditorZoom.instance;
