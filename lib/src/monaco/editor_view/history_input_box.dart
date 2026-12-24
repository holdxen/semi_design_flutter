// Flutter presentation for the find/replace history input box.
//
// The model half (`HistoryInputBoxModel`, `HistoryNavigator`,
// `FindWidgetSearchHistory`, `ReplaceWidgetHistory`) lives in
// `lib/src/monaco/find/history_input_box_model.dart` and ports VS Code's
// `base/browser/ui/inputbox/inputBox.ts` (`HistoryInputBox`),
// `base/common/history.ts` (`HistoryNavigator`) and the find widget's
// `findWidgetSearchHistory.ts` / `replaceWidgetHistory.ts` workspace stores.
//
// Upstream `HistoryInputBox` has NO dropdown list UI at the pinned revision
// (`bfbf12b35b9`): history is recalled with the `history.showPrevious` /
// `history.showNext` keybindings (Up / Down; `contextScopedHistoryWidget.ts`
// 105-145) and the placeholder gains ` or ⇅ for history` /
// ` (⇅ for history)` on focus while the history is non-empty
// (`inputBox.ts:713-756`). The dropdown panel, its history button, keyboard
// highlight and "newest first" list below are a port-only presentation layer
// that replaces the old find bar's in-memory cycle buttons. Everything else
// follows the upstream model:
//
//   * typed text is saved before history navigation (`showPreviousValue`
//     calls `addToHistory` when the value is not in history; `inputBox.ts:805-821`);
//   * Up / Down walk history, skip an identical value once, and clear the
//     input when stepping past the newest entry (`showNextValue`,
//     `inputBox.ts:793-803`);
//   * Enter submits and remembers the value (`findWidget.ts:444-455,1020-1026`);
//   * the find widget's regex validation closure is mirrored through
//     `validateFindRegex` / `findRegexValidator` and shown under the input
//     (`findWidget.ts:1004-1013`; `inputBox.ts:455-469`).
//
// Deviations from the DOM widget (all presentation-only):
//   * the dropdown panel is laid out inline beneath the input instead of an
//     overlay/context view (no `IContextViewProvider` equivalent);
//   * the history button is a port-only affordance; upstream reacts to the
//     global `history.showPrevious`/`history.showNext` keys only;
//   * Escape closes the dropdown first, then calls [HistoryInputBox.onEscape]
//     so the host can close the find widget;
//   * the keybinding-hint visibility is a `bool` (upstream
//     `showHistoryHint` is a live `() => showHistoryKeybindingHint(...)`); the
//     host may flip it when the keybinding service changes;
//   * the placeholder hint lifecycle is simplified to "suffix while focused
//     and the history is non-empty" (no MutationObserver on the `empty` class
//     attribute, no tooltip/hover delegate, no `showPlaceholderOnFocus`
//     option);
//   * text selection after recalling a value is collapsed at the end (the DOM
//     `input.value = ...` setter puts the caret at the end as well).
//
// Hosts with two instances (the find bar has find + replace) pass distinct
// [HistoryInputBoxKeys] so both coexist and existing field `ValueKey`s such as
// `monaco-find-search` / `monaco-find-replace` can be kept.
//
// Wiring into `SemiCodeEditor` is deliberately out of scope for this file.
// See the final report for the exact remaining wiring steps.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../find/history_input_box_model.dart';

/// Theme colours for [HistoryInputBox], resolved from the same Monaco color
/// ids the find widget / input box use, with the given fallback palette.
///
/// Hosts that have a `SemiCodeTheme` (`editor_view/semi_code_view.dart`) build
/// the palette without this file importing the whole view stack:
///
/// ```dart
/// HistoryInputBoxPalette.fromColors(
///   background: _theme.colors.background,
///   foreground: _theme.colors.foreground,
///   selection: _theme.colors.selection,
///   themeColors: _theme.themeColors,
/// )
/// ```
class HistoryInputBoxPalette {
  const HistoryInputBoxPalette({
    required this.inputBackground,
    required this.inputForeground,
    required this.inputBorder,
    required this.focusBorder,
    required this.placeholderForeground,
    required this.buttonForeground,
    required this.buttonHoverBackground,
    required this.buttonActiveBackground,
    required this.dropdownBackground,
    required this.dropdownBorder,
    required this.entryForeground,
    required this.entryHoverBackground,
    required this.entrySelectedBackground,
    required this.entrySelectedForeground,
    required this.validationForeground,
  });

  /// Resolves Monaco color ids (`input.background`, `dropdown.background`,
  /// `list.activeSelectionBackground`, `editorError.foreground`, ...) from a
  /// theme color map; missing keys fall back to [background] / [foreground] /
  /// [selection] and the existing find-bar opacity palette.
  factory HistoryInputBoxPalette.fromColors({
    required Color background,
    required Color foreground,
    required Color selection,
    Map<String, int> themeColors = const <String, int>{},
  }) {
    Color? resolve(String key) {
      final int? argb = themeColors[key];
      return argb == null ? null : Color(argb);
    }

    final Color inputBackground = resolve('input.background') ?? background;
    final Color inputForeground = resolve('input.foreground') ?? foreground;
    return HistoryInputBoxPalette(
      inputBackground: inputBackground,
      inputForeground: inputForeground,
      inputBorder:
          resolve('input.border') ?? foreground.withValues(alpha: 0.15),
      focusBorder: resolve('focusBorder') ?? const Color(0xFF007ACC),
      placeholderForeground:
          resolve('input.placeholderForeground') ??
          inputForeground.withValues(alpha: 0.4),
      buttonForeground:
          resolve('icon.foreground') ?? inputForeground.withValues(alpha: 0.72),
      buttonHoverBackground:
          resolve('toolbar.hoverBackground') ??
          inputForeground.withValues(alpha: 0.08),
      buttonActiveBackground:
          resolve('toolbar.activeBackground') ??
          inputForeground.withValues(alpha: 0.12),
      dropdownBackground:
          resolve('dropdown.background') ??
          resolve('editorWidget.background') ??
          background,
      dropdownBorder:
          resolve('dropdown.border') ??
          resolve('editorWidget.border') ??
          foreground.withValues(alpha: 0.2),
      entryForeground: resolve('list.foreground') ?? inputForeground,
      entryHoverBackground:
          resolve('list.hoverBackground') ?? foreground.withValues(alpha: 0.08),
      entrySelectedBackground:
          resolve('list.activeSelectionBackground') ?? selection,
      entrySelectedForeground:
          resolve('list.activeSelectionForeground') ?? inputForeground,
      validationForeground:
          resolve('editorError.foreground') ?? const Color(0xFFE51400),
    );
  }

  /// Fallback palette used when [HistoryInputBox.palette] is null (dark
  /// editor defaults, same polarity as `SemiCodeTheme.vsDark`).
  static final HistoryInputBoxPalette vsDark =
      HistoryInputBoxPalette.fromColors(
        background: const Color(0xFF1E1E1E),
        foreground: const Color(0xFFD4D4D4),
        selection: const Color(0xFF264F78),
      );

  final Color inputBackground;
  final Color inputForeground;
  final Color inputBorder;
  final Color focusBorder;
  final Color placeholderForeground;
  final Color buttonForeground;
  final Color buttonHoverBackground;
  final Color buttonActiveBackground;
  final Color dropdownBackground;
  final Color dropdownBorder;
  final Color entryForeground;
  final Color entryHoverBackground;
  final Color entrySelectedBackground;
  final Color entrySelectedForeground;
  final Color validationForeground;
}

/// Port-only history entry dropdown for a [HistoryInputBoxModel].
///
/// Dropdown order is newest first (`model.recentFirstHistory`); opening the
/// dropdown saves the currently typed text via `addToHistory()` (the same
/// "remember before navigating" rule upstream applies in `showPreviousValue`).
///
/// Hosts pass their existing `TextEditingController` / `FocusNode` (the find
/// widget's `_findSearchController` / `_findFocus`) and listen to
/// [onHistorySelected] to run the search/replace state change. The widget
/// itself also listens to the controller so the model value and validation
/// stay in sync with programmatic and typed changes.
class HistoryInputBox extends StatefulWidget {
  const HistoryInputBox({
    super.key,
    required this.model,
    this.controller,
    this.focusNode,
    this.palette,
    this.keys = HistoryInputBoxKeys.standard,
    this.placeholder = '',
    this.ariaLabel,
    this.showHistoryHint = true,
    this.showHistoryButton = true,
    this.historyButtonLabel = '历史',
    this.historyButtonSemanticLabel = '查找历史',
    this.historyButtonIcon,
    this.onChanged,
    this.onSubmitted,
    this.onHistorySelected,
    this.onEscape,
  });

  /// The upstream-derived history state.
  final HistoryInputBoxModel model;

  /// Optional host-owned controller. When provided it is the source of truth
  /// for the initial text (the model value is synced from it).
  final TextEditingController? controller;

  /// Optional host-owned focus node (the find widget's `_findFocus`).
  final FocusNode? focusNode;

  /// Palette source; defaults to [HistoryInputBoxPalette.vsDark].
  final HistoryInputBoxPalette? palette;

  /// Key set for the field / button / dropdown / rows; hosts with two
  /// instances (find + replace) pass distinct keys to keep finders and widget
  /// tests scoped (`HistoryInputBoxKeys(field: ValueKey('monaco-find-search'))`).
  final HistoryInputBoxKeys keys;

  /// Input placeholder (`Find` / `Replace` / `Filter (e.g. text)`); the
  /// history hint suffix is added while focused with a non-empty history.
  final String placeholder;

  /// Accessibility label for the text field.
  final String? ariaLabel;

  /// `showHistoryHint` in `HistoryInputBox`; `true` shows the `⇅ for history`
  /// placeholder suffix when focused and history is non-empty.
  final bool showHistoryHint;

  /// Whether to render the port-only history dropdown button.
  final bool showHistoryButton;

  /// Text of the history button (`历史` by default, matching the find bar's
  /// existing cycle buttons).
  final String historyButtonLabel;

  /// Semantics label of the history button.
  final String historyButtonSemanticLabel;

  /// Optional icon replacing [historyButtonLabel] (e.g. a codicon `history`).
  final Widget? historyButtonIcon;

  /// Fired on every input edit (text field `onChanged`).
  final ValueChanged<String>? onChanged;

  /// Fired on Enter when the dropdown is closed; the widget already called
  /// `model.addToHistory()` for the submitted value.
  final ValueChanged<String>? onSubmitted;

  /// Fired after a history entry is committed into the input: dropdown
  /// selection (always) or closed-dropdown Up/Down when the value changed.
  /// Hosts trigger the search / replace state change here.
  final ValueChanged<String>? onHistorySelected;

  /// Fired when Escape is pressed with the dropdown closed; hosts close the
  /// find widget here. (With the dropdown open, Escape only closes it.)
  final VoidCallback? onEscape;

  /// `ValueKey` of the text field.
  static const ValueKey<String> fieldKey = ValueKey<String>(
    'monaco-history-input-field',
  );

  /// `ValueKey` of the history button.
  static const ValueKey<String> historyButtonKey = ValueKey<String>(
    'monaco-history-input-button',
  );

  /// `ValueKey` of the dropdown panel (present only while open).
  static const ValueKey<String> dropdownKey = ValueKey<String>(
    'monaco-history-input-dropdown',
  );

  /// `ValueKey` of the validation message text (present only with an error).
  static const ValueKey<String> validationMessageKey = ValueKey<String>(
    'monaco-history-input-validation',
  );

  /// `ValueKey` of the `index`-th dropdown row (0 = newest).
  static ValueKey<String> entryKey(int index) =>
      ValueKey<String>('monaco-history-input-entry-$index');

  @override
  State<HistoryInputBox> createState() => HistoryInputBoxState();
}

/// Key set of [HistoryInputBox]'s parts.
///
/// [standard] uses the static `HistoryInputBox.*Key` defaults. The find bar
/// has two instances (find + replace); wiring passes its existing
/// `ValueKey<String>('monaco-find-search')` / `ValueKey<String>('monaco-find-replace')`
/// keys plus distinct history-button / dropdown / entry prefixes so both
/// instances coexist and existing find tests keep working.
class HistoryInputBoxKeys {
  const HistoryInputBoxKeys({
    this.field = HistoryInputBox.fieldKey,
    this.historyButton = HistoryInputBox.historyButtonKey,
    this.dropdown = HistoryInputBox.dropdownKey,
    this.validationMessage = HistoryInputBox.validationMessageKey,
    this.entryKeyPrefix = 'monaco-history-input-entry-',
  });

  final Key field;
  final Key historyButton;
  final Key dropdown;
  final Key validationMessage;
  final String entryKeyPrefix;

  /// Default keys (one [HistoryInputBox] in isolation / tests).
  static const HistoryInputBoxKeys standard = HistoryInputBoxKeys();

  Key entryKey(int index) => ValueKey<String>('$entryKeyPrefix$index');
}

/// State of [HistoryInputBox]; public so hosts can drive the dropdown through
/// a `GlobalKey<HistoryInputBoxState>` (tests inspect [highlightedIndex] and
/// [isDropdownOpen]).
class HistoryInputBoxState extends State<HistoryInputBox> {
  late TextEditingController _controller;
  late FocusNode _focusNode;

  bool _syncingController = false;
  bool _dropdownOpen = false;
  int _highlightedIndex = -1;

  /// Whether the dropdown panel is currently shown.
  bool get isDropdownOpen => _dropdownOpen;

  /// Index of the highlighted row in newest-first order; `-1` when closed.
  int get highlightedIndex => _highlightedIndex;

  @override
  void initState() {
    super.initState();
    _controller =
        widget.controller ?? TextEditingController(text: widget.model.value);
    _focusNode = widget.focusNode ?? FocusNode();
    // The controller (host-supplied or created from model.value) is the DOM
    // input's stand-in; it is the source of truth for the initial text.
    widget.model.value = _controller.text;
    _controller.addListener(_handleControllerChanged);
    _focusNode.addListener(_handleFocusChanged);
  }

  @override
  void didUpdateWidget(covariant HistoryInputBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _controller.removeListener(_handleControllerChanged);
      if (oldWidget.controller == null) {
        _controller.dispose();
      }
      _controller =
          widget.controller ?? TextEditingController(text: widget.model.value);
      _controller.addListener(_handleControllerChanged);
    }
    if (oldWidget.focusNode != widget.focusNode) {
      _focusNode.removeListener(_handleFocusChanged);
      if (oldWidget.focusNode == null) {
        _focusNode.dispose();
      }
      _focusNode = widget.focusNode ?? FocusNode();
      _focusNode.addListener(_handleFocusChanged);
    }
    if (oldWidget.model != widget.model) {
      widget.model.value = _controller.text;
      _dropdownOpen = false;
      _highlightedIndex = -1;
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_handleControllerChanged);
    _focusNode.removeListener(_handleFocusChanged);
    if (widget.controller == null) {
      _controller.dispose();
    }
    if (widget.focusNode == null) {
      _focusNode.dispose();
    }
    super.dispose();
  }

  void _handleControllerChanged() {
    if (_syncingController) return;
    widget.model.value = _controller.text;
    if (mounted) setState(() {});
  }

  void _handleFocusChanged() {
    if (!mounted) return;
    setState(() {
      if (!_focusNode.hasFocus && _dropdownOpen) {
        // Losing focus dismisses the transient dropdown.
        _dropdownOpen = false;
        _highlightedIndex = -1;
      }
    });
  }

  /// Opens the dropdown (same effect as tapping the history button).
  void openDropdown() {
    // `showPreviousValue` / `showNextValue` save the typed value before
    // navigating (`inputBox.ts:805-821`); opening the list does the same so a
    // typed query can be recalled from it.
    widget.model.addToHistory();
    final List<String> entries = widget.model.recentFirstHistory;
    if (entries.isEmpty) {
      setState(() {
        _dropdownOpen = false;
        _highlightedIndex = -1;
      });
      return;
    }
    setState(() {
      _dropdownOpen = true;
      _highlightedIndex = 0;
    });
    if (!_focusNode.hasFocus) {
      _focusNode.requestFocus();
    }
  }

  /// Closes the dropdown without changing the input value.
  void closeDropdown() {
    if (!_dropdownOpen) return;
    setState(() {
      _dropdownOpen = false;
      _highlightedIndex = -1;
    });
  }

  void _toggleDropdown() {
    if (_dropdownOpen) {
      closeDropdown();
    } else {
      openDropdown();
    }
  }

  /// Selects [entry] from the history list: fills the input, closes the list
  /// and notifies [HistoryInputBox.onHistorySelected].
  void selectHistoryEntry(String entry) {
    setState(() {
      _dropdownOpen = false;
      _highlightedIndex = -1;
    });
    // Port-only continuation helper: park the navigator on the selected entry
    // so a following Up/Down walks from there.
    widget.model.selectHistoryEntry(entry);
    _writeController(entry);
    if (!_focusNode.hasFocus) {
      _focusNode.requestFocus();
    }
    widget.onHistorySelected?.call(entry);
  }

  void _writeController(String value) {
    _syncingController = true;
    _controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    _syncingController = false;
    widget.model.value = value;
    if (mounted) setState(() {});
  }

  void _handleTextChanged(String value) {
    widget.onChanged?.call(value);
  }

  void _handleSubmitted(String value) {
    // `findWidget.ts:444-455` `_updateHistory`: add the current search /
    // replace string when the search state changes (Enter here).
    widget.model.addToHistory();
    setState(() {
      _dropdownOpen = false;
      _highlightedIndex = -1;
    });
    widget.onSubmitted?.call(value);
  }

  void _navigateHistory({required bool previous}) {
    final String before = _controller.text;
    if (previous) {
      widget.model.showPreviousValue();
    } else {
      widget.model.showNextValue();
    }
    final String after = widget.model.value;
    if (after != before) {
      _writeController(after);
      widget.onHistorySelected?.call(after);
    } else if (mounted) {
      setState(() {});
    }
  }

  void _moveHighlight(int delta) {
    final List<String> entries = widget.model.recentFirstHistory;
    if (entries.isEmpty) return;
    final int current = _highlightedIndex < 0 ? 0 : _highlightedIndex;
    final int next = (current + delta).clamp(0, entries.length - 1).toInt();
    if (next == _highlightedIndex) return;
    setState(() => _highlightedIndex = next);
  }

  void _handleArrowUp() {
    if (_dropdownOpen) {
      // List is newest first: Up moves towards the top (newer) entries.
      _moveHighlight(-1);
    } else {
      // `history.showPrevious` — older entries.
      _navigateHistory(previous: true);
    }
  }

  void _handleArrowDown() {
    if (_dropdownOpen) {
      // List is newest first: Down moves down towards older entries.
      _moveHighlight(1);
    } else {
      // `history.showNext` — newer entries / clear past the newest one.
      _navigateHistory(previous: false);
    }
  }

  void _handleEnterInDropdown() {
    final List<String> entries = widget.model.recentFirstHistory;
    if (entries.isEmpty) {
      closeDropdown();
      return;
    }
    final int index = _highlightedIndex.clamp(0, entries.length - 1).toInt();
    selectHistoryEntry(entries[index]);
  }

  void _handleEscape() {
    if (_dropdownOpen) {
      closeDropdown();
      return;
    }
    widget.onEscape?.call();
  }

  @override
  Widget build(BuildContext context) {
    final HistoryInputBoxPalette palette =
        widget.palette ?? HistoryInputBoxPalette.vsDark;
    final bool focused = _focusNode.hasFocus;
    final List<String> entries = widget.model.recentFirstHistory;
    final bool hasHistory = entries.isNotEmpty;
    final String? validationMessage = widget.model.validationMessage;
    final String placeholder = historyPlaceholderWithHint(
      widget.placeholder,
      showHistoryHint: widget.showHistoryHint && focused && hasHistory,
    );
    final bool showDropdown = _dropdownOpen && hasHistory;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildField(
          palette,
          placeholder: placeholder,
          focused: focused,
          hasHistory: hasHistory,
        ),
        if (validationMessage != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Semantics(
              liveRegion: true,
              child: Text(
                validationMessage,
                key: widget.keys.validationMessage,
                style: TextStyle(
                  color: palette.validationForeground,
                  fontSize: 12,
                ),
              ),
            ),
          ),
        if (showDropdown) _buildDropdown(palette, entries),
      ],
    );
  }

  Widget _buildField(
    HistoryInputBoxPalette palette, {
    required String placeholder,
    required bool focused,
    required bool hasHistory,
  }) {
    // Upstream binds history.showPrevious / history.showNext globally while
    // the widget is focused (`contextScopedHistoryWidget.ts:105-145`); here
    // the same keys are scoped to the focused input with CallbackShortcuts.
    final Map<ShortcutActivator, VoidCallback>
    bindings = <ShortcutActivator, VoidCallback>{
      if (hasHistory || _dropdownOpen)
        const SingleActivator(LogicalKeyboardKey.arrowUp): _handleArrowUp,
      if (hasHistory || _dropdownOpen)
        const SingleActivator(LogicalKeyboardKey.arrowDown): _handleArrowDown,
      if (_dropdownOpen)
        const SingleActivator(LogicalKeyboardKey.enter): _handleEnterInDropdown,
      if (_dropdownOpen || widget.onEscape != null)
        const SingleActivator(LogicalKeyboardKey.escape): _handleEscape,
    };
    final Widget field = TextField(
      key: widget.keys.field,
      controller: _controller,
      focusNode: _focusNode,
      style: TextStyle(color: palette.inputForeground, fontSize: 12),
      decoration: InputDecoration(
        isDense: true,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        hintText: placeholder,
        hintStyle: TextStyle(
          color: palette.placeholderForeground,
          fontSize: 12,
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      ),
      onChanged: _handleTextChanged,
      onSubmitted: _handleSubmitted,
    );
    return Material(
      color: palette.inputBackground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(4),
        side: focused
            ? BorderSide(color: palette.focusBorder, width: 1.5)
            : BorderSide(color: palette.inputBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: <Widget>[
          Expanded(
            child: CallbackShortcuts(
              bindings: bindings,
              child: widget.ariaLabel == null
                  ? field
                  : Semantics(label: widget.ariaLabel, child: field),
            ),
          ),
          if (widget.showHistoryButton)
            Padding(
              padding: const EdgeInsets.only(right: 2),
              child: Semantics(
                button: true,
                label: widget.historyButtonSemanticLabel,
                excludeSemantics: true,
                child: InkWell(
                  key: widget.keys.historyButton,
                  canRequestFocus: false,
                  onTap: _toggleDropdown,
                  borderRadius: BorderRadius.circular(3),
                  hoverColor: palette.buttonHoverBackground,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: _dropdownOpen
                          ? palette.buttonActiveBackground
                          : null,
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child:
                        widget.historyButtonIcon ??
                        Text(
                          widget.historyButtonLabel,
                          style: TextStyle(
                            color: palette.buttonForeground,
                            fontSize: 12,
                          ),
                        ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDropdown(HistoryInputBoxPalette palette, List<String> entries) {
    return Container(
      key: widget.keys.dropdown,
      margin: const EdgeInsets.only(top: 2),
      decoration: BoxDecoration(
        color: palette.dropdownBackground,
        border: Border.all(color: palette.dropdownBorder),
        borderRadius: BorderRadius.circular(4),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 180),
        child: Material(
          type: MaterialType.transparency,
          child: ListView.builder(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            itemCount: entries.length,
            itemBuilder: (BuildContext context, int index) =>
                _buildEntry(palette, entries[index], index),
          ),
        ),
      ),
    );
  }

  Widget _buildEntry(HistoryInputBoxPalette palette, String entry, int index) {
    final bool highlighted = index == _highlightedIndex;
    return InkWell(
      key: widget.keys.entryKey(index),
      canRequestFocus: false,
      onTap: () => selectHistoryEntry(entry),
      hoverColor: palette.entryHoverBackground,
      child: Container(
        color: highlighted ? palette.entrySelectedBackground : null,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Text(
          entry,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: highlighted
                ? palette.entrySelectedForeground
                : palette.entryForeground,
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}
