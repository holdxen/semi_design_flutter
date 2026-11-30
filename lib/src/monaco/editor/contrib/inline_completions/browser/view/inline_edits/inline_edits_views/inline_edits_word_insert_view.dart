// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/view/
//   inlineEdits/inlineEditsViews/inlineEditsWordInsertView.ts @bfbf12b
//   (138 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ObservableCodeEditor` / `ICodeEditor` are consumed as `dynamic` handles
//     (matching the view layer convention), so the layout math can be replayed
//     headlessly with fake observables.
//   * The `n` DOM builder is abstracted behind [WordInsertDom]; the default
//     [WordInsertDom.noop] builds nothing (`null` nodes) and ignores reactive
//     style/children bindings. Hosts wire a concrete builder. This is the same
//     browser-carrier approach used by the other inlineEdits views.
//   * `derived(this, …)` private fields stay public (`layout`, `start`) where
//     truth replay needs to observe them.
//   * `Event.None` → `eventNone`; overlay position literal
//     `{ preference: { top: 0, left: 0 } }` → the port's
//     `IOverlayWidgetPosition(TOP_RIGHT_CORNER)` carrier.
// ---------------------------------------------------------------------------

import '../../../../../../../base/common/event.dart' show Event, eventNone;
import '../../../../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable;
import '../../../../../../../base/common/observable.dart'
    show
        IObservable,
        IReader,
        constObservable,
        derived;
import '../../../../../../../platform/theme/common/color_utils.dart'
    show asCssVariable;
import '../../../../../../browser/editor_browser.dart'
    show OverlayWidgetPositionPreference;
import '../../../../../../browser/observable_code_editor.dart'
    show IObservableOverlayWidget, IOverlayWidgetPosition;
import '../../../../../../common/config/editor_options.dart' show EditorOption;
import '../../../../../../common/core/2d/point.dart' show Point;
import '../../../../../../common/core/2d/rect.dart' show Rect;
import '../../../../../../common/core/edits/text_edit.dart' show TextReplacement;
import '../../../../../../common/core/position.dart' show Position;
import '../../../../../../common/core/ranges/offset_range.dart' show OffsetRange;
import '../../../../../inlineCompletions/browser/view/inlineEdits/inline_edits_view_interface.dart'
    show IInlineEditsView, InlineEditClickEvent;
import '../theme.dart'
    show INLINE_EDITS_BORDER_RADIUS, getModifiedBorderColor;
import '../utils/utils.dart' show mapOutFalsy, rectToProps;

const int _maxSafeInteger = 9007199254740991;

/// Layout carrier produced by the `_layout` derived.
class WordInsertLayout {
  WordInsertLayout(
      this.modified, this.center, this.background, this.lowerBackground);

  final Rect modified;
  final Point center;
  final Rect background;
  final Rect lowerBackground;
}

/// A built DOM node (or `null` for the noop builder).
class WordInsertNode {
  const WordInsertNode(this.element);

  final Object? element;

  /// 1:1: `node.keepUpdated(store)`.
  void keepUpdated(DisposableStore store) {}
}

/// 1:1: the `n` DOM builder surface used by this view.
abstract class WordInsertDom {
  const WordInsertDom();

  WordInsertNode div(Map<String, Object?> attrs, List<Object?> children);
  WordInsertNode svg(Map<String, Object?> attrs, List<Object?> children);
  WordInsertNode svgElem(String tag, Map<String, Object?> attrs);

  static const WordInsertDom noop = _NoopWordInsertDom();
}

class _NoopWordInsertDom extends WordInsertDom {
  const _NoopWordInsertDom();

  @override
  WordInsertNode div(Map<String, Object?> attrs, List<Object?> children) =>
      const WordInsertNode(null);

  @override
  WordInsertNode svg(Map<String, Object?> attrs, List<Object?> children) =>
      const WordInsertNode(null);

  @override
  WordInsertNode svgElem(String tag, Map<String, Object?> attrs) =>
      const WordInsertNode(null);
}

/// 1:1: the overlay widget object literal passed to `createOverlayWidget`.
class _WordInsertOverlayWidget implements IObservableOverlayWidget {
  _WordInsertOverlayWidget(this.domNode);

  @override
  final Object? domNode;

  @override
  final IObservable<IOverlayWidgetPosition?> position = constObservable(
      IOverlayWidgetPosition(OverlayWidgetPositionPreference.TOP_RIGHT_CORNER));

  @override
  final IObservable<num> minContentWidthInPx = constObservable(0);

  @override
  final bool allowEditorOverflow = false;
}

/// 1:1: `export class InlineEditsWordInsertView extends Disposable implements
/// IInlineEditsView`.
class InlineEditsWordInsertView extends Disposable implements IInlineEditsView {
  InlineEditsWordInsertView(
    this._editor,
    this._edit,
    this._tabAction, {
    WordInsertDom? dom,
  }) : super() {
    final DisposableStore disposables = DisposableStore();
    register(disposables);
    _disposables = disposables;

    final dynamic editor = _editor;
    start = (editor.observePosition(
        constObservable<Position?>(_edit.range.getStartPosition()),
        disposables)) as IObservable<Point?>;
    layout = derived<WordInsertLayout?, void>((IReader reader) {
      final Point? startPoint = start.read(reader);
      if (startPoint == null) {
        return null;
      }
      final num contentLeft = (editor.layoutInfoContentLeft as IObservable<num>)
          .read(reader);
      final num lineHeight = (editor.observeLineHeightForPosition(
              _edit.range.getStartPosition()) as IObservable<num>)
          .read(reader);

      final num w = ((editor.getOption(EditorOption.fontInfo)
              as IObservable<Object?>)
          .read(reader) as dynamic)
          .typicalHalfwidthCharacterWidth as num;
      final num width = _edit.text.length * w + 5;

      final Point center = Point(
          contentLeft +
              startPoint.x +
              w / 2 -
              (editor.scrollLeft as IObservable<num>).read(reader),
          startPoint.y);

      final Rect modified = Rect.fromLeftTopWidthHeight(
          center.x - width / 2, center.y + lineHeight + 5, width, lineHeight);
      final Rect background =
          Rect.hull(<Rect>[Rect.fromPoint(center), modified]).withMargin(4);

      return WordInsertLayout(
        modified,
        center,
        background,
        background.intersectVertical(
            OffsetRange((modified.top - 2).toInt(), _maxSafeInteger)),
      );
    });

    final WordInsertDom builder = dom ?? WordInsertDom.noop;
    _div = builder.div(<String, Object?>{
      'class': 'word-insert',
    }, <Object?>[
      derived<List<WordInsertNode>, void>((IReader reader) {
        final Object? layoutValue = mapOutFalsy(layout).read(reader);
        if (layoutValue is! IObservable) {
          return const <WordInsertNode>[];
        }
        final String modifiedBorderColor =
            asCssVariable(getModifiedBorderColor(tabAction).read(reader));

        return <WordInsertNode>[
          builder.div(<String, Object?>{
            'style': <String, Object?>{
              'position': 'absolute',
              ...rectToProps((IReader r) => layout.read(r)?.lowerBackground),
              'borderRadius': '${INLINE_EDITS_BORDER_RADIUS}px',
              'background': 'var(--vscode-editor-background)',
            },
          }, const <Object?>[]),
          builder.div(<String, Object?>{
            'style': <String, Object?>{
              'position': 'absolute',
              ...rectToProps((IReader r) => layout.read(r)?.modified),
              'borderRadius': '${INLINE_EDITS_BORDER_RADIUS}px',
              'padding': '0px',
              'textAlign': 'center',
              'background': 'var(--vscode-inlineEdit-modifiedChangedTextBackground)',
              'fontFamily': _readOption(editor, EditorOption.fontFamily, reader),
              'fontSize': _readOption(editor, EditorOption.fontSize, reader),
              'fontWeight': _readOption(editor, EditorOption.fontWeight, reader),
            },
          }, <Object?>[_edit.text]),
          builder.div(<String, Object?>{
            'style': <String, Object?>{
              'position': 'absolute',
              ...rectToProps((IReader r) => layout.read(r)?.background),
              'borderRadius': '${INLINE_EDITS_BORDER_RADIUS}px',
              'border': '1px solid $modifiedBorderColor',
              //background: 'rgba(122, 122, 122, 0.12)', looks better
              'background':
                  'var(--vscode-inlineEdit-wordReplacementView-background)',
            },
          }, const <Object?>[]),
          builder.svg(<String, Object?>{
            'viewBox': '0 0 12 18',
            'width': 12,
            'height': 18,
            'fill': 'none',
            'style': <String, Object?>{
              'position': 'absolute',
              'left': derived<num, void>(
                  (IReader r) => layout.read(r)!.center.x - 9),
              'top': derived<num, void>(
                  (IReader r) => layout.read(r)!.center.y + 4),
              'transform': 'scale(1.4, 1.4)',
            },
          }, <Object?>[
            builder.svgElem('path', <String, Object?>{
              'd': 'M5.06445 0H7.35759C7.35759 0 7.35759 8.47059 7.35759 '
                  '11.1176C7.35759 13.7647 9.4552 18 13.4674 18C17.4795 18 '
                  '-2.58445 18 0.281373 18C3.14719 18 5.06477 14.2941 5.06477 '
                  '11.1176C5.06477 7.94118 5.06445 0 5.06445 0Z',
              'fill': 'var(--vscode-inlineEdit-modifiedChangedTextBackground)',
            }),
          ]),
        ];
      }),
    ]);
    _div.keepUpdated(_disposables);
    isHovered = constObservable(false);

    register((editor.createOverlayWidget(
        _WordInsertOverlayWidget(_div.element)) as IDisposable));
  }

  final dynamic _editor;

  /// Must be single-line in both sides.
  final TextReplacement _edit;

  final IObservable<String> _tabAction;

  late final DisposableStore _disposables;

  late final IObservable<Point?> start;

  late final IObservable<WordInsertLayout?> layout;

  late final WordInsertNode _div;

  @override
  late final IObservable<bool> isHovered;

  @override
  IObservable<num>? get minEditorScrollHeight => null;

  @override
  Event<InlineEditClickEvent> get onDidClick => eventNone;

  IObservable<String> get tabAction => _tabAction;

  IObservable<WordInsertLayout?> get layoutObservable => layout;

  static Object? _readOption(
      dynamic editor, int option, IReader reader) {
    final Object? value =
        (editor.getOption(option) as IObservable<Object?>).read(reader);
    return value;
  }
}