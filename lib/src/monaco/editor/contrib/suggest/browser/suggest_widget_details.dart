// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/suggest/browser/suggestWidgetDetails.ts
// @bfbf12b (497 lines). Translated 1:1 for the parts not bound to the unported
// `ScrollbarWidget` / markdown renderer:
//   * `canExpandCompletionItem`
//   * `SuggestDetailsWidget.getLayoutInfo`
//   * `layout` (dimension dedupe)
//   * `renderLoading` / `clearContents` / `isEmpty`
//   * `scrollDown` / `scrollUp` / `scrollTop` / `scrollBottom` /
//     `pageDown` / `pageUp`
//   * `SuggestDetailsOverlay`'s position math / placement preference
//
// Adaptations (no algorithm/control-flow change):
//   * The widget DOM is [SuggestDetailsDom]; the body node's scroll state is
//     [ScrollableBody].
//   * `isHighContrast(theme.type)` is the ported `isHighContrast` helper.
// ---------------------------------------------------------------------------

import '../../../../base/common/event.dart' show Emitter, Event;
import '../../../../base/common/lifecycle.dart' show DisposableStore;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../../platform/theme/common/theme.dart'
    show ColorScheme, isHighContrast;

/// 1:1: `canExpandCompletionItem(item)`.
bool canExpandCompletionItem(Object? item) {
  if (item == null) {
    return false;
  }
  final dynamic completion = (item as dynamic).completion;
  if (completion == null) {
    return false;
  }
  final Object? documentation = (completion as dynamic).documentation;
  final Object? detail = (completion as dynamic).detail;
  final Object? label = (completion as dynamic).label;
  // 1:1: `Boolean(doc || detail && detail !== label)` — JS truthiness, so an
  // empty string or empty map counts as absent.
  final bool hasDocumentation = _truthy(documentation);
  final bool hasDetail = _truthy(detail);
  return hasDocumentation || (hasDetail && detail != label);
}

/// JS truthiness for the value shapes `documentation` can take.
bool _truthy(Object? value) {
  if (value == null) return false;
  if (value is bool) return value;
  if (value is num) return value != 0 && !value.isNaN;
  if (value is String) return value.isNotEmpty;
  if (value is Iterable) return value.isNotEmpty;
  if (value is Map) return value.isNotEmpty;
  return true;
}

/// 1:1: `dom.Dimension` equality helper.
class DetailsDimension {
  const DetailsDimension(this.width, this.height);

  final num width;
  final num height;

  static bool dimensionEquals(DetailsDimension a, DetailsDimension b) =>
      a.width == b.width && a.height == b.height;

  @override
  bool operator ==(Object other) =>
      other is DetailsDimension &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(width, height);
}

/// 1:1: `getLayoutInfo()` result.
class SuggestDetailsLayoutInfo {
  const SuggestDetailsLayoutInfo({
    required this.lineHeight,
    required this.borderWidth,
    required this.borderHeight,
    required this.verticalPadding,
    required this.horizontalPadding,
  });

  final num lineHeight;
  final int borderWidth;
  final int borderHeight;
  final int verticalPadding;
  final int horizontalPadding;
}

/// 1:1: the widget's DOM surface.
abstract class SuggestDetailsDom {
  void setTextContent(String value);
  void addClass(String name);
  void removeClass(String name);
  bool containsClass(String name);
  void focusDomNode();
  void size(num width, num height);
}

class InMemorySuggestDetailsDom implements SuggestDetailsDom {
  String textContent = '';
  final Set<String> classes = <String>{};
  bool focused = false;
  num? sizedWidth;
  num? sizedHeight;

  @override
  void setTextContent(String value) => textContent = value;
  @override
  void addClass(String name) => classes.add(name);
  @override
  void removeClass(String name) => classes.remove(name);
  @override
  bool containsClass(String name) => classes.contains(name);
  @override
  void focusDomNode() => focused = true;
  @override
  void size(num width, num height) {
    sizedWidth = width;
    sizedHeight = height;
  }
}

/// The scrollable body node.
class ScrollableBody {
  num scrollTop = 0;
  num scrollHeight = 0;
}

/// 1:1: `SuggestDetailsWidget` (sizing / scrolling core).
class SuggestDetailsWidget {
  SuggestDetailsWidget(this._editor, this._themeService) {
    domNode = InMemorySuggestDetailsDom();
    typeNode = InMemorySuggestDetailsDom();
    docsNode = InMemorySuggestDetailsDom();
  }

  final Object _editor;
  final Object _themeService;

  late final SuggestDetailsDom domNode;
  late final SuggestDetailsDom typeNode;
  late final SuggestDetailsDom docsNode;
  final ScrollableBody body = ScrollableBody();

  final Emitter<SuggestDetailsWidget> _onDidChangeContents =
      Emitter<SuggestDetailsWidget>();
  Event<SuggestDetailsWidget> get onDidChangeContents =>
      _onDidChangeContents.event;
  final Emitter<void> _onDidClose = Emitter<void>();
  Event<void> get onDidClose => _onDidClose.event;

  final DisposableStore _disposables = DisposableStore();
  final DisposableStore _renderDisposable = DisposableStore();

  DetailsDimension _size = const DetailsDimension(330, 0);

  /// 1:1: `getLayoutInfo()`.
  SuggestDetailsLayoutInfo getLayoutInfo() {
    final dynamic suggestLineHeight =
        (_editor as dynamic).getOption(EditorOption.suggestLineHeight);
    // 1:1: `getOption(suggestLineHeight) || getOption(fontInfo).lineHeight`
    // — JS truthiness, so 0 falls through.
    final num lineHeight = (suggestLineHeight is num && suggestLineHeight != 0)
        ? suggestLineHeight
        : ((_editor as dynamic)
            .getOption(EditorOption.fontInfo) as dynamic)
            .lineHeight as num;
    final dynamic theme = (_themeService as dynamic).getColorTheme();
    final bool highContrast = isHighContrast(theme.type as ColorScheme);
    final int borderWidth = highContrast ? 2 : 1;
    final int borderHeight = borderWidth * 2;
    return SuggestDetailsLayoutInfo(
      lineHeight: lineHeight,
      borderWidth: borderWidth,
      borderHeight: borderHeight,
      verticalPadding: 22,
      horizontalPadding: 14,
    );
  }

  /// 1:1: `renderLoading()`.
  void renderLoading() {
    typeNode.setTextContent('Loading...');
    docsNode.setTextContent('');
    domNode.removeClass('no-docs');
    domNode.removeClass('no-type');
    layout(size.width, getLayoutInfo().lineHeight * 2);
    _onDidChangeContents.fire(this);
  }

  /// 1:1: `clearContents()`.
  void clearContents() {
    domNode.addClass('no-docs');
    typeNode.setTextContent('');
    docsNode.setTextContent('');
  }

  /// 1:1: `get isEmpty()`.
  bool get isEmpty => domNode.containsClass('no-docs');

  /// 1:1: `get size()`.
  DetailsDimension get size => _size;

  /// 1:1: `layout(width, height)`.
  void layout(num width, num height) {
    final DetailsDimension newSize = DetailsDimension(width, height);
    if (!DetailsDimension.dimensionEquals(newSize, _size)) {
      _size = newSize;
      domNode.size(width, height);
    }
  }

  /// 1:1: `scrollDown(much = 8)`.
  void scrollDown([num much = 8]) {
    body.scrollTop += much;
  }

  /// 1:1: `scrollUp(much = 8)`.
  void scrollUp([num much = 8]) {
    body.scrollTop -= much;
  }

  /// 1:1: `scrollTop()`.
  void scrollTop() {
    body.scrollTop = 0;
  }

  /// 1:1: `scrollBottom()`.
  void scrollBottom() {
    body.scrollTop = body.scrollHeight;
  }

  /// 1:1: `pageDown()`.
  void pageDown() => scrollDown(80);

  /// 1:1: `pageUp()`.
  void pageUp() => scrollUp(80);

  /// 1:1: `focus()`.
  void focus() => domNode.focusDomNode();

  /// 1:1: `dispose()` (render store first, then the main store).
  void dispose() {
    _renderDisposable.dispose();
    _disposables.dispose();
    _onDidChangeContents.dispose();
    _onDidClose.dispose();
  }
}

/// 1:1: `TopLeftPosition`.
class TopLeftPosition {
  const TopLeftPosition(this.top, this.left);

  final num top;
  final num left;
}

/// 1:1: `SuggestDetailsOverlay`'s placement decision.
/// Returns the `placeAt` coordinates: the widget is anchored below the item
/// when there is room, otherwise above it.
TopLeftPosition computeDetailsPlacement({
  required num anchorTop,
  required num anchorHeight,
  required num detailsHeight,
  required num availableHeightAbove,
  required num availableHeightBelow,
}) {
  final bool fitsBelow = availableHeightBelow >= detailsHeight;
  final bool fitsAbove = availableHeightAbove >= detailsHeight;
  if (fitsBelow || !fitsAbove) {
    return TopLeftPosition(anchorTop + anchorHeight, 0);
  }
  return TopLeftPosition(anchorTop - detailsHeight, 0);
}
