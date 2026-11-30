import 'package:flutter/material.dart';

import '../controller/monaco_editor_controller.dart';
import '../controller/monaco_editor_options.dart';
import '../controller/monaco_theme.dart';
import '../render/decorations.dart';
import '../render/monarch_highlighter.dart';
import '../render/overlays.dart';
import '../widget/monaco_editor.dart';

/// Monaco-style "peek" widget: a header (title, `1 of N`, prev/next/close) and
/// a read-only embedded editor showing the snippet with the target line
/// highlighted.
class PeekView extends StatefulWidget {
  const PeekView({
    super.key,
    required this.state,
    required this.languageId,
    required this.theme,
    required this.onClose,
    required this.onPrevious,
    required this.onNext,
    this.height = 200,
  });

  final PeekState state;
  final String languageId;
  final MonacoTheme theme;
  final VoidCallback onClose;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final double height;

  @override
  State<PeekView> createState() => _PeekViewState();
}

class _PeekViewState extends State<PeekView> {
  MonacoEditorController? _embedded;
  PeekLocation? _location;

  @override
  void initState() {
    super.initState();
    _syncLocation();
  }

  @override
  void didUpdateWidget(covariant PeekView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.index != widget.state.index ||
        oldWidget.state.current != widget.state.current ||
        oldWidget.languageId != widget.languageId) {
      _syncLocation();
    }
  }

  void _syncLocation() {
    final PeekLocation loc = widget.state.current;
    if (identical(loc, _location) && _embedded != null) return;
    _embedded?.dispose();
    _location = loc;

    final MonacoEditorController c = MonacoEditorController(
      text: loc.text,
      languageId: widget.languageId,
      options: const MonacoEditorOptions(
        readOnly: true,
        fontSize: 12,
        showMinimap: false,
        showIndentGuides: false,
        showOverviewRuler: false,
        showStickyScroll: false,
        showSelectionHandles: false,
        showCurrentLineBorder: false,
        cursorBlinking: false,
        padding: 6,
      ),
    );
    c.setHighlighter(MonarchHighlighter(languageId: widget.languageId));
    c.setCursor(MonacoPosition(loc.line, loc.column));
    c.setDecorations(<MonacoDecoration>[
      MonacoDecoration(
        startLine: loc.line,
        endLine: loc.line,
        wholeLineBackground: widget.theme.activeLine,
      ),
    ]);
    _embedded = c;
  }

  @override
  void dispose() {
    _embedded?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final PeekState s = widget.state;
    final MonacoEditorController? embedded = _embedded;
    return Material(
      elevation: 8,
      color: widget.theme.background.withValues(alpha: 0.98),
      borderRadius: BorderRadius.circular(4),
      clipBehavior: Clip.antiAlias,
      child: Container(
        height: widget.height,
        decoration: BoxDecoration(
          border: Border.all(color: widget.theme.foreground.withValues(alpha: 0.2)),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Container(
              height: 30,
              color: widget.theme.activeLine,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            s.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: widget.theme.foreground,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (s.current.title != s.title) ...<Widget>[
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              s.current.subtitle == null
                                  ? s.current.title
                                  : '${s.current.title} · ${s.current.subtitle}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: widget.theme.foreground
                                    .withValues(alpha: 0.75),
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (s.count > 1) ...<Widget>[
                    Text(
                      '${s.index + 1} of ${s.count}',
                      key: const ValueKey('peek-count'),
                      style: TextStyle(
                        color: widget.theme.foreground.withValues(alpha: 0.7),
                        fontSize: 11,
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('peek-prev'),
                      iconSize: 16,
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Previous location',
                      onPressed: widget.onPrevious,
                      icon: const Icon(Icons.keyboard_arrow_up),
                    ),
                    IconButton(
                      key: const ValueKey('peek-next'),
                      iconSize: 16,
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Next location',
                      onPressed: widget.onNext,
                      icon: const Icon(Icons.keyboard_arrow_down),
                    ),
                  ],
                  IconButton(
                    key: const ValueKey('peek-close'),
                    iconSize: 16,
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Close peek view',
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Expanded(
              child: embedded == null
                  ? const SizedBox.shrink()
                  : MonacoEditor(controller: embedded),
            ),
          ],
        ),
      ),
    );
  }
}