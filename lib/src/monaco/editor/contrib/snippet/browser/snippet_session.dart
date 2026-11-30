// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/snippet/browser/snippetSession.ts
// @bfbf12b (899 lines). Translated 1:1. Do not refactor.
//
// Adaptations (repo conventions, same as findModel.dart / snippetVariables.dart):
//   - `IActiveCodeEditor` is a type-only carrier; the editor surface is read
//     through a `dynamic _editor` and the model is the ported `TextModel`.
//   - `ITextModel` / `ILabelService` / `OvertypingCapturer` for the variable
//     resolvers live in snippetVariables.dart as erased carriers; small local
//     adapters (`_TextModelAdapter`, `_LabelServiceAdapter`) bridge the ported
//     `TextModel` and `ILabelServiceType` to them.
//   - The TS `disposeable`/`IWorkspaceContextService` services are obtained via
//     `editor.invokeWithinContext` exactly like the source; the workspace
//     resolver receives `getWorkspace()` (snippetVariables.dart consumes the
//     workspace object itself, see its header note).
//   - Decoration descriptors are plain `IModelDecorationOptions` rather than
//     `ModelDecorationOptions.register(...)`; identity is never compared here
//     (unlike findDecorations) and the model normalizes both shapes.
// ---------------------------------------------------------------------------

import '../../../../base/common/arrays.dart' show groupBy;
import '../../../../base/common/char_code.dart' show CharCode;
import '../../../../base/common/lifecycle.dart' as lifecycle;
import '../../../../base/common/strings.dart' show getLeadingWhitespace;
import '../../../../base/common/uri.dart' show URI;
import '../../../../platform/label/common/label.dart'
    show ILabelService, ILabelServiceType;
import '../../../../platform/workspace/common/workspace.dart'
    show IWorkspaceContextService;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/edit_operation.dart' show EditOperation;
import '../../../common/core/position.dart' show IPosition, Position;
import '../../../common/core/range.dart' show Range;
import '../../../common/core/selection.dart' show Selection, SelectionDirection;
import '../../../common/core/text_change.dart' show TextChange;
import '../../../common/model.dart' show TrackedRangeStickiness;
import '../../../common/model/text_model.dart'
    show IIdentifiedSingleEditOperation, IModelDecorationOptions, TextModel;
import '../../../common/text_model_edit_source.dart'
    show EditSources, TextModelEditSource;
import './snippet_parser.dart'
    show
        Choice,
        Marker,
        Placeholder,
        SnippetParser,
        Text,
        TextmateSnippet,
        Variable,
        VariableResolver;
import './snippet_variables.dart' as sv;

// ---------------------------------------------------------------------------
// Local adapters for the erased carriers declared in snippetVariables.dart.
// ---------------------------------------------------------------------------

/// 1:1: `ITextModel` (snippetVariables.dart carrier) over the ported model.
class _TextModelAdapter implements sv.ITextModel {
  _TextModelAdapter(this._model);
  final TextModel _model;

  @override
  String? getValueInRange(Object? range) => _model.getValueInRange(range);

  @override
  String getLineContent(int lineNumber) => _model.getLineContent(lineNumber);

  @override
  ({String word})? getWordAtPosition(int lineNumber, int column) {
    final dynamic info =
        _model.getWordAtPosition(Position(lineNumber, column));
    if (info == null) {
      return null;
    }
    return (word: info.word as String);
  }

  @override
  String getLanguageIdAtPosition(int lineNumber, int column) =>
      _model.getLanguageIdAtPosition(lineNumber, column);

  @override
  URI get uri => _model.uri;
}

/// 1:1: `ILabelService` (snippetVariables.dart carrier) over the ported
/// platform service.
class _LabelServiceAdapter implements sv.ILabelService {
  _LabelServiceAdapter(this._labelService);
  final ILabelServiceType _labelService;

  @override
  String getUriLabel(Object resource, [Map<String, Object?>? options]) =>
      _labelService.getUriLabel(resource as dynamic, options);
}

// ---------------------------------------------------------------------------
// OneSnippet
// ---------------------------------------------------------------------------

/// 1:1: `export class OneSnippet`. TS `dispose()` is duck-typed; Dart's
/// `lifecycle.dispose` (used by SnippetSession.dispose) requires the
/// `IDisposable` marker, so it is declared explicitly.
class OneSnippet implements lifecycle.IDisposable {
  Map<Placeholder, String>? _placeholderDecorations;
  List<List<Placeholder>> _placeholderGroups;
  int _offset = -1;
  int _placeholderGroupsIdx = -1;
  int _nestingLevel = 1;

  static final IModelDecorationOptions _decorActive = IModelDecorationOptions(
    description: 'snippet-placeholder-1',
    stickiness: TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges,
    className: 'snippet-placeholder',
  );
  static final IModelDecorationOptions _decorInactive = IModelDecorationOptions(
    description: 'snippet-placeholder-2',
    stickiness: TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
    className: 'snippet-placeholder',
  );
  static final IModelDecorationOptions _decorActiveFinal =
      IModelDecorationOptions(
    description: 'snippet-placeholder-3',
    stickiness: TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
    className: 'finish-snippet-placeholder',
  );
  static final IModelDecorationOptions _decorInactiveFinal =
      IModelDecorationOptions(
    description: 'snippet-placeholder-4',
    stickiness: TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
    className: 'finish-snippet-placeholder',
  );

  OneSnippet(
    this._editor,
    this._snippet,
    this._snippetLineLeadingWhitespace,
  ) : _placeholderGroups =
            groupBy(_snippet.placeholders, Placeholder.compareByIndex) {
    _placeholderGroupsIdx = -1;
  }

  final dynamic _editor;
  final TextmateSnippet _snippet;
  final String _snippetLineLeadingWhitespace;

  /// 1:1 mirror of the TS accessor used by the official test via
  /// `(result.snippets[0] as unknown as { _snippet: TextmateSnippet })._snippet`
  /// (the field is private in Dart, so it is exposed for the replay only).
  TextmateSnippet get snippet => _snippet;

  void initialize(TextChange textChange) {
    _offset = textChange.newPosition;
  }

  @override
  void dispose() {
    final Map<Placeholder, String>? placeholderDecorations =
        _placeholderDecorations;
    if (placeholderDecorations != null) {
      _editor.removeDecorations(placeholderDecorations.values.toList());
    }
    _placeholderGroups.length = 0;
  }

  void _initDecorations() {
    if (_offset == -1) {
      throw StateError('Snippet not initialized!');
    }

    if (_placeholderDecorations != null) {
      // already initialized
      return;
    }

    _placeholderDecorations = <Placeholder, String>{};
    final TextModel model = _editor.getModel() as TextModel;

    _editor.changeDecorations((dynamic accessor) {
      // create a decoration for each placeholder
      for (final Placeholder placeholder in _snippet.placeholders) {
        final int placeholderOffset = _snippet.offset(placeholder);
        final int placeholderLen = _snippet.fullLen(placeholder);
        final Range range = Range.fromPositions(
          model.getPositionAt(_offset + placeholderOffset),
          end: model.getPositionAt(
              _offset + placeholderOffset + placeholderLen),
        );
        final IModelDecorationOptions options = placeholder.isFinalTabstop
            ? _decorInactiveFinal
            : _decorInactive;
        final String handle =
            accessor.addDecoration(range, options) as String;
        _placeholderDecorations![placeholder] = handle;
      }
    });
  }

  List<Selection> move(bool? fwd) {
    if (!(_editor.hasModel() as bool)) {
      return <Selection>[];
    }

    _initDecorations();

    final TextModel model = _editor.getModel() as TextModel;

    // Transform placeholder text if necessary
    if (_placeholderGroupsIdx >= 0) {
      final List<Object?> operations = <Object?>[];

      for (final Placeholder placeholder
          in _placeholderGroups[_placeholderGroupsIdx]) {
        // Check if the placeholder has a transformation
        if (placeholder.transform != null) {
          final String? id = _placeholderDecorations![placeholder];
          final Range? range = id != null ? model.getDecorationRange(id) : null;
          if (range != null) {
            final String currentValue = model.getValueInRange(range);
            final List<String> transformedValueLines = placeholder
                .transform!
                .resolve(currentValue)
                .split(RegExp(r'\r\n|\r|\n'));
            // fix indentation for transformed lines
            for (int i = 1; i < transformedValueLines.length; i++) {
              transformedValueLines[i] = model.normalizeIndentation(
                  _snippetLineLeadingWhitespace + transformedValueLines[i]);
            }
            operations.add(EditOperation.replace(
                range,
                transformedValueLines.join(model.getEOL())));
          }
        }
      }
      if (operations.isNotEmpty) {
        _editor.executeEdits('snippet.placeholderTransform', operations);
      }
    }

    bool couldSkipThisPlaceholder = false;
    if (fwd == true && _placeholderGroupsIdx < _placeholderGroups.length - 1) {
      _placeholderGroupsIdx += 1;
      couldSkipThisPlaceholder = true;
    } else if (fwd == false && _placeholderGroupsIdx > 0) {
      _placeholderGroupsIdx -= 1;
      couldSkipThisPlaceholder = true;
    } else {
      // the selection of the current placeholder might
      // not acurate any more -> simply restore it
    }

    final Object? changed = model.changeDecorations(
        (dynamic accessor) {
      final Set<Placeholder> activePlaceholders = <Placeholder>{};

      // change stickiness to always grow when typing at its edges
      // because these decorations represent the currently active
      // tabstop.
      // Special case #1: reaching the final tabstop
      // Special case #2: placeholders enclosing active placeholders
      final List<Selection> selections = <Selection>[];
      for (final Placeholder placeholder
          in _placeholderGroups[_placeholderGroupsIdx]) {
        final String? id = _placeholderDecorations![placeholder];
        final Range? range = id != null ? model.getDecorationRange(id) : null;

        // consider to skip this placeholder index when the decoration
        // range is empty but when the placeholder wasn't. that's a strong
        // hint that the placeholder has been deleted. (all placeholder must match this)
        couldSkipThisPlaceholder = couldSkipThisPlaceholder &&
            _hasPlaceholderBeenCollapsed(placeholder);

        if (id == null || range == null) {
          continue;
        }
        selections.add(Selection(range.startLineNumber, range.startColumn,
            range.endLineNumber, range.endColumn));

        accessor.changeDecorationOptions(
            id,
            placeholder.isFinalTabstop
                ? _decorActiveFinal
                : _decorActive) as dynamic;
        activePlaceholders.add(placeholder);

        for (final Placeholder enclosingPlaceholder
            in _snippet.enclosingPlaceholders(placeholder)) {
          final String? enclosingId =
              _placeholderDecorations![enclosingPlaceholder];
          if (enclosingId != null) {
            accessor.changeDecorationOptions(
                enclosingId,
                enclosingPlaceholder.isFinalTabstop
                    ? _decorActiveFinal
                    : _decorActive) as dynamic;
            activePlaceholders.add(enclosingPlaceholder);
          }
        }
      }

      // change stickness to never grow when typing at its edges
      // so that in-active tabstops never grow
      for (final MapEntry<Placeholder, String> entry
          in _placeholderDecorations!.entries) {
        final Placeholder placeholder = entry.key;
        final String id = entry.value;
        if (!activePlaceholders.contains(placeholder)) {
          accessor.changeDecorationOptions(
              id,
              placeholder.isFinalTabstop
                  ? _decorInactiveFinal
                  : _decorInactive) as dynamic;
        }
      }

      return selections;
    });

    final List<Selection> newSelections =
        (changed as List<Selection>?) ?? <Selection>[];
    return !couldSkipThisPlaceholder ? newSelections : move(fwd);
  }

  bool _hasPlaceholderBeenCollapsed(Placeholder placeholder) {
    // A placeholder is empty when it wasn't empty when authored but
    // when its tracking decoration is empty. This also applies to all
    // potential parent placeholders
    final TextModel model = _editor.getModel() as TextModel;
    Marker? marker = placeholder;
    while (marker != null) {
      if (marker is Placeholder) {
        final String? id = _placeholderDecorations![marker];
        final Range? range = id != null ? model.getDecorationRange(id) : null;
        if ((range == null || range.isEmpty()) && marker.toString().isNotEmpty) {
          return true;
        }
      }
      marker = marker.parent;
    }
    return false;
  }

  bool get isAtFirstPlaceholder =>
      _placeholderGroupsIdx <= 0 || _placeholderGroups.isEmpty;

  bool get isAtLastPlaceholder =>
      _placeholderGroupsIdx == _placeholderGroups.length - 1;

  bool get hasPlaceholder => _snippet.placeholders.isNotEmpty;

  /// A snippet is trivial when it has no placeholder or only a final placeholder at
  /// its very end
  bool get isTrivialSnippet {
    if (_snippet.placeholders.isEmpty) {
      return true;
    }
    if (_snippet.placeholders.length == 1) {
      final Placeholder placeholder = _snippet.placeholders[0];
      if (placeholder.isFinalTabstop) {
        if (identical(_snippet.rightMostDescendant, placeholder)) {
          return true;
        }
      }
    }
    return false;
  }

  Map<num, List<Range>> computePossibleSelections() {
    final Map<num, List<Range>> result = <num, List<Range>>{};
    for (final List<Placeholder> placeholdersWithEqualIndex
        in _placeholderGroups) {
      List<Range>? ranges;

      for (final Placeholder placeholder in placeholdersWithEqualIndex) {
        if (placeholder.isFinalTabstop) {
          // ignore those
          break;
        }

        if (ranges == null) {
          ranges = <Range>[];
          result[placeholder.index] = ranges;
        }

        final String id = _placeholderDecorations![placeholder]!;
        final Range? range = (_editor.getModel() as TextModel)
            .getDecorationRange(id);
        if (range == null) {
          // one of the placeholder lost its decoration and
          // therefore we bail out and pretend the placeholder
          // (with its mirrors) doesn't exist anymore.
          result.remove(placeholder.index);
          break;
        }

        ranges.add(range);
      }
    }
    return result;
  }

  ({Choice choice, Range range})? get activeChoice {
    final Map<Placeholder, String>? placeholderDecorations =
        _placeholderDecorations;
    if (placeholderDecorations == null) {
      return null;
    }
    final Placeholder? placeholder = _placeholderGroups[_placeholderGroupsIdx][0];
    if (placeholder == null || placeholder.choice == null) {
      return null;
    }
    final String? id = placeholderDecorations[placeholder];
    if (id == null) {
      return null;
    }
    final Range? range =
        (_editor.getModel() as TextModel).getDecorationRange(id);
    if (range == null) {
      return null;
    }
    return (range: range, choice: placeholder.choice!);
  }

  bool get hasChoice {
    bool result = false;
    _snippet.walkMine((Marker marker) {
      result = marker is Choice;
      return !result;
    });
    return result;
  }

  int get activePlaceholderCount =>
      _placeholderGroupsIdx < 0
          ? 0
          : _placeholderGroups[_placeholderGroupsIdx].length;

  void merge(List<OneSnippet> others) {
    final TextModel model = _editor.getModel() as TextModel;
    _nestingLevel *= 10;

    _editor.changeDecorations((dynamic accessor) {
      // For each active placeholder take one snippet and merge it
      // in that the placeholder (can be many for `$1foo$1foo`). Because
      // everything is sorted by editor selection we can simply remove
      // elements from the beginning of the array
      for (final Placeholder placeholder
          in _placeholderGroups[_placeholderGroupsIdx]) {
        final OneSnippet nested = others.removeAt(0);
        assert(nested._offset != -1);
        assert(nested._placeholderDecorations == null);

        // Massage placeholder-indicies of the nested snippet to be
        // sorted right after the insertion point. This ensures we move
        // through the placeholders in the correct order
        final num indexLastPlaceholder =
            nested._snippet.placeholderInfo.last!.index;

        for (final Placeholder nestedPlaceholder
            in nested._snippet.placeholderInfo.all) {
          if (nestedPlaceholder.isFinalTabstop) {
            nestedPlaceholder.index = placeholder.index +
                ((indexLastPlaceholder + 1) / _nestingLevel);
          } else {
            nestedPlaceholder.index =
                placeholder.index + (nestedPlaceholder.index / _nestingLevel);
          }
        }
        _snippet.replace(placeholder, nested._snippet.children);

        // Remove the placeholder at which position are inserting
        // the snippet and also remove its decoration.
        final String id = _placeholderDecorations![placeholder]!;
        accessor.removeDecoration(id) as dynamic;
        _placeholderDecorations!.remove(placeholder);

        // For each *new* placeholder we create decoration to monitor
        // how and if it grows/shrinks.
        for (final Placeholder nestedPlaceholder
            in nested._snippet.placeholders) {
          final int placeholderOffset =
              nested._snippet.offset(nestedPlaceholder);
          final int placeholderLen =
              nested._snippet.fullLen(nestedPlaceholder);
          final Range range = Range.fromPositions(
            model.getPositionAt(nested._offset + placeholderOffset),
            end: model.getPositionAt(
                nested._offset + placeholderOffset + placeholderLen),
          );
          final String handle = accessor.addDecoration(
              range, _decorInactive) as String;
          _placeholderDecorations![nestedPlaceholder] = handle;
        }
      }

      // Renormalize fractional placeholder indicies back to small integers.
      // Without this, deeply nested merges (~16+ levels) lose floating-point
      // precision so distinct placeholders collapse onto the same index and
      // produce phantom cursors. #279349
      _renormalizePlaceholderIndices();

      // Last, re-create the placeholder groups by sorting placeholders by their index.
      _placeholderGroups =
          groupBy(_snippet.placeholders, Placeholder.compareByIndex);
    });
  }

  void _renormalizePlaceholderIndices() {
    final List<Placeholder> placeholders = _snippet.placeholders;
    final Set<num> uniqueIndices = <num>{};
    for (final Placeholder placeholder in placeholders) {
      if (!placeholder.isFinalTabstop) {
        uniqueIndices.add(placeholder.index);
      }
    }
    final List<num> sorted = uniqueIndices.toList()
      ..sort((num a, num b) => a.compareTo(b));
    final Map<num, num> remap = <num, num>{};
    for (int i = 0; i < sorted.length; i++) {
      remap[sorted[i]] = i + 1;
    }
    for (final Placeholder placeholder in placeholders) {
      if (!placeholder.isFinalTabstop) {
        placeholder.index = remap[placeholder.index]!;
      }
    }
    _nestingLevel = 1;
  }

  Range? getEnclosingRange() {
    Range? result;
    final TextModel model = _editor.getModel() as TextModel;
    for (final String decorationId
        in _placeholderDecorations!.values.toList()) {
      final Range? placeholderRange = model.getDecorationRange(decorationId);
      if (result == null) {
        result = placeholderRange;
      } else if (placeholderRange != null) {
        result = result.plusRange(placeholderRange);
      }
    }
    return result;
  }
}

// ---------------------------------------------------------------------------
// SnippetSession
// ---------------------------------------------------------------------------

/// 1:1: `export interface ISnippetSessionInsertOptions`.
class ISnippetSessionInsertOptions {
  ISnippetSessionInsertOptions({
    required this.overwriteBefore,
    required this.overwriteAfter,
    required this.adjustWhitespace,
    required this.clipboardText,
    required this.overtypingCapturer,
  });

  final int overwriteBefore;
  final int overwriteAfter;
  final bool adjustWhitespace;
  final String? clipboardText;
  final sv.OvertypingCapturer? overtypingCapturer;
}

final ISnippetSessionInsertOptions _defaultOptions =
    ISnippetSessionInsertOptions(
  overwriteBefore: 0,
  overwriteAfter: 0,
  adjustWhitespace: true,
  clipboardText: null,
  overtypingCapturer: null,
);

/// 1:1: `export interface ISnippetEdit`.
class ISnippetEdit {
  ISnippetEdit(this.range, this.template, {this.keepWhitespace});
  final Range range;
  final String template;
  final bool? keepWhitespace;
}

class _IndexedSelection {
  _IndexedSelection(this.selection, this.idx);
  final Selection selection;
  final int idx;
}

class _IndexedSnippetEdit {
  _IndexedSnippetEdit(this.edit, this.idx);
  final ISnippetEdit edit;
  final int idx;
}

/// 1:1: `export class SnippetSession`.
class SnippetSession {
  static String adjustWhitespace(
    TextModel model,
    IPosition position,
    bool adjustIndentation,
    TextmateSnippet snippet, [
    Set<Marker>? filter,
  ]) {
    final String line = model.getLineContent(position.lineNumber);
    final String lineLeadingWhitespace =
        getLeadingWhitespace(line, 0, position.column - 1);

    // the snippet as inserted
    String? snippetTextString;

    snippet.walkMine((Marker marker) {
      // all text elements that are not inside choice
      if (!(marker is Text) || marker.parent is Choice) {
        return true;
      }

      // check with filter (iff provided)
      if (filter != null && !filter.contains(marker)) {
        return true;
      }

      final List<String> lines = marker.value.split(RegExp(r'\r\n|\r|\n'));

      if (adjustIndentation) {
        // adjust indentation of snippet test
        // -the snippet-start doesn't get extra-indented (lineLeadingWhitespace), only normalized
        // -all N+1 lines get extra-indented and normalized
        // -the text start get extra-indented and normalized when following a linebreak
        final int offset = snippet.offset(marker);
        if (offset == 0) {
          // snippet start
          lines[0] = model.normalizeIndentation(lines[0]);
        } else {
          // check if text start is after a linebreak
          final String text =
              snippetTextString = snippetTextString ?? snippet.toString();
          final int prevChar =
              (offset > 0 && offset <= text.length) ? text.codeUnitAt(offset - 1) : -1;
          if (prevChar == CharCode.LineFeed ||
              prevChar == CharCode.CarriageReturn) {
            lines[0] =
                model.normalizeIndentation(lineLeadingWhitespace + lines[0]);
          }
        }
        for (int i = 1; i < lines.length; i++) {
          lines[i] = model.normalizeIndentation(lineLeadingWhitespace + lines[i]);
        }
      }

      final String newValue = lines.join(model.getEOL());
      if (newValue != marker.value) {
        marker.parent!.replace(marker, <Marker>[Text(newValue)]);
        snippetTextString = null;
      }
      return true;
    });

    return lineLeadingWhitespace;
  }

  static Selection adjustSelection(
    TextModel model,
    Selection selection,
    int overwriteBefore,
    int overwriteAfter,
  ) {
    if (overwriteBefore != 0 || overwriteAfter != 0) {
      // overwrite[Before|After] is compute using the position, not the whole
      // selection. therefore we adjust the selection around that position
      final int positionLineNumber = selection.positionLineNumber;
      final int positionColumn = selection.positionColumn;
      final int positionColumnBefore = positionColumn - overwriteBefore;
      final int positionColumnAfter = positionColumn + overwriteAfter;

      final Range range = model.validateRange(Range(
          positionLineNumber, positionColumnBefore, positionLineNumber,
          positionColumnAfter));

      selection = Selection.createWithDirection(
        range.startLineNumber,
        range.startColumn,
        range.endLineNumber,
        range.endColumn,
        selection.getDirection(),
      );
    }
    return selection;
  }

  static ({
    List<IIdentifiedSingleEditOperation> edits,
    List<OneSnippet> snippets
  }) createEditsAndSnippetsFromSelections(
    dynamic editor,
    String template,
    int overwriteBefore,
    int overwriteAfter,
    bool enforceFinalTabstop,
    bool adjustWhitespace,
    String? clipboardText,
    sv.OvertypingCapturer? overtypingCapturer,
    sv.ILanguageConfigurationService languageConfigurationService,
  ) {
    final List<IIdentifiedSingleEditOperation?> edits =
        <IIdentifiedSingleEditOperation?>[];
    final List<OneSnippet?> snippets = <OneSnippet?>[];

    if (!(editor.hasModel() as bool)) {
      return (
        edits: <IIdentifiedSingleEditOperation>[],
        snippets: <OneSnippet>[]
      );
    }
    final TextModel model = editor.getModel() as TextModel;

    final Object? workspaceContextService = editor.invokeWithinContext(
        (Object? accessor) =>
            (accessor as dynamic).get(IWorkspaceContextService));
    final sv.ILabelService labelService = _LabelServiceAdapter(
        editor.invokeWithinContext((Object? accessor) =>
            (accessor as dynamic).get(ILabelService)) as ILabelServiceType);
    final _TextModelAdapter modelAdapter = _TextModelAdapter(model);
    final VariableResolver modelBasedVariableResolver =
        sv.ModelBasedVariableResolver(labelService, modelAdapter);
    String? readClipboardText() => clipboardText;

    // know what text the overwrite[Before|After] extensions
    // of the primary cursor have selected because only when
    // secondary selections extend to the same text we can grow them
    final String firstBeforeText = model.getValueInRange(
        SnippetSession.adjustSelection(
            model, editor.getSelection() as Selection, overwriteBefore, 0));
    final String firstAfterText = model.getValueInRange(
        SnippetSession.adjustSelection(
            model, editor.getSelection() as Selection, 0, overwriteAfter));

    // remember the first non-whitespace column to decide if
    // `keepWhitespace` should be overruled for secondary selections
    final int firstLineFirstNonWhitespace =
        model.getLineFirstNonWhitespaceColumn(
            (editor.getSelection() as Selection).positionLineNumber);

    // sort selections by their start position but remeber
    // the original index. that allows you to create correct
    // offset-based selection logic without changing the
    // primary selection
    final List<_IndexedSelection> indexedSelections =
        (editor.getSelections() as List<Selection>)
            .asMap()
            .entries
            .map((MapEntry<int, Selection> e) =>
                _IndexedSelection(e.value, e.key))
            .toList()
          ..sort((_IndexedSelection a, _IndexedSelection b) =>
              Range.compareRangesUsingStarts(a.selection, b.selection));

    for (final _IndexedSelection indexedSelection in indexedSelections) {
      final Selection selection = indexedSelection.selection;
      final int idx = indexedSelection.idx;

      // extend selection with the `overwriteBefore` and `overwriteAfter` and then
      // compare if this matches the extensions of the primary selection
      Selection extensionBefore = SnippetSession.adjustSelection(
          model, selection, overwriteBefore, 0);
      Selection extensionAfter = SnippetSession.adjustSelection(
          model, selection, 0, overwriteAfter);
      if (firstBeforeText != model.getValueInRange(extensionBefore)) {
        extensionBefore = selection;
      }
      if (firstAfterText != model.getValueInRange(extensionAfter)) {
        extensionAfter = selection;
      }

      // merge the before and after selection into one
      final Selection snippetSelection = selection
          .setStartPosition(
              extensionBefore.startLineNumber, extensionBefore.startColumn)
          .setEndPosition(
              extensionAfter.endLineNumber, extensionAfter.endColumn);

      final TextmateSnippet snippet =
          SnippetParser().parse(template, true, enforceFinalTabstop);

      // adjust the template string to match the indentation and
      // whitespace rules of this insert location (can be different for each cursor)
      // happens when being asked for (default) or when this is a secondary
      // cursor and the leading whitespace is different
      final Position start = snippetSelection.getStartPosition();
      final String snippetLineLeadingWhitespace =
          SnippetSession.adjustWhitespace(
        model,
        start,
        adjustWhitespace ||
            (idx > 0 &&
                firstLineFirstNonWhitespace !=
                    model.getLineFirstNonWhitespaceColumn(
                        selection.positionLineNumber)),
        snippet,
      );

      snippet.resolveVariables(sv.CompositeSnippetVariableResolver(
          <VariableResolver>[
        modelBasedVariableResolver,
        sv.ClipboardBasedVariableResolver(readClipboardText, idx,
            indexedSelections.length,
            editor.getOption(EditorOption.multiCursorPaste) == 'spread'),
        sv.SelectionBasedVariableResolver(
            modelAdapter, selection, idx, overtypingCapturer),
        sv.CommentBasedVariableResolver(
            modelAdapter, selection, languageConfigurationService),
        sv.TimeBasedVariableResolver(),
        sv.WorkspaceBasedVariableResolver(workspaceContextService == null
            ? null
            : (workspaceContextService as dynamic).getWorkspace()),
        sv.RandomBasedVariableResolver(),
      ]));

      // store snippets with the index of their originating selection.
      // that ensures the primary cursor stays primary despite not being
      // the one with lowest start position
      final IIdentifiedSingleEditOperation edit =
          IIdentifiedSingleEditOperation(snippetSelection,
              text: snippet.toString());
      edit.identifier = <String, int>{'major': idx, 'minor': 0};
      edit.isTracked = true;
      while (edits.length <= idx) {
        edits.add(null);
      }
      edits[idx] = edit;
      while (snippets.length <= idx) {
        snippets.add(null);
      }
      snippets[idx] = OneSnippet(editor, snippet, snippetLineLeadingWhitespace);
    }

    return (
      edits: edits.map((IIdentifiedSingleEditOperation? e) => e!).toList(),
      snippets: snippets.map((OneSnippet? s) => s!).toList(),
    );
  }

  static ({
    List<IIdentifiedSingleEditOperation> edits,
    List<OneSnippet> snippets
  }) createEditsAndSnippetsFromEdits(
    dynamic editor,
    List<ISnippetEdit> snippetEdits,
    bool enforceFinalTabstop,
    bool adjustWhitespace,
    String? clipboardText,
    sv.OvertypingCapturer? overtypingCapturer,
    sv.ILanguageConfigurationService languageConfigurationService,
  ) {
    if (!(editor.hasModel() as bool) || snippetEdits.isEmpty) {
      return (
        edits: <IIdentifiedSingleEditOperation>[],
        snippets: <OneSnippet>[]
      );
    }

    final List<IIdentifiedSingleEditOperation> edits =
        <IIdentifiedSingleEditOperation>[];
    final TextModel model = editor.getModel() as TextModel;

    final SnippetParser parser = SnippetParser();
    final TextmateSnippet snippet = TextmateSnippet();

    final sv.ILabelService labelService = _LabelServiceAdapter(
        editor.invokeWithinContext((Object? accessor) =>
            (accessor as dynamic).get(ILabelService)) as ILabelServiceType);
    final _TextModelAdapter modelAdapter = _TextModelAdapter(model);
    final VariableResolver modelBasedVariableResolver =
        sv.ModelBasedVariableResolver(labelService, modelAdapter);
    final VariableResolver timeBasedVariableResolver =
        sv.TimeBasedVariableResolver();
    final Object? workspaceContextService = editor.invokeWithinContext(
        (Object? accessor) =>
            (accessor as dynamic).get(IWorkspaceContextService));
    final VariableResolver workspaceBasedVariableResolver =
        sv.WorkspaceBasedVariableResolver(workspaceContextService == null
            ? null
            : (workspaceContextService as dynamic).getWorkspace());
    final VariableResolver randomBasedVariableResolver =
        sv.RandomBasedVariableResolver();
    String? readClipboardText() => clipboardText;
    final bool clipboardSpread =
        editor.getOption(EditorOption.multiCursorPaste) == 'spread';

    // keep caller's original index so $CURSOR_INDEX/$CURSOR_NUMBER reflect input order, not range-sorted order
    final List<_IndexedSnippetEdit> indexedSnippetEdits = snippetEdits
        .asMap()
        .entries
        .map((MapEntry<int, ISnippetEdit> e) => _IndexedSnippetEdit(
            e.value, e.key))
        .toList()
      ..sort((_IndexedSnippetEdit a, _IndexedSnippetEdit b) =>
          Range.compareRangesUsingStarts(a.edit.range, b.edit.range));

    int offset = 0;
    for (int i = 0; i < indexedSnippetEdits.length; i++) {
      final ISnippetEdit edit = indexedSnippetEdits[i].edit;
      final Range range = edit.range;
      final String template = edit.template;
      final bool? keepWhitespace = edit.keepWhitespace;
      final int idx = indexedSnippetEdits[i].idx;

      // gaps between snippet edits are appended as text nodes. this
      // ensures placeholder-offsets are later correct
      if (i > 0) {
        final Range lastRange = indexedSnippetEdits[i - 1].edit.range;
        final Range textRange =
            Range.fromPositions(lastRange.getEndPosition(),
                end: range.getStartPosition());
        final Text textNode = Text(model.getValueInRange(textRange));
        snippet.appendChild(textNode);
        offset += textNode.value.length;
      }

      // snapshot already-resolved variables so this edit's resolver only touches
      // (a) variables in the newly parsed fragment and (b) clones backfilled by
      // parseFragment into earlier placeholders sharing the same index (#206121)
      final Set<Variable> preExistingVariables = <Variable>{};
      snippet.walkMine((Marker marker) {
        if (marker is Variable) {
          preExistingVariables.add(marker);
        }
        return true;
      });

      final List<Marker> newNodes = parser.parseFragment(template, snippet);
      SnippetSession.adjustWhitespace(
        model,
        range.getStartPosition(),
        keepWhitespace != null ? !keepWhitespace : adjustWhitespace,
        snippet,
        newNodes.toSet(),
      );

      final Selection editSelection =
          Selection.fromRange(range, SelectionDirection.LTR);
      final VariableResolver editResolver =
          sv.CompositeSnippetVariableResolver(<VariableResolver>[
        modelBasedVariableResolver,
        sv.ClipboardBasedVariableResolver(readClipboardText, idx,
            indexedSnippetEdits.length, clipboardSpread),
        sv.SelectionBasedVariableResolver(
            modelAdapter, editSelection, idx, overtypingCapturer),
        sv.CommentBasedVariableResolver(
            modelAdapter, editSelection, languageConfigurationService),
        timeBasedVariableResolver,
        workspaceBasedVariableResolver,
        randomBasedVariableResolver,
      ]);

      snippet.walkMine((Marker marker) {
        if (marker is Variable && !preExistingVariables.contains(marker)) {
          marker.resolve(editResolver);
        }
        return true;
      });

      final String snippetText = snippet.toString();
      final String snippetFragmentText = snippetText.substring(offset);
      offset = snippetText.length;

      // make edit
      final IIdentifiedSingleEditOperation editOp =
          IIdentifiedSingleEditOperation(range, text: snippetFragmentText);
      editOp.identifier = <String, int>{'major': i, 'minor': 0};
      editOp.isTracked = true;
      edits.add(editOp);
    }

    //
    parser.ensureFinalTabstop(snippet, enforceFinalTabstop, true);

    return (
      edits: edits,
      snippets: <OneSnippet>[OneSnippet(editor, snippet, '')],
    );
  }

  final List<(int, int, Object)> _templateMerges =
      <(int, int, Object)>[];
  List<OneSnippet> _snippets = <OneSnippet>[];

  SnippetSession(
    this._editor,
    this._template, [
    ISnippetSessionInsertOptions? options,
    sv.ILanguageConfigurationService? languageConfigurationService,
  ])  : _options = options ?? _defaultOptions,
        _languageConfigurationService = languageConfigurationService!;

  final dynamic _editor;
  final Object _template;
  final ISnippetSessionInsertOptions _options;
  final sv.ILanguageConfigurationService _languageConfigurationService;

  void dispose() {
    lifecycle.dispose(_snippets);
  }

  // 1:1: kept although the source never calls it (same as TS).
  // ignore: unused_element
  String _logInfo() {
    return 'template="${_template}", merged_templates="${_templateMerges.join(' -> ')}"';
  }

  /// 1:1: TS `_logInfo()` is public API surface (no `private` keyword), but Dart
  /// privacy is library-scoped. This forwarder lets snippetController2.dart use
  /// it from its error path without changing the source semantics.
  String logInfo() => _logInfo();

  void insert([TextModelEditSource? editReason]) {
    if (!(_editor.hasModel() as bool)) {
      return;
    }

    // make insert edit and start with first selections
    late List<IIdentifiedSingleEditOperation> edits;
    late List<OneSnippet> snippets;
    if (_template is String) {
      final ({List<IIdentifiedSingleEditOperation> edits, List<OneSnippet> snippets})
          result =
          SnippetSession.createEditsAndSnippetsFromSelections(
        _editor,
        _template,
        _options.overwriteBefore,
        _options.overwriteAfter,
        false,
        _options.adjustWhitespace,
        _options.clipboardText,
        _options.overtypingCapturer,
        _languageConfigurationService,
      );
      edits = result.edits;
      snippets = result.snippets;
    } else {
      final ({List<IIdentifiedSingleEditOperation> edits, List<OneSnippet> snippets})
          result = SnippetSession.createEditsAndSnippetsFromEdits(
        _editor,
        _template as List<ISnippetEdit>,
        false,
        _options.adjustWhitespace,
        _options.clipboardText,
        _options.overtypingCapturer,
        _languageConfigurationService,
      );
      edits = result.edits;
      snippets = result.snippets;
    }

    _snippets = snippets;

    _editor.executeEdits(
        editReason ?? EditSources.snippet(), edits, (List<dynamic> _undoEdits) {
      // Sometimes, the text buffer will remove automatic whitespace when doing any edits,
      // so we need to look only at the undo edits relevant for us.
      // Our edits have an identifier set so that's how we can distinguish them
      final List<dynamic> undoEdits = _undoEdits
          .where((dynamic edit) => edit.identifier != null)
          .toList();
      for (int idx = 0; idx < snippets.length; idx++) {
        snippets[idx].initialize(undoEdits[idx].textChange as TextChange);
      }

      if (_snippets[0].hasPlaceholder) {
        return _move(true);
      } else {
        return undoEdits
            .map((dynamic edit) => Selection.fromPositions(
                (edit.range as Range).getEndPosition()))
            .toList();
      }
    });
    _editor.revealRange((_editor.getSelections() as List<Selection>)[0]);
  }

  void merge(String template,
      [ISnippetSessionInsertOptions? options]) {
    if (!(_editor.hasModel() as bool)) {
      return;
    }
    final ISnippetSessionInsertOptions opts = options ?? _defaultOptions;
    _templateMerges.add(
        (_snippets[0]._nestingLevel, _snippets[0]._placeholderGroupsIdx, template));
    final ({List<IIdentifiedSingleEditOperation> edits, List<OneSnippet> snippets})
        result = SnippetSession.createEditsAndSnippetsFromSelections(
      _editor,
      template,
      opts.overwriteBefore,
      opts.overwriteAfter,
      true,
      opts.adjustWhitespace,
      opts.clipboardText,
      opts.overtypingCapturer,
      _languageConfigurationService,
    );
    final List<IIdentifiedSingleEditOperation> edits = result.edits;
    final List<OneSnippet> snippets = result.snippets;

    _editor.executeEdits('snippet', edits, (List<dynamic> _undoEdits) {
      // Sometimes, the text buffer will remove automatic whitespace when doing any edits,
      // so we need to look only at the undo edits relevant for us.
      // Our edits have an identifier set so that's how we can distinguish them
      final List<dynamic> undoEdits = _undoEdits
          .where((dynamic edit) => edit.identifier != null)
          .toList();
      for (int idx = 0; idx < snippets.length; idx++) {
        snippets[idx].initialize(undoEdits[idx].textChange as TextChange);
      }

      // Trivial snippets have no placeholder or are just the final placeholder. That means they
      // are just text insertions and we don't need to merge the nested snippet into the existing
      // snippet
      final bool isTrivialSnippet = snippets[0].isTrivialSnippet;
      // Only merge when each active placeholder occurrence has a matching nested snippet.
      // Cursor normalization or external selection changes can collapse selections, leaving
      // fewer nested snippets than placeholder occurrences and previously crashing the merge.
      final bool canMergeSnippets = snippets.length ==
          _snippets.fold<int>(0,
              (int count, OneSnippet snippet) => count + snippet.activePlaceholderCount);
      if (!isTrivialSnippet && canMergeSnippets) {
        for (final OneSnippet snippet in _snippets) {
          snippet.merge(snippets);
        }
        assert(snippets.isEmpty);
      }

      if (_snippets[0].hasPlaceholder &&
          !isTrivialSnippet &&
          canMergeSnippets) {
        return _move(null);
      } else {
        return undoEdits
            .map((dynamic edit) => Selection.fromPositions(
                (edit.range as Range).getEndPosition()))
            .toList();
      }
    });
  }

  void next() {
    final List<Selection> newSelections = _move(true);
    if (newSelections.isNotEmpty) {
      _editor.setSelections(newSelections);
      _editor.revealPositionInCenterIfOutsideViewport(
          newSelections[0].getPosition());
    }
  }

  void prev() {
    final List<Selection> newSelections = _move(false);
    if (newSelections.isNotEmpty) {
      _editor.setSelections(newSelections);
      _editor.revealPositionInCenterIfOutsideViewport(
          newSelections[0].getPosition());
    }
  }

  List<Selection> _move(bool? fwd) {
    final List<Selection> selections = <Selection>[];
    for (final OneSnippet snippet in _snippets) {
      final List<Selection> oneSelection = snippet.move(fwd);
      selections.addAll(oneSelection);
    }
    return selections;
  }

  bool get isAtFirstPlaceholder => _snippets[0].isAtFirstPlaceholder;

  bool get isAtLastPlaceholder => _snippets[0].isAtLastPlaceholder;

  bool get hasPlaceholder => _snippets[0].hasPlaceholder;

  bool get hasChoice => _snippets[0].hasChoice;

  ({Choice choice, Range range})? get activeChoice =>
      _snippets[0].activeChoice;

  bool isSelectionWithinPlaceholders() {
    if (!hasPlaceholder) {
      return false;
    }

    final List<Selection> selections =
        (_editor.getSelections() as List<Selection>).toList();
    if (selections.length < _snippets.length) {
      // this means we started snippet mode with N
      // selections and have M (N > M) selections.
      // So one snippet is without selection -> cancel
      return false;
    }

    final Map<num, List<Range>> allPossibleSelections =
        <num, List<Range>>{};
    for (final OneSnippet snippet in _snippets) {
      final Map<num, List<Range>> possibleSelections =
          snippet.computePossibleSelections();

      // for the first snippet find the placeholder (and its ranges)
      // that contain at least one selection. for all remaining snippets
      // the same placeholder (and their ranges) must be used.
      if (allPossibleSelections.isEmpty) {
        for (final MapEntry<num, List<Range>> entry
            in possibleSelections.entries) {
          final List<Range> ranges = entry.value;
          ranges.sort(Range.compareRangesUsingStarts);
          for (final Selection selection in selections) {
            if (ranges[0].containsRange(selection)) {
              allPossibleSelections[entry.key] = <Range>[];
              break;
            }
          }
        }
      }

      if (allPossibleSelections.isEmpty) {
        // return false if we couldn't associate a selection to
        // this (the first) snippet
        return false;
      }

      // add selections from 'this' snippet so that we know all
      // selections for this placeholder
      allPossibleSelections.forEach((num index, List<Range> array) {
        array.addAll(possibleSelections[index]!);
      });
    }

    // sort selections (and later placeholder-ranges). then walk both
    // arrays and make sure the placeholder-ranges contain the corresponding
    // selection
    selections.sort(Range.compareRangesUsingStarts);

    for (final MapEntry<num, List<Range>> entry
        in allPossibleSelections.entries.toList()) {
      final List<Range> ranges = entry.value;
      final num index = entry.key;
      if (ranges.length != selections.length) {
        allPossibleSelections.remove(index);
        continue;
      }

      ranges.sort(Range.compareRangesUsingStarts);

      for (int i = 0; i < ranges.length; i++) {
        if (!ranges[i].containsRange(selections[i])) {
          allPossibleSelections.remove(index);
          continue;
        }
      }
    }

    // from all possible selections we have deleted those
    // that don't match with the current selection. if we don't
    // have any left, we don't have a selection anymore
    return allPossibleSelections.isNotEmpty;
  }

  Range? getEnclosingRange() {
    Range? result;
    for (final OneSnippet snippet in _snippets) {
      final Range? snippetRange = snippet.getEnclosingRange();
      if (result == null) {
        result = snippetRange;
      } else if (snippetRange != null) {
        result = result.plusRange(snippetRange);
      }
    }
    return result;
  }
}
