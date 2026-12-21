// Snippet insertion session.
//
// Port of the snippet-session behavior of VS Code
// `src/vs/editor/contrib/snippet/browser/snippetSession.ts` (`OneSnippet` +
// `SnippetSession`, checkout `bfbf12b35b9`, 1.148.0), narrowed to this editor's
// single-cursor controller contract:
//
//  * `start` inserts the expanded snippet text, appends a final tab stop when
//    the snippet uses placeholders but has none (upstream insertion parses with
//    `insertFinalTabstop: true`), registers one tracked range per placeholder
//    occurrence and selects the first tab-stop group.
//  * Repeated indices (`$1 … $1`) are one group. Selecting it selects every
//    occurrence, so typing into the group keeps the mirrors in sync (upstream
//    "snippets, repeated tabstops").
//  * Leaving a group applies its placeholder transforms
//    (`${1/regex/format/options}`) to the current placeholder text, like
//    upstream `OneSnippet.move` (upstream "snippets, transform", #96545).
//  * `next`/`previous` navigate index groups with the final tab stop last
//    (upstream `Placeholder.compareByIndex` + `groupBy`).
//  * Choices (`${1|a,b|}`) expose their options; `chooseOption` applies one the
//    way the upstream choice completion item does (replace the active
//    placeholder range with the option text).
//
// Placeholder ranges are tracked with the upstream decoration semantics: the
// active tab stop uses `AlwaysGrowsWhenTypingAtEdges`, the final tab stop and
// every inactive placeholder use `NeverGrowsWhenTypingAtEdges` (upstream
// `OneSnippet._decor`), and edits are mapped like `nodeAcceptEdit` from
// `textbuffer/interval_tree.dart`. Tracking is done here (rather than with
// controller tracked decorations) so that typing over a multi-cursor mirrored
// group still grows the placeholder ranges like upstream decorations do.
//
// Known gaps (they need editor/suggest layers outside this file):
//  * Upstream keeps snippet mode active at the last placeholder and lets Tab
//    fall through to indentation; here `next()` from the last group finishes the
//    session, which is what this controller's Tab handler expects.
//  * The choice suggest widget (`snippetController2`), nested snippet `merge`
//    and overtyping capture are not ported.
//
// Ported here: `SnippetSession.adjustWhitespace` (multi-line indentation
// normalization, upstream `snippetSession.ts:427-478`) through the static
// [SnippetSession.adjustWhitespace] and `start()`, and `OneSnippet.move`'s
// re-indentation of multiline transform output (`snippetSession.ts:105-121`)
// through the line leading whitespace stored on the session at insertion.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/indentation.dart' show normalizeIndentation;
import '../textbuffer/model_types.dart' show getLeadingWhitespace;
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import '../textbuffer/selection.dart';
import 'snippet.dart';

class SnippetSession {
  // Public parameter name follows upstream `ISnippetSessionInsertOptions`;
  // the lint's private initializing formal would require an underscore
  // parameter name, and the static method below already uses the upstream
  // `adjustWhitespace` name.
  SnippetSession({
    required this.controller,
    required this.snippet,
    bool adjustWhitespace = true,
  })  :
        // ignore: prefer_initializing_formals
        _adjustWhitespace = adjustWhitespace;

  factory SnippetSession.fromSource({
    required MonacoEditorController controller,
    required String source,
    Map<String, String> variables = const <String, String>{},
    bool adjustWhitespace = true,
  }) {
    return SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(source, variables: variables),
      adjustWhitespace: adjustWhitespace,
    );
  }

  final MonacoEditorController controller;
  Snippet snippet;

  /// Upstream `ISnippetSessionInsertOptions.adjustWhitespace` (default true).
  final bool _adjustWhitespace;

  final Map<int, List<_SnippetOccurrence>> _groups =
      <int, List<_SnippetOccurrence>>{};
  final List<int> _orderedStops = <int>[];
  void Function(DocumentContentChangedEvent event)? _contentListener;
  String _snippetLineLeadingWhitespace = '';
  int _active = -1;
  bool _started = false;
  bool _finished = false;

  bool get isActive => _started && !_finished;

  /// `OneSnippet.isAtFirstPlaceholder`: no group, or the first one is active.
  bool get isAtFirstPlaceholder => _active <= 0;

  /// `OneSnippet.isAtLastPlaceholder`: the final tab-stop group is active.
  bool get isAtLastPlaceholder =>
      _orderedStops.isNotEmpty && _active == _orderedStops.length - 1;

  int get activeStopIndex => _active >= 0 && _active < _orderedStops.length
      ? _orderedStops[_active]
      : -1;

  /// How many placeholder occurrences the active group selects.
  int get activePlaceholderCount =>
      activeStopIndex < 0 ? 0 : (_groups[activeStopIndex]?.length ?? 0);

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
    return _rangeOf(occurrences.first.range);
  }

  /// Port of upstream `SnippetSession.adjustWhitespace(model, position,
  /// adjustIndentation, snippet)` (`snippetSession.ts:427-478`).
  ///
  /// Normalizes the multiline text of [snippet] for insertion at [position]:
  /// text after a line break is indented with the line's leading whitespace
  /// and all leading whitespace is converted per the controller's `tabSize` /
  /// `insertSpaces` (the model's `normalizeIndentation`). Returns the adjusted
  /// snippet; [snippet] itself is not changed. See [adjustSnippetWhitespace].
  static Snippet adjustWhitespace(
    MonacoEditorController controller,
    Position position,
    bool adjustIndentation,
    Snippet snippet,
  ) {
    final String line = controller.model.getLineContent(position.lineNumber);
    final String lineLeadingWhitespace =
        getLeadingWhitespace(line, 0, position.column - 1);
    return adjustSnippetWhitespace(
      snippet,
      lineLeadingWhitespace: lineLeadingWhitespace,
      tabSize: controller.tabSize,
      insertSpaces: controller.insertSpaces,
      eol: controller.model.getEOL(),
      adjustIndentation: adjustIndentation,
    );
  }

  /// Inserts the snippet at the primary selection and starts the session.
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
    final Position insertionPosition = controller.model.getPositionAt(
      selectionStart,
    );

    // Upstream `SnippetSession.adjustWhitespace` returns the insertion line's
    // leading whitespace and `OneSnippet` stores it as
    // `_snippetLineLeadingWhitespace` (`snippetSession.ts:427-478, 46, 583`).
    // It is derived from the line content no matter whether the snippet's own
    // text is adjusted; `OneSnippet.move` later uses it to re-indent multiline
    // transform output (`snippetSession.ts:105-118`).
    final String insertionLine = controller.model.getLineContent(
      insertionPosition.lineNumber,
    );
    _snippetLineLeadingWhitespace = getLeadingWhitespace(
      insertionLine,
      0,
      insertionPosition.column - 1,
    );

    // Upstream parses, then calls `adjustWhitespace` before resolving
    // variables and before the insertion edit. The snippet here was already
    // parsed with its variables resolved; `adjustSnippetWhitespace` replays
    // the normalization from the retained unresolved marker tree.
    if (_adjustWhitespace) {
      snippet = SnippetSession.adjustWhitespace(
        controller,
        insertionPosition,
        true,
        snippet,
      );
    }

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
      occurrenceCount.update(
        index,
        (int count) => count + 1,
        ifAbsent: () => 0,
      );
      _groups.putIfAbsent(index, () => <_SnippetOccurrence>[]).add(
        _SnippetOccurrence(
          range: _SnippetRange(
            start: selectionStart + stop.start,
            end: selectionStart + stop.end,
          ),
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
    // Placeholder tracking starts after the insertion edit.
    _contentListener = _handleContentChanged;
    controller.model.addContentListener(_contentListener!);
    _active = 0;
    _refreshStickiness();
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
    _refreshStickiness();
    _selectCurrent();
    return true;
  }

  /// Moves back to the previous tab-stop group.
  bool previous() {
    if (!isActive || _active <= 0) return false;
    _applyTransforms();
    _active--;
    _refreshStickiness();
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
    final _SnippetRange range = occurrence.range;
    if (range.start < 0 ||
        range.end > controller.value.length ||
        range.start > range.end) {
      return false;
    }
    final int start = range.start;
    final int end = range.end;
    // Collapse the selection onto the placeholder first: the controller mirrors
    // platform edits to every cursor, and this is a session edit, not typing.
    controller.setSelections(<Selection>[
      _selectionFromOffsets(controller, start, start),
    ]);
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
    final List<_SnippetOccurrence>? occurrences = _groups[activeStopIndex];
    if (occurrences == null) return;
    final String value = controller.value;
    final List<_SnippetEdit> edits = <_SnippetEdit>[];
    for (final _SnippetOccurrence occurrence in occurrences) {
      final SnippetTransform? transform = occurrence.transform;
      if (transform == null) continue;
      final _SnippetRange range = occurrence.range;
      if (range.start < 0 ||
          range.end > value.length ||
          range.start > range.end) {
        continue;
      }
      final String current = value.substring(range.start, range.end);
      final String resolved = transform.resolve(current);
      final List<String> lines = resolved.split(_lineBreakRegExp);
      // Upstream `OneSnippet.move` fixes the indentation of every line after
      // the first: `model.normalizeIndentation(this._snippetLineLeadingWhitespace
      // + transformedValueLines[i])`, then joins with `model.getEOL()`
      // (`snippetSession.ts:113-118`). It does not run `adjustWhitespace` again.
      for (int i = 1; i < lines.length; i++) {
        lines[i] = normalizeIndentation(
          _snippetLineLeadingWhitespace + lines[i],
          controller.tabSize,
          controller.insertSpaces,
        );
      }
      final String text = lines.join(controller.model.getEOL());
      if (text == current) continue;
      edits.add(_SnippetEdit(start: range.start, end: range.end, text: text));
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
      // Collapse the selection so this edit is not mirrored to other cursors.
      controller.setSelections(<Selection>[
        _selectionFromOffsets(controller, start, start),
      ]);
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

  /// Upstream decoration stickiness: all occurrences of the active group grow
  /// when typing at their edges, except the final tab stop; everything else
  /// never grows (`OneSnippet._decor.active` / `.activeFinal` / `.inactive*`).
  void _refreshStickiness() {
    final int index = activeStopIndex;
    for (final MapEntry<int, List<_SnippetOccurrence>> group
        in _groups.entries) {
      final bool active = group.key == index && group.key != 0;
      for (final _SnippetOccurrence occurrence in group.value) {
        occurrence.range.alwaysGrows = active;
      }
    }
  }

  void _selectCurrent() {
    final int index = activeStopIndex;
    if (index < 0) return;
    final List<_SnippetOccurrence>? occurrences = _groups[index];
    if (occurrences == null || occurrences.isEmpty) return;
    final List<Selection> selections = <Selection>[
      for (final _SnippetOccurrence occurrence in occurrences)
        _selectionFromOffsets(
          controller,
          occurrence.range.start,
          occurrence.range.end,
        ),
    ];
    controller.setSelections(selections);
  }

  /// Maps every tracked placeholder range through one content-change batch,
  /// with the upstream decoration stickiness (see `nodeAcceptEdit`).
  void _handleContentChanged(DocumentContentChangedEvent event) {
    if (event.changes.isEmpty) return;
    final List<DocumentContentChange> changes =
        List<DocumentContentChange>.of(event.changes)
          ..sort(
            (DocumentContentChange a, DocumentContentChange b) =>
                a.rangeOffset.compareTo(b.rangeOffset),
          );
    int delta = 0;
    for (final DocumentContentChange change in changes) {
      final int start = change.rangeOffset + delta;
      final int end = start + change.rangeLength;
      final int textLength = change.text.length;
      for (final List<_SnippetOccurrence> occurrences in _groups.values) {
        for (final _SnippetOccurrence occurrence in occurrences) {
          _acceptEdit(occurrence.range, start, end, textLength);
        }
      }
      delta += textLength - change.rangeLength;
    }
  }

  /// Port of upstream `nodeAcceptEdit` for a plain offset range.
  void _acceptEdit(_SnippetRange range, int start, int end, int textLength) {
    const int markerDefined = 0;
    const int forceStay = 2;

    final bool startStickToPreviousCharacter = range.alwaysGrows;
    final bool endStickToPreviousCharacter = !range.alwaysGrows;

    final int deletingCount = end - start;
    final int insertingCount = textLength;
    final int commonLength = deletingCount > insertingCount
        ? insertingCount
        : deletingCount;

    final int nodeStart = range.start;
    final int nodeEnd = range.end;

    bool startDone = false;
    bool endDone = false;

    // Handle start of range.
    final int moveSemantics = deletingCount > 0 ? forceStay : markerDefined;
    if (_adjustMarker(
      nodeStart,
      startStickToPreviousCharacter,
      start,
      moveSemantics,
    )) {
      startDone = true;
    }
    if (_adjustMarker(
      nodeEnd,
      endStickToPreviousCharacter,
      start,
      moveSemantics,
    )) {
      endDone = true;
    }

    if (commonLength > 0) {
      final int commonSemantics =
          deletingCount > insertingCount ? forceStay : markerDefined;
      if (!startDone &&
          _adjustMarker(
            nodeStart,
            startStickToPreviousCharacter,
            start + commonLength,
            commonSemantics,
          )) {
        startDone = true;
      }
      if (!endDone &&
          _adjustMarker(
            nodeEnd,
            endStickToPreviousCharacter,
            start + commonLength,
            commonSemantics,
          )) {
        endDone = true;
      }
    }

    if (!startDone &&
        _adjustMarker(
          nodeStart,
          startStickToPreviousCharacter,
          end,
          markerDefined,
        )) {
      range.start = start + insertingCount;
      startDone = true;
    }
    if (!endDone &&
        _adjustMarker(
          nodeEnd,
          endStickToPreviousCharacter,
          end,
          markerDefined,
        )) {
      range.end = start + insertingCount;
      endDone = true;
    }

    final int deltaColumn = insertingCount - deletingCount;
    if (!startDone) {
      final int value = nodeStart + deltaColumn;
      range.start = value < 0 ? 0 : value;
    }
    if (!endDone) {
      final int value = nodeEnd + deltaColumn;
      range.end = value < 0 ? 0 : value;
    }

    if (range.start > range.end) {
      range.end = range.start;
    }
  }

  bool _adjustMarker(
    int markerOffset,
    bool stickToPreviousCharacter,
    int checkOffset,
    int moveSemantics,
  ) {
    if (markerOffset < checkOffset) return true;
    if (markerOffset > checkOffset) return false;
    if (moveSemantics == 1) return false; // forceMove
    if (moveSemantics == 2) return true; // forceStay
    return stickToPreviousCharacter;
  }

  Range _rangeOf(_SnippetRange range) => _rangeFromOffsets(
        controller,
        range.start,
        range.end,
      );

  /// Ends the session and stops tracking placeholder ranges.
  void finish() {
    if (_finished) return;
    _finished = true;
    final void Function(DocumentContentChangedEvent event)? listener =
        _contentListener;
    if (listener != null) {
      controller.model.removeContentListener(listener);
      _contentListener = null;
    }
    _groups.clear();
    _orderedStops.clear();
    _active = -1;
  }

  void dispose() => finish();
}

class _SnippetOccurrence {
  _SnippetOccurrence({
    required this.range,
    required this.transform,
    required this.choices,
  });

  final _SnippetRange range;
  final SnippetTransform? transform;
  final List<String> choices;
}

class _SnippetRange {
  _SnippetRange({required this.start, required this.end});

  int start;
  int end;

  /// Upstream decoration stickiness (`AlwaysGrowsWhenTypingAtEdges` when true,
  /// otherwise `NeverGrowsWhenTypingAtEdges`).
  bool alwaysGrows = false;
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

final RegExp _lineBreakRegExp = RegExp(r'\r\n|\r|\n');

// Kept as functions (rather than importing Range at every call site) so the
// session can convert offsets without exposing intermediate positions.
Range _rangeFromOffsets(MonacoEditorController controller, int start, int end) {
  final a = controller.model.getPositionAt(start);
  final b = controller.model.getPositionAt(end);
  return Range(a.lineNumber, a.column, b.lineNumber, b.column);
}

Selection _selectionFromOffsets(
  MonacoEditorController controller,
  int start,
  int end,
) {
  final a = controller.model.getPositionAt(start);
  final b = controller.model.getPositionAt(end);
  return Selection(a.lineNumber, a.column, b.lineNumber, b.column);
}
