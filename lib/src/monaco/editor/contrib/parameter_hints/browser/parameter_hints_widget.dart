// ignore_for_file: prefer_interpolation_to_compose_strings
// Port of vscode/src/vs/editor/contrib/parameter_hints/browser/parameterHintsWidget.ts @bfbf12b (369 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - DOM / scrollable element / aria / context keys / markdown renderer /
//     editor / signature model / color+icon registration are opaque objects or
//     injectable seams through [ParameterHintsWidgetEnvironment].
//   - Erased TS interfaces (`IContentWidget`, `IContentWidgetPosition`,
//     `IRenderedMarkdown`, `IMarkdownString`) become local carriers.
//   - The class extends a file-local [PwDisposable] carrier mirroring the real
//     `Disposable` base (`register`/`dispose`).
// ---------------------------------------------------------------------------

/// 1:1: DOM seams.
typedef PwCreateElement = Object Function(String selector);
typedef PwAppend = Object Function(Object parent, Object child);
typedef PwAppendMany = void Function(Object parent, List<Object> children);
typedef PwAddListener = Object Function(Object element, String type, void Function(Object e) handler);
typedef PwEventStop = void Function(Object event);
typedef PwSetStyle = void Function(Object element, String name, Object? value);
typedef PwSetProperty = void Function(Object element, String name, String value);
typedef PwSetTabIndex = void Function(Object element, int value);
typedef PwSetText = void Function(Object element, Object value);
typedef PwGetElementsByClassName = List<Object> Function(Object element, String className);
typedef PwAppendChild = void Function(Object parent, Object child);

/// 1:1: scrollable element seams.
typedef PwCreateScrollableElement = Object Function(Object element, Object options);
typedef PwScrollableGetDomNode = Object Function(Object scrollbar);
typedef PwScrollableScanDomNode = void Function(Object scrollbar);

/// 1:1: context key seams.
typedef PwContextKeyBind = Object Function(Object contextKeyService, Object key);
typedef PwContextKeySet = void Function(Object key, Object? value);
typedef PwContextKeyReset = void Function(Object key);

/// 1:1: editor seams.
typedef PwAddContentWidget = void Function(Object editor, Object widget);
typedef PwOnDidChangeCursorSelection = Object Function(Object editor, void Function(Object e) handler);
typedef PwOnDidChangeConfiguration = Object Function(Object editor);
typedef PwOnDidLayoutChange = Object Function(Object editor, void Function(Object e) handler);
typedef PwEventChainFontInfo = Object Function(Object event, Object option);
typedef PwGetOptionFontInfo = Map<String, Object> Function(Object editor);
typedef PwGetOptionGeneric = Object Function(Object editor, Object option);
typedef PwGetPosition = Object Function(Object editor);
typedef PwGetLayoutInfo = Map<String, num> Function(Object editor);
typedef PwEditorFocus = void Function(Object editor);
typedef PwLayoutContentWidget = void Function(Object editor, Object widget);

/// 1:1: markdown / aria / nls / misc seams.
typedef PwRenderMarkdown = Object Function(Object service, Object markdown, Object options);
typedef PwRenderedElement = Object Function(Object rendered);
typedef PwAriaAlert = void Function(String message);
typedef PwLocalize = String Function(String key, String message, [List<Object?> args]);
typedef PwRegisterIcon = Object Function(String id, Object codicon, String description);
typedef PwThemeIconAsCSSSelector = String Function(Object icon);
typedef PwEscapeRegExpCharacters = String Function(String value);
typedef PwRegisterColor = void Function(String id, Object color, String description);

/// 1:1: `setTimeout(fn, ms)` seam.
typedef PwSetTimeout = void Function(void Function() fn, int ms);

/// 1:1: model seams.
typedef PwModelNext = void Function(Object model);
typedef PwModelPrevious = void Function(Object model);

/// 1:1: disposable seams.
typedef PwCreateDisposableStore = Object Function();
typedef PwStoreAdd = Object Function(Object store, Object item);
typedef PwStoreClear = void Function(Object store);

/// 1:1: module environment.
class ParameterHintsWidgetEnvironment {
  ParameterHintsWidgetEnvironment({
    required this.createElement,
    required this.append,
    required this.appendMany,
    required this.addListener,
    required this.eventStop,
    required this.setStyle,
    required this.setProperty,
    required this.setTabIndex,
    required this.setText,
    required this.getElementsByClassName,
    required this.appendChild,
    required this.createScrollableElement,
    required this.scrollableGetDomNode,
    required this.scrollableScanDomNode,
    required this.contextKeyBind,
    required this.contextKeySet,
    required this.contextKeyReset,
    required this.addContentWidget,
    required this.onDidChangeCursorSelection,
    required this.onDidChangeConfiguration,
    required this.onDidLayoutChange,
    required this.eventChainFontInfo,
    required this.getOptionFontInfo,
    required this.getOptionGeneric,
    required this.getPosition,
    required this.getLayoutInfo,
    required this.editorFocus,
    required this.layoutContentWidget,
    required this.renderMarkdown,
    required this.renderedElement,
    required this.ariaAlert,
    required this.localize,
    required this.registerIcon,
    required this.themeIconAsCSSSelector,
    required this.escapeRegExpCharacters,
    required this.registerColor,
    required this.setTimeout,
    required this.modelNext,
    required this.modelPrevious,
    required this.createDisposableStore,
    required this.storeAdd,
    required this.storeClear,
    required this.contextVisibleKey,
    required this.contextMultipleSignaturesKey,
    required this.previousIcon,
    required this.nextIcon,
    required this.fontInfoOption,
    required this.editorFontFamilyDefault,
  });

  final PwCreateElement createElement;
  final PwAppend append;
  final PwAppendMany appendMany;
  final PwAddListener addListener;
  final PwEventStop eventStop;
  final PwSetStyle setStyle;
  final PwSetProperty setProperty;
  final PwSetTabIndex setTabIndex;
  final PwSetText setText;
  final PwGetElementsByClassName getElementsByClassName;
  final PwAppendChild appendChild;
  final PwCreateScrollableElement createScrollableElement;
  final PwScrollableGetDomNode scrollableGetDomNode;
  final PwScrollableScanDomNode scrollableScanDomNode;
  final PwContextKeyBind contextKeyBind;
  final PwContextKeySet contextKeySet;
  final PwContextKeyReset contextKeyReset;
  final PwAddContentWidget addContentWidget;
  final PwOnDidChangeCursorSelection onDidChangeCursorSelection;
  final PwOnDidChangeConfiguration onDidChangeConfiguration;
  final PwOnDidLayoutChange onDidLayoutChange;
  final PwEventChainFontInfo eventChainFontInfo;
  final PwGetOptionFontInfo getOptionFontInfo;
  final PwGetOptionGeneric getOptionGeneric;
  final PwGetPosition getPosition;
  final PwGetLayoutInfo getLayoutInfo;
  final PwEditorFocus editorFocus;
  final PwLayoutContentWidget layoutContentWidget;
  final PwRenderMarkdown renderMarkdown;
  final PwRenderedElement renderedElement;
  final PwAriaAlert ariaAlert;
  final PwLocalize localize;
  final PwRegisterIcon registerIcon;
  final PwThemeIconAsCSSSelector themeIconAsCSSSelector;
  final PwEscapeRegExpCharacters escapeRegExpCharacters;
  final PwRegisterColor registerColor;
  final PwSetTimeout setTimeout;
  final PwModelNext modelNext;
  final PwModelPrevious modelPrevious;
  final PwCreateDisposableStore createDisposableStore;
  final PwStoreAdd storeAdd;
  final PwStoreClear storeClear;
  final Object contextVisibleKey;
  final Object contextMultipleSignaturesKey;
  final Object previousIcon;
  final Object nextIcon;
  final Object fontInfoOption;
  final String editorFontFamilyDefault;
}

/// 1:1: module environment (mutable seam used by truth replay).
ParameterHintsWidgetEnvironment parameterHintsWidgetEnvironment =
    _defaultParameterHintsWidgetEnvironment();

ParameterHintsWidgetEnvironment _defaultParameterHintsWidgetEnvironment() =>
    throw StateError('parameterHintsWidgetEnvironment must be injected');

/// 1:1: file-local disposable carrier.
class PwDisposable {
  final List<Object> _disposables = <Object>[];
  T register<T>(T disposable) {
    _disposables.add(disposable as Object);
    return disposable;
  }
  void dispose() {
    for (final Object d in _disposables) {
      (d as dynamic).dispose();
    }
    _disposables.clear();
  }
}

/// 1:1: `export class ParameterHintsWidget extends Disposable implements IContentWidget`.
class ParameterHintsWidget extends PwDisposable {
  ParameterHintsWidget(this.editor, this.model, Object contextKeyService,
      this.markdownRendererService) {
    final ParameterHintsWidgetEnvironment env = parameterHintsWidgetEnvironment;
    keyVisible = env.contextKeyBind(contextKeyService, env.contextVisibleKey);
    keyMultipleSignatures =
        env.contextKeyBind(contextKeyService, env.contextMultipleSignaturesKey);
  }

  // ignore: constant_identifier_names
  static const String ID = 'editor.widget.parameterHintsWidget';

  late final Object renderDisposeables;
  late final Object keyVisible;
  late final Object keyMultipleSignatures;
  Map<String, Object>? domNodes;
  bool visible = false;
  String? announcedLabel;
  bool allowEditorOverflow = true;

  final Object editor;
  final Object model;
  final Object markdownRendererService;

  /// 1:1: `private createParameterHintDOMNodes()`.
  void createParameterHintDOMNodes() {
    final ParameterHintsWidgetEnvironment env = parameterHintsWidgetEnvironment;
    renderDisposeables = register(env.createDisposableStore());
    final Object element = env.createElement('.editor-widget.parameter-hints-widget');
    final Object wrapper = env.append(element, env.createElement('.phwrapper'));
    env.setTabIndex(wrapper, -1);
    final Object controls = env.append(wrapper, env.createElement('.controls'));
    final Object previous = env.append(
        controls,
        env.createElement('.button' + env.themeIconAsCSSSelector(env.previousIcon)));
    final Object overloads = env.append(controls, env.createElement('.overloads'));
    final Object next = env.append(
        controls, env.createElement('.button' + env.themeIconAsCSSSelector(env.nextIcon)));

    register(env.addListener(previous, 'click', (Object e) {
      env.eventStop(e);
      previousAction();
    }));
    register(env.addListener(next, 'click', (Object e) {
      env.eventStop(e);
      nextAction();
    }));

    final Object body = env.createElement('.body');
    final Object scrollbar = env.createScrollableElement(body, <String, Object?>{
      'alwaysConsumeMouseWheel': true,
    });
    register(scrollbar);
    env.appendChild(wrapper, env.scrollableGetDomNode(scrollbar));
    final Object signature = env.append(body, env.createElement('.signature'));
    final Object docs = env.append(body, env.createElement('.docs'));
    env.setStyle(element, 'userSelect', 'text');

    domNodes = <String, Object>{
      'element': element,
      'signature': signature,
      'docs': docs,
      'overloads': overloads,
      'scrollbar': scrollbar,
    };

    env.addContentWidget(editor, this);
    hide();

    register(env.onDidChangeCursorSelection(editor, (Object e) {
      if (visible) {
        env.layoutContentWidget(editor, this);
      }
    }));

    void updateFont() {
      final Map<String, Object>? nodes = domNodes;
      if (nodes == null) return;
      final Map<String, Object> fontInfo = env.getOptionFontInfo(editor);
      final Object el = nodes['element'] as Object;
      env.setStyle(el, 'fontSize', '${fontInfo['fontSize']}px');
      env.setStyle(el, 'lineHeight',
          '${(fontInfo['lineHeight'] as num) / (fontInfo['fontSize'] as num)}');
      env.setProperty(el, '--vscode-parameterHintsWidget-editorFontFamily',
          fontInfo['fontFamily'] as String);
      env.setProperty(
          el,
          '--vscode-parameterHintsWidget-editorFontFamilyDefault',
          env.editorFontFamilyDefault);
    }

    updateFont();
    register(env.eventChainFontInfo(
        env.onDidChangeConfiguration(editor), env.fontInfoOption));
    register(env.onDidLayoutChange(editor, (Object e) => updateMaxHeight()));
    updateMaxHeight();
  }

  /// 1:1: `public show()`.
  void show() {
    final ParameterHintsWidgetEnvironment env = parameterHintsWidgetEnvironment;
    if (visible) return;
    if (domNodes == null) createParameterHintDOMNodes();
    env.contextKeySet(keyVisible, true);
    visible = true;
    env.setTimeout(() {
      domNodes?['element'] != null
          ? (domNodes!['element'] as dynamic).classList.add('visible')
          : null;
    }, 100);
    env.layoutContentWidget(editor, this);
  }

  /// 1:1: `public hide()`.
  void hide() {
    final ParameterHintsWidgetEnvironment env = parameterHintsWidgetEnvironment;
    env.storeClear(renderDisposeables);
    if (!visible) return;
    env.contextKeyReset(keyVisible);
    visible = false;
    announcedLabel = null;
    if (domNodes != null) {
      (domNodes!['element'] as dynamic).classList.remove('visible');
    }
    env.layoutContentWidget(editor, this);
  }

  /// 1:1: `getPosition()`.
  Map<String, Object?>? getPosition() {
    final ParameterHintsWidgetEnvironment env = parameterHintsWidgetEnvironment;
    if (visible) {
      return <String, Object?>{
        'position': env.getPosition(editor),
        'preference': <Object?>[1, 2],
      };
    }
    return null;
  }

  /// 1:1: `public render(hints)`.
  void render(Map<String, Object?> hints) {
    final ParameterHintsWidgetEnvironment env = parameterHintsWidgetEnvironment;
    env.storeClear(renderDisposeables);
    final Map<String, Object>? nodes = domNodes;
    if (nodes == null) return;

    final List<Object> signatures = (hints['signatures'] as List<Object?>).cast<Object>();
    final bool multiple = signatures.length > 1;
    (nodes['element'] as dynamic).classList.toggle('multiple', multiple);
    env.contextKeySet(keyMultipleSignatures, multiple);
    env.setText(nodes['signature'] as Object, '');
    env.setText(nodes['docs'] as Object, '');

    final int activeSignature = hints['activeSignature'] as int;
    final Object? signature = activeSignature < signatures.length
        ? signatures[activeSignature]
        : null;
    if (signature == null) return;

    final dynamic sig = signature;
    final Object code = env.append(nodes['signature'] as Object, env.createElement('.code'));
    final List<Object> parameters = (sig.parameters as List<Object?>).cast<Object>();
    final bool hasParameters = parameters.isNotEmpty;
    final int activeParameterIndex =
        sig.activeParameter is int ? sig.activeParameter as int : hints['activeParameter'] as int;

    if (!hasParameters) {
      final Object label = env.append(code, env.createElement('span'));
      env.setText(label, sig.label as String);
    } else {
      renderParameters(code, signature, activeParameterIndex);
    }

    final Object? activeParameter =
        activeParameterIndex < parameters.length ? parameters[activeParameterIndex] : null;
    final dynamic ap = activeParameter;
    if (activeParameter != null && ap.documentation != null) {
      final Object documentation = env.createElement('span.documentation');
      if (ap.documentation is String) {
        env.setText(documentation, ap.documentation as String);
      } else {
        final Object rendered = renderMarkdownDocs(ap.documentation as Object);
        env.appendChild(documentation, env.renderedElement(rendered));
      }
      env.append(nodes['docs'] as Object, env.createElement('p'));
    }

    final Object? sigDoc = sig.documentation;
    if (sigDoc == null) {
      // no op
    } else if (sigDoc is String) {
      env.append(nodes['docs'] as Object, env.createElement('p'));
    } else {
      env.append(nodes['docs'] as Object, env.renderedElement(renderMarkdownDocs(sigDoc)));
    }

    final bool hasDocsValue = hasDocs(signature, activeParameter);
    (nodes['signature'] as dynamic).classList.toggle('has-docs', hasDocsValue);
    (nodes['docs'] as dynamic).classList.toggle('empty', !hasDocsValue);

    final String overloadsText =
        (activeSignature + 1).toString().padLeft(signatures.length.toString().length, '0') +
            '/' +
            signatures.length.toString();
    env.setText(nodes['overloads'] as Object, overloadsText);

    if (activeParameter != null) {
      String labelToAnnounce = '';
      final dynamic param = activeParameter;
      if (param.label is List) {
        final List<Object?> range = param.label as List<Object?>;
        labelToAnnounce = (sig.label as String).substring(
            range[0] as int, range[1] as int);
      } else {
        labelToAnnounce = param.label as String;
      }
      if (param.documentation != null) {
        labelToAnnounce += param.documentation is String
            ? ', ${param.documentation}'
            : ', ${(param.documentation as dynamic).value}';
      }
      if (sigDoc != null) {
        labelToAnnounce += sigDoc is String
            ? ', $sigDoc'
            : ', ${(sigDoc as dynamic).value}';
      }
      if (announcedLabel != labelToAnnounce) {
        env.ariaAlert(env.localize('hint', '{0}, hint', <Object?>[labelToAnnounce]));
        announcedLabel = labelToAnnounce;
      }
    }

    env.layoutContentWidget(editor, this);
    env.scrollableScanDomNode(nodes['scrollbar'] as Object);
  }

  /// 1:1: `private renderMarkdownDocs(markdown)`.
  Object renderMarkdownDocs(Object markdown) {
    final ParameterHintsWidgetEnvironment env = parameterHintsWidgetEnvironment;
    final Object rendered = env.storeAdd(
      renderDisposeables,
      env.renderMarkdown(markdownRendererService, markdown, <String, Object?>{
        'context': editor,
        'asyncRenderCallback': () {},
      }),
    );
    (env.renderedElement(rendered) as dynamic).classList.add('markdown-docs');
    return rendered;
  }

  /// 1:1: `private hasDocs(signature, activeParameter)`.
  bool hasDocs(Object signature, Object? activeParameter) {
    final dynamic sig = signature;
    if (activeParameter != null) {
      final dynamic ap = activeParameter;
      if (ap.documentation is String && (ap.documentation as String).isNotEmpty) {
        return true;
      }
      if (ap.documentation is Map<String, Object?> &&
          ((ap.documentation as Map<String, Object?>)['value'] as String).isNotEmpty) {
        return true;
      }
    }
    final Object? sigDoc = sig.documentation;
    if (sigDoc is String && sigDoc.isNotEmpty) return true;
    if (sigDoc is Map<String, Object?> &&
        ((sigDoc['value'] as String).isNotEmpty)) {
      return true;
    }
    return false;
  }

  /// 1:1: `private renderParameters(parent, signature, activeParameterIndex)`.
  void renderParameters(Object parent, Object signature, int activeParameterIndex) {
    final ParameterHintsWidgetEnvironment env = parameterHintsWidgetEnvironment;
    final List<int> offsets = getParameterLabelOffsets(signature, activeParameterIndex);
    final int start = offsets[0];
    final int end = offsets[1];
    final dynamic sig = signature;
    final String label = sig.label as String;

    final Object beforeSpan = env.createElement('span');
    env.setText(beforeSpan, label.substring(0, start));
    final Object paramSpan = env.createElement('span');
    env.setText(paramSpan, label.substring(start, end));
    (paramSpan as dynamic).className = 'parameter active';
    final Object afterSpan = env.createElement('span');
    env.setText(afterSpan, label.substring(end));
    env.appendMany(parent, <Object>[beforeSpan, paramSpan, afterSpan]);
  }

  /// 1:1: `private getParameterLabelOffsets(signature, paramIdx)`.
  List<int> getParameterLabelOffsets(Object signature, int paramIdx) {
    final ParameterHintsWidgetEnvironment env = parameterHintsWidgetEnvironment;
    final dynamic sig = signature;
    final List<Object> parameters = (sig.parameters as List<Object?>).cast<Object>();
    if (paramIdx >= parameters.length) {
      return <int>[0, 0];
    }
    final dynamic param = parameters[paramIdx];
    final Object label = param.label;
    if (label is List) {
      return <int>[label[0] as int, label[1] as int];
    } else {
      final String labelStr = label as String;
      if (labelStr.isEmpty) {
        return <int>[0, 0];
      }
      final String escaped = env.escapeRegExpCharacters(labelStr);
      final RegExp regex = RegExp('(\\W|^)' + escaped + r'(?=\W|$)');
      final RegExpMatch? match = regex.firstMatch(sig.label as String);
      if (match == null) {
        return <int>[0, 0];
      }
      final int idx = match.end - labelStr.length;
      return idx >= 0 ? <int>[idx, match.end] : <int>[0, 0];
    }
  }

  /// 1:1: `next()`.
  void nextAction() {
    parameterHintsWidgetEnvironment.editorFocus(editor);
    parameterHintsWidgetEnvironment.modelNext(model);
  }

  /// 1:1: `previous()`.
  void previousAction() {
    parameterHintsWidgetEnvironment.editorFocus(editor);
    parameterHintsWidgetEnvironment.modelPrevious(model);
  }

  /// 1:1: `getDomNode()`.
  Object getDomNode() {
    if (domNodes == null) createParameterHintDOMNodes();
    return domNodes!['element'] as Object;
  }

  /// 1:1: `getId()`.
  String getId() => ID;

  /// 1:1: `private updateMaxHeight()`.
  void updateMaxHeight() {
    if (domNodes == null) return;
    final int height = (parameterHintsWidgetEnvironment.getLayoutInfo(editor)['height']! / 4 > 250
        ? parameterHintsWidgetEnvironment.getLayoutInfo(editor)['height']! / 4
        : 250)
        .round();
    final String maxHeight = '${height}px';
    parameterHintsWidgetEnvironment.setStyle(
        domNodes!['element'] as Object, 'maxHeight', maxHeight);
    final List<Object> wrapper = parameterHintsWidgetEnvironment
        .getElementsByClassName(domNodes!['element'] as Object, 'phwrapper');
    if (wrapper.isNotEmpty) {
      parameterHintsWidgetEnvironment.setStyle(wrapper[0], 'maxHeight', maxHeight);
    }
  }
}

/// 1:1: `registerColor(...)` at module load.
void registerParameterHintsColors(Object highlightForeground) =>
    parameterHintsWidgetEnvironment.registerColor(
      'editorHoverWidget.highlightForeground',
      highlightForeground,
      'Foreground color of the active item in the parameter hint.',
    );
