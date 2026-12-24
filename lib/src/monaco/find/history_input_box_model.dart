// History input-box model — standalone port of the history behaviour used by
// VS Code's find / replace inputs.
//
// Upstream sources (checkout HEAD `bfbf12b35b9`, VS Code 1.148.0):
//   * `src/vs/base/common/history.ts` — `IHistory<T>`, `HistoryNavigator<T>`
//     (limit reduction, delete-then-add dedupe / move-to-front, navigation).
//   * `src/vs/base/common/navigator.ts` — `ArrayNavigator` (the position rules
//     behind `current` / `next` / `previous` / `first` / `last`).
//   * `src/vs/base/browser/ui/inputbox/inputBox.ts:688-868` — `HistoryInputBox`
//     (`HistoryNavigator(history, 100)`, `addToHistory(always?)`,
//     `prependHistory`, `getHistory`, `isAtFirstInHistory`,
//     `isAtLastInHistory`, `isNowhereInHistory`, `showNextValue`,
//     `showPreviousValue`, `clearHistory`, and the placeholder
//     ` or ⇅ for history` / ` (⇅ for history)` hint suffixes).
//   * `src/vs/base/browser/ui/inputbox/inputBox.ts:440-469` — `InputBox`
//     validation (`validate()`, `isInputValid()`), fed by
//     `src/vs/base/browser/ui/findinput/findInput.ts:112-127`.
//   * `src/vs/editor/contrib/find/browser/findWidgetSearchHistory.ts` —
//     `FindWidgetSearchHistory` (`FIND_HISTORY_KEY = 'workbench.find.history'`).
//   * `src/vs/editor/contrib/find/browser/replaceWidgetHistory.ts` —
//     `ReplaceWidgetHistory` (`FIND_HISTORY_KEY = 'workbench.replace.history'`).
//   * `src/vs/editor/contrib/find/browser/findWidget.ts:444-455,893-930,988-1016`
//     — history update on search state change, regex validation closure and
//     the `history.showPrevious` / `history.showNext` keybindings.
//   * `src/vs/base/test/common/history.test.ts` — upstream navigator tests.
//
// The prompt's `platform/quickinput/browser/historyInputBox.ts` +
// `historyInputBox.css` do not exist at the pinned upstream revision (nor in
// any git object of the checkout). At `bfbf12b35b9` `HistoryInputBox` lives in
// `base/browser/ui/inputbox/inputBox.ts`, the only history CSS is
// `base/browser/ui/inputbox/inputBox.css`, and there is no dropdown list UI in
// upstream: history is recalled with Up/Down through the
// `history.showPrevious` / `history.showNext` keybindings and a placeholder
// hint. The dropdown list itself is therefore a port-only Flutter presentation
// over this upstream-derived model; see `editor_view/history_input_box.dart`.
//
// Upstream find/replace history persists a plain JSON array of strings
// (`JSON.stringify(elements)`) under the workspace storage key above. There
// are no timestamps or serialized entry objects in this history (those belong
// to the unrelated browser-navigation history in
// `platform/browserView/common/browserHistory.ts`).
import 'dart:convert';

/// `HistoryInputBox` hard-codes `new HistoryNavigator(options.history, 100)`
/// (`inputBox.ts:710`); the find/replace inputs use that default.
const int historyInputDefaultMaxEntries = 100;

/// Upstream `HistoryNavigator` constructor default limit (`history.ts:29`).
const int historyNavigatorDefaultLimit = 10;

/// `NLS_PLACEHOLDER_HISTORY_HINT_SUFFIX_NO_PARENS` (`inputBox.ts:700-703`).
///
/// Appended when the placeholder already ends in `)`; the `\u21C5` character is
/// the up/down arrow glyph.
const String historyHintSuffixNoParens = ' or \u21C5 for history';

/// `NLS_PLACEHOLDER_HISTORY_HINT_SUFFIX_IN_PARENS` (`inputBox.ts:704-707`).
const String historyHintSuffixInParens = ' (\u21C5 for history)';

/// Port of `showHistoryHint` placeholder suffixing in `HistoryInputBox`
/// (`inputBox.ts:713-721,739-756`).
///
/// The upstream code appends the suffix only when the hint is enabled, the
/// history is non-empty and the placeholder does not already carry it; a
/// placeholder ending in `)` gets the " or ⇅ for history" form, every other
/// placeholder gets " (⇅ for history)". Callers pass
/// `showHistoryHint: showHistoryHint() && history.isNotEmpty && focused` to
/// mirror the upstream add-on-focus / remove-on-blur lifecycle.
String historyPlaceholderWithHint(
  String placeholder, {
  required bool showHistoryHint,
}) {
  if (!showHistoryHint) return placeholder;
  if (placeholder.endsWith(historyHintSuffixNoParens) ||
      placeholder.endsWith(historyHintSuffixInParens)) {
    return placeholder;
  }
  return placeholder +
      (placeholder.endsWith(')')
          ? historyHintSuffixNoParens
          : historyHintSuffixInParens);
}

/// The `validation` closure the find widget builds for its input
/// (`findWidget.ts:1004-1013`):
///
/// ```ts
/// validation: (value: string): InputBoxMessage | null => {
///     if (value.length === 0 || !this._findInput.getRegex()) {
///         return null;
///     }
///     try {
///         // use `g` and `u` which are also used by the TextModel search
///         new RegExp(value, 'gu');
///         return null;
///     } catch (e) {
///         return { content: e.message };
///     }
/// }
/// ```
///
/// Dart's `RegExp` has no `g` flag; `unicode: true` mirrors the `u` flag. The
/// returned message is the Dart regex engine's `FormatException.message`
/// (upstream returns the JS engine's `e.message`; the engines' wording differs,
/// the presence/absence of the error is the upstream contract).
String? validateFindRegex(String value, {required bool isRegex}) {
  if (value.isEmpty || !isRegex) return null;
  try {
    RegExp(value, unicode: true);
    return null;
  } on FormatException catch (e) {
    return e.message;
  }
}

/// The find widget's closure reads `this._findInput.getRegex()` at validation
/// time, so the regex toggle is a getter here rather than a captured bool.
String? Function(String value) findRegexValidator(bool Function() isRegex) =>
    (String value) => validateFindRegex(value, isRegex: isRegex());

/// Minimal workspace-scoped stand-in for `IStorageService` (`get(key)` /
/// `store(key, value)`); upstream `FindWidgetSearchHistory` only reads and
/// writes one string key in `StorageScope.WORKSPACE`.
abstract class HistoryStorage {
  String? get(String key);

  void store(String key, String value);
}

/// In-memory [HistoryStorage] for hosts/tests that do not have a platform
/// storage backend (standalone editors have no `IStorageService`).
class InMemoryHistoryStorage implements HistoryStorage {
  final Map<String, String> _values = <String, String>{};

  @override
  String? get(String key) => _values[key];

  @override
  void store(String key, String value) {
    _values[key] = value;
  }

  /// Read-only view of every stored key (test/debug helper).
  Map<String, String> get values => Map<String, String>.unmodifiable(_values);

  void remove(String key) {
    _values.remove(key);
  }

  void clear() {
    _values.clear();
  }
}

/// Dart rendering of upstream `IHistory<string>` (`base/common/history.ts:13-21`)
/// including the optional `onDidChange` event (`history.ts:17`) as a listener
/// list. `HistoryNavigator` subscribes to it when the history reports changes.
abstract class StringHistory {
  final List<void Function(List<String> elements)> _changeListeners =
      <void Function(List<String> elements)>[];

  /// Subscribe to the upstream `onDidChange?: Event<string[]>`.
  void addListener(void Function(List<String> elements) listener) {
    _changeListeners.add(listener);
  }

  void removeListener(void Function(List<String> elements) listener) {
    _changeListeners.remove(listener);
  }

  /// Fire the upstream event with the serialized elements array.
  void fireDidChange(List<String> elements) {
    final List<void Function(List<String> elements)> listeners =
        List<void Function(List<String> elements)>.of(_changeListeners);
    for (final void Function(List<String> elements) listener in listeners) {
      listener(elements);
    }
  }

  /// `IHistory.add(t): this`.
  StringHistory add(String t);

  /// `IHistory.delete(t): boolean`.
  bool delete(String t);

  /// `IHistory.has(t): boolean`.
  bool has(String t);

  /// `IHistory.clear(): void`.
  void clear();

  /// `IHistory.forEach(callbackfn)`: visit values in insertion order.
  void forEach(void Function(String value) callback);

  /// `IHistory.replace?(t: T[]): void` — replaces the whole history.
  void replace(List<String> t);

  /// Ordered values (oldest → newest). For workspace histories this reloads
  /// from storage first, like `forEach` does upstream.
  List<String> toList();
}

/// Port of the plain `new Set<string>()` history passed to `HistoryInputBox`
/// when `editor.find.history` is not `'workspace'`
/// (`history: ... ? workspaceHistory : new Set([])` — `findWidget.ts:1016`).
///
/// A JS `Set` has no `onDidChange`; this Dart stand-in fires change listeners
/// (the navigator only rebuilds its position array, which is equivalent) so
/// host code can observe in-memory history too.
class SetStringHistory extends StringHistory {
  SetStringHistory([Iterable<String> initial = const <String>[]])
    : _values = <String>{...initial};

  Set<String> _values;

  List<String> _elements() => _values.toList();

  @override
  StringHistory add(String t) {
    _values.add(t);
    fireDidChange(_elements());
    return this;
  }

  @override
  bool delete(String t) {
    final bool result = _values.remove(t);
    fireDidChange(_elements());
    return result;
  }

  @override
  bool has(String t) => _values.contains(t);

  @override
  void clear() {
    _values.clear();
    fireDidChange(_elements());
  }

  @override
  void forEach(void Function(String value) callback) {
    for (final String value in _values.toList()) {
      callback(value);
    }
  }

  @override
  void replace(List<String> t) {
    _values = <String>{...t};
    fireDidChange(_elements());
  }

  @override
  List<String> toList() => _elements();
}

/// Shared implementation of `FindWidgetSearchHistory` /
/// `ReplaceWidgetHistory` (`editor/contrib/find/browser/*WidgetHistory.ts`).
///
/// Both upstream classes are identical apart from their storage key. The
/// behaviours ported 1:1 are:
///   * `load()` in the constructor: `storage.get(key, WORKSPACE)`, `JSON.parse`
///     inside a try/catch, invalid data ignored (`new Set(result || [])`);
///   * `save()`: serialize the Set's insertion order with `JSON.stringify`,
///     `storage.store(key, raw, WORKSPACE, USER)`, then fire `onDidChange`
///     with the elements array;
///   * every mutator (`add`, `delete` — even for a missing value —, `clear`,
///     `replace`) calls `save()`;
///   * `forEach` re-reads storage first ("fetch latest from storage"), so a
///     shared workspace history sees updates made by other editors;
///   * `has` is answered from the in-memory set (no reload), like upstream.
///
/// Deviation: non-array / non-string JSON payloads are treated as empty
/// instead of feeding arbitrary values into a JS `Set`.
abstract class WorkspaceStringHistory extends StringHistory {
  WorkspaceStringHistory(this._storage, this.historyKey) {
    load();
  }

  final HistoryStorage _storage;

  /// The upstream `FIND_HISTORY_KEY` static (workspace storage key).
  final String historyKey;

  Set<String> _values = <String>{};

  /// `load()` — refresh from storage; invalid JSON leaves an empty history.
  void load() {
    List<dynamic>? result;
    final String? raw = _storage.get(historyKey);
    if (raw != null) {
      try {
        final Object? decoded = jsonDecode(raw);
        if (decoded is List) result = decoded;
      } on FormatException {
        // Invalid data — upstream ignores it and falls back to the empty set.
      }
    }
    _values = <String>{
      if (result != null)
        for (final Object? element in result)
          if (element is String) element,
    };
  }

  /// `save()` — write `JSON.stringify(elements)` and fire `onDidChange`.
  ///
  /// Upstream returns a Promise whose executor runs this synchronously; the
  /// Dart port therefore stores and fires synchronously.
  void save() {
    final List<String> elements = _values.toList();
    _storage.store(historyKey, jsonEncode(elements));
    fireDidChange(elements);
  }

  @override
  StringHistory add(String t) {
    _values.add(t);
    save();
    return this;
  }

  @override
  bool delete(String t) {
    final bool result = _values.remove(t);
    save();
    return result;
  }

  @override
  bool has(String t) => _values.contains(t);

  @override
  void clear() {
    _values.clear();
    save();
  }

  @override
  void forEach(void Function(String value) callback) {
    load();
    for (final String value in _values.toList()) {
      callback(value);
    }
  }

  @override
  void replace(List<String> t) {
    _values = <String>{...t};
    save();
  }

  @override
  List<String> toList() {
    load();
    return _values.toList();
  }
}

/// 1:1: `FindWidgetSearchHistory` (`findWidgetSearchHistory.ts`).
///
/// Storage key: `workbench.find.history`. `getOrCreate` returns the process
/// singleton shared by all find widgets, like the upstream static `_instance`.
class FindWidgetSearchHistory extends WorkspaceStringHistory {
  /// `FindWidgetSearchHistory.FIND_HISTORY_KEY`.
  static const String findHistoryKey = 'workbench.find.history';

  FindWidgetSearchHistory(HistoryStorage storage)
    : super(storage, findHistoryKey);

  static FindWidgetSearchHistory? _instance;

  /// `FindWidgetSearchHistory.getOrCreate(storageService)`.
  static FindWidgetSearchHistory getOrCreate(HistoryStorage storage) =>
      _instance ??= FindWidgetSearchHistory(storage);

  /// Test-only reset of the process singleton (upstream has no reset hook;
  /// its process-wide instance is simply reset between test runs).
  static void resetInstanceForTesting() {
    _instance = null;
  }
}

/// 1:1: `ReplaceWidgetHistory` (`replaceWidgetHistory.ts`).
///
/// Storage key: `workbench.replace.history`. Note upstream keeps the *same*
/// constant name `FIND_HISTORY_KEY` on this class; it is mirrored here as
/// [findHistoryKey].
class ReplaceWidgetHistory extends WorkspaceStringHistory {
  /// `ReplaceWidgetHistory.FIND_HISTORY_KEY`.
  static const String findHistoryKey = 'workbench.replace.history';

  ReplaceWidgetHistory(HistoryStorage storage) : super(storage, findHistoryKey);

  static ReplaceWidgetHistory? _instance;

  /// `ReplaceWidgetHistory.getOrCreate(storageService)`.
  static ReplaceWidgetHistory getOrCreate(HistoryStorage storage) =>
      _instance ??= ReplaceWidgetHistory(storage);

  /// Test-only reset of the process singleton.
  static void resetInstanceForTesting() {
    _instance = null;
  }
}

/// Port of `ArrayNavigator<string>` (`base/common/navigator.ts:22-61`), the
/// position carrier inside `HistoryNavigator`.
class _ArrayNavigator {
  _ArrayNavigator(this.items, {this.start = 0, int? end, int? index})
    : end = end ?? items.length,
      index = index ?? start - 1;

  final List<String> items;
  final int start;
  final int end;
  int index;

  String? current() {
    if (index == start - 1 || index == end) return null;
    return items[index];
  }

  String? next() {
    index = index + 1 < end ? index + 1 : end;
    return current();
  }

  String? previous() {
    index = index - 1 > start - 1 ? index - 1 : start - 1;
    return current();
  }

  String? first() {
    index = start;
    return current();
  }

  String? last() {
    index = end - 1;
    return current();
  }
}

/// 1:1: `HistoryNavigator<string>` (`base/common/history.ts:23-133`).
///
/// The navigator reads its elements through [StringHistory.forEach] on every
/// access (as upstream does), starts at "nowhere" (just past the last element),
/// dedupes by deleting then appending in [add], and reduces the underlying
/// history to the last [limit] entries whenever it changes.
class HistoryNavigator {
  HistoryNavigator({
    StringHistory? history,
    this.limit = historyNavigatorDefaultLimit,
  }) : _history = history ?? SetStringHistory() {
    _onChange();
    _history.addListener(_handleHistoryDidChange);
  }

  final StringHistory _history;

  /// The history is reduced to this many newest entries on every change.
  final int limit;

  late _ArrayNavigator _navigator;

  bool _disposed = false;

  void _handleHistoryDidChange(List<String> elements) {
    if (_disposed) return;
    _onChange();
  }

  /// `getHistory(): T[]`.
  List<String> getHistory() => _elements;

  /// `add(t)`: delete first so an existing value moves to the end (most
  /// recent), then append and reset the navigator (upstream `_onChange`).
  void add(String t) {
    _history.delete(t);
    _history.add(t);
    _onChange();
  }

  /// `next(): T | null` — stepping past the last element returns null and
  /// parks the navigator "nowhere".
  String? next() => _navigator.next();

  /// `previous(): T | null` — returns null (and stays put) on the first
  /// element instead of wrapping.
  String? previous() {
    if (_currentPosition() != 0) {
      return _navigator.previous();
    }
    return null;
  }

  String? current() => _navigator.current();

  String? first() => _navigator.first();

  String? last() => _navigator.last();

  bool isFirst() => _currentPosition() == 0;

  bool isLast() => _currentPosition() >= _elements.length - 1;

  bool isNowhere() => _navigator.current() == null;

  bool has(String t) => _history.has(t);

  void clear() {
    _history.clear();
    _onChange();
  }

  /// Port-only helper for the dropdown presentation: put the navigator on
  /// [value] so the following `showPreviousValue` / `showNextValue` continue
  /// from that entry instead of from the end. Upstream has no dropdown; the
  /// helper only moves the `ArrayNavigator` index.
  void positionAt(String value) {
    final List<String> elements = _elements;
    final int index = elements.indexOf(value);
    if (index < 0) return;
    _navigator = _ArrayNavigator(
      elements,
      start: 0,
      end: elements.length,
      index: index,
    );
  }

  /// Release the change listener (`HistoryInputBox` registers its navigator as
  /// a disposable upstream).
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _history.removeListener(_handleHistoryDidChange);
  }

  void _onChange() {
    if (_disposed) return;
    _reduceToLimit();
    final List<String> elements = _elements;
    // `new ArrayNavigator(elements, 0, elements.length, elements.length)`:
    // the initial index equals `end`, i.e. the navigator starts "nowhere".
    _navigator = _ArrayNavigator(
      elements,
      start: 0,
      end: elements.length,
      index: elements.length,
    );
  }

  void _reduceToLimit() {
    final List<String> data = _elements;
    if (data.length > limit) {
      final List<String> replaceValue = data.sublist(data.length - limit);
      _history.replace(replaceValue);
    }
  }

  int _currentPosition() {
    final String? currentElement = _navigator.current();
    // Upstream `if (!currentElement) return -1`: empty string counts as
    // "nowhere" because the JS check is truthiness-based.
    if (currentElement == null || currentElement.isEmpty) {
      return -1;
    }
    return _elements.indexOf(currentElement);
  }

  List<String> get _elements {
    final List<String> elements = <String>[];
    _history.forEach(elements.add);
    return elements;
  }
}

/// Port of `HistoryInputBox`'s history state (`inputBox.ts:688-868`) without
/// any Flutter/DOM dependency.
///
/// Keeps the upstream public surface in Dart spelling:
/// `value`, `addToHistory({always})`, `prependHistory`, `getHistory`,
/// `isAtFirstInHistory`, `isAtLastInHistory`, `isNowhereInHistory`,
/// `showNextValue`, `showPreviousValue`, `clearHistory`, plus validation
/// (`validate`, `isInputValid`) and the placeholder hint helper above.
class HistoryInputBoxModel {
  HistoryInputBoxModel({
    StringHistory? history,
    this.maxHistoryEntries = historyInputDefaultMaxEntries,
    String initialValue = '',
    this.validator,
  }) : _history = history ?? SetStringHistory(),
       value = initialValue {
    _navigator = HistoryNavigator(history: _history, limit: maxHistoryEntries);
  }

  final StringHistory _history;

  /// `HistoryNavigator(history, 100)` in `HistoryInputBox`.
  final int maxHistoryEntries;

  late HistoryNavigator _navigator;

  /// The input text (`InputBox.value`). The standalone widget owns a
  /// `TextEditingController` and keeps this in sync.
  String value;

  /// The validation closure (`IInputValidator`); see [validate] /
  /// [validationMessage] / [isInputValid]. Hosts update it when the regex
  /// toggle changes, mirroring `findInput.validate()`.
  String? Function(String value)? validator;

  /// The underlying navigator (for callers that need `current` / `has`).
  HistoryNavigator get navigator => _navigator;

  /// The history store this box is wired to (`options.history`).
  StringHistory get history => _history;

  /// `addToHistory(always?: boolean)` (`inputBox.ts:768-772`):
  ///
  /// ```ts
  /// if (this.value && (always || this.value !== this.getCurrentValue())) {
  ///     this.history.add(this.value);
  /// }
  /// ```
  void addToHistory({bool always = false}) {
    if (value.isNotEmpty && (always || value != _getCurrentValue())) {
      _navigator.add(value);
    }
  }

  /// `prependHistory(restoredHistory: string[])` (`inputBox.ts:774-787`):
  /// restored entries are added first, then the current entries — both through
  /// `history.add` so the result is deduped / limit-reduced.
  void prependHistory(List<String> restoredHistory) {
    final List<String> newHistory = getHistory();
    clearHistory();
    for (final String item in restoredHistory) {
      _navigator.add(item);
    }
    for (final String item in newHistory) {
      _navigator.add(item);
    }
  }

  /// `getHistory(): string[]` — oldest → newest, reflecting the latest
  /// workspace storage contents for storage-backed histories.
  List<String> getHistory() => _navigator.getHistory();

  /// The history in dropdown display order: newest first. Port-only
  /// presentation helper (upstream has no dropdown).
  List<String> get recentFirstHistory => getHistory().reversed.toList();

  bool isAtFirstInHistory() => _navigator.isFirst();

  bool isAtLastInHistory() => _navigator.isLast();

  bool isNowhereInHistory() => _navigator.isNowhere();

  /// `showNextValue()` (`inputBox.ts:793-803`): save the current text if it is
  /// not in history, advance, skip an identical value once, and clear the
  /// input when stepping past the most recent entry.
  void showNextValue() {
    if (!_navigator.has(value)) {
      addToHistory();
    }
    String? next = _getNextValue();
    if (next != null && next.isNotEmpty) {
      next = next == value ? _getNextValue() : next;
    }
    value = next ?? '';
  }

  /// `showPreviousValue()` (`inputBox.ts:805-821`): save the current text if
  /// it is not in history, step back (falling back to `first()`), skip an
  /// identical value once; when there is no previous value the input is left
  /// untouched.
  void showPreviousValue() {
    if (!_navigator.has(value)) {
      addToHistory();
    }
    String? previous = _getPreviousValue();
    if (previous != null && previous.isNotEmpty) {
      previous = previous == value ? _getPreviousValue() : previous;
    }
    if (previous != null && previous.isNotEmpty) {
      value = previous;
    }
  }

  void clearHistory() {
    _navigator.clear();
  }

  /// Port-only dropdown selection: set [value] and park the navigator on that
  /// entry so subsequent Up/Down history navigation continues from it.
  /// Does not reorder the history (upstream only moves entries via
  /// `HistoryNavigator.add`).
  void selectHistoryEntry(String entry) {
    value = entry;
    _navigator.positionAt(entry);
  }

  /// `InputBox.validate()` — returns the validator's message, if any.
  String? validate() => validator?.call(value);

  /// The current validation message (`InputBoxMessage.content`).
  String? get validationMessage => validate();

  /// `InputBox.isInputValid()` (`inputBox.ts:451-453`): upstream returns
  /// `!!this.validation && !this.validation(this.value)` — with no validator
  /// configured it is `false`.
  bool get isInputValid => validator != null && validator!(value) == null;

  void dispose() {
    _navigator.dispose();
  }

  String? _getCurrentValue() {
    String? currentValue = _navigator.current();
    if (currentValue == null || currentValue.isEmpty) {
      currentValue = _navigator.last();
      // Move to "nowhere" (just past the last element) without losing the
      // value, matching upstream `getCurrentValue`.
      _navigator.next();
    }
    return currentValue;
  }

  String? _getPreviousValue() {
    final String? previous = _navigator.previous();
    if (previous != null && previous.isNotEmpty) return previous;
    // Upstream `this.history.previous() || this.history.first()`.
    return _navigator.first();
  }

  String? _getNextValue() => _navigator.next();
}
