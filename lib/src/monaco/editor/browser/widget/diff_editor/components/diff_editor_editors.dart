// 1:1 port of
// vscode/src/vs/editor/browser/widget/diff_editor/components/diffEditorEditors.ts
//
// File-local carriers reproduce the observable/disposable, event/emitter,
// position, editor, context-key and option boundaries; replay configurators let
// the harness drive those boundaries and read the recorded option/event shapes.

// ---------------------------------------------------------------------------
// reactive carrier (deterministic mirror of the truth harness)
// ---------------------------------------------------------------------------

abstract class _Node {
  int get version;
  Object? get rawValue;
}

class _Reader {
  _Reader();

  final Set<_Node> deps = <_Node>{};

  T read<T>(IObservable<T> observable) {
    deps.add(observable);
    return observable.get();
  }
}

abstract class IObservable<T> implements _Node {
  T get();
  T read(_Reader reader);
  IObservable<R> map<R>(R Function(T value, _Reader reader) fn);
}

final List<_Derived<Object?>> _deriveds = <_Derived<Object?>>[];
final Map<_Node, Map<String, Object?>> _changes =
    <_Node, Map<String, Object?>>{};
final List<_Autorun> _autoruns = <_Autorun>[];

void _resetReactivity() {
  _deriveds.clear();
  _changes.clear();
  _autoruns.clear();
}

void _invalidateDependents(_Node node, Set<_Node> changed) {
  for (final _Derived<Object?> d in _deriveds) {
    if (d.deps.contains(node) && !d.isDirty) {
      d.invalidate();
      changed.add(d);
      _invalidateDependents(d, changed);
    }
  }
}

bool _sameValue(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is num && b is num) return a == b;
  if (a is String && b is String) return a == b;
  if (a is bool && b is bool) return a == b;
  return false;
}

class _Obs<T> implements IObservable<T> {
  _Obs(this._value);

  T _value;
  int _version = 0;
  final Set<_Node> deps = <_Node>{};

  @override
  int get version => _version;

  @override
  Object? get rawValue => _value;

  @override
  T get() => _value;

  @override
  T read(_Reader reader) {
    reader.deps.add(this);
    return _value;
  }

  void set(T value, [Map<String, Object?> meta = const <String, Object?>{}]) {
    if (_sameValue(value, _value)) return;
    _value = value;
    _version++;
    final Set<_Node> changed = <_Node>{this};
    _invalidateDependents(this, changed);
    _changes[this] = meta;
    _flush();
  }

  @override
  IObservable<R> map<R>(R Function(T value, _Reader reader) fn) =>
      _Derived<R>((reader) => fn(read(reader), reader));
}

class _Derived<T> implements IObservable<T> {
  _Derived(this._compute, [this._equalsFn]) {
    _deriveds.add(this);
  }

  final T Function(_Reader reader) _compute;
  final bool Function(T a, T b)? _equalsFn;
  final Set<_Node> deps = <_Node>{};
  int _version = 0;
  T? _cache;
  bool _dirty = true;

  @override
  int get version => _version;

  @override
  Object? get rawValue => _cache;

  bool get isDirty => _dirty;

  @override
  T get() {
    if (_dirty) {
      final _Reader reader = _Reader();
      final T next = _compute(reader);
      final bool Function(T a, T b)? equalsFn = _equalsFn;
      final bool equal =
          equalsFn != null && _cache != null && equalsFn(_cache as T, next);
      _cache = next;
      if (!equal) _version++;
      deps
        ..clear()
        ..addAll(reader.deps);
      _dirty = false;
    }
    return _cache as T;
  }

  @override
  T read(_Reader reader) {
    reader.deps.add(this);
    return get();
  }

  void invalidate() {
    if (!_dirty) {
      _dirty = true;
      _version++;
    }
  }

  @override
  IObservable<R> map<R>(R Function(T value, _Reader reader) fn) =>
      _Derived<R>((reader) => fn(read(reader), reader));
}

IObservable<T> observableValue<T>(Object? owner, T value) => _Obs<T>(value);

IObservable<T> derived<T>(Object? owner, T Function(_Reader reader) compute) =>
    _Derived<T>(compute);

IObservable<T> derivedOpts<T>(
        Map<String, Object?> options, T Function(_Reader reader) compute) =>
    _Derived<T>(compute, options['equalsFn'] as bool Function(T a, T b)?);

// ---------------------------------------------------------------------------
// event / emitter / disposable carrier
// ---------------------------------------------------------------------------

typedef _EventListener = void Function(Object? event);

class _Event {
  final List<_EventListener> _listeners = <_EventListener>[];

  _IDisposable call(_EventListener listener) {
    _listeners.add(listener);
    return _Disposable(() {
      final int index = _listeners.indexOf(listener);
      if (index >= 0) _listeners.removeAt(index);
    });
  }

  void fire([Object? event]) {
    for (final _EventListener listener in _listeners.toList()) {
      listener(event);
    }
  }

  void clear() => _listeners.clear();
}

class _Emitter implements _IDisposable {
  final _Event _event = _Event();

  _Event get event => _event;

  void fire(Object? value) => _event.fire(value);

  @override
  void dispose() => _event.clear();
}

abstract class _IDisposable {
  void dispose();
}

class _Disposable implements _IDisposable {
  _Disposable(this._fn);

  final void Function() _fn;

  @override
  void dispose() => _fn();
}

class _DisposableStore {
  final List<_IDisposable> items = <_IDisposable>[];

  _IDisposable add(_IDisposable value) {
    items.add(value);
    return value;
  }

  void dispose() {
    for (final _IDisposable item in items) {
      item.dispose();
    }
    items.clear();
  }
}

class Disposable {
  final _DisposableStore _store = _DisposableStore();

  T _register<T extends _IDisposable>(T value) {
    _store.add(value);
    return value;
  }

  void dispose() => _store.dispose();
}

IObservable<T> observableFromEvent<T>(
    Object? owner, _Event event, T Function() getValue) {
  final _Obs<T> obs = _Obs<T>(getValue());
  event((_) => obs.set(getValue()));
  if (owner is Disposable) {
    owner._register(_Disposable(() {}));
  }
  return obs;
}

class _ChangeContext {
  _ChangeContext(this.node, this.change);

  final _Node node;
  final Map<String, Object?> change;

  bool didChange<T>(IObservable<T> observable) => identical(node, observable);
}

class _Autorun implements _IDisposable {
  _Autorun({
    required this.fn,
    required this.createChangeSummary,
    required this.handleChange,
  }) {
    _autoruns.add(this);
    _run(createChangeSummary());
  }

  final void Function(_Reader reader, Map<String, Object?> summary) fn;
  final Map<String, Object?> Function() createChangeSummary;
  final bool Function(_ChangeContext ctx, Map<String, Object?> summary)
      handleChange;
  final Set<_Node> deps = <_Node>{};
  final Map<_Node, int> seen = <_Node, int>{};
  bool disposed = false;

  @override
  void dispose() => disposed = true;

  void _run(Map<String, Object?> summary) {
    final _Reader reader = _Reader();
    fn(reader, summary);
    deps
      ..clear()
      ..addAll(reader.deps);
    seen.clear();
    for (final _Node dep in deps) {
      seen[dep] = dep.version;
    }
  }
}

void _flush() {
  for (final _Autorun a in _autoruns.toList()) {
    if (a.disposed) continue;
    bool dirty = false;
    for (final _Node dep in a.deps) {
      dep.rawValue;
      if (dep.version > (a.seen[dep] ?? 0)) {
        dirty = true;
        break;
      }
    }
    if (dirty) {
      final Map<String, Object?> summary = a.createChangeSummary();
      for (final MapEntry<_Node, Map<String, Object?>> entry
          in _changes.entries) {
        a.handleChange(_ChangeContext(entry.key, entry.value), summary);
      }
      a._run(summary);
    }
  }
  _changes.clear();
}

_Autorun autorunHandleChanges({
  required Map<String, Object?> Function() createChangeSummary,
  required bool Function(_ChangeContext ctx, Map<String, Object?> summary)
      handleChange,
  required void Function(_Reader reader, Map<String, Object?> summary) fn,
}) {
  return _Autorun(
    fn: fn,
    createChangeSummary: createChangeSummary,
    handleChange: handleChange,
  );
}

// ---------------------------------------------------------------------------
// position / editor / option / service carriers
// ---------------------------------------------------------------------------

class Position {
  const Position(this.lineNumber, this.column);

  final int lineNumber;
  final int column;

  static bool equals(Position? a, Position? b) =>
      a != null && b != null && a.lineNumber == b.lineNumber && a.column == b.column;
}

class _Selection {
  const _Selection(this._position);

  final List<int> _position;

  Position getPosition() => Position(_position[0], _position[1]);
}

class _ObservableCodeEditor {
  _ObservableCodeEditor(this.model, this.isFocused);

  final IObservable<Object?> model;
  final IObservable<bool> isFocused;
}

_ObservableCodeEditor observableCodeEditor(CodeEditorWidget editor) {
  final IObservable<Object?> model =
      observableFromEvent<Object?>(null, editor.onDidChangeModel, () => editor.model);
  final _Obs<bool> focused = _Obs<bool>(editor.focused);
  editor.onDidFocusEditorWidget((_) => focused.set(true));
  editor.onDidBlurEditorWidget((_) => focused.set(false));
  return _ObservableCodeEditor(model, focused);
}

class _EditorOption {
  const _EditorOption(this.defaultValue);

  final int defaultValue;
}

class EditorOptions {
  static const _EditorOption revealHorizontalRightPadding = _EditorOption(12);
}

class OverviewRulerFeature {
  static const int ENTIRE_DIFF_OVERVIEW_WIDTH = 16;
}

class _Keybinding {
  const _Keybinding(this._ariaLabel);

  final String _ariaLabel;

  String getAriaLabel() => _ariaLabel;
}

class KeybindingService {
  KeybindingService(this._ariaLabel);

  final Object? _ariaLabel;

  _Keybinding? lookupKeybinding(String id) {
    _replayState.lookups.add(<Object?>[id]);
    if (_ariaLabel == null) return null;
    return _Keybinding(_ariaLabel as String);
  }
}

class _ContextKey {
  _ContextKey(this._name);

  final String _name;

  void set(bool value) {
    _replayState.keySets.add(<Object?>[_name, value]);
    _replayState.contextKeys[_name] = value;
  }
}

class ContextKeyService {
  _ContextKey createKey(String name, bool initial) {
    _replayState.createKeys.add(<Object?>[name, initial]);
    _replayState.contextKeys[name] = initial;
    return _ContextKey(name);
  }
}

class DiffEditorOptions {
  DiffEditorOptions({
    required this.editorOptions,
    required this.renderSideBySide,
    required this.diffWordWrap,
    required this.diffCodeLens,
    required this.hideUnchangedRegions,
    required this.originalEditable,
    required this.accessibilityVerbose,
  });

  final IObservable<Map<String, Object?>> editorOptions;
  final IObservable<bool> renderSideBySide;
  final IObservable<Object?> diffWordWrap;
  final IObservable<bool> diffCodeLens;
  final IObservable<bool> hideUnchangedRegions;
  final IObservable<bool> originalEditable;
  final IObservable<bool> accessibilityVerbose;

  factory DiffEditorOptions.fromReplay(Map<String, dynamic> config) {
    return DiffEditorOptions(
      editorOptions: observableValue<Map<String, Object?>>(null,
          <String, Object?>{
        'unicodeHighlight': config['unicodeHighlight'] ??
            <String, Object?>{
              'nonBasicASCII': true,
              'ambiguousCharacters': true,
              'invisibleCharacters': true,
            },
        'stickyScroll': config['stickyScroll'] ??
            <String, Object?>{'enabled': true, 'maxLineCount': 5},
        'originalAriaLabel': config['originalAriaLabel'],
        'modifiedAriaLabel': config['modifiedAriaLabel'],
      }),
      renderSideBySide:
          observableValue<bool>(null, config['sideBySide'] != false),
      diffWordWrap:
          observableValue<Object?>(null, config['diffWordWrap'] ?? 'on'),
      diffCodeLens:
          observableValue<bool>(null, config['diffCodeLens'] != false),
      hideUnchangedRegions:
          observableValue<bool>(null, config['hideUnchangedRegions'] == true),
      originalEditable:
          observableValue<bool>(null, config['originalEditable'] != false),
      accessibilityVerbose:
          observableValue<bool>(null, config['accessibilityVerbose'] == true),
    );
  }
}

class CodeEditorWidget implements _IDisposable {
  CodeEditorWidget(this.label, Map<String, dynamic> spec)
      : focused = spec['focused'] == true,
        model = spec['model'],
        scrollTop = spec['scrollTop'] ?? 0,
        scrollHeight = spec['scrollHeight'] ?? 100,
        contentHeight = spec['contentHeight'] ?? 40,
        contentWidth = spec['contentWidth'] ?? 80,
        selections = spec['selections'] ?? <Object?>[<Object?>[1, 1]],
        position = spec['position'] == null
            ? null
            : List<int>.from((spec['position'] as List<Object?>).cast<int>()) {
    _replayState.editors[label] = this;
  }

  final String label;
  bool focused;
  Object? model;
  int scrollTop;
  int scrollHeight;
  int contentHeight;
  int contentWidth;
  List<Object?> selections;
  List<int>? position;

  final _Event onDidScrollChange = _Event();
  final _Event onDidChangeCursorSelection = _Event();
  final _Event onDidChangeCursorPosition = _Event();
  final _Event onDidChangeModel = _Event();
  final _Event onDidFocusEditorWidget = _Event();
  final _Event onDidBlurEditorWidget = _Event();
  final _Event onDidContentSizeChange = _Event();

  bool hasWidgetFocus() => focused;

  int getScrollTop() => scrollTop;
  int getScrollHeight() => scrollHeight;
  int getContentHeight() => contentHeight;
  int getContentWidth() => contentWidth;
  Object? getModel() => model;

  List<Object?> getSelections() => selections
      .map((Object? p) => _Selection(List<int>.from((p as List<Object?>).cast<int>())))
      .toList();

  Position? getPosition() =>
      position == null ? null : Position(position![0], position![1]);

  void updateOptions(Map<String, Object?> options) {
    _replayState.updates.add(<Object?>[label, _stable(options)]);
  }

  @override
  void dispose() {}
}

String localize(String key, String message, List<Object?> args) {
  _replayState.localizeCalls
      .add(<Object?>[key, message, args.map(_stable).toList()]);
    return message.replaceAllMapped(RegExp(r'\{(\d+)\}'), (Match match) {
    final int index = int.parse(match.group(1)!);
    if (index >= args.length) return 'undefined';
    final Object? value = args[index];
    return value == null ? 'undefined' : value.toString();
  });
}

Map<String, Object?> _stringMap(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return value.cast<String, Object?>();
  return <String, Object?>{};
}

// ---------------------------------------------------------------------------
// ported class
// ---------------------------------------------------------------------------

class DiffEditorEditors extends Disposable {
  DiffEditorEditors(
    this.originalEditorElement,
    this.modifiedEditorElement,
    this._options,
    this._argCodeEditorWidgetOptions,
    this._createInnerEditor,
    this._contextKeyService,
    this._instantiationService,
    this._keybindingService,
  ) {
    final Map<String, Object?> originalWidgetOptions =
        _stringMap(_argCodeEditorWidgetOptions?['originalEditor']);
    final Map<String, Object?> modifiedWidgetOptions =
        _stringMap(_argCodeEditorWidgetOptions?['modifiedEditor']);
    original = _register(_createLeftHandSideEditor(
      _options.editorOptions.get(),
      originalWidgetOptions,
    ));
    modified = _register(_createRightHandSideEditor(
      _options.editorOptions.get(),
      modifiedWidgetOptions,
    ));
    _onDidContentSizeChange = _register(_Emitter());
    modifiedScrollTop = observableFromEvent<int>(
        this, modified.onDidScrollChange, () => modified.getScrollTop());
    modifiedScrollHeight = observableFromEvent<int>(
        this, modified.onDidScrollChange, () => modified.getScrollHeight());
    modifiedObs = observableCodeEditor(modified);
    originalObs = observableCodeEditor(original);
    modifiedModel = modifiedObs.model;
    modifiedSelections = observableFromEvent<List<Object?>>(
        this,
        modified.onDidChangeCursorSelection,
        () => modified.getSelections());
    modifiedCursor = derivedOpts<Position>(
        <String, Object?>{'owner': this, 'equalsFn': Position.equals},
        (reader) =>
            (reader.read(modifiedSelections).isEmpty
                ? null
                : (reader.read(modifiedSelections).first as _Selection)
                    .getPosition()) ??
            const Position(1, 1));
    originalCursor = observableFromEvent<Position>(this,
        original.onDidChangeCursorPosition,
        () => original.getPosition() ?? const Position(1, 1));
    isOriginalFocused = originalObs.isFocused;
    isModifiedFocused = modifiedObs.isFocused;
    isFocused = derived<bool>(this, (reader) =>
        reader.read(isOriginalFocused) || reader.read(isModifiedFocused));

    _argCodeEditorWidgetOptions = null;

    _register(autorunHandleChanges(
      createChangeSummary: () => <String, Object?>{},
      handleChange: (ctx, summary) {
        if (ctx.didChange(_options.editorOptions)) {
          final Object? changedOptions = ctx.change['changedOptions'];
          if (changedOptions is Map<String, Object?>) {
            summary.addAll(changedOptions);
          } else if (changedOptions is Map) {
            summary.addAll(changedOptions.cast<String, Object?>());
          }
          return true;
        }
        return true;
      },
      fn: (reader, summary) {
        _options.editorOptions.read(reader);
        _options.renderSideBySide.read(reader);
        modified.updateOptions(_adjustOptionsForRightHandSide(reader, summary));
        original.updateOptions(_adjustOptionsForLeftHandSide(reader, summary));
      },
    ));
  }

  final Object originalEditorElement;
  final Object modifiedEditorElement;
  final DiffEditorOptions _options;
  Map<String, Object?>? _argCodeEditorWidgetOptions;
  final CodeEditorWidget Function(Object? instantiationService, Object container,
      Map<String, Object?> options, Map<String, Object?> editorWidgetOptions)
      _createInnerEditor;
  final ContextKeyService _contextKeyService;
  final Object? _instantiationService;
  final KeybindingService _keybindingService;

  late final CodeEditorWidget original;
  late final CodeEditorWidget modified;
  late final _Emitter _onDidContentSizeChange;

  late final IObservable<int> modifiedScrollTop;
  late final IObservable<int> modifiedScrollHeight;
  late final _ObservableCodeEditor modifiedObs;
  late final _ObservableCodeEditor originalObs;
  late final IObservable<Object?> modifiedModel;
  late final IObservable<List<Object?>> modifiedSelections;
  late final IObservable<Position> modifiedCursor;
  late final IObservable<Position> originalCursor;
  late final IObservable<bool> isOriginalFocused;
  late final IObservable<bool> isModifiedFocused;
  late final IObservable<bool> isFocused;

  _Event get onDidContentSizeChange => _onDidContentSizeChange.event;

  int getContentHeight() {
    final int modifiedHeight = modified.getContentHeight();
    final int originalHeight = original.getContentHeight();
    return modifiedHeight > originalHeight ? modifiedHeight : originalHeight;
  }

  CodeEditorWidget _createLeftHandSideEditor(
      Map<String, Object?> options, Map<String, Object?> codeEditorWidgetOptions) {
    final Map<String, Object?> leftHandSideOptions =
        _adjustOptionsForLeftHandSide(null, options);
    final CodeEditorWidget editor = _constructInnerEditor(
        _instantiationService,
        originalEditorElement,
        leftHandSideOptions,
        codeEditorWidgetOptions);
    final _ContextKey isInDiffLeftEditorKey = _contextKeyService.createKey(
        'isInDiffLeftEditor', editor.hasWidgetFocus());
    _register(editor.onDidFocusEditorWidget((_) => isInDiffLeftEditorKey.set(true)));
    _register(editor.onDidBlurEditorWidget((_) => isInDiffLeftEditorKey.set(false)));
    return editor;
  }

  CodeEditorWidget _createRightHandSideEditor(Map<String, Object?> options,
      Map<String, Object?> codeEditorWidgetOptions) {
    final Map<String, Object?> rightHandSideOptions =
        _adjustOptionsForRightHandSide(null, options);
    final CodeEditorWidget editor = _constructInnerEditor(
        _instantiationService,
        modifiedEditorElement,
        rightHandSideOptions,
        codeEditorWidgetOptions);
    final _ContextKey isInDiffRightEditorKey = _contextKeyService.createKey(
        'isInDiffRightEditor', editor.hasWidgetFocus());
    _register(
        editor.onDidFocusEditorWidget((_) => isInDiffRightEditorKey.set(true)));
    _register(
        editor.onDidBlurEditorWidget((_) => isInDiffRightEditorKey.set(false)));
    return editor;
  }

  CodeEditorWidget _constructInnerEditor(
      Object? instantiationService,
      Object container,
      Map<String, Object?> options,
      Map<String, Object?> editorWidgetOptions) {
    final CodeEditorWidget editor = _createInnerEditor(
        instantiationService, container, options, editorWidgetOptions);
    _register(editor.onDidContentSizeChange((Object? e) {
      final Map<String, Object?> event = (e as Map).cast<String, Object?>();
      final int width = original.getContentWidth() +
          modified.getContentWidth() +
          OverviewRulerFeature.ENTIRE_DIFF_OVERVIEW_WIDTH;
      _onDidContentSizeChange.fire(<String, Object?>{
        'contentHeight': getContentHeight(),
        'contentWidth': width,
        'contentHeightChanged': event['contentHeightChanged'],
        'contentWidthChanged': event['contentWidthChanged'],
      });
    }));
    return editor;
  }

  Map<String, Object?> _adjustOptionsForLeftHandSide(
      _Reader? reader, Map<String, Object?> changedOptions) {
    final Map<String, Object?> result = _adjustOptionsForSubEditor(changedOptions);
    if (!_options.renderSideBySide.get()) {
      result['wordWrapOverride1'] = 'off';
      result['wordWrapOverride2'] = 'off';
      result['stickyScroll'] = <String, Object?>{'enabled': false};
      result['unicodeHighlight'] = <String, Object?>{
        'nonBasicASCII': false,
        'ambiguousCharacters': false,
        'invisibleCharacters': false,
      };
    } else {
      final Object? highlight = _options.editorOptions.get()['unicodeHighlight'];
      result['unicodeHighlight'] = highlight is Map<String, Object?>
          ? highlight
          : (highlight as Map?)?.cast<String, Object?>() ??
              <String, Object?>{};
      result['wordWrapOverride1'] = _options.diffWordWrap.get();
    }
    result['glyphMargin'] = _options.renderSideBySide.get();
    if (changedOptions['originalAriaLabel'] != null) {
      result['ariaLabel'] = changedOptions['originalAriaLabel'];
    }
    result['ariaLabel'] = _updateAriaLabel(result['ariaLabel'] as String?);
    result['readOnly'] = !_options.originalEditable.get();
    result['dropIntoEditor'] = <String, Object?>{
      'enabled': !(result['readOnly'] as bool),
    };
    result['extraEditorClassName'] = 'original-in-monaco-diff-editor';
    return result;
  }

  Map<String, Object?> _adjustOptionsForRightHandSide(
      _Reader? reader, Map<String, Object?> changedOptions) {
    final Map<String, Object?> result = _adjustOptionsForSubEditor(changedOptions);
    if (changedOptions['modifiedAriaLabel'] != null) {
      result['ariaLabel'] = changedOptions['modifiedAriaLabel'];
    }
    result['ariaLabel'] = _updateAriaLabel(result['ariaLabel'] as String?);
    result['wordWrapOverride1'] = _options.diffWordWrap.get();
    result['revealHorizontalRightPadding'] =
        EditorOptions.revealHorizontalRightPadding.defaultValue +
            OverviewRulerFeature.ENTIRE_DIFF_OVERVIEW_WIDTH;
    (result['scrollbar'] as Map<String, Object?>)['verticalHasArrows'] = false;
    result['extraEditorClassName'] = 'modified-in-monaco-diff-editor';
    return result;
  }

  Map<String, Object?> _adjustOptionsForSubEditor(
      Map<String, Object?> options) {
    final Map<String, Object?> clonedOptions = <String, Object?>{
      ...options,
      'dimension': <String, Object?>{'height': 0, 'width': 0},
    };
    clonedOptions['inDiffEditor'] = true;
    clonedOptions['automaticLayout'] = false;
    clonedOptions['allowVariableLineHeights'] = false;
    clonedOptions['allowVariableFonts'] = false;
    clonedOptions['allowVariableFontsInAccessibilityMode'] = false;
    final Object? scrollbar = clonedOptions['scrollbar'];
    clonedOptions['scrollbar'] = scrollbar is Map<String, Object?>
        ? Map<String, Object?>.from(scrollbar)
        : (scrollbar as Map?)?.cast<String, Object?>() ??
            <String, Object?>{};
    clonedOptions['folding'] = false;
    clonedOptions['codeLens'] = _options.diffCodeLens.get();
    clonedOptions['fixedOverflowWidgets'] = true;
    final Object? minimap = clonedOptions['minimap'];
    final Map<String, Object?> clonedMinimap = minimap is Map<String, Object?>
        ? Map<String, Object?>.from(minimap)
        : (minimap as Map?)?.cast<String, Object?>() ??
            <String, Object?>{};
    clonedMinimap['enabled'] = false;
    clonedOptions['minimap'] = clonedMinimap;
    if (_options.hideUnchangedRegions.get()) {
      clonedOptions['stickyScroll'] = <String, Object?>{'enabled': false};
    } else {
      clonedOptions['stickyScroll'] =
          _options.editorOptions.get()['stickyScroll'];
    }
    return clonedOptions;
  }

  String? _updateAriaLabel(String? ariaLabel) {
    ariaLabel ??= '';
    final String tip = localize(
        'diff-aria-navigation-tip', ' use {0} to open the accessibility help.',
        <Object?>[
          _keybindingService
              .lookupKeybinding('editor.action.accessibilityHelp')
              ?.getAriaLabel()
        ]);
    if (_options.accessibilityVerbose.get()) {
      return ariaLabel + tip;
    } else if (ariaLabel.isNotEmpty) {
      return ariaLabel.replaceAll(tip, '');
    }
    return '';
  }
}

// ---------------------------------------------------------------------------
// replay configurators
// ---------------------------------------------------------------------------

class _ReplayState {
  final List<Object?> creates = <Object?>[];
  final List<Object?> updates = <Object?>[];
  final List<Object?> contentSize = <Object?>[];
  final List<Object?> keySets = <Object?>[];
  final List<Object?> createKeys = <Object?>[];
  final List<Object?> lookups = <Object?>[];
  final List<Object?> localizeCalls = <Object?>[];
  final Map<String, Object?> contextKeys = <String, Object?>{};
  final Map<String, CodeEditorWidget> editors =
      <String, CodeEditorWidget>{};
}

_ReplayState _replayState = _ReplayState();

Object? _stable(Object? value) {
  if (value == null || value is num || value is String || value is bool) {
    return value;
  }
  if (value is List<Object?>) return value.map(_stable).toList();
  if (value is Map<String, Object?>) {
    final List<String> keys = value.keys.toList()..sort();
    final Map<String, Object?> out = <String, Object?>{};
    for (final String key in keys) {
      if (key.startsWith('_')) continue;
      final Object? item = value[key];
      if (item is Function) continue;
      out[key] = _stable(item);
    }
    return out;
  }
  if (value is Map) {
    return _stable(value.cast<String, Object?>());
  }
  return value;
}

List<Object?>? _pos(Object? value) {
  if (value is! Position) return null;
  return <Object?>[value.lineNumber, value.column];
}

Map<String, Object?> _snapshot(DiffEditorEditors instance, String label) {
  final Map<String, Object?> current = <String, Object?>{
    'label': label,
    'creates': _replayState.creates.map(_stable).toList(),
    'updates': _replayState.updates.map(_stable).toList(),
    'contentSize': _replayState.contentSize.map(_stable).toList(),
    'keySets': _replayState.keySets.map(_stable).toList(),
    'createKeys': _replayState.createKeys.map(_stable).toList(),
    'lookups': _replayState.lookups.map(_stable).toList(),
    'localizeCalls': _replayState.localizeCalls.map(_stable).toList(),
    'observables': <String, Object?>{
      'modifiedScrollTop': instance.modifiedScrollTop.get(),
      'modifiedScrollHeight': instance.modifiedScrollHeight.get(),
      'modifiedModel': instance.modifiedModel.get(),
      'modifiedSelections': instance.modifiedSelections
          .get()
          .map((Object? s) => _pos((s as _Selection).getPosition()))
          .toList(),
      'modifiedCursor': _pos(instance.modifiedCursor.get()),
      'originalCursor': _pos(instance.originalCursor.get()),
      'isOriginalFocused': instance.isOriginalFocused.get(),
      'isModifiedFocused': instance.isModifiedFocused.get(),
      'isFocused': instance.isFocused.get(),
    },
    'contextKeys': Map<String, Object?>.from(_replayState.contextKeys),
    'contentHeight': instance.getContentHeight(),
    'argOptionsNull': instance._argCodeEditorWidgetOptions == null,
  };
  _replayState.creates.clear();
  _replayState.updates.clear();
  _replayState.contentSize.clear();
  _replayState.keySets.clear();
  _replayState.createKeys.clear();
  _replayState.lookups.clear();
  _replayState.localizeCalls.clear();
  return current;
}

Map<String, Object?> _editorSpec(Map<String, dynamic> config, String side) {
  final Object? raw = config['editors'];
  if (raw is Map<String, dynamic>) {
    final Object? spec = raw[side];
    if (spec is Map<String, dynamic>) return spec;
  }
  return <String, Object?>{};
}

void _applyStep(
    Map<String, dynamic> step, DiffEditorOptions options, DiffEditorEditors instance) {
  if (step.containsKey('setEditorOptions')) {
    final Map<String, dynamic> spec =
        (step['setEditorOptions'] as Map).cast<String, dynamic>();
    final Map<String, Object?> next = <String, Object?>{
      ...options.editorOptions.get(),
      ...?(spec['value'] as Map<String, Object?>?),
    };
    (options.editorOptions as _Obs<Map<String, Object?>>).set(
        next, <String, Object?>{
      'changedOptions': spec['changedOptions'] ?? <String, Object?>{},
    });
  }
  if (step.containsKey('setRenderSideBySide')) {
    (options.renderSideBySide as _Obs<bool>)
        .set(step['setRenderSideBySide'] as bool);
  }
  if (step.containsKey('setDiffWordWrap')) {
    (options.diffWordWrap as _Obs<Object?>).set(step['setDiffWordWrap']);
  }
  if (step.containsKey('setDiffCodeLens')) {
    (options.diffCodeLens as _Obs<bool>).set(step['setDiffCodeLens'] as bool);
  }
  if (step.containsKey('setHideUnchangedRegions')) {
    (options.hideUnchangedRegions as _Obs<bool>)
        .set(step['setHideUnchangedRegions'] as bool);
  }
  if (step.containsKey('setOriginalEditable')) {
    (options.originalEditable as _Obs<bool>)
        .set(step['setOriginalEditable'] as bool);
  }
  if (step.containsKey('setAccessibilityVerbose')) {
    (options.accessibilityVerbose as _Obs<bool>)
        .set(step['setAccessibilityVerbose'] as bool);
  }
  if (step.containsKey('focus')) {
    final CodeEditorWidget editor =
        _replayState.editors[step['focus'] as String]!;
    editor.focused = true;
    editor.onDidFocusEditorWidget.fire();
  }
  if (step.containsKey('blur')) {
    final CodeEditorWidget editor =
        _replayState.editors[step['blur'] as String]!;
    editor.focused = false;
    editor.onDidBlurEditorWidget.fire();
  }
  final Object? scroll = step['setScroll'];
  if (scroll != null) {
    final Map<String, dynamic> spec = (scroll as Map).cast<String, dynamic>();
    final CodeEditorWidget editor =
        _replayState.editors[spec['side'] as String]!;
    if (spec.containsKey('scrollTop')) editor.scrollTop = spec['scrollTop'] as int;
    if (spec.containsKey('scrollHeight')) {
      editor.scrollHeight = spec['scrollHeight'] as int;
    }
    editor.onDidScrollChange.fire();
  }
  final Object? selections = step['setSelections'];
  if (selections != null) {
    final Map<String, dynamic> spec =
        (selections as Map).cast<String, dynamic>();
    final CodeEditorWidget editor =
        _replayState.editors[spec['side'] as String]!;
    editor.selections = spec['selections'] as List<Object?>;
    editor.onDidChangeCursorSelection.fire();
  }
  final Object? position = step['setPosition'];
  if (position != null) {
    final Map<String, dynamic> spec = (position as Map).cast<String, dynamic>();
    final CodeEditorWidget editor =
        _replayState.editors[spec['side'] as String]!;
    editor.position = List<int>.from((spec['position'] as List<Object?>).cast<int>());
    editor.onDidChangeCursorPosition.fire();
  }
  final Object? model = step['setModel'];
  if (model != null) {
    final Map<String, dynamic> spec = (model as Map).cast<String, dynamic>();
    final CodeEditorWidget editor =
        _replayState.editors[spec['side'] as String]!;
    editor.model = spec['model'];
    editor.onDidChangeModel.fire();
  }
  final Object? contentSize = step['contentSize'];
  if (contentSize != null) {
    final Map<String, dynamic> spec =
        (contentSize as Map).cast<String, dynamic>();
    final CodeEditorWidget editor =
        _replayState.editors[spec['side'] as String]!;
    if (spec.containsKey('contentHeight')) {
      editor.contentHeight = spec['contentHeight'] as int;
    }
    if (spec.containsKey('contentWidth')) {
      editor.contentWidth = spec['contentWidth'] as int;
    }
    editor.onDidContentSizeChange.fire(<String, Object?>{
      'contentHeightChanged': spec['contentHeightChanged'] == true,
      'contentWidthChanged': spec['contentWidthChanged'] == true,
    });
  }
}

Map<String, Object?> replayScenario(
    String category, Map<String, dynamic> config) {
  _resetReactivity();
  _replayState = _ReplayState();
  switch (category) {
    case 'meta':
      return <String, Object?>{
        'exports': <Object?>['DiffEditorEditors'],
      };
    case 'scenario':
      return _runScenario(config);
    default:
      throw StateError('unknown category $category');
  }
}

Map<String, Object?> _runScenario(Map<String, dynamic> config) {
  final DiffEditorOptions options = DiffEditorOptions.fromReplay(config);
  final Object? widgetOptions = config['widgetOptions'];
  final Map<String, Object?> argWidgetOptions =
      widgetOptions is Map<String, Object?>
          ? widgetOptions
          : (widgetOptions as Map?)?.cast<String, Object?>() ??
              <String, Object?>{};

  CodeEditorWidget createInnerEditor(Object? instantiationService,
      Object container, Map<String, Object?> editorOptions,
      Map<String, Object?> editorWidgetOptions) {
    final String side =
        container == 'originalElement' ? 'original' : 'modified';
    _replayState.creates.add(<Object?>[
      side,
      container,
      _stable(editorOptions),
      _stable(editorWidgetOptions),
    ]);
    return CodeEditorWidget(side, _editorSpec(config, side));
  }

  final DiffEditorEditors instance = DiffEditorEditors(
    'originalElement',
    'modifiedElement',
    options,
    argWidgetOptions,
    createInnerEditor,
    ContextKeyService(),
    <String, Object?>{'label': 'instantiationService'},
    KeybindingService(
        config.containsKey('keybindingAriaLabel') ? config['keybindingAriaLabel'] : 'Alt+F1'),
  );
  instance.onDidContentSizeChange((Object? e) =>
      _replayState.contentSize.add(_stable(e)));

  final List<Object?> snapshots = <Object?>[_snapshot(instance, 'init')];
  for (final Object? rawStep in config['steps'] as List<Object?>? ?? <Object?>[]) {
    final Map<String, dynamic> step = (rawStep as Map).cast<String, dynamic>();
    _applyStep(step, options, instance);
    snapshots.add(_snapshot(instance, step['label'] as String));
  }

  final int registrations = instance._store.items.length;
  instance.dispose();
  return <String, Object?>{
    'snapshots': snapshots,
    'registrations': registrations,
    'disposed': instance._store.items.isEmpty,
  };
}
