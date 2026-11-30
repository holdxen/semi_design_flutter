// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/editorState/test/browser/editorState.test.ts
// @bfbf12b — all six cases preserved.
// ---------------------------------------------------------------------------

import '../../../../../base/common/uri.dart' show URI;
import '../../../../common/core/position.dart' show Position;
import '../../../../common/core/selection.dart' show Selection;
import '../../../editorState/browser/editor_state.dart'
    show CodeEditorStateFlag, EditorState, IEditorStateCodeEditor, IEditorStateTextModel;

class _StubModel implements IEditorStateTextModel {
  _StubModel(this.uri, this.version);
  @override
  final Object uri;
  final int? version;
  @override
  int getVersionId() => version ?? 0;
  @override
  Object get onDidChangeContent => Object();
}

class _StubEditor implements IEditorStateCodeEditor {
  _StubEditor({this.model, this.position, this.selection, this.left, this.top});
  final IEditorStateTextModel? model;
  final Position? position;
  final Selection? selection;
  final num? left;
  final num? top;

  @override
  Object? getModel() => model;
  @override
  Position? getPosition() => position;
  @override
  Selection? getSelection() => selection;
  @override
  num getScrollLeft() => left ?? 0;
  @override
  num getScrollTop() => top ?? 0;
  @override
  Object get onDidChangeCursorPosition => Object();
  @override
  Object get onDidChangeCursorSelection => Object();
  @override
  Object get onDidScrollChange => Object();
  @override
  Object get onDidChangeModel => Object();
  @override
  Object get onDidChangeModelContent => Object();
}

const int _allFlags = CodeEditorStateFlag.Value |
    CodeEditorStateFlag.Selection |
    CodeEditorStateFlag.Position |
    CodeEditorStateFlag.Scroll;

bool _validate(_StubEditor source, _StubEditor target) =>
    EditorState(source, _allFlags).validate(target);

void _expect(bool actual, bool expected, String msg) {
  assert(actual == expected, '$msg: expected $expected, got $actual');
}

/// 1:1: `test('empty editor state should be valid')`
void testEmpty() => _expect(_validate(_StubEditor(), _StubEditor()), true, 'empty');

/// 1:1: `test('different model URIs should be invalid')`
void testDifferentUris() => _expect(
    _validate(
      _StubEditor(model: _StubModel(URI.parse('http://test1'), null)),
      _StubEditor(model: _StubModel(URI.parse('http://test2'), null)),
    ),
    false,
    'uris');

/// 1:1: `test('different model versions should be invalid')`
void testDifferentVersions() => _expect(
    _validate(
      _StubEditor(model: _StubModel(URI.parse('http://dummy.org'), 1)),
      _StubEditor(model: _StubModel(URI.parse('http://dummy.org'), 2)),
    ),
    false,
    'versions');

/// 1:1: `test('different positions should be invalid')`
void testDifferentPositions() => _expect(
    _validate(
      _StubEditor(position: Position(1, 2)),
      _StubEditor(position: Position(2, 3)),
    ),
    false,
    'positions');

/// 1:1: `test('different selections should be invalid')`
void testDifferentSelections() => _expect(
    _validate(
      _StubEditor(selection: Selection(1, 2, 3, 4)),
      _StubEditor(selection: Selection(5, 2, 3, 4)),
    ),
    false,
    'selections');

/// 1:1: `test('different scroll positions should be invalid')`
void testDifferentScroll() => _expect(
    _validate(
      _StubEditor(left: 1, top: 2),
      _StubEditor(left: 3, top: 2),
    ),
    false,
    'scroll');

void runAll() {
  testEmpty();
  testDifferentUris();
  testDifferentVersions();
  testDifferentPositions();
  testDifferentSelections();
  testDifferentScroll();
}
