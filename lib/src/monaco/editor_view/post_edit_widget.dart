// Post-edit selector widget: the upstream "Drop as…" / "Paste as…" chooser.
//
// Upstream sources:
//   * `vs/editor/contrib/dropOrPasteInto/browser/postEditWidget.ts` —
//     `PostEditWidget` (a `$(insert)` content widget anchored at the end of the
//     edit) and `PostEditWidgetManager.applyEditAndShowIfNeeded`, which shows
//     the selector after an edit applied when several edits resolved
//     (`canShowWidget && allEdits.length > 1`) and, on selection, undoes the
//     applied edit and re-applies the picked one.
//   * `vs/editor/contrib/dropOrPasteInto/browser/copyPasteController.ts`
//     `showPasteAsPick` — the explicit `editor.action.pasteAs` quick pick
//     (`label: edit.title`, `description: edit.kind?.value`, placeholder
//     "Select Paste Action"), shown *before* applying.
//
// The Flutter port has no DOM content widget, so this widget is the whole
// chooser panel: a title row ("Drop as…" / "Paste as…"), one row per edit
// (title, kind description, first-line insert preview), keyboard navigation
// (Up/Down/Home/End, Enter to apply, Escape to dismiss) and pointer selection.
// Its state machine (which edits exist, which one is applied, undo / re-apply)
// lives in `DropIntoEditorController`; this file only renders and routes input.

import 'package:flutter/services.dart'
    show KeyDownEvent, KeyEvent, LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

import 'drop_into_editor.dart';

/// Colours for [DropPasteSelectorWidget]; hosts pass the editor theme.
class DropPasteSelectorColors {
  const DropPasteSelectorColors({
    this.background = const Color(0xFF252526),
    this.foreground = const Color(0xFFCCCCCC),
    this.description = const Color(0xFF9D9D9D),
    this.activeBackground = const Color(0xFF094771),
    this.activeForeground = const Color(0xFFFFFFFF),
    this.border = const Color(0xFF454545),
  });

  final Color background;
  final Color foreground;
  final Color description;
  final Color activeBackground;
  final Color activeForeground;
  final Color border;
}

/// The "Drop as…" / "Paste as…" selector panel.
///
/// The widget owns no controller state: it mirrors [request] and reports the
/// picked index through [onSelect]; a [onDismiss] call means "close without
/// changing the pick" (Escape). The host mounts it in an overlay and listens to
/// `DropIntoEditorController.addSelectorListener` for request updates.
class DropPasteSelectorWidget extends StatefulWidget {
  const DropPasteSelectorWidget({
    super.key,
    required this.request,
    required this.onSelect,
    required this.onDismiss,
    this.colors = const DropPasteSelectorColors(),
    this.textStyle,
    this.maxWidth = 420,
  });

  /// The selector state to render.
  final DropPasteSelectorRequest request;

  /// Called with the picked edit index (Enter, or a pointer tap on a row).
  final ValueChanged<int> onSelect;

  /// Called when Escape asks to dismiss the chooser.
  final VoidCallback onDismiss;

  final DropPasteSelectorColors colors;

  /// Base text style (the row title); the host passes the editor font.
  final TextStyle? textStyle;

  /// Maximum panel width in logical pixels.
  final double maxWidth;

  @override
  State<DropPasteSelectorWidget> createState() =>
      _DropPasteSelectorWidgetState();
}

class _DropPasteSelectorWidgetState extends State<DropPasteSelectorWidget> {
  late int _activeIndex;
  final FocusNode _focus = FocusNode(debugLabel: 'drop-paste-selector');

  @override
  void initState() {
    super.initState();
    _activeIndex = _clampIndex(widget.request.activeEditIndex);
    // `PostEditWidget` takes focus so the list is keyboard-navigable; defer so
    // the panel is mounted before focus moves into it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void didUpdateWidget(DropPasteSelectorWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final int requestIndex = _clampIndex(widget.request.activeEditIndex);
    if (widget.request.activeEditIndex != oldWidget.request.activeEditIndex) {
      // The controller moved the active row (open, re-apply or reopen);
      // follow it unless the local highlight already matches.
      _activeIndex = requestIndex;
    } else if (_activeIndex >= widget.request.length) {
      _activeIndex = _clampIndex(widget.request.activeEditIndex);
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  int _clampIndex(int index) {
    if (widget.request.length == 0) return 0;
    return index.clamp(0, widget.request.length - 1);
  }

  void _move(int delta) {
    if (widget.request.length <= 1) return;
    setState(() {
      _activeIndex =
          (_activeIndex + delta + widget.request.length) %
          widget.request.length;
    });
  }

  void _select(int index) {
    final int clamped = _clampIndex(index);
    if (clamped != _activeIndex) setState(() => _activeIndex = clamped);
    widget.onSelect(clamped);
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        _move(1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowUp:
        _move(-1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.home:
        setState(() => _activeIndex = 0);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.end:
        setState(() => _activeIndex = widget.request.length - 1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.enter:
      case LogicalKeyboardKey.numpadEnter:
        _select(_activeIndex);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.escape:
        widget.onDismiss();
        return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  TextStyle _titleStyle() => (widget.textStyle ?? const TextStyle(fontSize: 13))
      .copyWith(color: widget.colors.foreground, fontWeight: FontWeight.w600);

  TextStyle _descriptionStyle() =>
      (widget.textStyle ?? const TextStyle(fontSize: 13)).copyWith(
        color: widget.colors.description,
        fontSize: 11,
      );

  TextStyle _previewStyle() =>
      (widget.textStyle ?? const TextStyle(fontSize: 13)).copyWith(
        color: widget.colors.description,
        fontSize: 11,
        fontFamily: 'monospace',
      );

  @override
  Widget build(BuildContext context) {
    return Semantics(
      key: const ValueKey<String>('drop-paste-selector'),
      container: true,
      label: widget.request.title,
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _handleKeyEvent,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: widget.maxWidth),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: widget.colors.background,
              border: Border.all(color: widget.colors.border),
              boxShadow: const <BoxShadow>[
                BoxShadow(
                  color: Color(0x66000000),
                  blurRadius: 8,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
                  child: Text(
                    widget.request.title,
                    key: const ValueKey<String>('drop-paste-selector-title'),
                    style: _titleStyle(),
                  ),
                ),
                Container(height: 1, color: widget.colors.border),
                for (int i = 0; i < widget.request.items.length; i++)
                  _buildItem(i, widget.request.items[i]),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildItem(int index, DropPasteSelectorItem item) {
    final bool active = index == _activeIndex;
    final TextStyle title = _titleStyle().copyWith(
      color: active ? widget.colors.activeForeground : widget.colors.foreground,
    );
    final TextStyle detail =
        (item.description == null ? _previewStyle() : _descriptionStyle())
            .copyWith(
              color: active
                  ? widget.colors.activeForeground
                  : widget.colors.description,
            );
    return Semantics(
      button: true,
      selected: active,
      label: item.title,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _select(index),
          child: Container(
            key: ValueKey<String>('drop-paste-selector-item-$index'),
            color: active ? widget.colors.activeBackground : null,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(item.title, style: title),
                if (item.description != null)
                  Text(item.description!, style: detail),
                if (item.preview.isNotEmpty)
                  Text(
                    item.preview,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: detail,
                    key: ValueKey<String>('drop-paste-selector-preview-$index'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
