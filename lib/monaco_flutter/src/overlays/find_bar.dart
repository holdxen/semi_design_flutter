import 'package:flutter/material.dart';

import '../find/find_controller.dart';

/// A compact find bar overlay (query field, match count, prev/next, close).
class FindBar extends StatefulWidget {
  const FindBar({
    super.key,
    required this.findController,
    required this.onClose,
    this.autofocus = true,
  });

  final FindController findController;
  final VoidCallback onClose;
  final bool autofocus;

  @override
  State<FindBar> createState() => _FindBarState();
}

class _FindBarState extends State<FindBar> {
  final TextEditingController _text = TextEditingController();
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _text.text = widget.findController.query;
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: AnimatedBuilder(
          animation: widget.findController,
          builder: (BuildContext context, Widget? _) {
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SizedBox(
                  width: 180,
                  child: TextField(
                    controller: _text,
                    focusNode: _focus,
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: 'Find',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: widget.findController.setQuery,
                    onSubmitted: (_) => widget.findController.next(),
                  ),
                ),
                const SizedBox(width: 8),
                Text(widget.findController.statusLabel,
                    style: theme.textTheme.bodySmall),
                IconButton(
                  tooltip: 'Match case',
                  isSelected: widget.findController.matchCase,
                  icon: const Icon(Icons.text_fields, size: 18),
                  onPressed: () => widget.findController
                      .setMatchCase(!widget.findController.matchCase),
                ),
                IconButton(
                  tooltip: 'Whole word',
                  isSelected: widget.findController.wholeWord,
                  icon: const Icon(Icons.abc, size: 18),
                  onPressed: () => widget.findController
                      .setWholeWord(!widget.findController.wholeWord),
                ),
                IconButton(
                  tooltip: 'Regular expression',
                  isSelected: widget.findController.regex,
                  icon: const Icon(Icons.code, size: 18),
                  onPressed: () => widget.findController
                      .setRegex(!widget.findController.regex),
                ),
                IconButton(
                  tooltip: 'Previous',
                  icon: const Icon(Icons.keyboard_arrow_up, size: 18),
                  onPressed: widget.findController.previous,
                ),
                IconButton(
                  tooltip: 'Next',
                  icon: const Icon(Icons.keyboard_arrow_down, size: 18),
                  onPressed: widget.findController.next,
                ),
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: widget.onClose,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
