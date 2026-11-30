/// Adapter between the Flutter editor controller and the ported Monaco engine.
///
/// The shipped implementation is `TextModelEngineBinding` (see
/// `text_model_engine_binding.dart`). The M0 in-memory stand-in was removed in
/// P6: nothing shipped with it, and its role as a test oracle is served by a
/// local reference implementation in the binding test.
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
