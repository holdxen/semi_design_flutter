// Port of vscode/src/vs/editor/contrib/inline_completions/browser/view/inline_edits/components/gutterIndicatorMenu.ts @bfbf12b (300 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - DOM nodes (`n.div` / `n.elem` / `LiveElement`), `KeybindingLabel`,
//     `ActionBar`, observables, codicons, theme colors and all browser
//     services are dynamic carriers created by the injectable
//     [GutterIndicatorMenuEnvironment], so the real control flow can be
//     replayed headlessly.
//   - Erased TS interfaces (`InlineSuggestionGutterMenuData`, `IAction`,
//     `ResolvedKeybinding`, ...) are carried as plain Dart classes/maps.
//   - TS private members stay public where truth replay needs to observe them.
// ---------------------------------------------------------------------------

/// 1:1: the disposable surface returned by `autorun` / `DisposableStore.add`.
abstract class GutterDisposable {
  void dispose();
}

class GutterDisposableStore implements GutterDisposable {
  GutterDisposableStore();

  final List<Object?> _items = <Object?>[];
  bool _isDisposed = false;

  Object? add(Object? item) {
    _items.add(item);
    return item;
  }

  bool get isDisposed => _isDisposed;

  @override
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    final List<Object?> items = List<Object?>.from(_items);
    _items.clear();
    for (final Object? item in items) {
      if (item is GutterDisposable) item.dispose();
    }
  }
}

/// 1:1: `IReader` — only `read` and `store` are used by this source.
class GutterReader {
  GutterReader([GutterDisposableStore? store])
      : store = store ?? GutterDisposableStore();

  final GutterDisposableStore store;

  Object? read(GutterObservable observable) => observable.get();
}

/// 1:1: `IObservable<T>` (carrier uses `Object?` for erased TS types).
abstract class GutterObservable {
  String get name;

  Object? get();

  Object? read(GutterReader reader);

  GutterObservable map(Object? Function(Object? value) fn);
}

class GutterObservableValue implements GutterObservable {
  GutterObservableValue(this.name, this._value);

  @override
  final String name;
  Object? _value;

  @override
  Object? get() => _value;

  @override
  Object? read(GutterReader reader) => _value;

  void set(Object? value, Object? transaction) {
    gutterIndicatorMenuEnvironment.recordSet?.call(value);
    _value = value;
  }

  @override
  GutterObservable map(Object? Function(Object? value) fn) =>
      GutterDerived('map:$name', (GutterReader reader) => fn(get()));
}

class GutterConstObservable implements GutterObservable {
  GutterConstObservable(this._value);

  final Object? _value;

  @override
  String get name => 'const';

  @override
  Object? get() => _value;

  @override
  Object? read(GutterReader reader) => _value;

  @override
  GutterObservable map(Object? Function(Object? value) fn) =>
      GutterDerived('map:const', (GutterReader reader) => fn(_value));
}

class GutterFromEventObservable implements GutterObservable {
  GutterFromEventObservable(this.event, this._getter) {
    event.register(() {
      // No cache in the replay carrier: reads always re-evaluate.
    });
    gutterIndicatorMenuEnvironment.recordContextEvent?.call();
  }

  final GutterEvent event;
  final Object? Function() _getter;

  @override
  String get name => 'fromEvent';

  @override
  Object? get() => _getter();

  @override
  Object? read(GutterReader reader) => _getter();

  @override
  GutterObservable map(Object? Function(Object? value) fn) =>
      GutterDerived('map:$name', (GutterReader reader) => fn(get()));
}

class GutterDerived implements GutterObservable {
  GutterDerived(this.name, this._fn);

  @override
  final String name;
  final Object? Function(GutterReader reader) _fn;

  @override
  Object? get() => _fn(GutterReader());

  @override
  Object? read(GutterReader reader) => _fn(reader);

  @override
  GutterObservable map(Object? Function(Object? value) fn) => GutterDerived(
        'map:$name',
        (GutterReader reader) => fn(read(reader)),
      );
}

/// 1:1: `observableValue(owner, initial, name?)` / `constObservable` /
/// `derived` / `observableFromEvent`.
GutterObservable observableValue(Object? owner, Object? initial, [String? name]) {
  if (owner is String && name == null) return GutterObservableValue(owner, initial);
  return GutterObservableValue(name ?? 'value', initial);
}

GutterObservable constObservable(Object? value) => GutterConstObservable(value);

GutterObservable derived(
  Object? owner,
  Object? Function(GutterReader reader) fn, [
  String? fallbackName,
]) {
  final String name = owner is Map && owner['name'] is String
      ? owner['name'] as String
      : (fallbackName ?? 'derived');
  return GutterDerived(name, fn);
}

GutterObservable observableFromEvent(GutterEvent event, Object? Function() getter) =>
    GutterFromEventObservable(event, getter);

class _GutterAutorunRecord {
  _GutterAutorunRecord(this.fn, this.store);

  final void Function(GutterReader reader) fn;
  final GutterDisposableStore store;
  bool active = true;
}

/// 1:1: `autorun(fn)` — runs immediately and re-runs when the replayed
/// context event fires (the carrier has no dependency cache).
GutterDisposable autorun(void Function(GutterReader reader) fn) {
  final GutterDisposableStore store = GutterDisposableStore();
  final _GutterAutorunRecord record = _GutterAutorunRecord(fn, store);
  gutterIndicatorMenuEnvironment._autoruns.add(record);
  fn(GutterReader(store));
  return _GutterAutorunDisposable(record);
}

class _GutterAutorunDisposable implements GutterDisposable {
  _GutterAutorunDisposable(this._record);

  final _GutterAutorunRecord _record;
  bool _disposed = false;

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _record.active = false;
    _record.store.dispose();
    gutterIndicatorMenuEnvironment.recordDisposal?.call('autorun');
  }
}

/// 1:1: a headless `Emitter`-shaped event surface.
class GutterEvent {
  final List<void Function()> _listeners = <void Function()>[];

  GutterDisposable register(void Function() listener) {
    _listeners.add(listener);
    return _GutterEventDisposable(this, listener);
  }

  void fire() {
    for (final void Function() listener in List<void Function()>.from(_listeners)) {
      listener();
    }
  }
}

class _GutterEventDisposable implements GutterDisposable {
  _GutterEventDisposable(this._event, this._listener);

  final GutterEvent _event;
  final void Function() _listener;
  bool _disposed = false;

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _event._listeners.remove(_listener);
  }
}

/// 1:1: `ThemeIcon` / `Codicon` / color / keybinding / OS carriers.
class GutterThemeIcon {
  GutterThemeIcon(this.name);

  final String name;
}

class GutterIcon {
  GutterIcon(this.name);

  final String name;
}

class GutterColor {
  GutterColor(this.name);

  final String name;
}

class GutterKeybinding {
  GutterKeybinding(this.name);

  final String name;
}

class GutterMarker {
  GutterMarker(this.name);

  final String name;
}

/// 1:1: dynamic DOM node carrier (`ObserverNodeWithElement` surface used here).
class GutterNode {
  GutterNode(this.tag, this.attrs, this.rawChildren);

  final String tag;
  final Map<String, Object?> attrs;
  final Object? rawChildren;

  String id = '';
  bool resolved = false;
  List<Object?> classes = const <Object?>[];
  Map<String, Object?> style = const <String, Object?>{};
  Object? idAttr;
  Object? tabIndex;
  List<String> listeners = const <String>[];
  List<Object?> children = const <Object?>[];
  GutterObservable? activeObs;

  /// 1:1: `toDisposableLiveElement()` on the root observer node.
  GutterLiveElement toDisposableLiveElement() {
    gutterIndicatorMenuEnvironment.resolveNode(this);
    final GutterDisposableStore store = GutterDisposableStore();
    final GutterLiveElement live = GutterLiveElement(id, store);
    gutterIndicatorMenuEnvironment.recordLiveElement?.call(live);
    return live;
  }
}

class GutterLiveElement {
  GutterLiveElement(this.rootId, this._disposable);

  final String rootId;
  final GutterDisposable _disposable;
  bool disposed = false;

  void dispose() {
    if (disposed) return;
    disposed = true;
    _disposable.dispose();
  }
}

/// 1:1: the injectable browser/module environment.
class GutterIndicatorMenuEnvironment {
  GutterIndicatorMenuEnvironment({
    required this.createNode,
    required this.renderIcon,
    required this.isThemeIcon,
    required this.localize,
    required this.asCssVariable,
    required this.createKeybindingLabel,
    required this.createActionBar,
    required this.assignNodeId,
    required this.resolveNode,
    required this.contextKeyService,
    required this.keybindingService,
    required this.commandService,
    required this.os,
    required this.nativeHoverDelegate,
    required this.defaultKeybindingLabelStyles,
    required this.codicons,
    required this.commandIds,
    this.recordDerivedRead,
    this.recordSet,
    this.recordDisposal,
    this.recordLiveElement,
    this.recordContextEvent,
  });

  final GutterNode Function(String tag, Map<String, Object?> attrs, Object? children)
      createNode;
  final Object Function(Object? icon) renderIcon;
  final bool Function(Object? icon) isThemeIcon;
  final String Function(String key, String message) localize;
  final String Function(Object? color) asCssVariable;
  final Object Function(Object element, Object os, Map<String, Object?> options)
      createKeybindingLabel;
  final Object Function(Object element, Object? options) createActionBar;
  final void Function(GutterNode node) assignNodeId;
  final void Function(GutterNode node) resolveNode;

  final GutterContextKeyService contextKeyService;
  final GutterKeybindingService keybindingService;
  final GutterCommandService commandService;
  final Object os;
  final Object nativeHoverDelegate;
  final Map<String, Object?> defaultKeybindingLabelStyles;
  final Map<String, GutterThemeIcon> codicons;
  final GutterCommandIds commandIds;

  final void Function(String name)? recordDerivedRead;
  final void Function(Object? value)? recordSet;
  final void Function(String name)? recordDisposal;
  final void Function(GutterLiveElement live)? recordLiveElement;
  final void Function()? recordContextEvent;

  final List<_GutterAutorunRecord> _autoruns = <_GutterAutorunRecord>[];

  /// 1:1: re-running autoruns after `onDidChangeContext` fires.
  void fireContextEvent() {
    contextKeyService.onDidChangeContext.fire();
    for (final _GutterAutorunRecord record in List<_GutterAutorunRecord>.from(_autoruns)) {
      if (record.active) record.fn(GutterReader(record.store));
    }
  }
}

GutterIndicatorMenuEnvironment gutterIndicatorMenuEnvironment =
    _defaultEnvironment();

GutterIndicatorMenuEnvironment _defaultEnvironment() {
  int nextId = 1;
  final GutterEvent event = GutterEvent();
  final Map<String, GutterThemeIcon> codicons = <String, GutterThemeIcon>{};
  for (final String name in <String>[
    'check',
    'close',
    'expandAll',
    'collapseAll',
    'bellSlash',
    'gear',
    'symbolEvent',
    'circle',
  ]) {
    codicons[name] = GutterThemeIcon('codicon-$name');
  }
  return GutterIndicatorMenuEnvironment(
    createNode: (String tag, Map<String, Object?> attrs, Object? children) {
      final GutterNode node = GutterNode(tag, attrs, children);
      node.id = 'e${nextId++}';
      return node;
    },
    renderIcon: (Object? icon) => GutterIcon((icon as GutterThemeIcon).name),
    isThemeIcon: (Object? icon) => icon is GutterThemeIcon,
    localize: (String key, String message) => message,
    asCssVariable: (Object? color) => 'var(${(color as GutterColor).name})',
    createKeybindingLabel: (Object element, Object os, Map<String, Object?> options) =>
        _NoopKeybindingLabel(),
    createActionBar: (Object element, Object? options) => _NoopActionBar(),
    assignNodeId: (GutterNode node) {},
    resolveNode: resolveGutterNode,
    contextKeyService: GutterContextKeyService(event),
    keybindingService: GutterKeybindingService((String commandId) => null),
    commandService: GutterCommandService((String id, List<Object?> args) => null),
    os: GutterMarker('Linux'),
    nativeHoverDelegate: GutterMarker('native'),
    defaultKeybindingLabelStyles: const <String, Object?>{
      '__kind': 'styles',
      'name': 'defaultKeybindingLabelStyles',
    },
    codicons: codicons,
    commandIds: GutterCommandIds(),
  );
}

class _NoopKeybindingLabel implements GutterDisposable {
  @override
  void dispose() {}
}

class _NoopActionBar implements GutterDisposable {
  @override
  void dispose() {}
}

class GutterContextKeyService {
  GutterContextKeyService(this.onDidChangeContext);

  final GutterEvent onDidChangeContext;
}

class GutterKeybindingService {
  GutterKeybindingService(this.lookupKeybinding);

  final Object? Function(String commandId) lookupKeybinding;
}

class GutterCommandService {
  GutterCommandService(this.executeCommand);

  final Object? Function(String commandId, List<Object?> args) executeCommand;
}

class GutterCommandIds {
  final String inlineSuggestCommitId = 'editor.action.inlineSuggest.commit';
  final String inlineSuggestCommitAlternativeActionId =
      'editor.action.inlineSuggest.commitAlternativeAction';
  final String hideInlineCompletionId = 'editor.action.inlineSuggest.hide';
  final String toggleShowCollapsedId =
      'editor.action.inlineSuggest.toggleShowCollapsed';
}

/// 1:1: erased `Command` / `InlineCompletionCommand` carriers.
class GutterCommand {
  GutterCommand(this.id, this.title, [this.arguments, this.tooltip]);

  final String id;
  final String title;
  final List<Object?>? arguments;
  final String? tooltip;
}

class GutterExtensionCommand {
  GutterExtensionCommand(this.command, [this.icon]);

  final GutterCommand command;
  final Object? icon;
}

class GutterAlternativeAction {
  GutterAlternativeAction(this.command, this.icon);

  final GutterCommand command;
  final Object? icon;
}

class GutterModelInfo {
  GutterModelInfo({this.currentModelId});

  final String? currentModelId;
}

/// 1:1: `InlineSuggestionGutterMenuData`.
class InlineSuggestionGutterMenuData {
  InlineSuggestionGutterMenuData(
    this.action,
    this.displayName,
    this.extensionCommands,
    this.alternativeAction,
    this.modelInfo,
    this.setModelId, [
    this.extensionCommandsOnly = false,
  ]);

  final GutterCommand? action;
  final String displayName;
  final List<List<GutterExtensionCommand>> extensionCommands;
  final GutterAlternativeAction? alternativeAction;
  final GutterModelInfo? modelInfo;
  final void Function(String modelId)? setModelId;
  final bool extensionCommandsOnly;
}

class GutterInlineSuggestEditOptions {
  GutterInlineSuggestEditOptions(this.showCollapsed);

  final bool showCollapsed;
}

class GutterInlineSuggestOptions {
  GutterInlineSuggestOptions(this.edits);

  final GutterInlineSuggestEditOptions edits;
}

/// 1:1: `ObservableCodeEditor` surface used here.
class GutterObservableCodeEditor {
  GutterObservableCodeEditor(this._option);

  final GutterObservable _option;

  GutterObservable getOption(Object? key) => _option;
}

/// 1:1: recursive value resolution for the fake DOM carrier.
Object? _resolveValue(Object? value) {
  if (value is GutterNode) return value;
  if (value is GutterDerived) {
    if (value.name.startsWith('inlineEdits.')) {
      gutterIndicatorMenuEnvironment.recordDerivedRead?.call(value.name);
    }
    return _resolveValue(value.get());
  }
  if (value is GutterObservable) return _resolveValue(value.get());
  if (value is List<Object?>) {
    final List<Object?> out = <Object?>[];
    for (final Object? item in value) {
      final Object? resolved = _resolveValue(item);
      if (resolved is List<Object?>) {
        out.addAll(resolved);
      } else if (resolved != null && resolved != false) {
        out.add(resolved);
      }
    }
    return out;
  }
  return value;
}

/// 1:1: resolve one fake observer node and its descendants.
void resolveGutterNode(GutterNode node) {
  if (node.resolved) return;
  node.resolved = true;
  final Map<String, Object?> src = node.attrs;
  final Object? resolvedClasses = _resolveValue(src['class'] ?? const <Object?>[]);
  final List<Object?> classValues = resolvedClasses is List<Object?>
      ? resolvedClasses
      : <Object?>[resolvedClasses];
  node.classes = classValues
      .where((Object? x) => x != null && x != false)
      .toList();
  node.idAttr = src['id'];
  node.tabIndex = src['tabIndex'];
  node.listeners = <String>[];
  for (final String key in src.keys) {
    if (key.startsWith('on') && src[key] is Function) node.listeners.add(key);
  }
  final Map<String, Object?> style = <String, Object?>{};
  final Object? rawStyle = src['style'];
  if (rawStyle is Map) {
    final List<String> keys = rawStyle.keys.map((Object? k) => k.toString()).toList()
      ..sort();
    for (final String key in keys) {
      style[key] = rawStyle[key];
    }
  }
  node.style = style;
  final Object? raw = _resolveValue(node.rawChildren);
  node.children = raw is List<Object?>
      ? raw
      : (raw == null ? <Object?>[] : <Object?>[raw]);
  if (node.classes.contains('monaco-menu-option')) {
    final Object? rawClass = src['class'];
    if (rawClass is List<Object?>) {
      for (final Object? item in rawClass) {
        if (item is GutterObservable && item.name.contains('active')) {
          node.activeObs = item;
        }
      }
    }
  }
  final Object? ref = src['ref'];
  if (ref is Function) (ref as Function(GutterNode))(node);
  for (final Object? child in node.children) {
    if (child is GutterNode) resolveGutterNode(child);
  }
}

/// 1:1: `n.div` / `n.elem`.
GutterNode domDiv(Map<String, Object?> attrs, Object? children) =>
    gutterIndicatorMenuEnvironment.createNode('div', attrs, children);

GutterNode domElem(String tag, Map<String, Object?> attrs, Object? children) =>
    gutterIndicatorMenuEnvironment.createNode(tag, attrs, children);

/// 1:1: `hoverContent(content)`.
GutterNode hoverContent(Object? content) => domDiv(<String, Object?>{
      'class': 'content',
      'style': <String, Object?>{'margin': 4, 'minWidth': 180},
    }, content);

/// 1:1: `header(title)`.
GutterNode header(Object? title) => domDiv(<String, Object?>{
      'class': 'header',
      'style': <String, Object?>{
        'color': gutterIndicatorMenuEnvironment
            .asCssVariable(GutterColor('descriptionForeground')),
        'fontSize': '13px',
        'fontWeight': '600',
        'padding': '0 4px',
        'lineHeight': 28,
      },
    }, <Object?>[title]);

/// 1:1: `option(props)`.
GutterObservable option(Map<String, Object?> props) {
  return derived(<String, Object?>{'name': 'inlineEdits.option'}, (GutterReader reader) {
    final GutterObservable? isActive = props['isActive'] as GutterObservable?;
    final Object? icon = props['icon'];
    final Object? iconContent = gutterIndicatorMenuEnvironment.isThemeIcon(icon)
        ? gutterIndicatorMenuEnvironment.renderIcon(icon)
        : (icon as GutterObservable).map((Object? value) =>
            gutterIndicatorMenuEnvironment.renderIcon(value));
    final void Function(bool)? onHoverChange =
        props['onHoverChange'] as void Function(bool)?;
    final void Function()? onAction = props['onAction'] as void Function()?;
    final GutterObservable keybinding = props['keybinding'] as GutterObservable;
    return domDiv(<String, Object?>{
      'class': <Object?>[
        'monaco-menu-option',
        if (isActive != null)
          isActive.map((Object? value) => value == true ? 'active' : false),
      ],
      'onmouseenter': () => onHoverChange?.call(true),
      'onmouseleave': () => onHoverChange?.call(false),
      'onclick': onAction,
      'onkeydown': (Object? e) {
        final dynamic event = e;
        if (event.key == 'Enter') onAction?.call();
      },
      'tabIndex': 0,
      'style': <String, Object?>{'borderRadius': 3},
    }, <Object?>[
      domElem('span', <String, Object?>{
        'style': <String, Object?>{'fontSize': 16, 'display': 'flex'},
      }, <Object?>[iconContent]),
      domElem('span', const <String, Object?>{}, <Object?>[props['title']]),
      domDiv(<String, Object?>{
        'style': <String, Object?>{'marginLeft': 'auto'},
        'ref': (GutterNode elem) {
          final Object label = gutterIndicatorMenuEnvironment.createKeybindingLabel(
            elem,
            gutterIndicatorMenuEnvironment.os,
            <String, Object?>{
              'disableTitle': true,
              ...gutterIndicatorMenuEnvironment.defaultKeybindingLabelStyles,
              'keybindingLabelShadow': null,
              'keybindingLabelForeground': gutterIndicatorMenuEnvironment
                  .asCssVariable(GutterColor('descriptionForeground')),
              'keybindingLabelBackground': 'transparent',
              'keybindingLabelBorder': 'transparent',
              'keybindingLabelBottomBorder': null,
            },
          );
          reader.store.add(label);
          reader.store.add(autorun((GutterReader r) {
            final dynamic keybindingLabel = label;
            keybindingLabel.set(keybinding.read(r));
          }));
        },
      }, null),
    ]);
  });
}

/// 1:1: `actionBar(actions, options)`.
GutterObservable actionBar(List<Object?> actions, Object? options) {
  return derived(<String, Object?>{'name': 'inlineEdits.actionBar'}, (GutterReader reader) {
    return domDiv(<String, Object?>{
      'class': <Object?>['action-widget-action-bar'],
      'style': <String, Object?>{'padding': '3px 24px'},
    }, <Object?>[
      domDiv(<String, Object?>{
        'ref': (GutterNode elem) {
          final Object bar =
              gutterIndicatorMenuEnvironment.createActionBar(elem, options);
          reader.store.add(bar);
          final dynamic actionBarWidget = bar;
          actionBarWidget.push(
            actions,
            <String, Object?>{'icon': false, 'label': true},
          );
        },
      }, null),
    ]);
  });
}

/// 1:1: `separator()`.
GutterNode separator() {
  final GutterIndicatorMenuEnvironment env = gutterIndicatorMenuEnvironment;
  return domDiv(<String, Object?>{
    'id': 'inline-edit-gutter-indicator-menu-separator',
    'class': 'menu-separator',
    'style': <String, Object?>{
      'color': env.asCssVariable(GutterColor('editorActionListForeground')),
      'padding': '2px 0',
    },
  }, domDiv(<String, Object?>{
    'style': <String, Object?>{
      'borderBottom': '1px solid ${env.asCssVariable(GutterColor('editorHoverBorder'))}',
    },
  }, null));
}

/// 1:1: `GutterIndicatorMenuContent`.
class GutterIndicatorMenuContent {
  GutterIndicatorMenuContent(
    this._editorObs,
    this._data,
    this._close,
    this._contextKeyService,
    this._keybindingService,
    this._commandService,
  ) {
    _inlineEditsShowCollapsed = _editorObs
        .getOption('inlineSuggest')
        .map((Object? value) => (value as GutterInlineSuggestOptions).edits.showCollapsed);
  }

  final GutterObservableCodeEditor _editorObs;
  final InlineSuggestionGutterMenuData _data;
  final void Function(bool focusEditor, [String? commandId]) _close;
  final GutterContextKeyService _contextKeyService;
  final GutterKeybindingService _keybindingService;
  final GutterCommandService _commandService;

  late final GutterObservable _inlineEditsShowCollapsed;

  /// 1:1: `toDisposableLiveElement()`.
  GutterLiveElement toDisposableLiveElement() =>
      _createHoverContent().toDisposableLiveElement();

  /// 1:1: `_createHoverContent()`.
  GutterNode _createHoverContent() {
    final GutterIndicatorMenuEnvironment env = gutterIndicatorMenuEnvironment;
    final GutterObservableValue activeElement =
        observableValue('active', null) as GutterObservableValue;

    // 1:1: `createOptionArgs(options)`.
    Map<String, Object?> createOptionArgs({
      required String id,
      required String title,
      required Object? icon,
      required Object commandId,
      List<Object?>? commandArgs,
    }) {
      final GutterObservable keybinding;
      if (commandId is String) {
        keybinding = _getKeybinding(commandArgs == null ? commandId : null);
      } else {
        final GutterObservable commandIdObs = commandId as GutterObservable;
        keybinding = derived(null, (GutterReader reader) {
          if (commandId is String) return null;
          return _getKeybinding(commandArgs == null
                  ? null
                  : commandIdObs.read(reader) as String?)
              .read(reader);
        }, 'derived');
      }
      return <String, Object?>{
        'title': title,
        'icon': icon,
        'keybinding': keybinding,
        'isActive': activeElement.map((Object? value) => value == id),
        'onHoverChange': (bool value) =>
            activeElement.set(value ? id : null, null),
        'onAction': () {
          final String resolvedCommandId = commandId is String
              ? commandId
              : (commandId as GutterObservable).get() as String;
          _close(true, resolvedCommandId);
          return _commandService.executeCommand(
            resolvedCommandId,
            commandArgs ?? const <Object?>[],
          );
        },
      };
    }

    // 1:1: extension command groups.
    final List<List<Object?>> extensionCommandGroups = <List<Object?>>[];
    for (final List<GutterExtensionCommand> group in _data.extensionCommands) {
      final List<Object?> options = <Object?>[];
      for (int idx = 0; idx < group.length; idx++) {
        final GutterExtensionCommand c = group[idx];
        options.add(option(createOptionArgs(
          id: '${c.command.id}_$idx',
          title: c.command.title,
          icon: c.icon ?? env.codicons['symbolEvent']!,
          commandId: c.command.id,
          commandArgs: c.command.arguments,
        )));
      }
      extensionCommandGroups.add(options);
    }

    final List<Object?> extensionCommandNodes = <Object?>[];
    for (final List<Object?> group in extensionCommandGroups) {
      if (group.isNotEmpty) {
        extensionCommandNodes.add(separator());
        extensionCommandNodes.addAll(group);
      }
    }

    if (_data.extensionCommandsOnly) {
      // drop leading separator
      return hoverContent(extensionCommandNodes.skip(1).toList());
    }

    final GutterNode title = header(_data.displayName);

    final GutterObservable gotoAndAccept = option(createOptionArgs(
      id: 'gotoAndAccept',
      title: env.localize('gotoAndAccept', 'Go To / Accept'),
      icon: env.codicons['check']!,
      commandId: env.commandIds.inlineSuggestCommitId,
    ));

    final GutterObservable reject = option(createOptionArgs(
      id: 'reject',
      title: env.localize('reject', 'Reject'),
      icon: env.codicons['close']!,
      commandId: env.commandIds.hideInlineCompletionId,
    ));

    final GutterObservable? alternativeCommand =
        _data.alternativeAction == null
            ? null
            : option(createOptionArgs(
                id: 'alternativeCommand',
                title: _data.alternativeAction!.command.title,
                icon: _data.alternativeAction!.icon,
                commandId: env.commandIds.inlineSuggestCommitAlternativeActionId,
              ));

    // 1:1: `const showModelEnabled = false`, so `modelOptions` is always [].
    final List<Object?> modelOptions = <Object?>[];

    final GutterObservable toggleCollapsedMode =
        _inlineEditsShowCollapsed.map((Object? value) {
      if (value == true) {
        return option(createOptionArgs(
          id: 'showExpanded',
          title: env.localize('showExpanded', 'Show Expanded'),
          icon: env.codicons['expandAll']!,
          commandId: env.commandIds.toggleShowCollapsedId,
        ));
      }
      return option(createOptionArgs(
        id: 'showCollapsed',
        title: env.localize('showCollapsed', 'Show Collapsed'),
        icon: env.codicons['collapseAll']!,
        commandId: env.commandIds.toggleShowCollapsedId,
      ));
    });

    final GutterObservable snooze = option(createOptionArgs(
      id: 'snooze',
      title: env.localize('snooze', 'Snooze'),
      icon: env.codicons['bellSlash']!,
      commandId: 'editor.action.inlineSuggest.snooze',
    ));

    final GutterObservable settings = option(createOptionArgs(
      id: 'settings',
      title: env.localize('settings', 'Settings'),
      icon: env.codicons['gear']!,
      commandId: 'workbench.action.openSettings',
      commandArgs: <Object?>['@tag:nextEditSuggestions'],
    ));

    final List<GutterCommand> actions = _data.action == null
        ? <GutterCommand>[]
        : <GutterCommand>[_data.action!];
    final GutterObservable? actionBarFooter = actions.isEmpty
        ? null
        : actionBar(
            actions
                .map((GutterCommand action) => <String, Object?>{
                      'id': action.id,
                      'label': '${action.title}...',
                      'enabled': true,
                      'run': () => _commandService.executeCommand(
                            action.id,
                            action.arguments ?? const <Object?>[],
                          ),
                      'class': null,
                      'tooltip': action.tooltip ?? action.title,
                    })
                .toList(),
            <String, Object?>{'hoverDelegate': env.nativeHoverDelegate},
          );

    return hoverContent(<Object?>[
      title,
      gotoAndAccept,
      alternativeCommand,
      reject,
      toggleCollapsedMode,
      modelOptions.isNotEmpty ? separator() : null,
      ...modelOptions,
      snooze,
      settings,
      ...extensionCommandNodes,
      actionBarFooter != null ? separator() : null,
      actionBarFooter,
    ]);
  }

  /// 1:1: `_getKeybinding(commandId?)`.
  GutterObservable _getKeybinding(String? commandId) {
    if (commandId == null || commandId.isEmpty) return constObservable(null);
    return observableFromEvent(
      _contextKeyService.onDidChangeContext,
      () => _keybindingService.lookupKeybinding(commandId),
    );
  }
}
