// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/editorDom.ts (429 lines).
// Translated 1:1. Do not refactor.
//
// Adaptations: DOM nodes/events and services are carried by `dynamic`;
// [DynamicCssRules] accepts injectable shadow-DOM/style-sheet hooks so the
// CSS rule bookkeeping can be replayed headlessly.
// ---------------------------------------------------------------------------

import 'dart:convert' show jsonEncode;

import '../../base/common/async.dart' show RunOnceScheduler;
import '../../base/common/lifecycle.dart' show DisposableMap, IDisposable;
import '../../base/common/themables.dart' show ThemeColor;
import '../../platform/theme/common/color_registry.dart'
    show asCssVariable;

/// 1:1: `class PageCoordinates`.
class PageCoordinates {
  PageCoordinates(this.x, this.y);

  final num x;
  final num y;

  /// 1:1: `toClientCoordinates(targetWindow)`.
  ClientCoordinates toClientCoordinates(dynamic targetWindow) =>
      ClientCoordinates(x - targetWindow.scrollX, y - targetWindow.scrollY);
}

/// 1:1: `class ClientCoordinates`.
class ClientCoordinates {
  ClientCoordinates(this.clientX, this.clientY);

  final num clientX;
  final num clientY;

  /// 1:1: `toPageCoordinates(targetWindow)`.
  PageCoordinates toPageCoordinates(dynamic targetWindow) =>
      PageCoordinates(clientX + targetWindow.scrollX, clientY + targetWindow.scrollY);
}

/// 1:1: `class EditorPagePosition`.
class EditorPagePosition {
  EditorPagePosition(this.x, this.y, this.width, this.height);

  final num x;
  final num y;
  final num width;
  final num height;
}

/// 1:1: `class CoordinatesRelativeToEditor`.
class CoordinatesRelativeToEditor {
  CoordinatesRelativeToEditor(this.x, this.y);

  final num x;
  final num y;
}

/// 1:1: `createEditorPagePosition(editorViewDomNode)`.
EditorPagePosition createEditorPagePosition(dynamic editorViewDomNode,
    [dynamic Function(dynamic node)? getDomNodePagePosition]) {
  final dynamic pos = (getDomNodePagePosition ?? _domNodePagePosition)(
      editorViewDomNode);
  return EditorPagePosition(
    pos.left as num,
    pos.top as num,
    pos.width as num,
    pos.height as num,
  );
}

/// 1:1: `createCoordinatesRelativeToEditor(...)`.
CoordinatesRelativeToEditor createCoordinatesRelativeToEditor(
  dynamic editorViewDomNode,
  EditorPagePosition editorPagePosition,
  PageCoordinates pos,
) {
  final num scaleX = editorPagePosition.width / editorViewDomNode.offsetWidth;
  final num scaleY = editorPagePosition.height / editorViewDomNode.offsetHeight;
  final num relativeX = (pos.x - editorPagePosition.x) / scaleX;
  final num relativeY = (pos.y - editorPagePosition.y) / scaleY;
  return CoordinatesRelativeToEditor(relativeX, relativeY);
}

/// Default DOM hook — replaced by the headless host in tests.
dynamic Function(dynamic node) _domNodePagePosition = (dynamic node) =>
    node.getBoundingClientRect();

/// 1:1: `interface ClassNameReference`.
abstract class ClassNameReference implements IDisposable {
  String get className;
}

/// 1:1: `interface CssProperties` (erased to a named map in Dart).
typedef CssProperties = Map<String, Object?>;

/// 1:1: `class DynamicCssRules`.
class DynamicCssRules {
  DynamicCssRules(dynamic editor,
      {this.isInShadowDOM = _defaultShadowCheck,
      void Function(String cssText)? onStyleCreated})
      : _editor = editor,
        _onStyleCreated = onStyleCreated {
    _garbageCollectionScheduler = RunOnceScheduler(() => garbageCollect(), 1000);
  }

  static int _idPool = 0;
  final int _instanceId = ++_idPool;
  int _counter = 0;
  final DisposableMap<String, RefCountedCssRule> _rules =
      DisposableMap<String, RefCountedCssRule>();
  late final RunOnceScheduler _garbageCollectionScheduler;
  final dynamic _editor;
  final bool Function(dynamic node) isInShadowDOM;
  final void Function(String cssText)? _onStyleCreated;

  void dispose() {
    _rules.dispose();
    _garbageCollectionScheduler.dispose();
  }

  /// 1:1: `createClassNameRef(options)`.
  ClassNameReference createClassNameRef(CssProperties options) {
    final RefCountedCssRule rule = getOrCreateRule(options);
    rule.increaseRefCount();

    return _ClassNameReference(rule.className, () {
      rule.decreaseRefCount();
      _garbageCollectionScheduler.schedule();
    });
  }

  /// 1:1: `getOrCreateRule(properties)`.
  RefCountedCssRule getOrCreateRule(CssProperties properties) {
    final String key = computeUniqueKey(properties);
    RefCountedCssRule? existingRule = _rules.get(key);
    if (existingRule == null) {
      final int counter = _counter++;
      final dynamic container = _editor.getContainerDomNode();
      existingRule = RefCountedCssRule(
        key,
        'dyn-rule-$_instanceId-$counter',
        isInShadowDOM(container) ? container : null,
        properties,
        onStyleCreated: _onStyleCreated,
      );
      _rules.set(key, existingRule);
    }
    return existingRule;
  }

  /// 1:1: `computeUniqueKey(properties)`.
  String computeUniqueKey(CssProperties properties) => jsonEncode(
        properties.map((String key, Object? value) => MapEntry<String, Object?>(
            key, value is ThemeColor ? <String, Object?>{'id': value.id} : value)));

  /// 1:1: `garbageCollect()`.
  void garbageCollect() {
    for (final RefCountedCssRule rule in _rules.values) {
      if (!rule.hasReferences()) {
        _rules.deleteAndDispose(rule.key);
      }
    }
  }
}

bool _defaultShadowCheck(dynamic node) => false;

/// 1:1: `class RefCountedCssRule`.
class RefCountedCssRule implements IDisposable {
  RefCountedCssRule(this.key, this.className, dynamic containerElement,
      this.properties,
      {void Function(String cssText)? onStyleCreated}) {
    final String cssText = getCssText(className, properties);
    onStyleCreated?.call(cssText);
    _styleText = cssText;
  }

  final String key;
  final String className;
  final CssProperties properties;
  late final String _styleText;
  int _referenceCount = 0;

  String get styleText => _styleText;

  /// 1:1: `getCssText(className, properties)`.
  String getCssText(String className, CssProperties properties) {
    final StringBuffer str = StringBuffer('.$className {');
    for (final MapEntry<String, Object?> entry in properties.entries) {
      final Object? value = entry.value;
      final Object? cssValue;
      if (value is ThemeColor) {
        cssValue = asCssVariable(value.id);
      } else {
        cssValue = value;
      }
      str.write('\n\t${_camelToDashes(entry.key)}: $cssValue;');
    }
    str.write('\n}');
    return str.toString();
  }

  @override
  void dispose() {}

  void increaseRefCount() => _referenceCount++;
  void decreaseRefCount() => _referenceCount--;
  bool hasReferences() => _referenceCount > 0;
}

/// 1:1: `camelToDashes(str)`.
String _camelToDashes(String str) => str
    .replaceFirstMapped(RegExp(r'^[A-Z]'), (Match m) => m.group(0)!.toLowerCase())
    .replaceAllMapped(RegExp(r'[A-Z]'),
        (Match m) => '-${m.group(0)!.toLowerCase()}');

class _ClassNameReference implements ClassNameReference {
  _ClassNameReference(this.className, this._dispose);

  @override
  final String className;
  final void Function() _dispose;

  @override
  void dispose() => _dispose();
}
