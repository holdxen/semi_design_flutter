import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/color.dart' show Color;
import 'package:semi_design_flutter/src/monaco/base/common/event.dart'
    show EmitterOptions;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/code_editor/code_editor_contributions.dart'
    show IEditorContributionDescriptionForCodeEditor;
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/code_editor/code_editor_widget.dart'
    show
        BooleanEventEmitter,
        CodeEditorWidget,
        ICodeEditorWidgetOptions,
        codeEditorWidgetThemingRegistration,
        configureCodeEditorWidgetApplyFontInfoForReplay,
        configureCodeEditorWidgetContributionsAfterModelAttachedForReplay,
        configureCodeEditorWidgetContributionsBeforeInteractionForReplay,
        configureCodeEditorWidgetContributionsGetForReplay,
        configureCodeEditorWidgetContributionsInitializerForReplay,
        configureCodeEditorWidgetContributionsRestoreForReplay,
        configureCodeEditorWidgetContributionsSaveForReplay,
        configureCodeEditorWidgetCreateChildForReplay,
        configureCodeEditorWidgetCreateScopedForReplay,
        configureCodeEditorWidgetCursorColumnsForReplay,
        configureCodeEditorWidgetDragAndDropObserverForReplay,
        configureCodeEditorWidgetDynamicDecorationOptionsForReplay,
        configureCodeEditorWidgetEditorIdForReplay,
        configureCodeEditorWidgetExecuteCommandForReplay,
        configureCodeEditorWidgetExtensionsRegistryForReplay,
        configureCodeEditorWidgetGetWindowForReplay,
        configureCodeEditorWidgetHashForReplay,
        configureCodeEditorWidgetInternalActionForReplay,
        configureCodeEditorWidgetInvokeFunctionForReplay,
        configureCodeEditorWidgetLineBreaksForReplay,
        configureCodeEditorWidgetNotificationTextForReplay,
        configureCodeEditorWidgetPromptForReplay,
        configureCodeEditorWidgetScheduleAtNextFrameForReplay,
        configureCodeEditorWidgetUnexpectedErrorForReplay,
        configureCodeEditorWidgetViewForReplay,
        configureCodeEditorWidgetViewInputForReplay,
        configureCodeEditorWidgetViewModelForReplay,
        configureCodeEditorWidgetWarnForReplay,
        configureCodeEditorWidgetWordAtPositionForReplay,
        configureCodeEditorWidgetConfigurationForReplay;
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show IPosition, Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show IRange, Range;
import 'package:semi_design_flutter/src/monaco/editor/common/core/selection.dart'
    show ISelection, Selection;
import 'package:semi_design_flutter/src/monaco/platform/contextkey/common/contextkey.dart'
    show IContextKey, IContextKeyServiceType;
import 'package:semi_design_flutter/src/monaco/platform/environment/common/environment.dart'
    show IEnvironmentServiceType;
import 'package:semi_design_flutter/src/monaco/platform/instantiation/common/instantiation.dart'
    show IInstantiationServiceType;
import 'package:semi_design_flutter/src/monaco/platform/registry/common/platform.dart'
    show Registry;
import 'package:semi_design_flutter/src/monaco/platform/theme/common/theme_service.dart'
    show
        IColorTheme,
        ICssStyleCollector,
        IThemingRegistry,
        ThemeServiceExtensions;

final Map<String, dynamic> _truth =
    jsonDecode(File('tool/ts2dart/batch349_truth.json').readAsStringSync())
        as Map<String, dynamic>;

List<Object?> _truthList(Object? value) => (value as List).cast<Object?>();
Map<String, dynamic> _truthMap(Object? value) =>
    (value as Map).cast<String, dynamic>();

class _Overflow {
  const _Overflow(this.label);
  final String label;
}

class _MenuId {
  const _MenuId(this.label);
  final String label;
}

class _Window {
  const _Window(this.label);
  final String label;
}

class _Uri {
  const _Uri(this.scheme);
  final String scheme;

  @override
  String toString() => 'file:///modelA';
}

class _Ruler {
  const _Ruler(this.label);
  final String label;
}

class _Accessor {
  const _Accessor();
}

class _VoidDisposable implements IDisposable {
  const _VoidDisposable();
  @override
  void dispose() {}
}

class _Disposable implements IDisposable {
  _Disposable(this.h, this.label);

  final _Harness h;
  final String label;
  bool disposed = false;

  @override
  void dispose() {
    if (disposed) return;
    disposed = true;
    h.add(<Object?>['dispose', label]);
  }
}

class _ContextKey<T> implements IContextKey<T> {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _ContextKeyService implements IContextKeyServiceType, IDisposable {
  _ContextKeyService(this.h);

  final _Harness h;

  @override
  void bufferChangeEvents(void Function() callback) => callback();

  @override
  IContextKey<T> createKey<T>(String key, T? defaultValue) {
    h.add(<Object?>['createKey', key]);
    return _ContextKey<T>();
  }

  @override
  void dispose() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Options {
  _Options(this.h);

  final _Harness h;

  static const Map<int, Object?> _values = <int, Object?>{
    61: 14,
    106: false,
    43: <String, Object?>{'enabled': true},
    114: 'on',
    59: 'fontInfo',
    70: false,
    28: false,
    168: false,
    90: 8,
    169: <String, Object?>{
      'glyphMarginWidth': 20,
      'lineNumbersWidth': 30,
      'decorationsWidth': 0,
    },
    151: ', .',
    150: null,
  };

  Object? get(int id) => _values[id];
}

class _ConfigChange {
  _ConfigChange(this.id, this.changed);

  final int id;
  final Set<int> changed;

  bool hasChanged(int id) => changed.contains(id);
}

class _Config implements IDisposable {
  _Config(this.h) : options = _Options(h);

  final _Harness h;
  final bool isSimpleWidget = false;
  final Object contextMenuId = const _MenuId('EditorContext');
  final _Options options;
  final List<void Function(Object)> _listeners = <void Function(Object)>[];

  IDisposable onDidChange(void Function(Object) listener) {
    _listeners.add(listener);
    return const _VoidDisposable();
  }

  void fireChange(_ConfigChange change) {
    for (final void Function(Object) listener in _listeners.toList()) {
      listener(change);
    }
  }

  Map<String, Object?> getRawOptions() =>
      <String, Object?>{'fontSize': 14, 'readOnly': false};

  void updateOptions(Map<String, Object?> options) => h.add(<Object?>[
        'updateOptions',
        jsonEncode(options),
      ]);

  void observeContainer(Object? dimension) => h.add(<Object?>[
        'observeContainer',
        dimension is _MenuId ? dimension.label : 'dimension',
      ]);

  void setReservedHeight(int height) =>
      h.add(<Object?>['setReservedHeight', height]);

  void setIsDominatedByLongLines(bool value) =>
      h.add(<Object?>['setDominated', value]);

  void setModelLineCount(int count) => h.add(<Object?>['setLineCount', count]);

  void dispose() {}
}

class _Style {
  _Style(this.h);
  final _Harness h;

  void setProperty(String name, String value) =>
      h.add(<Object?>['styleSet', name, value]);
}

class _DomNode {
  _DomNode(this.h, this.label) : style = _Style(h);

  final _Harness h;
  final String label;
  final _Style style;

  void setAttribute(String name, String value) {
    if (name == 'data-uri') {
      h.add(<Object?>['setDataUri', value]);
    } else {
      h.add(<Object?>['setAttribute', name, value]);
    }
  }

  void removeAttribute(String name) => h.add(<Object?>['removeAttribute', name]);

  bool contains(Object node) => false;

  void appendChild(Object node) =>
      h.add(<Object?>['appendChild', (node as dynamic).label]);

  void prepend(Object node) =>
      h.add(<Object?>['prepend', (node as dynamic).label]);

  void remove() {}
}

class _ViewModelDom {
  _ViewModelDom(this.h) : domNode = _ViewDom(h);

  final _Harness h;
  final _ViewDom domNode;
}

class _ViewDom {
  _ViewDom(this.h);

  final _Harness h;
  final String label = 'viewDom';

  void setAttribute(String name, String value) =>
      h.add(<Object?>['setDataUri', value]);

  void remove() {}
}

class _ViewLayout {
  _ViewLayout(this.h);

  final _Harness h;

  List<Object?> getWhitespaces() => <Object?>[];
  int getContentWidth() => 100;
  int getScrollWidth() => 200;
  int getCurrentScrollLeft() => 5;
  int getContentHeight() => 300;
  int getScrollHeight() => 400;
  int getCurrentScrollTop() => 7;

  void setScrollPosition(Object position, int scrollType) =>
      h.add(<Object?>['setScrollPosition', jsonEncode(position), scrollType]);

  bool hasPendingScrollAnimation() => false;

  int getVerticalOffsetForLineNumber(Object lineNumber, bool includeViewZones) =>
      10;
  int getVerticalOffsetAfterLineNumber(
          Object lineNumber, bool includeViewZones) =>
      20;
  int getLineHeightForLineNumber(Object lineNumber) => 19;
}

class _CoordinatesConverter {
  Object convertModelPositionToViewPosition(Object position) => position;
  Object convertModelRangeToViewRange(Object range) => range;
  bool modelPositionIsVisible(Object position) => true;
}

class _HarnessSelection extends Selection {
  _HarnessSelection() : super(2, 1, 2, 3);

  @override
  Position getStartPosition() => Position(2, 3);
}

class _ViewModel {
  _ViewModel(this.h)
      : viewLayout = _ViewLayout(h),
        coordinatesConverter = _CoordinatesConverter();

  final _Harness h;
  final _ViewLayout viewLayout;
  final _CoordinatesConverter coordinatesConverter;

  IDisposable onEvent(void Function(Object) listener) {
    h.add(<Object?>['viewModel.onEvent']);
    return _Disposable(h, 'viewModelEvent');
  }

  List<Range> getVisibleRanges() {
    h.add(<Object?>['getVisibleRanges']);
    return <Range>[];
  }

  List<Range> getVisibleRangesPlusViewportAboveBelow() => <Range>[];

  Position getPosition() {
    h.add(<Object?>['viewModel.getPosition']);
    return Position(2, 3);
  }

  Selection getSelection() => _HarnessSelection();

  List<Selection> getSelections() => <Selection>[getSelection()];

  void setSelections(Object source, List<Object?> selections,
      [Object? reason]) {
    h.add(<Object?>[
      'setSelections',
      source,
      selections.map(_selectionArray).toList(),
      reason,
    ]);
  }

  void setHiddenAreas(List<IRange> ranges, Object? source, bool? force) =>
      h.add(<Object?>['setHiddenAreas', ranges.length]);

  void revealRange(Object source, bool revealHorizontal, Object viewRange,
          int verticalType, int scrollType) =>
      h.add(<Object?>[
        'revealRange',
        source,
        revealHorizontal,
        _rangeArray(viewRange),
        verticalType,
        scrollType,
      ]);

  void revealAllCursors(Object source, bool revealHorizontal, bool? minimal) =>
      h.add(<Object?>[
        'revealAllCursors',
        source,
        revealHorizontal,
        minimal,
      ]);

  List<Object?> saveCursorState() {
    h.add(<Object?>['saveCursorState']);
    return <Object?>[<String, Object?>{'sel': 1}];
  }

  Map<String, Object?> saveState() {
    h.add(<Object?>['saveState']);
    return <String, Object?>{'scrollTop': 7};
  }

  void restoreCursorState(List<Object?> states) =>
      h.add(<Object?>['restoreCursorState', states.length]);

  Object reduceRestoreState(Object? state) => <String, Object?>{'reduced': true};

  void batchEvents(void Function() callback) {
    h.add(<Object?>['batchEvents']);
    callback();
  }

  bool executeEdits(Object? source, List<Object?> edits,
      dynamic cursorStateComputer, Object reason) {
    h.add(<Object?>[
      'executeEdits',
      _compact(source),
      edits.length,
      jsonEncode(cursorStateComputer()),
      reason is _EditSource ? 'test' : 'unknown',
    ]);
    return true;
  }

  void executeCommand(Object command, Object? source) =>
      h.add(<Object?>['executeCommand', source]);

  void executeCommands(List<Object?> commands, Object? source) =>
      h.add(<Object?>['executeCommands', commands.length, source]);

  void startComposition() => h.add(<Object?>['startComposition']);

  void endComposition(Object? source) =>
      h.add(<Object?>['endComposition', source]);

  void type(String text, Object? source) =>
      h.add(<Object?>['type', text, source]);

  void compositionType(String text, int prev, int next, int delta,
          Object? source) =>
      h.add(<Object?>['compositionType', text, prev, next, delta, source]);

  void paste(String text, bool newLine, Object? multi, Object? source,
          bool isBlock) =>
      h.add(<Object?>['paste', text, newLine, isBlock]);

  void cut(Object? source) => h.add(<Object?>['cut', source]);

  String getFontSizeAtPosition(IPosition position) => '12px';

  void visibleLinesStabilized() =>
      h.add(<Object?>['visibleLinesStabilized']);

  void dispose() => h.add(<Object?>['viewModel.dispose']);
}

class _View {
  _View(this.h, this.id) : domNode = _ViewModelDom(h);

  final _Harness h;
  final String id;
  final _ViewModelDom domNode;

  void render(bool force, bool redraw) =>
      h.add(<Object?>['view.render', force, redraw]);

  void restoreState(Object state) =>
      h.add(<Object?>['view.restoreState', jsonEncode(state)]);

  void dispose() => h.add(<Object?>['view.dispose']);

  void addContentWidget(Object widget) =>
      h.add(<Object?>['view.addContentWidget']);
  void layoutContentWidget(Object widget) =>
      h.add(<Object?>['view.layoutContentWidget']);
  void removeContentWidget(Object widget) =>
      h.add(<Object?>['view.removeContentWidget']);
  void addOverlayWidget(Object widget) =>
      h.add(<Object?>['view.addOverlayWidget']);
  void layoutOverlayWidget(Object widget) =>
      h.add(<Object?>['view.layoutOverlayWidget']);
  void removeOverlayWidget(Object widget) =>
      h.add(<Object?>['view.removeOverlayWidget']);
  void addGlyphMarginWidget(Object widget) =>
      h.add(<Object?>['view.addGlyphMarginWidget']);
  void layoutGlyphMarginWidget(Object widget) =>
      h.add(<Object?>['view.layoutGlyphMarginWidget']);
  void removeGlyphMarginWidget(Object widget) =>
      h.add(<Object?>['view.removeGlyphMarginWidget']);

  IDisposable onWillCopy(void Function(Object) listener) {
    h.add(<Object?>['view.onWillCopy']);
    return _Disposable(h, 'viewWillCopy');
  }
  IDisposable onWillCut(void Function(Object) listener) {
    h.add(<Object?>['view.onWillCut']);
    return _Disposable(h, 'viewWillCut');
  }
  IDisposable onWillPaste(void Function(Object) listener) {
    h.add(<Object?>['view.onWillPaste']);
    return _Disposable(h, 'viewWillPaste');
  }

  Object getTargetAtClientPoint(int x, int y) =>
      <Object?, Object?>{'position': Position(1, 2)};
  int getOffsetForColumn(int line, int column) => 3;
  int getLineWidth(int line) => 4;

  void resetLineWidthCaches() => h.add(<Object?>['resetLineWidthCaches']);
  void setAriaOptions(Object options) => h.add(<Object?>['setAriaOptions']);
  void refreshFocusState() => h.add(<Object?>['refreshFocusState']);
  void focus() => h.add(<Object?>['view.focus']);
  bool isFocused() {
    h.add(<Object?>['view.isFocused']);
    return h.focused;
  }

  bool isWidgetFocused() {
    h.add(<Object?>['view.isWidgetFocused']);
    return h.widgetFocused;
  }

  Object createOverviewRuler(String css) {
    h.add(<Object?>['createOverviewRuler', css]);
    return const _Ruler('ruler');
  }

  void change(void Function(Object) callback) {
    h.add(<Object?>['changeViewZones']);
    callback(<Object, Object>{});
  }

  void delegateVerticalScrollbarPointerDown(Object event) =>
      h.add(<Object?>['delegateVerticalScrollbarPointerDown']);
  void delegateScrollFromMouseWheelEvent(Object event) =>
      h.add(<Object?>['delegateScrollFromMouseWheelEvent']);
  void writeScreenReaderContent(String reason) =>
      h.add(<Object?>['writeScreenReaderContent', reason]);
}

class _DecorationAccessor {
  _DecorationAccessor(this.h);

  final _Harness h;

  List<String> deltaDecorations(List<Object?> old, List<Object?> neu) {
    h.add(<Object?>['deltaDecorations', old.length, neu.length]);
    return List<String>.generate(
      neu.length,
      (int i) => 'dec${i + 1}',
      growable: false,
    );
  }
}

class _EditSource {
  const _EditSource(this.metadata);

  final Map<String, Object?> metadata;

  String getType() => '${metadata['source']}';
}

class _Model {
  _Model(this.h, this.label) : uri = const _Uri('file');

  final _Harness h;
  final String label;
  final _Uri uri;

  String getLanguageId() => 'dart';
  bool isDominatedByLongLines() => false;
  int getLineCount() => 10;

  IDisposable onBeforeAttached() {
    h.add(<Object?>['model.onBeforeAttached', label]);
    return const _VoidDisposable();
  }

  void onBeforeDetached(Object view) =>
      h.add(<Object?>['model.onBeforeDetached', label]);

  IDisposable onWillDispose(void Function() listener) {
    h.add(<Object?>['model.onWillDispose']);
    return _Disposable(h, 'modelWillDispose');
  }

  String getValue(int eol, bool preserveBOM) => 'text';
  void setValue(String value) => h.add(<Object?>['model.setValue', value]);

  Object validatePosition(Object position) => position;
  Object validateRange(Object range) => range;

  Map<String, Object?> getOptions() => <String, Object?>{'tabSize': 4};
  String getLineContent(int lineNumber) => 'abc';

  void pushStackElement() => h.add(<Object?>['pushUndoStop']);
  void popStackElement() => h.add(<Object?>['popUndoStop']);
  bool canUndo() => true;
  bool canRedo() => false;

  Object? changeDecorations(Object? Function(Object?) callback,
          [int ownerId = 0]) =>
      callback(_DecorationAccessor(h));

  List<Object?> getLineDecorations(int line, int owner, bool validate,
          bool filterFont) {
    h.add(<Object?>['getLineDecorations', line, owner]);
    return <Object?>[<String, Object?>{'id': 'd1'}];
  }

  List<Object?> getDecorationsInRange(IRange range, int owner, bool validate,
          bool filterFont) {
    h.add(<Object?>['getDecorationsInRange', range.startLineNumber, owner]);
    return <Object?>[<String, Object?>{'id': 'd2'}];
  }

  List<String> deltaDecorations(List<String> old, List<Object?> neu,
          int owner) =>
      _DecorationAccessor(h).deltaDecorations(old, neu);

  Object getDecorationRange(String id) =>
      Range(1, 2, 3, 4);

  void removeAllDecorationsWithOwnerId(int id) =>
      h.add(<Object?>['removeAllDecorations', id]);
}

class _ChildService implements IDisposable, IInstantiationServiceType {
  _ChildService(this.h);

  final _Harness h;

  Object invokeFunctionForReplay(Object Function(Object) fn) {
    h.add(<Object?>['invokeFunction']);
    return fn(const _Accessor());
  }

  @override
  void dispose() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _RootInstantiationService {
  const _RootInstantiationService();
}

class _CodeEditorService {
  _CodeEditorService(this.h);

  final _Harness h;

  void willCreateCodeEditor() => h.add(<Object?>['willCreateCodeEditor']);
  void addCodeEditor(Object editor) => h.add(<Object?>['addCodeEditor']);
  void removeCodeEditor(Object editor) => h.add(<Object?>['removeCodeEditor']);

  void registerDecorationType(String description, String key, Object options,
          Object parentTypeKey, Object editor) =>
      h.add(<Object?>['registerDecorationType', key]);

  void removeDecorationType(String key) =>
      h.add(<Object?>['removeDecorationType', key]);

  Object resolveDecorationOptions(String key, bool writable) =>
      <String, Object?>{'key': key, 'writable': writable};
}

class _CommandService {
  _CommandService(this.h);
  final _Harness h;

  void executeCommand(String id, [Object? payload]) =>
      h.add(<Object?>['executeCommandService', id]);
}

class _ThemeService {
  _ThemeService(this.h);
  final _Harness h;

  Object getColorTheme() {
    h.add(<Object?>['getColorTheme']);
    return Object();
  }
}

class _NotificationService {
  _NotificationService(this.h);
  final _Harness h;

  void prompt(int severity, Object message, List<Object?> actions) =>
      h.add(<Object?>[
        'prompt',
        severity,
        actions.map((Object? a) => (a as dynamic).label).toList(),
      ]);
}

class _LanguageFeature {
  IDisposable onDidChange(void Function(Object) listener) =>
      const _VoidDisposable();
  bool has(Object model) => false;
  List<Object?> all(Object model) => <Object?>[];
}

class _LanguageFeatures {
  _LanguageFeatures() {
    for (final String name in <String>[
      'completionProvider',
      'codeActionProvider',
      'codeLensProvider',
      'definitionProvider',
      'declarationProvider',
      'implementationProvider',
      'typeDefinitionProvider',
      'hoverProvider',
      'documentHighlightProvider',
      'documentSymbolProvider',
      'referenceProvider',
      'renameProvider',
      'documentFormattingEditProvider',
      'documentRangeFormattingEditProvider',
      'signatureHelpProvider',
      'inlayHintsProvider',
    ]) {
      _features[name] = _LanguageFeature();
    }
  }

  final Map<String, _LanguageFeature> _features =
      <String, _LanguageFeature>{};

  dynamic noSuchMethod(Invocation invocation) {
    final symbol = invocation.memberName.toString();
    final String name = symbol.replaceAll(RegExp(r'^Symbol\("|"\)$'), '');
    return _features[name];
  }
}

class _Action {
  _Action(this.h, this.id, this._run) {
    h.add(<Object?>['internalAction', id]);
  }

  final _Harness h;
  final String id;
  final Object Function(Object? args) _run;

  bool isSupported() => true;

  Future<void> run(Object? args) {
    h.add(<Object?>['action.run', id]);
    _run(args);
    return Future<void>.value();
  }
}

class _EditorAction {
  const _EditorAction(this.id, this.label, this.alias);

  final String id;
  final String label;
  final String alias;
  final Object? metadata = null;
  final Object? precondition = null;

  Object runEditorCommand(Object accessor, Object editor, Object? args) =>
      const _VoidDisposable();
}

class _EditorCommand {
  const _EditorCommand(this.id);

  final String id;

  Object runEditorCommand(Object accessor, Object editor, Object? args) =>
      const _VoidDisposable();
}

class _Extensions {
  _Extensions(this.h, this.actions, this.commands);

  final _Harness h;
  final List<Object?> actions;
  final Map<String, Object?> commands;

  List<Object?> getEditorContributions() {
    h.add(<Object?>['getEditorContributions']);
    return <Object?>[];
  }

  List<Object> getEditorActions() {
    h.add(<Object?>['getEditorActions']);
    return actions.cast<Object>();
  }

  Object? getEditorCommand(String id) {
    h.add(<Object?>['getEditorCommand', id]);
    return commands[id];
  }
}

class _CursorColumns {
  const _CursorColumns();

  int visibleColumnFromColumn(String line, int column, int tabSize) =>
      column + tabSize;
  int toStatusbarColumn(String line, int column, int tabSize) =>
      column + tabSize;
}

class _WidgetOptions implements ICodeEditorWidgetOptions {
  const _WidgetOptions({
    Object? telemetryData,
    List<Object?> actions = const <Object?>[],
  })  : _telemetryData = telemetryData,
        _actions = actions;

  @override
  bool? get isSimpleWidget => false;

  @override
  List<IEditorContributionDescriptionForCodeEditor>? get contributions =>
      const <IEditorContributionDescriptionForCodeEditor>[];

  @override
  Object? get telemetryData => _telemetryData;

  final Object? _telemetryData;

  @override
  Object get contextMenuId => const _MenuId('EditorContext');

  @override
  Map<String, Object?>? get contextKeyValues => null;

  List<Object?> get actions => _actions;
  final List<Object?> _actions;
}

class _Harness {
  _Harness({
    List<Object?> actions = const <Object?>[],
    Map<String, Object?> commands = const <String, Object?>{},
    Object? telemetryData,
  }) {
    final _Harness self = this;
    int counter = 0;
    configureCodeEditorWidgetEditorIdForReplay(() => ++counter);
    configureCodeEditorWidgetGetWindowForReplay((Object? element) => window);
    configureCodeEditorWidgetScheduleAtNextFrameForReplay(
      (Object window, void Function(Object) callback, [int? priority]) =>
          const _VoidDisposable(),
    );
    configureCodeEditorWidgetConfigurationForReplay(
      (bool simple, Object menuId, Map<String, Object?> options,
              Object accessibility) {
        self.add(<Object?>[
          'createConfiguration',
          simple,
          (menuId as _MenuId).label,
          (options.keys.toList()..sort()).join(','),
        ]);
        return self.config;
      },
    );
    configureCodeEditorWidgetCreateScopedForReplay(
      (Object service, Object element) => self.contextKeyService,
    );
    configureCodeEditorWidgetCreateChildForReplay(
      (Object service, Object scoped) {
        self.add(<Object?>['createChild']);
        return self.childService;
      },
    );
    configureCodeEditorWidgetInvokeFunctionForReplay(
      (Object service, Function fn) =>
          self.childService.invokeFunctionForReplay(fn as Object Function(Object)),
    );
    configureCodeEditorWidgetExecuteCommandForReplay(
      (Object service, Object id, [Object? payload]) =>
          (service as dynamic).executeCommand(id, payload),
    );
    configureCodeEditorWidgetDragAndDropObserverForReplay(
      (Object element, Map<String, Object?> handlers) {
        self.add(<Object?>['dragObserver']);
        return const _VoidDisposable();
      },
    );
    configureCodeEditorWidgetViewModelForReplay(
      (int id, Object configuration, Object model, Object domFactory,
              Object monoFactory, Object schedule, Object languageConfiguration,
              Object theme, Object attachedView, Map<String, Object?> options) {
        self.add(<Object?>['createViewModel', id]);
        self.viewModel = _ViewModel(self);
        return self.viewModel!;
      },
    );
    configureCodeEditorWidgetViewForReplay(
      (Object domElement, String id, Object commandDelegate,
              Object configuration, Object colorTheme, Object viewModel,
              Object viewUserInputEvents, Object? overflowWidgetsDomNode,
              Object instantiationService, Object userInteractionService) {
        self.add(<Object?>['createView', id]);
        return <Object?>[_View(self, id), true];
      },
    );
    configureCodeEditorWidgetPromptForReplay(
      (Object service, int severity, Object message, List<Object?> actions) =>
          self.add(<Object?>[
        'prompt',
        severity,
        actions.map((Object? a) => (a as dynamic).label).toList(),
      ]),
    );
    configureCodeEditorWidgetWarnForReplay(
      (String message) => self.warns.add(<Object?>[message]),
    );
    configureCodeEditorWidgetUnexpectedErrorForReplay((Object error) {
      self.errors.add(
        error is StateError ? error.message : error.toString(),
      );
    });
    configureCodeEditorWidgetWordAtPositionForReplay(
      (Object position, Object separators, Object? locales) =>
          <String, Object?>{'word': 'abc', 'startColumn': 1, 'endColumn': 3},
    );
    configureCodeEditorWidgetExtensionsRegistryForReplay(() => self.extensions);
    configureCodeEditorWidgetContributionsInitializerForReplay(
      (Object contributions, Object editor, List<dynamic> list,
              Object instantiationService) =>
          self.add(<Object?>['contribInit', list.length]),
    );
    configureCodeEditorWidgetInternalActionForReplay(
      (Object action, Function run) => _Action(
        self,
        (action as dynamic).id as String,
        run as Object Function(Object?),
      ),
    );
    configureCodeEditorWidgetContributionsBeforeInteractionForReplay(
      () => self.add(<Object?>['contribBeforeInteraction']),
    );
    configureCodeEditorWidgetContributionsSaveForReplay(() {
      self.add(<Object?>['contribSave']);
      return <String, Object?>{'c': 'v'};
    });
    configureCodeEditorWidgetContributionsRestoreForReplay((Object state) =>
        self.add(<Object?>['contribRestore', jsonEncode(state)]));
    configureCodeEditorWidgetContributionsAfterModelAttachedForReplay(() {
      self.add(<Object?>['contribAfterModelAttached']);
      return _Disposable(self, 'contribAttached');
    });
    configureCodeEditorWidgetContributionsGetForReplay((String id) {
      self.add(<Object?>['contribGet', id]);
      return null;
    });
    configureCodeEditorWidgetCursorColumnsForReplay(const _CursorColumns());
    configureCodeEditorWidgetApplyFontInfoForReplay(
      (Object target, Object fontInfo) =>
          self.add(<Object?>['applyFontInfo', fontInfo]),
    );
    configureCodeEditorWidgetNotificationTextForReplay(
      format: (String template, List<Object?> args) {
        String result = template;
        for (int i = 0; i < args.length; i++) {
          result = result.replaceAll('{$i}', '${args[i]}');
        }
        return result;
      },
      link: (String label, String href) => '[$label]($href)',
    );
    configureCodeEditorWidgetLineBreaksForReplay(
      dom: (Object window) {
        self.add(<Object?>['domLineBreaks']);
        return const _VoidDisposable();
      },
      monospace: (Object options) {
        self.add(<Object?>['monospaceLineBreaks']);
        return const _VoidDisposable();
      },
    );
    configureCodeEditorWidgetViewInputForReplay(
      viewUserInputEvents: (Object converter) {
        self.add(<Object?>['viewUserInputEvents']);
        return Object();
      },
      commandDelegate: (Object editor) => Object(),
    );
    configureCodeEditorWidgetDynamicDecorationOptionsForReplay(
      (Object options) => options,
    );
    configureCodeEditorWidgetHashForReplay((Object value) => 1234);

    domElement = _DomNode(self, 'dom');
    config = _Config(self);
    contextKeyService = _ContextKeyService(self);
    childService = _ChildService(self);
    codeEditorService = _CodeEditorService(self);
    commandService = _CommandService(self);
    themeService = _ThemeService(self);
    notificationService = _NotificationService(self);
    model = _Model(self, 'modelA');
    extensions = _Extensions(self, actions, commands);

    editor = CodeEditorWidget(
      domElement,
      <String, Object?>{'overflowWidgetsDomNode': const _Overflow('overflow')},
      _WidgetOptions(telemetryData: telemetryData, actions: actions),
      instantiationService: const _RootInstantiationService(),
      codeEditorService: codeEditorService,
      commandService: commandService,
      contextKeyService: contextKeyService,
      themeService: themeService,
      notificationService: notificationService,
      accessibilityService: Object(),
      languageConfigurationService: Object(),
      languageFeaturesService: _LanguageFeatures(),
      userInteractionService: Object(),
    );
  }

  final _Window window = const _Window('window');
  final List<Object?> calls = <Object?>[];
  final List<String> errors = <String>[];
  final List<Object?> warns = <Object?>[];

  late final _DomNode domElement;
  late final _Config config;
  late final _ContextKeyService contextKeyService;
  late final _ChildService childService;
  late final _CodeEditorService codeEditorService;
  late final _CommandService commandService;
  late final _ThemeService themeService;
  late final _NotificationService notificationService;
  late final _Model model;
  late final _Extensions extensions;
  late final CodeEditorWidget editor;
  _ViewModel? viewModel;

  bool focused = false;
  bool widgetFocused = false;

  void add(List<Object?> call) => calls.add(call);
  List<Object?> snapshot() => calls.toList();
}

Object? _compact(Object? value) {
  if (value == null ||
      value is String ||
      value is num ||
      value is bool) {
    return value;
  }
  if (value is Map) {
    return value.map<String, Object?>(
      (Object? key, Object? v) => MapEntry<String, Object?>(
        key.toString(),
        _compact(v),
      ),
    );
  }
  if (value is List) {
    return value.map(_compact).toList();
  }
  if (value is Range) {
    return <String, Object?>{
      'startLineNumber': value.startLineNumber,
      'startColumn': value.startColumn,
      'endLineNumber': value.endLineNumber,
      'endColumn': value.endColumn,
    };
  }
  if (value is Position) {
    return <String, Object?>{
      'lineNumber': value.lineNumber,
      'column': value.column,
    };
  }
  if (value is Selection) {
    return <String, Object?>{
      'selectionStartLineNumber': value.selectionStartLineNumber,
      'selectionStartColumn': value.selectionStartColumn,
      'positionLineNumber': value.positionLineNumber,
      'positionColumn': value.positionColumn,
    };
  }
  if (value is _Uri) {
    return <String, Object?>{'scheme': value.scheme};
  }
  if (value is _ConfigChange) {
    return <String, Object?>{'id': value.id};
  }
  if (value is _EditSource) {
    return <String, Object?>{'metadata': _compact(value.metadata)};
  }
  return value.toString();
}

List<Object?> _rangeArray(Object value) {
  final dynamic r = value;
  if (value is Map) {
    return <Object?>[
      r['startLineNumber'],
      r['startColumn'],
      r['endLineNumber'],
      r['endColumn'],
    ];
  }
  return <Object?>[
    r.startLineNumber,
    r.startColumn,
    r.endLineNumber,
    r.endColumn,
  ];
}

List<Object?> _selectionArray(Object? value) {
  final dynamic s = value;
  if (value is Map) {
    return <Object?>[
      s['selectionStartLineNumber'],
      s['selectionStartColumn'],
      s['positionLineNumber'],
      s['positionColumn'],
    ];
  }
  return <Object?>[
    s.selectionStartLineNumber,
    s.selectionStartColumn,
    s.positionLineNumber,
    s.positionColumn,
  ];
}

void _listen(_Harness h, List<String> names) {
  for (final String name in names) {
    switch (name) {
      case 'onWillChangeModel':
        h.editor.onWillChangeModel((Object? e) {
          final Map<dynamic, dynamic> map = e as Map<dynamic, dynamic>;
          h.add(<Object?>[
            'event.$name',
            <Object?>[
              _compact(map['oldModelUrl']),
              _compact(map['newModelUrl']),
            ],
          ]);
        });
        break;
      case 'onDidChangeModel':
        h.editor.onDidChangeModel((Object? e) {
          final Map<dynamic, dynamic> map = e as Map<dynamic, dynamic>;
          h.add(<Object?>[
            'event.$name',
            <Object?>[
              _compact(map['oldModelUrl']),
              _compact(map['newModelUrl']),
            ],
          ]);
        });
        break;
      case 'onWillTriggerEditorOperationEvent':
        h.editor.onWillTriggerEditorOperationEvent((Object? e) =>
            h.add(<Object?>['event.$name', _compact(e)]));
        break;
      case 'onDidChangeConfiguration':
        h.editor.onDidChangeConfiguration(
            (Object? e) => h.add(<Object?>['event.$name', _compact(e)]));
        break;
      case 'onDidLayoutChange':
        h.editor.onDidLayoutChange(
            (Object? e) => h.add(<Object?>['event.$name', _compact(e)]));
        break;
      case 'onWillType':
        h.editor.onWillType(
            (String e) => h.add(<Object?>['event.$name', _compact(e)]));
        break;
      case 'onDidType':
        h.editor.onDidType(
            (String e) => h.add(<Object?>['event.$name', _compact(e)]));
        break;
      case 'onDidCompositionStart':
        h.editor.onDidCompositionStart(
            (Object? e) => h.add(<Object?>['event.$name', _compact(e)]));
        break;
      case 'onDidCompositionEnd':
        h.editor.onDidCompositionEnd(
            (Object? e) => h.add(<Object?>['event.$name', _compact(e)]));
        break;
      case 'onDidPaste':
        h.editor.onDidPaste(
            (Object? e) => h.add(<Object?>['event.$name', _compact(e)]));
        break;
      case 'onDidFocusEditorText':
        h.editor.onDidFocusEditorText(
            (Object? e) => h.add(<Object?>['event.$name', _compact(e)]));
        break;
      case 'onDidBlurEditorText':
        h.editor.onDidBlurEditorText(
            (Object? e) => h.add(<Object?>['event.$name', _compact(e)]));
        break;
      case 'onDidFocusEditorWidget':
        h.editor.onDidFocusEditorWidget(
            (Object? e) => h.add(<Object?>['event.$name', _compact(e)]));
        break;
      case 'onBeginUpdate':
        h.editor.onBeginUpdate(
            (Object? e) => h.add(<Object?>['event.$name', _compact(e)]));
        break;
      case 'onEndUpdate':
        h.editor.onEndUpdate(
            (Object? e) => h.add(<Object?>['event.$name', _compact(e)]));
        break;
      case 'onDidDispose':
        h.editor.onDidDispose(
            (Object? e) => h.add(<Object?>['event.$name', _compact(e)]));
        break;
      default:
        throw StateError('Unknown event $name');
    }
  }
}

Map<String, Object?> _result(_Harness h) {
  final CodeEditorWidget e = h.editor;
  final Object? model = e.getModel();
  final Object? position = e.getPosition();
  final Object? selection = e.getSelection();
  final List<Selection>? selections = e.getSelections();
  final Object? domNode = e.getDomNode();
  return <String, Object?>{
    'id': e.getId(),
    'editorType': e.getEditorType(),
    'fontSize': e.getOption(61),
    'readOnly': e.getOption(106),
    'rawFontSize': e.getRawOptions()['fontSize'],
    'overflow': (e.getOverflowWidgetsDomNode() as _Overflow).label,
    'isSimpleWidget': e.isSimpleWidget,
    'menuId': (e.contextMenuId as _MenuId).label,
    'hasModel': e.hasModel(),
    'model': model == null ? null : (model as _Model).label,
    'value': e.getValue(),
    'position': _compact(position),
    'selection': selection == null ? null : _rangeArray(selection),
    'selections': selections?.length,
    'visibleRanges': e.getVisibleRanges().length,
    'scrollLeft': e.getScrollLeft(),
    'scrollTop': e.getScrollTop(),
    'contentWidth': e.getContentWidth(),
    'contentHeight': e.getContentHeight(),
    'scrollWidth': e.getScrollWidth(),
    'scrollHeight': e.getScrollHeight(),
    'pendingAnimation': e.hasPendingScrollAnimation(),
    'telemetry': e.getTelemetryData() == null ? null : 'present',
    'container': (e.getContainerDomNode() as _DomNode).label,
    'domNode': domNode == null ? null : (domNode as _ViewDom).label,
    'actions': e.getActions().map((Object a) => (a as dynamic).id).toList(),
    'supportedActions': e
        .getSupportedActions()
        .map((Object a) => (a as dynamic).id)
        .toList(),
    'contribution': e.getContribution('x'),
    'layoutInfo': e.getLayoutInfo(),
  };
}

class _Theme implements IColorTheme, ICssStyleCollector {
  _Theme(this.colors);

  final Map<String, Color?> colors;
  final List<String> rules = <String>[];

  Color? getColor(String id, [bool? useDefault]) => colors[id];

  @override
  void addRule(String rule) => rules.add(rule);

  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Environment implements IEnvironmentServiceType {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  group('codeEditorWidget.ts constructor / options', () {
    test('constructor traces actions and getters', () {
      final _Harness h = _Harness(
        telemetryData: <String, Object?>{'kind': 'test'},
        actions: <Object?>[
          const _EditorAction('a1', 'A1', 'A1'),
          const _EditorAction('a1', 'dup', 'dup'),
          const _EditorAction('a2', 'A2', 'A2'),
        ],
      );
      _listen(h, <String>[
        'onWillTriggerEditorOperationEvent',
        'onBeginUpdate',
        'onEndUpdate',
      ]);

      final List<Object?> calls = h.snapshot();
      final Map<String, Object?> result = _result(h);
      final Map<String, dynamic> truth = _truthMap(_truth['constructor']);
      expect(calls, equals(_truthList(truth['calls'])));
      expect(h.errors, equals(_truthList(truth['errors'])));
      expect(h.warns, equals(_truthList(truth['warns'])));
      expect(result, equals(_truthMap(truth['result'])));
    });

    test('updateOptions and configuration change listeners', () {
      final _Harness h = _Harness();
      h.calls.clear();
      _listen(h, <String>['onDidChangeConfiguration', 'onDidLayoutChange']);
      h.editor.updateOptions(<String, Object?>{'readOnly': true, 'fontSize': 20});
      h.editor.updateOptions(null);
      h.config.fireChange(
        _ConfigChange(1, <int>{EditorOption.layoutInfo, EditorOption.fontSize}),
      );

      final List<Object?> calls = h.snapshot();
      final Map<String, dynamic> truth = _truthMap(_truth['options']);
      expect(calls, equals(_truthList(truth['calls'])));
      expect(h.errors, equals(_truthList(truth['errors'])));
      expect(
        <Object?>[
          h.editor.getOption(61),
          h.editor.getOption(106),
          h.editor.getOption(EditorOption.layoutInfo),
        ],
        equals(<Object?>[
          (_truthMap(truth['result'])['fontSize']),
          (_truthMap(truth['result'])['readOnly']),
          (_truthMap(truth['result'])['layoutInfo']),
        ]),
      );
    });
  });

  group('codeEditorWidget.ts model lifecycle', () {
    test('attach, detach, reattach and focus hooks', () {
      final _Harness h = _Harness();
      h.calls.clear();
      _listen(h, <String>[
        'onWillChangeModel',
        'onDidChangeModel',
        'onBeginUpdate',
        'onEndUpdate',
        'onDidFocusEditorText',
        'onDidBlurEditorText',
        'onDidFocusEditorWidget',
      ]);
      h.focused = true;
      h.editor.setModel(h.model);
      final Map<String, Object?> attached = _result(h);
      h.editor.setModel(h.model);
      h.editor.setModel(null);
      final Map<String, Object?> detached = <String, Object?>{
        'hasModel': h.editor.hasModel(),
        'model': h.editor.getModel(),
        'domNode': h.editor.getDomNode(),
      };
      h.editor.setModel(h.model);
      h.editor.focus();
      h.editor.writeScreenReaderContent('api');
      h.editor.onVisible();
      h.editor.onHide();
      h.editor.handleInitialized();

      final Map<String, dynamic> truth = _truthMap(_truth['model']);
      expect(h.calls, equals(_truthList(truth['calls'])));
      expect(h.errors, equals(_truthList(truth['errors'])));
      expect(attached, equals(_truthMap(truth['attached'])));
      expect(detached, equals(_truthMap(truth['detached'])));
      expect(h.focused, isTrue);
    });

    test('save and restore view state', () {
      final _Harness h = _Harness();
      h.editor.setModel(h.model);
      h.calls.clear();
      final Object? saved = h.editor.saveViewState();
      h.editor.restoreViewState(<String, Object?>{
        'cursorState': <Object?>[
          <String, Object?>{'sel': 1},
          <String, Object?>{'sel': 2},
        ],
        'viewState': <String, Object?>{'scrollTop': 7},
        'contributionsState': <String, Object?>{'c': 'v'},
      });
      h.editor.restoreViewState(<String, Object?>{
        'cursorState': <String, Object?>{'sel': 1},
        'viewState': <String, Object?>{'scrollTop': 7},
      });
      h.editor.restoreViewState(null);
      h.editor.setModel(null);
      final Object? noModelSaved = h.editor.saveViewState();
      h.editor.restoreViewState(<String, Object?>{
        'cursorState': <String, Object?>{'sel': 1},
        'viewState': <String, Object?>{'scrollTop': 7},
      });

      final Map<String, dynamic> truth = _truthMap(_truth['viewState']);
      expect(h.calls, equals(_truthList(truth['calls'])));
      expect(saved, equals(_truthMap(truth['saved'])));
      expect(noModelSaved, equals(truth['noModelSaved']));
    });
  });

  group('codeEditorWidget.ts cursor, reveal and scroll', () {
    test('cursor getters and selection setters', () {
      final _Harness h = _Harness();
      h.editor.setModel(h.model);
      h.calls.clear();
      final CodeEditorWidget r = h.editor;
      final Map<String, Object?> values = <String, Object?>{
        'position': _compact(r.getPosition()),
        'selection': _rangeArray(r.getSelection()!),
        'selections': r.getSelections()?.length,
        'visibleColumn': r.getVisibleColumnFromPosition(Position(2, 3)),
        'statusbarColumn': r.getStatusbarColumn(Position(2, 3)),
        'lineHeight': r.getLineHeightForPosition(Position(2, 3)),
        'topForLine': r.getTopForLineNumber(2),
        'topForPosition': r.getTopForPosition(2, 3),
        'bottomForLine': r.getBottomForLineNumber(2),
        'whitespaces': r.getWhitespaces().length,
      };
      r.setPosition(Position(4, 5));
      r.setPosition(Position(4, 5), 'mouse');
      r.setSelection(<String, Object?>{
        'startLineNumber': 1,
        'startColumn': 2,
        'endLineNumber': 3,
        'endColumn': 4,
      });
      r.setSelection(<String, Object?>{
        'selectionStartLineNumber': 2,
        'selectionStartColumn': 1,
        'positionLineNumber': 4,
        'positionColumn': 5,
      });
      r.setSelections(<ISelection>[
        Selection(1, 1, 1, 2),
      ], 'test', 1);
      r.setHiddenAreas(<IRange>[Range(1, 1, 2, 1)], 'test', true);

      final Map<String, dynamic> truth = _truthMap(_truth['cursor']);
      expect(h.calls, equals(_truthList(truth['calls'])));
      expect(values, equals(_truthMap(truth['values'])));
    });

    test('reveal wrappers', () {
      final _Harness h = _Harness();
      h.editor.setModel(h.model);
      h.calls.clear();
      final CodeEditorWidget r = h.editor;
      r.revealAllCursors(true);
      r.revealLine(3);
      r.revealLineInCenter(3, 1);
      r.revealLineInCenterIfOutsideViewport(3);
      r.revealLineNearTop(3);
      final Position pos = Position(2, 3);
      r.revealPosition(pos);
      r.revealPositionInCenter(pos, 1);
      r.revealPositionInCenterIfOutsideViewport(pos);
      r.revealPositionNearTop(pos);
      r.revealLines(2, 4);
      r.revealLinesInCenter(2, 4, 1);
      r.revealLinesInCenterIfOutsideViewport(2, 4);
      r.revealLinesNearTop(2, 4);
      final Range range = Range(1, 2, 3, 4);
      r.revealRange(range);
      r.revealRange(range, 1, true, true);
      r.revealRangeInCenter(range);
      r.revealRangeInCenterIfOutsideViewport(range);
      r.revealRangeNearTop(range);
      r.revealRangeNearTopIfOutsideViewport(range);
      r.revealRangeAtTop(range);

      final Map<String, dynamic> truth = _truthMap(_truth['reveal']);
      expect(h.calls, equals(_truthList(truth['calls'])));
    });

    test('scroll getters and setters', () {
      final _Harness h = _Harness();
      h.editor.setModel(h.model);
      h.calls.clear();
      final CodeEditorWidget r = h.editor;
      final Map<String, Object?> values = <String, Object?>{
        'width': r.getContentWidth(),
        'scrollWidth': r.getScrollWidth(),
        'scrollLeft': r.getScrollLeft(),
        'height': r.getContentHeight(),
        'scrollHeight': r.getScrollHeight(),
        'scrollTop': r.getScrollTop(),
        'offset': r.getOffsetForColumn(2, 3),
        'lineWidth': r.getWidthOfLine(2),
        'scrolled': r.getScrolledVisiblePosition(Position(2, 3)),
      };
      r.setScrollLeft(11);
      r.setScrollTop(22, 1);
      r.setScrollPosition(<String, Object?>{'scrollTop': 33});
      r.resetLineWidthCaches();

      final Map<String, dynamic> truth = _truthMap(_truth['scroll']);
      expect(h.calls, equals(_truthList(truth['calls'])));
      expect(values, equals(_truthMap(truth['values'])));
    });
  });

  group('codeEditorWidget.ts trigger and edits', () {
    test('trigger handlers', () {
      final _Harness h = _Harness(
        actions: <Object?>[const _EditorAction('custom', 'Custom', 'Custom')],
        commands: <String, Object?>{
          'editorCommand': const _EditorCommand('editorCommand'),
        },
      );
      h.editor.setModel(h.model);
      h.calls.clear();
      _listen(h, <String>[
        'onWillType',
        'onDidType',
        'onDidCompositionStart',
        'onDidCompositionEnd',
        'onDidPaste',
        'onWillTriggerEditorOperationEvent',
        'onBeginUpdate',
        'onEndUpdate',
      ]);
      final CodeEditorWidget r = h.editor;
      r.trigger('keyboard', 'type', <String, Object?>{'text': 'x'});
      r.trigger(null, 'compositionStart', <String, Object?>{});
      r.trigger(null, 'compositionEnd', <String, Object?>{});
      r.trigger(null, 'replacePreviousChar', <String, Object?>{
        'text': 'y',
        'replaceCharCnt': 2,
      });
      r.trigger(null, 'compositionType', <String, Object?>{
        'text': 'z',
        'replacePrevCharCnt': 1,
        'replaceNextCharCnt': 2,
        'positionDelta': 3,
      });
      r.trigger('keyboard', 'paste', <String, Object?>{
        'text': 'p',
        'pasteOnNewLine': true,
        'multicursorText': <Object?>['p'],
        'mode': 'dart',
        'isBlock': true,
      });
      r.trigger(null, 'cut', <String, Object?>{});
      r.trigger(null, 'custom', <String, Object?>{'a': 1});
      r.trigger(null, 'editorCommand', <String, Object?>{});
      r.trigger(null, 'unknown', <String, Object?>{});
      h.editor.setModel(null);
      r.trigger(null, 'type', <String, Object?>{'text': 'ignored'});

      final Map<String, dynamic> truth = _truthMap(_truth['trigger']);
      expect(h.calls, equals(_truthList(truth['calls'])));
      expect(h.errors, equals(_truthList(truth['errors'])));
      expect(r.inComposition, equals(truth['inComposition']));
    });

    test('edits and decoration accessors', () {
      final _Harness h = _Harness();
      h.editor.setModel(h.model);
      h.calls.clear();
      final CodeEditorWidget r = h.editor;
      final Map<String, Object?> values = <String, Object?>{
        'executeEditsString': r.executeEdits('api', <Object?>[
          <String, Object?>{
            'range': Range(1, 1, 1, 2),
            'text': 'x',
          },
        ]),
        'pushUndoStop': r.pushUndoStop(),
        'popUndoStop': r.popUndoStop(),
        'lineDecorations': r.getLineDecorations(1)!
            .map((Object? d) => (d as Map)['id'])
            .toList(),
        'decorationsInRange': r.getDecorationsInRange(Range(1, 1, 2, 1))!
            .map((Object? d) => (d as Map)['id'])
            .toList(),
        'fontSizeAtPosition': r.getFontSizeAtPosition(Position(1, 1)),
      };
      r.executeEdits(
        const _EditSource(<String, Object?>{
          'source': 'cursor',
          'kind': 'test',
        }),
        <Object?>[],
      );
      r.edit(<String, Object?>{
        'replacements': <Object?>[
          <String, Object?>{
            'range': Range(1, 1, 1, 2),
            'text': 'y',
          },
        ],
      }, 'editSource');
      r.executeCommand('cmd', <String, Object?>{});
      r.executeCommands('cmd2', <Object?>[<Object?>[], <Object?>[]]);
      r.setValue('newValue');
      r.changeDecorations((dynamic accessor) =>
          accessor.deltaDecorations(<Object?>[], <Object?>[]));
      r.deltaDecorations(<String>[], <Object?>[]);
      r.removeDecorations(<String>['d1']);
      r.updateOptions(<String, Object?>{'readOnly': true});
      values['readOnlyExecute'] = r.executeEdits('api', <Object?>[]);
      values['readOnlyPush'] = r.pushUndoStop();
      values['readOnlyPop'] = r.popUndoStop();

      final Map<String, dynamic> truth = _truthMap(_truth['edits']);
      expect(h.calls, equals(_truthList(truth['calls'])));
      expect(values, equals(_truthMap(truth['values'])));
    });
  });

  group('codeEditorWidget.ts decorations, emitters and theming', () {
    test('decorations collection and layout', () {
      final _Harness h = _Harness();
      h.editor.setModel(h.model);
      h.calls.clear();
      final CodeEditorWidget r = h.editor;
      final Object collection = r.createDecorationsCollection(<Object?>[
        <String, Object?>{
          'range': Range(1, 1, 1, 2),
          'options': <String, Object?>{},
        },
      ]);
      final dynamic c = collection;
      final Map<String, Object?> values = <String, Object?>{
        'length': c.length,
        'ranges': (c.getRanges() as List)
            .map((Object? range) => _compact(range))
            .toList(),
        'has': c.has(<String, Object?>{'id': 'dec1'}),
      };
      c.set(<Object?>[
        <String, Object?>{
          'range': Range(2, 1, 2, 2),
          'options': <String, Object?>{},
        },
      ]);
      c.append(<Object?>[
        <String, Object?>{
          'range': Range(3, 1, 3, 2),
          'options': <String, Object?>{},
        },
      ]);
      c.getRange(0) == null ? null : _compact(c.getRange(0));
      c.clear();
      values['finalLength'] = c.length;
      c.onDidChange((Object e) {});
      r.setDecorationsByType('desc', 'type1', <Object?>[
        <String, Object?>{
          'range': Range(1, 1, 1, 2),
          'renderOptions': <String, Object?>{'color': 1},
        },
      ]);
      r.setDecorationsByTypeFast('type2', <IRange>[Range(1, 1, 1, 2)]);
      r.removeDecorationsByType('type1');
      r.layout(Object());
      r.layout(Object(), true);
      r.render();
      r.renderAsync(true);
      r.focus();
      values['hasTextFocus'] = r.hasTextFocus();
      values['hasWidgetFocus'] = r.hasWidgetFocus();
      r.setBanner(const _Ruler('banner'), 25);
      r.applyFontInfo(Object());
      r.setContextValue('key', true);
      values['overview'] =
          r.createOverviewRuler('rulerClass') == null
              ? null
              : (r.createOverviewRuler('rulerClass') as _Ruler).label;
      r.changeViewZones((dynamic accessor) => Object());
      r.delegateVerticalScrollbarPointerDown(Object());
      r.delegateScrollFromMouseWheelEvent(Object());
      const Object widget = _Widget();
      r.addContentWidget(widget);
      r.layoutContentWidget(widget);
      r.addOverlayWidget(widget);
      r.layoutOverlayWidget(widget);
      r.addGlyphMarginWidget(widget);
      r.layoutGlyphMarginWidget(widget);
      r.getTargetAtClientPoint(1, 2);
      r.removeContentWidget(widget);
      r.removeOverlayWidget(widget);
      r.removeGlyphMarginWidget(widget);
      r.addContentWidget(widget);

      final Map<String, dynamic> truth = _truthMap(_truth['decorations']);
      expect(h.calls, equals(_truthList(truth['calls'])));
      expect(values, equals(_truthMap(truth['values'])));
      expect(h.warns, equals(_truthList(truth['warns'])));
      expect(h.errors, equals(_truthList(truth['errors'])));
    });

    test('boolean and interaction emitters', () {
      final _Harness h = _Harness();
      h.calls.clear();
      final BooleanEventEmitter bools = BooleanEventEmitter(
        EmitterOptions(),
      );
      bools.onDidChangeToTrue((Object? e) => h.add(<Object?>['becameTrue']));
      bools.onDidChangeToFalse((Object? e) => h.add(<Object?>['becameFalse']));
      bools.setValue(true);
      bools.setValue(true);
      bools.setValue(false);
      bools.setValue(false);
      h.editor.onDidType(
        (String e) => h.add(<Object?>['interaction', e]),
      );
      h.editor.fireDidTypeForReplay('a');
      h.editor.fireDidTypeForReplay('b');

      final Map<String, dynamic> truth = _truthMap(_truth['emitters']);
      expect(h.calls, equals(_truthList(truth['calls'])));
    });

    test('theming rules', () {
      final Map<String, Color?> colors = <String, Color?>{
        'editorError.foreground': Color.fromHex('#F14C4C'),
        'editorWarning.foreground': Color.fromHex('#E51400'),
        'editorInfo.foreground': null,
        'editorHint.foreground': Color.fromHex('#000000'),
        'editorUnnecessaryCode.opacity': Color.fromHex('#00000080'),
      };
      final _Theme theme = _Theme(colors);
      codeEditorWidgetThemingRegistration;
      final IThemingRegistry registry = Registry.as(
        ThemeServiceExtensions.ThemingContribution,
      ) as IThemingRegistry;
      registry.getThemingParticipants().last(
        theme,
        theme,
        _Environment(),
      );
      expect(theme.rules, equals(_truthList(_truthMap(_truth['theming'])['rules'])));
    });
  });

  group('codeEditorWidget.ts dispose', () {
    test('disposes model data and fires onDidDispose', () {
      final _Harness h = _Harness();
      h.editor.setModel(h.model);
      h.calls.clear();
      _listen(h, <String>['onDidDispose', 'onBeginUpdate', 'onEndUpdate']);
      h.editor.dispose();

      final Map<String, dynamic> truth = _truthMap(_truth['dispose']);
      expect(h.calls, equals(_truthList(truth['calls'])));
      expect(h.errors, equals(_truthList(truth['errors'])));
    });
  });
}

class _Widget {
  const _Widget();

  String getId() => 'w1';
  Object getPosition() => const _MenuId('pos');
}
