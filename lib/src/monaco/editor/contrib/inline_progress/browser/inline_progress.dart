// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inline_progress/browser/inlineProgress.ts
// (171 lines). Translated 1:1. Do not refactor.
// Adaptations: DOM node creation and click listeners go through injectable
// hooks; erased editor/services are dynamic carriers.
// ---------------------------------------------------------------------------

import '../../../../base/common/async.dart' show disposableTimeout;
import '../../../../base/common/lifecycle.dart'
    show Disposable, IDisposable, MutableDisposable;
import '../../../../base/common/strings.dart' show noBreakWhitespace;
import '../../../../base/common/themables.dart' show ThemeIcon;
import '../../../browser/editor_browser.dart' show ContentWidgetPositionPreference;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/position.dart' show IPosition;
import '../../../common/core/range.dart' show Range;
import '../../../common/model.dart' show TrackedRangeStickiness;

/// Minimal DOM element carrier used by the port.
class InlineProgressElement {
  InlineProgressElement(this.selector);
  final String selector;
  String role = '';
  String title = '';
  final List<InlineProgressElement> children = <InlineProgressElement>[];
  final Map<String, String> style = <String, String>{};
  final List<String> classNames = <String>[];
  final List<void Function(dynamic)> clickHandlers =
      <void Function(dynamic)>[];
  void append(InlineProgressElement child) => children.add(child);
}

/// Injectable DOM factory — mirrors `dom.$` for the two selectors used here.
InlineProgressElement Function(String selector) inlineProgressCreateElement =
    (String selector) => InlineProgressElement(selector);

/// Injectable click-listener registration.
Object? Function(InlineProgressElement node, void Function(dynamic) handler)
    inlineProgressAddClickListener =
    (InlineProgressElement node, void Function(dynamic) handler) {
  node.clickHandlers.add(handler);
  return null;
};

final ThemeIcon _loadingIcon = ThemeIcon('loading');

/// 1:1: `inlineProgressDecoration`.
final Object inlineProgressDecoration = <String, Object?>{
  'description': 'inline-progress-widget',
  'stickiness': TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
  'showIfCollapsed': true,
  'after': <String, Object?>{
    'content': noBreakWhitespace,
    'inlineClassName': 'inline-editor-progress-decoration',
    'inlineClassNameAffectsLetterSpacing': true,
    'widthInEm': 1,
  },
};

/// 1:1: `class InlineProgressWidget`.
class InlineProgressWidget extends Disposable {
  static const String baseId = 'editor.widget.inlineProgressWidget';

  InlineProgressWidget(
    this.typeId,
    this.editor,
    this.range,
    String title,
    this.delegate,
  ) {
    create(title);
    editor.addContentWidget(this);
    editor.layoutContentWidget(this);
  }

  final String typeId;
  final dynamic editor;
  final Range range;
  final dynamic delegate;
  late final InlineProgressElement domNode;

  void create(String title) {
    domNode = inlineProgressCreateElement('.inline-progress-widget');
    domNode.role = 'button';
    domNode.title = title;
    final InlineProgressElement iconElement =
        inlineProgressCreateElement('span.icon');
    domNode.append(iconElement);
    iconElement.classNames.addAll(ThemeIcon.asClassNameArray(_loadingIcon));
    iconElement.classNames.add('codicon-modifier-spin');

    void updateSize() {
      final int lineHeight = editor.getOption(EditorOption.lineHeight) as int;
      domNode.style['height'] = '${lineHeight}px';
      domNode.style['width'] = '${(0.8 * lineHeight).ceil()}px';
    }
    updateSize();

    register(editor.onDidChangeConfiguration((dynamic c) {
      if (c.hasChanged(EditorOption.fontSize) ||
          c.hasChanged(EditorOption.lineHeight)) {
        updateSize();
      }
    }));
    final Object? clickListener = inlineProgressAddClickListener(domNode, (dynamic e) {
      delegate.cancel();
    });
    if (clickListener is IDisposable) register(clickListener);
  }

  String getId() => '$baseId.$typeId';

  InlineProgressElement getDomNode() => domNode;

  Object getPosition() => <String, Object?>{
        'position': <String, Object?>{
          'lineNumber': range.startLineNumber,
          'column': range.startColumn,
        },
        'preference': <int>[ContentWidgetPositionPreference.EXACT],
      };

  @override
  void dispose() {
    super.dispose();
    editor.removeContentWidget(this);
  }
}

/// 1:1: `class InlineProgressManager`.
class InlineProgressManager extends Disposable {
  InlineProgressManager(this.id, this._editor, this._instantiationService) {
    _currentDecorations = _editor.createDecorationsCollection();
  }

  static const int _showDelay = 500;
  final String id;
  final dynamic _editor;
  final dynamic _instantiationService;
  final MutableDisposable<IDisposable> _showPromise =
      MutableDisposable<IDisposable>();
  late final dynamic _currentDecorations;
  final MutableDisposable<InlineProgressWidget> _currentWidget =
      MutableDisposable<InlineProgressWidget>();
  int _operationIdPool = 0;
  int? _currentOperation;

  @override
  void dispose() {
    super.dispose();
    _currentDecorations.clear();
  }

  /// 1:1: `showWhile(position, title, promise, delegate, delayOverride?)`.
  Future<R> showWhile<R>(
    IPosition position,
    String title,
    Future<R> promise,
    dynamic delegate, [
    int? delayOverride,
  ]) async {
    final int operationId = _operationIdPool++;
    _currentOperation = operationId;
    clear();

    _showPromise.value = disposableTimeout(() {
      final Range range = Range.fromPositions(position);
      final List<Object?> decorationIds =
          (_currentDecorations.set(<Object?>[
        <String, Object?>{'range': range, 'options': inlineProgressDecoration},
      ]) as List<Object?>);
      if (decorationIds.isNotEmpty) {
        _currentWidget.value = _instantiationService.createInstance(
          InlineProgressWidget,
          id,
          _editor,
          range,
          title,
          delegate,
        ) as InlineProgressWidget;
      }
    }, delayOverride ?? _showDelay);

    try {
      return await promise;
    } finally {
      if (_currentOperation == operationId) {
        clear();
        _currentOperation = null;
      }
    }
  }

  void clear() {
    _showPromise.clear();
    _currentDecorations.clear();
    _currentWidget.clear();
  }
}
