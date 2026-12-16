// Global tab-focus mode (`editor.browser.config.tabFocus.ts`).
//
// 1:1 port of `TabFocus` from
// `src/vs/editor/browser/config/tabFocus.ts` at VS Code `bfbf12b35b9`:
//
//  * one process-wide boolean shared by every editor and the workbench;
//  * `false` means Tab/Shift+Tab are handled by the editor (insert tab /
//    outdent); `true` means they move focus (tab trapping / tab navigation);
//  * `setTabFocusMode` fires listeners on every call (even when the value does
//    not change), and each editor configuration filters for effective
//    changes — see `editorConfiguration.test.ts` `tabFocusMode` suite;
//  * the per-editor option is `tabFocusMode` and the effective mode is
//    `option || TabFocus.getTabFocusMode()` (`editorConfiguration.ts:131`).
//
// Dart differences:
//  * The global lives on [MonacoTabFocus.instance] rather than a top-level
//    object; `resetForTesting` replaces the upstream test `setup`/`teardown`.
//  * Upstream's action calls `alert()` (an ARIA live region). Flutter has no
//    DOM alert; `toggle` records [lastAnnouncement] and `SemiCodeEditor` /
//    `MonacoEditorView` forward it through `SemanticsService.sendAnnouncement`
//    after the command runs.
/// Listener invoked whenever the global tab-focus mode changes.
typedef MonacoTabFocusListener = void Function(bool tabFocusMode);

/// Process-wide tab-focus mode shared by every editor.
///
/// Mirrors upstream `TabFocus` (`browser/config/tabFocus.ts`).
class MonacoTabFocus {
  MonacoTabFocus._();

  /// The process-wide instance.
  static final MonacoTabFocus instance = MonacoTabFocus._();

  /// Message upstream announces after tab focus mode is enabled.
  static const String onAnnouncement =
      'Pressing Tab will now move focus to the next focusable element';

  /// Message upstream announces after tab focus mode is disabled.
  static const String offAnnouncement =
      'Pressing Tab will now insert the tab character';

  /// The `alert` message for [enabled].
  static String announcementFor(bool enabled) =>
      enabled ? onAnnouncement : offAnnouncement;

  bool _tabFocus = false;
  final List<MonacoTabFocusListener> _listeners = <MonacoTabFocusListener>[];

  /// The last announcement produced by [toggle]; null until toggled.
  ///
  /// Mirrors the ARIA `alert()` text of `ToggleTabFocusModeAction.run`. The
  /// controller has no live-region surface, so hosts can read this after the
  /// command ran and forward it to `SemanticsService.announce`.
  String? get lastAnnouncement => _lastAnnouncement;
  String? _lastAnnouncement;

  /// `TabFocus.getTabFocusMode()`.
  bool get tabFocusMode => _tabFocus;

  /// Convenience alias for [tabFocusMode].
  bool get enabled => _tabFocus;

  /// `TabFocus.setTabFocusMode(tabFocusMode)`.
  ///
  /// Always notifies listeners, matching upstream's emitter. Listeners that
  /// care about effective changes (editors) compare before/after themselves.
  ///
  /// Config-driven updates do not announce; only [toggle] (the action) records
  /// [lastAnnouncement], matching upstream's `alert()` living in the action.
  void setTabFocusMode(bool tabFocusMode) {
    _tabFocus = tabFocusMode;
    _lastAnnouncement = null;
    for (final MonacoTabFocusListener listener
        in List<MonacoTabFocusListener>.of(_listeners)) {
      listener(_tabFocus);
    }
  }

  /// Flips the mode and records the upstream announcement text.
  ///
  /// Returns the new mode. Unlike [setTabFocusMode], this is the standalone
  /// action's behavior (`ToggleTabFocusModeAction.run`): it computes the
  /// negation and alerts the new state.
  bool toggle() {
    final bool next = !_tabFocus;
    _tabFocus = next;
    _lastAnnouncement = announcementFor(next);
    for (final MonacoTabFocusListener listener
        in List<MonacoTabFocusListener>.of(_listeners)) {
      listener(_tabFocus);
    }
    return next;
  }

  void addListener(MonacoTabFocusListener listener) {
    if (!_listeners.contains(listener)) _listeners.add(listener);
  }

  void removeListener(MonacoTabFocusListener listener) {
    _listeners.remove(listener);
  }

  /// Test hook mirroring upstream `setup(() => TabFocus.setTabFocusMode(...))`.
  ///
  /// Restores the default (`false`) without notifying listeners so a test's
  /// `setUp` cannot leak an event into a controller created before it.
  void resetForTesting() {
    _tabFocus = false;
    _lastAnnouncement = null;
  }
}
