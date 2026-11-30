// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/suggest/browser/suggestController.ts
// @bfbf12b (1151 lines). Translated 1:1 for the parts that do not depend on
// the unported `SuggestWidget` / `SnippetController2` stacks:
//   * `LineSuffix`            — line-suffix marker + `delta(position)`
//   * `PriorityRegistry<T>`   — ordered preselector registry
//   * `getOverwriteInfo(item, toggleMode)` — overwrite before/after math
//   * `_reportSuggestionAcceptedTelemetry`'s label-map / `firstIndex` logic
//   * `SuggestController`'s widget-passthrough surface (behind a host seam)
//
// Adaptations (no algorithm/control-flow change):
//   * `SuggestWidget` (unported) sits behind [SuggestWidgetLike]; the default
//     factory throws so the controller's delegation logic is headless.
//   * `ModelDecorationOptions.register({...})` → [lineSuffixDecorationOptions]
//     (a plain options carrier, exactly like the other ported call sites).
//   * `nls.localize` → plain format strings.
//   * `completionItems[i].textLabel`, `item.position`, `item.editStart`,
//     `item.editInsertEnd`, `item.editReplaceEnd`, `item.completion.kind`,
//     `item.resolveDuration`, `item.provider` are read dynamically (the
//     `CompletionItem` port carries them as fields/getters).
// ---------------------------------------------------------------------------

import '../../../../base/common/arrays.dart' show isNonEmptyArray;
import '../../../../base/common/errors.dart' show onUnexpectedError;
import '../../../../base/common/hash.dart' show hash;
import '../../../../base/common/lifecycle.dart'
    show DisposableStore, IDisposable, MutableDisposable;
import '../../../../base/common/resources.dart' show basename, extname;
import '../../../../base/common/uri.dart' show URI;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/position.dart' show IPosition;
import '../../../common/core/range.dart' show Range;
import '../../../common/model.dart' show TrackedRangeStickiness;

/// 1:1: `ModelDecorationOptions.register({ description: 'suggest-line-suffix',
/// stickiness: TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges })`.
final Map<String, Object?> lineSuffixDecorationOptions = <String, Object?>{
  'description': 'suggest-line-suffix',
  'stickiness': TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
};

/// 1:1: the `ITextModel` members `LineSuffix` reads.
abstract class ITextModelForLineSuffix {
  int getLineMaxColumn(int lineNumber);
  int getOffsetAt(IPosition position);
  IPosition getPositionAt(int offset);
  bool isDisposed();
  void changeDecorations(void Function(Object accessor) callback);
  Range? getDecorationRange(String id);
}

/// 1:1: `class LineSuffix`.
class LineSuffix implements IDisposable {
  LineSuffix(this._model, this._position) {
    // spy on what's happening right of the cursor. two cases:
    // 1. end of line -> check that it's still end of line
    // 2. mid of line -> add a marker and compute the delta
    final int maxColumn = _model.getLineMaxColumn(_position.lineNumber);
    if (maxColumn != _position.column) {
      final int offset = _model.getOffsetAt(_position);
      final IPosition end = _model.getPositionAt(offset + 1);
      _model.changeDecorations((Object accessor) {
        if (_marker != null) {
          (accessor as dynamic).removeDecoration(_marker);
        }
        _marker = (accessor as dynamic)
            .addDecoration(Range.fromPositions(_position, end: end),
                lineSuffixDecorationOptions) as String;
      });
    }
  }

  /// Truth-replay constructor: installs the marker without running the
  /// constructor's decoration logic (the harness sets `_marker` directly).
  LineSuffix.forReplay(this._model, this._position, this._marker);

  final ITextModelForLineSuffix _model;
  final IPosition _position;

  String? _marker;

  @override
  void dispose() {
    if (_marker != null && !_model.isDisposed()) {
      _model.changeDecorations((Object accessor) {
        (accessor as dynamic).removeDecoration(_marker!);
        _marker = null;
      });
    }
  }

  int delta(IPosition position) {
    if (_model.isDisposed() ||
        _position.lineNumber != position.lineNumber) {
      // bail out early if things seems fishy
      return 0;
    }
    // read the marker (in case suggest was triggered at line end) or compare
    // the cursor to the line end.
    if (_marker != null) {
      final Range? range = _model.getDecorationRange(_marker!);
      final int end = _model.getOffsetAt(range!.getStartPosition());
      return end - _model.getOffsetAt(position);
    } else {
      return _model.getLineMaxColumn(position.lineNumber) - position.column;
    }
  }
}

/// 1:1: `const enum InsertFlags`.
abstract final class InsertFlags {
  static const int None = 0;
  static const int NoBeforeUndoStop = 1;
  static const int NoAfterUndoStop = 2;
  static const int KeepAlternativeSuggestions = 4;
  static const int AlternativeOverwriteConfig = 8;
}

/// 1:1: `class PriorityRegistry<T>`.
class PriorityRegistry<T> {
  PriorityRegistry(this.prioritySelector);

  final int Function(T item) prioritySelector;
  final List<T> _items = <T>[];

  IDisposable register(T value) {
    if (_items.indexOf(value) != -1) {
      throw StateError('Value is already registered');
    }
    _items.add(value);
    _items.sort((T s1, T s2) =>
        prioritySelector(s2) - prioritySelector(s1));

    return _RegistryDisposable<T>(_items, value);
  }

  List<T> get itemsOrderedByPriorityDesc => _items;
}

class _RegistryDisposable<T> implements IDisposable {
  _RegistryDisposable(this._items, this._value);

  final List<T> _items;
  final T _value;

  @override
  void dispose() {
    final int idx = _items.indexOf(_value);
    if (idx >= 0) {
      _items.removeAt(idx);
    }
  }
}

/// 1:1: `_reportSuggestionAcceptedTelemetry`'s label-map + `firstIndex` logic.
/// Returns `-1` when the accepted label is unique in the first 30 items.
int computeFirstIndex(List<String> textLabels, String acceptedLabel) {
  final Map<String, List<int>> labelMap = <String, List<int>>{};

  final int limit = 30 < textLabels.length ? 30 : textLabels.length;
  for (int i = 0; i < limit; i++) {
    final String label = textLabels[i];

    if (labelMap.containsKey(label)) {
      labelMap[label]!.add(i);
    } else {
      labelMap[label] = <int>[i];
    }
  }

  final List<int>? firstIndexArray = labelMap[acceptedLabel];
  final bool hasDuplicates =
      firstIndexArray != null && firstIndexArray.length > 1;
  final int firstIndex = hasDuplicates ? firstIndexArray[0] : -1;
  return firstIndex;
}

/// 1:1: the telemetry payload (the `publicLog2` argument).
Map<String, Object?> buildAcceptedSuggestionTelemetry({
  required String extensionId,
  required String providerId,
  required int kind,
  required URI uri,
  required String languageId,
  required bool providerResolves,
  required bool itemResolved,
  required int resolveDuration,
  required int commandDuration,
  required int additionalEditsAsync,
  required int index,
  required int firstIndex,
}) {
  return <String, Object?>{
    'extensionId': extensionId.isEmpty ? 'unknown' : extensionId,
    'providerId': providerId.isEmpty ? 'unknown' : providerId,
    'kind': kind,
    'basenameHash': hash(basename(uri)).toRadixString(16),
    'languageId': languageId,
    'fileExtension': extname(uri),
    'resolveInfo': !providerResolves ? -1 : (itemResolved ? 1 : 0),
    'resolveDuration': resolveDuration,
    'commandDuration': commandDuration,
    'additionalEditsAsync': additionalEditsAsync,
    'index': index,
    'firstIndex': firstIndex,
  };
}

/// 1:1: `getOverwriteInfo(item, toggleMode)` inputs.
abstract class ISuggestItemForOverwrite {
  IPosition get position;
  IPosition get editStart;
  IPosition get editInsertEnd;
  IPosition get editReplaceEnd;
}

/// 1:1: `getOverwriteInfo(item, toggleMode)` — the pure computation, factored
/// out of `SuggestController` so it can be replayed:
///   `overwriteBefore = item.position.column - item.editStart.column`
///   `overwriteAfter  = (replace ? editReplaceEnd : editInsertEnd).column
///                      - item.position.column`
///   `+ columnDelta` / `+ suffixDelta`.
({int overwriteBefore, int overwriteAfter}) computeOverwriteInfo({
  required ISuggestItemForOverwrite item,
  required bool toggleMode,
  required bool insertModeReplace,
  required int editorColumn,
  required int suffixDelta,
}) {
  bool replace = insertModeReplace;
  if (toggleMode) {
    replace = !replace;
  }
  final int overwriteBefore = item.position.column - item.editStart.column;
  final int overwriteAfter =
      (replace ? item.editReplaceEnd.column : item.editInsertEnd.column) -
          item.position.column;
  final int columnDelta = editorColumn - item.position.column;

  return (
    overwriteBefore: overwriteBefore + columnDelta,
    overwriteAfter: overwriteAfter + suffixDelta,
  );
}

/// 1:1: `_alertCompletionItem(item)`'s message when there are extra edits.
String? additionalEditsAlertMessage(
    String textLabel, int additionalTextEditsLength) {
  if (additionalTextEditsLength <= 0) {
    return null;
  }
  return "Accepting '$textLabel' made $additionalTextEditsLength additional edits";
}

/// Structural stand-in for the unported `SuggestWidget`.
abstract class SuggestWidgetLike {
  bool get isFocused;
  bool get isDetailsVisible;
  Future<void> toggleDetails();
  Object? get selectedItem;
  Object? get value;
  Future<void> show();
}

/// Injectable `instantiationService.createInstance(SuggestWidget, editor)`.
SuggestWidgetLike Function(Object editor)? suggestWidgetFactory;

/// 1:1: `export class SuggestController implements IEditorContribution`
/// (the widget-delegating surface; the accept/insert pipeline depends on the
/// unported `SnippetController2` and is not part of this batch).
class SuggestController implements IDisposable {
  SuggestController(this.editor, {Object? model}) : model = model {
    _lineSuffix = MutableDisposable<LineSuffix>();
    _toDispose = DisposableStore();
    _selectors = PriorityRegistry<Object>((Object s) =>
        (s as dynamic).priority as int);
  }

  final Object editor;

  /// `this.model` — the controller attaches a `SuggestModel` observer in the
  /// source; kept as an opaque handle here.
  final Object? model;

  late final MutableDisposable<LineSuffix> _lineSuffix;
  late final DisposableStore _toDispose;
  late final PriorityRegistry<Object> _selectors;

  SuggestWidgetLike? _widget;

  /// 1:1: `SuggestController.ID`.
  static const String ID = 'editor.contrib.suggestController';

  @override
  void dispose() {
    _toDispose.dispose();
    _lineSuffix.dispose();
  }

  SuggestWidgetLike _getWidget() {
    final SuggestWidgetLike? existing = _widget;
    if (existing != null) {
      return existing;
    }
    final SuggestWidgetLike Function(Object)? factory = suggestWidgetFactory;
    if (factory == null) {
      throw StateError('SuggestWidget host must be configured for replay');
    }
    return _widget = factory(editor);
  }

  /// 1:1: `registerSelector(selector)`.
  IDisposable registerSelector(Object selector) =>
      _selectors.register(selector);

  /// 1:1: `cancelSuggestWidget()`.
  void cancelSuggestWidget() {
    (model as dynamic)?.cancel();
  }

  /// 1:1: `focusSuggestion()`.
  void focusSuggestion() {
    _getWidget().show();
  }

  /// 1:1: `toggleSuggestionDetails()`.
  Future<void> toggleSuggestionDetails() async {
    (model as dynamic)?.toggleDetails();
    await _getWidget().toggleDetails();
  }

  /// 1:1: `toggleSuggestionFocus()`.
  void toggleSuggestionFocus() {
    // The source toggles the screen-reader mode before focusing the widget.
    (model as dynamic)?.toggleSuggestionFocus();
    _getWidget().show();
  }

  /// 1:1: `acceptSelectedSuggestion(keepAlternativeSuggestions,
  /// alternativeOverwriteConfig)` — the widget/model pipeline is delegated;
  /// the source reads the current selection and calls `_insertSuggestion`.
  void acceptSelectedSuggestion(
      bool keepAlternativeSuggestions, bool alternativeOverwriteConfig) {
    final Object? item = _getWidget().selectedItem;
    if (item == null) {
      return;
    }
    // 1:1: `this._insertSuggestion(item, flags)` — kept behind the seam.
    _insertSuggestionForReplay(item,
        InsertFlags.None |
            (keepAlternativeSuggestions
                ? InsertFlags.KeepAlternativeSuggestions
                : 0) |
            (alternativeOverwriteConfig
                ? InsertFlags.AlternativeOverwriteConfig
                : 0));
  }

  /// Replay hook for the (unported) insert pipeline.
  void Function(Object item, int flags)? insertSuggestionHook;

  void _insertSuggestionForReplay(Object item, int flags) {
    final void Function(Object, int)? hook = insertSuggestionHook;
    if (hook == null) {
      throw StateError(
          'insertSuggestion hook must be configured for replay');
    }
    hook(item, flags);
  }

  /// 1:1: `getOverwriteInfo(item, toggleMode)`.
  ({int overwriteBefore, int overwriteAfter}) getOverwriteInfo(
      ISuggestItemForOverwrite item, bool toggleMode) {
    if (!((editor as dynamic).hasModel() as bool)) {
      throw StateError('assertType(this.editor.hasModel())');
    }

    final bool insertModeReplace =
        (editor as dynamic).getOption(EditorOption.suggest).insertMode ==
            'replace';
    final int editorColumn =
        ((editor as dynamic).getPosition() as IPosition).column;
    final LineSuffix? suffix = _lineSuffix.value;
    final int suffixDelta = suffix == null
        ? 0
        : suffix.delta((editor as dynamic).getPosition() as IPosition);

    return computeOverwriteInfo(
      item: item,
      toggleMode: toggleMode,
      insertModeReplace: insertModeReplace,
      editorColumn: editorColumn,
      suffixDelta: suffixDelta,
    );
  }

  /// 1:1: `_alertCompletionItem(item)`'s decision (the `alert(...)` call is a
  /// host concern; the port returns the message or null).
  String? alertMessageFor(Object item) {
    final Object? edits = (item as dynamic).completion.additionalTextEdits;
    if (edits is List && isNonEmptyArray(edits)) {
      return additionalEditsAlertMessage(
          (item as dynamic).textLabel as String, edits.length);
    }
    return null;
  }
}

/// 1:1: `preselector` priority ordering helper used by `_selectors`.
List<Object> selectorsOrderedByPriorityDesc(
        List<Object> selectors, int Function(Object) prioritySelector) =>
    List<Object>.of(selectors)
      ..sort((Object a, Object b) => prioritySelector(b) - prioritySelector(a));

/// Reports an unexpected error through the port's central handler.
void reportUnexpectedError(Object error) => onUnexpectedError(error);
