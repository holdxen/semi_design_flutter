// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/placeholder_text/browser/placeholderTextContribution.ts
// (85 lines). Translated 1:1. Do not refactor.
//
// Adaptations: DOM/observable/code-editor layers are injectable narrow carriers
// so the derived view can be replayed headlessly.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart' show Disposable;
import '../../../common/config/editor_options.dart' show EditorOption;

/// 1:1: observable read surface.
abstract class IObservableValue<T> {
  T read();
}

/// 1:1: `observableCodeEditor` subset.
abstract class IObservableCodeEditor {
  IObservableValue<Object?> getOption(Object id);
  IObservableValue<bool> get valueIsEmpty;
  IObservableValue<Map<String, Object?>> get layoutInfo;
  void createOverlayWidget(Map<String, Object?> options);
}

/// 1:1: DOM element subset used here.
abstract class IPlaceholderElement {
  Map<String, Object?> get style;
  set innerText(String value);
  String get innerText;
}

/// 1:1: environment for DOM/observable creation.
class PlaceholderTextContributionEnvironment {
  PlaceholderTextContributionEnvironment({
    required this.createElement,
    required this.observableCodeEditor,
  });
  final IPlaceholderElement Function(String selector) createElement;
  final IObservableCodeEditor Function(Object editor) observableCodeEditor;
}

/// 1:1: `PlaceholderTextContribution`.
class PlaceholderTextContribution extends Disposable {
  PlaceholderTextContribution(this._editor, this._env) {
    _editorObs = _env.observableCodeEditor(_editor);
    _placeholderText = _editorObs.getOption(EditorOption.placeholder);

    // `_state` / `_shouldViewBeAlive` / `_view` derived chain, evaluated once
    // for the initial state (`recomputeInitiallyAndOnChange`).
    final Object? p = _placeholderText.read();
    if (p == null || p.toString().isEmpty) return;
    if (!_editorObs.valueIsEmpty.read()) return;

    final IPlaceholderElement element =
        _env.createElement('div.editorPlaceholder');
    element.style['display'] = 'block';
    element.innerText = p.toString();

    final Map<String, Object?> info = _editorObs.layoutInfo.read();
    element.style['left'] = '${info['contentLeft']}px';
    element.style['width'] =
        '${(info['contentWidth'] as num) - (info['verticalScrollbarWidth'] as num)}px';
    element.style['top'] =
        '${(_editor as dynamic).getTopForLineNumber(0)}px';
    element.style['fontFamily'] =
        _editorObs.getOption(EditorOption.fontFamily).read();
    element.style['fontSize'] =
        '${_editorObs.getOption(EditorOption.fontSize).read()}px';
    element.style['lineHeight'] =
        '${_editorObs.getOption(EditorOption.lineHeight).read()}px';

    _editorObs.createOverlayWidget(<String, Object?>{
      'allowEditorOverflow': false,
      'minContentWidthInPx': 0,
      'position': null,
      'domNode': element,
    });
  }

  static const String ID = 'editor.contrib.placeholderText';

  final Object _editor;
  final PlaceholderTextContributionEnvironment _env;
  late final IObservableCodeEditor _editorObs;
  late final IObservableValue<Object?> _placeholderText;

  static PlaceholderTextContribution get(Object editor) =>
      (editor as dynamic).getContribution(ID) as PlaceholderTextContribution;
}
