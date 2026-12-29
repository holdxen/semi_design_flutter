// Typed editor options for the Flutter Monaco port.
//
// One immutable value object owned by the controller; the widget/view layers
// read it but never keep their own copies. The initial batch covers the
// options the existing read-only viewer and the M1–M2 editing core need.
// Further batches add fields as their features land (see
// docs/monaco_editor_api.md §5); unsupported Monaco options are intentionally
// absent rather than silently ignored.

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;

import 'options_registry.dart';
import '../language/color.dart' show MonacoDefaultColorDecorators;
import '../language/tokenization/line_limit.dart'
    show kDefaultMaxTokenizationLineLength;
import '../textbuffer/word_character_classifier.dart' show usualWordSeparators;

/// Monaco's platform-dependent default font size (macOS 12, others 14).
double _defaultFontSize() =>
    defaultTargetPlatform == TargetPlatform.macOS ? 12 : 14;

/// Monaco's default font family string for the current platform.
String _defaultFontFamily() {
  switch (defaultTargetPlatform) {
    case TargetPlatform.macOS:
      return "Menlo, Monaco, 'Courier New', monospace";
    case TargetPlatform.windows:
      return "Consolas, 'Courier New', monospace";
    case TargetPlatform.linux:
    case TargetPlatform.android:
    case TargetPlatform.iOS:
    case TargetPlatform.fuchsia:
      return "'Droid Sans Mono', monospace";
  }
}

/// 1:1: `EDITOR_FONT_DEFAULTS.fontFamily` (`fontInfo.ts:222-236`) for the
/// host platform: the CSS font-family list Monaco uses as its default and as
/// the fallback appended after a configured family (e.g. inlay-hint label CSS).
String monacoDefaultFontFamily() => _defaultFontFamily();

/// How long lines are wrapped. Mirrors `editor.wordWrap`.
enum MonacoWordWrap { off, on, wordWrapColumn, bounded }

/// Mirrors `editor.wrappingIndent`.
enum MonacoWrappingIndent { none, same, indent, deepIndent }

/// Mirrors `editor.multiCursorPaste`.
enum MonacoMultiCursorPaste { spread, full }

enum MonacoAutoClosingBehavior {
  languageDefined,
  always,
  never,
  beforeWhitespace,
}

enum MonacoAutoClosingOvertype { auto, always, never }

enum MonacoAutoSurround { languageDefined, quotes, brackets, never }

/// Mirrors `editor.autoIndent` (`EditorAutoIndentStrategy` in
/// `editorOptions.ts:42-48`: None 0, Keep 1, Brackets 2, Advanced 3, Full 4).
///
/// The numeric ladder is load-bearing: consumers compare
/// `autoIndent.index >= MonacoAutoIndent.advanced.index` for onEnterRules and
/// `>= brackets` for bracket rules (`onEnter.ts:54,82,95`), and `< full` for
/// `getGoodIndentForLine` / `getInheritIndentForLine` (`autoIndent.ts:82,227`)
/// and `MoveLinesCommand.shouldAutoIndent` (`moveLinesCommand.ts:368`).
///
/// Default: the port follows the captured Monaco standalone value
/// (`docs/monaco_parity/reference/defaults.json` → 3, i.e. `advanced`),
/// whereas VS Code desktop registers `autoIndent` with default `'full'`
/// (`editorOptions.ts:6272-6274`, `EditorAutoIndentStrategy.Full`). This is a
/// recorded difference (options_registry.dart `autoIndent` note); do not
/// change the default without updating the reference snapshot tests.
enum MonacoAutoIndent { none, keep, brackets, advanced, full }

/// Mirrors `editor.renderWhitespace`.
enum MonacoRenderWhitespace { none, boundary, selection, trailing, all }

/// Mirrors `editor.acceptSuggestionOnEnter`.
enum MonacoAcceptSuggestionOnEnter { on, smart, off }

/// Value of one `editor.quickSuggestions` category
/// (`QuickSuggestionsValue` in `editorOptions.ts`).
///
/// * [on] — quick suggestions show inside the suggest widget;
/// * [inline] — quick suggestions show as ghost text;
/// * [off] — quick suggestions are disabled;
/// * [offWhenInlineCompletions] — disabled while an inline completion is
///   showing (the widget waits for the inline provider to resolve first).
enum MonacoQuickSuggestionsValue { on, inline, off, offWhenInlineCompletions }

/// The token category a quick suggestion is evaluated against
/// (`StandardTokenType.Comment` / `String` / everything else in
/// `QuickSuggestionsOptions.valueFor`).
enum MonacoQuickSuggestionsTokenType { other, comments, strings }

/// `editor.quickSuggestions` (`InternalQuickSuggestionsOptions` in
/// `editorOptions.ts`).
///
/// Upstream defaults are `{other: 'offWhenInlineCompletions', comments: 'off',
/// strings: 'off'}`; the boolean and string shorthands collapse every
/// category to the same value (`EditorQuickSuggestions.validate`).
class MonacoQuickSuggestionsOptions {
  const MonacoQuickSuggestionsOptions({
    this.other = MonacoQuickSuggestionsValue.offWhenInlineCompletions,
    this.comments = MonacoQuickSuggestionsValue.off,
    this.strings = MonacoQuickSuggestionsValue.off,
  });

  /// Upstream `EditorQuickSuggestions.defaultValue`.
  static const MonacoQuickSuggestionsOptions defaults =
      MonacoQuickSuggestionsOptions();

  final MonacoQuickSuggestionsValue other;
  final MonacoQuickSuggestionsValue comments;
  final MonacoQuickSuggestionsValue strings;

  /// `QuickSuggestionsOptions.isAllOff`.
  bool get isAllOff =>
      other == MonacoQuickSuggestionsValue.off &&
      comments == MonacoQuickSuggestionsValue.off &&
      strings == MonacoQuickSuggestionsValue.off;

  /// `QuickSuggestionsOptions.isAllOn`.
  bool get isAllOn =>
      other == MonacoQuickSuggestionsValue.on &&
      comments == MonacoQuickSuggestionsValue.on &&
      strings == MonacoQuickSuggestionsValue.on;

  /// `QuickSuggestionsOptions.valueFor`.
  MonacoQuickSuggestionsValue valueFor(
    MonacoQuickSuggestionsTokenType tokenType,
  ) {
    switch (tokenType) {
      case MonacoQuickSuggestionsTokenType.comments:
        return comments;
      case MonacoQuickSuggestionsTokenType.strings:
        return strings;
      case MonacoQuickSuggestionsTokenType.other:
        return other;
    }
  }

  /// The `other` category, exposed under a name that does not collide with
  /// the `operator ==` parameter.
  MonacoQuickSuggestionsValue get _otherValue => other;

  /// The `optionValue('quickSuggestions')` object form.
  Map<String, Object?> toJsonValue() => <String, Object?>{
    'other': other.name,
    'comments': comments.name,
    'strings': strings.name,
  };

  /// `EditorQuickSuggestions.validate`: a boolean enables/disables every
  /// category, a string shorthand applies one value to all of them, and an
  /// invalid value falls back to the upstream defaults.
  static MonacoQuickSuggestionsOptions fromValue(Object? value) {
    if (value is bool) {
      final MonacoQuickSuggestionsValue all = value
          ? MonacoQuickSuggestionsValue.on
          : MonacoQuickSuggestionsValue.off;
      return MonacoQuickSuggestionsOptions(
        other: all,
        comments: all,
        strings: all,
      );
    }
    if (value is MonacoQuickSuggestionsValue) {
      return MonacoQuickSuggestionsOptions(
        other: value,
        comments: value,
        strings: value,
      );
    }
    if (value is String) {
      final MonacoQuickSuggestionsValue parsed = _valueFromName(value);
      return MonacoQuickSuggestionsOptions(
        other: parsed,
        comments: parsed,
        strings: parsed,
      );
    }
    if (value is MonacoQuickSuggestionsOptions) return value;
    if (value is Map) {
      return MonacoQuickSuggestionsOptions(
        other: _categoryValue(value['other'], defaults.other),
        comments: _categoryValue(value['comments'], defaults.comments),
        strings: _categoryValue(value['strings'], defaults.strings),
      );
    }
    return defaults;
  }

  static MonacoQuickSuggestionsValue _categoryValue(
    Object? value,
    MonacoQuickSuggestionsValue fallback,
  ) {
    if (value is bool) {
      return value
          ? MonacoQuickSuggestionsValue.on
          : MonacoQuickSuggestionsValue.off;
    }
    if (value is MonacoQuickSuggestionsValue) return value;
    if (value is String) {
      for (final MonacoQuickSuggestionsValue option
          in MonacoQuickSuggestionsValue.values) {
        if (option.name == value) return option;
      }
    }
    return fallback;
  }

  static MonacoQuickSuggestionsValue _valueFromName(String value) {
    for (final MonacoQuickSuggestionsValue option
        in MonacoQuickSuggestionsValue.values) {
      if (option.name == value) return option;
    }
    return defaults.other;
  }

  MonacoQuickSuggestionsOptions copyWith({
    MonacoQuickSuggestionsValue? other,
    MonacoQuickSuggestionsValue? comments,
    MonacoQuickSuggestionsValue? strings,
  }) => MonacoQuickSuggestionsOptions(
    other: other ?? this.other,
    comments: comments ?? this.comments,
    strings: strings ?? this.strings,
  );

  @override
  bool operator ==(Object other) =>
      other is MonacoQuickSuggestionsOptions &&
      other.other == _otherValue &&
      other.comments == comments &&
      other.strings == strings;

  @override
  int get hashCode => Object.hash(other, comments, strings);
}

/// `editor.suggestSelection` (`NoMemory` / `LRUMemory` / `PrefixMemory` in
/// `contrib/suggest/browser/suggestMemory.ts`).
enum MonacoSuggestSelection { first, recentlyUsed, recentlyUsedByPrefix }

/// `editor.suggest.insertMode` (`editorOptions.ts` `ISuggestOptions.insertMode`).
///
/// `replace` extends the accepted edit to the *replace* end of the item
/// (`getOverwriteInfo` uses `item.editReplaceEnd`), `insert` stops at the
/// *insert* end (`item.editInsertEnd`, i.e. the cursor). Items that carry a
/// single (legacy) range have identical ends, so the option only matters for
/// providers that supply `{insert, replace}` ranges — upstream documents the
/// same caveat ("this depends on extensions opting into this feature").
enum MonacoSuggestInsertMode { insert, replace }

/// `editor.tabCompletion`. Only `on` is wired: upstream's `onlySnippets`
/// completion is a workbench contribution
/// (`workbench/contrib/snippets/browser/tabCompletion.ts`), not editor core.
enum MonacoTabCompletion { off, on, onlySnippets }

/// `editor.snippetSuggestions`.
enum MonacoSnippetSuggestions { top, bottom, inline, none }

/// `editor.suggest.selectionMode`: whether an automatically triggered suggest
/// list has a focused row.
enum MonacoSuggestSelectionMode {
  always,
  never,
  whenTriggerCharacter,
  whenQuickSuggestion,
}

/// `editor.wordBasedSuggestions` (`editorConfigurationSchema.ts`; the schema
/// default is `offWithInlineSuggestions`).
enum MonacoWordBasedSuggestions {
  off,
  offWithInlineSuggestions,
  currentDocument,
  matchingDocuments,
  allDocuments,
}

/// `editor.inlineSuggest.mode`.
enum MonacoInlineSuggestMode { prefix, subword, subwordSmart }

/// `editor.inlineSuggest.showToolbar`.
enum MonacoInlineSuggestShowToolbar { always, onHover, never }

/// `editor.inlineSuggest.experimental.showOnSuggestConflict`.
enum MonacoInlineSuggestShowOnSuggestConflict {
  always,
  never,
  whenSuggestListIsIncomplete,
}

/// Mirrors `editor.multiCursorModifier`.
enum MonacoMultiCursorModifier { altKey, ctrlCmd }

/// Mirrors `editor.mouseMiddleClickAction` (upstream `EditorStringEnumOption`,
/// `editorOptions.ts:6645-6649`), whose type is `MouseMiddleClickAction =
/// 'default' | 'openLink' | 'ctrlLeftClick'` (`editorOptions.ts:7102`).
///
/// `EditorStringEnumOption.validate` (`editorOptions.ts:1432-1434`) uses
/// `stringSet(input, defaultValue, allowedValues)`: any value outside the
/// allowed set falls back to `'default'`.
enum MonacoMouseMiddleClickAction {
  defaultAction('default'),
  openLink('openLink'),
  ctrlLeftClick('ctrlLeftClick');

  const MonacoMouseMiddleClickAction(this.key);

  /// Upstream option value string.
  final String key;

  /// Upstream `EditorStringEnumOption.validate` (`editorOptions.ts:1432-1434`).
  static MonacoMouseMiddleClickAction fromValue(Object? value) {
    if (value is MonacoMouseMiddleClickAction) return value;
    if (value == 'openLink') return MonacoMouseMiddleClickAction.openLink;
    if (value == 'ctrlLeftClick') {
      return MonacoMouseMiddleClickAction.ctrlLeftClick;
    }
    return MonacoMouseMiddleClickAction.defaultAction;
  }

  /// The upstream JSON value (`'default' | 'openLink' | 'ctrlLeftClick'`).
  String get jsonValue => key;
}

/// Mirrors `editor.cursorStyle` (numeric values follow Monaco: 1..6).
enum MonacoCursorStyle {
  line(1),
  block(2),
  underline(3),
  lineThin(4),
  blockOutline(5),
  underlineThin(6);

  const MonacoCursorStyle(this.monacoValue);
  final int monacoValue;
}

/// Mirrors `editor.cursorBlinking` (numeric values follow Monaco: 0..5).
enum MonacoCursorBlinking {
  hidden(0),
  blink(1),
  smooth(2),
  phase(3),
  expand(4),
  solid(5);

  const MonacoCursorBlinking(this.monacoValue);
  final int monacoValue;
}

/// Mirrors `editor.showFoldingControls`.
enum MonacoShowFoldingControls { mouseover, always, never }

/// Mirrors `editor.foldingStrategy`.
///
/// Upstream `FoldingController._useFoldingProviders` is
/// `foldingStrategy !== 'indentation'`: `auto` prefers the registered
/// folding-range providers, `indentation` always uses `IndentRangeProvider`.
enum MonacoFoldingStrategy { auto, indentation }

/// Mirrors `editor.renderLineHighlight` (four modes).
enum MonacoRenderLineHighlight { none, gutter, line, all }

/// `editor.selectedTextMatchMode` (`editorOptions.ts:658`): how occurrences of
/// the selected text are matched for occurrence selection/highlighting.
///
/// * [findOptions] (default) — use the Find widget's `matchCase`/`wholeWord`.
/// * [caseSensitive] — match case-sensitively, ignoring the Find widget.
/// * [caseInsensitive] — match case-insensitively, ignoring the Find widget.
enum MonacoSelectedTextMatchMode {
  findOptions,
  caseSensitive,
  caseInsensitive;

  /// Upstream option value string.
  String get key => name;

  static MonacoSelectedTextMatchMode fromValue(Object? value) => switch (value) {
    final MonacoSelectedTextMatchMode mode => mode,
    'caseSensitive' => MonacoSelectedTextMatchMode.caseSensitive,
    'caseInsensitive' => MonacoSelectedTextMatchMode.caseInsensitive,
    _ => MonacoSelectedTextMatchMode.findOptions,
  };
}

/// `editor.lineNumbers` render function: upstream `LineNumbersType`'s
/// `(lineNumber: number) => string` form
/// (`editorOptions.ts:4010-4012`), passed as the `lineNumbers` option value and
/// stored in [MonacoEditorOptions.lineNumbersRenderFn] with
/// [MonacoLineNumbers.custom].
typedef LineNumberRenderFn = String Function(int lineNumber);

/// Mirrors upstream `RenderLineNumbersType` (`editor.lineNumbers`).
///
/// Upstream `editorOptions.ts` `EditorRenderLineNumbersOption.validate` maps
/// `'off' | 'on' | 'relative' | 'interval'` to numeric render types 0..3, and a
/// function value to `RenderLineNumbersType.Custom` (4) with that function as
/// the option's `renderFn` (see [MonacoEditorOptions.lineNumbersRenderFn]).
enum MonacoLineNumbers {
  /// `'off'`: line numbers are not rendered (`RenderLineNumbersType.Off`).
  off(0, 'off'),

  /// `'on'`: absolute line numbers (`RenderLineNumbersType.On`).
  on(1, 'on'),

  /// `'relative'`: distance in lines to the cursor position
  /// (`RenderLineNumbersType.Relative`).
  relative(2, 'relative'),

  /// `'interval'`: absolute line numbers every 10 lines
  /// (`RenderLineNumbersType.Interval`).
  interval(3, 'interval'),

  /// `RenderLineNumbersType.Custom`: the label comes from the option's
  /// `renderFn` (the upstream `(lineNumber: number) => string` function; Dart
  /// hosts pass it through `MonacoEditorOptions(lineNumbers: fn)`, stored in
  /// [MonacoEditorOptions.lineNumbersRenderFn]).
  custom(4, 'custom');

  const MonacoLineNumbers(this.renderType, this.key);

  /// Upstream `RenderLineNumbersType` numeric value.
  final int renderType;

  /// Upstream option value string.
  final String key;

  /// Whether the gutter renders line numbers at all
  /// (upstream `renderType !== RenderLineNumbersType.Off`).
  bool get isRendered => this != MonacoLineNumbers.off;

  /// Map the port's former boolean subset (`true` -> on, `false` -> off) onto
  /// the upstream modes.
  static MonacoLineNumbers fromBool(bool enabled) =>
      enabled ? MonacoLineNumbers.on : MonacoLineNumbers.off;

  /// Upstream `validate` semantics, tolerant of the port's legacy boolean form:
  /// enum values pass through, booleans use [fromBool], strings match
  /// [key] (anything unrecognized is `off` like upstream — `'custom'` is not
  /// an upstream schema string), a function selects [custom] (the caller
  /// stores the function itself in [MonacoEditorOptions.lineNumbersRenderFn]),
  /// and `null` keeps upstream's `'on'` default.
  static MonacoLineNumbers fromValue(Object? value) {
    if (value is MonacoLineNumbers) return value;
    if (value is LineNumberRenderFn) return MonacoLineNumbers.custom;
    if (value is bool) return fromBool(value);
    if (value is String) {
      // [MonacoLineNumbers.custom] is only reachable through a function value;
      // the schema strings are the four upstream ones (`'custom'` is not one).
      for (final MonacoLineNumbers option in MonacoLineNumbers.values) {
        if (option != MonacoLineNumbers.custom && option.key == value) {
          return option;
        }
      }
      return MonacoLineNumbers.off;
    }
    return MonacoLineNumbers.on;
  }
}


/// Mirrors `editor.renderFinalNewline` (upstream `EditorStringEnumOption`,
/// `editorOptions.ts:6750-6754`: `'on' | 'off' | 'dimmed'`, default `'on'`
/// on Windows/macOS and `'dimmed'` on Linux; the captured standalone
/// reference default is `'on'`).
///
/// Consumed by the line-number gutter (`LineNumbersOverlay.prepareRender`,
/// `lineNumbers.ts:185-194`): when the final model line is empty (the file
/// ends with a newline), `off` hides its number, `dimmed` paints it with
/// `editorLineNumber.dimmedForeground` (falling back to the line-number
/// foreground at 40% alpha, `lineNumbers.ts:219-229`).
enum MonacoRenderFinalNewline {
  on,
  off,
  dimmed;

  /// Upstream option value string.
  String get key => name;

  /// Upstream `EditorStringEnumOption.validate` (`editorOptions.ts:1432-1434`):
  /// `stringSet(input, defaultValue, allowedValues)`; any value outside the
  /// enum falls back to the default `'on'`.
  static MonacoRenderFinalNewline fromValue(Object? value) {
    if (value is MonacoRenderFinalNewline) return value;
    if (value == 'off') return MonacoRenderFinalNewline.off;
    if (value == 'dimmed') return MonacoRenderFinalNewline.dimmed;
    return MonacoRenderFinalNewline.on;
  }

  /// The upstream JSON value (`'on' | 'off' | 'dimmed'`).
  String get jsonValue => name;
}

/// Mirrors `editor.matchBrackets`.
enum MonacoMatchBrackets { always, never, near }

/// `editor.guides.bracketPairs` and `editor.guides.bracketPairsHorizontal`
/// (`IGuidesOptions`, `editorOptions.ts:4963-5080`).
///
/// Upstream JSON values are `false` (off), `'active'` (only the active bracket
/// pair) and `true` (all pairs); [fromValue] and [jsonValue] map between those
/// values and the enum so the option snapshot stays byte-for-byte upstream.
enum MonacoBracketGuideMode {
  off,
  active,
  all;

  static MonacoBracketGuideMode fromValue(
    Object? value, {
    MonacoBracketGuideMode fallback = MonacoBracketGuideMode.off,
  }) {
    if (value is MonacoBracketGuideMode) return value;
    if (value == 'active') return MonacoBracketGuideMode.active;
    if (value == true) return MonacoBracketGuideMode.all;
    if (value == false) return MonacoBracketGuideMode.off;
    return fallback;
  }

  /// The upstream JSON value: `false`, `'active'` or `true`.
  Object get jsonValue => switch (this) {
    MonacoBracketGuideMode.off => false,
    MonacoBracketGuideMode.active => 'active',
    MonacoBracketGuideMode.all => true,
  };
}

/// `editor.guides.highlightActiveIndentation` (`boolean | 'always'`).
///
/// `on` is upstream `true`: the active indent guide is not drawn on a line
/// that already carries bracket-pair guides. `always` keeps it in that case.
enum MonacoHighlightActiveIndentation {
  off,
  on,
  always;

  static MonacoHighlightActiveIndentation fromValue(
    Object? value, {
    MonacoHighlightActiveIndentation fallback =
        MonacoHighlightActiveIndentation.on,
  }) {
    if (value is MonacoHighlightActiveIndentation) return value;
    if (value == 'always') return MonacoHighlightActiveIndentation.always;
    if (value == true) return MonacoHighlightActiveIndentation.on;
    if (value == false) return MonacoHighlightActiveIndentation.off;
    return fallback;
  }

  /// The upstream JSON value: `false`, `true` or `'always'`.
  Object get jsonValue => switch (this) {
    MonacoHighlightActiveIndentation.off => false,
    MonacoHighlightActiveIndentation.on => true,
    MonacoHighlightActiveIndentation.always => 'always',
  };
}

/// Mirrors `editor.find.seedSearchStringFromSelection`.
enum MonacoSeedSearchStringFromSelection { never, singleSelection, always }

/// Mirrors `editor.find.history` / `editor.find.replaceHistory`
/// (`editorOptions.ts:1787-1794`): `'never' | 'workspace'`.
enum MonacoFindHistory { never, workspace }

/// Mirrors `editor.find.autoFindInSelection`.
///
/// Upstream values are `'never' | 'always' | 'multiline'`; `multiline` turns
/// Find in Selection on only when the primary selection spans more than one
/// line (`findController.ts` `FindController._start`).
enum MonacoAutoFindInSelection { never, always, multiline }

/// Mirrors `editor.unusualLineTerminators`.
///
/// * [auto] — remove unusual line terminators immediately;
/// * [off] — ignore them;
/// * [prompt] — ask the host before removing them (the default).
enum MonacoUnusualLineTerminators { auto, off, prompt }

/// Subset of `editor.find`.
class MonacoFindOptions {
  const MonacoFindOptions({
    this.seedSearchStringFromSelection =
        MonacoSeedSearchStringFromSelection.always,
    this.autoFindInSelection = MonacoAutoFindInSelection.never,
    this.findOnType = true,
    this.cursorMoveOnType = true,
    this.loop = true,
    this.closeOnResult = false,
    this.addExtraSpaceOnTop = true,
    this.globalFindClipboard = false,
    this.history = MonacoFindHistory.workspace,
    this.replaceHistory = MonacoFindHistory.workspace,
  });

  final MonacoSeedSearchStringFromSelection seedSearchStringFromSelection;
  final MonacoAutoFindInSelection autoFindInSelection;
  final bool findOnType;

  /// `editor.find.cursorMoveOnType` (`editorOptions.ts:1755`, default `true`):
  /// whether the cursor jumps to find matches while typing (`findModel.ts:234`
  /// gates `moveToNextMatch` on it).
  final bool cursorMoveOnType;
  final bool loop;

  /// Mirrors `editor.find.closeOnResult` (`EditorFind.defaults.
  /// closeOnResult: false`): an explicit find navigation that lands on a
  /// result closes the find widget while its input was focused
  /// (`findController.ts` `matchFindAction`'s `shouldCloseOnResult`).
  final bool closeOnResult;

  /// `editor.find.addExtraSpaceOnTop` (`editorOptions.ts:1811`, default
  /// `true`): the Find widget inserts a `FindWidgetViewZone(0)` before the
  /// first line with its own height, so it does not cover the first lines and
  /// the editor can scroll beyond line 1 (`findWidget.ts` `_showViewZone`);
  /// when false the bar overlays the content and no zone is added
  /// (`:217-227`, `_layoutViewZone`).
  final bool addExtraSpaceOnTop;

  /// `editor.find.globalFindClipboard` (`editorOptions.ts:1799-1802`, default
  /// `false`): when true the find controller reads/writes the host's shared
  /// "find clipboard" term (`IClipboardService.readFindText` / `writeFindText`)
  /// alongside the workspace storage; see `MonacoEditorController.findTextClipboard`.
  final bool globalFindClipboard;

  /// `editor.find.history` (`editorOptions.ts:1787-1791`): `'never'` disables
  /// the find-widget search history, `'workspace'` keeps it.
  final MonacoFindHistory history;

  /// `editor.find.replaceHistory` (`editorOptions.ts:1792-1794`): same switch
  /// for the replace input's history.
  final MonacoFindHistory replaceHistory;

  MonacoFindOptions copyWith({
    MonacoSeedSearchStringFromSelection? seedSearchStringFromSelection,
    MonacoAutoFindInSelection? autoFindInSelection,
    bool? findOnType,
    bool? cursorMoveOnType,
    bool? loop,
    bool? closeOnResult,
    bool? addExtraSpaceOnTop,
    bool? globalFindClipboard,
    MonacoFindHistory? history,
    MonacoFindHistory? replaceHistory,
  }) => MonacoFindOptions(
    seedSearchStringFromSelection:
        seedSearchStringFromSelection ?? this.seedSearchStringFromSelection,
    autoFindInSelection: autoFindInSelection ?? this.autoFindInSelection,
    findOnType: findOnType ?? this.findOnType,
    cursorMoveOnType:
        cursorMoveOnType ?? this.cursorMoveOnType,
    loop: loop ?? this.loop,
    closeOnResult: closeOnResult ?? this.closeOnResult,
    addExtraSpaceOnTop: addExtraSpaceOnTop ?? this.addExtraSpaceOnTop,
    globalFindClipboard: globalFindClipboard ?? this.globalFindClipboard,
    history: history ?? this.history,
    replaceHistory: replaceHistory ?? this.replaceHistory,
  );

  @override
  bool operator ==(Object other) =>
      other is MonacoFindOptions &&
      other.seedSearchStringFromSelection == seedSearchStringFromSelection &&
      other.autoFindInSelection == autoFindInSelection &&
      other.findOnType == findOnType &&
      other.cursorMoveOnType == cursorMoveOnType &&
      other.loop == loop &&
      other.closeOnResult == closeOnResult &&
      other.addExtraSpaceOnTop == addExtraSpaceOnTop &&
      other.globalFindClipboard == globalFindClipboard &&
      other.history == history &&
      other.replaceHistory == replaceHistory;

  @override
  int get hashCode => Object.hash(
    seedSearchStringFromSelection,
    autoFindInSelection,
    findOnType,
    cursorMoveOnType,
    loop,
    closeOnResult,
    addExtraSpaceOnTop,
    globalFindClipboard,
    history,
    replaceHistory,
  );
}

/// 1:1: `editor.inlayHints.enabled` (`'on' | 'onUnlessPressed' |
/// 'offUnlessPressed' | 'off'`, `editorOptions.ts:3390-3401`).
///
/// Upstream `EditorInlayHints.validate` also accepts a bool and normalises it
/// (`true` → `'on'`, `false` → `'off'`); [fromValue] does the same.
enum MonacoInlayHintsEnabled {
  on('on'),
  onUnlessPressed('onUnlessPressed'),
  offUnlessPressed('offUnlessPressed'),
  off('off');

  const MonacoInlayHintsEnabled(this.monacoValue);

  /// The raw configuration value (`'on'`, ...).
  final String monacoValue;

  /// 1:1: `EditorInlayHints.validate`: `typeof input.enabled === 'boolean'`
  /// is normalised to `'on'` / `'off'`; an unknown value falls back to the
  /// default `'on'` (`stringSet`).
  static MonacoInlayHintsEnabled fromValue(
    Object? value, {
    MonacoInlayHintsEnabled fallback = on,
  }) {
    if (value is MonacoInlayHintsEnabled) return value;
    if (value is bool) return value ? on : off;
    if (value is String) {
      for (final MonacoInlayHintsEnabled candidate in values) {
        if (candidate.monacoValue == value) return candidate;
      }
    }
    return fallback;
  }

  /// 1:1: `_update()`'s `if (options.enabled === 'off') return;` — whether
  /// the editor asks providers for hints at all.
  bool get isEnabled => this != off;

  /// 1:1: `InlayHintsController._update()`'s `_activeRenderMode` for a
  /// modifier state:
  /// `newRenderMode = e.altKey && e.ctrlKey && !(e.shiftKey || e.metaKey) ? altMode : defaultMode`.
  ///
  /// `on` is always visible, `off` never, `onUnlessPressed` hides while the
  /// Ctrl+Alt (Ctrl+Option on macOS) chord is held, and `offUnlessPressed`
  /// shows only while it is held.
  bool showsInlayHints({
    bool altKey = false,
    bool ctrlKey = false,
    bool shiftKey = false,
    bool metaKey = false,
  }) {
    final bool pressed = altKey && ctrlKey && !(shiftKey || metaKey);
    switch (this) {
      case on:
        return true;
      case off:
        return false;
      case onUnlessPressed:
        return !pressed;
      case offUnlessPressed:
        return pressed;
    }
  }
}

/// 1:1: `IEditorInlayHintsOptions` (`src/vs/editor/common/config/
/// editorOptions.ts`, `EditorInlayHints.defaults`).
///
/// [enabledMode] keeps upstream's four-value enum; [enabled] is the previous
/// bool surface, retained so callers that only distinguish on/off keep
/// compiling (`false` only for `off`; both `*UnlessPressed` modes are enabled
/// and gated at render time by [MonacoInlayHintsEnabled.showsInlayHints]).
class MonacoInlayHintsOptions {
  const MonacoInlayHintsOptions({
    bool? enabled,
    MonacoInlayHintsEnabled? enabledMode,
    this.fontSize = 0,
    this.fontFamily = '',
    this.padding = false,
    this.maximumLength = 43,
  }) : enabled = enabledMode == null
           ? (enabled ?? true)
           : enabledMode != MonacoInlayHintsEnabled.off,
       enabledMode = enabledMode ??
           (enabled == false
               ? MonacoInlayHintsEnabled.off
               : MonacoInlayHintsEnabled.on),
       assert(maximumLength >= 0),
       assert(
         enabled == null ||
             enabledMode == null ||
             enabled == (enabledMode != MonacoInlayHintsEnabled.off),
       );

  /// The previous bool surface: false only for `'off'`.
  final bool enabled;

  /// 1:1: `editor.inlayHints.enabled`.
  final MonacoInlayHintsEnabled enabledMode;

  /// `fontSize?: number` — `0` means the editor font size (and so do values
  /// below `5` or above the editor font size, see `_getLayoutInfo`).
  final int fontSize;

  /// `fontFamily?: string` — empty means the editor font family.
  final String fontFamily;

  final bool padding;

  /// `maximumLength?: number` — maximum label length per line; `0` is
  /// unlimited (`_updateHintsDecorators`' `maxLength !== 0`).
  final int maximumLength;

  MonacoInlayHintsOptions copyWith({
    bool? enabled,
    MonacoInlayHintsEnabled? enabledMode,
    int? fontSize,
    String? fontFamily,
    bool? padding,
    int? maximumLength,
  }) {
    final MonacoInlayHintsEnabled mode = enabledMode ??
        (enabled == null
            ? this.enabledMode
            : (enabled
                ? MonacoInlayHintsEnabled.on
                : MonacoInlayHintsEnabled.off));
    return MonacoInlayHintsOptions(
      enabledMode: mode,
      fontSize: fontSize ?? this.fontSize,
      fontFamily: fontFamily ?? this.fontFamily,
      padding: padding ?? this.padding,
      maximumLength: maximumLength ?? this.maximumLength,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MonacoInlayHintsOptions &&
      other.enabled == enabled &&
      other.enabledMode == enabledMode &&
      other.fontSize == fontSize &&
      other.fontFamily == fontFamily &&
      other.padding == padding &&
      other.maximumLength == maximumLength;

  @override
  int get hashCode => Object.hash(
    enabled,
    enabledMode,
    fontSize,
    fontFamily,
    padding,
    maximumLength,
  );
}

/// Subset of `editor.parameterHints`.
class MonacoParameterHintsOptions {
  const MonacoParameterHintsOptions({this.enabled = true, this.cycle = true});

  final bool enabled;
  final bool cycle;

  MonacoParameterHintsOptions copyWith({bool? enabled, bool? cycle}) =>
      MonacoParameterHintsOptions(
        enabled: enabled ?? this.enabled,
        cycle: cycle ?? this.cycle,
      );

  @override
  bool operator ==(Object other) =>
      other is MonacoParameterHintsOptions &&
      other.enabled == enabled &&
      other.cycle == cycle;

  @override
  int get hashCode => Object.hash(enabled, cycle);
}

/// Subset of `editor.suggest`.
class MonacoSuggestOptions {
  const MonacoSuggestOptions({
    this.showIcons = true,
    this.showInlineDetails = true,
    this.fitWidthToDetails = false,
    this.showStatusBar = false,
    this.preview = false,
    this.insertMode = MonacoSuggestInsertMode.insert,
    this.selectionMode = MonacoSuggestSelectionMode.always,
    this.localityBonus = false,
    this.showSnippets = true,
    this.showDeprecated = true,
    this.filterGraceful = true,
    this.snippetsPreventQuickSuggestions = false,
    this.showMethods = true,
    this.showFunctions = true,
    this.showConstructors = true,
    this.showFields = true,
    this.showVariables = true,
    this.showClasses = true,
    this.showStructs = true,
    this.showInterfaces = true,
    this.showModules = true,
    this.showProperties = true,
    this.showEvents = true,
    this.showOperators = true,
    this.showUnits = true,
    this.showValues = true,
    this.showConstants = true,
    this.showEnums = true,
    this.showEnumMembers = true,
    this.showKeywords = true,
    this.showWords = true,
    this.showColors = true,
    this.showFiles = true,
    this.showReferences = true,
    this.showFolders = true,
    this.showTypeParameters = true,
    this.showUsers = true,
    this.showIssues = true,
    this.shareSuggestSelections = false,
    this.matchOnWordStartOnly = true,
  });

  final bool showIcons;
  final bool showInlineDetails;

  /// `editor.suggest.fitWidthToDetails` (upstream default `false`,
  /// `editorOptions.ts:5278`; marked `@internal` at `:5139-5145`): when true the
  /// suggest widget grows its preferred width to fit the widest inline
  /// `label + detail` text (`suggestWidget.ts:864-869`, `_measureContentWidth`
  /// `:947-988`), capped at the editor width. It is a VS Code 1.148-only
  /// sub-option that the captured Monaco 0.57 defaults do not contain, so it is
  /// registered in `monacoStandaloneOptionSpecs` rather than inside the
  /// 180-key `suggest` snapshot; `optionValue('suggest')` adds it only when set.
  final bool fitWidthToDetails;

  /// `editor.suggest.showStatusBar`: the widget reserves one item height for
  /// the status bar row when it is on (`suggestWidget.ts` `getLayoutInfo`
  /// `statusBarHeight`, `suggestWidgetStatus.ts`).
  final bool showStatusBar;
  /// `editor.suggest.preview`: upstream declares it but no code consumes it in
  /// the pinned checkout (`grep -n preview src/vs/editor/contrib/suggest/`
  /// only finds the option declaration), so the port stores the value without
  /// inventing a preview/rollback behaviour.
  final bool preview;

  /// `editor.suggest.insertMode`.
  final MonacoSuggestInsertMode insertMode;

  /// `editor.suggest.selectionMode`.
  final MonacoSuggestSelectionMode selectionMode;

  /// `editor.suggest.localityBonus`: sort equally scored items by their
  /// distance from the cursor (`WordDistance` in
  /// `contrib/suggest/browser/wordDistance.ts`).
  final bool localityBonus;

  /// `editor.suggest.showSnippets`: when false, snippet items are dropped
  /// (`kindFilter` in `suggest.ts`).
  final bool showSnippets;

  /// `editor.suggest.showDeprecated`: deprecated items
  /// (`CompletionItemTag` `Deprecated`) are dropped when false
  /// (`suggest.ts` `provideSuggestionItems`).
  final bool showDeprecated;

  /// `editor.suggest.filterGraceful`: tolerate small typos while filtering
  /// (`fuzzyScoreGracefulAggressive` in `completionModel.ts`). The port's
  /// scorer is a compact approximation; the flag keeps the upstream toggle
  /// between the strict and the graceful scorer.
  final bool filterGraceful;

  /// `editor.suggest.show*` kind visibility (`suggestModel.ts`
  /// `createSuggestFilter`): a *false* toggle adds that kind to the
  /// `kindFilter`, i.e. the item is filtered out of the list.
  final bool showMethods;
  final bool showFunctions;
  final bool showConstructors;
  final bool showFields;
  final bool showVariables;
  final bool showClasses;
  final bool showStructs;
  final bool showInterfaces;
  final bool showModules;
  final bool showProperties;
  final bool showEvents;
  final bool showOperators;
  final bool showUnits;
  final bool showValues;
  final bool showConstants;
  final bool showEnums;
  final bool showEnumMembers;
  final bool showKeywords;
  final bool showWords;
  final bool showColors;
  final bool showFiles;
  final bool showReferences;
  final bool showFolders;
  final bool showTypeParameters;
  final bool showUsers;
  final bool showIssues;

  /// `editor.suggest.shareSuggestSelections`: when true the accepted-suggestion
  /// memory is shared across workspaces (`StorageScope.PROFILE` instead of
  /// `WORKSPACE` in `suggestMemory.ts:293-312`).
  final bool shareSuggestSelections;

  /// `editor.suggest.matchOnWordStartOnly` (upstream default `true`): when true
  /// the first typed character must match at a word start (`c` matches
  /// `Console` but not `description`); when false more candidates match
  /// (`fuzzyScore`'s `firstMatchCanBeWeak`, `filters.ts:686-691`).
  final bool matchOnWordStartOnly;

  /// `editor.suggest.snippetsPreventQuickSuggestions`.
  final bool snippetsPreventQuickSuggestions;

  MonacoSuggestOptions copyWith({
    bool? showIcons,
    bool? showInlineDetails,
    bool? fitWidthToDetails,
    bool? showStatusBar,
    bool? preview,
    MonacoSuggestInsertMode? insertMode,
    MonacoSuggestSelectionMode? selectionMode,
    bool? localityBonus,
    bool? showSnippets,
    bool? showDeprecated,
    bool? filterGraceful,
    bool? snippetsPreventQuickSuggestions,
    bool? showMethods,
    bool? showFunctions,
    bool? showConstructors,
    bool? showFields,
    bool? showVariables,
    bool? showClasses,
    bool? showStructs,
    bool? showInterfaces,
    bool? showModules,
    bool? showProperties,
    bool? showEvents,
    bool? showOperators,
    bool? showUnits,
    bool? showValues,
    bool? showConstants,
    bool? showEnums,
    bool? showEnumMembers,
    bool? showKeywords,
    bool? showWords,
    bool? showColors,
    bool? showFiles,
    bool? showReferences,
    bool? showFolders,
    bool? showTypeParameters,
    bool? showUsers,
    bool? showIssues,
    bool? shareSuggestSelections,
    bool? matchOnWordStartOnly,
  }) => MonacoSuggestOptions(
    showIcons: showIcons ?? this.showIcons,
    showInlineDetails: showInlineDetails ?? this.showInlineDetails,
    fitWidthToDetails: fitWidthToDetails ?? this.fitWidthToDetails,
    showStatusBar: showStatusBar ?? this.showStatusBar,
    preview: preview ?? this.preview,
    insertMode: insertMode ?? this.insertMode,
    selectionMode: selectionMode ?? this.selectionMode,
    localityBonus: localityBonus ?? this.localityBonus,
    showSnippets: showSnippets ?? this.showSnippets,
    showDeprecated: showDeprecated ?? this.showDeprecated,
    filterGraceful: filterGraceful ?? this.filterGraceful,
    snippetsPreventQuickSuggestions:
        snippetsPreventQuickSuggestions ?? this.snippetsPreventQuickSuggestions,
    showMethods: showMethods ?? this.showMethods,
    showFunctions: showFunctions ?? this.showFunctions,
    showConstructors: showConstructors ?? this.showConstructors,
    showFields: showFields ?? this.showFields,
    showVariables: showVariables ?? this.showVariables,
    showClasses: showClasses ?? this.showClasses,
    showStructs: showStructs ?? this.showStructs,
    showInterfaces: showInterfaces ?? this.showInterfaces,
    showModules: showModules ?? this.showModules,
    showProperties: showProperties ?? this.showProperties,
    showEvents: showEvents ?? this.showEvents,
    showOperators: showOperators ?? this.showOperators,
    showUnits: showUnits ?? this.showUnits,
    showValues: showValues ?? this.showValues,
    showConstants: showConstants ?? this.showConstants,
    showEnums: showEnums ?? this.showEnums,
    showEnumMembers: showEnumMembers ?? this.showEnumMembers,
    showKeywords: showKeywords ?? this.showKeywords,
    showWords: showWords ?? this.showWords,
    showColors: showColors ?? this.showColors,
    showFiles: showFiles ?? this.showFiles,
    showReferences: showReferences ?? this.showReferences,
    showFolders: showFolders ?? this.showFolders,
    showTypeParameters: showTypeParameters ?? this.showTypeParameters,
    showUsers: showUsers ?? this.showUsers,
    showIssues: showIssues ?? this.showIssues,
    shareSuggestSelections:
        shareSuggestSelections ?? this.shareSuggestSelections,
    matchOnWordStartOnly:
        matchOnWordStartOnly ?? this.matchOnWordStartOnly,
  );

  /// Field list used by [==] and [hashCode] so a new option cannot be
  /// forgotten in one of them (upstream compares the whole option object).
  List<Object?> get _values => <Object?>[
    showIcons,
    showInlineDetails,
    fitWidthToDetails,
    showStatusBar,
    preview,
    insertMode,
    selectionMode,
    localityBonus,
    showSnippets,
    showDeprecated,
    filterGraceful,
    snippetsPreventQuickSuggestions,
    showMethods,
    showFunctions,
    showConstructors,
    showFields,
    showVariables,
    showClasses,
    showStructs,
    showInterfaces,
    showModules,
    showProperties,
    showEvents,
    showOperators,
    showUnits,
    showValues,
    showConstants,
    showEnums,
    showEnumMembers,
    showKeywords,
    showWords,
    showColors,
    showFiles,
    showReferences,
    showFolders,
    showTypeParameters,
    showUsers,
    showIssues,
    shareSuggestSelections,
    matchOnWordStartOnly,
  ];

  @override
  bool operator ==(Object other) {
    if (other is! MonacoSuggestOptions) return false;
    final List<Object?> mine = _values;
    final List<Object?> theirs = other._values;
    for (int i = 0; i < mine.length; i++) {
      if (mine[i] != theirs[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(_values);
}

/// `editor.inlineSuggest` (`InlineEditorSuggest` in `editorOptions.ts`).
class MonacoInlineSuggestOptions {
  const MonacoInlineSuggestOptions({
    this.enabled = true,
    this.mode = MonacoInlineSuggestMode.subwordSmart,
    this.showToolbar = MonacoInlineSuggestShowToolbar.onHover,
    this.suppressSuggestions = false,
    this.keepOnBlur = false,
    this.syntaxHighlightingEnabled = true,
    this.minShowDelay = 0,
    this.suppressInSnippetMode = true,
    this.showOnSuggestConflict =
        MonacoInlineSuggestShowOnSuggestConflict.never,
  });

  /// Upstream `InlineEditorSuggest` defaults.
  static const MonacoInlineSuggestOptions defaults =
      MonacoInlineSuggestOptions();

  /// `editor.inlineSuggest.enabled`.
  final bool enabled;

  /// `editor.inlineSuggest.mode` (`prefix` / `subword` / `subwordSmart`).
  final MonacoInlineSuggestMode mode;

  /// `editor.inlineSuggest.showToolbar`.
  final MonacoInlineSuggestShowToolbar showToolbar;

  /// `editor.inlineSuggest.suppressSuggestions`: the suggest widget is not
  /// shown automatically while an inline suggestion is visible.
  final bool suppressSuggestions;

  /// `editor.inlineSuggest.keepOnBlur`.
  final bool keepOnBlur;

  /// `editor.inlineSuggest.syntaxHighlightingEnabled`.
  final bool syntaxHighlightingEnabled;

  /// `editor.inlineSuggest.minShowDelay` (clamped 0..10000 upstream).
  final int minShowDelay;

  /// `editor.inlineSuggest.suppressInSnippetMode`: suppress inline
  /// suggestions while the snippet controller session is active.
  final bool suppressInSnippetMode;

  /// `editor.inlineSuggest.experimental.showOnSuggestConflict`.
  final MonacoInlineSuggestShowOnSuggestConflict showOnSuggestConflict;

  MonacoInlineSuggestOptions copyWith({
    bool? enabled,
    MonacoInlineSuggestMode? mode,
    MonacoInlineSuggestShowToolbar? showToolbar,
    bool? suppressSuggestions,
    bool? keepOnBlur,
    bool? syntaxHighlightingEnabled,
    int? minShowDelay,
    bool? suppressInSnippetMode,
    MonacoInlineSuggestShowOnSuggestConflict? showOnSuggestConflict,
  }) => MonacoInlineSuggestOptions(
    enabled: enabled ?? this.enabled,
    mode: mode ?? this.mode,
    showToolbar: showToolbar ?? this.showToolbar,
    suppressSuggestions: suppressSuggestions ?? this.suppressSuggestions,
    keepOnBlur: keepOnBlur ?? this.keepOnBlur,
    syntaxHighlightingEnabled:
        syntaxHighlightingEnabled ?? this.syntaxHighlightingEnabled,
    minShowDelay: (minShowDelay ?? this.minShowDelay).clamp(0, 10000),
    suppressInSnippetMode:
        suppressInSnippetMode ?? this.suppressInSnippetMode,
    showOnSuggestConflict: showOnSuggestConflict ?? this.showOnSuggestConflict,
  );

  /// The `optionValue('inlineSuggest')` object form.
  Map<String, Object?> toJsonValue({Map<String, Object?>? subOptions}) =>
      <String, Object?>{
        ...?subOptions,
        'enabled': enabled,
        'mode': mode.name,
        'showToolbar': showToolbar.name,
        'suppressSuggestions': suppressSuggestions,
        'keepOnBlur': keepOnBlur,
        'syntaxHighlightingEnabled': syntaxHighlightingEnabled,
        'minShowDelay': minShowDelay,
        'suppressInSnippetMode': suppressInSnippetMode,
        'experimental': <String, Object?>{
          ...?(subOptions?['experimental'] as Map<String, Object?>?),
          'showOnSuggestConflict': showOnSuggestConflict.name,
        },
      };

  @override
  bool operator ==(Object other) =>
      other is MonacoInlineSuggestOptions &&
      other.enabled == enabled &&
      other.mode == mode &&
      other.showToolbar == showToolbar &&
      other.suppressSuggestions == suppressSuggestions &&
      other.keepOnBlur == keepOnBlur &&
      other.syntaxHighlightingEnabled == syntaxHighlightingEnabled &&
      other.minShowDelay == minShowDelay &&
      other.suppressInSnippetMode == suppressInSnippetMode &&
      other.showOnSuggestConflict == showOnSuggestConflict;

  @override
  int get hashCode => Object.hash(
    enabled,
    mode,
    showToolbar,
    suppressSuggestions,
    keepOnBlur,
    syntaxHighlightingEnabled,
    minShowDelay,
    suppressInSnippetMode,
    showOnSuggestConflict,
  );
}

/// Immutable editor configuration.
///
/// Defaults follow Monaco where a sensible single value exists. The existing
/// [SemiCodeView] widget keeps its own historical defaults by explicitly
/// mapping them when it creates its controller.
/// Values of `editor.colorDecoratorsActivatedOn`
/// (upstream `'clickAndHover' | 'click' | 'hover'`).
enum MonacoColorDecoratorActivatedOn {
  clickAndHover('clickAndHover'),
  click('click'),
  hover('hover');

  const MonacoColorDecoratorActivatedOn(this.key);

  /// Upstream option value string.
  final String key;

  bool get activatesOnClick => this != MonacoColorDecoratorActivatedOn.hover;

  bool get activatesOnHover => this != MonacoColorDecoratorActivatedOn.click;

  static MonacoColorDecoratorActivatedOn parse(String? value) {
    for (final MonacoColorDecoratorActivatedOn option
        in MonacoColorDecoratorActivatedOn.values) {
      if (option.key == value) return option;
    }
    return MonacoColorDecoratorActivatedOn.clickAndHover;
  }
}

/// Upstream `IRulerOption` (`editorOptions.ts:4101-4104`): a vertical ruler at
/// [column] monospace characters (`0..10000` after `EditorRulers.validate`),
/// with an optional per-ruler CSS color string (`null` uses the default
/// `editorRuler.foreground` theme colour).
class MonacoRulerOption {
  const MonacoRulerOption({required this.column, this.color});

  /// Monospace character column (`ruler.column * typicalHalfwidthCharacterWidth`
  /// positions the ruler inside the text content layer, `rulers.ts:95`).
  final int column;

  /// Raw color string from `rulers` input, or `null` for numeric column entries
  /// and omitted `color` fields (`EditorRulers.validate`, `editorOptions.ts:4120`).
  final String? color;

  MonacoRulerOption copyWith({int? column, Object? color = _unset}) =>
      MonacoRulerOption(
        column: column ?? this.column,
        color: identical(color, _unset) ? this.color : color as String?,
      );

  /// Upstream-shaped `{ column, color }` map (`IRulerOption`).
  Map<String, Object?> toMap() => <String, Object?>{
    'column': column,
    'color': color,
  };

  Map<String, Object?> toJson() => toMap();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MonacoRulerOption &&
          other.column == column &&
          other.color == color;

  @override
  int get hashCode => Object.hash(column, color);

  @override
  String toString() => 'MonacoRulerOption(column: $column, color: $color)';
}

class MonacoEditorOptions {
  MonacoEditorOptions({
    this.readOnly = false,
    double? fontSize,
    int zoomLevel = 0,
    double lineHeight = 0,
    double paddingTop = 0,
    double paddingBottom = 0,
    Object? fontFamily = _unset,
    double letterSpacing = 0,
    int tabSize = 4,
    this.insertSpaces = true,
    this.wordWrap = MonacoWordWrap.off,
    int wordWrapColumn = 80,
    this.wrappingIndent = MonacoWrappingIndent.none,
    this.emptySelectionClipboard = true,
    this.multiCursorPaste = MonacoMultiCursorPaste.spread,
    this.columnSelection = false,
    this.dragAndDrop = true,
    Object? quickSuggestions = _unset,
    this.quickSuggestionsDelay = 10,
    this.suggestOnTriggerCharacters = true,
    this.acceptSuggestionOnCommitCharacter = true,
    this.acceptSuggestionOnEnter = MonacoAcceptSuggestionOnEnter.on,
    this.suggestSelection = MonacoSuggestSelection.first,
    this.tabCompletion = MonacoTabCompletion.off,
    this.snippetSuggestions = MonacoSnippetSuggestions.inline,
    this.wordBasedSuggestions =
        MonacoWordBasedSuggestions.offWithInlineSuggestions,
    this.inlineSuggest = MonacoInlineSuggestOptions.defaults,
    this.mouseWheelScrollSensitivity = 1,
    this.fastScrollSensitivity = 5,
    this.scrollPredominantAxis = true,
    this.scrollBeyondLastLine = true,
    this.scrollBeyondLastColumn = 4,
    int revealHorizontalRightPadding = 15,
    Object? lineNumbers = MonacoLineNumbers.on,
    int lineNumbersMinChars = 5,
    Object? lineDecorationsWidth = 10,
    num? lineDecorationsWidthValidated,
    Object? selectedTextMatchMode = MonacoSelectedTextMatchMode.findOptions,
    this.showIndentGuides = true,
    this.bracketPairs = MonacoBracketGuideMode.off,
    this.bracketPairsHorizontal = MonacoBracketGuideMode.active,
    this.highlightActiveBracketPair = true,
    this.highlightActiveIndentation = MonacoHighlightActiveIndentation.on,
    bool? showCurrentLine,
    MonacoRenderLineHighlight renderLineHighlight =
        MonacoRenderLineHighlight.line,
    this.renderLineHighlightOnlyWhenFocus = false,
    Object? renderFinalNewline = MonacoRenderFinalNewline.on,
    this.showScrollbars = true,
    this.bracketPairColorization = true,
    this.autoIndent = MonacoAutoIndent.advanced,
    this.autoClosingBrackets = MonacoAutoClosingBehavior.languageDefined,
    this.autoClosingQuotes = MonacoAutoClosingBehavior.languageDefined,
    this.autoClosingOvertype = MonacoAutoClosingOvertype.auto,
    this.autoSurround = MonacoAutoSurround.languageDefined,
    this.placeholder,
    Object? rulers = const <int>[],
    this.minimap = true,
    this.glyphMargin = false,
    this.renderWhitespace = MonacoRenderWhitespace.selection,
    this.mouseWheelZoom = false,
    this.stickyScroll = true,
    this.stablePeek = false,
    this.overtype = false,
    this.domReadOnly = false,
    this.readOnlyMessage,
    this.ariaLabel = 'Editor content',
    this.ariaRequired = false,
    this.accessibilitySupport = 0,
    this.accessibilityPageSize = 500,
    this.tabFocusMode = false,
    this.unusualLineTerminators = MonacoUnusualLineTerminators.prompt,
    this.wordSeparators = usualWordSeparators,
    this.multiCursorModifier = MonacoMultiCursorModifier.altKey,
    Object? mouseMiddleClickAction = MonacoMouseMiddleClickAction.defaultAction,
    this.cursorStyle = MonacoCursorStyle.line,
    this.cursorBlinking = MonacoCursorBlinking.blink,
    this.cursorWidth = 0,
    this.folding = true,
    this.foldingHighlight = true,
    this.unfoldOnClickAfterEndOfLine = false,
    this.showFoldingControls = MonacoShowFoldingControls.mouseover,
    this.foldingMaximumRegions = 5000,
    this.foldingImportsByDefault = false,
    this.foldingStrategy = MonacoFoldingStrategy.auto,
    this.matchBrackets = MonacoMatchBrackets.always,
    this.find = const MonacoFindOptions(),
    this.inlayHints = const MonacoInlayHintsOptions(),
    this.parameterHints = const MonacoParameterHintsOptions(),
    this.suggest = const MonacoSuggestOptions(),
    this.codeLens = true,
    this.colorDecorators = true,
    this.colorDecoratorActivatedOn =
        MonacoColorDecoratorActivatedOn.clickAndHover,
    int? colorDecoratorsLimit,
    this.defaultColorDecorators = MonacoDefaultColorDecorators.auto,
    this.links = true,
    this.definitionLinkOpensInPeek = false,
    this.detectIndentation = true,
    this.trimAutoWhitespace = true,
    this.largeFileOptimizations = true,
    this.independentColorPoolPerBracketType = false,
    this.maxTokenizationLineLength = kDefaultMaxTokenizationLineLength,
    this.extraOptions = const <String, Object?>{},
  }) : colorDecoratorsLimit = (colorDecoratorsLimit ?? 500).clamp(1, 1000000),
       quickSuggestions = identical(quickSuggestions, _unset)
           ? MonacoQuickSuggestionsOptions.defaults
           : MonacoQuickSuggestionsOptions.fromValue(quickSuggestions),
       fontSize = (fontSize ?? _defaultFontSize()).clamp(6, 100).toDouble(),
       zoomLevel = zoomLevel.clamp(-5, 20),
       lineHeight = lineHeight.clamp(0, 150).toDouble(),
       paddingTop = paddingTop < 0 ? 0 : paddingTop,
       paddingBottom = paddingBottom < 0 ? 0 : paddingBottom,
       letterSpacing = letterSpacing.clamp(-5, 20).toDouble(),
       tabSize = tabSize < 1 ? 1 : tabSize,
       wordWrapColumn = wordWrapColumn < 1 ? 1 : wordWrapColumn,
       renderLineHighlight = showCurrentLine == null
           ? renderLineHighlight
           : (showCurrentLine
                 ? MonacoRenderLineHighlight.line
                 : MonacoRenderLineHighlight.none),
       rulerOptions = validateRulers(rulers),
       rulers = List<int>.unmodifiable(<int>[
         for (final MonacoRulerOption ruler in validateRulers(rulers))
           ruler.column,
       ]),
       fontFamily = identical(fontFamily, _unset)
           ? _defaultFontFamily()
           : fontFamily as String?,
       lineNumbers = MonacoLineNumbers.fromValue(lineNumbers),
       lineNumbersRenderFn = lineNumbers is LineNumberRenderFn
           ? lineNumbers
           : null,
       lineNumbersMinChars = lineNumbersMinChars.clamp(1, 300),
       lineDecorationsWidthValidated =
           lineDecorationsWidthValidated ??
           validateLineDecorationsWidth(lineDecorationsWidth),
       lineDecorationsWidth = computeLineDecorationsWidth(
         lineDecorationsWidthValidated ??
             validateLineDecorationsWidth(lineDecorationsWidth),
         typicalHalfwidthCharacterWidth:
             _fallbackLineDecorationsWidthCharWidth,
       ),
       renderFinalNewline = MonacoRenderFinalNewline.fromValue(
         renderFinalNewline,
       ),
       mouseMiddleClickAction = MonacoMouseMiddleClickAction.fromValue(
         mouseMiddleClickAction,
       ),
       revealHorizontalRightPadding = revealHorizontalRightPadding.clamp(
         0,
         1000,
       ),
       selectedTextMatchMode = MonacoSelectedTextMatchMode.fromValue(
         selectedTextMatchMode,
       );

  /// Default options; identical to the const constructor with no arguments.
  static final MonacoEditorOptions defaults = MonacoEditorOptions();

  /// `editor.readOnly`. The controller refuses editing commands and the input
  /// layer stays disconnected when true.
  final bool readOnly;

  /// `editor.fontSize` in logical pixels.
  final double fontSize;

  /// Monaco `EditorZoom` level (-5..20); effective font size is
  /// `fontSize * (1 + zoomLevel * 0.1)`.
  final int zoomLevel;

  /// `editor.lineHeight`; `0` means the platform's golden ratio.
  final double lineHeight;

  /// `editor.padding.top` in logical pixels.
  final double paddingTop;

  /// `editor.padding.bottom` in logical pixels.
  final double paddingBottom;

  /// `editor.fontFamily`; null uses the editor's default monospace stack.
  final String? fontFamily;

  /// `editor.letterSpacing` in logical pixels.
  final double letterSpacing;

  /// `editor.tabSize`.
  final int tabSize;

  /// `editor.insertSpaces`; only meaningful once indentation lands (M3).
  final bool insertSpaces;

  /// `editor.wordWrap`.
  final MonacoWordWrap wordWrap;

  /// `editor.wordWrapColumn`; used when [wordWrap] is
  /// [MonacoWordWrap.wordWrapColumn].
  final int wordWrapColumn;

  /// `editor.wrappingIndent`.
  final MonacoWrappingIndent wrappingIndent;

  /// `editor.emptySelectionClipboard`.
  final bool emptySelectionClipboard;

  /// `editor.multiCursorPaste`.
  final MonacoMultiCursorPaste multiCursorPaste;

  /// `editor.columnSelection`.
  final bool columnSelection;

  /// `editor.dragAndDrop` (upstream `EditorOption.dragAndDrop`, default true):
  /// "Controls whether the editor should allow moving selections via drag and
  /// drop."
  ///
  /// Ported by `MonacoEditorView`'s selection press handler: it refuses to arm
  /// a text drag when false, so a drag that starts inside a selection keeps
  /// selecting instead of moving the selected text.
  final bool dragAndDrop;

  /// `editor.quickSuggestions`; `quickSuggestions: true/false/'on'/'off'`
  /// shorthands are normalized to the per-token-type object like upstream
  /// `EditorQuickSuggestions.validate`.
  final MonacoQuickSuggestionsOptions quickSuggestions;

  /// `editor.acceptSuggestionOnEnter`.
  final MonacoAcceptSuggestionOnEnter acceptSuggestionOnEnter;

  /// `editor.suggestSelection` (`first` / `recentlyUsed` /
  /// `recentlyUsedByPrefix`).
  final MonacoSuggestSelection suggestSelection;

  /// `editor.tabCompletion`.
  final MonacoTabCompletion tabCompletion;

  /// `editor.snippetSuggestions` (`top` / `bottom` / `inline` / `none`).
  final MonacoSnippetSuggestions snippetSuggestions;

  /// `editor.wordBasedSuggestions`.
  final MonacoWordBasedSuggestions wordBasedSuggestions;

  /// `editor.inlineSuggest`.
  final MonacoInlineSuggestOptions inlineSuggest;

  /// `editor.mouseWheelScrollSensitivity`.
  final double mouseWheelScrollSensitivity;

  /// `editor.fastScrollSensitivity`.
  final double fastScrollSensitivity;

  /// `editor.scrollPredominantAxis`.
  final bool scrollPredominantAxis;

  /// `editor.scrollBeyondLastLine`.
  final bool scrollBeyondLastLine;

  /// `editor.scrollBeyondLastColumn`.
  final int scrollBeyondLastColumn;

  /// `editor.revealHorizontalRightPadding` (upstream default 15, range
  /// `0..1000`, `editorOptions.ts:6794-6797`).
  ///
  /// The right-hand padding added to the horizontal reveal box in
  /// `ViewLines._computeScrollLeftToReveal` (`viewLines.ts:784-838`, `:821-823`)
  /// — `boxEndX += this._revealHorizontalRightPadding` after
  /// `boxStartX = Math.max(0, boxStartX - HORIZONTAL_EXTRA_PX)` (`:101`, `30`).
  /// The diff editor overrides the modified / unified pane to
  /// `defaultValue + OverviewRulerFeature.ENTIRE_DIFF_OVERVIEW_WIDTH` (`15 + 30
  /// = 45`, `diffEditorEditors.ts:174`); the original pane keeps this value.
  final int revealHorizontalRightPadding;

  /// `editor.lineNumbers` render type (upstream `'off' | 'on' | 'relative' |
  /// 'interval'`, or [MonacoLineNumbers.custom] when the option was given a
  /// [LineNumberRenderFn]).
  final MonacoLineNumbers lineNumbers;

  /// Upstream `InternalEditorRenderLineNumbersOptions.renderFn`
  /// (`editorOptions.ts:4022-4025`): the host's `(lineNumber) => string`
  /// function when `lineNumbers` was given a function, else `null` (the
  /// captured default `{renderType: On, renderFn: null}`). Mirrors
  /// `EditorRenderLineNumbersOption.validate`: only a function value produces
  /// a non-null `renderFn`; any other value clears it.
  final LineNumberRenderFn? lineNumbersRenderFn;

  /// `editor.lineNumbersMinChars` (upstream default 5, range `1..300`).
  ///
  /// The line-number column is at least this many digits wide, regardless of
  /// the document's line count (upstream `EditorLayoutInfoComputer`:
  /// `Math.max(lineNumbersDigitCount, lineNumbersMinChars)`).
  final int lineNumbersMinChars;

  /// `editor.lineDecorationsWidth` (upstream `EditorLineDecorationsWidth`,
  /// default `10`, `editorOptions.ts:3446-3470`): computed pixel width of the
  /// decoration column between line numbers and text, *before* the 16px
  /// folding-controls addition (`editorOptions.ts:3050-3053`).
  ///
  /// Upstream accepts `number | string` (`'24'`, `'24px'`, `'2ch'`, …). For
  /// non-`ch` inputs this is the exact validated/clamped integer in `0..1000`.
  /// For `'Nch'` inputs it is computed with
  /// [_fallbackLineDecorationsWidthCharWidth]; views rendering with real font
  /// metrics should call [lineDecorationsWidthInPixels] with the measured
  /// `fontInfo.typicalHalfwidthCharacterWidth` (`_metrics.charWidth` in
  /// `SemiCodeEditor`) so `ch` multiples track the live font and zoom.
  final int lineDecorationsWidth;

  /// Result of upstream `EditorLineDecorationsWidth.validate`
  /// (`editorOptions.ts:3454-3461`): a non-negative integer pixel value in
  /// `0..1000`, or a negative `double` encoding a `ch` multiple (`-2.5` for
  /// `'2.5ch'`). Preserved across [copyWith] so `ch` widths are not flattened
  /// into a fixed pixel snapshot.
  final num lineDecorationsWidthValidated;

  /// Fallback `typicalHalfwidthCharacterWidth` (in logical px) used to compute
  /// [lineDecorationsWidth] from an `'Nch'` input when no font measurement is
  /// available at the options layer.
  static const double _fallbackLineDecorationsWidthCharWidth = 8;

  static final RegExp _lineDecorationsChPattern = RegExp(r'^\d+(\.\d+)?ch$');
  static final RegExp _jsWhitespacePrefix = RegExp(
    r'^[\t\n\x0B\f\r \u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000\ufeff]+',
  );
  static final RegExp _jsRadix10DigitsPrefix = RegExp(r'^[+-]?[0-9]+');

  /// 1:1 port of `EditorLineDecorationsWidth.validate`
  /// (`editorOptions.ts:3454-3461`).
  ///
  /// Returns a negative multiple when [input] matches `/^\d+(\.\d+)?ch$/`, and
  /// otherwise `clampedInt(input, 10, 0, 1000)` (`editorOptions.ts:1286-1297`).
  static num validateLineDecorationsWidth(Object? input) {
    if (input is String && _lineDecorationsChPattern.hasMatch(input)) {
      final double multiple = double.parse(
        input.substring(0, input.length - 2),
      );
      return -multiple; // negative numbers signal a multiple
    }
    final num? numeric = input is String
        ? _jsParseInt10(input)
        : (input is num ? input : null);
    return _lineDecorationsClampedInt(numeric, 10, 0, 1000);
  }

  /// 1:1 port of `EditorLineDecorationsWidth.compute`
  /// (`editorOptions.ts:3463-3470`) for a value produced by
  /// [validateLineDecorationsWidth]: negative values are `ch` multiples scaled
  /// by `env.fontInfo.typicalHalfwidthCharacterWidth` and passed through
  /// `clampedInt(..., 10, 0, 1000)` (integer `r | 0` truncation).
  static int computeLineDecorationsWidth(
    num validatedValue, {
    required double typicalHalfwidthCharacterWidth,
  }) {
    if (validatedValue < 0) {
      return _lineDecorationsClampedInt(
        -validatedValue * typicalHalfwidthCharacterWidth,
        10,
        0,
        1000,
      );
    }
    return _lineDecorationsClampedInt(validatedValue, 10, 0, 1000);
  }

  /// One-step upstream `validate` + `compute` of a raw `lineDecorationsWidth`
  /// input given `typicalHalfwidthCharacterWidth`.
  static int resolveLineDecorationsWidth(
    Object? input, {
    required double typicalHalfwidthCharacterWidth,
  }) => computeLineDecorationsWidth(
    validateLineDecorationsWidth(input),
    typicalHalfwidthCharacterWidth: typicalHalfwidthCharacterWidth,
  );

  /// Upstream `options.get(EditorOption.lineDecorationsWidth)` computed with
  /// the given `fontInfo.typicalHalfwidthCharacterWidth` (live font/zoom).
  int lineDecorationsWidthInPixels(double typicalHalfwidthCharacterWidth) =>
      computeLineDecorationsWidth(
        lineDecorationsWidthValidated,
        typicalHalfwidthCharacterWidth: typicalHalfwidthCharacterWidth,
      );

  static int _lineDecorationsClampedInt(
    num? value,
    int defaultValue,
    int minimum,
    int maximum,
  ) {
    // `typeof value !== 'number' || isNaN(value)` in upstream clampedInt. Note
    // Infinity is NOT rejected upstream: Math.min(max, Infinity) === max.
    if (value == null || (value is double && value.isNaN)) return defaultValue;
    double r = value.toDouble();
    if (r < minimum) r = minimum.toDouble();
    if (r > maximum) r = maximum.toDouble();
    return r.toInt(); // `r | 0` for r in [minimum, maximum] (0..1000)
  }

  /// JavaScript `parseInt(value, 10)`: strips leading ECMAScript whitespace,
  /// reads an optional `+`/`-` sign and the longest ASCII digit run (stops at
  /// `.`, `px`, `ch`, `x` in `0x10`, etc.), or returns `null` (JS NaN) when no
  /// digit run follows the optional sign. Parses via `double.parse` like JS so
  /// arbitrarily long digit strings saturate to ±Infinity and then clamp to
  /// `[minimum, maximum]` instead of overflowing a fixed-size Dart `int`.
  static double? _jsParseInt10(String value) {
    final String trimmed = value.replaceFirst(_jsWhitespacePrefix, '');
    final RegExpMatch? match = _jsRadix10DigitsPrefix.firstMatch(trimmed);
    if (match == null) return null;
    return double.parse(match.group(0)!);
  }

  /// `editor.selectedTextMatchMode`: how occurrences of the selected text are
  /// matched (`findOptions` reuses the Find widget's matchCase/wholeWord).
  final MonacoSelectedTextMatchMode selectedTextMatchMode;

  /// Legacy boolean view over [lineNumbers]: `true` unless the mode is
  /// [MonacoLineNumbers.off]. The option was a boolean subset before the four
  /// upstream modes landed, so this getter keeps those call sites working.
  bool get lineNumbersEnabled => lineNumbers != MonacoLineNumbers.off;

  /// Indentation guide rendering (M6 folds this into a nested guides option).
  final bool showIndentGuides;

  /// `editor.guides.bracketPairs` — `off` (`false`, the default), `active`
  /// (`'active'`: only the active bracket pair) or `all` (`true`).
  ///
  /// Consumed by `indent_guides_layer` / `bracket_pair_guides` (vertical
  /// bracket-pair guides; wave135).
  final MonacoBracketGuideMode bracketPairs;

  /// `editor.guides.bracketPairsHorizontal` — `off` (`false`), `active`
  /// (`'active'`, the default: only the active bracket pair) or `all` (`true`).
  final MonacoBracketGuideMode bracketPairsHorizontal;

  /// `editor.guides.highlightActiveBracketPair` (default `true`): the active
  /// bracket pair's guides use `editorBracketPairGuide.activeBackgroundN`
  /// (falling back to the bracket highlight colour) instead of the inactive
  /// palette.
  final bool highlightActiveBracketPair;

  /// `editor.guides.highlightActiveIndentation` (default `true`): `off` never
  /// highlights the active indent guide; `on` highlights it only on lines
  /// without bracket-pair guides; `always` keeps it even when they are present.
  final MonacoHighlightActiveIndentation highlightActiveIndentation;

  /// `editor.renderLineHighlight` (four modes).
  final MonacoRenderLineHighlight renderLineHighlight;

  /// `editor.renderLineHighlightOnlyWhenFocus` (default `false`):
  /// `AbstractLineHighlightOverlay._renderLineHighlightOnlyWhenFocus`
  /// (`currentLineHighlight.ts:41,68,116-123,184-198`): when true, the margin
  /// and content current-line highlights are painted only while the editor
  /// is focused (`_shouldRenderInMargin` / `_shouldRenderInContent` gate on
  /// `!onlyWhenFocus || _focused`).
  final bool renderLineHighlightOnlyWhenFocus;

  /// `editor.renderFinalNewline` (`'on' | 'off' | 'dimmed'`, default `'on'`):
  /// how the line-number gutter renders the final line when the file ends
  /// with a newline (`lineNumbers.ts:185-194`).
  final MonacoRenderFinalNewline renderFinalNewline;

  /// Legacy boolean view over [renderLineHighlight]; true for line/all.
  bool get showCurrentLine =>
      renderLineHighlight == MonacoRenderLineHighlight.line ||
      renderLineHighlight == MonacoRenderLineHighlight.all;

  /// Overlay scrollbar rendering.
  final bool showScrollbars;

  /// `editor.bracketPairColorization.enabled`.
  final bool bracketPairColorization;

  /// Whether Enter applies the language indentation rules (M3/M6).
  final MonacoAutoIndent autoIndent;

  /// Whether typing an opening bracket/quote inserts its closing pair (M3/M6).
  final MonacoAutoClosingBehavior autoClosingBrackets;

  /// `editor.autoClosingQuotes`.
  final MonacoAutoClosingBehavior autoClosingQuotes;

  /// `editor.autoClosingOvertype`.
  final MonacoAutoClosingOvertype autoClosingOvertype;

  /// `editor.autoSurround`.
  final MonacoAutoSurround autoSurround;

  /// `editor.placeholder`: shown while the document is empty (M6).
  final String? placeholder;

  /// Normalized ruler columns sorted ascending (`0..10000`), for callers
  /// reading column-only lists. Derived from [rulerOptions]; equal columns are
  /// kept (upstream `EditorRulers.validate` sorts but never deduplicates).
  final List<int> rulers;

  /// Upstream computed `options.get(EditorOption.rulers)` value
  /// (`IRulerOption[]`, `editorOptions.ts:4101-4162`): normalized entries
  /// `{column, color}` sorted ascending by `column` (stable for ties), with
  /// `color: null` for numeric entries and non-array inputs yielding `const []`.
  final List<MonacoRulerOption> rulerOptions;

  /// Effective upstream-validated rulers: `extraOptions['rulers']` (raw map /
  /// mixed-list input from generic hosts) overrides [rulerOptions] when set,
  /// matching the `extraOptions['lineDecorationsWidth']` convention.
  List<MonacoRulerOption> get effectiveRulerOptions =>
      extraOptions.containsKey('rulers')
      ? validateRulers(extraOptions['rulers'])
      : rulerOptions;

  /// 1:1 port of `EditorRulers.validate` (`editorOptions.ts:4112-4133`).
  ///
  /// - Non-`List` input → `defaultValue` (`const <MonacoRulerOption>[]`).
  /// - Numeric element → `{column: clampedInt(v, 0, 0, 10000), color: null}`.
  /// - Map / [MonacoRulerOption] element → `column` via `clampedInt` (`parseInt`
  ///   base-10 for strings like `'80px'`→80, non-number/NaN→0, clamp `0..10000`,
  ///   integer truncation) and `color` string-or-null. Non-string `color`
  ///   values normalize to `null` (upstream keeps them verbatim, where any
  ///   non-CSS color is rejected by the browser and falls back to
  ///   `editorRuler.foreground` — same rendered result).
  /// - Other elements (`null`, bool, string) are skipped, not pushed.
  /// - Result is sorted ascending by `column`; ties keep input order (JS
  ///   `Array.prototype.sort` is stable; Dart `List.sort` alone is not).
  static List<MonacoRulerOption> validateRulers(Object? input) {
    if (input is! List) return const <MonacoRulerOption>[];
    int clampColumn(Object? raw) => _lineDecorationsClampedInt(
      raw is String
          ? _jsParseInt10(raw)
          : (raw is num ? raw : null),
      0,
      0,
      10000,
    );
    final List<MonacoRulerOption> rulers = <MonacoRulerOption>[];
    for (final Object? element in input) {
      if (element is num) {
        rulers.add(MonacoRulerOption(column: clampColumn(element)));
      } else if (element is MonacoRulerOption) {
        rulers.add(
          MonacoRulerOption(
            column: clampColumn(element.column),
            color: element.color,
          ),
        );
      } else if (element is Map) {
        final Object? rawColor = element['color'];
        rulers.add(
          MonacoRulerOption(
            column: clampColumn(element['column']),
            color: rawColor is String ? rawColor : null,
          ),
        );
      }
    }
    final List<int> order = List<int>.generate(rulers.length, (int i) => i);
    order.sort((int a, int b) {
      final int byColumn = rulers[a].column.compareTo(rulers[b].column);
      return byColumn != 0 ? byColumn : a.compareTo(b);
    });
    return List<MonacoRulerOption>.unmodifiable(<MonacoRulerOption>[
      for (final int i in order) rulers[i],
    ]);
  }

  /// Whether the editor shows a minimap on the right (M6).
  final bool minimap;

  /// Whether the editor shows a glyph margin left of the line numbers (M6).
  final bool glyphMargin;

  /// `editor.renderWhitespace`; full five-mode rendering is M3 (G-2.6).
  final MonacoRenderWhitespace renderWhitespace;

  /// Whether Ctrl/Cmd + mouse wheel changes the font size (M6).
  final bool mouseWheelZoom;

  /// Whether enclosing scopes are pinned at the top while scrolling (M6).
  final bool stickyScroll;

  /// `editor.stablePeek` (`editorConfigurationSchema.ts:89-93`, default
  /// `false`): "Keep peek editors open even when double-clicking their content
  /// or when hitting `Escape`."
  ///
  /// Not an `EditorOption` (`editorOptions.ts` has no `stablePeek` entry) and
  /// not one of the captured standalone construction options: it is a
  /// configuration-schema key the port reads through [optionValue] /
  /// `SemiCodeEditor` publishes as `config.editor.stablePeek`. It gates the
  /// `closeReferenceSearch` binding (`!config.editor.stablePeek`) and keeps
  /// the references peek open on `Escape` / an editor `'open'` selection.
  final bool stablePeek;

  /// Overtype (insert vs overwrite) input mode (M6).
  final bool overtype;

  /// `editor.quickSuggestionsDelay`.
  final int quickSuggestionsDelay;

  /// `editor.suggestOnTriggerCharacters`.
  final bool suggestOnTriggerCharacters;

  /// `editor.acceptSuggestionOnCommitCharacter`.
  final bool acceptSuggestionOnCommitCharacter;

  /// `editor.domReadOnly`; disconnects the platform input client without
  /// changing command-level [readOnly].
  final bool domReadOnly;

  /// `editor.readOnlyMessage`; exposed as a semantics hint when read-only.
  final String? readOnlyMessage;

  /// `editor.ariaLabel`.
  final String ariaLabel;

  /// `editor.ariaRequired` (explicit exception; stored for option parity).
  final bool ariaRequired;

  /// `editor.accessibilitySupport` (stored for option parity).
  final int accessibilitySupport;

  /// `editor.accessibilityPageSize` (stored for option parity).
  final int accessibilityPageSize;

  /// `editor.tabFocusMode` (stored for option parity).
  ///
  /// This is the per-editor override. The effective mode is
  /// `tabFocusMode || MonacoTabFocus.instance.tabFocusMode`; read it through
  /// `MonacoEditorController.tabMovesFocus`.
  final bool tabFocusMode;

  /// `editor.unusualLineTerminators`.
  final MonacoUnusualLineTerminators unusualLineTerminators;

  /// `editor.wordSeparators`.
  final String wordSeparators;

  /// `editor.multiCursorModifier`.
  final MonacoMultiCursorModifier multiCursorModifier;

  /// `editor.mouseMiddleClickAction` (`'default' | 'openLink' |
  /// 'ctrlLeftClick'`, default `'default'`; `editorOptions.ts:6645-6649,7102`).
  /// Consumed by the port's `ClickLinkGesture` implementation
  /// (`click_link_trigger_modifier.dart`): middle click with `openLink` opens
  /// document links / inlay-hint links without a modifier; `ctrlLeftClick`
  /// redirects middle click to a trigger-modified left click.
  final MonacoMouseMiddleClickAction mouseMiddleClickAction;

  /// `editor.cursorStyle`.
  final MonacoCursorStyle cursorStyle;

  /// `editor.cursorBlinking`.
  final MonacoCursorBlinking cursorBlinking;

  /// `editor.cursorWidth`; 0 selects the 2px default.
  final double cursorWidth;

  /// `editor.folding`.
  final bool folding;

  /// `editor.foldingHighlight`.
  ///
  /// Upstream `FoldingDecorationProvider.showFoldingHighlights`: a collapsed
  /// range carries the `folded-background` decoration (`editor.foldBackground`)
  /// only while this is on. High-contrast themes register that color as null.
  final bool foldingHighlight;

  /// `editor.unfoldOnClickAfterEndOfLine`.
  ///
  /// Upstream `FoldingController._unfoldOnClickAfterEndOfLine`: clicking the
  /// empty content after a collapsed fold's head line unfolds that region.
  final bool unfoldOnClickAfterEndOfLine;

  /// `editor.showFoldingControls`.
  final MonacoShowFoldingControls showFoldingControls;

  /// `editor.foldingMaximumRegions`.
  final int foldingMaximumRegions;

  /// `editor.foldingImportsByDefault`.
  ///
  /// Upstream `FoldingController.triggerFoldingModelChanged`: once per folding
  /// model, the computed ranges typed `imports` (`FoldingRangeKind.Imports`)
  /// are collapsed through `setCollapsedAllOfType`, so an import block starts
  /// folded.
  final bool foldingImportsByDefault;

  /// `editor.foldingStrategy`.
  ///
  /// Upstream `FoldingController.getRangeProvider`: `indentation` always uses
  /// the `IndentRangeProvider`, `auto` prefers the registered providers and
  /// falls back to the indentation provider when none answer.
  final MonacoFoldingStrategy foldingStrategy;

  /// `editor.matchBrackets`.
  final MonacoMatchBrackets matchBrackets;

  /// `editor.find` subset.
  final MonacoFindOptions find;

  /// `editor.inlayHints` subset.
  final MonacoInlayHintsOptions inlayHints;

  /// `editor.parameterHints` subset.
  final MonacoParameterHintsOptions parameterHints;

  /// `editor.suggest` subset.
  final MonacoSuggestOptions suggest;

  /// `editor.codeLens`.
  final bool codeLens;

  /// `editor.colorDecorators`.
  final bool colorDecorators;

  /// `editor.colorDecoratorsActivatedOn` (upstream `EditorOption.
  /// colorDecoratorActivatedOn`): whether the picker opens on click, hover or
  /// both.
  final MonacoColorDecoratorActivatedOn colorDecoratorActivatedOn;

  /// `editor.colorDecoratorsLimit`: maximum number of inline color decorators
  /// (upstream default 500, range `1..1000000`).
  final int colorDecoratorsLimit;

  /// `editor.defaultColorDecorators` (`auto` / `always` / `never`).
  ///
  /// Upstream `EditorOption.defaultColorDecorators`: controls whether the
  /// built-in [DefaultDocumentColorProvider] participates in
  /// `getColors`/`_findColorData` (see `DocumentColorService.provideColors`).
  final MonacoDefaultColorDecorators defaultColorDecorators;

  /// `editor.links`.
  final bool links;

  /// `definitionLinkOpensInPeek` (`editorOptions.ts:6723-6725`, default
  /// false): "Controls whether the Go to Definition mouse gesture always
  /// opens the peek widget."
  ///
  /// Consumed by the inlay-hint label-part click
  /// (`inlayHintsLocations.ts:104-110` `canPeek = !openToSide &&
  /// definitionLinkOpensInPeek && !isInPeek`) and, once the residual is
  /// ported, the Ctrl-hover definition link
  /// (`goToDefinitionAtPosition.ts:306`).
  final bool definitionLinkOpensInPeek;

  /// Model option `detectIndentation` (default true).
  final bool detectIndentation;

  /// Model option `trimAutoWhitespace` (explicit exception; not implemented).
  final bool trimAutoWhitespace;

  /// Model option `largeFileOptimizations` (explicit exception).
  final bool largeFileOptimizations;

  /// `editor.bracketPairColorization.independentColorPoolPerBracketType`
  /// (explicit exception; stored for option parity).
  final bool independentColorPoolPerBracketType;

  /// `editor.maxTokenizationLineLength`: a line whose length is at or above
  /// this value is not tokenized (`line.length >= max`).
  ///
  /// Upstream declares it as a standalone construction option
  /// (`IStandaloneEditorConstructionOptions.maxTokenizationLineLength`,
  /// `standalone/browser/standaloneCodeEditor.ts:151`) and as the
  /// configuration-schema key `editor.maxTokenizationLineLength` (integer,
  /// default 20000; `common/config/editorConfigurationSchema.ts:94-98`).
  /// `MonarchTokenizer` (`monarchLexer.ts:430/480/489`) and the workbench
  /// TextMate wrapper (`TokenizationSupportWithLineLimit`,
  /// `tokenizationSupportWithLineLimit.ts:40`) skip tokenization of such a
  /// line and return the null tokenization with the line's start state
  /// unchanged. It is not one of the 180 `EditorOption` keys, hence the
  /// separate `monacoStandaloneOptionSpecs` entry in `options_registry.dart`.
  ///
  /// The port applies the threshold in `LanguageTokenizationRegistry`,
  /// `TextModelTokenization` (registry-bound) and `SyntaxHighlighter`; the
  /// `Monaco` facade mirrors this value from its created/attached editors into
  /// its tokenizer registry. The value is not clamped: like upstream, a value
  /// of 0 (or less) skips tokenization of every non-empty line.
  final int maxTokenizationLineLength;

  /// Explicit-exception option overrides for keys not yet modelled as fields.
  final Map<String, Object?> extraOptions;

  /// Returns a copy with the given fields replaced.
  MonacoEditorOptions copyWith({
    bool? readOnly,
    double? fontSize,
    int? zoomLevel,
    double? lineHeight,
    double? paddingTop,
    double? paddingBottom,
    Object? fontFamily = _unset,
    double? letterSpacing,
    int? tabSize,
    bool? insertSpaces,
    MonacoWordWrap? wordWrap,
    int? wordWrapColumn,
    MonacoWrappingIndent? wrappingIndent,
    bool? emptySelectionClipboard,
    MonacoMultiCursorPaste? multiCursorPaste,
    bool? columnSelection,
    bool? dragAndDrop,
    Object? quickSuggestions = _unset,
    int? quickSuggestionsDelay,
    bool? suggestOnTriggerCharacters,
    bool? acceptSuggestionOnCommitCharacter,
    MonacoAcceptSuggestionOnEnter? acceptSuggestionOnEnter,
    MonacoSuggestSelection? suggestSelection,
    MonacoTabCompletion? tabCompletion,
    MonacoSnippetSuggestions? snippetSuggestions,
    MonacoWordBasedSuggestions? wordBasedSuggestions,
    MonacoInlineSuggestOptions? inlineSuggest,
    double? mouseWheelScrollSensitivity,
    double? fastScrollSensitivity,
    bool? scrollPredominantAxis,
    bool? scrollBeyondLastLine,
    int? scrollBeyondLastColumn,
    int? revealHorizontalRightPadding,
    Object? lineNumbers,
    int? lineNumbersMinChars,
    Object? lineDecorationsWidth,
    Object? selectedTextMatchMode,
    bool? showIndentGuides,
    MonacoBracketGuideMode? bracketPairs,
    MonacoBracketGuideMode? bracketPairsHorizontal,
    bool? highlightActiveBracketPair,
    MonacoHighlightActiveIndentation? highlightActiveIndentation,
    bool? showCurrentLine,
    MonacoRenderLineHighlight? renderLineHighlight,
    bool? renderLineHighlightOnlyWhenFocus,
    Object? renderFinalNewline,
    bool? showScrollbars,
    bool? bracketPairColorization,
    MonacoAutoIndent? autoIndent,
    MonacoAutoClosingBehavior? autoClosingBrackets,
    MonacoAutoClosingBehavior? autoClosingQuotes,
    MonacoAutoClosingOvertype? autoClosingOvertype,
    MonacoAutoSurround? autoSurround,
    Object? placeholder = _unset,
    Object? rulers = _unset,
    bool? minimap,
    bool? glyphMargin,
    MonacoRenderWhitespace? renderWhitespace,
    bool? mouseWheelZoom,
    bool? stickyScroll,
    bool? stablePeek,
    bool? overtype,
    bool? domReadOnly,
    Object? readOnlyMessage = _unset,
    String? ariaLabel,
    bool? ariaRequired,
    int? accessibilitySupport,
    int? accessibilityPageSize,
    bool? tabFocusMode,
    MonacoUnusualLineTerminators? unusualLineTerminators,
    String? wordSeparators,
    MonacoMultiCursorModifier? multiCursorModifier,
    Object? mouseMiddleClickAction,
    MonacoCursorStyle? cursorStyle,
    MonacoCursorBlinking? cursorBlinking,
    double? cursorWidth,
    bool? folding,
    bool? foldingHighlight,
    bool? unfoldOnClickAfterEndOfLine,
    MonacoShowFoldingControls? showFoldingControls,
    int? foldingMaximumRegions,
    bool? foldingImportsByDefault,
    MonacoFoldingStrategy? foldingStrategy,
    MonacoMatchBrackets? matchBrackets,
    MonacoFindOptions? find,
    MonacoInlayHintsOptions? inlayHints,
    MonacoParameterHintsOptions? parameterHints,
    MonacoSuggestOptions? suggest,
    bool? codeLens,
    bool? colorDecorators,
    MonacoColorDecoratorActivatedOn? colorDecoratorActivatedOn,
    int? colorDecoratorsLimit,
    int? maxTokenizationLineLength,
    MonacoDefaultColorDecorators? defaultColorDecorators,
    bool? links,
    bool? definitionLinkOpensInPeek,
    bool? detectIndentation,
    bool? trimAutoWhitespace,
    bool? largeFileOptimizations,
    bool? independentColorPoolPerBracketType,
    Map<String, Object?>? extraOptions,
  }) {
    final num validatedLineDecorationsWidth = lineDecorationsWidth == null
        ? lineDecorationsWidthValidated
        : validateLineDecorationsWidth(lineDecorationsWidth);
    // `validate` keeps the render function only for a function value: an
    // omitted/copied custom mode carries [lineNumbersRenderFn] through, any
    // explicit non-function value (e.g. `'on'`) clears it.
    final Object? lineNumbersValue =
        lineNumbers ??
        (this.lineNumbers == MonacoLineNumbers.custom &&
                lineNumbersRenderFn != null
            ? lineNumbersRenderFn
            : this.lineNumbers);
    return MonacoEditorOptions(
      readOnly: readOnly ?? this.readOnly,
      fontSize: fontSize ?? this.fontSize,
      zoomLevel: zoomLevel ?? this.zoomLevel,
      lineHeight: lineHeight ?? this.lineHeight,
      paddingTop: paddingTop ?? this.paddingTop,
      paddingBottom: paddingBottom ?? this.paddingBottom,
      fontFamily: identical(fontFamily, _unset)
          ? this.fontFamily
          : fontFamily as String?,
      letterSpacing: letterSpacing ?? this.letterSpacing,
      tabSize: tabSize ?? this.tabSize,
      insertSpaces: insertSpaces ?? this.insertSpaces,
      wordWrap: wordWrap ?? this.wordWrap,
      wordWrapColumn: wordWrapColumn ?? this.wordWrapColumn,
      wrappingIndent: wrappingIndent ?? this.wrappingIndent,
      emptySelectionClipboard:
          emptySelectionClipboard ?? this.emptySelectionClipboard,
      multiCursorPaste: multiCursorPaste ?? this.multiCursorPaste,
      columnSelection: columnSelection ?? this.columnSelection,
      dragAndDrop: dragAndDrop ?? this.dragAndDrop,
      quickSuggestions: identical(quickSuggestions, _unset)
          ? this.quickSuggestions
          : MonacoQuickSuggestionsOptions.fromValue(quickSuggestions),
      quickSuggestionsDelay:
          quickSuggestionsDelay ?? this.quickSuggestionsDelay,
      suggestOnTriggerCharacters:
          suggestOnTriggerCharacters ?? this.suggestOnTriggerCharacters,
      acceptSuggestionOnCommitCharacter:
          acceptSuggestionOnCommitCharacter ??
          this.acceptSuggestionOnCommitCharacter,
      acceptSuggestionOnEnter:
          acceptSuggestionOnEnter ?? this.acceptSuggestionOnEnter,
      suggestSelection: suggestSelection ?? this.suggestSelection,
      tabCompletion: tabCompletion ?? this.tabCompletion,
      snippetSuggestions: snippetSuggestions ?? this.snippetSuggestions,
      wordBasedSuggestions: wordBasedSuggestions ?? this.wordBasedSuggestions,
      inlineSuggest: inlineSuggest ?? this.inlineSuggest,
      mouseWheelScrollSensitivity:
          mouseWheelScrollSensitivity ?? this.mouseWheelScrollSensitivity,
      fastScrollSensitivity:
          fastScrollSensitivity ?? this.fastScrollSensitivity,
      scrollPredominantAxis:
          scrollPredominantAxis ?? this.scrollPredominantAxis,
      scrollBeyondLastLine: scrollBeyondLastLine ?? this.scrollBeyondLastLine,
      scrollBeyondLastColumn:
          scrollBeyondLastColumn ?? this.scrollBeyondLastColumn,
      revealHorizontalRightPadding:
          revealHorizontalRightPadding ?? this.revealHorizontalRightPadding,
      // `validate` keeps the render function only for a function value: an
      // omitted/copied custom mode carries [lineNumbersRenderFn] through, any
      // explicit non-function value (e.g. `'on'`) clears it.
      lineNumbers: lineNumbersValue,
      lineNumbersMinChars: lineNumbersMinChars ?? this.lineNumbersMinChars,
      lineDecorationsWidth: lineDecorationsWidth ?? this.lineDecorationsWidth,
      lineDecorationsWidthValidated: validatedLineDecorationsWidth,
      selectedTextMatchMode:
          selectedTextMatchMode ?? this.selectedTextMatchMode,
      showIndentGuides: showIndentGuides ?? this.showIndentGuides,
      bracketPairs: bracketPairs ?? this.bracketPairs,
      bracketPairsHorizontal:
          bracketPairsHorizontal ?? this.bracketPairsHorizontal,
      highlightActiveBracketPair:
          highlightActiveBracketPair ?? this.highlightActiveBracketPair,
      highlightActiveIndentation:
          highlightActiveIndentation ?? this.highlightActiveIndentation,
      renderLineHighlight:
          renderLineHighlight ??
          (showCurrentLine == null
              ? this.renderLineHighlight
              : (showCurrentLine
                    ? MonacoRenderLineHighlight.line
                    : MonacoRenderLineHighlight.none)),
      renderLineHighlightOnlyWhenFocus:
          renderLineHighlightOnlyWhenFocus ??
          this.renderLineHighlightOnlyWhenFocus,
      renderFinalNewline: renderFinalNewline == null
          ? this.renderFinalNewline
          : MonacoRenderFinalNewline.fromValue(renderFinalNewline),
      showScrollbars: showScrollbars ?? this.showScrollbars,
      bracketPairColorization:
          bracketPairColorization ?? this.bracketPairColorization,
      autoIndent: autoIndent ?? this.autoIndent,
      autoClosingBrackets: autoClosingBrackets ?? this.autoClosingBrackets,
      autoClosingQuotes: autoClosingQuotes ?? this.autoClosingQuotes,
      autoClosingOvertype: autoClosingOvertype ?? this.autoClosingOvertype,
      autoSurround: autoSurround ?? this.autoSurround,
      placeholder: identical(placeholder, _unset)
          ? this.placeholder
          : placeholder as String?,
      rulers: identical(rulers, _unset) ? rulerOptions : rulers,
      minimap: minimap ?? this.minimap,
      glyphMargin: glyphMargin ?? this.glyphMargin,
      renderWhitespace: renderWhitespace ?? this.renderWhitespace,
      mouseWheelZoom: mouseWheelZoom ?? this.mouseWheelZoom,
      stickyScroll: stickyScroll ?? this.stickyScroll,
      stablePeek: stablePeek ?? this.stablePeek,
      overtype: overtype ?? this.overtype,
      domReadOnly: domReadOnly ?? this.domReadOnly,
      readOnlyMessage: identical(readOnlyMessage, _unset)
          ? this.readOnlyMessage
          : readOnlyMessage as String?,
      ariaLabel: ariaLabel ?? this.ariaLabel,
      ariaRequired: ariaRequired ?? this.ariaRequired,
      accessibilitySupport: accessibilitySupport ?? this.accessibilitySupport,
      accessibilityPageSize:
          accessibilityPageSize ?? this.accessibilityPageSize,
      tabFocusMode: tabFocusMode ?? this.tabFocusMode,
      unusualLineTerminators:
          unusualLineTerminators ?? this.unusualLineTerminators,
      wordSeparators: wordSeparators ?? this.wordSeparators,
      multiCursorModifier: multiCursorModifier ?? this.multiCursorModifier,
      mouseMiddleClickAction: mouseMiddleClickAction == null
          ? this.mouseMiddleClickAction
          : MonacoMouseMiddleClickAction.fromValue(mouseMiddleClickAction),
      cursorStyle: cursorStyle ?? this.cursorStyle,
      cursorBlinking: cursorBlinking ?? this.cursorBlinking,
      cursorWidth: cursorWidth ?? this.cursorWidth,
      folding: folding ?? this.folding,
      foldingHighlight: foldingHighlight ?? this.foldingHighlight,
      unfoldOnClickAfterEndOfLine:
          unfoldOnClickAfterEndOfLine ?? this.unfoldOnClickAfterEndOfLine,
      showFoldingControls: showFoldingControls ?? this.showFoldingControls,
      foldingMaximumRegions:
          foldingMaximumRegions ?? this.foldingMaximumRegions,
      foldingImportsByDefault:
          foldingImportsByDefault ?? this.foldingImportsByDefault,
      foldingStrategy: foldingStrategy ?? this.foldingStrategy,
      matchBrackets: matchBrackets ?? this.matchBrackets,
      find: find ?? this.find,
      inlayHints: inlayHints ?? this.inlayHints,
      parameterHints: parameterHints ?? this.parameterHints,
      suggest: suggest ?? this.suggest,
      codeLens: codeLens ?? this.codeLens,
      colorDecorators: colorDecorators ?? this.colorDecorators,
      colorDecoratorActivatedOn:
          colorDecoratorActivatedOn ?? this.colorDecoratorActivatedOn,
      colorDecoratorsLimit: colorDecoratorsLimit ?? this.colorDecoratorsLimit,
      maxTokenizationLineLength:
          maxTokenizationLineLength ?? this.maxTokenizationLineLength,
      defaultColorDecorators:
          defaultColorDecorators ?? this.defaultColorDecorators,
      links: links ?? this.links,
      definitionLinkOpensInPeek:
          definitionLinkOpensInPeek ?? this.definitionLinkOpensInPeek,
      detectIndentation: detectIndentation ?? this.detectIndentation,
      trimAutoWhitespace: trimAutoWhitespace ?? this.trimAutoWhitespace,
      largeFileOptimizations:
          largeFileOptimizations ?? this.largeFileOptimizations,
      independentColorPoolPerBracketType:
          independentColorPoolPerBracketType ??
          this.independentColorPoolPerBracketType,
      extraOptions: extraOptions ?? this.extraOptions,
    );
  }

  /// The upstream-shaped value of an editor option key.
  ///
  /// Implemented keys are derived from the typed fields (so a mismatch with the
  /// captured upstream default is a real bug); keys marked as explicit
  /// exceptions return [extraOptions] when set, otherwise the captured default.
  Object? optionValue(String key) {
    Map<String, Object?> sub(String baseKey) => <String, Object?>{
      ...(monacoOptionDefaults[baseKey]! as Map<String, Object?>),
    };
    switch (key) {
      case 'readOnly':
        return readOnly;
      case 'domReadOnly':
        return domReadOnly;
      case 'readOnlyMessage':
        return readOnlyMessage;
      case 'dragAndDrop':
        return dragAndDrop;
      case 'ariaLabel':
        return ariaLabel;
      case 'ariaRequired':
        return ariaRequired;
      case 'accessibilitySupport':
        return accessibilitySupport;
      case 'accessibilityPageSize':
        return accessibilityPageSize;
      case 'tabFocusMode':
        return tabFocusMode;
      case 'unusualLineTerminators':
        return unusualLineTerminators.name;
      case 'fontSize':
        return fontSize;
      case 'lineHeight':
        return lineHeight;
      case 'fontFamily':
        return fontFamily;
      case 'letterSpacing':
        return letterSpacing;
      case 'padding':
        return <String, Object?>{'top': paddingTop, 'bottom': paddingBottom};
      case 'wordWrap':
        return wordWrap.name;
      case 'wordWrapColumn':
        return wordWrapColumn;
      case 'wrappingIndent':
        return wrappingIndent.index;
      case 'emptySelectionClipboard':
        return emptySelectionClipboard;
      case 'multiCursorPaste':
        return multiCursorPaste.name;
      case 'columnSelection':
        return columnSelection;
      case 'quickSuggestions':
        return quickSuggestions.toJsonValue();
      case 'quickSuggestionsDelay':
        return quickSuggestionsDelay;
      case 'suggestOnTriggerCharacters':
        return suggestOnTriggerCharacters;
      case 'acceptSuggestionOnCommitCharacter':
        return acceptSuggestionOnCommitCharacter;
      case 'acceptSuggestionOnEnter':
        return acceptSuggestionOnEnter.name;
      case 'suggestSelection':
        return suggestSelection.name;
      case 'tabCompletion':
        return tabCompletion.name;
      case 'snippetSuggestions':
        return snippetSuggestions.name;
      case 'wordBasedSuggestions':
        return wordBasedSuggestions.name;
      case 'inlineSuggest':
        return inlineSuggest.toJsonValue(subOptions: sub('inlineSuggest'));
      case 'mouseWheelScrollSensitivity':
        return mouseWheelScrollSensitivity;
      case 'fastScrollSensitivity':
        return fastScrollSensitivity;
      case 'scrollPredominantAxis':
        return scrollPredominantAxis;
      case 'scrollBeyondLastLine':
        return scrollBeyondLastLine;
      case 'scrollBeyondLastColumn':
        return scrollBeyondLastColumn;
      case 'revealHorizontalRightPadding':
        return revealHorizontalRightPadding;
      case 'selectedTextMatchMode':
        return selectedTextMatchMode.key;
      case 'lineNumbers':
        return <String, Object?>{
          'renderType': lineNumbers.renderType,
          'renderFn': lineNumbersRenderFn,
        };
      case 'lineNumbersMinChars':
        return lineNumbersMinChars;
      case 'lineDecorationsWidth':
        return lineDecorationsWidth;
      case 'bracketPairGuides':
        return <String, Object?>{
          'bracketPairs': bracketPairs.jsonValue,
          'bracketPairsHorizontal': bracketPairsHorizontal.jsonValue,
          'highlightActiveBracketPair': highlightActiveBracketPair,
          'indentation': showIndentGuides,
          'highlightActiveIndentation': highlightActiveIndentation.jsonValue,
        };
      case 'renderLineHighlight':
        return renderLineHighlight.name;
      case 'renderLineHighlightOnlyWhenFocus':
        return renderLineHighlightOnlyWhenFocus;
      case 'renderFinalNewline':
        return renderFinalNewline.key;
      case 'scrollbar':
        // `ScrollbarVisibility`: Auto=1, Hidden=2, Visible=3 (upstream
        // `base/common/scrollable.ts`). `showScrollbars: false` is Hidden.
        return <String, Object?>{
          ...sub('scrollbar'),
          'vertical': showScrollbars ? 1 : 2,
          'horizontal': showScrollbars ? 1 : 2,
        };
      case 'bracketPairColorization':
        return <String, Object?>{
          ...sub('bracketPairColorization'),
          'enabled': bracketPairColorization,
          'independentColorPoolPerBracketType':
              independentColorPoolPerBracketType,
        };
      case 'autoIndent':
        return autoIndent.index;
      case 'autoClosingBrackets':
        return autoClosingBrackets.name;
      case 'autoClosingQuotes':
        return autoClosingQuotes.name;
      case 'autoClosingOvertype':
        return autoClosingOvertype.name;
      case 'autoSurround':
        return autoSurround.name;
      case 'placeholder':
        return placeholder;
      case 'rulers':
        return <Map<String, Object?>>[
          for (final MonacoRulerOption ruler in effectiveRulerOptions)
            ruler.toMap(),
        ];
      case 'minimap':
        return <String, Object?>{...sub('minimap'), 'enabled': minimap};
      case 'glyphMargin':
        return glyphMargin;
      case 'renderWhitespace':
        return renderWhitespace.name;
      case 'mouseWheelZoom':
        return mouseWheelZoom;
      case 'stickyScroll':
        return <String, Object?>{
          ...sub('stickyScroll'),
          'enabled': stickyScroll,
        };
      case 'stablePeek':
        // Typed field, with `extraOptions` accepted as an override for hosts
        // that configure schema keys through the generic map (e.g.
        // `extraOptions: {'stablePeek': true}`).
        return extraOptions.containsKey('stablePeek')
            ? extraOptions['stablePeek']
            : stablePeek;
      case 'wordSeparators':
        return wordSeparators;
      case 'multiCursorModifier':
        return multiCursorModifier.name;
      case 'mouseMiddleClickAction':
        return mouseMiddleClickAction.key;
      case 'cursorStyle':
        return cursorStyle.monacoValue;
      case 'cursorBlinking':
        return cursorBlinking.monacoValue;
      case 'cursorWidth':
        return cursorWidth;
      case 'folding':
        return folding;
      case 'foldingHighlight':
        return foldingHighlight;
      case 'unfoldOnClickAfterEndOfLine':
        return unfoldOnClickAfterEndOfLine;
      case 'showFoldingControls':
        return showFoldingControls.name;
      case 'foldingMaximumRegions':
        return foldingMaximumRegions;
      case 'foldingImportsByDefault':
        return foldingImportsByDefault;
      case 'foldingStrategy':
        return foldingStrategy.name;
      case 'matchBrackets':
        return matchBrackets.name;
      case 'find':
        return <String, Object?>{
          ...sub('find'),
          // Upstream values: `'never' | 'always' | 'selection'`; the Dart enum
          // names the last one `singleSelection`.
          'seedSearchStringFromSelection':
              find.seedSearchStringFromSelection ==
                  MonacoSeedSearchStringFromSelection.singleSelection
              ? 'selection'
              : find.seedSearchStringFromSelection.name,
          // Upstream values: `'never' | 'always' | 'multiline'`.
          'autoFindInSelection': find.autoFindInSelection.name,
          'findOnType': find.findOnType,
          'cursorMoveOnType': find.cursorMoveOnType,
          'loop': find.loop,
          'closeOnResult': find.closeOnResult,
          'addExtraSpaceOnTop': find.addExtraSpaceOnTop,
          'globalFindClipboard': find.globalFindClipboard,
          'history': find.history.name,
          'replaceHistory': find.replaceHistory.name,
        };
      case 'inlayHints':
        return <String, Object?>{
          ...sub('inlayHints'),
          'enabled': inlayHints.enabledMode.monacoValue,
          'fontSize': inlayHints.fontSize,
          'fontFamily': inlayHints.fontFamily,
          'padding': inlayHints.padding,
          'maximumLength': inlayHints.maximumLength,
        };
      case 'parameterHints':
        return <String, Object?>{
          ...sub('parameterHints'),
          'enabled': parameterHints.enabled,
          'cycle': parameterHints.cycle,
        };
      case 'suggest':
        return <String, Object?>{
          ...sub('suggest'),
          'showIcons': suggest.showIcons,
          'showInlineDetails': suggest.showInlineDetails,
          // VS Code 1.148-only `@internal` sub-option: it is absent from the
          // captured Monaco 0.57 `suggest` default (`options.json`), which the
          // 180-key parity check compares byte-for-byte. Include it only when
          // set so the default snapshot stays identical while a user value
          // still round-trips through `optionValue('suggest')`.
          if (suggest.fitWidthToDetails) 'fitWidthToDetails': true,
          'showStatusBar': suggest.showStatusBar,
          'preview': suggest.preview,
          'insertMode': suggest.insertMode.name,
          'selectionMode': suggest.selectionMode.name,
          'localityBonus': suggest.localityBonus,
          'showSnippets': suggest.showSnippets,
          'showDeprecated': suggest.showDeprecated,
          'filterGraceful': suggest.filterGraceful,
          'snippetsPreventQuickSuggestions':
              suggest.snippetsPreventQuickSuggestions,
          'showMethods': suggest.showMethods,
          'showFunctions': suggest.showFunctions,
          'showConstructors': suggest.showConstructors,
          'showFields': suggest.showFields,
          'showVariables': suggest.showVariables,
          'showClasses': suggest.showClasses,
          'showStructs': suggest.showStructs,
          'showInterfaces': suggest.showInterfaces,
          'showModules': suggest.showModules,
          'showProperties': suggest.showProperties,
          'showEvents': suggest.showEvents,
          'showOperators': suggest.showOperators,
          'showUnits': suggest.showUnits,
          'showValues': suggest.showValues,
          'showConstants': suggest.showConstants,
          'showEnums': suggest.showEnums,
          'showEnumMembers': suggest.showEnumMembers,
          'showKeywords': suggest.showKeywords,
          'showWords': suggest.showWords,
          'showColors': suggest.showColors,
          'showFiles': suggest.showFiles,
          'showReferences': suggest.showReferences,
          'showFolders': suggest.showFolders,
          'showTypeParameters': suggest.showTypeParameters,
          'showUsers': suggest.showUsers,
          'showIssues': suggest.showIssues,
          'shareSuggestSelections': suggest.shareSuggestSelections,
          'matchOnWordStartOnly': suggest.matchOnWordStartOnly,
        };
      case 'suggest.fitWidthToDetails':
        // VS Code 1.148-only nested `suggest` sub-option; kept outside the
        // 180-key reference and registered in `monacoStandaloneOptionSpecs`.
        return suggest.fitWidthToDetails;
      case 'codeLens':
        return codeLens;
      case 'colorDecorators':
        return colorDecorators;
      case 'colorDecoratorActivatedOn':
        return colorDecoratorActivatedOn.key;
      case 'colorDecoratorsLimit':
        return colorDecoratorsLimit;
      case 'maxTokenizationLineLength':
        return maxTokenizationLineLength;
      case 'defaultColorDecorators':
        // Upstream option values are the strings `'auto' | 'always' | 'never'`;
        // the enum member names match them.
        return defaultColorDecorators.name;
      case 'links':
        return links;
      case 'definitionLinkOpensInPeek':
        // Typed field, with `extraOptions` accepted as an override for hosts
        // that configure schema keys through the generic map (the
        // `stablePeek` convention; the key was extraOptions-only before
        // wave174).
        return extraOptions.containsKey('definitionLinkOpensInPeek')
            ? extraOptions['definitionLinkOpensInPeek']
            : definitionLinkOpensInPeek;
      default:
        return extraOptions.containsKey(key)
            ? extraOptions[key]
            : monacoOptionDefaults[key];
    }
  }

  @override
  bool operator ==(Object other) {
    return other is MonacoEditorOptions &&
        other.readOnly == readOnly &&
        other.fontSize == fontSize &&
        other.zoomLevel == zoomLevel &&
        other.lineHeight == lineHeight &&
        other.paddingTop == paddingTop &&
        other.paddingBottom == paddingBottom &&
        other.fontFamily == fontFamily &&
        other.letterSpacing == letterSpacing &&
        other.tabSize == tabSize &&
        other.insertSpaces == insertSpaces &&
        other.wordWrap == wordWrap &&
        other.wordWrapColumn == wordWrapColumn &&
        other.wrappingIndent == wrappingIndent &&
        other.emptySelectionClipboard == emptySelectionClipboard &&
        other.multiCursorPaste == multiCursorPaste &&
        other.columnSelection == columnSelection &&
        other.dragAndDrop == dragAndDrop &&
        other.quickSuggestions == quickSuggestions &&
        other.acceptSuggestionOnEnter == acceptSuggestionOnEnter &&
        other.suggestSelection == suggestSelection &&
        other.tabCompletion == tabCompletion &&
        other.snippetSuggestions == snippetSuggestions &&
        other.wordBasedSuggestions == wordBasedSuggestions &&
        other.inlineSuggest == inlineSuggest &&
        other.mouseWheelScrollSensitivity == mouseWheelScrollSensitivity &&
        other.fastScrollSensitivity == fastScrollSensitivity &&
        other.scrollPredominantAxis == scrollPredominantAxis &&
        other.scrollBeyondLastLine == scrollBeyondLastLine &&
        other.scrollBeyondLastColumn == scrollBeyondLastColumn &&
        other.revealHorizontalRightPadding == revealHorizontalRightPadding &&
        other.lineNumbers == lineNumbers &&
        identical(other.lineNumbersRenderFn, lineNumbersRenderFn) &&
        other.lineNumbersMinChars == lineNumbersMinChars &&
        other.lineDecorationsWidth == lineDecorationsWidth &&
        other.lineDecorationsWidthValidated == lineDecorationsWidthValidated &&
        other.selectedTextMatchMode == selectedTextMatchMode &&
        other.showIndentGuides == showIndentGuides &&
        other.bracketPairs == bracketPairs &&
        other.bracketPairsHorizontal == bracketPairsHorizontal &&
        other.highlightActiveBracketPair == highlightActiveBracketPair &&
        other.highlightActiveIndentation == highlightActiveIndentation &&
        other.renderLineHighlight == renderLineHighlight &&
        other.renderLineHighlightOnlyWhenFocus ==
            renderLineHighlightOnlyWhenFocus &&
        other.renderFinalNewline == renderFinalNewline &&
        other.showScrollbars == showScrollbars &&
        other.bracketPairColorization == bracketPairColorization &&
        other.autoIndent == autoIndent &&
        other.autoClosingBrackets == autoClosingBrackets &&
        other.autoClosingQuotes == autoClosingQuotes &&
        other.autoClosingOvertype == autoClosingOvertype &&
        other.autoSurround == autoSurround &&
        other.placeholder == placeholder &&
        _sameRulerOptions(other.rulerOptions, rulerOptions) &&
        other.minimap == minimap &&
        other.glyphMargin == glyphMargin &&
        other.renderWhitespace == renderWhitespace &&
        other.mouseWheelZoom == mouseWheelZoom &&
        other.stickyScroll == stickyScroll &&
        other.stablePeek == stablePeek &&
        other.overtype == overtype &&
        other.quickSuggestionsDelay == quickSuggestionsDelay &&
        other.suggestOnTriggerCharacters == suggestOnTriggerCharacters &&
        other.acceptSuggestionOnCommitCharacter ==
            acceptSuggestionOnCommitCharacter &&
        other.domReadOnly == domReadOnly &&
        other.readOnlyMessage == readOnlyMessage &&
        other.ariaLabel == ariaLabel &&
        other.ariaRequired == ariaRequired &&
        other.accessibilitySupport == accessibilitySupport &&
        other.accessibilityPageSize == accessibilityPageSize &&
        other.tabFocusMode == tabFocusMode &&
        other.unusualLineTerminators == unusualLineTerminators &&
        other.wordSeparators == wordSeparators &&
        other.multiCursorModifier == multiCursorModifier &&
        other.mouseMiddleClickAction == mouseMiddleClickAction &&
        other.cursorStyle == cursorStyle &&
        other.cursorBlinking == cursorBlinking &&
        other.cursorWidth == cursorWidth &&
        other.folding == folding &&
        other.foldingHighlight == foldingHighlight &&
        other.unfoldOnClickAfterEndOfLine == unfoldOnClickAfterEndOfLine &&
        other.showFoldingControls == showFoldingControls &&
        other.foldingMaximumRegions == foldingMaximumRegions &&
        other.foldingImportsByDefault == foldingImportsByDefault &&
        other.foldingStrategy == foldingStrategy &&
        other.matchBrackets == matchBrackets &&
        other.find == find &&
        other.inlayHints == inlayHints &&
        other.parameterHints == parameterHints &&
        other.suggest == suggest &&
        other.codeLens == codeLens &&
        other.colorDecorators == colorDecorators &&
        other.colorDecoratorActivatedOn == colorDecoratorActivatedOn &&
        other.colorDecoratorsLimit == colorDecoratorsLimit &&
        other.maxTokenizationLineLength == maxTokenizationLineLength &&
        other.defaultColorDecorators == defaultColorDecorators &&
        other.links == links &&
        other.definitionLinkOpensInPeek == definitionLinkOpensInPeek &&
        other.detectIndentation == detectIndentation &&
        other.trimAutoWhitespace == trimAutoWhitespace &&
        other.largeFileOptimizations == largeFileOptimizations &&
        other.independentColorPoolPerBracketType ==
            independentColorPoolPerBracketType &&
        _sameObjectMap(other.extraOptions, extraOptions);
  }

  @override
  int get hashCode => Object.hashAll(<Object?>[
    readOnly,
    dragAndDrop,
    fontSize,
    lineHeight,
    fontFamily,
    letterSpacing,
    tabSize,
    insertSpaces,
    wordWrap,
    wordWrapColumn,
    scrollBeyondLastLine,
    scrollBeyondLastColumn,
    revealHorizontalRightPadding,
    lineNumbers,
    lineNumbersRenderFn,
    lineNumbersMinChars,
    lineDecorationsWidth,
    lineDecorationsWidthValidated,
    showIndentGuides,
    bracketPairs,
    bracketPairsHorizontal,
    highlightActiveBracketPair,
    highlightActiveIndentation,
    showCurrentLine,
    renderLineHighlightOnlyWhenFocus,
    renderFinalNewline,
    showScrollbars,
    bracketPairColorization,
    autoIndent,
    autoClosingBrackets,
    placeholder,
    Object.hashAll(rulerOptions),
    minimap,
    glyphMargin,
    renderWhitespace,
    mouseWheelZoom,
    stickyScroll,
    stablePeek,
    overtype,
    quickSuggestionsDelay,
    suggestOnTriggerCharacters,
    acceptSuggestionOnCommitCharacter,
    quickSuggestions,
    acceptSuggestionOnEnter,
    suggestSelection,
    tabCompletion,
    snippetSuggestions,
    wordBasedSuggestions,
    inlineSuggest,
    domReadOnly,
    readOnlyMessage,
    ariaLabel,
    ariaRequired,
    accessibilitySupport,
    accessibilityPageSize,
    tabFocusMode,
    unusualLineTerminators,
    wordSeparators,
    multiCursorModifier,
    mouseMiddleClickAction,
    cursorStyle,
    cursorBlinking,
    cursorWidth,
    folding,
    foldingHighlight,
    unfoldOnClickAfterEndOfLine,
    showFoldingControls,
    foldingMaximumRegions,
    foldingImportsByDefault,
    foldingStrategy,
    matchBrackets,
    find,
    inlayHints,
    parameterHints,
    suggest,
    codeLens,
    colorDecorators,
    colorDecoratorActivatedOn,
    colorDecoratorsLimit,
    maxTokenizationLineLength,
    defaultColorDecorators,
    links,
    definitionLinkOpensInPeek,
    detectIndentation,
    trimAutoWhitespace,
    largeFileOptimizations,
    independentColorPoolPerBracketType,
    Object.hashAll(extraOptions.entries.map((e) => '${e.key}:${e.value}')),
  ]);

  @override
  String toString() =>
      'MonacoEditorOptions('
      'readOnly: $readOnly, fontSize: $fontSize, lineHeight: $lineHeight, '
      'zoomLevel: $zoomLevel, '
      'paddingTop: $paddingTop, paddingBottom: $paddingBottom, '
      'fontFamily: $fontFamily, letterSpacing: $letterSpacing, '
      'tabSize: $tabSize, insertSpaces: $insertSpaces, wordWrap: $wordWrap, '
      'wordWrapColumn: $wordWrapColumn, '
      'scrollBeyondLastLine: $scrollBeyondLastLine, lineNumbers: $lineNumbers, '
      'lineNumbersRenderFn: $lineNumbersRenderFn, '
      'lineNumbersMinChars: $lineNumbersMinChars, '
      'lineDecorationsWidth: $lineDecorationsWidth, '
      'selectedTextMatchMode: ${selectedTextMatchMode.name}, '
      'scrollBeyondLastColumn: $scrollBeyondLastColumn, '
      'revealHorizontalRightPadding: $revealHorizontalRightPadding, '
      'showIndentGuides: $showIndentGuides, '
      'bracketPairs: ${bracketPairs.name}, '
      'bracketPairsHorizontal: ${bracketPairsHorizontal.name}, '
      'highlightActiveBracketPair: $highlightActiveBracketPair, '
      'highlightActiveIndentation: ${highlightActiveIndentation.name}, '
      'showCurrentLine: $showCurrentLine, '
      'renderLineHighlightOnlyWhenFocus: $renderLineHighlightOnlyWhenFocus, '
      'renderFinalNewline: ${renderFinalNewline.key}, '
      'showScrollbars: $showScrollbars, '
      'bracketPairColorization: $bracketPairColorization, '
      'autoIndent: $autoIndent, autoClosingBrackets: $autoClosingBrackets, '
      'placeholder: $placeholder, rulers: $rulers, minimap: $minimap, '
      'glyphMargin: $glyphMargin, renderWhitespace: $renderWhitespace, '
      'mouseWheelZoom: $mouseWheelZoom, stickyScroll: $stickyScroll, '
      'stablePeek: $stablePeek, overtype: $overtype, '
      'maxTokenizationLineLength: $maxTokenizationLineLength)';
}

bool _sameRulerOptions(List<MonacoRulerOption> a, List<MonacoRulerOption> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _sameObjectMap(Map<String, Object?> a, Map<String, Object?> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final MapEntry<String, Object?> entry in a.entries) {
    if (!b.containsKey(entry.key) || b[entry.key] != entry.value) return false;
  }
  return true;
}

const Object _unset = Object();
