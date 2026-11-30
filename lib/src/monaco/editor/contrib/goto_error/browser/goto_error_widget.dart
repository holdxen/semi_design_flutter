// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/goto_error/browser/gotoErrorWidget.ts
// @bfbf12b (413 lines). Translated 1:1. Do not refactor.
//
// Adaptations:
//   - DOM / ScrollableElement / services / colors are headless local carriers
//     so the widget can be exercised outside a browser.
//   - `ICodeEditor` / `ITextModel` / `IMarker` / `IRelatedInformation` are
//     local structural classes; the injected hooks let tests stub icons and
//     color formatting.
// ---------------------------------------------------------------------------

import 'dart:math' as math;

import '../../../../base/common/strings.dart' show splitLines;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show IRange, Range;
import '../../../../platform/markers/common/markers.dart' show MarkerSeverity;

// ---------------------------------------------------------------------------
// Theming (1:1 with the bottom of the source file).
// ---------------------------------------------------------------------------

const String editorMarkerNavigationError = 'editorMarkerNavigationError.background';
const String editorMarkerNavigationErrorHeader =
    'editorMarkerNavigationError.headerBackground';
const String editorMarkerNavigationWarning =
    'editorMarkerNavigationWarning.background';
const String editorMarkerNavigationWarningHeader =
    'editorMarkerNavigationWarning.headerBackground';
const String editorMarkerNavigationInfo = 'editorMarkerNavigationInfo.background';
const String editorMarkerNavigationInfoHeader =
    'editorMarkerNavigationInfo.headerBackground';
const String editorMarkerNavigationBackground = 'editorMarkerNavigation.background';

const List<String> gotoErrorRegisteredColorIds = <String>[
  editorMarkerNavigationError,
  editorMarkerNavigationErrorHeader,
  editorMarkerNavigationWarning,
  editorMarkerNavigationWarningHeader,
  editorMarkerNavigationInfo,
  editorMarkerNavigationInfoHeader,
  editorMarkerNavigationBackground,
];

/// 1:1: `Color.toString()` as seen through the style calls.
String Function(Object? color) gotoErrorColorToString =
    (Object? color) => color?.toString() ?? '';

/// 1:1: `SeverityIcon.className(MarkerSeverity.toSeverity(severity))`.
String Function(int markerSeverity) gotoErrorSeverityIconClassName =
    (int markerSeverity) =>
        'icon-severity${MarkerSeverity.toSeverity(markerSeverity) ?? 0}';

/// 1:1: `aria.status(text)`.
final List<String> gotoErrorAriaStatus = <String>[];

void _ariaStatus(String text) => gotoErrorAriaStatus.add(text);

// ---------------------------------------------------------------------------
// Headless DOM carrier.
// ---------------------------------------------------------------------------

class GotoErrorClassList {
  GotoErrorClassList(this._owner);

  final GotoErrorElement _owner;

  void add(String value) {
    if (!_owner.classes.contains(value)) _owner.classes.add(value);
  }

  void remove(String value) => _owner.classes.remove(value);
  bool contains(String value) => _owner.classes.contains(value);
}

class GotoErrorElement {
  GotoErrorElement(this.tag);

  final String tag;
  String className = '';
  final List<String> classes = <String>[];
  final Map<String, String> style = <String, String>{};
  final Map<String, String> attrs = <String, String>{};
  final List<GotoErrorElement> children = <GotoErrorElement>[];
  String innerText = '';
  String title = '';
  int tabIndex = 0;
  bool focused = false;

  late final GotoErrorClassList classList = GotoErrorClassList(this);

  void focus() => focused = true;

  void setAttribute(String key, Object value) => attrs[key] = '$value';

  GotoErrorElement appendChild(GotoErrorElement child) {
    children.add(child);
    return child;
  }

  void clear() => children.clear();

  /// Snapshot used by the truth replay (matches the TS harness DOM probe).
  Map<String, Object?> probe() {
    final Map<String, Object?> result = <String, Object?>{
      'text': innerText,
      'classes': classes.toList(),
      'tag': tag,
    };
    if (attrs['href'] != null) result['href'] = attrs['href'];
    return result;
  }
}

GotoErrorElement _domDollar(String spec) {
  final String tag = spec.split('.').first.isEmpty ? 'div' : spec.split('.').first;
  return GotoErrorElement(tag)..className = spec;
}

/// 1:1: `ScrollableElement` surface used by `MessageWidget`.
class GotoErrorScrollable {
  GotoErrorScrollable(this._domNode);

  final GotoErrorElement _domNode;
  Map<String, Object?>? dimensions;

  GotoErrorElement getDomNode() => _domNode;
  void setScrollDimensions(Map<String, Object?> value) => dimensions = value;
  void dispose() {}
}

// ---------------------------------------------------------------------------
// Structural contracts.
// ---------------------------------------------------------------------------

class GotoErrorRelatedInformation {
  GotoErrorRelatedInformation({
    required this.resource,
    required this.startLineNumber,
    required this.startColumn,
    required this.message,
  });

  final Object resource;
  final int startLineNumber;
  final int startColumn;
  final String message;
}

/// 1:1: `IMarker` fields plus `IRange` so `Range.lift` can be reused.
class GotoErrorMarker implements IRange {
  GotoErrorMarker({
    required this.severity,
    required this.message,
    this.source,
    this.code,
    this.relatedInformation = const <GotoErrorRelatedInformation>[],
    required this.startLineNumber,
    required this.startColumn,
    required this.endLineNumber,
    required this.endColumn,
  });

  final int severity;
  final String message;
  final String? source;
  final Object? code;
  final List<GotoErrorRelatedInformation> relatedInformation;

  @override
  final int startLineNumber;
  @override
  final int startColumn;
  @override
  final int endLineNumber;
  @override
  final int endColumn;
}

abstract class GotoErrorModel {
  int getLineCount();
  String getLineContent(int lineNumber);
  Object? get uri;
}

abstract class GotoErrorEditor {
  void applyFontInfo(Object element);
  Object? getOption(String key);
  GotoErrorModel? getModel();
  Position? getPosition();
  void revealPositionInCenterIfOutsideViewport(Position position, int scrollType);
  void focus();
}

abstract class GotoErrorLabelService {
  String getUriBasenameLabel(Object resource);
  String getUriLabel(Object resource);
}

abstract class GotoErrorTheme {
  Object? getColor(String id);
}

abstract class GotoErrorThemeService {
  GotoErrorTheme getColorTheme();
  Object onDidColorThemeChange(void Function(GotoErrorTheme theme) listener);
}

String _basename(Object resource) => '$resource'.split(RegExp(r'[\\/]')).last;

String _codeValue(Object code) => code is Map
    ? '${code['value'] ?? ''}'
    : '${(code as dynamic).value}';

Object? _readCodeTarget(Object code) => code is Map
    ? code['target']
    : (code as dynamic).target;

String _localize(String key, String message, [List<Object?> args = const <Object?>[]]) {
  String result = message;
  for (int i = 0; i < args.length; i++) {
    result = result.replaceAll('{$i}', '${args[i]}');
  }
  return result;
}

List<Object?> _flatActionBarActions(Object? menu) {
  if (menu is! List) return <Object?>[];
  final List<Object?> result = <Object?>[];
  for (final Object? group in menu) {
    if (group is List) {
      result.addAll(group);
    } else if (group != null) {
      result.add(group);
    }
  }
  return result;
}

// ---------------------------------------------------------------------------
// 1:1: `class MessageWidget`.
// ---------------------------------------------------------------------------

class MessageWidget {
  MessageWidget(
    this._parent,
    this._editor,
    this._onRelatedInformation,
    this._openerService,
    this._labelService,
  ) {
    _domNode = GotoErrorElement('div')..className = 'descriptioncontainer';

    _messageBlock = GotoErrorElement('div');
    _messageBlock.classList.add('message');
    _messageBlock.setAttribute('aria-live', 'assertive');
    _messageBlock.setAttribute('role', 'alert');
    _domNode.appendChild(_messageBlock);

    _relatedBlock = GotoErrorElement('div');
    _domNode.appendChild(_relatedBlock);

    _scrollable = GotoErrorScrollable(_domNode);
    _parent.appendChild(_scrollable.getDomNode());
  }

  int _lines = 0;
  int _longestLineLength = 0;

  final GotoErrorElement _parent;
  final GotoErrorEditor _editor;
  final void Function(GotoErrorRelatedInformation) _onRelatedInformation;
  final dynamic _openerService;
  final GotoErrorLabelService _labelService;
  final Map<GotoErrorElement, GotoErrorRelatedInformation> _relatedDiagnostics =
      <GotoErrorElement, GotoErrorRelatedInformation>{};

  late final GotoErrorElement _domNode;
  late final GotoErrorElement _messageBlock;
  late final GotoErrorElement _relatedBlock;
  late final GotoErrorScrollable _scrollable;
  GotoErrorElement? _codeLink;
  Object? _codeTarget;

  void dispose() {
    _scrollable.dispose();
  }

  /// 1:1: the related-block click listener.
  void onRelatedClick(GotoErrorElement target) {
    final GotoErrorRelatedInformation? related = _relatedDiagnostics[target];
    if (related != null) _onRelatedInformation(related);
  }

  /// 1:1: the code-link click listener.
  void onCodeLinkClick() {
    if (_codeTarget != null) _openerService.open(_codeTarget);
  }

  /// 1:1: `update(marker)`.
  void update(GotoErrorMarker marker) {
    final String? source = marker.source;
    final Object? code = marker.code;
    int sourceAndCodeLength = (source?.length ?? 0) + '()'.length;
    if (code != null) {
      if (code is String) {
        sourceAndCodeLength += code.length;
      } else {
        sourceAndCodeLength += _codeValue(code).length;
      }
    }

    final List<String> lines = splitLines(marker.message);
    _lines = lines.length;
    _longestLineLength = 0;
    for (final String line in lines) {
      _longestLineLength = math.max(
        line.length + sourceAndCodeLength,
        _longestLineLength,
      );
    }

    _messageBlock.clear();
    final String ariaLabel = getAriaLabel(marker);
    _messageBlock.setAttribute('aria-label', ariaLabel);
    _ariaStatus(ariaLabel);
    _editor.applyFontInfo(_messageBlock);

    GotoErrorElement lastLineElement = _messageBlock;
    for (final String line in lines) {
      lastLineElement = GotoErrorElement('div')..innerText = line;
      if (line.isEmpty) {
        lastLineElement.style['height'] = _messageBlock.style['lineHeight'] ?? '';
      }
      _messageBlock.appendChild(lastLineElement);
    }

    if (source != null || code != null) {
      final GotoErrorElement detailsElement = GotoErrorElement('span')
        ..classList.add('details');
      lastLineElement.appendChild(detailsElement);
      if (source != null) {
        final GotoErrorElement sourceElement = GotoErrorElement('span')
          ..innerText = source;
        sourceElement.classList.add('source');
        detailsElement.appendChild(sourceElement);
      }
      if (code != null) {
        if (code is String) {
          final GotoErrorElement codeElement = GotoErrorElement('span')
            ..innerText = '($code)';
          codeElement.classList.add('code');
          detailsElement.appendChild(codeElement);
        } else {
          _codeLink = _domDollar('a.code-link');
          _codeTarget = _readCodeTarget(code);
          _codeLink!.setAttribute('href', '$_codeTarget');
          final GotoErrorElement codeElement =
              _codeLink!.appendChild(GotoErrorElement('span'));
          codeElement.innerText = _codeValue(code);
          detailsElement.appendChild(_codeLink!);
        }
      }
    }

    _relatedBlock.clear();
    _editor.applyFontInfo(_relatedBlock);
    if (marker.relatedInformation.isNotEmpty) {
      final GotoErrorElement relatedInformationNode =
          _relatedBlock.appendChild(GotoErrorElement('div'));
      final int lineHeight = (_editor.getOption('lineHeight') as int?) ?? 0;
      relatedInformationNode.style['paddingTop'] =
          '${(lineHeight * 0.66).floor()}px';
      _lines += 1;

      for (final GotoErrorRelatedInformation related
          in marker.relatedInformation) {
        final GotoErrorElement container = GotoErrorElement('div');

        final GotoErrorElement relatedResource = GotoErrorElement('a')
          ..classList.add('filename')
          ..innerText =
              '${_labelService.getUriBasenameLabel(related.resource)}'
              '(${related.startLineNumber}, ${related.startColumn}): '
          ..title = _labelService.getUriLabel(related.resource);
        _relatedDiagnostics[relatedResource] = related;

        final GotoErrorElement relatedMessage = GotoErrorElement('span')
          ..innerText = related.message;

        container.appendChild(relatedResource);
        container.appendChild(relatedMessage);
        _lines += 1;
        relatedInformationNode.appendChild(container);
      }
    }

    final Object? fontInfo = _editor.getOption('fontInfo');
    final int typicalWidth =
        ((fontInfo as dynamic).typicalFullwidthCharacterWidth as int?) ?? 0;
    final int fontLineHeight = ((fontInfo as dynamic).lineHeight as int?) ?? 0;
    _scrollable.setScrollDimensions(<String, Object?>{
      'scrollWidth': (typicalWidth * _longestLineLength * 0.75).ceil(),
      'scrollHeight': fontLineHeight * _lines,
    });
  }

  /// 1:1: `layout(height, width)`.
  void layout(int height, int width) {
    _scrollable.getDomNode().style['height'] = '${height}px';
    _scrollable.getDomNode().style['width'] = '${width}px';
    _scrollable.setScrollDimensions(<String, Object?>{
      'width': width,
      'height': height,
    });
  }

  /// 1:1: `getHeightInLines()`.
  int getHeightInLines() => math.min(17, _lines);

  /// 1:1: `getAriaLabel(marker)`.
  String getAriaLabel(GotoErrorMarker marker) {
    String severityLabel = '';
    switch (marker.severity) {
      case MarkerSeverity.Error:
        severityLabel = _localize('Error', 'Error');
        break;
      case MarkerSeverity.Warning:
        severityLabel = _localize('Warning', 'Warning');
        break;
      case MarkerSeverity.Info:
        severityLabel = _localize('Info', 'Info');
        break;
      case MarkerSeverity.Hint:
        severityLabel = _localize('Hint', 'Hint');
        break;
    }

    String ariaLabel = _localize('marker aria', '{0}: {1} at {2}. ', <Object?>[
      severityLabel,
      marker.message,
      '${marker.startLineNumber}:${marker.startColumn}',
    ]);
    final GotoErrorModel? model = _editor.getModel();
    if (model != null &&
        marker.startLineNumber <= model.getLineCount() &&
        marker.startLineNumber >= 1) {
      ariaLabel = '${model.getLineContent(marker.startLineNumber)}, $ariaLabel';
    }
    return ariaLabel;
  }

  /// Truth-replay probe (not part of the TS surface).
  GotoErrorElement? get codeLink => _codeLink;

  /// Truth-replay probe (not part of the TS surface).
  Map<String, Object?> snapshot() {
    final List<Object?> details = _messageBlock.children.isEmpty
        ? <Object?>[]
        : _messageBlock.children.last.children
            .map((GotoErrorElement detail) => <String, Object?>{
                  'text': detail.innerText,
                  'classes': detail.classes.toList(),
                  'tag': detail.tag,
                  'children': detail.children
                      .map((GotoErrorElement child) => child.probe())
                      .toList(),
                })
            .toList();
    final List<Object?> related = _relatedBlock.children
        .map((GotoErrorElement node) => <String, Object?>{
              'padding': node.style['paddingTop'] ?? '',
              'rows': node.children
                  .map((GotoErrorElement row) =>
                      row.children.map((GotoErrorElement c) => c.innerText).toList())
                  .toList(),
            })
        .toList();
    return <String, Object?>{
      'ariaLabel': _messageBlock.attrs['aria-label'] ?? '',
      'ariaStatus': gotoErrorAriaStatus.toList(),
      'lines': _messageBlock.children.map((GotoErrorElement c) => c.innerText).toList(),
      'details': details,
      'related': related,
      'dims': _scrollable.dimensions ?? <String, Object?>{},
      'heightInLines': getHeightInLines(),
    };
  }
}

// ---------------------------------------------------------------------------
// 1:1: `class PeekViewWidget` (minimal surface used by the port).
// ---------------------------------------------------------------------------

class PeekViewWidget {
  PeekViewWidget(this.editor, this._instantiationService) {
    _actionbarWidget = _ActionBarWidget(editor);
  }

  final GotoErrorEditor editor;
  final Object _instantiationService;
  Object get instantiationService => _instantiationService;
  late final _ActionBarWidget _actionbarWidget;
  final List<Map<String, Object?>> styleCalls = <Map<String, Object?>>[];
  final List<List<String>> titles = <List<String>>[];
  final List<List<Object?>> shows = <List<Object?>>[];
  final List<Object?> relayouts = <Object?>[];

  void create() {
    _fillHead(GotoErrorElement('div'));
    _fillTitleIcon(GotoErrorElement('div'));
    _fillBody(GotoErrorElement('div'));
  }

  void _fillHead(GotoErrorElement container) {}
  void _fillTitleIcon(GotoErrorElement container) {}
  void _fillBody(GotoErrorElement container) {}
  // ignore: unused_element
  void _applyTheme(GotoErrorTheme theme) {}
  void _applyStyles() {}
  // ignore: unused_element
  void _onWidth(int width) {}
  void _doLayoutBody(int height, int width) {}
  void _relayout([Object? height]) => relayouts.add(height);

  void style(Map<String, Object?> styles) => styleCalls.add(styles);
  void setTitle(String title, String detail) => titles.add(<String>[title, detail]);
  void showAt(Position position, int height) =>
      shows.add(<Object?>[position.toString(), height]);
  void dispose() {}
}

class _ActionBarWidget {
  _ActionBarWidget(this._editor);

  final GotoErrorEditor _editor;
  final List<Object?> pushed = <Object?>[];
  final List<void Function(Object e)> _willRunListeners =
      <void Function(Object e)>[];

  Object onWillRun(void Function(Object e) listener) {
    _willRunListeners.add(listener);
    return _Disposable();
  }

  void run(Object e) {
    for (final void Function(Object e) listener in _willRunListeners) {
      listener(e);
    }
    _editor.focus();
  }

  void push(List<Object?> actions, {bool label = true, bool icon = true, int index = 0}) {
    pushed.add(actions);
  }
}

class _Disposable {
  void dispose() {}
}

// ---------------------------------------------------------------------------
// 1:1: `export class MarkerNavigationWidget extends PeekViewWidget`.
// ---------------------------------------------------------------------------

class MarkerNavigationWidget extends PeekViewWidget {
  static const String TitleMenu = 'gotoErrorTitleMenu';

  MarkerNavigationWidget(
    GotoErrorEditor editor,
    this._themeService,
    this._openerService,
    this._menuService,
    Object instantiationService,
    this._contextKeyService,
    this._labelService,
  )   : _severity = MarkerSeverity.Warning,
        _backgroundColor = null,
        super(editor, instantiationService) {
    _applyTheme(_themeService.getColorTheme());
    _themeService.onDidColorThemeChange(_applyTheme);
    create();
  }

  final GotoErrorThemeService _themeService;
  final dynamic _openerService;
  final dynamic _menuService;
  final Object _contextKeyService;
  final GotoErrorLabelService _labelService;

  late final GotoErrorElement _parentContainer;
  late final GotoErrorElement _container;
  late final GotoErrorElement _icon;
  late final MessageWidget _message;
  int _severity;
  Object? _backgroundColor;
  int _heightInPixel = 0;

  MessageWidget get messageWidget => _message;
  GotoErrorElement get container => _container;
  GotoErrorElement get icon => _icon;
  int get severity => _severity;

  @override
  void _applyTheme(GotoErrorTheme theme) {
    _backgroundColor = theme.getColor(editorMarkerNavigationBackground);
    String colorId = editorMarkerNavigationError;
    String headerBackground = editorMarkerNavigationErrorHeader;
    if (_severity == MarkerSeverity.Warning) {
      colorId = editorMarkerNavigationWarning;
      headerBackground = editorMarkerNavigationWarningHeader;
    } else if (_severity == MarkerSeverity.Info) {
      colorId = editorMarkerNavigationInfo;
      headerBackground = editorMarkerNavigationInfoHeader;
    }

    final Object? frameColor = theme.getColor(colorId);
    final Object? headerBg = theme.getColor(headerBackground);
    style(<String, Object?>{
      'arrowColor': gotoErrorColorToString(frameColor),
      'frameColor': gotoErrorColorToString(frameColor),
      'headerBackgroundColor': gotoErrorColorToString(headerBg),
      'primaryHeadingColor': gotoErrorColorToString(
          theme.getColor('peekViewTitleForeground')),
      'secondaryHeadingColor': gotoErrorColorToString(
          theme.getColor('peekViewTitleInfoForeground')),
    });
  }

  @override
  void _applyStyles() {
    _parentContainer.style['backgroundColor'] =
        _backgroundColor == null ? '' : gotoErrorColorToString(_backgroundColor);
    super._applyStyles();
  }

  @override
  void dispose() {
    _onDidSelectRelatedInformation.clear();
    super.dispose();
  }

  void focus() => _parentContainer.focus();

  @override
  void _fillHead(GotoErrorElement container) {
    super._fillHead(container);
    final Object? menu = (_menuService as dynamic).getMenuActions(TitleMenu, _contextKeyService);
    final List<Object?> actions = _flatActionBarActions(menu);
    _actionbarWidget.push(actions, icon: true, index: 0);
  }

  @override
  void _fillTitleIcon(GotoErrorElement container) {
    _icon = container.appendChild(GotoErrorElement('div'));
  }

  @override
  void _fillBody(GotoErrorElement container) {
    _parentContainer = container;
    container.classList.add('marker-widget');
    container.tabIndex = 0;
    container.setAttribute('role', 'tooltip');

    _container = GotoErrorElement('div');
    container.appendChild(_container);

    _message = MessageWidget(
      _container,
      editor,
      (GotoErrorRelatedInformation related) =>
          _onDidSelectRelatedInformation.add(related),
      _openerService,
      _labelService,
    );
  }

  final List<GotoErrorRelatedInformation> _onDidSelectRelatedInformation =
      <GotoErrorRelatedInformation>[];

  void show() => throw StateError('call showAtMarker');

  /// 1:1: `showAtMarker(marker, markerIdx, markerCount)`.
  void showAtMarker(GotoErrorMarker marker, int markerIdx, int markerCount) {
    _container.classList.remove('stale');
    _message.update(marker);

    _severity = marker.severity;
    _applyTheme(_themeService.getColorTheme());

    final Range range = Range.lift(marker)!;
    final Position? editorPosition = editor.getPosition();
    final Position position = editorPosition != null &&
            range.containsPosition(editorPosition)
        ? editorPosition
        : range.getStartPosition();
    showAt(position, computeRequiredHeight());

    final GotoErrorModel? model = editor.getModel();
    if (model != null) {
      final String detail = markerCount > 1
          ? _localize('problems', '{0} of {1} problems', <Object?>[markerIdx, markerCount])
          : _localize('change', '{0} of {1} problem', <Object?>[markerIdx, markerCount]);
      setTitle(_basename(model.uri ?? ''), detail);
    }
    _icon.className = 'codicon ${gotoErrorSeverityIconClassName(_severity)}';

    editor.revealPositionInCenterIfOutsideViewport(position, 0);
    editor.focus();
  }

  void updateMarker(GotoErrorMarker marker) {
    _container.classList.remove('stale');
    _message.update(marker);
  }

  void showStale() {
    _container.classList.add('stale');
    _relayout();
  }

  @override
  void _doLayoutBody(int height, int width) {
    super._doLayoutBody(height, width);
    _heightInPixel = height;
    _message.layout(height, width);
    _container.style['height'] = '${height}px';
  }

  @override
  // ignore: unused_element
  void _onWidth(int width) {
    _message.layout(_heightInPixel, width);
  }

  @override
  void _relayout([Object? height]) {
    super._relayout(computeRequiredHeight());
  }

  int computeRequiredHeight() => 3 + _message.getHeightInLines();
}

void registerGotoErrorWidgetColors() {
  // 1:1: module-level `registerColor(...)` calls; the ids are exposed above.
}
