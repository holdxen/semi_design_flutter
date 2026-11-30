// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/hover/browser/resizableContentWidget.ts
// (109 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../base/browser/dom.dart' as dom
    show Dimension, getClientArea, getDomNodePagePosition;
import '../../../../base/browser/ui/resizable/resizable.dart'
    show ResizableHTMLElement;
import '../../../../base/common/lifecycle.dart' show Disposable, toDisposable;
import '../../../browser/editor_browser.dart' show ContentWidgetPositionPreference;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/position.dart' show IPosition, Position;

/// 1:1: `export abstract class ResizableContentWidget`.
abstract class ResizableContentWidget extends Disposable {
  ResizableContentWidget(this._editor, [dom.Dimension? minimumSize])
      : super() {
    final dom.Dimension size = minimumSize ?? dom.Dimension(10, 10);
    resizableNode = ResizableHTMLElement();
    register(toDisposable(() => resizableNode.dispose()));
    resizableNode.domNode.style['position'] = 'absolute';
    resizableNode.minSize = dom.Dimension.lift(size);
    resizableNode.layout(size.height, size.width);
    layoutCalls.add(<num>[size.height, size.width]);
    resizableNode.enableSashes(true, true, true, true);
    sashes = <bool>[true, true, true, true];
    register(resizableNode.onDidResize((Object e) {
      _resize(dom.Dimension((e as dynamic).dimension.width as int,
          (e as dynamic).dimension.height as int));
      if ((e as dynamic).done) {
        _isResizing = false;
      }
    }));
    register(resizableNode.onDidWillResize(() {
      _isResizing = true;
    }));
  }

  static const int TOP_HEIGHT = 30;
  static const int BOTTOM_HEIGHT = 24;

  final Object _editor;
  late final ResizableHTMLElement resizableNode;
  Object? contentPosition;
  bool _isResizing = false;

  /// Test bridges mirroring the sash/layout calls (the TS test inspects them).
  final List<List<num>> layoutCalls = <List<num>>[];
  List<bool> sashes = <bool>[];

  bool get allowEditorOverflow => true;
  bool get suppressMouseDown => false;
  bool get isResizing => _isResizing;

  String getId();

  Object getDomNode() => resizableNode.domNode;

  Object? getPosition() => contentPosition;

  Position? get position {
    final Object? pos = (contentPosition as dynamic)?.position;
    return pos == null ? null : Position.lift(pos as IPosition);
  }

  int? availableVerticalSpaceAbove(IPosition position) {
    final Object? editorDomNode = (_editor as dynamic).getDomNode();
    final Object? mouseBox =
        (_editor as dynamic).getScrolledVisiblePosition(position);
    if (editorDomNode == null || mouseBox == null) return null;
    final Object editorBox =
        dom.getDomNodePagePosition(editorDomNode as dynamic);
    return ((editorBox as dynamic).top as num).toInt() +
        ((mouseBox as dynamic).top as num).toInt() -
        TOP_HEIGHT;
  }

  int? availableVerticalSpaceBelow(IPosition position) {
    final Object? editorDomNode = (_editor as dynamic).getDomNode();
    final Object? mouseBox =
        (_editor as dynamic).getScrolledVisiblePosition(position);
    if (editorDomNode == null || mouseBox == null) return null;
    final Object editorBox =
        dom.getDomNodePagePosition(editorDomNode as dynamic);
    final dom.Dimension bodyBox = dom.getClientArea(
        (editorDomNode as dynamic).ownerDocument.body as dynamic);
    final int mouseBottom = ((editorBox as dynamic).top as num).toInt() +
        ((mouseBox as dynamic).top as num).toInt() +
        ((mouseBox as dynamic).height as num).toInt();
    return bodyBox.height.toInt() - mouseBottom - BOTTOM_HEIGHT;
  }

  int findPositionPreference(int widgetHeight, IPosition showAtPosition) {
    final int maxHeightBelow = _min(
        availableVerticalSpaceBelow(showAtPosition) ?? 0x7fffffff, widgetHeight);
    final int maxHeightAbove = _min(
        availableVerticalSpaceAbove(showAtPosition) ?? 0x7fffffff, widgetHeight);
    final int maxHeight = _min(_max(maxHeightAbove, maxHeightBelow), widgetHeight);
    final int height = _min(widgetHeight, maxHeight);

    final int renderingAbove;
    final Object options = (_editor as dynamic).getOption(EditorOption.hover);
    if ((options as dynamic).above) {
      renderingAbove = height <= maxHeightAbove
          ? ContentWidgetPositionPreference.ABOVE
          : ContentWidgetPositionPreference.BELOW;
    } else {
      renderingAbove = height <= maxHeightBelow
          ? ContentWidgetPositionPreference.BELOW
          : ContentWidgetPositionPreference.ABOVE;
    }
    if (renderingAbove == ContentWidgetPositionPreference.ABOVE) {
      resizableNode.enableSashes(true, true, false, false);
      sashes = <bool>[true, true, false, false];
    } else {
      resizableNode.enableSashes(false, true, true, false);
      sashes = <bool>[false, true, true, false];
    }
    return renderingAbove;
  }

  void _resize(dom.Dimension dimension) {
    resizableNode.layout(dimension.height, dimension.width);
    layoutCalls.add(<num>[dimension.height, dimension.width]);
  }

  static int _min(int a, int b) => a < b ? a : b;
  static int _max(int a, int b) => a > b ? a : b;
}
