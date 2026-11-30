// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/browser/controller/clipboardUtils.test.ts
// @bfbf12b (43 lines). Translated 1:1. Do not refactor.
//
// Adaptations: browser `File`/`DataTransfer`/`ClipboardEvent` replaced by the
// narrow carriers from the implementation file.
// ---------------------------------------------------------------------------

import '../../../../base/common/mime.dart' show Mimes;
import '../../../browser/controller/edit_context/clipboard_utils.dart'
    show
        IClipboardBrowserEvent,
        IClipboardDataTransfer,
        IClipboardFile,
        createClipboardPasteEvent;

/// 1:1: result of the source test's `paste()` helper.
class PasteResult {
  PasteResult(this.text, this.metadata);

  final String text;
  final Object? metadata;

  @override
  bool operator ==(Object other) =>
      other is PasteResult && other.text == text && other.metadata == metadata;

  @override
  int get hashCode => Object.hash(text, metadata);

  @override
  String toString() => 'PasteResult($text, $metadata)';
}

class _File implements IClipboardFile {
  _File(this.name);

  @override
  final String name;

  @override
  String? get path => null;
}

class _DataTransfer implements IClipboardDataTransfer {
  _DataTransfer(this.files);

  @override
  final List<Object> files;

  @override
  List<String> get types => <String>[];

  @override
  String getData(String type) => '';

  @override
  void setData(String type, String value) {}
}

class _ClipboardEvent implements IClipboardBrowserEvent {
  _ClipboardEvent(this.clipboardData);

  @override
  final Object clipboardData;

  @override
  void preventDefault() {}

  @override
  void stopImmediatePropagation() {}
}

/// 1:1: the test's `paste()` helper.
PasteResult paste(String? Function(Object file)? getFilePath) {
  const List<String> names = <String>['example.txt', 'notes #1.md'];
  final List<Object> files =
      names.map((String name) => _File(name)).toList();
  final _DataTransfer clipboardData = _DataTransfer(files);
  final _ClipboardEvent event = _ClipboardEvent(clipboardData);
  final Object result = createClipboardPasteEvent(event, getFilePath);
  return PasteResult(
      (result as dynamic).text as String, (result as dynamic).metadata as Object?);
}

void runAll() {
  const Map<String, String> paths = <String, String>{
    'example.txt': '/home/john/Downloads/example.txt',
    'notes #1.md': '/home/john/Downloads/my folder/notes #1.md',
  };

  final PasteResult filesWithPaths = paste((Object file) {
    final String name = (file as IClipboardFile).name;
    return paths[name];
  });
  final PasteResult filesWithoutPaths = paste((Object file) => null);
  final PasteResult inMemoryFiles = paste(null);

  // assert.deepStrictEqual of the source test
  assert(filesWithPaths ==
      PasteResult(
          '/home/john/Downloads/example.txt\n'
          '/home/john/Downloads/my folder/notes #1.md',
          null));
  assert(filesWithoutPaths ==
      PasteResult('example.txt\nnotes #1.md', null));
  assert(inMemoryFiles == PasteResult('example.txt\nnotes #1.md', null));
}
