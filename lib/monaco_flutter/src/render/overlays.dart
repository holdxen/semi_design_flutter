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


/// One navigable peek location (e.g. a reference/definition target).
class PeekLocation {
  const PeekLocation({
    required this.title,
    required this.text,
    this.subtitle,
    this.line = 1,
    this.column = 1,
  });

  /// File / symbol label shown in the header.
  final String title;

  /// Optional secondary label (e.g. the containing class).
  final String? subtitle;

  /// Full text of the target snippet.
  final String text;

  /// 1-based line highlighted inside [text].
  final int line;

  final int column;
}

/// Peek view state: a title plus one or more locations, one shown at a time.
class PeekState {
  const PeekState({
    required this.title,
    required this.locations,
    this.index = 0,
  });

  final String title;
  final List<PeekLocation> locations;
  final int index;

  bool get isEmpty => locations.isEmpty;
  int get count => locations.length;
  PeekLocation get current => locations[index.clamp(0, locations.length - 1)];

  PeekState copyWith({int? index}) => PeekState(
        title: title,
        locations: locations,
        index: (index ?? this.index).clamp(0, locations.length - 1),
      );
}
