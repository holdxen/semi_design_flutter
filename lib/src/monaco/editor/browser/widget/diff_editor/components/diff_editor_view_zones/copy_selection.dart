// 1:1 port of
// vscode/src/vs/editor/browser/widget/diff_editor/components/diff_editor_view_zones/copySelection.ts
//
// File-local carriers reproduce the DOM selection/range/copy event,
// disposable/listener, position/range, detailed line range mapping, text model
// and clipboard boundaries; replay configurators let the harness drive those
// boundaries and read the recorded copy decisions, translated ranges,
// clipboard writes and listener lifetimes.

// ---------------------------------------------------------------------------
// position / range carriers
// ---------------------------------------------------------------------------

class Position {
  const Position(this.lineNumber, this.column);

  final int lineNumber;
  final int column;

  Position delta([int deltaLineNumber = 0, int deltaColumn = 0]) {
    return Position(
      lineNumber + deltaLineNumber < 1 ? 1 : lineNumber + deltaLineNumber,
      column + deltaColumn < 1 ? 1 : column + deltaColumn,
    );
  }

  bool isBefore(Position other) {
    if (lineNumber < other.lineNumber) return true;
    if (other.lineNumber < lineNumber) return false;
    return column < other.column;
  }
}

Map<String, Object?> _positionMap(Position position) {
  return <String, Object?>{
    'column': position.column,
    'lineNumber': position.lineNumber,
  };
}

Map<String, Object?> _rangeMap(Range range) {
  return <String, Object?>{
    'endPosition': _positionMap(range.endPosition),
    'startPosition': _positionMap(range.startPosition),
  };
}

class Range {
  const Range(this.startPosition, this.endPosition);

  final Position startPosition;
  final Position endPosition;

  static Range fromPositions(Position start, Position end) {
    final Range range = Range(
      Position(start.lineNumber, start.column),
      Position(end.lineNumber, end.column),
    );
    _replayState.rangeCreations.add(_rangeMap(range));
    return range;
  }
}

String _description(Range range) {
  final Position start = range.startPosition;
  final Position end = range.endPosition;
  return 'value(${start.lineNumber}:${start.column}-${end.lineNumber}:${end.column})';
}

// ---------------------------------------------------------------------------
// disposable / listener carrier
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

class _DomNode {
  const _DomNode(this.label) : ownerDocument = const _Document();

  final String label;
  final _Document ownerDocument;
}

class _Listener {
  const _Listener(this.domNode, this.type, this.listener);

  final String domNode;
  final String type;
  final void Function(Object? event) listener;
}

final List<_Listener> _listeners = <_Listener>[];

IDisposable addDisposableListener(
  _DomNode node,
  String type,
  void Function(Object? event) listener,
) {
  final _Listener entry = _Listener(node.label, type, listener);
  _listeners.add(entry);
  return _Disposable(() {
    final int index = _listeners.indexOf(entry);
    if (index >= 0) _listeners.removeAt(index);
  });
}

// ---------------------------------------------------------------------------
// DOM selection / range carrier
// ---------------------------------------------------------------------------

class Node {
  static const int TEXT_NODE = 3;
}

class _Container {
  const _Container(this.label, this.nodeType, this.parentElement);

  final String label;
  final int nodeType;
  final _Container? parentElement;
}

class _DomRange {
  const _DomRange({
    required this.collapsed,
    required this.startContainer,
    required this.startOffset,
    required this.endContainer,
    required this.endOffset,
  });

  final bool collapsed;
  final _Container startContainer;
  final int startOffset;
  final _Container endContainer;
  final int endOffset;
}

class Selection {
  const Selection({required this.rangeCount, required this.range});

  final int rangeCount;
  final _DomRange? range;

  _DomRange? getRangeAt(int index) => range;
}

class _Document {
  const _Document();

  Selection? getSelection() => _replayState.selection;
}

class RenderLinesResult {
  const RenderLinesResult();

  Position? getModelPositionAt(_Container element, int offset) {
    _replayState.positionQueries.add(<String, Object?>{
      'element': element.label,
      'offset': offset,
    });
    final Object? spec = _replayState.positions[element.label];
    if (spec == null) return null;
    final List<Object?> pair = (spec as List).cast<Object?>();
    return Position((pair[0] as num).toInt(), (pair[1] as num).toInt());
  }
}

// ---------------------------------------------------------------------------
// model / clipboard / diff entry carriers
// ---------------------------------------------------------------------------

class LineRange {
  LineRange(this.startLineNumber);

  int startLineNumber;
}

class DetailedLineRangeMapping {
  const DetailedLineRangeMapping(this.original);

  final LineRange original;
}

class ITextModel {
  const ITextModel();

  String getValueInRange(Range range) {
    final String text = _description(range);
    _replayState.getValueInRange.add(<String, Object?>{
      'range': _rangeMap(range),
      'value': text,
    });
    return text;
  }
}

class IClipboardService {
  const IClipboardService();

  void writeText(String text) {
    _replayState.clipboardWrites.add(text);
  }
}

class IEnableViewZoneCopySelectionOptions {
  const IEnableViewZoneCopySelectionOptions({
    required this.domNode,
    required this.renderLinesResult,
    required this.diffEntry,
    required this.originalModel,
    required this.clipboardService,
  });

  final _DomNode domNode;
  final RenderLinesResult renderLinesResult;
  final DetailedLineRangeMapping diffEntry;
  final ITextModel originalModel;
  final IClipboardService clipboardService;
}

// ---------------------------------------------------------------------------
// ported function
// ---------------------------------------------------------------------------

DisposableStore enableCopySelection(IEnableViewZoneCopySelectionOptions options) {
  final _DomNode domNode = options.domNode;
  final RenderLinesResult renderLinesResult = options.renderLinesResult;
  final DetailedLineRangeMapping diffEntry = options.diffEntry;
  final ITextModel originalModel = options.originalModel;
  final IClipboardService clipboardService = options.clipboardService;
  final DisposableStore viewZoneDisposable = DisposableStore();

  viewZoneDisposable.add(addDisposableListener(domNode, 'copy', (Object? e) {
    final _CopyEvent event = e! as _CopyEvent;
    event.preventDefault();
    final Selection? selection = domNode.ownerDocument.getSelection();
    if (selection == null || selection.rangeCount == 0) {
      return;
    }

    final _DomRange? domRange = selection.getRangeAt(0);
    if (domRange == null || domRange.collapsed) {
      return;
    }

    final _Container? startElement =
        domRange.startContainer.nodeType == Node.TEXT_NODE
            ? domRange.startContainer.parentElement
            : domRange.startContainer;
    final _Container? endElement =
        domRange.endContainer.nodeType == Node.TEXT_NODE
            ? domRange.endContainer.parentElement
            : domRange.endContainer;

    if (startElement == null || endElement == null) {
      return;
    }

    final Position? startPosition =
        renderLinesResult.getModelPositionAt(startElement, domRange.startOffset);
    final Position? endPosition =
        renderLinesResult.getModelPositionAt(endElement, domRange.endOffset);

    if (startPosition == null || endPosition == null) {
      return;
    }

    final int deltaLineNumber = diffEntry.original.startLineNumber - 1;
    final Position adjustedStart = startPosition.delta(deltaLineNumber);
    final Position adjustedEnd = endPosition.delta(deltaLineNumber);

    final Range range = adjustedEnd.isBefore(adjustedStart)
        ? Range.fromPositions(adjustedEnd, adjustedStart)
        : Range.fromPositions(adjustedStart, adjustedEnd);

    final String selectedText = originalModel.getValueInRange(range);
    clipboardService.writeText(selectedText);
  }));

  return viewZoneDisposable;
}

// ---------------------------------------------------------------------------
// replay configurators
// ---------------------------------------------------------------------------

class _ReplayState {
  Selection? selection;
  Map<String, dynamic> positions = <String, dynamic>{};
  int preventDefaultCount = 0;
  final List<Object?> positionQueries = <Object?>[];
  final List<Object?> rangeCreations = <Object?>[];
  final List<Object?> getValueInRange = <Object?>[];
  final List<Object?> clipboardWrites = <Object?>[];
}

_ReplayState _replayState = _ReplayState();

class _CopyEvent {
  void preventDefault() {
    _replayState.preventDefaultCount++;
  }
}

void _resetStep() {
  _replayState.preventDefaultCount = 0;
  _replayState.positionQueries.clear();
  _replayState.rangeCreations.clear();
  _replayState.getValueInRange.clear();
  _replayState.clipboardWrites.clear();
}

_Container? _mkContainer(Object? spec) {
  if (spec == null) return null;
  final Map<String, dynamic> map = (spec as Map).cast<String, dynamic>();
  return _Container(
    map['label'] as String,
    (map['nodeType'] as num?)?.toInt() ?? 1,
    map.containsKey('parentElement') ? _mkContainer(map['parentElement']) : null,
  );
}

_DomRange? _mkRange(Object? spec) {
  if (spec == null) return null;
  final Map<String, dynamic> map = (spec as Map).cast<String, dynamic>();
  return _DomRange(
    collapsed: map['collapsed'] == true,
    startContainer: _mkContainer(map['startContainer'])!,
    startOffset: (map['startOffset'] as num?)?.toInt() ?? 0,
    endContainer: _mkContainer(map['endContainer'])!,
    endOffset: (map['endOffset'] as num?)?.toInt() ?? 0,
  );
}

Selection? _mkSelection(Object? spec) {
  if (spec == null) return null;
  final Map<String, dynamic> map = (spec as Map).cast<String, dynamic>();
  return Selection(
    rangeCount: (map['rangeCount'] as num?)?.toInt() ?? 1,
    range: _mkRange(map['range']),
  );
}

Map<String, Object?> _snapshot(String label) {
  final Map<String, Object?> current = <String, Object?>{
    'label': label,
    'preventDefault': _replayState.preventDefaultCount,
    'positionQueries': _replayState.positionQueries.toList(),
    'rangeCreations': _replayState.rangeCreations.toList(),
    'getValueInRange': _replayState.getValueInRange.toList(),
    'clipboardWrites': _replayState.clipboardWrites.toList(),
    'listenerCount': _listeners.length,
  };
  _resetStep();
  return current;
}

void _applyStep(
  Map<String, dynamic> step,
  IEnableViewZoneCopySelectionOptions options,
) {
  if (step.containsKey('selection')) {
    _replayState.selection = _mkSelection(step['selection']);
  }
  if (step.containsKey('positions')) {
    _replayState.positions =
        (step['positions'] as Map<String, dynamic>?) ?? <String, dynamic>{};
  }
  if (step.containsKey('startLineNumber')) {
    options.diffEntry.original.startLineNumber =
        (step['startLineNumber'] as num).toInt();
  }
  final _CopyEvent event = _CopyEvent();
  for (final _Listener entry in _listeners.toList()) {
    if (entry.type == 'copy') entry.listener(event);
  }
}

Map<String, Object?> _runScenario(Map<String, dynamic> config) {
  final IEnableViewZoneCopySelectionOptions options =
      IEnableViewZoneCopySelectionOptions(
    domNode: _DomNode(config['domNode'] as String? ?? 'domNode'),
    renderLinesResult: const RenderLinesResult(),
    diffEntry: DetailedLineRangeMapping(
      LineRange((config['startLineNumber'] as num?)?.toInt() ?? 1),
    ),
    originalModel: const ITextModel(),
    clipboardService: const IClipboardService(),
  );
  _replayState.selection = _mkSelection(config['selection']);
  _replayState.positions =
      (config['positions'] as Map<String, dynamic>?) ?? <String, dynamic>{};
  final DisposableStore store = enableCopySelection(options);

  final List<Object?> snapshots = <Object?>[_snapshot('init')];
  for (final Object? rawStep
      in (config['steps'] as List<Object?>?) ?? <Object?>[]) {
    final Map<String, dynamic> step = (rawStep as Map).cast<String, dynamic>();
    _applyStep(step, options);
    snapshots.add(_snapshot(step['label'] as String));
  }

  final int registrations = store.items.length;
  store.dispose();
  return <String, Object?>{
    'snapshots': snapshots,
    'registrations': registrations,
    'disposed': store.items.isEmpty,
    'listenersAfterDispose': _listeners.length,
  };
}

Map<String, Object?> replayScenario(
  String category,
  Map<String, dynamic> config,
) {
  _listeners.clear();
  _replayState = _ReplayState();
  switch (category) {
    case 'meta':
      return <String, Object?>{
        'exports': <Object?>['enableCopySelection'],
      };
    case 'scenario':
      return _runScenario(config);
    default:
      throw StateError('unknown category $category');
  }
}
