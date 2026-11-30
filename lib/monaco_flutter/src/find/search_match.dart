/// A single search hit, stored in plain offsets + precomputed positions so it
/// does not depend on the controller type.
class SearchMatch {
  const SearchMatch({
    required this.startOffset,
    required this.endOffset,
    required this.startLine,
    required this.startColumn,
    required this.endLine,
    required this.endColumn,
  });

  final int startOffset;
  final int endOffset;
  final int startLine;
  final int startColumn;
  final int endLine;
  final int endColumn;

  bool get isEmpty => startOffset == endOffset;

  @override
  String toString() =>
      'SearchMatch($startLine:$startColumn-$endLine:$endColumn)';
}
