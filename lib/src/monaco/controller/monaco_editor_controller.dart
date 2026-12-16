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

import 'dart:async';

import '../language/auto_closing.dart' as auto_closing;
import '../language/formatting.dart';
import '../language/language_configuration.dart';
import '../language/snippet_session.dart';
import '../editor_view/bracket_matcher.dart';
import '../editor_view/view_model.dart';
import '../textbuffer/document.dart';
import '../textbuffer/model_types.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import '../textbuffer/piece_tree_types.dart' show FindMatch;
import '../textbuffer/selection.dart';
import '../textbuffer/strings.dart' show nextCharLength, prevCharLength;
import '../textbuffer/text_model_search.dart';
import '../textbuffer/word_character_classifier.dart'
    show WordCharacterClass, WordCharacterClassifier, getMapForWordSeparators;
import 'clipboard.dart';
import 'caret_operations.dart';
import 'cursor_collection.dart';
import 'cursor_movement.dart';
import 'editor_options.dart';
import 'line_selection.dart' as line_selection;
import 'word_part_operations.dart';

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
  String toString() =>
      'MonacoEditorChange(content: $content, '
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
    MonacoEditorOptions? options,
    Document? model,
    MonacoClipboard? clipboard,
    LanguageConfigurationRegistry? languageConfigurations,
    DocumentFormattingService? formattingService,
    DocumentRangeFormattingService? rangeFormattingService,
  }) {
    return _MonacoEditorController(
      text: text,
      languageId: languageId,
      options: options ?? MonacoEditorOptions.defaults,
      model: model,
      clipboard: clipboard,
      languageConfigurations: languageConfigurations,
      formattingService: formattingService,
      rangeFormattingService: rangeFormattingService,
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

  /// Effective language configuration for [languageId], if any (M3).
  LanguageConfiguration? get languageConfiguration;

  MonacoEditorOptions get options;
  set options(MonacoEditorOptions value);

  bool get readOnly;

  /// Effective indentation width (detected from the document when
  /// `detectIndentation` is enabled).
  int get tabSize;

  /// Effective `insertSpaces` (detected when `detectIndentation` is enabled).
  bool get insertSpaces;

  /// Primary cursor (the first selection).
  Selection get primarySelection;

  /// All cursors, primary first.
  List<Selection> get selections;
  void setSelections(List<Selection> selections);

  /// View projection used by wrapped-line movement. Supplied by the hosting
  /// widget; pure-headless controllers leave it null.
  void attachViewModel(ViewModel? viewModel);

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

  /// Port of `CursorTypeOperations.shouldAutoClosePair` (without the token
  /// guards): whether typing [pair.open] at [caretOffset] should insert the
  /// closing token as well.
  bool canAutoClosePair(CharacterPair pair, int caretOffset);

  /// Port of the `autoClosingOvertype` part of `isAutoClosingOvertype`
  /// (`cursorTypeEditOperations.ts:1048-1088`): whether typing [ch] at
  /// [caretOffset] skips over the existing closing character instead of
  /// inserting another one.
  bool canOvertypeCloseCharacter(String ch, int caretOffset);

  /// Port of `isAutoClosingPairDelete` (`cursorDeleteOperations.ts:69-160`):
  /// whether backspace at [caretOffset] (between an open and its close) may
  /// delete both characters.
  bool canDeleteAutoClosingPair(int caretOffset);

  /// Port of `SurroundSelectionOperation._isSurroundSelectionType`
  /// (`cursorTypeEditOperations.ts:430-487`): whether typing [pair] over the
  /// selection [startOffset]..[endOffset] surrounds it.
  bool canSurroundSelection(CharacterPair pair, int startOffset, int endOffset);

  /// Effective surrounding pairs (language `surroundingPairs`, falling back
  /// to `autoClosingPairs` when unset/empty).
  List<CharacterPair> get surroundingPairs;

  /// Records that the editor just auto-inserted [pair]'s closing token at
  /// [closeOffset] (the opening token starts at [openStart]).
  void noteAutoClosedPair({required int openStart, required int closeOffset});

  /// Runs a registered command. Unknown or read-only-blocked commands return
  /// false; known commands that ran (even when the cursor could not move)
  /// return true.
  bool executeCommand(String id, [Object? argument]);

  /// Registers (or replaces) a host command. Commands run through
  /// [executeCommand] and can be bound by extra keybinding rules.
  void registerCommand(
    String id,
    MonacoEditorCommandHandler handler, {
    bool allowReadOnly = false,
  });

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
    MonacoEditorOptions? options,
    Document? model,
    MonacoClipboard? clipboard,
    LanguageConfigurationRegistry? languageConfigurations,
    DocumentFormattingService? formattingService,
    DocumentRangeFormattingService? rangeFormattingService,
  }) : assert(
         !(text != null && model != null),
         'Pass either text or model to MonacoEditorController, not both.',
       ),
       _document = model ?? Document.create(text ?? ''),
       _ownsDocument = model == null,
       _languageId = languageId,
       _options = options ?? MonacoEditorOptions.defaults,
       _clipboard = clipboard,
       _languageConfigurations =
           languageConfigurations ?? defaultLanguageConfigurations,
       _formattingService = formattingService,
       _rangeFormattingService = rangeFormattingService {
    _cursors = CursorCollection(_document);
    _lastCursorSelection = _cursors.selections;
    _lastKnownValue = _document.getValue();
    _documentListener = _handleDocumentChanged;
    _document.addContentListener(_documentListener);
    _registerBuiltins();
    _detectIndentation();
  }

  final Document _document;
  final bool _ownsDocument;
  String _languageId;
  MonacoEditorOptions _options;
  late CursorCollection _cursors;
  final MonacoClipboard? _clipboard;
  final LanguageConfigurationRegistry _languageConfigurations;
  final DocumentFormattingService? _formattingService;
  final DocumentRangeFormattingService? _rangeFormattingService;
  late void Function(DocumentContentChangedEvent) _documentListener;
  final List<MonacoEditorListener> _listeners = <MonacoEditorListener>[];
  final Map<String, _CommandEntry> _commands = <String, _CommandEntry>{};

  /// Set while the controller itself is applying an edit and will publish the
  /// resulting selection itself. Prevents the document listener from emitting
  /// a half-finished state between buffer mutation and cursor restore.
  bool _suspendModelSync = false;
  bool _userCommandActive = false;
  SnippetSession? _snippetSession;
  String? _activeCommandId;
  String? _editGroupType;
  ViewModel? _viewModel;
  final List<List<Selection>> _cursorUndoStack = <List<Selection>>[];
  final List<List<Selection>> _cursorRedoStack = <List<Selection>>[];
  List<Selection> _lastCursorSelection = const <Selection>[];
  bool _replayingCursorHistory = false;
  int _columnSelectFromLine = 1;
  int _columnSelectToLine = 1;
  int _columnSelectFromColumn = 1;
  int _columnSelectToColumn = 1;
  List<Selection>? _columnSelectLastSelections;
  String? _lastClipboardText;
  bool _lastClipboardFromEmptySelection = false;
  List<String>? _lastClipboardMulticursorText;
  final List<List<Selection>> _smartSelectStack = <List<Selection>>[];
  List<Selection>? _smartSelectCurrent;
  bool _disposed = false;
  int? _detectedTabSize;
  bool? _detectedInsertSpaces;

  /// Content of the document as of the last delivered content event. Used to
  /// map cursor positions through programmatic/external model edits.
  String _lastKnownValue = '';

  /// Closing characters that were inserted by auto-closing. Upstream tracks
  /// these as model decorations (`AutoClosedAction`); we keep their offsets
  /// and transform them through every content change.
  final List<_AutoClosedPair> _autoClosedPairs = <_AutoClosedPair>[];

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
  LanguageConfiguration? get languageConfiguration =>
      _languageConfigurations.get(_languageId);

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
    _detectIndentation();
    _emit(options: true);
  }

  @override
  bool get readOnly => _options.readOnly;

  @override
  int get tabSize => _detectedTabSize ?? _options.tabSize;

  @override
  bool get insertSpaces => _detectedInsertSpaces ?? _options.insertSpaces;

  void _detectIndentation() {
    if (!_options.detectIndentation) {
      _detectedTabSize = null;
      _detectedInsertSpaces = null;
      return;
    }
    final ({int tabSize, bool insertSpaces}) guessed = _guessIndentation(
      _document,
      _options.tabSize,
      _options.insertSpaces,
    );
    _detectedTabSize = guessed.tabSize;
    _detectedInsertSpaces = guessed.insertSpaces;
  }

  /// 1:1 port of `guessIndentation` (`indentationGuesser.ts:105-211`):
  /// scan at most the first 10k lines, count tab-indented vs space-indented
  /// lines, vote for a tab size among `[2, 4, 6, 8, 3, 5, 7]` using the
  /// indentation deltas between consecutive non-empty lines, and prefer 2 over
  /// 4 when 2 has at least two thirds of 4's occurrences.
  static ({int tabSize, bool insertSpaces}) _guessIndentation(
    Document source,
    int defaultTabSize,
    bool defaultInsertSpaces,
  ) {
    const List<int> allowedTabSizeGuesses = <int>[2, 4, 6, 8, 3, 5, 7];
    const int maxAllowedTabSizeGuess = 8;
    final int linesCount = source.getLineCount() < 10000
        ? source.getLineCount()
        : 10000;
    int linesIndentedWithTabsCount = 0;
    int linesIndentedWithSpacesCount = 0;
    String previousLineText = '';
    int previousLineIndentation = 0;
    final List<int> spacesDiffCount = List<int>.filled(9, 0);

    for (int lineNumber = 1; lineNumber <= linesCount; lineNumber++) {
      final String currentLineText = source.getLineContent(lineNumber);
      bool currentLineHasContent = false;
      int currentLineIndentation = 0;
      int currentLineSpacesCount = 0;
      int currentLineTabsCount = 0;
      for (int j = 0; j < currentLineText.length; j++) {
        final int charCode = currentLineText.codeUnitAt(j);
        if (charCode == 0x09) {
          currentLineTabsCount++;
        } else if (charCode == 0x20) {
          currentLineSpacesCount++;
        } else {
          currentLineHasContent = true;
          currentLineIndentation = j;
          break;
        }
      }
      if (!currentLineHasContent) continue;
      if (currentLineTabsCount > 0) {
        linesIndentedWithTabsCount++;
      } else if (currentLineSpacesCount > 1) {
        linesIndentedWithSpacesCount++;
      }
      final ({int spacesDiff, bool looksLikeAlignment}) diff =
          _spacesDiffBetweenLines(
            previousLineText,
            previousLineIndentation,
            currentLineText,
            currentLineIndentation,
          );
      if (diff.looksLikeAlignment) {
        if (!(defaultInsertSpaces && defaultTabSize == diff.spacesDiff)) {
          continue;
        }
      }
      if (diff.spacesDiff <= maxAllowedTabSizeGuess) {
        spacesDiffCount[diff.spacesDiff]++;
      }
      previousLineText = currentLineText;
      previousLineIndentation = currentLineIndentation;
    }

    bool insertSpaces = defaultInsertSpaces;
    if (linesIndentedWithTabsCount != linesIndentedWithSpacesCount) {
      insertSpaces = linesIndentedWithTabsCount < linesIndentedWithSpacesCount;
    }
    int tabSize = defaultTabSize;
    if (insertSpaces) {
      int tabSizeScore = 0;
      for (final int possibleTabSize in allowedTabSizeGuesses) {
        final int possibleTabSizeScore = spacesDiffCount[possibleTabSize];
        if (possibleTabSizeScore > tabSizeScore) {
          tabSizeScore = possibleTabSizeScore;
          tabSize = possibleTabSize;
        }
      }
      if (tabSize == 4 &&
          spacesDiffCount[4] > 0 &&
          spacesDiffCount[2] > 0 &&
          spacesDiffCount[2] >= spacesDiffCount[4] * 2 / 3) {
        tabSize = 2;
      }
    }
    return (tabSize: tabSize, insertSpaces: insertSpaces);
  }

  /// 1:1 `spacesDiff` (`indentationGuesser.ts:24-93`).
  static ({int spacesDiff, bool looksLikeAlignment}) _spacesDiffBetweenLines(
    String a,
    int aLength,
    String b,
    int bLength,
  ) {
    int i;
    for (i = 0; i < aLength && i < bLength; i++) {
      if (a.codeUnitAt(i) != b.codeUnitAt(i)) break;
    }
    int aSpacesCnt = 0;
    int aTabsCount = 0;
    for (int j = i; j < aLength; j++) {
      if (a.codeUnitAt(j) == 0x20) {
        aSpacesCnt++;
      } else {
        aTabsCount++;
      }
    }
    int bSpacesCnt = 0;
    int bTabsCount = 0;
    for (int j = i; j < bLength; j++) {
      if (b.codeUnitAt(j) == 0x20) {
        bSpacesCnt++;
      } else {
        bTabsCount++;
      }
    }
    if (aSpacesCnt > 0 && aTabsCount > 0) {
      return (spacesDiff: 0, looksLikeAlignment: false);
    }
    if (bSpacesCnt > 0 && bTabsCount > 0) {
      return (spacesDiff: 0, looksLikeAlignment: false);
    }
    final int tabsDiff = (aTabsCount - bTabsCount).abs();
    final int spacesDiff = (aSpacesCnt - bSpacesCnt).abs();
    if (tabsDiff == 0) {
      bool looksLikeAlignment = false;
      if (spacesDiff > 0 &&
          0 <= bSpacesCnt - 1 &&
          bSpacesCnt - 1 < a.length &&
          bSpacesCnt < b.length) {
        if (b.codeUnitAt(bSpacesCnt) != 0x20 &&
            a.codeUnitAt(bSpacesCnt - 1) == 0x20) {
          if (a.codeUnitAt(a.length - 1) == 0x2C) {
            looksLikeAlignment = true;
          }
        }
      }
      return (spacesDiff: spacesDiff, looksLikeAlignment: looksLikeAlignment);
    }
    if (spacesDiff % tabsDiff == 0) {
      return (spacesDiff: spacesDiff ~/ tabsDiff, looksLikeAlignment: false);
    }
    return (spacesDiff: 0, looksLikeAlignment: false);
  }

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
  void attachViewModel(ViewModel? viewModel) {
    _viewModel = viewModel;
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
    final int minLength = oldValue.length < value.length
        ? oldValue.length
        : value.length;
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
            mapped.add(
              Selection(
                anchor.lineNumber,
                anchor.column,
                active.lineNumber,
                active.column,
              ),
            );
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
    final bool selectionChanged = !Selection.selectionsArrEqual(
      before,
      afterSelections,
    );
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
    if (readOnly && newText != oldValue) return false;
    final bool textChanged = newText != oldValue;
    final List<Selection> before = _cursors.selections;
    List<Selection>? after;

    if (!textChanged) {
      // With multiple cursors the platform only mirrors the primary selection;
      // a selection-only update must not collapse the other cursors.
      if (_cursors.length == 1) {
        _cursors.setSelections(<Selection>[
          _selectionFromOffsets(selectionAnchorOffset, selectionExtentOffset),
        ]);
      }
      if (closeUndoGroup) {
        _document.pushStackElement();
        _editGroupType = null;
      }
      final bool selectionChanged = !Selection.selectionsArrEqual(
        before,
        _cursors.selections,
      );
      if (selectionChanged) {
        _emit(selection: true, userInitiated: true);
      }
      return false;
    }

    int prefix = 0;
    final int minLength = oldValue.length < newText.length
        ? oldValue.length
        : newText.length;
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
    final String oldChanged = oldValue.substring(prefix, oldEndOffset);

    if (_cursors.length > 1) {
      // Apply the same platform edit to every cursor. For IME/composition the
      // changed text sits immediately before each caret (the pre-edit text is
      // not selected). Look back by `oldChanged` only when the primary cursor
      // was collapsed: if the primary replaced a non-empty selection, secondary
      // collapsed cursors must insert/replace at their own selection instead of
      // deleting matching text before them.
      final List<_EditPlan> plans = <_EditPlan>[];
      final List<CharacterPair> pairs = _autoClosingPairs();
      final List<({int index, int openLength})> autoClosed =
          <({int index, int openLength})>[];
      final List<Selection> selectionsSnapshot = _cursors.selections;
      final ({int start, int end}) primaryOffsets = _selectionOffsets(
        selectionsSnapshot.first,
      );
      final bool primaryWasCollapsed =
          primaryOffsets.start == primaryOffsets.end;
      for (int i = 0; i < selectionsSnapshot.length; i++) {
        final Selection selection = selectionsSnapshot[i];
        final ({int start, int end}) offsets = _selectionOffsets(selection);
        int start = offsets.start;
        int end = offsets.end;
        int editStart = start;
        int editEnd = end;
        String text = inserted;
        int caretBase = start + inserted.length;
        if (oldChanged.isNotEmpty &&
            offsets.start == offsets.end &&
            (i == 0 || primaryWasCollapsed)) {
          final int candidateStart = offsets.start - oldChanged.length;
          if (candidateStart >= 0 &&
              oldValue.substring(candidateStart, offsets.start) == oldChanged) {
            editStart = candidateStart;
            editEnd = offsets.start;
            caretBase = editStart + inserted.length;
          }
        }
        if (inserted.length == 1 && pairs.isNotEmpty) {
          final String ch = inserted;
          String? autoText;
          int? autoCaret;
          int? autoOpenLength;
          bool handled = false;
          if (start == end) {
            // Overtype/skip over an existing closing token. This happens
            // before auto-closing an opening token, like upstream
            // `typeWithInterceptors`.
            if (canOvertypeCloseCharacter(ch, end)) {
              autoText = '';
              autoCaret = end + ch.length;
              handled = true;
            }
            if (!handled) {
              for (final CharacterPair pair in pairs) {
                if (pair.open != ch) continue;
                if (!canAutoClosePair(pair, end)) continue;
                if (oldValue.startsWith(pair.close, end)) {
                  autoText = pair.open;
                  autoCaret = start + pair.open.length;
                } else {
                  autoText = '${pair.open}${pair.close}';
                  autoCaret = start + pair.open.length;
                  autoOpenLength = pair.open.length;
                }
                handled = true;
                break;
              }
            }
          } else {
            // Typing an opening token over a selection surrounds it using
            // the language's surroundingPairs.
            for (final CharacterPair pair in surroundingPairs) {
              if (pair.open != ch) continue;
              if (!canSurroundSelection(pair, start, end)) continue;
              final String selected = oldValue.substring(start, end);
              autoText = '${pair.open}$selected${pair.close}';
              autoCaret = start + pair.open.length + selected.length;
              handled = true;
              break;
            }
          }
          if (autoText != null) {
            text = autoText;
            editStart = start;
            editEnd = autoText.isEmpty ? start : end;
            caretBase = autoCaret!;
            if (autoOpenLength != null) {
              autoClosed.add((index: i, openLength: autoOpenLength));
            }
          }
        }
        // Simple character overtype: replace the next grapheme on this line
        // when nothing was auto-closed/skipped and no selection is present.
        final bool alreadyAdjusted =
            text != inserted ||
            editStart != offsets.start ||
            editEnd != offsets.end;
        if (!alreadyAdjusted &&
            _options.overtype &&
            offsets.start == offsets.end &&
            inserted.isNotEmpty &&
            !inserted.contains('\n') &&
            oldChanged.isEmpty) {
          final Position caret = _document.getPositionAt(end);
          final int lineEnd = _document.getOffsetAt(
            caret.lineNumber,
            _document.getLineMaxColumn(caret.lineNumber),
          );
          final int charLength = nextCharLength(oldValue, end);
          if (charLength > 0 && end + charLength <= lineEnd) {
            editEnd = end + charLength;
            caretBase = start + inserted.length;
          }
        }
        plans.add(
          _EditPlan(
            start: editStart,
            end: editEnd,
            text: text,
            caretBase: caretBase,
          ),
        );
      }
      _applyUserEditPlans(plans, groupType: _activeCommandId ?? 'typing');
      if (closeUndoGroup) {
        _document.pushStackElement();
        _editGroupType = null;
      }
      if (autoClosed.isNotEmpty) {
        final List<Selection> after = _cursors.selections;
        for (final ({int index, int openLength}) marker in autoClosed) {
          if (marker.index >= after.length) continue;
          final Selection selection = after[marker.index];
          final int closeOffset = _document.getOffsetAt(
            selection.positionLineNumber,
            selection.positionColumn,
          );
          noteAutoClosedPair(
            openStart: closeOffset - marker.openLength,
            closeOffset: closeOffset,
          );
        }
      }
      return true;
    }

    int editStart = prefix;
    int editEnd = oldEndOffset;
    String editText = inserted;
    int selectionOffsetDelta = 0;
    if (oldChanged.isEmpty && inserted.length == 1) {
      final ({int start, int end, String text, int caretDelta})?
      autoIndentEdit = _typingAutoIndentEdit(
        oldValue: oldValue,
        prefix: prefix,
        oldEndOffset: oldEndOffset,
        inserted: inserted,
      );
      if (autoIndentEdit != null) {
        editStart = autoIndentEdit.start;
        editEnd = autoIndentEdit.end;
        editText = autoIndentEdit.text;
        selectionOffsetDelta = autoIndentEdit.caretDelta;
      }
    }
    final Position editStartPosition = _document.getPositionAt(editStart);
    final Position editEndPosition = _document.getPositionAt(editEnd);

    _suspendModelSync = true;
    try {
      _prepareEditGroup(_activeCommandId ?? 'typing');
      _document.pushEditOperations(
        before,
        <ValidAnnotatedEditOperation>[
          ValidAnnotatedEditOperation(
            null,
            Range(
              editStartPosition.lineNumber,
              editStartPosition.column,
              editEndPosition.lineNumber,
              editEndPosition.column,
            ),
            editText.isEmpty ? null : editText,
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
              selectionAnchorOffset + selectionOffsetDelta,
              selectionExtentOffset + selectionOffsetDelta,
            ),
          ]);
          after = _cursors.selections;
          return after;
        },
      );
      if (closeUndoGroup) {
        _document.pushStackElement();
        _editGroupType = null;
      }
    } finally {
      _suspendModelSync = false;
    }
    final bool selectionChanged = !Selection.selectionsArrEqual(
      before,
      after ?? _cursors.selections,
    );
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
    final String oldValue = _lastKnownValue;
    _lastKnownValue = _document.getValue();
    if (event.isUndoing || event.isRedoing) {
      _autoClosedPairs.clear();
    } else {
      _transformAutoClosedPairs(event.changes);
    }
    if (_suspendModelSync) return;
    _smartSelectStack.clear();
    _smartSelectCurrent = null;
    final List<Selection> before = _cursors.selections;
    if (event.resultingSelection != null) {
      _cursors.restoreSelections(event.resultingSelection);
    } else if (event.changes.isNotEmpty) {
      // An external/programmatic `model.applyEdits` (undo/redo use
      // `resultingSelection`): map cursor positions through the changes
      // instead of merely clamping them, so editors built on an external
      // Document keep sensible cursors.
      _cursors.setSelections(
        _mapSelectionsThroughChanges(before, oldValue, event.changes),
      );
    } else {
      _cursors.clampToDocument();
    }
    _pruneAutoClosedPairs();
    final bool selectionChanged = !Selection.selectionsArrEqual(
      before,
      _cursors.selections,
    );
    _emit(
      content: true,
      selection: selectionChanged,
      userInitiated: _userCommandActive,
    );
  }

  /// Offsets in [text] for a model position. Used only to deduplicate the
  /// pre-edit cursor coordinates of an external content change.
  int _offsetAtInText(String text, int lineNumber, int column) {
    int line = 1;
    int lineStart = 0;
    for (int i = 0; i < text.length && line < lineNumber; i++) {
      if (text.codeUnitAt(i) == 0x0A) {
        line++;
        lineStart = i + 1;
      }
    }
    return (lineStart + column - 1).clamp(0, text.length);
  }

  List<Selection> _mapSelectionsThroughChanges(
    List<Selection> selections,
    String oldValue,
    List<DocumentContentChange> changes,
  ) {
    final List<DocumentContentChange> sorted =
        List<DocumentContentChange>.of(changes)..sort(
          (DocumentContentChange a, DocumentContentChange b) =>
              a.rangeOffset.compareTo(b.rangeOffset),
        );
    int mapOffset(int offset) {
      int delta = 0;
      for (final DocumentContentChange change in sorted) {
        final int start = change.rangeOffset;
        final int oldEnd = start + change.rangeLength;
        if (offset <= start) break;
        if (offset >= oldEnd) {
          delta += change.text.length - change.rangeLength;
          continue;
        }
        return start + delta;
      }
      return offset + delta;
    }

    final List<Selection> mapped = <Selection>[];
    for (final Selection selection in selections) {
      final int anchor = mapOffset(
        _offsetAtInText(
          oldValue,
          selection.selectionStartLineNumber,
          selection.selectionStartColumn,
        ),
      );
      final int extent = mapOffset(
        _offsetAtInText(
          oldValue,
          selection.positionLineNumber,
          selection.positionColumn,
        ),
      );
      mapped.add(_selectionFromOffsets(anchor, extent));
    }
    return mapped;
  }

  void _transformAutoClosedPairs(List<DocumentContentChange> changes) {
    if (_autoClosedPairs.isEmpty || changes.isEmpty) return;
    final List<DocumentContentChange> sorted =
        List<DocumentContentChange>.of(changes)..sort(
          (DocumentContentChange a, DocumentContentChange b) =>
              a.rangeOffset.compareTo(b.rangeOffset),
        );
    for (final DocumentContentChange change in sorted) {
      final int start = change.rangeOffset;
      final int oldEnd = start + change.rangeLength;
      final int delta = change.text.length - change.rangeLength;
      int? map(int offset) {
        if (offset < start) return offset;
        if (offset >= oldEnd) return offset + delta;
        return null;
      }

      _autoClosedPairs.removeWhere((_AutoClosedPair pair) {
        final int? open = map(pair.openStart);
        final int? close = map(pair.closeStart);
        if (open == null || close == null) return true;
        pair.openStart = open;
        pair.closeStart = close;
        return false;
      });
    }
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
    _moveCommand(
      'cursorHomeSelect',
      CursorMove.lineStartNonWhitespace,
      extend: true,
    );
    _moveCommand('cursorLineStart', CursorMove.lineStart);
    _moveCommand('cursorLineStartSelect', CursorMove.lineStart, extend: true);
    _moveCommand('cursorEnd', CursorMove.cursorEnd);
    _moveCommand('cursorEndSelect', CursorMove.cursorEnd, extend: true);
    _moveCommand('cursorLineEnd', CursorMove.lineEnd);
    _moveCommand('cursorLineEndSelect', CursorMove.lineEnd, extend: true);
    _moveCommand('cursorWordLeft', CursorMove.wordLeft);
    _moveCommand('cursorWordLeftSelect', CursorMove.wordLeft, extend: true);
    _moveCommand('cursorWordRight', CursorMove.wordRight);
    _moveCommand('cursorWordRightSelect', CursorMove.wordRight, extend: true);
    // Word-part movement (`contrib/wordPartOperations`). Unlike the plain
    // word moves, these stop at camel/snake/kebab boundaries too and, when
    // extending, keep the original anchor.
    _register(
      'cursorWordPartLeft',
      (Object? _) => _moveWordPart(left: true, extend: false),
      allowReadOnly: true,
    );
    _register(
      'cursorWordPartLeftSelect',
      (Object? _) => _moveWordPart(left: true, extend: true),
      allowReadOnly: true,
    );
    _register(
      'cursorWordPartStartLeft',
      (Object? _) => _moveWordPart(left: true, extend: false),
      allowReadOnly: true,
    );
    _register(
      'cursorWordPartStartLeftSelect',
      (Object? _) => _moveWordPart(left: true, extend: true),
      allowReadOnly: true,
    );
    _register(
      'cursorWordPartRight',
      (Object? _) => _moveWordPart(left: false, extend: false),
      allowReadOnly: true,
    );
    _register(
      'cursorWordPartRightSelect',
      (Object? _) => _moveWordPart(left: false, extend: true),
      allowReadOnly: true,
    );
    _register(
      'expandLineSelection',
      (Object? _) => _expandLineSelection(),
      allowReadOnly: true,
    );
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
    _register(
      'cancelSelection',
      (Object? _) => _cancelSelection(),
      allowReadOnly: true,
    );
    _register(
      'removeSecondaryCursors',
      (Object? _) => _removeSecondaryCursors(),
      allowReadOnly: true,
    );
    _register('undo', (Object? _) => _document.undo(), allowReadOnly: false);
    _register('redo', (Object? _) => _document.redo(), allowReadOnly: false);
    _register(
      'editor.action.insertSnippet',
      _insertSnippetCommand,
      allowReadOnly: false,
    );

    _register(
      'deleteLeft',
      (Object? _) => _deleteByCharacter(left: true),
      allowReadOnly: false,
    );
    _register(
      'deleteRight',
      (Object? _) => _deleteByCharacter(left: false),
      allowReadOnly: false,
    );
    _register(
      'deleteWordLeft',
      (Object? _) => _deleteByWord(left: true),
      allowReadOnly: false,
    );
    _register(
      'deleteWordRight',
      (Object? _) => _deleteByWord(left: false),
      allowReadOnly: false,
    );
    _register(
      'deleteWordPartLeft',
      (Object? _) => _deleteWordPart(left: true),
      allowReadOnly: false,
    );
    _register(
      'deleteWordPartRight',
      (Object? _) => _deleteWordPart(left: false),
      allowReadOnly: false,
    );
    _register('tab', (Object? _) => _insertTab(), allowReadOnly: false);
    _register(
      'editor.action.insertLineBefore',
      (Object? _) => _insertLine(before: true),
      allowReadOnly: false,
    );
    _register(
      'editor.action.insertLineAfter',
      (Object? _) => _insertLine(before: false),
      allowReadOnly: false,
    );
    _register(
      'editor.action.jumpToBracket',
      (Object? _) => _jumpToBracket(),
      allowReadOnly: true,
    );
    _register(
      'editor.action.insertNewline',
      (Object? _) => _insertNewline(),
      allowReadOnly: false,
    );
    _register(
      'editor.action.commentLine',
      (Object? _) => _commentSelection(toggle: true),
      allowReadOnly: false,
    );
    _register(
      'editor.action.addCommentLine',
      (Object? _) => _commentSelection(addOnly: true),
      allowReadOnly: false,
    );
    _register(
      'editor.action.removeCommentLine',
      (Object? _) => _commentSelection(removeOnly: true),
      allowReadOnly: false,
    );
    _register(
      'editor.action.blockComment',
      (Object? _) => _blockComment(),
      allowReadOnly: false,
    );
    _register(
      'editor.action.indentLines',
      (Object? _) => _changeLineIndent(indent: true),
      allowReadOnly: false,
    );
    _register(
      'editor.action.outdentLines',
      (Object? _) => _changeLineIndent(indent: false),
      allowReadOnly: false,
    );
    _register(
      'outdent',
      (Object? _) => _changeLineIndent(indent: false),
      allowReadOnly: false,
    );
    _register(
      'editor.action.deleteLines',
      (Object? _) => _deleteSelectedLines(),
      allowReadOnly: false,
    );
    _register(
      'editor.action.moveLinesUpAction',
      (Object? _) => _moveSelectedLines(up: true),
      allowReadOnly: false,
    );
    _register(
      'editor.action.moveLinesDownAction',
      (Object? _) => _moveSelectedLines(up: false),
      allowReadOnly: false,
    );
    _register(
      'editor.action.copyLinesUpAction',
      (Object? _) => _copySelectedLines(up: true),
      allowReadOnly: false,
    );
    _register(
      'editor.action.copyLinesDownAction',
      (Object? _) => _copySelectedLines(up: false),
      allowReadOnly: false,
    );
    _register(
      'editor.action.joinLines',
      (Object? _) => _joinSelectedLines(),
      allowReadOnly: false,
    );
    _register(
      'editor.action.sortLinesAscending',
      (Object? _) => _sortSelectedLines(ascending: true),
      allowReadOnly: false,
    );
    _register(
      'editor.action.sortLinesDescending',
      (Object? _) => _sortSelectedLines(ascending: false),
      allowReadOnly: false,
    );
    _register(
      'editor.action.removeDuplicateLines',
      (Object? _) => _removeDuplicateLines(),
      allowReadOnly: false,
    );
    _register(
      'editor.action.reverseLines',
      (Object? _) => _reverseLines(),
      allowReadOnly: false,
    );
    _register(
      'editor.action.transformToUppercase',
      (Object? _) => _transformSelection((String s) => s.toUpperCase()),
      allowReadOnly: false,
    );
    _register(
      'editor.action.transformToLowercase',
      (Object? _) => _transformSelection((String s) => s.toLowerCase()),
      allowReadOnly: false,
    );
    _register(
      'editor.action.transformToTitlecase',
      (Object? _) => _transformSelection(_titleCase),
      allowReadOnly: false,
    );
    _register(
      'editor.action.transformToSnakecase',
      (Object? _) => _transformSelection((String s) => _words(s).join('_')),
      allowReadOnly: false,
    );
    _register(
      'editor.action.transformToKebabcase',
      (Object? _) => _transformSelection((String s) => _words(s).join('-')),
      allowReadOnly: false,
    );
    _register(
      'editor.action.transformToCamelcase',
      (Object? _) => _transformSelection(_camelCase),
      allowReadOnly: false,
    );
    _register(
      'editor.action.transformToPascalcase',
      (Object? _) => _transformSelection(_pascalCase),
      allowReadOnly: false,
    );
    _register(
      'editor.action.duplicateSelection',
      (Object? _) => _duplicateSelection(),
      allowReadOnly: false,
    );
    _register(
      'editor.action.transpose',
      (Object? _) => _transpose(),
      allowReadOnly: false,
    );
    // `contrib/caretOperations`: transpose the two letters around each empty
    // cursor, and move single-line selected text one character left/right
    // (the latter are exposed without default keybindings upstream).
    _register(
      'editor.action.transposeLetters',
      (Object? _) => _transposeLetters(),
      allowReadOnly: false,
    );
    _register(
      'editor.action.moveCarretLeftAction',
      (Object? _) => _moveCaret(left: true),
      allowReadOnly: false,
    );
    _register(
      'editor.action.moveCarretRightAction',
      (Object? _) => _moveCaret(left: false),
      allowReadOnly: false,
    );
    // Upstream's ids use the historical "Carret" typo; register the corrected
    // spelling as an alias too so Dart callers do not have to remember it.
    _register(
      'editor.action.moveCaretLeftAction',
      (Object? _) => _moveCaret(left: true),
      allowReadOnly: false,
    );
    _register(
      'editor.action.moveCaretRightAction',
      (Object? _) => _moveCaret(left: false),
      allowReadOnly: false,
    );
    _register(
      'editor.action.insertCursorAbove',
      (Object? _) => _addCursor(up: true),
      allowReadOnly: false,
    );
    _register(
      'editor.action.insertCursorBelow',
      (Object? _) => _addCursor(up: false),
      allowReadOnly: false,
    );
    _register(
      'cursorColumnSelectUp',
      (Object? _) => _columnSelect(direction: _ColumnSelectDirection.up),
      allowReadOnly: false,
    );
    _register(
      'cursorColumnSelectDown',
      (Object? _) => _columnSelect(direction: _ColumnSelectDirection.down),
      allowReadOnly: false,
    );
    _register(
      'cursorColumnSelectPageUp',
      (Object? argument) => _columnSelect(
        direction: _ColumnSelectDirection.up,
        steps: _viewportLinesFromArgument(argument).clamp(1, 1 << 30),
      ),
      allowReadOnly: false,
    );
    _register(
      'cursorColumnSelectPageDown',
      (Object? argument) => _columnSelect(
        direction: _ColumnSelectDirection.down,
        steps: _viewportLinesFromArgument(argument).clamp(1, 1 << 30),
      ),
      allowReadOnly: false,
    );
    _register(
      'cursorColumnSelectLeft',
      (Object? _) => _columnSelect(direction: _ColumnSelectDirection.left),
      allowReadOnly: false,
    );
    _register(
      'cursorColumnSelectRight',
      (Object? _) => _columnSelect(direction: _ColumnSelectDirection.right),
      allowReadOnly: false,
    );
    _register(
      'editor.action.insertCursorAtEndOfEachLineSelected',
      (Object? _) => _insertCursorAtLineEnds(),
      allowReadOnly: true,
    );
    _register(
      'editor.action.addSelectionToNextFindMatch',
      (Object? _) => _addOccurrence(forward: true),
      allowReadOnly: true,
    );
    _register(
      'editor.action.addSelectionToPreviousFindMatch',
      (Object? _) => _addOccurrence(forward: false),
      allowReadOnly: true,
    );
    _register(
      'editor.action.selectHighlights',
      (Object? _) => _selectAllOccurrences(),
      allowReadOnly: true,
    );
    _register('cursorUndo', (Object? _) => _cursorUndo(), allowReadOnly: true);
    _register('cursorRedo', (Object? _) => _cursorRedo(), allowReadOnly: true);
    if (_formattingService != null) {
      _register(
        'editor.action.formatDocument',
        (Object? _) => _formatDocument(),
        allowReadOnly: false,
      );
    }
    if (_rangeFormattingService != null) {
      _register(
        'editor.action.formatSelection',
        (Object? _) => _formatSelection(),
        allowReadOnly: false,
      );
    }
    _register('editor.action.applyTextEdits', (Object? argument) {
      if (argument is List<MonacoTextEdit>) {
        _applyMonacoTextEdits(argument);
      }
    }, allowReadOnly: false);
    _register('editor.action.dropText', (Object? argument) {
      if (argument is String && argument.isNotEmpty) {
        _insertDroppedText(argument);
      }
    }, allowReadOnly: false);
    _register('editor.action.toggleOvertypeInsertMode', (Object? _) {
      _options = _options.copyWith(overtype: !_options.overtype);
      _emit(options: true, userInitiated: true);
    }, allowReadOnly: true);
    _register(
      'editor.action.smartSelect.expand',
      (Object? _) => _smartSelect(expand: true),
      allowReadOnly: true,
    );
    _register(
      'editor.action.smartSelect.shrink',
      (Object? _) => _smartSelect(expand: false),
      allowReadOnly: true,
    );

    if (_clipboard != null) {
      _register(
        'editor.action.clipboardCopyAction',
        (Object? _) => _copy(),
        allowReadOnly: true,
      );
      _register(
        'editor.action.clipboardCutAction',
        (Object? _) => _cut(),
        allowReadOnly: false,
      );
      _register(
        'editor.action.clipboardPasteAction',
        (Object? _) => _paste(),
        allowReadOnly: false,
      );
    }
  }

  void _moveCommand(String id, CursorMove move, {bool extend = false}) {
    _register(id, (Object? argument) {
      _document.pushStackElement();
      final int viewportLines = _viewportLinesFromArgument(argument);
      final bool changed = _cursors.moveSelections(
        move,
        extend: extend,
        viewportLines: viewportLines,
        wordSeparators: _options.wordSeparators,
        // Upstream disables WordStartFast with multiple cursors so cursors do
        // not stop at different positions.
        wordStartFast: _cursors.length <= 1,
        positionMover: _positionMoverFor(move, viewportLines),
      );
      if (changed) {
        _emit(selection: true, userInitiated: _userCommandActive);
      }
    }, allowReadOnly: true);
  }

  /// Wrapped/folded-aware replacement for vertical moves and smart Home.
  ///
  /// The controller itself is view-agnostic; the hosting widget attaches the
  /// ViewModel so model positions can be converted to view lines first.
  Position Function(Position position, CursorColumnMemory memory)?
  _positionMoverFor(CursorMove move, int viewportLines) {
    final ViewModel? viewModel = _viewModel;
    if (viewModel == null) return null;
    switch (move) {
      case CursorMove.up:
      case CursorMove.down:
      case CursorMove.pageUp:
      case CursorMove.pageDown:
      case CursorMove.lineStartNonWhitespace:
      case CursorMove.cursorEnd:
        break;
      default:
        return null;
    }
    return (Position position, CursorColumnMemory memory) {
      final Position viewPosition = viewModel.modelToViewPosition(position);
      if (move == CursorMove.lineStartNonWhitespace) {
        final ViewLine line = viewModel.getLine(viewPosition.lineNumber);
        final String content = line.content;
        int firstNonWhitespace = 0;
        while (firstNonWhitespace < content.length &&
            (content.codeUnitAt(firstNonWhitespace) == 0x20 ||
                content.codeUnitAt(firstNonWhitespace) == 0x09)) {
          firstNonWhitespace++;
        }
        final int targetColumn = firstNonWhitespace == 0
            ? 1
            : (viewPosition.column == firstNonWhitespace + 1
                  ? 1
                  : firstNonWhitespace + 1);
        memory.clear();
        return viewModel.viewToModelPosition(
          Position(viewPosition.lineNumber, targetColumn),
        );
      }
      if (move == CursorMove.cursorEnd) {
        final int viewLineMax = viewModel.getLineMaxColumn(
          viewPosition.lineNumber,
        );
        final int modelLineMax = _document.getLineMaxColumn(
          position.lineNumber,
        );
        final bool atEndOfViewLine = viewPosition.column == viewLineMax;
        final bool atEndOfWrappedLine =
            viewLineMax - viewPosition.column == modelLineMax - position.column;
        memory.clear();
        if (atEndOfViewLine || atEndOfWrappedLine) {
          return Position(position.lineNumber, modelLineMax);
        }
        return viewModel.viewToModelPosition(
          Position(viewPosition.lineNumber, viewLineMax),
        );
      }
      final bool page =
          move == CursorMove.pageUp || move == CursorMove.pageDown;
      final bool up = move == CursorMove.up || move == CursorMove.pageUp;
      final int step = page ? (viewportLines < 1 ? 1 : viewportLines) : 1;
      final int targetLine = (viewPosition.lineNumber + (up ? -step : step))
          .clamp(1, viewModel.viewLineCount);
      if (targetLine == viewPosition.lineNumber) return position;
      final int goalColumn = memory.preferredColumn ?? viewPosition.column;
      final int targetColumn = goalColumn.clamp(
        1,
        viewModel.getLineMaxColumn(targetLine),
      );
      memory.remember(goalColumn);
      return viewModel.viewToModelPosition(Position(targetLine, targetColumn));
    };
  }

  int _viewportLinesFromArgument(Object? argument) {
    if (argument is int) return argument;
    if (argument is Map) {
      final Object? value = argument['viewportLines'];
      if (value is int) return value;
    }
    return 0;
  }

  // ---------------------------------------------------------------------------
  // Clipboard and basic edit commands (M2)
  // ---------------------------------------------------------------------------

  ({int start, int end}) _selectionOffsets(Selection selection) {
    final int anchor = _document.getOffsetAt(
      selection.getStartPosition().lineNumber,
      selection.getStartPosition().column,
    );
    final int extent = _document.getOffsetAt(
      selection.getPosition().lineNumber,
      selection.getPosition().column,
    );
    return anchor <= extent
        ? (start: anchor, end: extent)
        : (start: extent, end: anchor);
  }

  /// Ranges and metadata copied/cut for the current selection set. An empty
  /// selection copies/cuts the current line, including its line break unless
  /// it is the last line (Monaco's empty-selection clipboard behaviour).
  ({
    List<({int start, int end})> ranges,
    String text,
    bool fromEmptySelection,
    List<String>? multicursorText,
  })
  _clipboardPayload() {
    final String value = _document.getValue();
    final String eol = _document.getEOL();
    final List<({int start, int end})> ranges = <({int start, int end})>[];
    final List<String> texts = <String>[];
    for (final Selection selection in _cursors.selections) {
      final ({int start, int end}) offsets = _selectionOffsets(selection);
      if (offsets.start != offsets.end) {
        ranges.add(offsets);
        texts.add(
          value.substring(
            offsets.start.clamp(0, value.length),
            offsets.end.clamp(0, value.length),
          ),
        );
        continue;
      }
      if (!_options.emptySelectionClipboard) {
        // Upstream `cut` cannot cut an empty selection when the option is off.
        continue;
      }
      final int lineNumber = selection.getPosition().lineNumber;
      final int lineCount = _document.getLineCount();
      final int lineStart = _document.getOffsetAt(lineNumber, 1);
      final int lineEnd = lineNumber < lineCount
          ? _document.getOffsetAt(lineNumber + 1, 1)
          : _document.getOffsetAt(
              lineNumber,
              _document.getLineMaxColumn(lineNumber),
            );
      ranges.add((start: lineStart, end: lineEnd));
      texts.add(
        value.substring(
          lineStart.clamp(0, value.length),
          lineEnd.clamp(0, value.length),
        ),
      );
    }
    final bool fromEmptySelection =
        _cursors.selections.length == 1 &&
        _selectionOffsets(_cursors.selections.first).start ==
            _selectionOffsets(_cursors.selections.first).end;
    return (
      ranges: ranges,
      text: texts.join(eol),
      fromEmptySelection: fromEmptySelection,
      multicursorText: _cursors.selections.length > 1 ? texts : null,
    );
  }

  void _writeClipboard(
    String text, {
    bool fromEmptySelection = false,
    List<String>? multicursorText,
  }) {
    _lastClipboardText = text;
    _lastClipboardFromEmptySelection = fromEmptySelection;
    _lastClipboardMulticursorText = multicursorText;
    final MonacoClipboard? clipboard = _clipboard;
    if (clipboard == null) return;
    unawaited(clipboard.writeText(text).catchError((Object _) {}));
  }

  void _copy() {
    final ({int start, int end}) primary = _selectionOffsets(
      _cursors.primarySelection,
    );
    if (!_options.emptySelectionClipboard && primary.start == primary.end) {
      return;
    }
    final payload = _clipboardPayload();
    if (payload.ranges.isEmpty) return;
    _writeClipboard(
      payload.text,
      fromEmptySelection: payload.fromEmptySelection,
      multicursorText: payload.multicursorText,
    );
  }

  void _cut() {
    final ({int start, int end}) primary = _selectionOffsets(
      _cursors.primarySelection,
    );
    if (!_options.emptySelectionClipboard && primary.start == primary.end) {
      return;
    }
    final payload = _clipboardPayload();
    if (payload.ranges.isEmpty) return;
    _writeClipboard(
      payload.text,
      fromEmptySelection: payload.fromEmptySelection,
      multicursorText: payload.multicursorText,
    );
    _applyUserEditPlans(<_EditPlan>[
      for (final ({int start, int end}) range in payload.ranges)
        _EditPlan(
          start: range.start,
          end: range.end,
          text: '',
          caretBase: range.start,
        ),
    ]);
  }

  void _paste() {
    final MonacoClipboard? clipboard = _clipboard;
    if (clipboard == null) return;
    unawaited(
      clipboard
          .readText()
          .then((String? text) {
            if (_disposed || text == null) return;
            final String eol = _document.getEOL();
            final String normalized = text.replaceAll(
              RegExp(r'\r\n|\r|\n'),
              eol,
            );
            final String? stored = _lastClipboardText;
            final bool metadataMatches =
                stored != null &&
                stored.replaceAll(RegExp(r'\r\n|\r|\n'), eol) == normalized;
            final bool pasteOnNewLine =
                metadataMatches &&
                _lastClipboardFromEmptySelection &&
                _options.emptySelectionClipboard;
            final List<String>? multicursorText = metadataMatches
                ? _lastClipboardMulticursorText
                : null;
            final List<_EditPlan> plans = <_EditPlan>[];
            final List<Selection> selections = List<Selection>.of(
              _cursors.selections,
            );

            List<String>? distributed;
            if (selections.length > 1 &&
                multicursorText != null &&
                multicursorText.length == selections.length) {
              distributed = <String>[
                for (final String part in multicursorText)
                  part.replaceAll(RegExp(r'\r\n|\r|\n'), eol),
              ];
            } else if (selections.length > 1 &&
                !pasteOnNewLine &&
                _options.multiCursorPaste == MonacoMultiCursorPaste.spread) {
              String trimmed = normalized;
              if (trimmed.endsWith('\n')) {
                trimmed = trimmed.substring(0, trimmed.length - 1);
              }
              if (trimmed.endsWith('\r')) {
                trimmed = trimmed.substring(0, trimmed.length - 1);
              }
              final List<String> lines = trimmed.split(RegExp(r'\r\n|\r|\n'));
              if (lines.length == selections.length) {
                selections.sort(
                  (Selection a, Selection b) =>
                      _selectionOffsets(a).start
                          .compareTo(_selectionOffsets(b).start),
                );
                distributed = lines;
              }
            }

            if (distributed != null) {
              for (int i = 0; i < selections.length; i++) {
                final ({int start, int end}) offsets = _selectionOffsets(
                  selections[i],
                );
                plans.add(
                  _EditPlan(
                    start: offsets.start,
                    end: offsets.end,
                    text: distributed[i],
                    caretBase: offsets.start + distributed[i].length,
                  ),
                );
              }
            } else {
              final bool effectivePasteOnNewLine =
                  pasteOnNewLine &&
                  selections.every(
                    (Selection s) =>
                        s.startLineNumber == s.endLineNumber &&
                        s.startColumn == s.endColumn,
                  ) &&
                  normalized.endsWith('\n');
              for (final Selection selection in selections) {
                final ({int start, int end}) offsets = _selectionOffsets(
                  selection,
                );
                if (effectivePasteOnNewLine) {
                  final int lineStart = _document.getOffsetAt(
                    selection.getPosition().lineNumber,
                    1,
                  );
                  plans.add(
                    _EditPlan(
                      start: lineStart,
                      end: lineStart,
                      text: normalized,
                      caretBase: lineStart,
                    ),
                  );
                } else {
                  plans.add(
                    _EditPlan(
                      start: offsets.start,
                      end: offsets.end,
                      text: normalized,
                      caretBase: offsets.start + normalized.length,
                    ),
                  );
                }
              }
            }
            _applyUserEditPlans(plans);
          })
          .catchError((Object _) {}),
    );
  }

  void _deleteByCharacter({required bool left}) {
    final String value = _document.getValue();
    final int length = value.length;
    final List<_EditPlan> plans = <_EditPlan>[];
    if (left) {
      // Upstream `deleteLeft` first checks whether every caret sits between an
      // auto-closing pair and `autoClosingDelete` allows removing both chars.
      bool allAutoClosingPair = _cursors.selections.isNotEmpty;
      for (final Selection selection in _cursors.selections) {
        final ({int start, int end}) offsets = _selectionOffsets(selection);
        if (offsets.start != offsets.end ||
            !canDeleteAutoClosingPair(offsets.start)) {
          allAutoClosingPair = false;
          break;
        }
      }
      if (allAutoClosingPair) {
        for (final Selection selection in _cursors.selections) {
          final int caret = _selectionOffsets(selection).start;
          final int start = caret - 1 < 0 ? 0 : caret - 1;
          final int end = caret + 1 > length ? length : caret + 1;
          plans.add(
            _EditPlan(start: start, end: end, text: '', caretBase: start),
          );
        }
        _applyUserEditPlans(plans);
        return;
      }
    }
    for (final Selection selection in _cursors.selections) {
      final ({int start, int end}) offsets = _selectionOffsets(selection);
      if (offsets.start != offsets.end) {
        plans.add(
          _EditPlan(
            start: offsets.start,
            end: offsets.end,
            text: '',
            caretBase: offsets.start,
          ),
        );
      } else if (left && offsets.start > 0) {
        final int length = prevCharLength(value, offsets.start);
        final int start = offsets.start - (length < 1 ? 1 : length);
        plans.add(
          _EditPlan(
            start: start,
            end: offsets.start,
            text: '',
            caretBase: start,
          ),
        );
      } else if (!left && offsets.end < length) {
        final int charLength = nextCharLength(value, offsets.start);
        plans.add(
          _EditPlan(
            start: offsets.start,
            end: offsets.start + (charLength < 1 ? 1 : charLength),
            text: '',
            caretBase: offsets.start,
          ),
        );
      }
    }
    if (plans.isEmpty) return;
    _applyUserEditPlans(plans);
  }

  void _deleteByWord({required bool left}) {
    final List<_EditPlan> plans = <_EditPlan>[];
    for (final Selection selection in _cursors.selections) {
      final ({int start, int end}) offsets = _selectionOffsets(selection);
      if (offsets.start != offsets.end) {
        plans.add(
          _EditPlan(
            start: offsets.start,
            end: offsets.end,
            text: '',
            caretBase: offsets.start,
          ),
        );
        continue;
      }
      final Position caret = selection.getPosition();
      if (_tryAutoClosingPairDelete(caret, plans)) continue;
      final String lineText = _document.getLineContent(caret.lineNumber);
      if (left) {
        // `_deleteWordLeftWhitespace`: if the caret directly follows a run of
        // whitespace, delete only that run.
        if (caret.column > 1) {
          int index = caret.column - 2;
          if (_isWhitespace(lineText.codeUnitAt(index))) {
            final int runEnd = index + 1;
            while (index > 0 && _isWhitespace(lineText.codeUnitAt(index - 1))) {
              index--;
            }
            final int startOffset = _document.getOffsetAt(
              caret.lineNumber,
              index + 1,
            );
            final int endOffset = _document.getOffsetAt(
              caret.lineNumber,
              runEnd + 1,
            );
            plans.add(
              _EditPlan(
                start: startOffset,
                end: endOffset,
                text: '',
                caretBase: startOffset,
              ),
            );
            continue;
          }
        }
        final Position target = moveCursor(
          _document,
          caret,
          move: CursorMove.wordLeft,
          wordStartFast: false,
          wordSeparators: _options.wordSeparators,
        );
        final int targetOffset = _document.getOffsetAt(
          target.lineNumber,
          target.column,
        );
        if (targetOffset < offsets.start) {
          plans.add(
            _EditPlan(
              start: targetOffset,
              end: offsets.start,
              text: '',
              caretBase: targetOffset,
            ),
          );
        }
      } else {
        // `_deleteWordRightWhitespace`: if the caret sits on whitespace, delete
        // that run (without crossing the line break).
        if (caret.column <= lineText.length) {
          int index = caret.column - 1;
          if (_isWhitespace(lineText.codeUnitAt(index))) {
            final int runStart = index;
            while (index + 1 < lineText.length &&
                _isWhitespace(lineText.codeUnitAt(index + 1))) {
              index++;
            }
            final int startOffset = _document.getOffsetAt(
              caret.lineNumber,
              runStart + 1,
            );
            final int endOffset = _document.getOffsetAt(
              caret.lineNumber,
              index + 2,
            );
            plans.add(
              _EditPlan(
                start: startOffset,
                end: endOffset,
                text: '',
                caretBase: startOffset,
              ),
            );
            continue;
          }
        }
        final Position target = _nextWordEnd(caret);
        final int targetOffset = _document.getOffsetAt(
          target.lineNumber,
          target.column,
        );
        if (targetOffset > offsets.end) {
          plans.add(
            _EditPlan(
              start: offsets.end,
              end: targetOffset,
              text: '',
              caretBase: offsets.end,
            ),
          );
        }
      }
    }
    if (plans.isNotEmpty) _applyUserEditPlans(plans);
  }

  bool _isWhitespace(int c) => c == 0x20 || c == 0x09;

  List<CharacterPair> _autoClosingPairs() =>
      _languageConfigurations.get(_languageId)?.autoClosingPairs ??
      const <CharacterPair>[];

  /// Port of `CursorTypeOperations.shouldAutoClosePair` (without the token
  /// guards): whether typing [pair.open] at [caretOffset] should insert pair.
  @override
  bool canAutoClosePair(CharacterPair pair, int caretOffset) {
    final int offset = caretOffset.clamp(0, _document.getValue().length);
    final Position position = _document.getPositionAt(offset);
    final String line = _document.getLineContent(position.lineNumber);
    final String text = _document.getValue();
    final String textAfterCaret = offset < text.length
        ? text.substring(offset)
        : '';
    return auto_closing.shouldAutoClosePair(
      pair: pair,
      lineContent: line,
      caretOffsetInLine: position.column - 1,
      pairs: _autoClosingPairs(),
      mode: pair.open == pair.close
          ? _options.autoClosingQuotes
          : _options.autoClosingBrackets,
      wordSeparators: _options.wordSeparators,
      textAfterCaret: textAfterCaret,
    );
  }

  /// `editor.autoClosingDelete` is an explicit-exception option stored via
  /// `extraOptions`; default is `auto`.
  String get _autoClosingDeleteMode =>
      (_options.optionValue('autoClosingDelete') as String?) ?? 'auto';

  @override
  List<CharacterPair> get surroundingPairs {
    final LanguageConfiguration? config = _languageConfigurations.get(
      _languageId,
    );
    if (config == null) return const <CharacterPair>[];
    return config.effectiveSurroundingPairs;
  }

  void _pruneAutoClosedPairs() {
    if (_autoClosedPairs.isEmpty) return;
    final String value = _document.getValue();
    _autoClosedPairs.removeWhere((_AutoClosedPair pair) {
      if (pair.openStart < 0 ||
          pair.closeStart > value.length ||
          pair.openStart + pair.openLength > pair.closeStart) {
        return true;
      }
      for (final Selection selection in _cursors.selections) {
        final ({int start, int end}) offsets = _selectionOffsets(selection);
        if (offsets.start >= pair.openStart + pair.openLength &&
            offsets.end <= pair.closeStart) {
          return false;
        }
      }
      return true;
    });
  }

  @override
  void noteAutoClosedPair({required int openStart, required int closeOffset}) {
    _autoClosedPairs.add(
      _AutoClosedPair(
        openStart: openStart,
        openLength: closeOffset - openStart,
        closeStart: closeOffset,
      ),
    );
  }

  @override
  bool canOvertypeCloseCharacter(String ch, int caretOffset) {
    if (_options.autoClosingOvertype == MonacoAutoClosingOvertype.never) {
      return false;
    }
    if (ch.length != 1) return false;
    final List<CharacterPair> pairs = _autoClosingPairs();
    if (!pairs.any((CharacterPair p) => p.close == ch && p.close.length == 1)) {
      return false;
    }
    final String value = _document.getValue();
    if (caretOffset < 0 || caretOffset >= value.length) return false;
    if (value.codeUnitAt(caretOffset) != ch.codeUnitAt(0)) return false;
    final Position position = _document.getPositionAt(caretOffset);
    final String lineText = _document.getLineContent(position.lineNumber);
    // Do not over-type quotes after a backslash.
    final bool chIsQuote = ch == "'" || ch == '"' || ch == '`';
    final int before = position.column > 2
        ? lineText.codeUnitAt(position.column - 2)
        : 0;
    if (before == 0x5C /* backslash */ && chIsQuote) return false;
    if (_options.autoClosingOvertype == MonacoAutoClosingOvertype.auto) {
      _pruneAutoClosedPairs();
      return _autoClosedPairs.any(
        (_AutoClosedPair pair) => pair.closeStart == caretOffset,
      );
    }
    return true;
  }

  @override
  bool canDeleteAutoClosingPair(int caretOffset) {
    final String mode = _autoClosingDeleteMode;
    if (mode == 'never') return false;
    if (_options.autoClosingBrackets == MonacoAutoClosingBehavior.never &&
        _options.autoClosingQuotes == MonacoAutoClosingBehavior.never) {
      return false;
    }
    final String value = _document.getValue();
    if (caretOffset <= 0 || caretOffset >= value.length) return false;
    final Position position = _document.getPositionAt(caretOffset);
    final String lineText = _document.getLineContent(position.lineNumber);
    final int beforeIndex = position.column - 2;
    final int afterIndex = position.column - 1;
    if (beforeIndex < 0 || afterIndex >= lineText.length) return false;
    final String before = lineText.substring(beforeIndex, beforeIndex + 1);
    final String after = lineText.substring(afterIndex, afterIndex + 1);
    bool found = false;
    for (final CharacterPair pair in _autoClosingPairs()) {
      if (pair.open.length != 1 || pair.close.length != 1) continue;
      if (pair.open != before || pair.close != after) continue;
      final bool isQuote = pair.open == pair.close;
      if (isQuote) {
        if (_options.autoClosingQuotes == MonacoAutoClosingBehavior.never) {
          continue;
        }
      } else {
        if (_options.autoClosingBrackets == MonacoAutoClosingBehavior.never) {
          continue;
        }
      }
      found = true;
      break;
    }
    if (!found) return false;
    if (mode == 'auto') {
      _pruneAutoClosedPairs();
      return _autoClosedPairs.any(
        (_AutoClosedPair pair) =>
            pair.closeStart == caretOffset && pair.openStart == caretOffset - 1,
      );
    }
    return true;
  }

  @override
  bool canSurroundSelection(
    CharacterPair pair,
    int startOffset,
    int endOffset,
  ) {
    if (endOffset <= startOffset) return false;
    final bool isQuote = pair.open == pair.close;
    final MonacoAutoSurround surround = _options.autoSurround;
    if (surround == MonacoAutoSurround.never) return false;
    if (isQuote) {
      if (surround != MonacoAutoSurround.quotes &&
          surround != MonacoAutoSurround.languageDefined) {
        return false;
      }
    } else {
      if (surround != MonacoAutoSurround.brackets &&
          surround != MonacoAutoSurround.languageDefined) {
        return false;
      }
    }
    final List<CharacterPair> pairs = surroundingPairs;
    if (!pairs.any(
      (CharacterPair p) => p.open == pair.open && p.close == pair.close,
    )) {
      return false;
    }
    final String value = _document.getValue();
    final int start = startOffset.clamp(0, value.length);
    final int end = endOffset.clamp(start, value.length);
    final String selected = value.substring(start, end);
    // Reject a whitespace-only selection (`[^ 	]` per selected line).
    if (!RegExp(r'[^ \t\r\n]').hasMatch(selected)) return false;
    // Typing a quote on top of another quote disables surround selection.
    if (isQuote &&
        end - start == 1 &&
        (selected == "'" || selected == '"' || selected == '`')) {
      return false;
    }
    return true;
  }

  /// Used by `deleteWordLeft` (upstream `CursorDeleteOperations` runs the same
  /// auto-closing-pair delete check at the start of word deletion).
  bool _tryAutoClosingPairDelete(Position caret, List<_EditPlan> plans) {
    final String value = _document.getValue();
    final int caretOffset = _document.getOffsetAt(
      caret.lineNumber,
      caret.column,
    );
    if (!canDeleteAutoClosingPair(caretOffset)) return false;
    final Position startPosition = _document.getPositionAt(caretOffset - 1);
    final Position endPosition = _document.getPositionAt(caretOffset + 1);
    final String before = value.substring(caretOffset - 1, caretOffset);
    final String after = value.substring(caretOffset, caretOffset + 1);
    for (final CharacterPair pair in _autoClosingPairs()) {
      if (pair.open == before && pair.close == after) {
        final int start = _document.getOffsetAt(
          startPosition.lineNumber,
          startPosition.column,
        );
        final int end = _document.getOffsetAt(
          endPosition.lineNumber,
          endPosition.column,
        );
        plans.add(
          _EditPlan(start: start, end: end, text: '', caretBase: start),
        );
        return true;
      }
    }
    return false;
  }

  /// 1:1-ish `deleteWordRight` with `WordEnd` navigation: delete through the
  /// end of the next word, skipping leading whitespace.
  Position _nextWordEnd(Position position) {
    final WordCharacterClassifier classifier = getMapForWordSeparators(
      _options.wordSeparators,
    );
    final int lineCount = _document.getLineCount();
    int line = position.lineNumber;
    int index = position.column - 1;
    while (true) {
      final String text = _document.getLineContent(line);
      while (index < text.length &&
          classifier.get(text.codeUnitAt(index)) ==
              WordCharacterClass.whitespace) {
        index++;
      }
      if (index >= text.length) {
        if (line >= lineCount) return Position(line, text.length + 1);
        line++;
        index = 0;
        continue;
      }
      final int targetClass = classifier.get(text.codeUnitAt(index));
      while (index < text.length &&
          classifier.get(text.codeUnitAt(index)) == targetClass) {
        index++;
      }
      return Position(line, index + 1);
    }
  }

  Future<void> _formatDocument() async {
    final DocumentFormattingService? service = _formattingService;
    if (service == null) return;
    final int version = _document.getVersionId();
    final List<MonacoTextEdit>? edits = await service.provideFormatting(
      controller: this,
    );
    if (_disposed || edits == null || edits.isEmpty) return;
    if (_document.getVersionId() != version) return;
    _applyMonacoTextEdits(edits);
  }

  Future<void> _formatSelection() async {
    final DocumentRangeFormattingService? service = _rangeFormattingService;
    if (service == null) return;
    final int version = _document.getVersionId();
    final Selection selection = _cursors.primarySelection;
    final Range range = Range(
      selection.startLineNumber,
      selection.startColumn,
      selection.endLineNumber,
      selection.endColumn,
    );
    final List<MonacoTextEdit>? edits = await service.provideFormatting(
      controller: this,
      range: range,
    );
    if (_disposed || edits == null || edits.isEmpty) return;
    if (_document.getVersionId() != version) return;
    _applyMonacoTextEdits(edits);
  }

  /// 1:1 `TextModel._validatePosition` (surrogate-pair aware).
  Position _validatePosition(int rawLineNumber, int rawColumn) {
    final int lineCount = _document.getLineCount();
    if (rawLineNumber < 1) return const Position(1, 1);
    if (rawLineNumber > lineCount) {
      return Position(lineCount, _document.getLineMaxColumn(lineCount));
    }
    final int lineNumber = rawLineNumber;
    if (rawColumn <= 1) return Position(lineNumber, 1);
    final String lineContent = _document.getLineContent(lineNumber);
    final int maxColumn = lineContent.length + 1;
    if (rawColumn >= maxColumn) return Position(lineNumber, maxColumn);
    final int charCodeBefore = lineContent.codeUnitAt(rawColumn - 2);
    if (charCodeBefore >= 0xD800 && charCodeBefore <= 0xDBFF) {
      return Position(lineNumber, rawColumn - 1);
    }
    return Position(lineNumber, rawColumn);
  }

  /// 1:1 `TextModel.validateRange` with surrogate-pair expansion. Out-of-range
  /// positions are clamped and ranges that split a high/low surrogate pair are
  /// expanded to include the whole pair.
  Range _validateRange(Range range) {
    final Position start = _validatePosition(
      range.startLineNumber,
      range.startColumn,
    );
    final Position end = _validatePosition(
      range.endLineNumber,
      range.endColumn,
    );
    final int startLineNumber = start.lineNumber;
    final int startColumn = start.column;
    final int endLineNumber = end.lineNumber;
    final int endColumn = end.column;
    final String startLineText = _document.getLineContent(startLineNumber);
    final bool startInsideSurrogatePair =
        startColumn > 1 &&
        startColumn - 2 < startLineText.length &&
        startLineText.codeUnitAt(startColumn - 2) >= 0xD800 &&
        startLineText.codeUnitAt(startColumn - 2) <= 0xDBFF;
    final String endLineText = _document.getLineContent(endLineNumber);
    final bool endInsideSurrogatePair =
        endColumn > 1 &&
        endColumn <= endLineText.length &&
        endLineText.codeUnitAt(endColumn - 2) >= 0xD800 &&
        endLineText.codeUnitAt(endColumn - 2) <= 0xDBFF;
    if (!startInsideSurrogatePair && !endInsideSurrogatePair) {
      return Range(startLineNumber, startColumn, endLineNumber, endColumn);
    }
    if (startLineNumber == endLineNumber && startColumn == endColumn) {
      final int col = startColumn - 1 < 1 ? 1 : startColumn - 1;
      return Range(startLineNumber, col, endLineNumber, col);
    }
    if (startInsideSurrogatePair && endInsideSurrogatePair) {
      return Range(
        startLineNumber,
        startColumn - 1,
        endLineNumber,
        endColumn + 1,
      );
    }
    if (startInsideSurrogatePair) {
      return Range(startLineNumber, startColumn - 1, endLineNumber, endColumn);
    }
    return Range(startLineNumber, startColumn, endLineNumber, endColumn + 1);
  }

  void _applyMonacoTextEdits(List<MonacoTextEdit> edits) {
    final List<_EditPlan> plans = <_EditPlan>[];
    for (final MonacoTextEdit edit in edits) {
      final Range validated = _validateRange(edit.range);
      final int start = _document.getOffsetAt(
        validated.startLineNumber,
        validated.startColumn,
      );
      final int end = _document.getOffsetAt(
        validated.endLineNumber,
        validated.endColumn,
      );
      if (end < start) continue;
      plans.add(
        _EditPlan(start: start, end: end, text: edit.newText, caretBase: start),
      );
    }
    if (plans.isEmpty) return;
    plans.sort((_EditPlan a, _EditPlan b) => a.start.compareTo(b.start));
    _applyUserEditPlansMappingSelections(plans);
  }

  void _insertDroppedText(String text) {
    final String eol = _document.getEOL();
    final String normalized = text.replaceAll(RegExp(r'\r\n|\r|\n'), eol);
    final String value = _document.getValue();
    final ({int start, int end}) offsets = _selectionOffsets(
      _cursors.primarySelection,
    );
    final String next =
        value.substring(0, offsets.start) +
        normalized +
        value.substring(offsets.end);
    final int caret = offsets.start + normalized.length;
    applyTextInput(
      next,
      selectionAnchorOffset: caret,
      selectionExtentOffset: caret,
      closeUndoGroup: true,
    );
  }

  /// Inserts a Monaco snippet at the current selection and starts its tab-stop
  /// session. The returned session can be advanced with Tab/Shift+Tab.
  SnippetSession insertSnippet(
    String source, {
    Map<String, String> variables = const <String, String>{},
  }) {
    _checkNotDisposed();
    _snippetSession?.dispose();
    final SnippetSession session = SnippetSession.fromSource(
      controller: this,
      source: source,
      variables: variables,
    );
    _snippetSession = session;
    session.start();
    return session;
  }

  void _insertSnippetCommand(Object? argument) {
    if (argument is String) {
      insertSnippet(argument);
      return;
    }
    if (argument is Map<Object?, Object?>) {
      final Object? source = argument['snippet'] ?? argument['template'];
      if (source is! String) return;
      final Object? rawVariables = argument['variables'];
      final Map<String, String> variables = <String, String>{};
      if (rawVariables is Map) {
        for (final Object? key in rawVariables.keys) {
          final Object? value = rawVariables[key];
          if (key is String && value is String) {
            variables[key] = value;
          }
        }
      }
      insertSnippet(source, variables: variables);
    }
  }

  void _insertTab() {
    final SnippetSession? snippet = _snippetSession;
    if (snippet != null && snippet.isActive) {
      if (!snippet.next()) {
        snippet.dispose();
        _snippetSession = null;
      }
      return;
    }
    final bool insertSpaces = this.insertSpaces;
    final int tabSize = this.tabSize;
    final List<_EditPlan> plans = <_EditPlan>[];
    final Set<int> linesToIndent = <int>{};
    for (final Selection selection in _cursors.selections) {
      final ({int start, int end}) offsets = _selectionOffsets(selection);
      final Position startPosition = _document.getPositionAt(offsets.start);
      if (offsets.start == offsets.end) {
        final String lineText = _document.getLineContent(
          startPosition.lineNumber,
        );
        if (lineText.trim().isEmpty) {
          final String? good = _goodIndentForLine(startPosition.lineNumber);
          if (good != null && !lineText.startsWith(good)) {
            final int lineStart = _document.getOffsetAt(
              startPosition.lineNumber,
              1,
            );
            plans.add(
              _EditPlan(
                start: lineStart,
                end: lineStart + lineText.length,
                text: good,
                caretBase: lineStart + good.length,
              ),
            );
            continue;
          }
        }
        final int visibleColumn = _visibleColumnAt(
          lineText,
          startPosition.column - 1,
          tabSize,
        );
        final int spacesToNextStop = tabSize - (visibleColumn % tabSize);
        final String indent = insertSpaces ? ' ' * spacesToNextStop : '\t';
        plans.add(
          _EditPlan(
            start: offsets.start,
            end: offsets.end,
            text: indent,
            caretBase: offsets.start + indent.length,
          ),
        );
        continue;
      }
      if (selection.startLineNumber == selection.endLineNumber) {
        final int lineMax = _document.getLineMaxColumn(
          selection.startLineNumber,
        );
        if (selection.startColumn != 1 || selection.endColumn != lineMax) {
          final String lineText = _document.getLineContent(
            selection.startLineNumber,
          );
          final int visibleColumn = _visibleColumnAt(
            lineText,
            selection.startColumn - 1,
            tabSize,
          );
          final int spacesToNextStop = tabSize - (visibleColumn % tabSize);
          final String indent = insertSpaces ? ' ' * spacesToNextStop : '\t';
          plans.add(
            _EditPlan(
              start: offsets.start,
              end: offsets.end,
              text: indent,
              caretBase: offsets.start + indent.length,
            ),
          );
          continue;
        }
      }
      int startLine = selection.startLineNumber;
      int endLine = selection.endLineNumber;
      if (endLine > startLine && selection.endColumn == 1) endLine--;
      for (int line = startLine; line <= endLine; line++) {
        linesToIndent.add(line);
      }
    }
    if (linesToIndent.isNotEmpty) {
      _changeLineIndent(indent: true, lines: linesToIndent.toList()..sort());
    }
    if (plans.isNotEmpty) _applyUserEditPlans(plans);
  }

  int _visibleColumnAt(String lineText, int columnZeroBased, int tabSize) {
    final int limit = columnZeroBased.clamp(0, lineText.length);
    int column = 0;
    for (int i = 0; i < limit; i++) {
      column += lineText.codeUnitAt(i) == 0x09
          ? tabSize - (column % tabSize)
          : 1;
    }
    return column;
  }

  void _insertLine({required bool before}) {
    final String eol = _document.getEOL();
    final Set<int> handledLines = <int>{};
    final List<_EditPlan> plans = <_EditPlan>[];
    for (final Selection selection in _cursors.selections) {
      final Position position = selection.getPosition();
      if (!handledLines.add(position.lineNumber)) continue;
      final String content = _document.getLineContent(position.lineNumber);
      final String indent = _leadingWhitespace(content);
      if (before) {
        final int lineStart = _document.getOffsetAt(position.lineNumber, 1);
        final String inserted = '$indent$eol';
        plans.add(
          _EditPlan(
            start: lineStart,
            end: lineStart,
            text: inserted,
            caretBase: lineStart + indent.length,
          ),
        );
      } else {
        final int lineEnd = _document.getOffsetAt(
          position.lineNumber,
          _document.getLineMaxColumn(position.lineNumber),
        );
        final String inserted = '$eol$indent';
        plans.add(
          _EditPlan(
            start: lineEnd,
            end: lineEnd,
            text: inserted,
            caretBase: lineEnd + eol.length + indent.length,
          ),
        );
      }
    }
    if (plans.isNotEmpty) _applyUserEditPlans(plans);
  }

  void _jumpToBracket() {
    final List<Selection> before = _cursors.selections;
    final List<Selection> next = <Selection>[];
    bool changed = false;
    for (final Selection selection in before) {
      final Position caret = selection.getPosition();
      final ({Position open, Position close})? match = findMatchingBrackets(
        _document,
        caret,
      );
      if (match == null) {
        next.add(selection);
        continue;
      }
      final int caretOffset = _document.getOffsetAt(
        caret.lineNumber,
        caret.column,
      );
      final int openOffset = _document.getOffsetAt(
        match.open.lineNumber,
        match.open.column,
      );
      final Position target = caretOffset == openOffset
          ? match.close
          : match.open;
      next.add(Selection.collapsed(target));
      changed = true;
    }
    if (!changed) return;
    _cursors.setSelections(next);
    _emit(selection: true, userInitiated: true);
  }

  String _leadingWhitespace(String content) {
    int end = 0;
    while (end < content.length &&
        (content.codeUnitAt(end) == 0x20 || content.codeUnitAt(end) == 0x09)) {
      end++;
    }
    return content.substring(0, end);
  }

  bool _matchesPattern(String? pattern, String text) {
    if (pattern == null || pattern.isEmpty) return false;
    try {
      return RegExp(pattern).hasMatch(text);
    } on FormatException {
      return false;
    }
  }

  /// OnEnterRule patterns are optional upstream; an unset/empty pattern
  /// matches everything (the old `new RegExp('')` behavior).
  bool _matchesRulePattern(String? pattern, String text) {
    if (pattern == null || pattern.isEmpty) return true;
    return _matchesPattern(pattern, text);
  }

  String _unshiftIndent(String indentation) {
    if (indentation.isEmpty) return indentation;
    if (!insertSpaces) {
      return indentation.startsWith('\t')
          ? indentation.substring(1)
          : indentation;
    }
    int end = indentation.length;
    int remove = tabSize;
    while (remove > 0 && end > 0 && indentation.codeUnitAt(end - 1) == 0x20) {
      end--;
      remove--;
    }
    return indentation.substring(0, end);
  }

  /// Port of the `decreaseIndentPattern` branch of `getIndentActionForType`
  /// (`autoIndent.ts:360-420`): typing a character that makes the line match
  /// `decreaseIndentPattern` outdents the line to its inherited indentation.
  ({int start, int end, String text, int caretDelta})? _typingAutoIndentEdit({
    required String oldValue,
    required int prefix,
    required int oldEndOffset,
    required String inserted,
  }) {
    if (_options.autoIndent != MonacoAutoIndent.full) return null;
    if (inserted.length != 1 || oldEndOffset != prefix) return null;
    final LanguageConfiguration? config = _languageConfigurations.get(
      _languageId,
    );
    final IndentationRules? rules = config?.indentationRules;
    if (rules == null) return null;
    final Position position = _document.getPositionAt(prefix);
    final String lineText = _document.getLineContent(position.lineNumber);
    final String currentIndent = _leadingWhitespace(lineText);
    final int lineStart = _document.getOffsetAt(position.lineNumber, 1);
    if (prefix - lineStart < currentIndent.length) return null;
    final String beforeLine = oldValue.substring(lineStart, prefix);
    final String afterLine = oldValue.substring(
      prefix,
      lineStart + lineText.length,
    );
    final String textAround = beforeLine + afterLine;
    final String textAroundWithCharacter = beforeLine + inserted + afterLine;
    if (_matchesPattern(rules.decreaseIndentPattern, textAround) ||
        !_matchesPattern(
          rules.decreaseIndentPattern,
          textAroundWithCharacter,
        )) {
      return null;
    }
    final ({String indent, bool actionIndent}) inherited =
        _inheritIndentForLine(position.lineNumber);
    String indentation = inherited.indent;
    if (!inherited.actionIndent) indentation = _unshiftIndent(indentation);
    if (indentation == currentIndent) return null;
    final String codeBefore = beforeLine.substring(currentIndent.length);
    final String newText = indentation + codeBefore + inserted;
    return (
      start: lineStart,
      end: prefix,
      text: newText,
      caretDelta: indentation.length - currentIndent.length,
    );
  }

  /// 1:1-ish `getInheritIndentForLine`: the previous non-empty line's
  /// indentation, shifted by `indentationRules.increaseIndentPattern` /
  /// `decreaseIndentPattern`. Falls back to the bracket heuristic when the
  /// language has no indentation rules.
  ({String indent, bool actionIndent}) _inheritIndentForLine(int lineNumber) {
    final LanguageConfiguration? config = _languageConfigurations.get(
      _languageId,
    );
    final IndentationRules? rules = config?.indentationRules;
    final String indentUnit = insertSpaces ? ' ' * tabSize : '\t';
    for (int line = lineNumber - 1; line >= 1; line--) {
      final String content = _document.getLineContent(line);
      if (content.trim().isEmpty) continue;
      final String leading = _leadingWhitespace(content);
      if (rules != null) {
        if (_matchesPattern(rules.increaseIndentPattern, content)) {
          return (indent: leading + indentUnit, actionIndent: true);
        }
        if (_matchesPattern(rules.decreaseIndentPattern, content)) {
          return (indent: leading, actionIndent: false);
        }
        return (indent: leading, actionIndent: false);
      }
      final String trimmed = content.trimRight();
      for (final CharacterPair pair
          in config?.brackets ?? const <CharacterPair>[]) {
        if (trimmed.endsWith(pair.open)) {
          return (indent: leading + indentUnit, actionIndent: true);
        }
      }
      if (trimmed.endsWith('{') ||
          trimmed.endsWith('[') ||
          trimmed.endsWith('(')) {
        return (indent: leading + indentUnit, actionIndent: true);
      }
      return (indent: leading, actionIndent: false);
    }
    return (indent: '', actionIndent: false);
  }

  /// Used by Tab on an empty/whitespace-only line: upstream `TabOperation`
  /// calls `_goodIndentForLine`, which uses the language indentation rules
  /// (`increaseIndentPattern` from the previous non-empty line) rather than a
  /// hard-coded bracket heuristic.
  String? _goodIndentForLine(int lineNumber) {
    final LanguageConfiguration? config = _languageConfigurations.get(
      _languageId,
    );
    final IndentationRules? rules = config?.indentationRules;
    final String indentUnit = insertSpaces ? ' ' * tabSize : '\t';
    for (int line = lineNumber - 1; line >= 1; line--) {
      final String content = _document.getLineContent(line);
      if (content.trim().isEmpty) continue;
      final String leading = _leadingWhitespace(content);
      if (rules != null) {
        if (_matchesPattern(rules.increaseIndentPattern, content)) {
          return leading + indentUnit;
        }
        if (_matchesPattern(rules.decreaseIndentPattern, content)) {
          return _unshiftIndent(leading);
        }
      }
      final String trimmed = content.trimRight();
      for (final CharacterPair pair
          in config?.brackets ?? const <CharacterPair>[]) {
        if (trimmed.endsWith(pair.open)) return leading + indentUnit;
      }
      if (trimmed.endsWith('{') ||
          trimmed.endsWith('[') ||
          trimmed.endsWith('(')) {
        return leading + indentUnit;
      }
      return leading;
    }
    return null;
  }

  void _insertNewline() {
    final LanguageConfiguration? config = _languageConfigurations.get(
      _languageId,
    );
    final String eol = _document.getEOL();
    final bool insertSpaces = this.insertSpaces;
    final int tabSize = this.tabSize;
    final String indentUnit = insertSpaces ? ' ' * tabSize : '\t';
    final List<_EditPlan> plans = <_EditPlan>[];
    final MonacoAutoIndent autoIndent = _options.autoIndent;
    final bool advancedOrFull =
        autoIndent == MonacoAutoIndent.advanced ||
        autoIndent == MonacoAutoIndent.full;
    final bool bracketsOrMore =
        autoIndent == MonacoAutoIndent.brackets || advancedOrFull;

    for (final Selection selection in _cursors.selections) {
      final ({int start, int end}) offsets = _selectionOffsets(selection);
      final Position startPosition = _document.getPositionAt(offsets.start);
      final String lineContent = _document.getLineContent(
        startPosition.lineNumber,
      );
      final String currentIndent = _leadingWhitespace(lineContent);
      final int caretIndex = (startPosition.column - 1).clamp(
        0,
        lineContent.length,
      );
      final String before = lineContent.substring(0, caretIndex);
      final String after = lineContent.substring(caretIndex);
      final String previousLineText = startPosition.lineNumber > 1
          ? _document.getLineContent(startPosition.lineNumber - 1)
          : '';

      bool handled = false;
      OnEnterAction action = OnEnterAction.none;
      String appendText = '';
      int removeText = 0;

      // (1) onEnterRules, only at autoIndent >= advanced.
      if (advancedOrFull) {
        for (final OnEnterRule rule
            in config?.onEnterRules ?? const <OnEnterRule>[]) {
          if (!_matchesRulePattern(rule.afterPattern, before)) continue;
          if (!_matchesRulePattern(rule.beforePattern, after)) continue;
          if (rule.previousLineText != null &&
              !_matchesRulePattern(rule.previousLineText, previousLineText)) {
            continue;
          }
          action = rule.action;
          appendText = rule.appendText ?? '';
          removeText = rule.removeText ?? 0;
          handled = true;
          break;
        }
      }

      // (2)/(4) bracket special cases, only at autoIndent >= brackets.
      if (!handled && bracketsOrMore) {
        final List<CharacterPair> brackets =
            config?.brackets ??
            const <CharacterPair>[
              CharacterPair('(', ')'),
              CharacterPair('{', '}'),
              CharacterPair('[', ']'),
            ];
        bool beforeOpen = false;
        bool afterClose = false;
        if (before.isNotEmpty && before.trimRight().isNotEmpty) {
          for (final CharacterPair pair in brackets) {
            if (pair.open.isNotEmpty &&
                before.trimRight().endsWith(pair.open)) {
              beforeOpen = true;
              break;
            }
          }
        }
        if (after.isNotEmpty && after.trimLeft().isNotEmpty) {
          for (final CharacterPair pair in brackets) {
            if (pair.close.isNotEmpty &&
                after.trimLeft().startsWith(pair.close)) {
              afterClose = true;
              break;
            }
          }
        }
        if (beforeOpen && afterClose) {
          action = OnEnterAction.indentOutdent;
          handled = true;
        } else if (beforeOpen) {
          action = OnEnterAction.indent;
          handled = true;
        }
      }

      String nextIndent = currentIndent;
      String inserted;
      int caretBase;
      if (autoIndent == MonacoAutoIndent.none) {
        inserted = eol;
        caretBase = offsets.start + inserted.length;
      } else if (autoIndent == MonacoAutoIndent.keep) {
        nextIndent = currentIndent;
        inserted = eol + nextIndent;
        caretBase = offsets.start + inserted.length;
      } else if (handled) {
        String indentation = currentIndent;
        if (removeText > 0) {
          final int end = indentation.length - removeText;
          indentation = end <= 0 ? '' : indentation.substring(0, end);
        }
        String append;
        if (appendText.isEmpty) {
          append =
              (action == OnEnterAction.indent ||
                  action == OnEnterAction.indentOutdent)
              ? indentUnit
              : '';
        } else if (action == OnEnterAction.indent) {
          append = indentUnit + appendText;
        } else {
          append = appendText;
        }
        if (action == OnEnterAction.indentOutdent) {
          final String increasedIndent = indentation + append;
          final String normalIndent = indentation;
          inserted = '$eol$increasedIndent$eol$normalIndent';
          // Cursor lands on the first (indented) new line.
          caretBase = offsets.start + eol.length + increasedIndent.length;
        } else {
          if (action == OnEnterAction.outdent) {
            nextIndent = _unshiftIndent(indentation) + append;
          } else {
            nextIndent = indentation + append;
          }
          inserted = eol + nextIndent;
          caretBase = offsets.start + inserted.length;
        }
      } else if (autoIndent == MonacoAutoIndent.full) {
        final IndentationRules? rules = config?.indentationRules;
        if (rules != null &&
            _matchesPattern(rules.increaseIndentPattern, before)) {
          nextIndent = currentIndent + indentUnit;
        } else if (rules != null &&
            after.trim().isNotEmpty &&
            _matchesPattern(rules.decreaseIndentPattern, after)) {
          nextIndent = currentIndent;
        } else if (rules != null &&
            _matchesPattern(rules.increaseIndentPattern, lineContent)) {
          nextIndent = currentIndent + indentUnit;
        }
        inserted = eol + nextIndent;
        caretBase = offsets.start + inserted.length;
      } else {
        inserted = eol + nextIndent;
        caretBase = offsets.start + inserted.length;
      }
      plans.add(
        _EditPlan(
          start: offsets.start,
          end: offsets.end,
          text: inserted,
          caretBase: caretBase,
        ),
      );
    }
    if (plans.isNotEmpty) _applyUserEditPlans(plans);
  }

  Selection _selectionFromOffsetsForward(int start, int end) {
    final Position a = _document.getPositionAt(start);
    final Position b = _document.getPositionAt(end);
    return Selection(a.lineNumber, a.column, b.lineNumber, b.column);
  }

  void _smartSelect({required bool expand}) {
    final List<Selection> current = _cursors.selections;
    if (_smartSelectCurrent == null ||
        !Selection.selectionsArrEqual(current, _smartSelectCurrent)) {
      _smartSelectStack.clear();
    }

    if (!expand) {
      if (_smartSelectStack.isEmpty) return;
      final List<Selection> previous = _smartSelectStack.removeLast();
      _smartSelectCurrent = previous;
      _cursors.setSelections(previous);
      _emit(selection: true, userInitiated: true);
      return;
    }

    final int lineCount = _document.getLineCount();
    final int documentLength = _document.getValue().length;
    final List<Selection> expanded = <Selection>[];
    bool changed = false;
    for (final Selection selection in current) {
      final ({int start, int end}) offsets = _selectionOffsets(selection);
      Selection next = selection;
      if (offsets.start == offsets.end) {
        final PositionRange? word = wordRangeAt(
          _document,
          selection.getPosition(),
          wordSeparators: _options.wordSeparators,
        );
        if (word != null) {
          next = Selection(
            word.start.lineNumber,
            word.start.column,
            word.end.lineNumber,
            word.end.column,
          );
        } else {
          final int line = selection.getPosition().lineNumber;
          final int lineStart = _document.getOffsetAt(line, 1);
          final int lineEnd = line < lineCount
              ? _document.getOffsetAt(line + 1, 1)
              : documentLength;
          next = _selectionFromOffsetsForward(lineStart, lineEnd);
        }
      } else {
        final int startLine = selection.startLineNumber;
        final int endLine = selection.endLineNumber;
        final int lineStart = _document.getOffsetAt(startLine, 1);
        final int lineContentEnd = _document.getOffsetAt(
          endLine,
          _document.getLineMaxColumn(endLine),
        );
        final int lineWithEolEnd = endLine < lineCount
            ? _document.getOffsetAt(endLine + 1, 1)
            : lineContentEnd;
        if (offsets.start != lineStart || offsets.end != lineContentEnd) {
          next = _selectionFromOffsetsForward(lineStart, lineContentEnd);
        } else if (lineWithEolEnd != lineContentEnd) {
          next = _selectionFromOffsetsForward(lineStart, lineWithEolEnd);
        } else if (offsets.start != 0 || offsets.end != documentLength) {
          next = _selectionFromOffsetsForward(0, documentLength);
        }
      }
      if (next != selection) changed = true;
      expanded.add(next);
    }
    if (!changed) return;
    _smartSelectStack.add(current);
    _smartSelectCurrent = expanded;
    _cursors.setSelections(expanded);
    _emit(selection: true, userInitiated: true);
  }

  void _insertCursorAtLineEnds() {
    final ({int startLine, int endLine}) range = _primaryLineRange();
    final List<Selection> selections = <Selection>[
      for (int line = range.startLine; line <= range.endLine; line++)
        Selection.collapsed(Position(line, _document.getLineMaxColumn(line))),
    ];
    if (selections.isEmpty) return;
    _cursors.setSelections(selections);
    _emit(selection: true, userInitiated: true);
  }

  void _pushCursorHistory(List<Selection> before) {
    _cursorUndoStack.add(before);
    if (_cursorUndoStack.length > 50) _cursorUndoStack.removeAt(0);
    _cursorRedoStack.clear();
  }

  void _cursorUndo() {
    if (_cursorUndoStack.isEmpty) return;
    _replayingCursorHistory = true;
    _cursorRedoStack.add(_cursors.selections);
    try {
      _cursors.setSelections(_cursorUndoStack.removeLast());
      _emit(selection: true, userInitiated: true);
    } finally {
      _replayingCursorHistory = false;
    }
  }

  void _cursorRedo() {
    if (_cursorRedoStack.isEmpty) return;
    _replayingCursorHistory = true;
    _cursorUndoStack.add(_cursors.selections);
    if (_cursorUndoStack.length > 50) _cursorUndoStack.removeAt(0);
    try {
      _cursors.setSelections(_cursorRedoStack.removeLast());
      _emit(selection: true, userInitiated: true);
    } finally {
      _replayingCursorHistory = false;
    }
  }

  void _addCursor({required bool up, int steps = 1}) {
    final List<Selection> before = _cursors.selections;
    final List<Position> targets = <Position>[];
    final int lineCount = _document.getLineCount();
    for (final Selection selection in before) {
      final Position position = selection.getPosition();
      final int line = position.lineNumber + (up ? -steps : steps);
      if (line < 1 || line > lineCount) continue;
      final int column = position.column.clamp(
        1,
        _document.getLineMaxColumn(line),
      );
      targets.add(Position(line, column));
    }
    if (targets.isEmpty) return;
    for (final Position target in targets) {
      _cursors.addCursor(target);
    }
    if (!Selection.selectionsArrEqual(before, _cursors.selections)) {
      _emit(selection: true, userInitiated: true);
    }
  }

  void _columnSelect({
    required _ColumnSelectDirection direction,
    int steps = 1,
  }) {
    final List<Selection> current = _cursors.selections;
    final List<Selection>? last = _columnSelectLastSelections;
    if (last == null || !Selection.selectionsArrEqual(current, last)) {
      final Position position = _cursors.primarySelection.getPosition();
      _columnSelectFromLine = position.lineNumber;
      _columnSelectToLine = position.lineNumber;
      _columnSelectFromColumn = position.column;
      _columnSelectToColumn = position.column;
    }
    final int lineCount = _document.getLineCount();
    final int step = steps < 1 ? 1 : steps;
    switch (direction) {
      case _ColumnSelectDirection.up:
        _columnSelectToLine = (_columnSelectToLine - step).clamp(1, lineCount);
        break;
      case _ColumnSelectDirection.down:
        _columnSelectToLine = (_columnSelectToLine + step).clamp(1, lineCount);
        break;
      case _ColumnSelectDirection.left:
        if (_columnSelectToColumn > 1) _columnSelectToColumn--;
        break;
      case _ColumnSelectDirection.right:
        final int minLine = _columnSelectFromLine <= _columnSelectToLine
            ? _columnSelectFromLine
            : _columnSelectToLine;
        final int maxLine = _columnSelectFromLine <= _columnSelectToLine
            ? _columnSelectToLine
            : _columnSelectFromLine;
        int maxColumn = 1;
        for (int line = minLine; line <= maxLine; line++) {
          final int lineMax = _document.getLineMaxColumn(line);
          if (lineMax > maxColumn) maxColumn = lineMax;
        }
        if (_columnSelectToColumn < maxColumn) _columnSelectToColumn++;
        break;
    }
    final int startLine = _columnSelectFromLine <= _columnSelectToLine
        ? _columnSelectFromLine
        : _columnSelectToLine;
    final int endLine = _columnSelectFromLine <= _columnSelectToLine
        ? _columnSelectToLine
        : _columnSelectFromLine;
    final List<Selection> selections = <Selection>[];
    for (int line = startLine; line <= endLine; line++) {
      final int lineMax = _document.getLineMaxColumn(line);
      final int startColumn = _columnSelectFromColumn.clamp(1, lineMax);
      final int endColumn = _columnSelectToColumn.clamp(1, lineMax);
      selections.add(Selection(line, startColumn, line, endColumn));
    }
    if (selections.isEmpty) return;
    _cursors.setSelections(selections);
    _columnSelectLastSelections = selections;
    _emit(selection: true, userInitiated: true);
  }

  List<FindMatch> _findOccurrences(String text) {
    if (text.isEmpty) return const <FindMatch>[];
    final SearchParams params = SearchParams(text, false, false, null);
    final int lastLine = _document.getLineCount();
    return TextModelSearch.findMatches(
      _document,
      params,
      Range(1, 1, lastLine, _document.getLineMaxColumn(lastLine)),
      false,
      10000,
    );
  }

  /// Ensures a non-empty selection: with an empty caret selection, selects the
  /// word under the caret and returns its text; otherwise returns the selected
  /// text. Mutates the primary selection when it selects the word.
  String? _selectionOrWordText({required bool selectWord}) {
    final Selection primary = _cursors.primarySelection;
    final ({int start, int end}) offsets = _selectionOffsets(primary);
    if (offsets.start != offsets.end) {
      return _document.getValue().substring(offsets.start, offsets.end);
    }
    final PositionRange? word = wordRangeAt(
      _document,
      primary.getPosition(),
      wordSeparators: _options.wordSeparators,
    );
    if (word == null) return null;
    final Selection wordSelection = Selection(
      word.start.lineNumber,
      word.start.column,
      word.end.lineNumber,
      word.end.column,
    );
    if (selectWord) {
      _cursors.setSelections(<Selection>[wordSelection]);
      _emit(selection: true, userInitiated: true);
    }
    return _document.getValueInRange(
      Range(
        word.start.lineNumber,
        word.start.column,
        word.end.lineNumber,
        word.end.column,
      ),
    );
  }

  void _addOccurrence({required bool forward}) {
    final List<Selection> before = _cursors.selections;
    final Selection primary = _cursors.primarySelection;
    final ({int start, int end}) primaryOffsets = _selectionOffsets(primary);
    final String? text;
    if (primaryOffsets.start == primaryOffsets.end) {
      // First invocation with a bare caret selects the word under it; the next
      // invocation adds occurrences.
      _selectionOrWordText(selectWord: true);
      return;
    }
    text = _document.getValue().substring(
      primaryOffsets.start,
      primaryOffsets.end,
    );
    int referenceStart = primaryOffsets.start;
    int referenceEnd = primaryOffsets.end;
    for (final Selection selection in before) {
      final ({int start, int end}) offsets = _selectionOffsets(selection);
      if (offsets.start < referenceStart) referenceStart = offsets.start;
      if (offsets.end > referenceEnd) referenceEnd = offsets.end;
    }
    final List<FindMatch> matches = _findOccurrences(text);
    Selection? candidate;
    if (forward) {
      for (final FindMatch match in matches) {
        final int start = _document.getOffsetAt(
          match.range.startLineNumber,
          match.range.startColumn,
        );
        if (start < referenceEnd) continue;
        final Selection selection = Selection(
          match.range.startLineNumber,
          match.range.startColumn,
          match.range.endLineNumber,
          match.range.endColumn,
        );
        if (_cursors.selections.contains(selection)) continue;
        candidate = selection;
        break;
      }
    } else {
      for (final FindMatch match in matches.reversed) {
        final int end = _document.getOffsetAt(
          match.range.endLineNumber,
          match.range.endColumn,
        );
        if (end > referenceStart) continue;
        final Selection selection = Selection(
          match.range.startLineNumber,
          match.range.startColumn,
          match.range.endLineNumber,
          match.range.endColumn,
        );
        if (_cursors.selections.contains(selection)) continue;
        candidate = selection;
        break;
      }
    }
    if (candidate == null) return;
    _cursors.setSelections(<Selection>[...before, candidate]);
    _emit(selection: true, userInitiated: true);
  }

  void _selectAllOccurrences() {
    final String? text = _selectionOrWordText(selectWord: true);
    if (text == null) return;
    final List<FindMatch> matches = _findOccurrences(text);
    if (matches.isEmpty) return;
    final List<Selection> selections = <Selection>[
      for (final FindMatch match in matches)
        Selection(
          match.range.startLineNumber,
          match.range.startColumn,
          match.range.endLineNumber,
          match.range.endColumn,
        ),
    ];
    _cursors.setSelections(selections);
    _emit(selection: true, userInitiated: true);
  }

  void _duplicateSelection() {
    final List<Selection> selections = _cursors.selections;
    if (selections.length == 1) {
      final ({int start, int end}) offsets = _selectionOffsets(
        selections.first,
      );
      if (offsets.start == offsets.end) {
        _copySelectedLines(up: false);
        return;
      }
    }
    final String value = _document.getValue();
    final List<_EditPlan> plans = <_EditPlan>[];
    for (final Selection selection in selections) {
      final ({int start, int end}) offsets = _selectionOffsets(selection);
      if (offsets.start == offsets.end) continue;
      final String selected = value.substring(offsets.start, offsets.end);
      plans.add(
        _EditPlan(
          start: offsets.end,
          end: offsets.end,
          text: selected,
          caretBase: offsets.end,
          caretExtentBase: offsets.end + selected.length,
        ),
      );
    }
    if (plans.isNotEmpty) _applyUserEditPlans(plans);
  }

  void _transpose() {
    final String value = _document.getValue();
    final int lineCount = _document.getLineCount();
    final List<_EditPlan> plans = <_EditPlan>[];
    for (final Selection selection in _cursors.selections) {
      final ({int start, int end}) offsets = _selectionOffsets(selection);
      if (offsets.start != offsets.end) continue;
      final Position caret = selection.getPosition();
      final int maxColumn = _document.getLineMaxColumn(caret.lineNumber);
      if (caret.column >= maxColumn) {
        if (caret.lineNumber >= lineCount) continue;
        final int startOffset = _document.getOffsetAt(
          caret.lineNumber,
          caret.column - 1 < 1 ? 1 : caret.column - 1,
        );
        final int endOffset = _document.getOffsetAt(caret.lineNumber + 1, 1);
        final String swapped = value
            .substring(startOffset, endOffset)
            .split('')
            .reversed
            .join();
        plans.add(
          _EditPlan(
            start: startOffset,
            end: endOffset,
            text: swapped,
            caretBase: startOffset + swapped.length,
          ),
        );
      } else {
        final int startOffset = _document.getOffsetAt(
          caret.lineNumber,
          caret.column - 1 < 1 ? 1 : caret.column - 1,
        );
        final int endOffset = _document.getOffsetAt(
          caret.lineNumber,
          caret.column + 1,
        );
        final String swapped = value
            .substring(startOffset, endOffset)
            .split('')
            .reversed
            .join();
        plans.add(
          _EditPlan(
            start: startOffset,
            end: endOffset,
            text: swapped,
            caretBase: endOffset,
          ),
        );
      }
    }
    if (plans.isNotEmpty) _applyUserEditPlans(plans);
  }

  // ---------------------------------------------------------------------------
  // contrib/caretOperations, contrib/lineSelection, contrib/wordPartOperations
  // ---------------------------------------------------------------------------

  /// `editor.action.moveCarretLeftAction` / `...RightAction`
  /// (`contrib/caretOperations/browser/moveCaretCommand.ts`).
  ///
  /// Each single-line, non-empty selection moves one character left/right by
  /// swapping the selected text with the adjacent character. Multi-line,
  /// empty and boundary selections produce no operations and keep their
  /// selection. The action wraps the command batch in undo stops.
  void _moveCaret({required bool left}) {
    final List<_CursorEditCommand> commands = <_CursorEditCommand>[];
    final List<Selection> selections = _cursors.selections;
    for (int i = 0; i < selections.length; i++) {
      final Selection selection = selections[i];
      final _CursorEditCommand command = _CursorEditCommand(i);
      commands.add(command);

      if (selection.startLineNumber != selection.endLineNumber ||
          selection.getRange().isEmptyRange()) {
        continue;
      }
      final int lineNumber = selection.startLineNumber;
      final int startColumn = selection.startColumn;
      final int endColumn = selection.endColumn;
      final int lastColumn = _document.getLineMaxColumn(lineNumber);
      if (left && startColumn == 1) continue;
      if (!left && endColumn == lastColumn) continue;

      final int startOffset = _document.getOffsetAt(lineNumber, startColumn);
      final int endOffset = _document.getOffsetAt(lineNumber, endColumn);
      if (left) {
        final String charBefore = _document.getValueInRange(
          Range(lineNumber, startColumn - 1, lineNumber, startColumn),
        );
        command.operations.add(_CursorEditOp(startOffset - 1, startOffset, ''));
        command.operations.add(_CursorEditOp(endOffset, endOffset, charBefore));
        command.fixedCursorState = Selection(
          lineNumber,
          startColumn - 1,
          selection.endLineNumber,
          endColumn - 1,
        );
      } else {
        final String charAfter = _document.getValueInRange(
          Range(lineNumber, endColumn, lineNumber, endColumn + 1),
        );
        command.operations.add(_CursorEditOp(endOffset, endOffset + 1, ''));
        command.operations.add(
          _CursorEditOp(startOffset, startOffset, charAfter),
        );
        command.fixedCursorState = Selection(
          lineNumber,
          startColumn + 1,
          selection.endLineNumber,
          endColumn + 1,
        );
      }
    }
    _executePerCursorEdits(
      commands,
      groupType: left
          ? 'editor.action.moveCarretLeftAction'
          : 'editor.action.moveCarretRightAction',
    );
  }

  /// `editor.action.transposeLetters` (`contrib/caretOperations/browser/
  /// transpose.ts`).
  ///
  /// For every empty selection: at the end of a line the two characters before
  /// the cursor are swapped; elsewhere the characters on either side of the
  /// cursor are swapped. A cursor at the very beginning of the file is left
  /// alone, as is a cursor at the end of a single-character first line. The
  /// cursor lands at the end of the replaced text.
  void _transposeLetters() {
    final List<_CursorEditCommand> commands = <_CursorEditCommand>[];
    final List<Selection> selections = _cursors.selections;
    for (int i = 0; i < selections.length; i++) {
      final Selection selection = selections[i];
      final TransposeLettersEdit? edit = transposeLettersEdit(
        _document,
        selection,
      );
      if (edit == null) continue;
      final _CursorEditCommand command = _CursorEditCommand(i);
      final int startOffset = _document.getOffsetAt(
        edit.start.lineNumber,
        edit.start.column,
      );
      final int endOffset = _document.getOffsetAt(
        edit.end.lineNumber,
        edit.end.column,
      );
      command.operations.add(
        _CursorEditOp(startOffset, endOffset, edit.replacement),
      );
      command.fixedCursorState = Selection.collapsed(edit.cursor);
      commands.add(command);
    }
    // Upstream only pushes undo stops when at least one command was produced.
    if (commands.isEmpty) return;
    _executePerCursorEdits(
      commands,
      groupType: 'editor.action.transposeLetters',
    );
  }

  /// `cursorWordPartLeft` / `cursorWordPartRight` and their `...Select`
  /// variants (`contrib/wordPartOperations`).
  ///
  /// Unlike the plain word moves these keep the existing anchor when
  /// extending and start from the active end of the selection. They only move
  /// cursors, so they are allowed on a read-only model.
  void _moveWordPart({required bool left, required bool extend}) {
    _document.pushStackElement();
    _editGroupType = null;
    final WordCharacterClassifier wordSeparators = getMapForWordSeparators(
      _options.wordSeparators,
    );
    final bool hasMulticursor = _cursors.length > 1;
    final List<Selection> before = _cursors.selections;
    final List<Selection> next = <Selection>[];
    for (final Selection selection in before) {
      final Position inPosition = Position(
        selection.positionLineNumber,
        selection.positionColumn,
      );
      final Position outPosition = left
          ? moveWordPartLeft(
              wordSeparators,
              _document,
              inPosition,
              hasMulticursor: hasMulticursor,
            )
          : moveWordPartRight(wordSeparators, _document, inPosition);
      next.add(
        extend
            ? Selection(
                selection.selectionStartLineNumber,
                selection.selectionStartColumn,
                outPosition.lineNumber,
                outPosition.column,
              )
            : Selection.collapsed(outPosition),
      );
    }
    _cursors.setSelections(next);
    if (!Selection.selectionsArrEqual(before, _cursors.selections)) {
      _emit(selection: true, userInitiated: _userCommandActive);
    }
  }

  /// `deleteWordPartLeft` / `deleteWordPartRight` (`contrib/
  /// wordPartOperations`).
  ///
  /// For each empty selection the delete range is the largest-end (left) or
  /// smallest-start (right) candidate among the whole-word delete and the
  /// part-boundary delete; non-empty selections are deleted outright. The
  /// action wraps the batch in undo stops, and each empty cursor keeps the
  /// auto-closing-pair delete behaviour of `deleteWordLeft/Right`.
  void _deleteWordPart({required bool left}) {
    final WordCharacterClassifier wordSeparators = getMapForWordSeparators(
      _options.wordSeparators,
    );
    final List<_CursorEditCommand> commands = <_CursorEditCommand>[];
    final List<Selection> selections = _cursors.selections;
    for (int i = 0; i < selections.length; i++) {
      final Selection selection = selections[i];
      final bool autoClosingPairDelete =
          selection.getRange().isEmptyRange() &&
          canDeleteAutoClosingPair(
            _document.getOffsetAt(
              selection.positionLineNumber,
              selection.positionColumn,
            ),
          );
      final DeleteWordContext ctx = DeleteWordContext(
        wordSeparators: wordSeparators,
        model: _document,
        selection: selection,
        whitespaceHeuristics: true,
        autoClosingPairDelete: autoClosingPairDelete,
      );
      final Range range = left
          ? deleteWordPartLeft(ctx)
          : deleteWordPartRight(ctx);
      final int start = _document.getOffsetAt(
        range.startLineNumber,
        range.startColumn,
      );
      final int end = _document.getOffsetAt(
        range.endLineNumber,
        range.endColumn,
      );
      final _CursorEditCommand command = _CursorEditCommand(i);
      command.operations.add(_CursorEditOp(start, end, ''));
      command.collapseAtPreEditOffset = start;
      commands.add(command);
    }
    _executePerCursorEdits(
      commands,
      groupType: left ? 'deleteWordPartLeft' : 'deleteWordPartRight',
    );
  }

  /// `expandLineSelection` (`contrib/lineSelection/browser/lineSelection.ts`).
  ///
  /// Extends every cursor's selection down by one line, resetting its anchor
  /// to column 1 of the line where the selection started. Selection-only, so
  /// it works on a read-only model; `pushStackElement` closes the current
  /// undo group like upstream `model.pushStackElement()`.
  void _expandLineSelection() {
    _document.pushStackElement();
    _editGroupType = null;
    final List<Selection> before = _cursors.selections;
    final List<Selection> next = <Selection>[
      for (final Selection selection in before)
        line_selection.expandLineSelection(_document, selection),
    ];
    _cursors.setSelections(next);
    if (!Selection.selectionsArrEqual(before, _cursors.selections)) {
      _emit(selection: true, userInitiated: _userCommandActive);
    }
  }

  void _joinSelectedLines() {
    final int lineCount = _document.getLineCount();
    final String eol = _document.getEOL();
    final List<_EditPlan> plans = <_EditPlan>[];
    for (final ({int startLine, int endLine}) range in _selectedLineRanges()) {
      int endLine = range.endLine;
      if (range.startLine == range.endLine) {
        if (range.startLine >= lineCount) continue;
        endLine = range.startLine + 1;
      }
      String joined = _document.getLineContent(range.startLine);
      for (int line = range.startLine + 1; line <= endLine; line++) {
        final String trimmed = _document.getLineContent(line).trimLeft();
        if (trimmed.isEmpty) continue;
        if (joined.isEmpty || joined.endsWith(' ') || joined.endsWith('\t')) {
          joined += trimmed;
        } else {
          joined += ' $trimmed';
        }
      }
      final int rangeStart = _document.getOffsetAt(range.startLine, 1);
      final int rangeEnd = endLine < lineCount
          ? _document.getOffsetAt(endLine + 1, 1)
          : _document.getValue().length;
      final String replacement = joined + (endLine < lineCount ? eol : '');
      plans.add(
        _EditPlan(
          start: rangeStart,
          end: rangeEnd,
          text: replacement,
          caretBase: rangeStart + joined.length,
        ),
      );
    }
    if (plans.isNotEmpty) _applyUserEditPlans(plans);
  }

  void _sortSelectedLines({required bool ascending}) {
    final List<_EditPlan> plans = <_EditPlan>[];
    for (final ({int startLine, int endLine}) range in _selectedLineRanges(
      wholeDocumentOnSingleLine: true,
    )) {
      final List<String> lines = _lineContents(range.startLine, range.endLine);
      lines.sort();
      if (!ascending) {
        lines.setAll(0, lines.reversed.toList());
      }
      plans.add(_replaceLineRangePlan(range, lines));
    }
    if (plans.isNotEmpty) _applyUserEditPlans(plans);
  }

  void _removeDuplicateLines() {
    final List<_EditPlan> plans = <_EditPlan>[];
    for (final ({int startLine, int endLine}) range in _selectedLineRanges(
      wholeDocumentOnSingleLine: true,
    )) {
      final List<String> lines = _lineContents(range.startLine, range.endLine);
      final Set<String> seen = <String>{};
      final List<String> unique = <String>[
        for (final String line in lines)
          if (seen.add(line)) line,
      ];
      if (unique.length == lines.length) continue;
      plans.add(_replaceLineRangePlan(range, unique));
    }
    if (plans.isNotEmpty) _applyUserEditPlans(plans);
  }

  void _reverseLines() {
    final List<_EditPlan> plans = <_EditPlan>[];
    for (final ({int startLine, int endLine}) range in _selectedLineRanges(
      wholeDocumentOnSingleLine: true,
    )) {
      final List<String> lines = _lineContents(
        range.startLine,
        range.endLine,
      ).reversed.toList();
      plans.add(_replaceLineRangePlan(range, lines));
    }
    if (plans.isNotEmpty) _applyUserEditPlans(plans);
  }

  void _transformSelection(String Function(String) transform) {
    final String value = _document.getValue();
    final List<_EditPlan> plans = <_EditPlan>[];
    for (final Selection selection in _cursors.selections) {
      final ({int start, int end}) offsets = _selectionOffsets(selection);
      int start = offsets.start;
      int end = offsets.end;
      final bool wasEmpty = start == end;
      if (wasEmpty) {
        final PositionRange? word = wordRangeAt(
          _document,
          selection.getPosition(),
          wordSeparators: _options.wordSeparators,
        );
        if (word == null) {
          plans.add(
            _EditPlan(
              start: offsets.start,
              end: offsets.start,
              text: '',
              caretBase: offsets.start,
            ),
          );
          continue;
        }
        start = _document.getOffsetAt(word.start.lineNumber, word.start.column);
        end = _document.getOffsetAt(word.end.lineNumber, word.end.column);
      }
      final String selected = value.substring(start, end);
      final String transformed = transform(selected);
      if (transformed == selected) {
        plans.add(
          _EditPlan(
            start: offsets.start,
            end: offsets.start,
            text: '',
            caretBase: offsets.start,
            caretExtentBase: offsets.end,
          ),
        );
        continue;
      }
      if (wasEmpty) {
        final int relative = (offsets.start - start).clamp(
          0,
          transformed.length,
        );
        plans.add(
          _EditPlan(
            start: start,
            end: end,
            text: transformed,
            caretBase: start + relative,
          ),
        );
      } else {
        plans.add(
          _EditPlan(
            start: start,
            end: end,
            text: transformed,
            caretBase: start,
            caretExtentBase: start + transformed.length,
          ),
        );
      }
    }
    if (plans.isNotEmpty) _applyUserEditPlans(plans);
  }

  static List<String> _words(String input) {
    final String spaced = input.replaceAllMapped(RegExp(r'([a-z0-9])([A-Z])'), (
      Match m,
    ) {
      return '${m.group(1)} ${m.group(2)}';
    });
    return spaced
        .split(RegExp(r'[^A-Za-z0-9]+'))
        .where((String part) => part.isNotEmpty)
        .map((String part) => part.toLowerCase())
        .toList();
  }

  static String _camelCase(String input) {
    final List<String> words = _words(input);
    if (words.isEmpty) return input;
    return words.first +
        words
            .skip(1)
            .map((String w) => w[0].toUpperCase() + w.substring(1))
            .join();
  }

  static String _pascalCase(String input) {
    return _words(input)
        .map((String w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1))
        .join();
  }

  static String _titleCase(String input) {
    return input
        .split(' ')
        .map(
          (String w) =>
              w.isEmpty ? w : w[0].toUpperCase() + w.substring(1).toLowerCase(),
        )
        .join(' ');
  }

  ({int startLine, int endLine}) _primaryLineRange() {
    final Selection selection = _cursors.primarySelection;
    int startLine = selection.startLineNumber;
    int endLine = selection.endLineNumber;
    if (endLine > startLine && selection.endColumn == 1) endLine--;
    return (startLine: startLine, endLine: endLine);
  }

  /// Line ranges covered by every selection, merged when they overlap.
  List<({int startLine, int endLine})> _selectedLineRanges({
    bool wholeDocumentOnSingleLine = false,
  }) {
    if (wholeDocumentOnSingleLine &&
        _cursors.selections.length == 1 &&
        _cursors.selections.first.startLineNumber ==
            _cursors.selections.first.endLineNumber) {
      return <({int startLine, int endLine})>[
        (startLine: 1, endLine: _document.getLineCount()),
      ];
    }
    final List<({int startLine, int endLine})> ranges =
        <({int startLine, int endLine})>[];
    for (final Selection selection in _cursors.selections) {
      int endLine = selection.endLineNumber;
      if (selection.startLineNumber < endLine && selection.endColumn == 1) {
        endLine--;
      }
      ranges.add((startLine: selection.startLineNumber, endLine: endLine));
    }
    ranges.sort(
      (({int startLine, int endLine}) a, ({int startLine, int endLine}) b) =>
          a.startLine.compareTo(b.startLine),
    );
    final List<({int startLine, int endLine})> merged =
        <({int startLine, int endLine})>[];
    for (final ({int startLine, int endLine}) range in ranges) {
      if (merged.isNotEmpty && range.startLine <= merged.last.endLine) {
        if (range.endLine > merged.last.endLine) {
          merged[merged.length - 1] = (
            startLine: merged.last.startLine,
            endLine: range.endLine,
          );
        }
      } else {
        merged.add(range);
      }
    }
    return merged;
  }

  _EditPlan _replaceLineRangePlan(
    ({int startLine, int endLine}) range,
    List<String> newLines, {
    int? caretOffset,
  }) {
    final int lineCount = _document.getLineCount();
    final String eol = _document.getEOL();
    final int rangeStart = _document.getOffsetAt(range.startLine, 1);
    final bool atEnd = range.endLine == lineCount;
    final int rangeEnd = atEnd
        ? _document.getValue().length
        : _document.getOffsetAt(range.endLine + 1, 1);
    final String replacement = newLines.join(eol) + (atEnd ? '' : eol);
    return _EditPlan(
      start: rangeStart,
      end: rangeEnd,
      text: replacement,
      caretBase: caretOffset ?? rangeStart,
    );
  }

  List<String> _lineContents(int startLine, int endLine) => <String>[
    for (int line = startLine; line <= endLine; line++)
      _document.getLineContent(line),
  ];

  void _deleteSelectedLines() {
    final int lineCount = _document.getLineCount();
    if (lineCount == 1 && _document.getLineMaxColumn(1) == 1) return;
    final List<({int startLine, int endLine, int positionColumn})> operations =
        <({int startLine, int endLine, int positionColumn})>[];
    for (final Selection selection in _cursors.selections) {
      int endLine = selection.endLineNumber;
      if (selection.startLineNumber < endLine && selection.endColumn == 1) {
        endLine--;
      }
      operations.add((
        startLine: selection.startLineNumber,
        endLine: endLine,
        positionColumn: selection.getPosition().column,
      ));
    }
    operations.sort(
      (
        ({int startLine, int endLine, int positionColumn}) a,
        ({int startLine, int endLine, int positionColumn}) b,
      ) => a.startLine == b.startLine
          ? a.endLine.compareTo(b.endLine)
          : a.startLine.compareTo(b.startLine),
    );
    final List<({int startLine, int endLine, int positionColumn})> merged =
        <({int startLine, int endLine, int positionColumn})>[];
    for (final ({int startLine, int endLine, int positionColumn}) op
        in operations) {
      if (merged.isNotEmpty && merged.last.endLine + 1 >= op.startLine) {
        if (op.endLine > merged.last.endLine) {
          merged[merged.length - 1] = (
            startLine: merged.last.startLine,
            endLine: op.endLine,
            positionColumn: merged.last.positionColumn,
          );
        }
      } else {
        merged.add(op);
      }
    }

    if (merged.length == 1) {
      final ({int startLine, int endLine, int positionColumn}) op =
          merged.first;
      final bool deletesToEnd = op.endLine == lineCount;
      int startOffset;
      int endOffset;
      int caretBase;
      if (deletesToEnd && op.startLine == 1) {
        startOffset = 0;
        endOffset = _document.getValue().length;
        caretBase = 0;
      } else if (deletesToEnd) {
        // Removing the last line(s) also removes the line break before them.
        startOffset = _document.getOffsetAt(
          op.startLine - 1,
          _document.getLineMaxColumn(op.startLine - 1),
        );
        endOffset = _document.getValue().length;
        final int targetMax = _document.getLineMaxColumn(op.startLine - 1);
        caretBase = _document.getOffsetAt(
          op.startLine - 1,
          op.positionColumn.clamp(1, targetMax),
        );
      } else {
        startOffset = _document.getOffsetAt(op.startLine, 1);
        endOffset = _document.getOffsetAt(op.endLine + 1, 1);
        final int targetMax = _document.getLineMaxColumn(op.endLine + 1);
        caretBase = startOffset + op.positionColumn.clamp(1, targetMax) - 1;
      }
      _applyUserEditPlans(<_EditPlan>[
        _EditPlan(
          start: startOffset,
          end: endOffset,
          text: '',
          caretBase: caretBase,
        ),
      ]);
      return;
    }

    final List<_EditPlan> plans = <_EditPlan>[];
    for (final ({int startLine, int endLine, int positionColumn}) op
        in merged) {
      int startOffset = _document.getOffsetAt(op.startLine, 1);
      final int endOffset = op.endLine < lineCount
          ? _document.getOffsetAt(op.endLine + 1, 1)
          : _document.getValue().length;
      if (op.endLine == lineCount && op.startLine > 1) {
        startOffset = _document.getOffsetAt(
          op.startLine - 1,
          _document.getLineMaxColumn(op.startLine - 1),
        );
      }
      plans.add(
        _EditPlan(
          start: startOffset,
          end: endOffset,
          text: '',
          caretBase: startOffset,
        ),
      );
    }
    _applyUserEditPlans(plans);
  }

  void _copySelectedLines({required bool up}) {
    final String eol = _document.getEOL();
    final List<_EditPlan> plans = <_EditPlan>[];
    for (final ({int startLine, int endLine}) range in _selectedLineRanges()) {
      final String selected = _lineContents(
        range.startLine,
        range.endLine,
      ).join(eol);
      final bool atEnd = range.endLine == _document.getLineCount();
      final int insertAt = up
          ? _document.getOffsetAt(range.startLine, 1)
          : (atEnd
                ? _document.getValue().length
                : _document.getOffsetAt(range.endLine + 1, 1));
      final String inserted = up
          ? '$selected$eol'
          : (atEnd ? '$eol$selected' : '$selected$eol');
      final int copiedStart = insertAt + (up ? 0 : (atEnd ? eol.length : 0));
      plans.add(
        _EditPlan(
          start: insertAt,
          end: insertAt,
          text: inserted,
          caretBase: copiedStart,
          caretExtentBase: copiedStart + selected.length,
        ),
      );
    }
    if (plans.isNotEmpty) _applyUserEditPlans(plans);
  }

  void _moveSelectedLines({required bool up}) {
    final int lineCount = _document.getLineCount();
    final String eol = _document.getEOL();
    final List<_EditPlan> plans = <_EditPlan>[];
    for (final ({int startLine, int endLine}) range in _selectedLineRanges()) {
      if (up) {
        if (range.startLine <= 1) continue;
        final int previousLine = range.startLine - 1;
        final int rangeStart = _document.getOffsetAt(previousLine, 1);
        final int rangeEnd = range.endLine < lineCount
            ? _document.getOffsetAt(range.endLine + 1, 1)
            : _document.getValue().length;
        final List<String> selected = _lineContents(
          range.startLine,
          range.endLine,
        );
        final String previous = _document.getLineContent(previousLine);
        final String selectedText = selected.join(eol);
        final String replacement =
            <String>[...selected, previous].join(eol) +
            (range.endLine < lineCount ? eol : '');
        plans.add(
          _EditPlan(
            start: rangeStart,
            end: rangeEnd,
            text: replacement,
            caretBase: rangeStart,
            caretExtentBase: rangeStart + selectedText.length,
          ),
        );
      } else {
        if (range.endLine >= lineCount) continue;
        final int nextLine = range.endLine + 1;
        final int rangeStart = _document.getOffsetAt(range.startLine, 1);
        final int rangeEnd = nextLine < lineCount
            ? _document.getOffsetAt(nextLine + 1, 1)
            : _document.getValue().length;
        final List<String> selected = _lineContents(
          range.startLine,
          range.endLine,
        );
        final String next = _document.getLineContent(nextLine);
        final String selectedText = selected.join(eol);
        final String replacement =
            <String>[next, ...selected].join(eol) +
            (nextLine < lineCount ? eol : '');
        final int movedStart = rangeStart + next.length + eol.length;
        plans.add(
          _EditPlan(
            start: rangeStart,
            end: rangeEnd,
            text: replacement,
            caretBase: movedStart,
            caretExtentBase: movedStart + selectedText.length,
          ),
        );
      }
    }
    if (plans.isNotEmpty) _applyUserEditPlans(plans);
  }

  void _blockComment() {
    final BlockCommentConfig? block = _languageConfigurations
        .get(_languageId)
        ?.comments
        ?.blockComment;
    if (block == null || block.start.isEmpty || block.end.isEmpty) return;
    final String value = _document.getValue();
    final List<_EditPlan> plans = <_EditPlan>[];
    for (final Selection selection in _cursors.selections) {
      final ({int start, int end}) offsets = _selectionOffsets(selection);
      final String selected = value.substring(offsets.start, offsets.end);
      if (selected.isEmpty) {
        final String inserted = block.start + block.end;
        plans.add(
          _EditPlan(
            start: offsets.start,
            end: offsets.start,
            text: inserted,
            caretBase: offsets.start + block.start.length,
          ),
        );
      } else if (selected.length >= block.start.length + block.end.length &&
          selected.startsWith(block.start) &&
          selected.endsWith(block.end)) {
        final String inner = selected.substring(
          block.start.length,
          selected.length - block.end.length,
        );
        plans.add(
          _EditPlan(
            start: offsets.start,
            end: offsets.end,
            text: inner,
            caretBase: offsets.start,
            caretExtentBase: offsets.start + inner.length,
          ),
        );
      } else {
        final String wrapped = block.start + selected + block.end;
        plans.add(
          _EditPlan(
            start: offsets.start,
            end: offsets.end,
            text: wrapped,
            caretBase: offsets.start + block.start.length,
            caretExtentBase:
                offsets.start + block.start.length + selected.length,
          ),
        );
      }
    }
    if (plans.isNotEmpty) _applyUserEditPlans(plans);
  }

  List<int> _selectedLineNumbers() {
    final Set<int> lines = <int>{};
    for (final Selection selection in _cursors.selections) {
      int startLine = selection.startLineNumber;
      int endLine = selection.endLineNumber;
      if (endLine > startLine && selection.endColumn == 1) endLine--;
      for (int line = startLine; line <= endLine; line++) {
        lines.add(line);
      }
    }
    return lines.toList()..sort();
  }

  void _changeLineIndent({required bool indent, List<int>? lines}) {
    final SnippetSession? snippet = _snippetSession;
    if (!indent && lines == null && snippet != null && snippet.isActive) {
      snippet.previous();
      return;
    }
    final bool insertSpaces = this.insertSpaces;
    final int tabSize = this.tabSize;
    final String indentUnit = insertSpaces ? ' ' * tabSize : '\t';
    final List<_EditPlan> plans = <_EditPlan>[];
    for (final int line in lines ?? _selectedLineNumbers()) {
      final String content = _document.getLineContent(line);
      final int lineStart = _document.getOffsetAt(line, 1);
      if (indent) {
        plans.add(
          _EditPlan(
            start: lineStart,
            end: lineStart,
            text: indentUnit,
            caretBase: lineStart,
          ),
        );
      } else {
        int remove = 0;
        if (content.startsWith('\t')) {
          remove = 1;
        } else {
          while (remove < tabSize &&
              remove < content.length &&
              content.codeUnitAt(remove) == 0x20) {
            remove++;
          }
        }
        if (remove == 0) continue;
        plans.add(
          _EditPlan(
            start: lineStart,
            end: lineStart + remove,
            text: '',
            caretBase: lineStart,
          ),
        );
      }
    }
    if (plans.isNotEmpty) _applyUserEditPlansMappingSelections(plans);
  }

  bool _applyUserEditPlansMappingSelections(List<_EditPlan> plans) {
    if (plans.isEmpty) return false;
    final List<_EditPlan> sorted = List<_EditPlan>.of(plans)
      ..sort((_EditPlan a, _EditPlan b) => a.start.compareTo(b.start));
    final List<Selection> before = _cursors.selections;
    final List<ValidAnnotatedEditOperation> operations =
        <ValidAnnotatedEditOperation>[];
    final List<({int anchor, int extent})> mapped =
        <({int anchor, int extent})>[];
    for (final Selection selection in before) {
      // Map the non-normalised anchor and active ends so selection direction
      // survives the edit.
      final int anchorOffset = _document.getOffsetAt(
        selection.getStartPosition().lineNumber,
        selection.getStartPosition().column,
      );
      final int extentOffset = _document.getOffsetAt(
        selection.getPosition().lineNumber,
        selection.getPosition().column,
      );
      mapped.add((
        anchor: _mapOffsetThroughPlans(anchorOffset, sorted),
        extent: _mapOffsetThroughPlans(extentOffset, sorted),
      ));
    }
    for (final _EditPlan plan in plans) {
      final Position start = _document.getPositionAt(plan.start);
      final Position end = _document.getPositionAt(plan.end);
      operations.add(
        ValidAnnotatedEditOperation(
          null,
          Range(start.lineNumber, start.column, end.lineNumber, end.column),
          plan.text.isEmpty ? null : plan.text,
          false,
          false,
          false,
        ),
      );
    }

    List<Selection>? after;
    _suspendModelSync = true;
    try {
      _document.pushEditOperations(before, operations, (
        List<IValidEditOperation> inverse,
      ) {
        final List<Selection> selections = <Selection>[
          for (final ({int anchor, int extent}) result in mapped)
            _selectionFromOffsets(result.anchor, result.extent),
        ];
        _cursors.setSelections(selections);
        after = _cursors.selections;
        return after;
      });
      _document.pushStackElement();
    } finally {
      _suspendModelSync = false;
    }
    final bool selectionChanged = !Selection.selectionsArrEqual(
      before,
      after ?? _cursors.selections,
    );
    _emit(content: true, selection: selectionChanged, userInitiated: true);
    return true;
  }

  int _mapOffsetThroughPlans(int offset, List<_EditPlan> sorted) {
    int delta = 0;
    for (final _EditPlan plan in sorted) {
      if (plan.start == plan.end) {
        if (offset >= plan.start) delta += plan.text.length;
        continue;
      }
      if (offset <= plan.start) break;
      if (offset >= plan.end) {
        delta += plan.text.length - (plan.end - plan.start);
        continue;
      }
      return plan.start + delta;
    }
    return offset + delta;
  }

  void _commentSelection({
    bool toggle = false,
    bool addOnly = false,
    bool removeOnly = false,
  }) {
    final String? token = _languageConfigurations
        .get(_languageId)
        ?.comments
        ?.lineComment;
    if (token == null || token.isEmpty) return;

    // Unique lines touched by every cursor, excluding a trailing line end at
    // column 1 (selecting a line break must not comment the next line).
    final Set<int> lines = <int>{};
    for (final Selection selection in _cursors.selections) {
      int startLine = selection.startLineNumber;
      int endLine = selection.endLineNumber;
      if (endLine > startLine && selection.endColumn == 1) endLine--;
      for (int line = startLine; line <= endLine; line++) {
        lines.add(line);
      }
    }
    if (lines.isEmpty) return;
    final List<int> sortedLines = lines.toList()..sort();

    bool anyNonEmpty = false;
    bool allCommented = true;
    for (final int line in sortedLines) {
      final String content = _document.getLineContent(line);
      final String trimmed = content.trimLeft();
      if (trimmed.isEmpty) continue;
      anyNonEmpty = true;
      if (!trimmed.startsWith(token)) {
        allCommented = false;
        break;
      }
    }
    final bool removeMode =
        removeOnly || (toggle && allCommented && anyNonEmpty);

    final List<_EditPlan> plans = <_EditPlan>[];
    for (final int line in sortedLines) {
      final String content = _document.getLineContent(line);
      int indent = 0;
      while (indent < content.length &&
          (content.codeUnitAt(indent) == 0x20 ||
              content.codeUnitAt(indent) == 0x09)) {
        indent++;
      }
      final String trimmed = content.substring(indent);
      final bool commented = trimmed.startsWith(token);
      final int lineStart = _document.getOffsetAt(line, 1);

      if (removeMode) {
        if (!commented) continue;
        int end = indent + token.length;
        if (end < content.length && content.codeUnitAt(end) == 0x20) end++;
        final int start = lineStart + indent;
        plans.add(
          _EditPlan(
            start: start,
            end: lineStart + end,
            text: '',
            caretBase: start,
          ),
        );
      } else {
        if (addOnly && commented) continue;
        if (commented) continue;
        final int at = lineStart + indent;
        final String inserted = '$token ';
        plans.add(
          _EditPlan(
            start: at,
            end: at,
            text: inserted,
            caretBase: at + inserted.length,
          ),
        );
      }
    }
    if (plans.isNotEmpty) _applyUserEditPlans(plans);
  }

  /// Executes one batch of per-cursor edit commands with upstream
  /// `CommandExecutor.executeCommands` semantics:
  ///
  ///  * operations are grouped by the cursor that produced them;
  ///  * when two cursors' operations overlap, the cursor with the larger index
  ///    loses and all of its operations are dropped (if the primary cursor
  ///    loses, the whole batch is ignored);
  ///  * cursors whose commands produced no operation keep their pre-command
  ///    selection;
  ///  * the resulting selection list follows the original cursor order, so
  ///    the primary cursor stays first before normalization.
  ///
  /// The batch is wrapped in explicit undo stops, matching the
  /// `pushUndoStop()` before/after each upstream action.
  bool _executePerCursorEdits(
    List<_CursorEditCommand> commands, {
    required String groupType,
  }) {
    if (commands.isEmpty) return false;
    // pushUndoStop() before the command batch: close any open typing group.
    _document.pushStackElement();
    _editGroupType = null;

    final List<_IndexedEditOp> all = <_IndexedEditOp>[];
    for (final _CursorEditCommand command in commands) {
      for (final _CursorEditOp op in command.operations) {
        if (op.start == op.end && op.text.isEmpty) {
          // Upstream `addEditOperation` drops an empty-range, empty-text edit.
          continue;
        }
        all.add(_IndexedEditOp(command.cursorIndex, op.start, op.end, op.text));
      }
    }
    if (all.isEmpty) return false;

    // Replicates `CommandExecutor._getLoserCursorMap` (cursor.ts): sort by
    // range end descending, then repeatedly resolve the first overlap by
    // dropping every operation of the higher-indexed cursor involved.
    final List<_IndexedEditOp> remaining = List<_IndexedEditOp>.of(all)
      ..sort((_IndexedEditOp a, _IndexedEditOp b) {
        final int byEnd = b.end.compareTo(a.end);
        return byEnd != 0 ? byEnd : b.start.compareTo(a.start);
      });
    final Set<int> losers = <int>{};
    int i = 1;
    while (i < remaining.length) {
      final _IndexedEditOp previous = remaining[i - 1];
      final _IndexedEditOp current = remaining[i];
      // Range.getStartPosition(previous).isBefore(Range.getEndPosition(current))
      if (previous.start < current.end) {
        final int loserMajor = previous.major > current.major
            ? previous.major
            : current.major;
        losers.add(loserMajor);
        for (int j = 0; j < remaining.length; j++) {
          if (remaining[j].major == loserMajor) {
            remaining.removeAt(j);
            if (j < i) i--;
            j--;
          }
        }
        // Mirrors the for-loop's `if (i > 0) i--;` followed by `i++`: net
        // unchanged for i > 0, and i becomes 1 when it had reached 0.
        if (i > 0) i--;
        i++;
        continue;
      }
      i++;
    }
    if (losers.contains(0)) {
      // "These commands are very messed up": upstream ignores the batch.
      return false;
    }

    final List<_IndexedEditOp> operations = List<_IndexedEditOp>.of(remaining)
      ..sort((_IndexedEditOp a, _IndexedEditOp b) {
        final int byStart = a.start.compareTo(b.start);
        return byStart != 0 ? byStart : a.end.compareTo(b.end);
      });

    final List<Selection> before = _cursors.selections;
    // Selections are installed inside the cursor-state callback, after the
    // buffer mutation, because a collapse offset has to be resolved against
    // the post-edit document.
    final List<Selection?> fixedStates = List<Selection?>.filled(
      before.length,
      null,
    );
    final List<int?> collapseOffsets = List<int?>.filled(before.length, null);
    for (int index = 0; index < before.length; index++) {
      _CursorEditCommand? command;
      for (final _CursorEditCommand candidate in commands) {
        if (candidate.cursorIndex == index) {
          command = candidate;
          break;
        }
      }
      if (command == null) {
        // Upstream leaves the pre-command selection in place.
        continue;
      }
      final bool hasOperations =
          !losers.contains(index) &&
          command.operations.any(
            (_CursorEditOp op) => !(op.start == op.end && op.text.isEmpty),
          );
      if (!hasOperations) {
        continue;
      }
      if (command.fixedCursorState != null) {
        fixedStates[index] = command.fixedCursorState;
      } else if (command.collapseAtPreEditOffset != null) {
        collapseOffsets[index] = _mapOffsetThroughIndexedOps(
          command.collapseAtPreEditOffset!,
          operations,
        );
      }
    }

    final List<ValidAnnotatedEditOperation> documentOperations =
        <ValidAnnotatedEditOperation>[];
    for (final _IndexedEditOp op in operations) {
      final Position start = _document.getPositionAt(op.start);
      final Position end = _document.getPositionAt(op.end);
      documentOperations.add(
        ValidAnnotatedEditOperation(
          null,
          Range(start.lineNumber, start.column, end.lineNumber, end.column),
          op.text.isEmpty ? null : op.text,
          false,
          false,
          false,
        ),
      );
    }

    _prepareEditGroup(groupType);
    List<Selection>? after;
    _suspendModelSync = true;
    try {
      _document.pushEditOperations(before, documentOperations, (
        List<IValidEditOperation> inverse,
      ) {
        final List<Selection> afterSelections = <Selection>[];
        for (int index = 0; index < before.length; index++) {
          final Selection? fixed = fixedStates[index];
          final int? collapseOffset = collapseOffsets[index];
          if (fixed != null) {
            afterSelections.add(fixed);
          } else if (collapseOffset != null) {
            afterSelections.add(
              Selection.collapsed(_document.getPositionAt(collapseOffset)),
            );
          } else {
            afterSelections.add(before[index]);
          }
        }
        _cursors.setSelections(afterSelections);
        after = _cursors.selections;
        return after;
      });
      if (_shouldPushUndoStopAfter(groupType)) {
        _document.pushStackElement();
        _editGroupType = null;
      }
    } finally {
      _suspendModelSync = false;
    }
    final List<Selection> resulting = after ?? _cursors.selections;
    final bool selectionChanged = !Selection.selectionsArrEqual(
      before,
      resulting,
    );
    _emit(content: true, selection: selectionChanged, userInitiated: true);
    return true;
  }

  /// Maps a pre-edit offset through a sorted, non-overlapping operation list.
  /// Used to collapse a delete command's cursor onto the post-edit start of
  /// its deleted range.
  int _mapOffsetThroughIndexedOps(int offset, List<_IndexedEditOp> operations) {
    int delta = 0;
    for (final _IndexedEditOp op in operations) {
      if (op.start == op.end) {
        if (offset >= op.start) delta += op.text.length;
        continue;
      }
      if (offset <= op.start) break;
      if (offset >= op.end) {
        delta += op.text.length - (op.end - op.start);
        continue;
      }
      return op.start + delta;
    }
    return offset + delta;
  }

  /// Applies several non-overlapping user edits as one undo element and
  /// collapses every cursor onto [ _EditPlan.caretBase ] plus the delta of
  /// earlier edits. Used by delete/cut/paste; multi-cursor editing (M5) will
  /// reuse the same engine.
  bool _applyUserEditPlans(List<_EditPlan> plans, {String? groupType}) {
    if (plans.isEmpty) return false;
    final String resolvedGroupType = groupType ?? _activeCommandId ?? 'command';
    _prepareEditGroup(resolvedGroupType);
    final List<Selection> before = _cursors.selections;
    final List<ValidAnnotatedEditOperation> operations =
        <ValidAnnotatedEditOperation>[];
    for (final _EditPlan plan in plans) {
      final Position start = _document.getPositionAt(plan.start);
      final Position end = _document.getPositionAt(plan.end);
      operations.add(
        ValidAnnotatedEditOperation(
          null,
          Range(start.lineNumber, start.column, end.lineNumber, end.column),
          plan.text.isEmpty ? null : plan.text,
          false,
          false,
          false,
        ),
      );
    }
    // Compute each plan's final caret offset: its own base plus the delta of
    // edits that start before it.
    final List<int> order = List<int>.generate(plans.length, (int i) => i)
      ..sort((int a, int b) => plans[a].start.compareTo(plans[b].start));
    final List<int> resultingAnchors = List<int>.filled(plans.length, 0);
    final List<int> resultingExtents = List<int>.filled(plans.length, 0);
    int earlierDelta = 0;
    for (final int index in order) {
      resultingAnchors[index] = plans[index].caretBase + earlierDelta;
      resultingExtents[index] =
          (plans[index].caretExtentBase ?? plans[index].caretBase) +
          earlierDelta;
      earlierDelta +=
          plans[index].text.length - (plans[index].end - plans[index].start);
    }

    List<Selection>? after;
    _suspendModelSync = true;
    try {
      _document.pushEditOperations(before, operations, (
        List<IValidEditOperation> inverse,
      ) {
        final List<Selection> selections = <Selection>[
          for (int i = 0; i < resultingAnchors.length; i++)
            _selectionFromOffsets(resultingAnchors[i], resultingExtents[i]),
        ];
        _cursors.setSelections(selections);
        after = _cursors.selections;
        return after;
      });
      // Upstream editing commands (paste/cut/comment/lines operations/...)
      // call `pushUndoStop` both before and after the edit so consecutive
      // identical commands are separate undo steps. Typing and deletion
      // commands stay in their open group.
      if (_shouldPushUndoStopAfter(resolvedGroupType)) {
        _document.pushStackElement();
        _editGroupType = null;
      }
    } finally {
      _suspendModelSync = false;
    }
    final bool selectionChanged = !Selection.selectionsArrEqual(
      before,
      after ?? _cursors.selections,
    );
    _emit(content: true, selection: selectionChanged, userInitiated: true);
    return true;
  }

  bool _shouldPushUndoStopAfter(String groupType) {
    switch (groupType) {
      case 'typing':
      case 'deleteLeft':
      case 'deleteRight':
      case 'deleteWordLeft':
      case 'deleteWordRight':
      case 'tab':
      case 'editor.action.insertNewline':
        return false;
      default:
        return true;
    }
  }

  void _selectAll() {
    final List<Selection> before = _cursors.selections;
    final int lastLine = _document.getLineCount();
    _cursors.setSelections(<Selection>[
      Selection(1, 1, lastLine, _document.getLineMaxColumn(lastLine)),
    ]);
    if (!Selection.selectionsArrEqual(before, _cursors.selections)) {
      _emit(selection: true, userInitiated: _userCommandActive);
    }
  }

  void _cancelSelection() {
    if (_cursors.selections.isEmpty) return;
    _document.pushStackElement();
    final Position active = _cursors.primarySelection.getPosition();
    final List<Selection> before = _cursors.selections;
    _cursors.setSelections(<Selection>[Selection.collapsed(active)]);
    if (!Selection.selectionsArrEqual(before, _cursors.selections)) {
      _emit(selection: true, userInitiated: _userCommandActive);
    }
  }

  void _removeSecondaryCursors() {
    if (_cursors.length <= 1) return;
    _document.pushStackElement();
    final List<Selection> before = _cursors.selections;
    _cursors.setSelections(<Selection>[_cursors.primarySelection]);
    if (!Selection.selectionsArrEqual(before, _cursors.selections)) {
      _emit(selection: true, userInitiated: _userCommandActive);
    }
  }

  @override
  void registerCommand(
    String id,
    MonacoEditorCommandHandler handler, {
    bool allowReadOnly = false,
  }) {
    _register(id, handler, allowReadOnly: allowReadOnly);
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
    final String? previousCommand = _activeCommandId;
    _activeCommandId = id;
    try {
      entry.handler(argument);
    } finally {
      _userCommandActive = false;
      _activeCommandId = previousCommand;
    }
    return true;
  }

  /// Starts/closes undo groups by operation type, mirroring Monaco's
  /// `shouldPushStackElementBetween`: typing and a following delete are two
  /// undo steps, while consecutive operations of the same type merge.
  void _prepareEditGroup(String type) {
    if (_editGroupType != null && _editGroupType != type) {
      _document.pushStackElement();
    }
    _editGroupType = type;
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
    if (content) {
      // Content edits clear cursor history (`cursorUndo` only spans pure
      // selection navigation, matching upstream `cursorUndo.ts`).
      _cursorUndoStack.clear();
      _cursorRedoStack.clear();
      _lastCursorSelection = _cursors.selections;
      _columnSelectLastSelections = null;
      _pruneAutoClosedPairs();
    } else if (selection) {
      _pruneAutoClosedPairs();
      final List<Selection> current = _cursors.selections;
      if (!_replayingCursorHistory &&
          !Selection.selectionsArrEqual(_lastCursorSelection, current)) {
        _pushCursorHistory(_lastCursorSelection);
      }
      _lastCursorSelection = current;
    }
    final MonacoEditorChange change = MonacoEditorChange(
      content: content,
      selection: selection,
      options: options,
      language: language,
      userInitiated: userInitiated,
    );
    // Copy: a listener may add/remove listeners while handling the event.
    for (final MonacoEditorListener listener in List<MonacoEditorListener>.of(
      _listeners,
    )) {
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
    _snippetSession?.dispose();
    _snippetSession = null;
    _disposed = true;
    _listeners.clear();
    _commands.clear();
    _document.removeContentListener(_documentListener);
    if (_ownsDocument) _document.dispose();
  }
}

enum _ColumnSelectDirection { up, down, left, right }

class _EditPlan {
  const _EditPlan({
    required this.start,
    required this.end,
    required this.text,
    required this.caretBase,
    this.caretExtentBase,
  });

  final int start;
  final int end;
  final String text;

  /// Offset of the resulting anchor/extent relative to the affected region
  /// after this plan's own edit. Existing commands collapse onto [caretBase];
  /// block comment wrapping uses `caretExtentBase` to keep a selection.
  final int caretBase;
  final int? caretExtentBase;
}

/// One edit operation produced for a cursor by a `contrib` command, in
/// pre-edit UTF-16 offsets.
class _CursorEditOp {
  const _CursorEditOp(this.start, this.end, this.text);

  final int start;
  final int end;
  final String text;
}

/// All edits + the resulting cursor state for one cursor of a command batch.
class _CursorEditCommand {
  _CursorEditCommand(this.cursorIndex);

  final int cursorIndex;
  final List<_CursorEditOp> operations = <_CursorEditOp>[];

  /// Post-edit selection for this cursor (commands that are length-neutral per
  /// cursor, like move-caret and transpose). When null and no collapse offset
  /// is set, the pre-command selection is kept.
  Selection? fixedCursorState;

  /// Pre-edit offset that the cursor collapses onto after the batch, mapped
  /// through the surviving operations (word deletes).
  int? collapseAtPreEditOffset;
}

/// An operation with the index of the cursor that owns it, used to reproduce
/// `CommandExecutor`'s overlap/loser handling.
class _IndexedEditOp {
  const _IndexedEditOp(this.major, this.start, this.end, this.text);

  final int major;
  final int start;
  final int end;
  final String text;
}

/// A closing character inserted by auto-closing. Offsets are UTF-16 offsets
/// into the current document and are transformed on every content change.
class _AutoClosedPair {
  _AutoClosedPair({
    required this.openStart,
    required this.openLength,
    required this.closeStart,
  });

  int openStart;
  int openLength;
  int closeStart;
}
