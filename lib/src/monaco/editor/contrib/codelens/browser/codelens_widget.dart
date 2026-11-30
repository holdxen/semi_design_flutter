// Port of vscode/src/vs/editor/contrib/codelens/browser/codelensWidget.ts @bfbf12b (357 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - `IActiveCodeEditor`, `ITextModel`, `IViewZone*`, `IContentWidget*` and all
//     DOM nodes are dynamic carriers supplied by the host; DOM operations go
//     through the injectable [CodeLensWidgetEnvironment].
//   - Erased TS carriers (`CodeLens`, `Command`, `CodeLensItem`,
//     `IModelDeltaDecoration`, `ModelDecorationOptions`) become plain Dart
//     classes/maps so the state flow can be replayed headlessly.
//   - `truthSnapshot` methods expose internal state for truth replay only.
// ---------------------------------------------------------------------------

import '../../../../base/browser/dom.dart' as dom;
import '../../../../base/browser/ui/icon_label/icon_labels.dart' as icon_labels;
import '../../../../base/common/uint.dart' show Constants;
import '../../../browser/editor_browser.dart' show ContentWidgetPositionPreference;
import '../../../common/core/range.dart' show Range;

/// Injectable environment for the DOM operations of this widget.
class CodeLensWidgetEnvironment {
  CodeLensWidgetEnvironment({
    required this.createElement,
    required this.dollar,
    required this.reset,
    required this.renderLabelWithIcons,
  });

  factory CodeLensWidgetEnvironment.defaultEnvironment() =>
      CodeLensWidgetEnvironment(
        createElement: (String tag) => dom.document.createElement(tag),
        dollar: (String tag, Map<String, Object?>? attrs,
                List<Object?> children) =>
            dom.$(tag, attrs, children.cast<Object>()),
        reset: (Object node, List<Object?> children) =>
            dom.reset(node as dom.DomElement, children.cast<Object>()),
        renderLabelWithIcons: (String title) =>
            icon_labels.renderLabelWithIcons(title).cast<Object?>(),
      );

  /// 1:1: `document.createElement(tag)`.
  final Object Function(String tag) createElement;

  /// 1:1: `dom.$(tag, attrs, ...children)`.
  final Object Function(String tag, Map<String, Object?>? attrs,
      List<Object?> children) dollar;

  /// 1:1: `dom.reset(node, ...children)`.
  final void Function(Object node, List<Object?> children) reset;

  /// 1:1: `renderLabelWithIcons(title)` from iconLabels.ts.
  final List<Object?> Function(String title) renderLabelWithIcons;
}

/// 1:1: module environment (host may inject headless fakes).
CodeLensWidgetEnvironment codeLensWidgetEnvironment =
    CodeLensWidgetEnvironment.defaultEnvironment();

/// 1:1: `export interface IDecorationIdCallback`.
typedef IDecorationIdCallback = void Function(String decorationId);

/// 1:1: erased `IModelDeltaDecoration` carrier used by [CodeLensHelper].
class CodeLensDecoration {
  CodeLensDecoration(this.range, this.options);

  final Range range;
  final Object? options;
}

/// 1:1: `class CodeLensViewZone implements IViewZone`.
class CodeLensViewZone {
  CodeLensViewZone(this.afterLineNumber, this.heightInPx, this._onHeight) {
    suppressMouseDown = true;
    domNode = codeLensWidgetEnvironment.createElement('div');
  }

  @override
  String toString() => 'CodeLensViewZone($afterLineNumber, $heightInPx)';

  late final bool suppressMouseDown;
  late final Object domNode;

  int afterLineNumber;

  /// We want that this view zone, which reserves space for a code lens appears
  /// as close as possible to the next line, so we use a very large value here.
  final int afterColumn = Constants.MAX_SAFE_SMALL_INTEGER;
  num heightInPx;

  num? _lastHeight;
  final void Function() _onHeight;

  /// 1:1: `onComputedHeight(height)`.
  void onComputedHeight(num height) {
    if (_lastHeight == null) {
      _lastHeight = height;
    } else if (_lastHeight != height) {
      _lastHeight = height;
      _onHeight();
    }
  }

  /// Replay aid: TS private `_lastHeight` at the time of a zone operation.
  num? get lastHeightForReplay => _lastHeight;

  /// 1:1: `isVisible()`.
  bool isVisible() {
    return _lastHeight != 0
        && (domNode as dynamic).hasAttribute('monaco-visible-view-zone') as bool;
  }

  Map<String, Object?> truthSnapshot() => <String, Object?>{
        'afterLineNumber': afterLineNumber,
        'afterColumn': afterColumn,
        'heightInPx': heightInPx,
        'suppressMouseDown': suppressMouseDown,
        'domNodeId': _idOf(domNode),
        'domClasses': _classesOf(domNode),
        'domAttrs': _attrsOf(domNode),
        'lastHeight': _lastHeight,
      };
}

/// 1:1: `IPosition` carrier for `widgetPosition.position`.
class CodeLensWidgetPosition {
  const CodeLensWidgetPosition(this.lineNumber, this.column);

  final int lineNumber;
  final int column;
}

/// 1:1: `IContentWidgetPosition` carrier.
class CodeLensWidgetPositionData {
  const CodeLensWidgetPositionData(this.position, this.preference);

  final CodeLensWidgetPosition position;
  final List<int> preference;
}

/// 1:1: `class CodeLensContentWidget implements IContentWidget`.
class CodeLensContentWidget {
  CodeLensContentWidget(dynamic editor, int line) {
    _editor = editor;
    _id = 'codelens.widget-${(_idPool++)}';
    updatePosition(line);
    _domNode = codeLensWidgetEnvironment.createElement('span');
    (_domNode as dynamic).className = 'codelens-decoration';
  }

  static int _idPool = 0;

  /// Replay aid: mirrors the harness reset of the TS static `_idPool`.
  static void resetIdPoolForReplay() => _idPool = 0;

  // Editor.IContentWidget.allowEditorOverflow
  final bool allowEditorOverflow = false;
  final bool suppressMouseDown = true;

  late final String _id;
  late final Object _domNode;
  late final dynamic _editor;
  final Map<String, Object?> _commands = <String, Object?>{};

  CodeLensWidgetPositionData? _widgetPosition;
  bool _isEmpty = true;

  /// 1:1: `withCommands(lenses, animate)`.
  void withCommands(List<Object?> lenses, bool animate) {
    _commands.clear();

    final List<Object?> children = <Object?>[];
    bool hasSymbol = false;
    for (int i = 0; i < lenses.length; i++) {
      final Object? lens = lenses[i];
      if (lens == null) {
        continue;
      }
      hasSymbol = true;
      final dynamic command = (lens as dynamic).command;
      if (command != null) {
        final String title = (command.title as String).trim();
        final List<Object?> rendered =
            codeLensWidgetEnvironment.renderLabelWithIcons(title);
        final Object? commandId = command.id;
        if (commandId is String && commandId.isNotEmpty) {
          final String id = 'c${(_idPool++)}';
          children.add(codeLensWidgetEnvironment.dollar(
            'a',
            <String, Object?>{
              'id': id,
              'title': command.tooltip,
              'role': 'button',
            },
            rendered,
          ));
          _commands[id] = command as Object?;
        } else {
          children.add(codeLensWidgetEnvironment.dollar(
            'span',
            <String, Object?>{'title': command.tooltip},
            rendered,
          ));
        }
        if (i + 1 < lenses.length) {
          children.add(codeLensWidgetEnvironment.dollar(
            'span', null, <Object?>['\u00a0|\u00a0'],
          ));
        }
      }
    }

    if (!hasSymbol) {
      // symbols but no commands
      codeLensWidgetEnvironment.reset(_domNode, <Object?>[
        codeLensWidgetEnvironment.dollar('span', null, <Object?>['no commands']),
      ]);
    } else {
      // symbols and commands
      codeLensWidgetEnvironment.reset(_domNode, children);
      if (_isEmpty && animate) {
        (_domNode as dynamic).classList.add('fadein');
      }
      _isEmpty = false;
    }
  }

  /// 1:1: `getCommand(link)`.
  Object? getCommand(Object link) {
    return (link as dynamic).parentElement == _domNode
        ? _commands[(link as dynamic).id as String]
        : null;
  }

  /// 1:1: `getId()`.
  String getId() => _id;

  /// 1:1: `getDomNode()`.
  Object getDomNode() => _domNode;

  /// 1:1: `updatePosition(line)`.
  void updatePosition(int line) {
    final int column = (_editor.getModel() as dynamic)
        .getLineFirstNonWhitespaceColumn(line) as int;
    _widgetPosition = CodeLensWidgetPositionData(
      CodeLensWidgetPosition(line, column),
      <int>[ContentWidgetPositionPreference.ABOVE],
    );
  }

  /// 1:1: `getPosition()`.
  CodeLensWidgetPositionData? getPosition() => _widgetPosition;

  Map<String, Object?> truthSnapshot() => <String, Object?>{
        'id': _id,
        'allowEditorOverflow': allowEditorOverflow,
        'suppressMouseDown': suppressMouseDown,
        'domNodeId': _idOf(_domNode),
        'classes': _classesOf(_domNode),
        'domChildren': _childrenOf(_domNode).map(_describeDomChild).toList(),
        'position': _widgetPosition == null
            ? null
            : <String, Object?>{
                'lineNumber': _widgetPosition!.position.lineNumber,
                'column': _widgetPosition!.position.column,
                'preference': _widgetPosition!.preference.toList(),
              },
        'isEmpty': _isEmpty,
        'commands': _commands.entries
            .map((MapEntry<String, Object?> e) =>
                <Object?>[e.key, _describeCommand(e.value)])
            .toList(),
      };
}

/// 1:1: `export class CodeLensHelper`.
class CodeLensHelper {
  CodeLensHelper();

  final List<String> _removeDecorations = <String>[];
  final List<CodeLensDecoration> _addDecorations = <CodeLensDecoration>[];
  final List<IDecorationIdCallback> _addDecorationsCallbacks =
      <IDecorationIdCallback>[];

  /// 1:1: `addDecoration(decoration, callback)`.
  void addDecoration(CodeLensDecoration decoration,
      IDecorationIdCallback callback) {
    _addDecorations.add(decoration);
    _addDecorationsCallbacks.add(callback);
  }

  /// 1:1: `removeDecoration(decorationId)`.
  void removeDecoration(String decorationId) {
    _removeDecorations.add(decorationId);
  }

  /// 1:1: `commit(changeAccessor)`.
  void commit(dynamic changeAccessor) {
    final List<dynamic> resultingDecorations =
        (changeAccessor.deltaDecorations(_removeDecorations, _addDecorations)
                as List<dynamic>);
    for (int i = 0, len = resultingDecorations.length; i < len; i++) {
      _addDecorationsCallbacks[i](resultingDecorations[i] as String);
    }
  }

  Map<String, Object?> truthSnapshot() => <String, Object?>{
        'addDecorations': _addDecorations
            .map((CodeLensDecoration d) => _describeRange(d.range))
            .toList(),
        'addCallbackCount': _addDecorationsCallbacks.length,
        'removeDecorations': _removeDecorations.toList(),
      };
}

/// 1:1: module-level `codeLensDecorationOptions`.
///
/// `ModelDecorationOptions.register({ collapseOnReplaceEdit: true,
/// description: 'codelens' })` has no Dart port yet, so the registration is a
/// plain carrier with the same fields (and a tag for replay identity).
final Object codeLensDecorationOptions = <String, Object?>{
  'collapseOnReplaceEdit': true,
  'description': 'codelens',
  'tag': 'ModelDecorationOptions',
};

/// 1:1: erased `CodeLens` carrier (mutable range and command).
class CodeLensSymbol {
  CodeLensSymbol(this.range, [this.command, this.label]);

  Range range;
  Object? command;
  String? label;
}

/// 1:1: erased `CodeLensItem` carrier.
class CodeLensWidgetItem {
  CodeLensWidgetItem(this.symbol, [this.provider]);

  final CodeLensSymbol symbol;
  final Object? provider;
}

/// 1:1: `export class CodeLensWidget`.
class CodeLensWidget {
  CodeLensWidget(
    List<CodeLensWidgetItem> data,
    dynamic editor,
    CodeLensHelper helper,
    dynamic viewZoneChangeAccessor,
    num heightInPx,
    void Function() updateCallback,
  ) {
    _editor = editor;
    _data = data;

    // create combined range, track all ranges with decorations,
    // check if there is already something to render
    _decorationIds = <String?>[];
    Range? range;
    final List<Object?> lenses = <Object?>[];

    for (int i = 0; i < data.length; i++) {
      final CodeLensWidgetItem codeLensData = data[i];
      if (codeLensData.symbol.command != null) {
        lenses.add(codeLensData.symbol);
      }

      helper.addDecoration(
        CodeLensDecoration(codeLensData.symbol.range, codeLensDecorationOptions),
        (String id) => _assignDecorationId(i, id),
      );

      // the range contains all lenses on this line
      if (range == null) {
        range = Range.lift(codeLensData.symbol.range);
      } else {
        range = Range.plusRangeStatic(range, codeLensData.symbol.range);
      }
    }

    _viewZone = CodeLensViewZone(
        range!.startLineNumber - 1, heightInPx, updateCallback);
    _viewZoneId = viewZoneChangeAccessor.addZone(_viewZone) as String;

    if (lenses.isNotEmpty) {
      _createContentWidgetIfNecessary();
      _contentWidget!.withCommands(lenses, false);
    }
  }

  late final dynamic _editor;
  late final CodeLensViewZone _viewZone;
  late final String _viewZoneId;

  CodeLensContentWidget? _contentWidget;
  List<String?> _decorationIds = <String?>[];
  late List<CodeLensWidgetItem> _data;
  bool _isDisposed = false;

  /// Mirrors the JS sparse array written by decoration-id callbacks.
  void _assignDecorationId(int i, String id) {
    while (_decorationIds.length <= i) {
      _decorationIds.add(null);
    }
    _decorationIds[i] = id;
  }

  void _createContentWidgetIfNecessary() {
    if (_contentWidget == null) {
      _contentWidget =
          CodeLensContentWidget(_editor, _viewZone.afterLineNumber + 1);
      _editor.addContentWidget(_contentWidget);
    } else {
      _editor.layoutContentWidget(_contentWidget);
    }
  }

  /// 1:1: `dispose(helper, viewZoneChangeAccessor?)`.
  void dispose(CodeLensHelper helper, [dynamic viewZoneChangeAccessor]) {
    for (final String? id in _decorationIds) {
      if (id != null) helper.removeDecoration(id);
    }
    _decorationIds = <String?>[];
    viewZoneChangeAccessor?.removeZone(_viewZoneId);
    if (_contentWidget != null) {
      _editor.removeContentWidget(_contentWidget);
      _contentWidget = null;
    }
    _isDisposed = true;
  }

  /// 1:1: `isDisposed()`.
  bool isDisposed() => _isDisposed;

  /// 1:1: `isValid()`.
  bool isValid() {
    for (int i = 0; i < _decorationIds.length; i++) {
      final String? id = _decorationIds[i];
      if (id == null) continue;
      final Object? range = _editor.getModel().getDecorationRange(id);
      final Range symbol = _data[i].symbol.range;
      if (range != null
          && Range.isEmptyStatic(symbol) == ((range as dynamic).isEmpty() as bool)) {
        return true;
      }
    }
    return false;
  }

  /// 1:1: `updateCodeLensSymbols(data, helper)`.
  void updateCodeLensSymbols(List<CodeLensWidgetItem> data,
      CodeLensHelper helper) {
    for (final String? id in _decorationIds) {
      if (id != null) helper.removeDecoration(id);
    }
    _decorationIds = <String?>[];
    _data = data;
    for (int i = 0; i < data.length; i++) {
      helper.addDecoration(
        CodeLensDecoration(data[i].symbol.range, codeLensDecorationOptions),
        (String id) => _assignDecorationId(i, id),
      );
    }
  }

  /// 1:1: `updateHeight(height, viewZoneChangeAccessor)`.
  void updateHeight(num height, dynamic viewZoneChangeAccessor) {
    _viewZone.heightInPx = height;
    viewZoneChangeAccessor.layoutZone(_viewZoneId);
    if (_contentWidget != null) {
      _editor.layoutContentWidget(_contentWidget);
    }
  }

  /// 1:1: `computeIfNecessary(model)`.
  List<CodeLensWidgetItem>? computeIfNecessary(dynamic model) {
    if (!_viewZone.isVisible()) {
      return null;
    }

    // Read editor current state
    for (int i = 0; i < _decorationIds.length; i++) {
      final String? id = _decorationIds[i];
      if (id == null) continue;
      final Object? range = model.getDecorationRange(id);
      if (range != null) {
        _data[i].symbol.range = range as Range;
      }
    }
    return _data;
  }

  /// 1:1: `updateCommands(symbols)`.
  void updateCommands(List<Object?> symbols) {
    _createContentWidgetIfNecessary();
    _contentWidget!.withCommands(symbols, true);

    for (int i = 0; i < _data.length; i++) {
      final Object? resolved = symbols[i];
      if (resolved != null) {
        final CodeLensSymbol symbol = _data[i].symbol;
        symbol.command = (resolved as dynamic).command ?? symbol.command;
      }
    }
  }

  /// 1:1: `getCommand(link)`.
  Object? getCommand(Object link) => _contentWidget?.getCommand(link);

  /// 1:1: `getLineNumber()`.
  int getLineNumber() {
    if (_decorationIds.isEmpty) return -1;
    final Object? range = _editor.getModel().getDecorationRange(_decorationIds[0]);
    if (range != null) {
      return (range as dynamic).startLineNumber as int;
    }
    return -1;
  }

  /// 1:1: `update(viewZoneChangeAccessor)`.
  void update(dynamic viewZoneChangeAccessor) {
    if (isValid()) {
      final Object? range =
          _editor.getModel().getDecorationRange(_decorationIds[0]);
      if (range != null) {
        _viewZone.afterLineNumber =
            ((range as dynamic).startLineNumber as int) - 1;
        viewZoneChangeAccessor.layoutZone(_viewZoneId);

        if (_contentWidget != null) {
          _contentWidget!.updatePosition((range as dynamic).startLineNumber as int);
          _editor.layoutContentWidget(_contentWidget);
        }
      }
    }
  }

  /// 1:1: `getItems()`.
  List<CodeLensWidgetItem> getItems() => _data;

  /// Replay aid: the module-private view zone (TS `this._viewZone`).
  CodeLensViewZone get viewZoneForReplay => _viewZone;

  /// Replay aid: the module-private content widget (TS `this._contentWidget`).
  CodeLensContentWidget? get contentWidgetForReplay => _contentWidget;

  /// Replay aid: the `state` payload of the TS truth snapshot.
  Map<String, Object?> truthSnapshot(CodeLensHelper helper) =>
      <String, Object?>{
        'zone': _viewZone.truthSnapshot(),
        'zoneId': _viewZoneId,
        'widget': _contentWidget?.truthSnapshot(),
        'helper': helper.truthSnapshot(),
        'data': _data
            .map((CodeLensWidgetItem d) => _describeData(d))
            .toList(),
        'disposed': _isDisposed,
      };
}

// ---------------------------------------------------------------------------
// Snapshot helpers (mirror the truth harness's normalizers).
// ---------------------------------------------------------------------------

List<Object?>? _describeRange(Range? range) => range == null
    ? null
    : <Object?>[
        range.startLineNumber,
        range.startColumn,
        range.endLineNumber,
        range.endColumn,
      ];

Map<String, Object?> _describeCommand(Object? command) {
  if (command == null) return <String, Object?>{};
  final dynamic c = command;
  return <String, Object?>{
    'id': c.id,
    'title': c.title,
    'tooltip': c.tooltip,
  };
}

Map<String, Object?> _describeData(CodeLensWidgetItem d) =>
    <String, Object?>{
      'range': _describeRange(d.symbol.range),
      'command': d.symbol.command == null
          ? null
          : _describeCommand(d.symbol.command),
      'label': d.symbol.label,
    };

String _idOf(Object? node) => (node as dynamic).id as String;

List<Object?> _classesOf(Object? node) =>
    ((node as dynamic).classList.values as List).cast<Object?>();

List<dynamic> _childrenOf(Object? node) =>
    ((node as dynamic).children as List<dynamic>);

List<List<Object?>> _attrsOf(Object? node) {
  final Map<dynamic, dynamic> attrs =
      ((node as dynamic).attributes as Map<dynamic, dynamic>);
  final List<Object?> keys = attrs.keys.toList()..sort();
  return keys
      .map((Object? k) => <Object?>[k, attrs[k] == null ? 'null' : '${attrs[k]}'])
      .toList();
}

Object? _describeDomChild(Object? child) {
  if (child == null) return null;
  if (child is String) return <Object?>['text', child];
  if (child is Map && child['icon'] != null) {
    return <Object?>['icon', child['icon']];
  }
  try {
    final Object? id = (child as dynamic).id;
    if (id is String) return <Object?>['el', id];
  } catch (_) {
    // not a DOM carrier
  }
  return <Object?>['?', child.toString()];
}
