// Snippet insertion session.
//
// Port of the snippet-session behavior of VS Code
// `src/vs/editor/contrib/snippet/browser/snippetSession.ts` (`OneSnippet` +
// `SnippetSession`, checkout `bfbf12b35b9`, 1.148.0), narrowed to this editor's
// single-cursor controller contract:
//
//  * `start` inserts the expanded snippet text, appends a final tab stop when
//    the snippet uses placeholders but has none (upstream insertion parses with
//    `insertFinalTabstop: true`), registers a tracked range per placeholder
//    occurrence and selects the first tab-stop group.
//  * Repeated indices (`$1 … $1`) are one group. Selecting it puts a cursor on
//    every occurrence, so typing into the group keeps the mirrors in sync
//    (upstream "snippets, repeated tabstops" / "typing").
//  * Leaving a group applies its placeholder transforms
//    (`${1/regex/format/options}`) to the current placeholder text, like
//    upstream `OneSnippet.move` (upstream "snippets, transform" and #96545).
//  * `next`/`previous` navigate index groups with the final tab stop last
//    (upstream `Placeholder.compareByIndex` + `groupBy`).
//  * Choices (`${1|a,b|}`) expose their options; `chooseOption` applies one the
//    way the upstream choice completion item does (replace the active
//    placeholder range with the option text).
//
// Known gaps (they need editor/suggest layers outside this file):
//  * Upstream keeps snippet mode active at the last placeholder and lets Tab
//    fall through to indentation; here `next()` from the last group finishes the
//    session, which is what this controller's Tab handler expects.
//  * `SnippetSession.adjustWhitespace` (multi-line indentation normalization),
//    the choice suggest widget (`snippetController2`) and nested snippet
//    `merge` are not ported.
//  * Placeholder decoration stickiness switching (active vs inactive) and
//    overtyping capture are not ported; all tracked ranges use
//    `alwaysGrowsWhenTypingAtEdges`.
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

  final Map<int, List<_SnippetOccurrence>> _groups =
      <int, List<_SnippetOccurrence>>{};
  final List<int> _orderedStops = <int>[];
  int _active = -1;
  bool _started = false;
  bool _finished = false;

  bool get isActive => _started && !_finished;

  /// One past the first tab-stop group (`OneSnippet.isAtFirstPlaceholder`).
  bool get isAtFirstPlaceholder => _active <= 0;

  /// The final tab-stop group is active (`OneSnippet.isAtLastPlaceholder`).
  bool get isAtLastPlaceholder =>
      _orderedStops.isNotEmpty && _active == _orderedStops.length - 1;

  int get activeStopIndex => _active >= 0 && _active < _orderedStops.length
      ? _orderedStops[_active]
      : -1;

  /// How many placeholder occurrences the active group selects.
  int get activePlaceholderCount => activeStopIndex < 0
      ? 0
      : (_groups[activeStopIndex]?.length ?? 0);

  /// Whether the snippet contains any choice placeholder
  /// (`OneSnippet.hasChoice`).
  bool get hasChoice =>
      snippet.tabStops.any((SnippetTabStop stop) => stop.choices.isNotEmpty);

  /// The options of the active group's first placeholder, like upstream
  /// `OneSnippet.activeChoice` (which only looks at the group's first
  /// placeholder).
  List<String> get activeChoices {
    final List<_SnippetOccurrence>? occurrences = _groups[activeStopIndex];
    if (occurrences == null || occurrences.isEmpty) return const <String>[];
    return occurrences.first.choices;
  }

  /// The range of the active group's first placeholder, if it is a choice.
  Range? get activeChoiceRange {
    final List<_SnippetOccurrence>? occurrences = _groups[activeStopIndex];
    if (occurrences == null || occurrences.isEmpty) return null;
    if (occurrences.first.choices.isEmpty) return null;
    return _trackedRange(occurrences.first);
  }

  /// Inserts the snippet at the primary selection and starts the session.
  bool start() {
    if (_started) return true;
    _started = true;

    // Upstream insertion parses the template with `insertFinalTabstop: true`,
    // so a snippet that uses placeholders always ends in a final tab stop.
    final List<SnippetTabStop> stops = snippet.tabStops.toList();
    if (stops.isNotEmpty &&
        !stops.any((SnippetTabStop stop) => stop.index == 0)) {
      stops.add(
        SnippetTabStop(
          index: 0,
          start: snippet.text.length,
          end: snippet.text.length,
        ),
      );
    }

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
    final int caretAfter = selectionStart + snippet.text.length;
    controller.applyTextInput(
      next,
      selectionAnchorOffset: caretAfter,
      selectionExtentOffset: caretAfter,
      closeUndoGroup: true,
    );

    final Set<int> indices = <int>{};
    final Map<int, int> occurrenceCount = <int, int>{};
    for (final SnippetTabStop stop in stops) {
      final int index = stop.index;
      indices.add(index);
      final int occurrence = occurrenceCount.update(
        index,
        (int count) => count + 1,
        ifAbsent: () => 0,
      );
      final String? id = controller.model.setTrackedRange(
        'snippet-stop-$index-$occurrence',
        _rangeFromOffsets(controller, selectionStart + stop.start,
            selectionStart + stop.end),
        TrackedRangeStickiness.neverGrowsWhenTypingAtEdges,
      );
      _groups.putIfAbsent(index, () => <_SnippetOccurrence>[]).add(
        _SnippetOccurrence(
          trackedId: id,
          transform: stop.transform,
          choices: stop.choices,
        ),
      );
    }

    _orderedStops
      ..clear()
      ..addAll(indices.where((int index) => index > 0).toList()..sort())
      ..addAll(indices.contains(0) ? <int>[0] : const <int>[]);

    if (_orderedStops.isEmpty) {
      _finished = true;
      return true;
    }
    _active = 0;
    _selectCurrent();
    return true;
  }

  /// Moves to the next tab-stop group. Returns false when the last group was
  /// already active; the session is finished in that case.
  bool next() {
    if (!isActive) return false;
    _applyTransforms();
    if (_active + 1 >= _orderedStops.length) {
      finish();
      return false;
    }
    _active++;
    _selectCurrent();
    return true;
  }

  /// Moves back to the previous tab-stop group.
  bool previous() {
    if (!isActive || _active <= 0) return false;
    _applyTransforms();
    _active--;
    _selectCurrent();
    return true;
  }

  /// Applies [value] to the active choice placeholder, like accepting the
  /// matching choice completion item upstream (replace the range with the
  /// option text). Returns false when the value is not one of the options.
  bool chooseOption(String value) {
    if (!isActive) return false;
    final List<_SnippetOccurrence>? occurrences = _groups[activeStopIndex];
    if (occurrences == null || occurrences.isEmpty) return false;
    final _SnippetOccurrence occurrence = occurrences.first;
    if (!occurrence.choices.contains(value)) return false;
    final Range? range = _trackedRange(occurrence);
    if (range == null) return false;
    final int start = controller.model.getOffsetAt(
      range.startLineNumber,
      range.startColumn,
    );
    final int end = controller.model.getOffsetAt(
      range.endLineNumber,
      range.endColumn,
    );
    if (start < 0 || end > controller.value.length || start > end) return false;
    final String next = controller.value.replaceRange(start, end, value);
    controller.applyTextInput(
      next,
      selectionAnchorOffset: start + value.length,
      selectionExtentOffset: start + value.length,
      closeUndoGroup: true,
    );
    _selectCurrent();
    return true;
  }

  /// Applies the transforms of the active placeholder group to the current
  /// placeholder text (upstream `OneSnippet.move`).
  void _applyTransforms() {
    final int index = activeStopIndex;
    final List<_SnippetOccurrence>? occurrences = _groups[index];
    if (occurrences == null) return;
    final String value = controller.value;
    final List<_SnippetEdit> edits = <_SnippetEdit>[];
    // ignore: avoid_print
    print('DEBUG group=$index occurrences=${occurrences.length} transforms=${occurrences.map((_SnippetOccurrence o) => o.transform?.toTextmateString()).toList()} value=[$value]');
    for (final _SnippetOccurrence occurrence in occurrences) {
      final SnippetTransform? transform = occurrence.transform;
      if (transform == null) continue;
      final Range? range = _trackedRange(occurrence);
      if (range == null) continue;
      final int start = controller.model.getOffsetAt(
        range.startLineNumber,
        range.startColumn,
      );
      final int end = controller.model.getOffsetAt(
        range.endLineNumber,
        range.endColumn,
      );
      if (start < 0 || end > value.length || start > end) continue;
      final String current = value.substring(start, end);
      final String resolved = transform.resolve(current);
      if (resolved == current) continue;
      edits.add(_SnippetEdit(start: start, end: end, text: resolved));
    }
    // Apply right-to-left so the offsets of earlier edits stay valid.
    edits.sort(
      (_SnippetEdit a, _SnippetEdit b) => b.start.compareTo(a.start),
    );
    for (int i = 0; i < edits.length; i++) {
      final _SnippetEdit edit = edits[i];
      final String value = controller.value;
      final int start = edit.start.clamp(0, value.length);
      final int end = edit.end.clamp(start, value.length);
      final String next = value.replaceRange(start, end, edit.text);
      final int caret = start + edit.text.length;
      controller.applyTextInput(
        next,
        selectionAnchorOffset: caret,
        selectionExtentOffset: caret,
        closeUndoGroup: i == edits.length - 1,
      );
    }
  }

  void _selectCurrent() {
    final int index = activeStopIndex;
    if (index < 0) return;
    final List<Selection> selections = <Selection>[];
    for (final _SnippetOccurrence occurrence
        in _groups[index] ?? const <_SnippetOccurrence>[]) {
      final Range? range = _trackedRange(occurrence);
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
    // Upstream switches decoration stickiness: only the active tab stop grows
    // when typing at its edges (`OneSnippet._decor.active`), while the final
    // tab stop and every inactive placeholder use
    // `NeverGrowsWhenTypingAtEdges` (`.activeFinal` / `.inactive*`).
    for (final MapEntry<int, List<_SnippetOccurrence>> group in _groups.entries) {
      final bool isActive = group.key == index && group.key != 0;
      for (final _SnippetOccurrence occurrence in group.value) {
        final String? id = occurrence.trackedId;
        if (id == null) continue;
        final Range? range = controller.model.getTrackedRange(id);
        if (range == null) continue;
        controller.model.setTrackedRange(
          id,
          range,
          isActive
              ? TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges
              : TrackedRangeStickiness.neverGrowsWhenTypingAtEdges,
        );
      }
    }
    if (selections.isNotEmpty) controller.setSelections(selections);
  }

  Range? _trackedRange(_SnippetOccurrence occurrence) {
    final String? id = occurrence.trackedId;
    if (id == null) return null;
    return controller.model.getTrackedRange(id);
  }

  /// Ends the session and removes the tracked placeholder ranges.
  void finish() {
    if (_finished) return;
    _finished = true;
    for (final List<_SnippetOccurrence> occurrences in _groups.values) {
      for (final _SnippetOccurrence occurrence in occurrences) {
        final String? id = occurrence.trackedId;
        if (id != null) controller.model.setTrackedRange(id, null, 0);
      }
    }
    _groups.clear();
    _orderedStops.clear();
    _active = -1;
  }

  void dispose() => finish();
}

class _SnippetOccurrence {
  const _SnippetOccurrence({
    required this.trackedId,
    required this.transform,
    required this.choices,
  });

  final String? trackedId;
  final SnippetTransform? transform;
  final List<String> choices;
}

class _SnippetEdit {
  const _SnippetEdit({
    required this.start,
    required this.end,
    required this.text,
  });

  final int start;
  final int end;
  final String text;
}

// Kept as a function (rather than importing Range at every call site) so the
// session can convert offsets without exposing intermediate positions.
Range _rangeFromOffsets(MonacoEditorController controller, int start, int end) {
  final a = controller.model.getPositionAt(start);
  final b = controller.model.getPositionAt(end);
  return Range(a.lineNumber, a.column, b.lineNumber, b.column);
}
