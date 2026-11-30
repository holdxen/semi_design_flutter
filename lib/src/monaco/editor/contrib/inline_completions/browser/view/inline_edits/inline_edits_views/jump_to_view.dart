// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/view/
//   inlineEdits/inlineEditsViews/jumpToView.ts @bfbf12b (219 lines).
// Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ObservableCodeEditor` / `IThemeService` / `IKeybindingService` /
//     `IContextKeyService` are dynamic handles.
//   * The `n` DOM builder is abstracted behind [JumpToViewDom] (default noop) —
//     `n.elem`/`n.div`/`n.ref` map to [JumpToViewDom.elem] with an optional
//     `ref` callback. Same browser-carrier approach as the other views.
//   * Colors are identifier strings; `getEditorBlendedColor` yields the
//     identifier itself as an `IObservable<String>`.
//   * `derived(reader => editor.observePosition(...)).flatten()` → subscribe
//     once against an inner position observable (equivalent, avoids the
//     reader-store flatten plumbing).
//   * `animateFixedValues` uses [RunOnceScheduler]; a `schedulerFactory` seam
//     lets tests drive the blink sequence deterministically.
//   * `IModelDeltaDecoration` object literals → `Map<String,Object?>`.
// ---------------------------------------------------------------------------

import '../../../../../../../base/common/async.dart' show RunOnceScheduler;
import '../../../../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore;
import '../../../../../../../base/common/observable.dart'
    show
        DebugLocation,
        IObservable,
        IReader,
        ISettableObservable,
        constObservable,
        derived,
        observableFromEvent,
        observableValue;
import '../../../../../../common/core/2d/point.dart' show Point;
import '../../../../../../common/core/2d/rect.dart' show Rect;
import '../../../../../../common/core/position.dart' show Position;
import '../../../../../../common/core/range.dart' show Range;
import '../../../../../inlineCompletions/browser/controller/command_ids.dart' show inlineSuggestCommitId;
import '../theme.dart'
    show
        getEditorBlendedColor,
        inlineEditIndicatorPrimaryBackground,
        inlineEditIndicatorPrimaryBorder,
        inlineEditIndicatorPrimaryForeground;
import '../utils/utils.dart' show rectToProps;

/// A buildable DOM node (or `null` element for the noop builder).
class JumpToViewNode {
  const JumpToViewNode(this.element);

  final Object? element;

  JumpToViewNode keepUpdated(Object store) => this;
}

/// 1:1: the `n` DOM builder surface used by this view.
abstract class JumpToViewDom {
  const JumpToViewDom();

  JumpToViewNode elem(
      String tag, Map<String, Object?> attrs, List<Object?> children);

  JumpToViewNode div(Map<String, Object?> attrs, List<Object?> children) =>
      elem('div', attrs, children);

  static const JumpToViewDom noop = _NoopJumpToViewDom();
}

class _NoopJumpToViewDom extends JumpToViewDom {
  const _NoopJumpToViewDom();

  @override
  JumpToViewNode elem(
          String tag, Map<String, Object?> attrs, List<Object?> children) =>
      const JumpToViewNode(null);
}

/// A `{ value, durationMs }` pair for [animateFixedValues].
class AnimatedFixedValue<T> {
  const AnimatedFixedValue(this.value, this.durationMs);

  final T value;
  final int durationMs;
}

/// 1:1: `function animateFixedValues<T>(values)`.
///
/// The TS implementation is driven by `observableFromEvent` + `RunOnceScheduler`
/// (one live timer while observed). The port keeps the same cycle but exposes a
/// [schedulerFactory] seam so the sequence can be replayed deterministically.
IObservable<T> animateFixedValues<T>(
  List<AnimatedFixedValue<T>> values, {
  DebugLocation? debugLocation,
  RunOnceScheduler Function(void Function() runner)? schedulerFactory,
}) {
  int idx = 0;
  final ISettableObservable<T, void> result =
      observableValue<T, void>('animateFixedValues', values[0].value);
  RunOnceScheduler? timer;
  final RunOnceScheduler Function(void Function() runner) make =
      schedulerFactory ?? ((void Function() runner) => RunOnceScheduler(runner, 0));
  timer = make(() {
    idx = (idx + 1) % values.length;
    result.set(values[idx].value, null, null);
    timer!.schedule(values[idx].durationMs);
  });
  timer.schedule(0);
  return result;
}

/// 1:1: `function keybindingLabel(keybinding)`.
JumpToViewNode keybindingLabel<T>(
  IObservable<T?> keybinding,
  JumpToViewDom dom, {
  void Function(Object? element)? mount,
}) {
  return dom.elem('div', <String, Object?>{
    'style': <String, Object?>{},
    'ref': mount,
  }, const <Object?>[]);
}

/// 1:1: `export class JumpToView extends Disposable`.
class JumpToView extends Disposable {
  JumpToView(
    this._editor,
    Map<String, Object?> options,
    this._data, {
    dynamic themeService,
    dynamic keybindingService,
    dynamic contextKeyService,
    JumpToViewDom? dom,
    RunOnceScheduler Function(void Function() runner)? schedulerFactory,
  }) : super() {
    _themeService = themeService;
    _keybindingService = keybindingService;
    _contextKeyService = contextKeyService;
    _dom = dom ?? JumpToViewDom.noop;
    _style = options['style'] as String;
    _keybinding = _getKeybinding(inlineSuggestCommitId);

    final DisposableStore disposables = DisposableStore();
    register(disposables);
    _disposables = disposables;

    final dynamic ed = _editor;

    final IObservable<Position?> jumpPos = derived<Position?, void>((IReader r) {
      final Map<String, Object?>? d = _data.read(r);
      return d == null ? null : d['jumpToPosition'] as Position?;
    });
    pos = (ed.observePosition(jumpPos, _disposables) as IObservable<Point?>);

    styles = derived<Map<String, String>, void>((IReader reader) {
      return <String, String>{
        'background': getEditorBlendedColor(
                inlineEditIndicatorPrimaryBackground, _themeService)
            .read(reader)
            .toString(),
        'foreground': getEditorBlendedColor(
                inlineEditIndicatorPrimaryForeground, _themeService)
            .read(reader)
            .toString(),
        'border': getEditorBlendedColor(
                inlineEditIndicatorPrimaryBorder, _themeService)
            .read(reader)
            .toString(),
      };
    });

    layout = derived<Map<String, Object?>?, void>((IReader reader) {
      final Map<String, Object?>? data = _data.read(reader);
      if (data == null) {
        return null;
      }

      final Position position = data['jumpToPosition']! as Position;
      final num lineHeight = (ed
              .observeLineHeightForLine(
                  constObservable<num>(position.lineNumber)) as IObservable<int?>)
          .read(reader) ??
          0;
      final num scrollLeft = (ed.scrollLeft as IObservable<num>).read(reader);

      final Point? point = pos.read(reader);
      if (point == null) {
        return null;
      }

      final dynamic layoutInfo = (ed.layoutInfo as IObservable<Object?>).read(reader);

      final Rect widgetRect = Rect.fromLeftTopWidthHeight(
          point.x + (layoutInfo.contentLeft as num) + 2 - scrollLeft,
          point.y,
          100,
          lineHeight);

      return <String, Object?>{'widgetRect': widgetRect};
    });

    blink = animateFixedValues<bool>(
      const <AnimatedFixedValue<bool>>[
        AnimatedFixedValue<bool>(true, 600),
        AnimatedFixedValue<bool>(false, 600),
      ],
      schedulerFactory: schedulerFactory,
    );

    widget = _buildWidget();
    widget.keepUpdated(this);

    register((ed.createOverlayWidget(<String, Object?>{
      'domNode': widget.element,
      'position': constObservable<Object?>(null),
      'allowEditorOverflow': false,
      'minContentWidthInPx': constObservable<num>(0),
    })) as dynamic);

    register((ed.setDecorations(derived<List<Object?>, void>((IReader reader) {
      final Map<String, Object?>? data = _data.read(reader);
      if (data == null) {
        return <Object?>[];
      }
      final Position jumpToPosition = data['jumpToPosition']! as Position;
      // use injected text at position
      return <Object?>[
        <String, Object?>{
          'range': Range.fromPositions(jumpToPosition, end: jumpToPosition),
          'options': <String, Object?>{
            'description': 'inline-edit-jump-to-decoration',
            'inlineClassNameAffectsLetterSpacing': true,
            'showIfCollapsed': true,
            'after': <String, Object?>{
              'content': _style == 'label' ? '          ' : '  ',
            },
          },
        },
      ];
    })) as dynamic));
  }

  final dynamic _editor;

  final IObservable<Map<String, Object?>?> _data;

  dynamic _themeService;
  dynamic _keybindingService;
  dynamic _contextKeyService;
  late final JumpToViewDom _dom;

  late final String _style;

  late final IObservable<Object?> _keybinding;

  late final IObservable<Point?> pos;

  late final IObservable<Map<String, String>> styles;

  late final IObservable<Map<String, Object?>?> layout;

  late final IObservable<bool> blink;

  late final JumpToViewNode widget;

  late final DisposableStore _disposables;

  IObservable<Object?> _getKeybinding(String? commandId,
      [DebugLocation? debugLocation]) {
    if (commandId == null) {
      return constObservable<Object?>(null);
    }
    final dynamic ctx = _contextKeyService;
    final dynamic kbs = _keybindingService;
    return observableFromEvent<Object?, Object?>(
      this,
      ctx.onDidChangeContext,
      (Object? _) => kbs.lookupKeybinding(commandId),
      debugLocation,
    );
  }

  JumpToViewNode _buildWidget() {
    return _dom.div(<String, Object?>{
      'class': 'inline-edit-jump-to-widget',
      'style': <String, Object?>{
        'position': 'absolute',
        'display': layout.map((Map<String, Object?>? l, IReader _) =>
            l != null ? 'flex' : 'none'),
        'alignItems': 'center',
        'cursor': 'pointer',
        'userSelect': 'none',
        ...rectToProps((IReader reader) =>
            layout.read(reader)?['widgetRect'] as Rect?),
      },
    }, <Object?>[
      derived<List<Object?>, void>((IReader reader) {
        if (_data.read(reader) == null) {
          return <Object?>[];
        }

        // Main content container with rounded border.
        return <Object?>[
          _dom.div(<String, Object?>{
            'style': <String, Object?>{
              'display': 'flex',
              'alignItems': 'center',
              'gap': '4px',
              'padding': '0 4px',
              'height': '100%',
              'backgroundColor':
                  styles.map((Map<String, String> s, IReader _) => s['background']),
              '--vscodeIconForeground':
                  styles.map((Map<String, String> s, IReader _) => s['foreground']),
              'border': styles.map((Map<String, String> s, IReader _) =>
                  '1px solid ${s['border']}'),
              'borderRadius': '3px',
              'boxSizing': 'border-box',
              'fontSize': '11px',
              'color':
                  styles.map((Map<String, String> s, IReader _) => s['foreground']),
            },
          }, <Object?>[
            if (_style == 'cursor')
              _dom.elem('div', <String, Object?>{
                'style': <String, Object?>{
                  'borderLeft': '2px solid',
                  'height': 14,
                  'opacity': blink.map((bool b, IReader _) => b ? '0' : '1'),
                },
              }, const <Object?>[])
            else
              <Object?>[
                derived<JumpToViewNode, void>((IReader _) => _dom.elem(
                    'div', const <String, Object?>{},
                    <Object?>[keybindingLabel(_keybinding, _dom)])),
                _dom.elem('div', <String, Object?>{
                  'style': <String, Object?>{
                    'lineHeight': layout.map(
                        (Map<String, Object?>? l, IReader _) =>
                            (l?['widgetRect'] as Rect?)?.height),
                    'marginTop': '-2px',
                  },
                }, <Object?>['to jump']),
              ],
          ]),
        ];
      }),
    ]);
  }
}