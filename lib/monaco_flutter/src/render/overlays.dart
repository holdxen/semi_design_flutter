/// A small inline hint rendered after a position (e.g. `: int`).
class InlayHint {
  const InlayHint({
    required this.line,
    required this.column,
    required this.label,
  });

  final int line;
  final int column;
  final String label;
}

/// Hover tooltip content anchored at a position.
class HoverInfo {
  const HoverInfo({
    required this.line,
    required this.column,
    required this.text,
  });

  final int line;
  final int column;
  final String text;
}

/// One completion proposal.
class SuggestItem {
  const SuggestItem({required this.label, required this.insertText});

  final String label;
  final String insertText;
}

/// Current suggestion popup state.
class SuggestState {
  const SuggestState({
    required this.items,
    required this.line,
    required this.column,
    this.selectedIndex = 0,
  });

  final List<SuggestItem> items;
  final int line;
  final int column;
  final int selectedIndex;

  bool get isEmpty => items.isEmpty;

  SuggestItem get selected => items[selectedIndex.clamp(0, items.length - 1)];

  SuggestState copyWith({int? selectedIndex}) => SuggestState(
        items: items,
        line: line,
        column: column,
        selectedIndex: selectedIndex ?? this.selectedIndex,
      );
}
