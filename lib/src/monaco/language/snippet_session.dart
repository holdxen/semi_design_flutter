// A minimal snippet insertion session: insert the parsed snippet text, track its
// placeholders with model tracked ranges, and let the host navigate Tab stops.
//
// Tracking ranges (rather than fixed offsets) means typing inside a placeholder
// moves later stops correctly. Repeated stops are selected together so that
// existing multi-cursor input can edit them in a single operation.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/interval_tree.dart' show TrackedRangeStickiness;
import '../textbuffer/range.dart';
import '../textbuffer/selection.dart';
import 'snippet.dart';

class SnippetSession {
  SnippetSession({required this.controller, required this.snippet});

  factory SnippetSession.fromSource({
    required MonacoEditorController controller,
    required String source,
    Map<String, String> variables = const <String, String>{},
  }) {
    return SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(source, variables: variables),
    );
  }

  final MonacoEditorController controller;
  final Snippet snippet;

  final List<int> _orderedStops = <int>[];
  final Map<int, List<String>> _trackedIds = <int, List<String>>{};
  int _active = -1;
  bool _started = false;
  bool _finished = false;

  bool get isActive => _started && !_finished;
  int get activeStopIndex => _active >= 0 && _active < _orderedStops.length
      ? _orderedStops[_active]
      : -1;

  bool start() {
    if (_started) return true;
    _started = true;
    final Selection primary = controller.primarySelection;
    final int anchor = controller.model.getOffsetAt(
      primary.startLineNumber,
      primary.startColumn,
    );
    final int extent = controller.model.getOffsetAt(
      primary.endLineNumber,
      primary.endColumn,
    );
    final int selectionStart = anchor <= extent ? anchor : extent;
    final int selectionEnd = anchor <= extent ? extent : anchor;
    final String value = controller.value;
    final String next =
        value.substring(0, selectionStart) +
        snippet.text +
        value.substring(selectionEnd);
    controller.applyTextInput(
      next,
      selectionAnchorOffset: selectionStart + snippet.text.length,
      selectionExtentOffset: selectionStart + snippet.text.length,
      closeUndoGroup: true,
    );

    final List<int> indices = <int>{
      for (final SnippetTabStop stop in snippet.tabStops) stop.index,
    }.toList();
    _orderedStops
      ..clear()
      ..addAll(indices.where((int i) => i > 0).toList()..sort())
      ..addAll(indices.contains(0) ? <int>[0] : const <int>[]);

    final Map<int, int> occurrences = <int, int>{};
    for (final SnippetTabStop stop in snippet.tabStops) {
      final int index = stop.index;
      final int start = selectionStart + stop.start;
      final int end = selectionStart + stop.end;
      final int occurrence = occurrences.update(
        index,
        (int count) => count + 1,
        ifAbsent: () => 0,
      );
      final String? actualId = controller.model.setTrackedRange(
        'snippet-stop-$index-$occurrence',
        _rangeFromOffsets(controller, start, end),
        TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges,
      );
      if (actualId != null) {
        _trackedIds.putIfAbsent(index, () => <String>[]).add(actualId);
      }
    }
    if (_orderedStops.isEmpty) {
      _finished = true;
      return true;
    }
    _active = 0;
    _selectCurrent();
    return true;
  }

  bool next() {
    if (!isActive) return false;
    if (_active + 1 >= _orderedStops.length) {
      finish();
      return false;
    }
    _active++;
    _selectCurrent();
    return true;
  }

  bool previous() {
    if (!isActive || _active <= 0) return false;
    _active--;
    _selectCurrent();
    return true;
  }

  void _selectCurrent() {
    final int index = activeStopIndex;
    if (index < 0) return;
    final List<Selection> selections = <Selection>[];
    for (final String id in _trackedIds[index] ?? const <String>[]) {
      final Range? range = controller.model.getTrackedRange(id);
      if (range == null) continue;
      selections.add(
        Selection(
          range.startLineNumber,
          range.startColumn,
          range.endLineNumber,
          range.endColumn,
        ),
      );
    }
    if (selections.isNotEmpty) controller.setSelections(selections);
  }

  /// Ends the session and removes the tracked placeholder ranges.
  void finish() {
    if (_finished) return;
    _finished = true;
    for (final List<String> ids in _trackedIds.values) {
      for (final String id in ids) {
        controller.model.setTrackedRange(id, null, 0);
      }
    }
    _trackedIds.clear();
    _orderedStops.clear();
    _active = -1;
  }

  void dispose() => finish();
}

// Kept as a function (rather than importing Range at every call site) so the
// session can convert offsets without exposing intermediate positions.
Range _rangeFromOffsets(MonacoEditorController controller, int start, int end) {
  final a = controller.model.getPositionAt(start);
  final b = controller.model.getPositionAt(end);
  return Range(a.lineNumber, a.column, b.lineNumber, b.column);
}
