/// Adapter between the Flutter editor controller and the ported Monaco engine.
///
/// M0 ships [InMemoryEngineBinding], a lightweight stand-in that only stores
/// text lines. It exists so the controller/widget/rendering contracts can be
/// exercised end-to-end before the real `TextModel`/`ViewModel` wiring lands.
///
/// TODO(M1): add `TextModelEngineBinding` that wraps
/// `lib/src/monaco/editor/common/model/textModel.dart` and
/// `viewModel/viewModelImpl.dar` (undo, decorations, tokenization, commands).
abstract class EngineBinding {
  /// Plain text content.
  String get text;

  /// Replaces the whole content.
  void setText(String text);

  /// Number of lines (>= 1).
  int get lineCount;

  /// 1-based line content, without the line terminator.
  String lineAt(int lineNumber);

  /// Length of the given 1-based line (in UTF-16 code units).
  int lineLength(int lineNumber);

  /// Replaces the document range `[startOffset, endOffset)` (LF-normalized
  /// offsets) with [text], preserving the rest of the document.
  ///
  /// Bindings backed by an incremental buffer (e.g. the ported `TextModel`)
  /// override this instead of rebuilding the whole document.
  void replaceRange(int startOffset, int endOffset, String text);

  /// Releases engine resources.
  void dispose();
}

/// M0 in-memory implementation of [EngineBinding].
class InMemoryEngineBinding implements EngineBinding {
  InMemoryEngineBinding(String initialText) {
    _lines = _split(initialText);
  }

  late List<String> _lines;

  @override
  String get text => _lines.join('\n');

  @override
  void setText(String text) {
    _lines = _split(text);
  }

  @override
  int get lineCount => _lines.isEmpty ? 1 : _lines.length;

  @override
  String lineAt(int lineNumber) {
    if (lineNumber < 1 || lineNumber > _lines.length) return '';
    return _lines[lineNumber - 1];
  }

  @override
  int lineLength(int lineNumber) => lineAt(lineNumber).length;

  @override
  void replaceRange(int startOffset, int endOffset, String text) {
    final String doc = this.text;
    final int start = startOffset.clamp(0, doc.length);
    final int end = endOffset.clamp(0, doc.length);
    if (start == end && text.isEmpty) return;
    setText(doc.replaceRange(start, end, text));
  }

  @override
  void dispose() {}

  static List<String> _split(String text) {
    final List<String> lines = text.split('\n');
    return lines.isEmpty ? <String>[''] : lines;
  }
}
