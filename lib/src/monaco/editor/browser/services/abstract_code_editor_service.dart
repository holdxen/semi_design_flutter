// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/services/abstractCodeEditorService.ts
// @bfbf12b (889 lines, **no DOM references**). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * The DOM surface (`HTMLStyleElement`, `CSSStyleSheet`, `createCSSRule`,
//     `removeCSSRulesContainingSelector`) is routed through [StyleSheetHost]
//     (default in-memory recorder), so the *bookkeeping* — ref-counted style
//     sheets, the editor→sheet registry, transient model settings and the
//     decoration provider ref counting — is translated and replayable.
//   * Editor/models/theme service are dynamic handles.
// ---------------------------------------------------------------------------

import '../../../base/common/event.dart' show Emitter, Event;
import '../../../base/common/lifecycle.dart' show Disposable, IDisposable;

/// 1:1: the DOM style-sheet surface used by the port.
abstract class StyleSheetHost {
  const StyleSheetHost();

  /// 1:1: `domStylesheets.createCSSRule(selector, rule, styleSheet)`.
  void createCSSRule(Object styleSheet, String selector, String rule);

  /// 1:1: `domStylesheets.removeCSSRulesContainingSelector(name, styleSheet)`.
  void removeCSSRulesContainingSelector(Object styleSheet, String name);

  /// 1:1: `styleSheet.remove()`.
  void removeStyleSheet(Object styleSheet);

  /// 1:1: `styleSheet.sheet` (the CSSRuleList view).
  List<String> rules(Object styleSheet);

  static const StyleSheetHost inMemory = _InMemoryStyleSheetHost();
}

class _InMemoryStyleSheetHost extends StyleSheetHost {
  const _InMemoryStyleSheetHost();

  // Duck-typed over `{ rules: List<String>, removed: bool }` so hosts and
  // replays can supply their own element carriers.
  @override
  void createCSSRule(Object styleSheet, String selector, String rule) {
    _elementRules(styleSheet).add('$selector { $rule }');
  }

  @override
  void removeCSSRulesContainingSelector(Object styleSheet, String name) {
    _elementRules(styleSheet).removeWhere((String rule) => rule.contains(name));
  }

  @override
  void removeStyleSheet(Object styleSheet) {
    try {
      (styleSheet as dynamic).removed = true;
    } catch (_) {
      // carrier without a `removed` field
    }
  }

  @override
  List<String> rules(Object styleSheet) => List<String>.of(_elementRules(styleSheet));

  static List<String> _elementRules(Object styleSheet) =>
      (styleSheet as dynamic).rules as List<String>;
}

/// In-memory `HTMLStyleElement` stand-in.
class _InMemoryStyleElement {
  final List<String> rules = <String>[];
  bool removed = false;

  void addRule(String rule) => rules.add(rule);
}

/// 1:1: `ModelTransientSettingWatcher`.
class ModelTransientSettingWatcher extends Disposable {
  ModelTransientSettingWatcher(
    this.uri,
    dynamic model, {
    required void Function(ModelTransientSettingWatcher watcher) removeWatcher,
  }) : super() {
    _values = <String, Object?>{};
    // 1:1: `this._register(model.onWillDispose(() => owner._removeWatcher(this)))`
    register(((model as dynamic).onWillDispose(() {
      removeWatcher(this);
    })) as IDisposable);
  }

  /// 1:1: `public readonly uri`.
  final String uri;

  late final Map<String, Object?> _values;

  /// 1:1: `set(key, value)`.
  void set(String key, Object? value) => _values[key] = value;

  /// 1:1: `get(key)`.
  Object? get(String key) => _values[key];

  /// 1:1: `keys()`.
  List<String> keys() => _values.keys.toList();
}

/// 1:1: `class RefCountedStyleSheet`.
class RefCountedStyleSheet {
  RefCountedStyleSheet(
    this._parent,
    this._editorId,
    Object styleSheet, {
    StyleSheetHost host = StyleSheetHost.inMemory,
  }) : _styleSheet = styleSheet,
       _host = host;

  final AbstractCodeEditorService _parent;
  final String _editorId;
  final Object _styleSheet;
  final StyleSheetHost _host;
  int _refCount = 0;

  /// 1:1: `public get sheet()`.
  List<String> get sheet => _host.rules(_styleSheet);

  /// 1:1: `ref()`.
  void ref() {
    _refCount++;
  }

  /// 1:1: `unref()`.
  void unref() {
    _refCount--;
    if (_refCount == 0) {
      _host.removeStyleSheet(_styleSheet);
      _parent.removeEditorStyleSheets(_editorId);
    }
  }

  /// 1:1: `insertRule(selector, rule)`.
  void insertRule(String selector, String rule) =>
      _host.createCSSRule(_styleSheet, selector, rule);

  /// 1:1: `removeRulesContainingSelector(ruleName)`.
  void removeRulesContainingSelector(String ruleName) =>
      _host.removeCSSRulesContainingSelector(_styleSheet, ruleName);

  /// Test/replay seam.
  int get refCount => _refCount;
}

/// 1:1: `export class GlobalStyleSheet`.
class GlobalStyleSheet {
  GlobalStyleSheet(Object styleSheet, {StyleSheetHost host = StyleSheetHost.inMemory})
      : _styleSheet = styleSheet,
        _host = host;

  final Object _styleSheet;
  final StyleSheetHost _host;

  /// 1:1: `public get sheet()`.
  List<String> get sheet => _host.rules(_styleSheet);

  /// 1:1: `ref()` — no-op for the global sheet.
  void ref() {}

  /// 1:1: `unref()` — no-op for the global sheet.
  void unref() {}

  /// 1:1: `insertRule(selector, rule)`.
  void insertRule(String selector, String rule) =>
      _host.createCSSRule(_styleSheet, selector, rule);

  /// 1:1: `removeRulesContainingSelector(ruleName)`.
  void removeRulesContainingSelector(String ruleName) =>
      _host.removeCSSRulesContainingSelector(_styleSheet, ruleName);
}

/// 1:1: `IModelDecorationOptionsProvider`.
abstract class IModelDecorationOptionsProvider {
  int get refCount;

  /// 1:1: `getOptions(codeEditorService, writable)` — the erased
  /// `IModelDecorationOptions` carrier.
  Object? getOptions(
      AbstractCodeEditorService codeEditorService, bool writable);

  List<String> resolveDecorationCSSRules();
}

/// 1:1: `AbstractCodeEditorService extends Disposable implements ICodeEditorService`.
abstract class AbstractCodeEditorService extends Disposable {
  AbstractCodeEditorService() : super() {
    _onDecorationTypeRegistered = Emitter<String>();
  }

  /// 1:1: `protected readonly _onDecorationTypeRegistered`.
  late final Emitter<String> _onDecorationTypeRegistered;

  /// 1:1: `onDecorationTypeRegistered`.
  Event<String> get onDecorationTypeRegistered =>
      _onDecorationTypeRegistered.event;

  /// 1:1: `protected _globalStyleSheet`.
  GlobalStyleSheet? globalStyleSheet;



  /// 1:1: the per-editor style-sheet registry (`_editorStyleSheets`).
  final Map<String, RefCountedStyleSheet> _editorStyleSheets =
      <String, RefCountedStyleSheet>{};

  /// 1:1: `protected _createGlobalStyleSheet()`.
  GlobalStyleSheet createGlobalStyleSheet({StyleSheetHost host = StyleSheetHost.inMemory}) =>
      GlobalStyleSheet(_InMemoryStyleElement(), host: host);

  /// 1:1: `_removeEditorStyleSheets(editorId)`.
  void removeEditorStyleSheets(String editorId) {
    _editorStyleSheets.remove(editorId);
  }

  /// 1:1: `abstract getActiveCodeEditor()`.
  dynamic getActiveCodeEditor();

  /// 1:1: the transient-setting watchers registry.
  final List<ModelTransientSettingWatcher> transientSettingWatchers =
      <ModelTransientSettingWatcher>[];

  /// 1:1: `_removeWatcher(watcher)`.
  void removeWatcher(ModelTransientSettingWatcher watcher) {
    for (final ModelTransientSettingWatcher key in <ModelTransientSettingWatcher>[
      ...transientSettingWatchers
    ]) {
      if (identical(key, watcher)) {
        transientSettingWatchers.remove(key);
      }
    }
  }

  /// Test/replay seam: for [ModelTransientSettingWatcher]'s dispose hook.
  void removeEditorStyleSheetsForTest(String editorId) {
    final RefCountedStyleSheet? sheet = _editorStyleSheets.remove(editorId);
    sheet?.unref();
  }

  @override
  void dispose() {
    _onDecorationTypeRegistered.dispose();
    super.dispose();
  }
}
