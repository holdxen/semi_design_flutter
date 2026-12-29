// Inline suggestion hints toolbar widget (`MON-F-32` residual).
//
// Flutter rendering of upstream (VS Code HEAD `bfbf12b35b9`, 1.148.0,
// `src/vs/editor/contrib/inlineCompletions/browser/`):
//
//   * `hintsWidget/inlineCompletionsHintsWidget.ts:121-324`
//     `InlineSuggestionHintsContentWidget`: the `div.inlineSuggestionsHints`
//     panel (`padding: 4px`; `withBorder` adds `monaco-hover monaco-hover-
//     content` and the `.withBorder` rule `z-index: 39; color:
//     editorHoverWidget.foreground; background-color:
//     editorHoverWidget.background; border: 1px solid
//     editorHoverWidget.border`), the warning message node (`maxWidth: 400;
//     margin: 4px`) and the `CustomizedMenuWorkbenchToolBar`;
//   * `hintsWidget/inlineCompletionsHintsWidget.css`: `.inlineSuggestionsHints
//     .keybinding { display: flex; align-items: center; margin-left: 4px;
//     opacity: 0.6; }`, `.keybinding .monaco-keybinding-key { font-size: 8px;
//     padding: 2px 3px; }`, `.availableSuggestionCount a { display: flex;
//     min-width: 19px; justify-content: center; }`,
//     `.inlineSuggestionStatusBarItemLabel { align-items: center; margin-right:
//     2px; }`;
//   * `hintsWidget/hoverParticipant.ts:117` renders the same content widget
//     with `withBorder = false` inside the editor hover (the hover container
//     supplies `editorHoverWidget.*` background/border/foreground);
//   * `platform/actions/browser/menuEntryActionViewItem.ts:345-365`
//     `StatusBarViewItem`: a `MenuItemAction` label with the keybinding label
//     appended when `lookupKeybinding` finds one, and `updateTooltip` NOOP;
//   * `platform/actions/browser/menuEntryActionViewItem.css:4-18`: menu-entry
//     labels are plain text (no description colour); `base/browser/ui/
//     actionbar/actionbar.css:48-67`: action labels are 11px with 3px
//     padding, disabled icon actions get opacity 0.6 and disabled label
//     actions use `disabledForeground`;
//   * `base/browser/ui/toolbar/toolbar.ts:124-160`: the more-actions dropdown
//     is a `ToggleMenuAction` (`toolbar.toggle.more`, title "More Actions...")
//     painted with `Codicon.toolBarMore` = `toolbar-more` (`more`); the
//     dropdown lists the secondary `IAction`s (a context menu with
//     `menu.background` / `menu.foreground` / `menu.border` /
//     `menu.selectionBackground` / `menu.selectionForeground` /
//     `menu.separatorBackground` and checked state);
//   * `base/browser/ui/keybindingLabel/keybindingLabel.ts:49-55` +
//     `keybindingLabel.css`: the widget spreads `unthemedKeybindingLabel
//     Options` (all undefined), so keycaps have no theme background; they use
//     the current text colour for a 1px border, 3px radius, min-width 12px,
//     8px font, 2px 3px padding and 2px side margins (first/last margin 0).
//
// Model state, command ids, upstream action ordering and the `showCollapsed`
// derivation live in `inline_suggest_hints.dart`; this file is the widget half.
//
// Deviations (stated explicitly):
//   * the secondary actions dropdown is painted inline under the toolbar
//     instead of by `IContextMenuService`; the check glyph on a checked
//     action stands in for the context menu's `checked` state;
//   * keybinding labels are split into keycaps from the host's formatted
//     string (`splitInlineSuggestKeybindingLabel`) instead of coming from
//     `ResolvedKeybinding.getChords()`; single chords are supported (the
//     built-in toolbar commands only have single chords);
//   * the hidden warning node (`display: none`) is omitted instead of kept
//     in the tree;
//   * hover tooltips use Flutter's `Tooltip` (icon actions only), matching
//     the upstream icon actions' `appendKeybinding` tooltip; menu actions
//     and the count action have no tooltip like `StatusBarViewItem` /
//     `ActionViewItemWithClassName`;
//   * `withBorder = true` paints the panel's own `editorHoverWidget`
//     background/border/foreground with the editor hover radius
//     (`cornerRadius.large` = 8px); `withBorder = false` leaves the
//     background/border to the host hover container and only colours the
//     text;
//   * the 100 ms label/disable timers live in `InlineCompletionsHintsModel`.

import 'package:flutter/material.dart';

import '../codicon/codicon_widget.dart';
import 'inline_suggest_hints.dart';
import 'monaco_markdown.dart' show parseMonacoMarkdownString;
import 'semi_code_view.dart' show SemiCodeTheme;

// Default dark palette (VS Code dark theme colour registry values).
const Color _darkBackground = Color(0xFF252526);
const Color _darkForeground = Color(0xFFCCCCCC);
const Color _darkBorder = Color(0x33CCCCCC);
const Color _darkDisabledForeground = Color(0x80CCCCCC);
const Color _darkMenuBackground = Color(0xFF3C3C3C);
const Color _darkMenuForeground = Color(0xFFF0F0F0);
const Color _darkMenuSelectionBackground = Color(0xFF04395E);
const Color _darkMenuSelectionForeground = Color(0xFFFFFFFF);

// Default light palette (VS Code light theme colour registry values).
const Color _lightBackground = Color(0xFFF3F3F3);
const Color _lightForeground = Color(0xFF616161);
const Color _lightBorder = Color(0x33616161);
const Color _lightDisabledForeground = Color(0x80616161);
const Color _lightMenuBackground = Color(0xFFFFFFFF);
const Color _lightMenuForeground = Color(0xFF616161);
const Color _lightMenuSelectionBackground = Color(0xFF0060C0);
const Color _lightMenuSelectionForeground = Color(0xFFFFFFFF);

/// Colours used by the hints toolbar, resolved from the editor theme.
///
/// The `always` content widget (`withBorder = true`) paints
/// `editorHoverWidget.{background,foreground,border}`; the `onHover` hover
/// toolbar only needs the text/disabled/link colours because the hover
/// container supplies the `editorHoverWidget` background and border
/// (`hover.css:12-37`). The dropdown is a context menu and uses `menu.*`.
class InlineCompletionsHintsColors {
  const InlineCompletionsHintsColors({
    this.background = _darkBackground,
    this.foreground = _darkForeground,
    this.border = _darkBorder,
    this.disabledForeground = _darkDisabledForeground,
    this.linkColor = _darkForeground,
    this.menuBackground = _darkMenuBackground,
    this.menuForeground = _darkMenuForeground,
    this.menuBorder = _darkBorder,
    this.menuSelectionBackground = _darkMenuSelectionBackground,
    this.menuSelectionForeground = _darkMenuSelectionForeground,
    this.menuSeparatorBackground = _darkBorder,
  });

  /// The dark palette (VS Code dark colour registry values).
  static const InlineCompletionsHintsColors dark = InlineCompletionsHintsColors();

  /// The light palette (VS Code light colour registry values).
  static const InlineCompletionsHintsColors light = InlineCompletionsHintsColors(
    background: _lightBackground,
    foreground: _lightForeground,
    border: _lightBorder,
    disabledForeground: _lightDisabledForeground,
    linkColor: _lightForeground,
    menuBackground: _lightMenuBackground,
    menuForeground: _lightMenuForeground,
    menuBorder: _lightBorder,
    menuSelectionBackground: _lightMenuSelectionBackground,
    menuSelectionForeground: _lightMenuSelectionForeground,
    menuSeparatorBackground: _lightBorder,
  );

  /// Derives the widget palette from a [SemiCodeTheme].
  ///
  /// Every key is read through `theme.colorOrNull`; a legacy theme without a
  /// resolved colour map (or a key missing from it) falls back to the dark or
  /// light registry defaults according to the theme background luminance.
  factory InlineCompletionsHintsColors.fromTheme(SemiCodeTheme theme) {
    final InlineCompletionsHintsColors fallback =
        theme.colors.background.computeLuminance() < 0.5
        ? dark
        : light;
    Color pick(String key, Color fallbackColor) =>
        theme.colorOrNull(key) ?? fallbackColor;
    final Color border = pick('editorHoverWidget.border', fallback.border);
    return InlineCompletionsHintsColors(
      background: pick('editorHoverWidget.background', fallback.background),
      foreground: pick('editorHoverWidget.foreground', fallback.foreground),
      border: border,
      disabledForeground: pick('disabledForeground', fallback.disabledForeground),
      // `.inlineSuggestionsHints a { color: var(--vscode-foreground) }`.
      linkColor: pick('foreground', fallback.linkColor),
      menuBackground: pick('menu.background', fallback.menuBackground),
      menuForeground: pick('menu.foreground', fallback.menuForeground),
      // `menu.border` is only defined by the high-contrast themes; the
      // context menu falls back to the hover border colour otherwise.
      menuBorder: pick('menu.border', border),
      menuSelectionBackground: pick(
        'menu.selectionBackground',
        fallback.menuSelectionBackground,
      ),
      menuSelectionForeground: pick(
        'menu.selectionForeground',
        fallback.menuSelectionForeground,
      ),
      menuSeparatorBackground: pick(
        'menu.separatorBackground',
        fallback.menuSeparatorBackground,
      ),
    );
  }

  final Color background;
  final Color foreground;
  final Color border;
  final Color disabledForeground;
  final Color linkColor;
  final Color menuBackground;
  final Color menuForeground;
  final Color menuBorder;
  final Color menuSelectionBackground;
  final Color menuSelectionForeground;
  final Color menuSeparatorBackground;
}

/// Stable widget keys so hosts and tests can address the toolbar parts.
abstract final class InlineSuggestionHintsKeys {
  /// `div.inlineSuggestionsHints` (`withBorder` panel).
  static const ValueKey<String> panel = ValueKey<String>(
    'monaco-inline-suggestions-hints',
  );

  /// `div.warningMessage`.
  static const ValueKey<String> warning = ValueKey<String>(
    'monaco-inline-suggestion-warning',
  );

  /// The `div@toolBar` action bar row.
  static const ValueKey<String> toolbar = ValueKey<String>(
    'monaco-inline-suggestion-toolbar',
  );

  /// The `availableSuggestionCount` label (`x/y`).
  static const ValueKey<String> count = ValueKey<String>(
    'monaco-inline-suggestion-count',
  );

  /// The `...` more-actions toggle (`toolbar.toggle.more`).
  static const ValueKey<String> more = ValueKey<String>(
    'monaco-inline-suggestion-more',
  );

  /// The secondary-actions dropdown (`context menu`).
  static const ValueKey<String> menu = ValueKey<String>(
    'monaco-inline-suggestion-menu',
  );

  /// The separator between the menu's secondary and extra actions.
  static const ValueKey<String> menuSeparator = ValueKey<String>(
    'monaco-inline-suggestion-menu-separator',
  );

  /// One action (primary button or dropdown row) keyed by its action id.
  static ValueKey<String> action(String id) =>
      ValueKey<String>('monaco-inline-suggestion-action-$id');

  /// The check glyph of a checked dropdown action.
  static ValueKey<String> check(String id) =>
      ValueKey<String>('monaco-inline-suggestion-check-$id');

  /// One keycap of an appended keybinding label.
  static ValueKey<String> keybindingKey(int index) =>
      ValueKey<String>('monaco-inline-suggestion-keybinding-key-$index');
}

/// Splits a formatted keybinding label into its rendered keycaps.
///
/// Upstream `KeybindingLabel` renders one `.monaco-keybinding-key` per
/// modifier and key (`Alt`, `]`, `Tab`, `⇧`, `⌘`, `Z`, …). The host callback
/// returns the formatted label (`monacoCommandKeybindingLabel` /
/// `formatMonacoKeybinding`); this helper recovers the keycap split for the
/// forms those formatters produce:
///
///   * non-mac `Ctrl+Shift+Z` / `Alt+]` → split on `+`;
///   * mac `⇧⌘Z` / `⌥]` → each leading modifier symbol is its own keycap and
///     the remainder is the key;
///   * `Tab`, `Esc`, `F1`, … → a single keycap.
///
/// Two-chord sequences (space separated) are not rendered as separate chord
/// groups here; none of the built-in inline suggestion toolbar commands has a
/// two-chord binding.
List<String> splitInlineSuggestKeybindingLabel(String label) {
  final String trimmed = label.trim();
  if (trimmed.isEmpty) return const <String>[];
  if (trimmed.contains('+')) {
    return trimmed
        .split('+')
        .map((String part) => part.trim())
        .where((String part) => part.isNotEmpty)
        .toList(growable: false);
  }
  const String macModifiers = '⌃⌥⇧⌘';
  final List<String> keys = <String>[];
  int index = 0;
  while (index < trimmed.length && macModifiers.contains(trimmed[index])) {
    keys.add(trimmed[index]);
    index++;
  }
  if (index < trimmed.length) keys.add(trimmed.substring(index));
  return keys.isEmpty ? <String>[trimmed] : keys;
}

/// The outer `InlineCompletionsHintsWidget` rendering: shows the content
/// widget when the model says the toolbar is visible.
///
///   * `always` (`model.alwaysToolbarVisible`): the standalone content widget
///     with `withBorder = true` (upstream adds it via
///     `editor.addContentWidget` at `model.position`);
///   * `onHover` (`model.hoverToolbarVisible`): the content widget with
///     `withBorder = false` (upstream renders it inside the hover part);
///   * otherwise nothing.
///
/// A host that mounts the panel itself (for example as an
/// `EditorContentWidget` in the host content-widget registry or inside the
/// editor hover) can use [InlineSuggestionHintsContentWidget] directly and
/// drive `withBorder` from `model.alwaysToolbarVisible`.
class InlineCompletionsHintsWidget extends StatelessWidget {
  const InlineCompletionsHintsWidget({
    super.key,
    required this.model,
    this.colors = const InlineCompletionsHintsColors(),
    this.textStyle,
  });

  final InlineCompletionsHintsModel model;
  final InlineCompletionsHintsColors colors;
  final TextStyle? textStyle;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: model,
      builder: (BuildContext context, Widget? child) {
        final bool showAlways = model.alwaysToolbarVisible;
        final bool showHover = model.hoverToolbarVisible;
        if (!showAlways && !showHover) return const SizedBox.shrink();
        return InlineSuggestionHintsContentWidget(
          model: model,
          withBorder: showAlways,
          colors: colors,
          textStyle: textStyle,
        );
      },
    );
  }
}

/// Flutter port of `InlineSuggestionHintsContentWidget`: the
/// `inlineSuggestionsHints` panel with the optional warning node and the
/// toolbar (prepended previous/count/next + primary menu actions + the
/// more-actions dropdown).
///
/// [withBorder] is the upstream constructor flag: `true` for the `always`
/// content widget, `false` for the hover participant. The widget listens to
/// [model], so the host only has to update the model.
class InlineSuggestionHintsContentWidget extends StatelessWidget {
  const InlineSuggestionHintsContentWidget({
    super.key,
    required this.model,
    this.withBorder = true,
    this.colors = const InlineCompletionsHintsColors(),
    this.textStyle,
  });

  final InlineCompletionsHintsModel model;

  /// `withBorder`: paints the `editorHoverWidget` background/border and uses
  /// `editorHoverWidget.foreground` (upstream `.inlineSuggestionsHints
  /// .withBorder` + `monaco-hover monaco-hover-content`).
  final bool withBorder;

  final InlineCompletionsHintsColors colors;
  final TextStyle? textStyle;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: model,
      builder: (BuildContext context, Widget? child) => _buildPanel(context),
    );
  }

  TextStyle _baseStyle(BuildContext context) {
    final TextStyle inherited = DefaultTextStyle.of(context).style;
    final TextStyle merged = textStyle == null
        ? inherited
        : inherited.merge(textStyle);
    return merged.copyWith(
      color: colors.foreground,
      fontSize: merged.fontSize ?? 13,
    );
  }

  Widget _buildPanel(BuildContext context) {
    final InlineCompletionWarning? warning = model.warning;
    final TextStyle baseStyle = _baseStyle(context);
    return Container(
      key: InlineSuggestionHintsKeys.panel,
      padding: const EdgeInsets.all(4),
      decoration: withBorder
          ? BoxDecoration(
              color: colors.background,
              border: Border.all(color: colors.border, width: 1),
              // `--vscode-cornerRadius-large` = 8px.
              borderRadius: BorderRadius.circular(8),
            )
          : null,
      child: DefaultTextStyle(
        style: baseStyle,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (warning != null) _buildWarning(warning, baseStyle),
            _buildToolbar(),
            if (model.dropDownVisible && model.hasSecondaryActions)
              _buildDropdown(),
          ],
        ),
      ),
    );
  }

  /// `div.warningMessage`: `maxWidth: 400`, `margin: 4`; a string message is
  /// plain text and an `IMarkdownString` goes through `renderMarkdown`
  /// (approximated with the port's `parseMonacoMarkdown`;
  /// `getEditorMarkdownSanitizerConfig(editor)` has no port equivalent and
  /// is not applied).
  Widget _buildWarning(
    InlineCompletionWarning warning,
    TextStyle baseStyle,
  ) {
    final Widget content;
    final Object message = warning.message;
    if (message is InlineCompletionMarkdownString) {
      // `inlineCompletionsHintsWidget.ts:183-190`: `renderMarkdown(
      // warning.message, { sanitizerConfig })` — no action handler, so the
      // markdown flags travel to the renderer but links stay non-activatable
      // (upstream attaches link listeners only when `actionHandler` is set,
      // `markdownRenderer.ts:316-334`).
      content = Text.rich(
        parseMonacoMarkdownString(
          message.toMonacoMarkdownString(),
          baseStyle: baseStyle,
          linkColor: colors.linkColor,
        ),
      );
    } else {
      content = Text(message.toString());
    }
    return Container(
      key: InlineSuggestionHintsKeys.warning,
      constraints: const BoxConstraints(maxWidth: 400),
      margin: const EdgeInsets.all(4),
      child: content,
    );
  }

  Widget _buildToolbar() {
    final List<InlineSuggestHintAction> primary = model.primaryActions;
    return Row(
      key: InlineSuggestionHintsKeys.toolbar,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        for (final InlineSuggestHintAction action in primary)
          switch (action.kind) {
            InlineSuggestHintActionKind.count => _buildCountAction(action),
            InlineSuggestHintActionKind.icon => _buildIconAction(action),
            InlineSuggestHintActionKind.separator => const SizedBox.shrink(),
            _ => _buildLabelAction(action),
          },
        if (model.hasSecondaryActions) _buildMoreButton(),
      ],
    );
  }

  /// `createCommandAction` (`inlineCompletionsHintsWidget.ts:139-149`):
  /// icon-only, `opacity: 0.6` when disabled, tooltip = label with the
  /// keybinding appended.
  Widget _buildIconAction(InlineSuggestHintAction action) {
    final bool enabled = action.enabled;
    final String label = action.tooltip ?? action.label;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: Tooltip(
        message: label,
        child: GestureDetector(
          key: InlineSuggestionHintsKeys.action(action.id),
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? () => model.runAction(action) : null,
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: Opacity(
              opacity: enabled ? 1 : 0.6,
              child: CodiconIcon.byName(
                action.codicon ?? 'chevron-right',
                size: 16,
                color: colors.foreground,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// `availableSuggestionCountAction` + `ActionViewItemWithClassName`
  /// (`inlineCompletionsHintsWidget.ts:210,237-241,326-343`): label only,
  /// disabled, `min-width: 19px`, centred, tooltip NOOP.
  Widget _buildCountAction(InlineSuggestHintAction action) {
    return Semantics(
      label: action.label.isEmpty ? null : action.label,
      child: Container(
        key: InlineSuggestionHintsKeys.action(action.id),
        padding: const EdgeInsets.all(3),
        // `.monaco-action-bar .action-label` gives the label 3px padding;
        // `.availableSuggestionCount a` adds the 19px centred min-width.
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 19),
          child: Text(
            action.label,
            key: InlineSuggestionHintsKeys.count,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: colors.disabledForeground),
          ),
        ),
      ),
    );
  }

  /// `StatusBarViewItem` / `MenuItemAction` (`inlineCompletionsHintsWidget.ts:
  /// 233-236, 345-365`): 11px label, keybinding label appended when present
  /// (`.inlineSuggestionStatusBarItemLabel` margin-right 2), no tooltip.
  Widget _buildLabelAction(InlineSuggestHintAction action) {
    final bool enabled = action.enabled;
    final Color color = enabled ? colors.foreground : colors.disabledForeground;
    final TextStyle style = TextStyle(fontSize: 11, color: color);
    final String? keybinding = action.keybindingLabel;
    final bool hasKeybinding = keybinding != null && keybinding.isNotEmpty;
    return Semantics(
      button: true,
      enabled: enabled,
      label: action.label,
      child: GestureDetector(
        key: InlineSuggestionHintsKeys.action(action.id),
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? () => model.runAction(action) : null,
        child: Padding(
          padding: EdgeInsets.only(right: hasKeybinding ? 2 : 0),
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Text(action.label, style: style),
                if (hasKeybinding)
                  _keybindingLabel(keybinding, color: color),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// `ToggleMenuAction` (`base/browser/ui/toolbar/toolbar.ts:124-160`):
  /// `Codicon.toolBarMore` (`toolbar-more`), title "More Actions...".
  Widget _buildMoreButton() {
    final InlineSuggestHintAction action = model.moreActionsAction;
    final String label = action.tooltip ?? action.label;
    return Semantics(
      button: true,
      label: label,
      child: Tooltip(
        message: label,
        child: GestureDetector(
          key: InlineSuggestionHintsKeys.more,
          behavior: HitTestBehavior.opaque,
          onTap: () => model.setDropDownVisible(!model.dropDownVisible),
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: CodiconIcon.byName(
              action.codicon!,
              size: 16,
              color: colors.foreground,
            ),
          ),
        ),
      ),
    );
  }

  /// `.inlineSuggestionsHints .keybinding` + `.monaco-keybinding-key`:
  /// flex row, `margin-left: 4`, `opacity: 0.6`; keys are 8px, padding
  /// 2px 3px, 1px current-colour border, 3px radius, min-width 12px, margin
  /// 0 2px (first left 0, last right 0), line-height 10px.
  Widget _keybindingLabel(String label, {required Color color}) {
    final List<String> keys = splitInlineSuggestKeybindingLabel(label);
    if (keys.isEmpty) return const SizedBox.shrink();
    // `.monaco-action-bar .action-item .keybinding` contributes padding 3px;
    // `.inlineSuggestionsHints .keybinding` adds margin-left 4 and opacity .6.
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Opacity(
        opacity: 0.6,
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              for (int i = 0; i < keys.length; i++)
                Container(
                  key: InlineSuggestionHintsKeys.keybindingKey(i),
                  constraints: const BoxConstraints(minWidth: 12),
                  margin: EdgeInsets.only(
                    left: i == 0 ? 0 : 2,
                    right: i == keys.length - 1 ? 0 : 2,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 3,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    border: Border.all(color: color, width: 1),
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: Text(
                    keys[i],
                    style: TextStyle(fontSize: 8, height: 10 / 8, color: color),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Secondary actions dropdown (upstream: the toolbar's context menu).
  /// Entries are the menu's secondary group, then — when present — the
  /// separator and the extra actions.
  Widget _buildDropdown() {
    return Container(
      key: InlineSuggestionHintsKeys.menu,
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: colors.menuBackground,
        border: Border.all(color: colors.menuBorder, width: 1),
        borderRadius: BorderRadius.circular(5),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: IntrinsicWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (final InlineSuggestHintAction action in model.secondaryActions)
              if (action.isSeparator)
                Container(
                  key: InlineSuggestionHintsKeys.menuSeparator,
                  height: 1,
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  color: colors.menuSeparatorBackground,
                )
              else
                _InlineSuggestMenuRow(
                  model: model,
                  action: action,
                  colors: colors,
                ),
          ],
        ),
      ),
    );
  }
}

/// One row of the more-actions dropdown: context-menu item with selection
/// highlight, a check glyph for `checked == true`, the label, and the
/// keybinding label when present (context menus show the command's
/// keybinding).
class _InlineSuggestMenuRow extends StatefulWidget {
  const _InlineSuggestMenuRow({
    required this.model,
    required this.action,
    required this.colors,
  });

  final InlineCompletionsHintsModel model;
  final InlineSuggestHintAction action;
  final InlineCompletionsHintsColors colors;

  @override
  State<_InlineSuggestMenuRow> createState() => _InlineSuggestMenuRowState();
}

class _InlineSuggestMenuRowState extends State<_InlineSuggestMenuRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final InlineSuggestHintAction action = widget.action;
    final InlineCompletionsHintsColors colors = widget.colors;
    final bool enabled = action.enabled;
    final bool selected = _hovered && enabled;
    final Color foreground = selected
        ? colors.menuSelectionForeground
        : colors.menuForeground;
    final TextStyle textStyle = TextStyle(fontSize: 13, color: foreground);
    final String? keybinding = action.keybindingLabel;
    final bool hasKeybinding = keybinding != null && keybinding.isNotEmpty;

    return Semantics(
      button: true,
      enabled: enabled,
      toggled: action.checked,
      label: action.kind == InlineSuggestHintActionKind.extra
          ? (action.tooltip ?? action.label)
          : action.label,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          key: InlineSuggestionHintsKeys.action(action.id),
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? () => widget.model.runAction(action) : null,
          child: Container(
            color: selected
                ? colors.menuSelectionBackground
                : const Color(0x00000000),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                SizedBox(
                  width: 16,
                  child: action.checked == true
                      ? CodiconIcon.byName(
                          'check',
                          key: InlineSuggestionHintsKeys.check(action.id),
                          size: 14,
                          color: foreground,
                        )
                      : null,
                ),
                Text(action.label, style: textStyle),
                if (hasKeybinding)
                  _InlineSuggestMenuKeybinding(
                    label: keybinding,
                    color: foreground,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The keybinding label inside a dropdown row (same keycap style as the
/// toolbar label action).
class _InlineSuggestMenuKeybinding extends StatelessWidget {
  const _InlineSuggestMenuKeybinding({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final List<String> keys = splitInlineSuggestKeybindingLabel(label);
    if (keys.isEmpty) return const SizedBox.shrink();
    return Opacity(
      opacity: 0.6,
      child: Padding(
        padding: const EdgeInsets.only(left: 4, right: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            for (int i = 0; i < keys.length; i++)
              Container(
                constraints: const BoxConstraints(minWidth: 12),
                margin: EdgeInsets.only(
                  left: i == 0 ? 0 : 2,
                  right: i == keys.length - 1 ? 0 : 2,
                ),
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
                decoration: BoxDecoration(
                  border: Border.all(color: color, width: 1),
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Text(
                  keys[i],
                  style: TextStyle(fontSize: 8, height: 10 / 8, color: color),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
