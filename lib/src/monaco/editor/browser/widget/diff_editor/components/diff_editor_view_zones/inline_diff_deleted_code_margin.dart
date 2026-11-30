// 1:1 port of
// vscode/src/vs/editor/browser/widget/diff_editor/components/diff_editor_view_zones/inlineDiffDeletedCodeMargin.ts
//
// File-local carriers reproduce the DOM/style/listener, Action/Codicon/ThemeIcon,
// platform, editor/widget/model/service and mouse event boundaries; replay
// configurators let the harness drive those boundaries and read the recorded
// visibility writes, context menus, clipboard actions and bulb placement.

// ---------------------------------------------------------------------------
// disposable / listener carriers
// ---------------------------------------------------------------------------

abstract class IDisposable {
  void dispose();
}

class _Disposable implements IDisposable {
  const _Disposable(this._fn);

  final void Function() _fn;

  @override
  void dispose() => _fn();
}

class DisposableStore {
  final List<IDisposable> items = <IDisposable>[];

  IDisposable add(IDisposable value) {
    items.add(value);
    return value;
  }

  void dispose() {
    for (final IDisposable item in items) {
      item.dispose();
    }
    items.clear();
  }
}

class Disposable implements IDisposable {
  final DisposableStore _store = DisposableStore();

  IDisposable _register(IDisposable value) => _store.add(value);

  @override
  void dispose() => _store.dispose();
}

// ---------------------------------------------------------------------------
// dom / codicon / action carriers
// ---------------------------------------------------------------------------

class _Style {
  const _Style(this._label);

  final String _label;

  void _write(String property, String value) {
    _replayState.styleWrites
        .add(<Object?>[_label, property, value]);
  }

  set zIndex(String value) => _write('zIndex', value);
  set position(String value) => _write('position', value);
  set right(String value) => _write('right', value);
  set visibility(String value) => _write('visibility', value);
  set height(String value) => _write('height', value);
  set lineHeight(String value) => _write('lineHeight', value);
  set top(String value) => _write('top', value);
}

class DomElement {
  DomElement(this.label, this.tag) : style = _Style(label);

  final String label;
  final String tag;
  final _Style style;

  String _className = '';

  String get className => _className;

  set className(String value) {
    _className = value;
    _replayState.styleWrites.add(<Object?>[label, 'className', value]);
  }

  void appendChild(DomElement child) {
    _replayState.appends.add(<Object?>[label, child.label]);
  }
}

class _Document {
  const _Document();

  DomElement createElement(String tag) {
    final DomElement element =
        DomElement('el${_replayState.elementCounter++}', tag);
    _replayState.domCreates.add(<Object?>[element.label, tag]);
    return element;
  }
}

final _Document document = const _Document();

class PagePosition {
  const PagePosition(this.top, this.height);

  final int top;
  final int height;
}

PagePosition getDomNodePagePosition(DomElement node) {
  _replayState.pageQueries.add(node.label);
  final List<int>? spec = _replayState.pagePositions[node.label];
  if (spec == null) return const PagePosition(0, 0);
  return PagePosition(spec[0], spec[1]);
}

class _Listener {
  _Listener(this.target, this.type, this.listener);

  final String target;
  final String type;
  final void Function(Object? event) listener;
  bool active = true;
}

IDisposable addStandardDisposableListener(
  DomElement node,
  String type,
  void Function(Object? event) listener,
) {
  final _Listener record = _Listener(node.label, type, listener);
  _replayState.listeners.add(record);
  _replayState.listenersAdded.add(<Object?>[node.label, type]);
  return _Disposable(() {
    if (!record.active) return;
    record.active = false;
    _replayState.listenersRemoved.add(<Object?>[node.label, type]);
  });
}

class _Icon {
  const _Icon(this.id);

  final String id;
}

class Codicon {
  static const _Icon lightBulb = _Icon('light-bulb');
}

class ThemeIcon {
  static String asClassName(_Icon icon) => 'codicon-${icon.id}';
}

class Action {
  const Action(
    this.id,
    this.label,
    this.cssClass,
    this.enabled,
    this.run,
  );

  final String id;
  final String label;
  final Object? cssClass;
  final bool enabled;
  final void Function() run;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'label': label,
        'enabled': enabled,
      };
}

String localize(String key, String message, [Object? argument]) {
  final List<Object?> args =
      argument == null ? const <Object?>[] : <Object?>[argument];
  return args.isEmpty ? key : '$key:${args.join(',')}';
}

// ---------------------------------------------------------------------------
// platform / editor option / mouse target carriers
// ---------------------------------------------------------------------------

bool get isIOS => _replayState.isIOS;

class EditorOption {
  static const String lineHeight = 'lineHeight';
  static const String useShadowDOM = 'useShadowDOM';
  static const String readOnly = 'readOnly';
}

class MouseTargetType {
  static const int unknown = 0;
  static const int textarea = 1;
  static const int gutterGlyphMargin = 2;
  static const int gutterLineNumbers = 3;
  static const int gutterLineDecorations = 4;
  static const int gutterViewZone = 5;
  static const int contentText = 6;
  static const int contentEmpty = 7;
  static const int contentViewZone = 8;
  static const int contentWidget = 9;
  static const int overviewRuler = 10;
  static const int scrollbar = 11;
  static const int overlayWidget = 12;
  static const int outsideEditor = 13;
}

class EndOfLineSequence {
  static const int LF = 0;
  static const int CRLF = 1;
}

// ---------------------------------------------------------------------------
// model / range / mapping carriers
// ---------------------------------------------------------------------------

class Range {
  const Range(
    this.startLineNumber,
    this.startColumn,
    this.endLineNumber,
    this.endColumn,
  );

  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;
}

Map<String, Object?> _rangeMap(Range range) => <String, Object?>{
      'startLineNumber': range.startLineNumber,
      'startColumn': range.startColumn,
      'endLineNumber': range.endLineNumber,
      'endColumn': range.endColumn,
    };

class LineRange {
  const LineRange(this.startLineNumber, this.endLineNumberExclusive);

  final int startLineNumber;
  final int endLineNumberExclusive;

  int get length => endLineNumberExclusive - startLineNumber;
  bool get isEmpty => length == 0;

  Range toExclusiveRange() =>
      Range(startLineNumber, 1, endLineNumberExclusive, 1);
}

Map<String, Object?> _lineRangeMap(LineRange range) => <String, Object?>{
      'startLineNumber': range.startLineNumber,
      'endLineNumberExclusive': range.endLineNumberExclusive,
    };

class DetailedLineRangeMapping {
  const DetailedLineRangeMapping(this.original, this.modified);

  final LineRange original;
  final LineRange modified;
}

Map<String, Object?> _diffMap(DetailedLineRangeMapping diff) =>
    <String, Object?>{
      'original': _lineRangeMap(diff.original),
      'modified': _lineRangeMap(diff.modified),
    };

class ITextModel {
  const ITextModel();

  String getValueInRange(Range range) {
    _replayState.rangeQueries.add(_rangeMap(range));
    return _replayState.rangeValue;
  }

  String getLineContent(int lineNumber) {
    _replayState.lineQueries.add(lineNumber);
    return _replayState.lines[lineNumber] ?? 'line-$lineNumber';
  }

  int getEndOfLineSequence() =>
      _replayState.eol == 'CRLF' ? EndOfLineSequence.CRLF : EndOfLineSequence.LF;
}

class IClipboardService {
  const IClipboardService();

  void writeText(String text) {
    _replayState.clipboardWrites.add(text);
  }
}

// ---------------------------------------------------------------------------
// editor / widget / menu / event carriers
// ---------------------------------------------------------------------------

class _EditorMouseEvent {
  const _EditorMouseEvent(this.type, this.viewZoneId, this.y);

  final int type;
  final String? viewZoneId;
  final int y;
}

class _MouseDownEvent {
  const _MouseDownEvent(this.leftButton, this.posx);

  final bool leftButton;
  final int posx;

  void preventDefault() {
    _replayState.preventDefaultCount++;
  }
}

class _Anchor {
  const _Anchor(this.x, this.y);

  final int x;
  final int y;

  Map<String, Object?> toJson() => <String, Object?>{'x': x, 'y': y};
}

class CodeEditorWidget {
  const CodeEditorWidget(this.label);

  final String label;

  Object getOption(String option) {
    if (option == EditorOption.lineHeight) return _replayState.lineHeight;
    if (option == EditorOption.useShadowDOM) return _replayState.useShadowDOM;
    return _replayState.readOnly;
  }

  DomElement? getDomNode() => _replayState.modifiedDomElement;

  IDisposable onMouseMove(void Function(_EditorMouseEvent event) listener) {
    _replayState.mouseMoves.add(listener);
    return _Disposable(() {
      final int index = _replayState.mouseMoves.indexOf(listener);
      if (index >= 0) _replayState.mouseMoves.removeAt(index);
    });
  }
}

class DiffEditorWidget {
  const DiffEditorWidget(this.label);

  final String label;

  void revert(DetailedLineRangeMapping diff) {
    _replayState.reverts.add(_diffMap(diff));
  }
}

class RenderLinesResult {
  const RenderLinesResult({this.viewLineCounts});

  final List<int>? viewLineCounts;
}

class IContextMenuOptions {
  const IContextMenuOptions({
    required this.domForShadowRoot,
    required this.getAnchor,
    required this.onHide,
    required this.getActions,
    required this.autoSelectItem,
  });

  final DomElement? domForShadowRoot;
  final _Anchor Function() getAnchor;
  final void Function()? onHide;
  final List<Action> Function() getActions;
  final bool autoSelectItem;
}

class IContextMenuService {
  const IContextMenuService();

  void showContextMenu(IContextMenuOptions options) {
    final List<Action> actions = options.getActions();
    _replayState.lastActions = actions;
    _replayState.lastOnHide = options.onHide;
    _replayState.menus.add(<String, Object?>{
      'shadowRoot': options.domForShadowRoot?.label,
      'anchor': options.getAnchor().toJson(),
      'autoSelectItem': options.autoSelectItem,
      'hasOnHide': options.onHide != null,
      'baseIds': _replayState.lastBaseIds.toList(),
      'actions': actions.map((Action action) => action.toJson()).toList(),
    });
  }
}

class IEnableCopySelectionOptions {
  const IEnableCopySelectionOptions({
    required this.domNode,
    required this.diffEntry,
    required this.originalModel,
    required this.renderLinesResult,
    required this.clipboardService,
  });

  final DomElement domNode;
  final DetailedLineRangeMapping diffEntry;
  final ITextModel originalModel;
  final RenderLinesResult renderLinesResult;
  final IClipboardService clipboardService;
}

IDisposable enableCopySelection(IEnableCopySelectionOptions options) {
  _replayState.copySelections.add(<String, Object?>{
    'domNode': options.domNode.label,
    'diffEntry': _diffMap(options.diffEntry),
    'originalModel': 'originalModel',
    'renderLinesResult': 'renderLinesResult',
    'clipboardService': 'clipboardService',
  });
  return const _Disposable(_recordCopySelectionDisposal);
}

void _recordCopySelectionDisposal() {
  _replayState.copySelectionDisposals++;
}

// ---------------------------------------------------------------------------
// ported class
// ---------------------------------------------------------------------------

typedef _ShowMenu = void Function(
  _Anchor anchor, [
  List<Action>? baseActions,
  void Function()? onHide,
]);

class InlineDiffDeletedCodeMargin extends Disposable {
  InlineDiffDeletedCodeMargin(
    this._getViewZoneId,
    this._marginDomNode,
    this._deletedCodeDomNode,
    this._modifiedEditor,
    this._diff,
    this._editor,
    this._renderLinesResult,
    this._originalTextModel,
    this._contextMenuService,
    this._clipboardService,
  ) {
    _marginDomNode.style.zIndex = '10';

    _diffActions = document.createElement('div');
    _diffActions.className =
        ThemeIcon.asClassName(Codicon.lightBulb) + ' lightbulb-glyph';
    _diffActions.style.position = 'absolute';
    final int lineHeight =
        _modifiedEditor.getOption(EditorOption.lineHeight) as int;
    _diffActions.style.right = '0px';
    _diffActions.style.visibility = 'hidden';
    _diffActions.style.height = '${lineHeight}px';
    _diffActions.style.lineHeight = '${lineHeight}px';
    _marginDomNode.appendChild(_diffActions);

    int currentLineNumberOffset = 0;

    final bool useShadowDOM =
        (_modifiedEditor.getOption(EditorOption.useShadowDOM) as bool) &&
            !isIOS;
    void showContextMenu(
      _Anchor anchor, [
      List<Action>? baseActions,
      void Function()? onHide,
    ]) {
      _replayState.lastBaseIds =
          baseActions?.map((Action action) => action.id).toList() ??
              <String>[];
      _contextMenuService.showContextMenu(IContextMenuOptions(
        domForShadowRoot:
            useShadowDOM ? _modifiedEditor.getDomNode() : null,
        getAnchor: () => anchor,
        onHide: onHide,
        getActions: () {
          final List<Action> actions = <Action>[...(baseActions ?? <Action>[])];
          final bool isDeletion = _diff.modified.isEmpty;

          actions.add(Action(
            'diff.clipboard.copyDeletedContent',
            isDeletion
                ? (_diff.original.length > 1
                    ? localize(
                        'diff.clipboard.copyDeletedLinesContent.label',
                        'Copy deleted lines')
                    : localize(
                        'diff.clipboard.copyDeletedLinesContent.single.label',
                        'Copy deleted line'))
                : (_diff.original.length > 1
                    ? localize(
                        'diff.clipboard.copyChangedLinesContent.label',
                        'Copy changed lines')
                    : localize(
                        'diff.clipboard.copyChangedLinesContent.single.label',
                        'Copy changed line')),
            null,
            true,
            () {
              final String originalText = _originalTextModel.getValueInRange(
                  _diff.original.toExclusiveRange());
              _clipboardService.writeText(originalText);
            },
          ));

          if (_diff.original.length > 1) {
            actions.add(Action(
              'diff.clipboard.copyDeletedLineContent',
              isDeletion
                  ? localize(
                      'diff.clipboard.copyDeletedLineContent.label',
                      'Copy deleted line ({0})',
                      _diff.original.startLineNumber + currentLineNumberOffset)
                  : localize(
                      'diff.clipboard.copyChangedLineContent.label',
                      'Copy changed line ({0})',
                      _diff.original.startLineNumber + currentLineNumberOffset),
              null,
              true,
              () {
                String lineContent = _originalTextModel.getLineContent(
                    _diff.original.startLineNumber + currentLineNumberOffset);
                if (lineContent.isEmpty) {
                  final int eof = _originalTextModel.getEndOfLineSequence();
                  lineContent = eof == EndOfLineSequence.LF ? '\n' : '\r\n';
                }
                _clipboardService.writeText(lineContent);
              },
            ));
          }
          final bool readOnly =
              _modifiedEditor.getOption(EditorOption.readOnly) as bool;
          if (!readOnly) {
            actions.add(Action(
              'diff.inline.revertChange',
              localize('diff.inline.revertChange.label', 'Revert this change'),
              null,
              true,
              () => _editor.revert(_diff),
            ));
          }
          return actions;
        },
        autoSelectItem: true,
      ));
    }
    _replayState.showMenu = showContextMenu;

    _register(addStandardDisposableListener(
        _diffActions, 'mousedown', (Object? event) {
      final _MouseDownEvent e = event! as _MouseDownEvent;
      if (!e.leftButton) return;

      final PagePosition position =
          getDomNodePagePosition(_diffActions);
      final int pad = (lineHeight / 3).floor();
      e.preventDefault();
      showContextMenu(_Anchor(e.posx, position.top + position.height + pad));
    }));

    _register(_modifiedEditor.onMouseMove((_EditorMouseEvent e) {
      if ((e.type == MouseTargetType.contentViewZone ||
              e.type == MouseTargetType.gutterViewZone) &&
          e.viewZoneId == _getViewZoneId()) {
        currentLineNumberOffset =
            _updateLightBulbPosition(_marginDomNode, e.y, lineHeight);
        visibility = true;
      } else {
        visibility = false;
      }
    }));

    _register(enableCopySelection(IEnableCopySelectionOptions(
      domNode: _deletedCodeDomNode,
      diffEntry: _diff,
      originalModel: _originalTextModel,
      renderLinesResult: _renderLinesResult,
      clipboardService: _clipboardService,
    )));
  }

  late final DomElement _diffActions;
  final String Function() _getViewZoneId;
  final DomElement _marginDomNode;
  final DomElement _deletedCodeDomNode;
  final CodeEditorWidget _modifiedEditor;
  final DetailedLineRangeMapping _diff;
  final DiffEditorWidget _editor;
  final RenderLinesResult _renderLinesResult;
  final ITextModel _originalTextModel;
  final IContextMenuService _contextMenuService;
  final IClipboardService _clipboardService;

  bool _visibility = false;

  bool get visibility => _visibility;

  set visibility(bool value) {
    if (_visibility != value) {
      _visibility = value;
      _diffActions.style.visibility = value ? 'visible' : 'hidden';
    }
  }

  int _updateLightBulbPosition(
    DomElement marginDomNode,
    int y,
    int lineHeight,
  ) {
    final PagePosition position = getDomNodePagePosition(marginDomNode);
    final int offset = y - position.top;
    final int lineNumberOffset = (offset / lineHeight).floor();
    final int newTop = lineNumberOffset * lineHeight;
    _diffActions.style.top = '${newTop}px';
    final List<int>? viewLineCounts = _renderLinesResult.viewLineCounts;
    if (viewLineCounts != null) {
      int acc = 0;
      for (int i = 0; i < viewLineCounts.length; i++) {
        acc += viewLineCounts[i];
        if (lineNumberOffset < acc) return i;
      }
    }
    return lineNumberOffset;
  }
}

// ---------------------------------------------------------------------------
// replay configurators
// ---------------------------------------------------------------------------

class _ReplayState {
  int elementCounter = 0;
  bool isIOS = false;
  int lineHeight = 20;
  bool useShadowDOM = false;
  bool readOnly = false;
  String viewZoneId = 'vz-1';
  DomElement? modifiedDomElement;
  List<int>? viewLineCounts;
  String rangeValue = 'deleted-text';
  Map<int, String> lines = <int, String>{};
  String eol = 'LF';
  final Map<String, List<int>> pagePositions = <String, List<int>>{
    'margin': <int>[0, 0],
    'el0': <int>[0, 0],
  };

  final List<Object?> styleWrites = <Object?>[];
  final List<Object?> domCreates = <Object?>[];
  final List<Object?> appends = <Object?>[];
  final List<Object?> listenersAdded = <Object?>[];
  final List<Object?> listenersRemoved = <Object?>[];
  final List<Object?> pageQueries = <Object?>[];
  final List<Object?> menus = <Object?>[];
  final List<Object?> clipboardWrites = <Object?>[];
  final List<Object?> rangeQueries = <Object?>[];
  final List<Object?> lineQueries = <Object?>[];
  final List<Object?> reverts = <Object?>[];
  final List<Object?> copySelections = <Object?>[];
  final List<_Listener> listeners = <_Listener>[];
  final List<void Function(_EditorMouseEvent)> mouseMoves =
      <void Function(_EditorMouseEvent)>[];
  List<String> lastBaseIds = <String>[];
  List<Action> lastActions = <Action>[];
  void Function()? lastOnHide;
  int copySelectionDisposals = 0;
  int preventDefaultCount = 0;
  int hideCalls = 0;
  _ShowMenu? showMenu;
}

_ReplayState _replayState = _ReplayState();

void _resetStep(_ReplayState state) {
  state.styleWrites.clear();
  state.domCreates.clear();
  state.appends.clear();
  state.listenersAdded.clear();
  state.listenersRemoved.clear();
  state.pageQueries.clear();
  state.menus.clear();
  state.clipboardWrites.clear();
  state.rangeQueries.clear();
  state.lineQueries.clear();
  state.reverts.clear();
  state.copySelections.clear();
  state.copySelectionDisposals = 0;
  state.preventDefaultCount = 0;
  state.hideCalls = 0;
}

Map<String, Object?> _snapshot(
  _ReplayState state,
  InlineDiffDeletedCodeMargin instance,
  String label,
) {
  final Map<String, Object?> current = <String, Object?>{
    'label': label,
    'visibility': instance.visibility,
    'styleWrites': state.styleWrites.toList(),
    'domCreates': state.domCreates.toList(),
    'appends': state.appends.toList(),
    'listenersAdded': state.listenersAdded.toList(),
    'listenersRemoved': state.listenersRemoved.toList(),
    'pageQueries': state.pageQueries.toList(),
    'preventDefault': state.preventDefaultCount,
    'hideCalls': state.hideCalls,
    'menus': state.menus.toList(),
    'clipboardWrites': state.clipboardWrites.toList(),
    'rangeQueries': state.rangeQueries.toList(),
    'lineQueries': state.lineQueries.toList(),
    'reverts': state.reverts.toList(),
    'copySelections': state.copySelections.toList(),
    'copySelectionDisposals': state.copySelectionDisposals,
    'listenerCount': state.listeners.length,
  };
  _resetStep(state);
  return current;
}

List<int> _intList(Object? value) =>
    ((value as List<Object?>?) ?? <Object?>[])
        .map((Object? item) => (item as num).toInt())
        .toList();

void _applyStep(
  Map<String, dynamic> step,
  _ReplayState state,
  InlineDiffDeletedCodeMargin instance,
) {
  if (step.containsKey('setVisibility')) {
    instance.visibility = step['setVisibility'] as bool;
  }
  if (step.containsKey('setReadOnly')) {
    state.readOnly = step['setReadOnly'] as bool;
  }
  if (step.containsKey('setLines')) {
    final Map<String, dynamic> map =
        (step['setLines'] as Map?)?.cast<String, dynamic>() ??
            <String, dynamic>{};
    state.lines = map.map((String key, dynamic value) =>
        MapEntry<int, String>(int.parse(key), value as String));
  }
  if (step.containsKey('setEol')) state.eol = step['setEol'] as String;
  if (step.containsKey('setRangeValue')) {
    state.rangeValue = step['setRangeValue'] as String;
  }
  if (step.containsKey('showMenu')) {
    final Map<String, dynamic> spec =
        (step['showMenu'] as Map).cast<String, dynamic>();
    final List<Action> baseActions = ((spec['baseActions'] as List<Object?>?) ??
            <Object?>[])
        .map((Object? item) {
      final Map<String, dynamic> map = (item as Map).cast<String, dynamic>();
      return Action(
        map['id'] as String,
        map['label'] as String,
        null,
        true,
        () {},
      );
    }).toList();
    final List<int> anchor = _intList(spec['anchor']);
    state.showMenu!(
      _Anchor(anchor[0], anchor[1]),
      baseActions,
      spec['hide'] == true ? () => state.hideCalls++ : null,
    );
  }
  if (step.containsKey('mousedown')) {
    final Map<String, dynamic> spec =
        (step['mousedown'] as Map).cast<String, dynamic>();
    final _MouseDownEvent event = _MouseDownEvent(
      spec['leftButton'] == true,
      (spec['posx'] as num?)?.toInt() ?? 0,
    );
    for (final _Listener record in state.listeners.toList()) {
      if (record.active && record.type == 'mousedown') {
        record.listener(event);
      }
    }
  }
  if (step.containsKey('mousemove')) {
    final Map<String, dynamic> spec =
        (step['mousemove'] as Map).cast<String, dynamic>();
    final _EditorMouseEvent event = _EditorMouseEvent(
      (spec['type'] as num).toInt(),
      spec['viewZoneId'] as String?,
      (spec['y'] as num).toInt(),
    );
    for (final void Function(_EditorMouseEvent event) listener
        in state.mouseMoves.toList()) {
      listener(event);
    }
  }
  if (step.containsKey('runActions')) {
    for (final Action action in state.lastActions.toList()) {
      action.run();
    }
  }
  if (step.containsKey('hideMenu')) {
    state.lastOnHide?.call();
  }
  if (step.containsKey('dispose')) {
    instance.dispose();
  }
}

Map<String, Object?> _runScenario(Map<String, dynamic> config) {
  final _ReplayState state = _ReplayState()
    ..elementCounter = (config['elementCounter'] as num?)?.toInt() ?? 0
    ..isIOS = config['isIOS'] == true
    ..lineHeight = (config['lineHeight'] as num?)?.toInt() ?? 20
    ..useShadowDOM = config['useShadowDOM'] == true
    ..readOnly = config['readOnly'] == true
    ..viewZoneId = config['viewZoneId'] as String? ?? 'vz-1'
    ..viewLineCounts = config['viewLineCounts'] == null
        ? null
        : _intList(config['viewLineCounts'])
    ..rangeValue = config['rangeValue'] as String? ?? 'deleted-text'
    ..lines = ((config['lines'] as Map?) ?? <String, dynamic>{})
        .map((dynamic key, dynamic value) =>
            MapEntry<int, String>((key is num ? key.toInt() : int.parse(key as String)), value as String))
    ..eol = config['eol'] as String? ?? 'LF';
  if (config['modifiedDomNode'] != null) {
    state.modifiedDomElement =
        DomElement(config['modifiedDomNode'] as String, 'div');
  }
  final List<int> marginPosition = _intList(config['marginPosition']);
  state.pagePositions['margin'] =
      marginPosition.isEmpty ? <int>[0, 0] : marginPosition;
  final List<int> actionsPosition = _intList(config['actionsPosition']);
  state.pagePositions['el0'] =
      actionsPosition.isEmpty ? <int>[0, 0] : actionsPosition;

  final DomElement marginDomNode = DomElement('margin', 'div');
  final DomElement deletedCodeDomNode = DomElement('deleted', 'div');
  final Map<String, dynamic> diffSpec =
      (config['diff'] as Map?)?.cast<String, dynamic>() ??
          <String, dynamic>{
            'original': <int>[4, 6],
            'modified': <int>[4, 5],
          };
  final List<int> original = _intList(diffSpec['original']);
  final List<int> modified = _intList(diffSpec['modified']);
  final DetailedLineRangeMapping diff = DetailedLineRangeMapping(
    LineRange(original[0], original[1]),
    LineRange(modified[0], modified[1]),
  );
  final CodeEditorWidget modifiedEditor = const CodeEditorWidget('modifiedEditor');
  final DiffEditorWidget editor = const DiffEditorWidget('editor');
  final ITextModel originalTextModel = const ITextModel();
  final IContextMenuService contextMenuService = const IContextMenuService();
  final IClipboardService clipboardService = const IClipboardService();
  final RenderLinesResult renderLinesResult =
      RenderLinesResult(viewLineCounts: state.viewLineCounts);

  _replayState = state;
  final InlineDiffDeletedCodeMargin instance = InlineDiffDeletedCodeMargin(
    () => state.viewZoneId,
    marginDomNode,
    deletedCodeDomNode,
    modifiedEditor,
    diff,
    editor,
    renderLinesResult,
    originalTextModel,
    contextMenuService,
    clipboardService,
  );
  final int registrations = instance._store.items.length;
  final List<Object?> snapshots = <Object?>[
    _snapshot(state, instance, 'init'),
  ];
  for (final Object? rawStep
      in (config['steps'] as List<Object?>?) ?? <Object?>[]) {
    final Map<String, dynamic> step = (rawStep as Map).cast<String, dynamic>();
    _applyStep(step, state, instance);
    snapshots.add(_snapshot(state, instance, step['label'] as String));
  }
  instance.dispose();
  final int activeListeners =
      state.listeners.where((_Listener item) => item.active).length +
          state.mouseMoves.length;
  return <String, Object?>{
    'snapshots': snapshots,
    'registrations': registrations,
    'disposed': instance._store.items.isEmpty && activeListeners == 0,
    'listenersAfterDispose': activeListeners,
  };
}

Map<String, Object?> replayScenario(
  String category,
  Map<String, dynamic> config,
) {
  _replayState = _ReplayState();
  switch (category) {
    case 'meta':
      return <String, Object?>{
        'exports': <Object?>['InlineDiffDeletedCodeMargin'],
      };
    case 'scenario':
      return _runScenario(config);
    default:
      throw StateError('unknown category $category');
  }
}
