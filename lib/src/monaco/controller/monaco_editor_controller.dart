// The controller: one place that owns a document, its cursors, options and
// commands. Widgets listen to it; commands mutate the model through it; the
// input bridge (M2) and the view layer both talk to this interface.
//
// Deliberately pure Dart: no Flutter imports, so cursor/command/document rules
// can be tested without a WidgetTester and reused by any host.
//
// Porting notes:
//  * The public shape follows docs/monaco_editor_api.md (M0). Internal classes
//    are private so the API surface stays reviewable.
//  * Cursor moves are routed through `CursorMove` (ported from
//    `common/cursor/cursorMoveCommands.ts`) and a `CursorCollection`.
//  * Model edits restore cursor state through the existing Document undo stack;
//    the Document reports post-edit/undo selection in its content event.

import '../textbuffer/document.dart';
import '../textbuffer/model_types.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import '../textbuffer/selection.dart';
import 'cursor_collection.dart';
import 'cursor_movement.dart';
import 'editor_options.dart';

/// A controller change notification. At least one flag is true.
final class MonacoEditorChange {
  const MonacoEditorChange({
    this.content = false,
    this.selection = false,
    this.options = false,
    this.language = false,
    this.userInitiated = false,
  });

  final bool content;
  final bool selection;
  final bool options;
  final bool language;
  /// True when the change was produced by a command dispatched through
  /// [executeCommand] (keyboard input, actions), false for programmatic
  /// controller mutations such as the `value` setter.
  final bool userInitiated;

  @override
  String toString() => 'MonacoEditorChange(content: $content, '
      'selection: $selection, options: $options, language: $language, '
      'userInitiated: $userInitiated)';
}

typedef MonacoEditorListener = void Function(MonacoEditorChange change);

/// Executes a registered command with the optional argument.
typedef MonacoEditorCommandHandler = void Function(Object? argument);

/// Public editor controller. Obtain one with the factory constructor.
abstract interface class MonacoEditorController {
  factory MonacoEditorController({
    String? text,
    String languageId = 'plaintext',
    MonacoEditorOptions options = const MonacoEditorOptions(),
    Document? model,
  }) {
    return _MonacoEditorController(
      text: text,
      languageId: languageId,
      options: options,
      model: model,
    );
  }

  /// The document being edited. Externally supplied models stay caller-owned.
  Document get model;

  /// Full text. Setting it applies the smallest common-prefix/suffix edit,
  /// closes the undo group, and preserves/clamps the current selections.
  String get value;
  set value(String value);

  String get languageId;
  set languageId(String value);

  MonacoEditorOptions get options;
  set options(MonacoEditorOptions value);

  bool get readOnly;

  /// Primary cursor (the first selection).
  Selection get primarySelection;

  /// All cursors, primary first.
  List<Selection> get selections;
  void setSelections(List<Selection> selections);

  bool get canUndo;
  bool get canRedo;
  void undo();
  void redo();

  /// Applies text coming from the platform input client (M2).
  ///
  /// [newText] is the full document text after the platform edit;
  /// [selectionAnchorOffset]/[selectionExtentOffset] are UTF-16 offsets in
  /// [newText]. Only the changed middle is applied to the model, and the edit
  /// is marked user-initiated. Consecutive calls append to the open undo group
  /// unless [closeUndoGroup] is true. Returns whether the document changed.
  bool applyTextInput(
    String newText, {
    required int selectionAnchorOffset,
    required int selectionExtentOffset,
    bool closeUndoGroup = false,
  });

  /// Runs a registered command. Unknown or read-only-blocked commands return
  /// false; known commands that ran (even when the cursor could not move)
  /// return true.
  bool executeCommand(String id, [Object? argument]);

  void addListener(MonacoEditorListener listener);
  void removeListener(MonacoEditorListener listener);

  /// Releases the listener, commands, cursors and (if internally created) the
  /// document. An externally supplied document is not disposed.
  void dispose();
}

class _CommandEntry {
  const _CommandEntry(this.handler, {required this.allowReadOnly});

  final MonacoEditorCommandHandler handler;
  final bool allowReadOnly;
}

class _MonacoEditorController implements MonacoEditorController {
  _MonacoEditorController({
    String? text,
    String languageId = 'plaintext',
    MonacoEditorOptions options = const MonacoEditorOptions(),
    Document? model,
  })  : assert(
          !(text != null && model != null),
          'Pass either text or model to MonacoEditorController, not both.',
        ),
        _document = model ?? Document.create(text ?? ''),
        _ownsDocument = model == null,
        _languageId = languageId,
        _options = options {
    _cursors = CursorCollection(_document);
    _documentListener = _handleDocumentChanged;
    _document.addContentListener(_documentListener);
    _registerBuiltins();
  }

  final Document _document;
  final bool _ownsDocument;
  String _languageId;
  MonacoEditorOptions _options;
  late CursorCollection _cursors;
  late void Function(DocumentContentChangedEvent) _documentListener;
  final List<MonacoEditorListener> _listeners = <MonacoEditorListener>[];
  final Map<String, _CommandEntry> _commands = <String, _CommandEntry>{};

  /// Set while the controller itself is applying an edit and will publish the
  /// resulting selection itself. Prevents the document listener from emitting
  /// a half-finished state between buffer mutation and cursor restore.
  bool _suspendModelSync = false;
  bool _userCommandActive = false;
  bool _disposed = false;

  // ---------------------------------------------------------------------------
  // Reads / simple state
  // ---------------------------------------------------------------------------

  @override
  Document get model => _document;

  @override
  String get value => _document.getValue();

  @override
  String get languageId => _languageId;

  @override
  set languageId(String value) {
    _checkNotDisposed();
    if (value == _languageId) return;
    _languageId = value;
    _emit(language: true);
  }

  @override
  MonacoEditorOptions get options => _options;

  @override
  set options(MonacoEditorOptions value) {
    _checkNotDisposed();
    if (value == _options) return;
    _options = value;
    _emit(options: true);
  }

  @override
  bool get readOnly => _options.readOnly;

  @override
  Selection get primarySelection => _cursors.primarySelection;

  @override
  List<Selection> get selections => _cursors.selections;

  @override
  void setSelections(List<Selection> selections) {
    _checkNotDisposed();
    final List<Selection> before = _cursors.selections;
    _cursors.setSelections(selections);
    if (!Selection.selectionsArrEqual(before, _cursors.selections)) {
      _emit(selection: true);
    }
  }

  @override
  bool get canUndo => _document.canUndo;

  @override
  bool get canRedo => _document.canRedo;

  // ---------------------------------------------------------------------------
  // Edits
  // ---------------------------------------------------------------------------

  @override
  set value(String value) {
    _checkNotDisposed();
    final String oldValue = _document.getValue();
    if (value == oldValue) return;

    // Smallest single edit: strip the common prefix and suffix. This keeps
    // unchanged regions, decorations and folding ranges stable.
    int prefix = 0;
    final int minLength =
        oldValue.length < value.length ? oldValue.length : value.length;
    while (prefix < minLength &&
        oldValue.codeUnitAt(prefix) == value.codeUnitAt(prefix)) {
      prefix++;
    }
    int suffix = 0;
    while (suffix < oldValue.length - prefix &&
        suffix < value.length - prefix &&
        oldValue.codeUnitAt(oldValue.length - 1 - suffix) ==
            value.codeUnitAt(value.length - 1 - suffix)) {
      suffix++;
    }

    final int oldEndOffset = oldValue.length - suffix;
    final String inserted = value.substring(prefix, value.length - suffix);
    final Position startPosition = _document.getPositionAt(prefix);
    final Position endPosition = _document.getPositionAt(oldEndOffset);
    final int delta = inserted.length - (oldEndOffset - prefix);

    final List<Selection> before = _cursors.selections;
    // Offsets must be read from the pre-edit buffer; after the edit they no
    // longer refer to the same positions.
    final List<({int anchor, int active})> beforeOffsets =
        <({int anchor, int active})>[
      for (final Selection selection in before)
        (
          anchor: _document.getOffsetAt(
            selection.getStartPosition().lineNumber,
            selection.getStartPosition().column,
          ),
          active: _document.getOffsetAt(
            selection.getPosition().lineNumber,
            selection.getPosition().column,
          ),
        ),
    ];
    List<Selection>? after;

    _suspendModelSync = true;
    try {
      _document.pushEditOperations(
        before,
        <ValidAnnotatedEditOperation>[
          ValidAnnotatedEditOperation(
            null,
            Range(
              startPosition.lineNumber,
              startPosition.column,
              endPosition.lineNumber,
              endPosition.column,
            ),
            inserted.isEmpty ? null : inserted,
            false,
            false,
            false,
          ),
        ],
        (List<IValidEditOperation> inverse) {
          // Runs after the buffer was mutated, so the new document can resolve
          // offsets. The mapping keeps anchors/carets before the edit, pulls
          // positions inside the replaced range to its start, and shifts
          // positions after it by the length delta.
          final List<Selection> mapped = <Selection>[];
          for (final ({int anchor, int active}) offsets in beforeOffsets) {
            final Position anchor = _mapOffsetThroughEdit(
              offsets.anchor,
              prefix: prefix,
              oldEndOffset: oldEndOffset,
              delta: delta,
            );
            final Position active = _mapOffsetThroughEdit(
              offsets.active,
              prefix: prefix,
              oldEndOffset: oldEndOffset,
              delta: delta,
            );
            mapped.add(Selection(
              anchor.lineNumber,
              anchor.column,
              active.lineNumber,
              active.column,
            ));
          }
          _cursors.setSelections(mapped);
          after = _cursors.selections;
          return after;
        },
      );
      // A programmatic value replacement is one undo step, not part of an
      // open typing group.
      _document.pushStackElement();
    } finally {
      _suspendModelSync = false;
    }

    final List<Selection> afterSelections = after ?? _cursors.selections;
    final bool selectionChanged =
        !Selection.selectionsArrEqual(before, afterSelections);
    _emit(content: true, selection: selectionChanged);
  }

  Position _mapOffsetThroughEdit(
    int oldOffset, {
    required int prefix,
    required int oldEndOffset,
    required int delta,
  }) {
    // `oldOffset` is expressed against the pre-edit buffer; the document has
    // already applied the edit when this runs. Positions before the edit keep
    // the same offsets; positions at/after the replaced range shift by delta.
    if (oldOffset < prefix) return _document.getPositionAt(oldOffset);
    if (oldOffset == oldEndOffset) {
      return _document.getPositionAt(oldEndOffset + delta);
    }
    if (oldOffset > oldEndOffset) {
      return _document.getPositionAt(oldOffset + delta);
    }
    // Strictly inside the replaced range: collapse to its start.
    return _document.getPositionAt(prefix);
  }

  @override
  bool applyTextInput(
    String newText, {
    required int selectionAnchorOffset,
    required int selectionExtentOffset,
    bool closeUndoGroup = false,
  }) {
    _checkNotDisposed();
    final String oldValue = _document.getValue();
    final bool textChanged = newText != oldValue;
    final List<Selection> before = _cursors.selections;
    List<Selection>? after;

    if (!textChanged) {
      _cursors.setSelections(<Selection>[
        _selectionFromOffsets(selectionAnchorOffset, selectionExtentOffset),
      ]);
      if (closeUndoGroup) _document.pushStackElement();
      final bool selectionChanged =
          !Selection.selectionsArrEqual(before, _cursors.selections);
      if (selectionChanged) {
        _emit(selection: true, userInitiated: true);
      }
      return false;
    }

    int prefix = 0;
    final int minLength =
        oldValue.length < newText.length ? oldValue.length : newText.length;
    while (prefix < minLength &&
        oldValue.codeUnitAt(prefix) == newText.codeUnitAt(prefix)) {
      prefix++;
    }
    int suffix = 0;
    while (suffix < oldValue.length - prefix &&
        suffix < newText.length - prefix &&
        oldValue.codeUnitAt(oldValue.length - 1 - suffix) ==
            newText.codeUnitAt(newText.length - 1 - suffix)) {
      suffix++;
    }
    final int oldEndOffset = oldValue.length - suffix;
    final String inserted = newText.substring(prefix, newText.length - suffix);
    final Position startPosition = _document.getPositionAt(prefix);
    final Position endPosition = _document.getPositionAt(oldEndOffset);

    _suspendModelSync = true;
    try {
      _document.pushEditOperations(
        before,
        <ValidAnnotatedEditOperation>[
          ValidAnnotatedEditOperation(
            null,
            Range(
              startPosition.lineNumber,
              startPosition.column,
              endPosition.lineNumber,
              endPosition.column,
            ),
            inserted.isEmpty ? null : inserted,
            false,
            false,
            false,
          ),
        ],
        (List<IValidEditOperation> inverse) {
          // The platform's offsets are against the post-edit text, so resolve
          // them after the buffer has been updated.
          _cursors.setSelections(<Selection>[
            _selectionFromOffsets(
              selectionAnchorOffset,
              selectionExtentOffset,
            ),
          ]);
          after = _cursors.selections;
          return after;
        },
      );
      if (closeUndoGroup) _document.pushStackElement();
    } finally {
      _suspendModelSync = false;
    }
    final bool selectionChanged =
        !Selection.selectionsArrEqual(before, after ?? _cursors.selections);
    _emit(content: true, selection: selectionChanged, userInitiated: true);
    return true;
  }

  Selection _selectionFromOffsets(int anchorOffset, int extentOffset) {
    final int length = _document.getValue().length;
    final int anchor = anchorOffset.clamp(0, length);
    final int extent = extentOffset.clamp(0, length);
    final Position anchorPosition = _document.getPositionAt(anchor);
    final Position extentPosition = _document.getPositionAt(extent);
    return Selection(
      anchorPosition.lineNumber,
      anchorPosition.column,
      extentPosition.lineNumber,
      extentPosition.column,
    );
  }

  @override
  void undo() {
    _checkNotDisposed();
    _document.undo();
  }

  @override
  void redo() {
    _checkNotDisposed();
    _document.redo();
  }

  // ---------------------------------------------------------------------------
  // Document events
  // ---------------------------------------------------------------------------

  void _handleDocumentChanged(DocumentContentChangedEvent event) {
    if (_suspendModelSync) return;
    final List<Selection> before = _cursors.selections;
    if (event.resultingSelection != null) {
      _cursors.restoreSelections(event.resultingSelection);
    } else {
      _cursors.clampToDocument();
    }
    final bool selectionChanged =
        !Selection.selectionsArrEqual(before, _cursors.selections);
    _emit(
      content: true,
      selection: selectionChanged,
      userInitiated: _userCommandActive,
    );
  }

  // ---------------------------------------------------------------------------
  // Commands
  // ---------------------------------------------------------------------------

  void _registerBuiltins() {
    // Navigation commands. `select` variants keep the anchor; the others
    // collapse onto the moved caret. Every move closes the current undo group,
    // matching `viewModel.model.pushStackElement()` in Monaco's core commands.
    _moveCommand('cursorLeft', CursorMove.left);
    _moveCommand('cursorLeftSelect', CursorMove.left, extend: true);
    _moveCommand('cursorRight', CursorMove.right);
    _moveCommand('cursorRightSelect', CursorMove.right, extend: true);
    _moveCommand('cursorUp', CursorMove.up);
    _moveCommand('cursorUpSelect', CursorMove.up, extend: true);
    _moveCommand('cursorDown', CursorMove.down);
    _moveCommand('cursorDownSelect', CursorMove.down, extend: true);
    _moveCommand('cursorHome', CursorMove.lineStartNonWhitespace);
    _moveCommand('cursorHomeSelect', CursorMove.lineStartNonWhitespace,
        extend: true);
    _moveCommand('cursorLineStart', CursorMove.lineStart);
    _moveCommand('cursorLineStartSelect', CursorMove.lineStart, extend: true);
    _moveCommand('cursorEnd', CursorMove.lineEnd);
    _moveCommand('cursorEndSelect', CursorMove.lineEnd, extend: true);
    _moveCommand('cursorLineEnd', CursorMove.lineEnd);
    _moveCommand('cursorLineEndSelect', CursorMove.lineEnd, extend: true);
    _moveCommand('cursorWordLeft', CursorMove.wordLeft);
    _moveCommand('cursorWordLeftSelect', CursorMove.wordLeft, extend: true);
    _moveCommand('cursorWordRight', CursorMove.wordRight);
    _moveCommand('cursorWordRightSelect', CursorMove.wordRight, extend: true);
    _moveCommand('cursorPageUp', CursorMove.pageUp);
    _moveCommand('cursorPageUpSelect', CursorMove.pageUp, extend: true);
    _moveCommand('cursorPageDown', CursorMove.pageDown);
    _moveCommand('cursorPageDownSelect', CursorMove.pageDown, extend: true);
    _moveCommand('cursorTop', CursorMove.documentStart);
    _moveCommand('cursorTopSelect', CursorMove.documentStart, extend: true);
    _moveCommand('cursorBottom', CursorMove.documentEnd);
    _moveCommand('cursorBottomSelect', CursorMove.documentEnd, extend: true);

    _register(
      'editor.action.selectAll',
      (Object? _) => _selectAll(),
      allowReadOnly: true,
    );
    _register('undo', (Object? _) => _document.undo(), allowReadOnly: false);
    _register('redo', (Object? _) => _document.redo(), allowReadOnly: false);
  }

  void _moveCommand(String id, CursorMove move, {bool extend = false}) {
    _register(
      id,
      (Object? argument) {
        _document.pushStackElement();
        final int viewportLines = _viewportLinesFromArgument(argument);
        final bool changed = _cursors.moveSelections(
          move,
          extend: extend,
          viewportLines: viewportLines,
        );
        if (changed) {
          _emit(selection: true, userInitiated: _userCommandActive);
        }
      },
      allowReadOnly: true,
    );
  }

  int _viewportLinesFromArgument(Object? argument) {
    if (argument is int) return argument;
    if (argument is Map) {
      final Object? value = argument['viewportLines'];
      if (value is int) return value;
    }
    return 0;
  }

  void _selectAll() {
    final List<Selection> before = _cursors.selections;
    final int lastLine = _document.getLineCount();
    _cursors.setSelections(<Selection>[
      Selection(
        1,
        1,
        lastLine,
        _document.getLineMaxColumn(lastLine),
      ),
    ]);
    if (!Selection.selectionsArrEqual(before, _cursors.selections)) {
      _emit(selection: true, userInitiated: _userCommandActive);
    }
  }

  void _register(
    String id,
    MonacoEditorCommandHandler handler, {
    required bool allowReadOnly,
  }) {
    _commands[id] = _CommandEntry(handler, allowReadOnly: allowReadOnly);
  }

  @override
  bool executeCommand(String id, [Object? argument]) {
    _checkNotDisposed();
    final _CommandEntry? entry = _commands[id];
    if (entry == null) return false;
    if (readOnly && !entry.allowReadOnly) return false;
    _userCommandActive = true;
    try {
      entry.handler(argument);
    } finally {
      _userCommandActive = false;
    }
    return true;
  }

  // ---------------------------------------------------------------------------
  // Listeners / dispose
  // ---------------------------------------------------------------------------

  @override
  void addListener(MonacoEditorListener listener) {
    _checkNotDisposed();
    _listeners.add(listener);
  }

  @override
  void removeListener(MonacoEditorListener listener) {
    _listeners.remove(listener);
  }

  void _emit({
    bool content = false,
    bool selection = false,
    bool options = false,
    bool language = false,
    bool userInitiated = false,
  }) {
    if (!content && !selection && !options && !language) return;
    final MonacoEditorChange change = MonacoEditorChange(
      content: content,
      selection: selection,
      options: options,
      language: language,
      userInitiated: userInitiated,
    );
    // Copy: a listener may add/remove listeners while handling the event.
    for (final MonacoEditorListener listener
        in List<MonacoEditorListener>.of(_listeners)) {
      listener(change);
    }
  }

  void _checkNotDisposed() {
    if (_disposed) {
      throw StateError('MonacoEditorController has been disposed.');
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _listeners.clear();
    _commands.clear();
    _document.removeContentListener(_documentListener);
    if (_ownsDocument) _document.dispose();
  }
}
