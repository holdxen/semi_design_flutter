// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/find/browser/findOptionsWidget.ts
// (183 lines). Translated 1:1. Do not refactor.
// Adaptations: DOM/toggles/state/editor are injectable hooks and carriers.
// ---------------------------------------------------------------------------

import '../../../../base/browser/ui/widget.dart' show Widget;
import '../../../../base/common/async.dart' show RunOnceScheduler;
import '../../../../base/common/lifecycle.dart' show IDisposable;

/// Minimal DOM carrier.
class FindOptionsElement {
  FindOptionsElement(this.tag);
  final String tag;
  String className = '';
  String display = '';
  String top = '';
  String zIndex = '';
  final Map<String, String> style = <String, String>{};
  final Map<String, String> attributes = <String, String>{};
  final List<String> classNames = <String>[];
  final List<FindOptionsElement> children = <FindOptionsElement>[];
  final Map<String, List<void Function(dynamic)>> listeners =
      <String, List<void Function(dynamic)>>{};
  bool removed = false;
  void setAttribute(String key, String value) => attributes[key] = value;
  void appendChild(FindOptionsElement child) => children.add(child);
  void remove() => removed = true;
}

/// Toggle carrier.
class FindOptionsToggle implements IDisposable {
  FindOptionsToggle(this.kind, this.options);
  final String kind;
  final Map<String, Object?> options;
  bool checked = false;
  final List<void Function()> changeHandlers = <void Function()>[];
  late final FindOptionsElement domNode;
  IDisposable onChange(void Function() handler) {
    changeHandlers.add(handler);
    return _ToggleDisposable(this);
  }
  @override
  void dispose() {}

  void fireChange() {
    for (final void Function() h in changeHandlers) h();
  }
}

/// Injectable DOM factory.
FindOptionsElement Function(String tag) findOptionsCreateElement =
    (String tag) => FindOptionsElement(tag);

/// Injectable toggle factory.
FindOptionsToggle Function(String kind, Map<String, Object?> options)
    findOptionsCreateToggle = (String kind, Map<String, Object?> options) {
  final FindOptionsToggle toggle = FindOptionsToggle(kind, options);
  toggle.domNode = findOptionsCreateElement('div');
  return toggle;
};

/// Injectable listener registration.
void Function(FindOptionsElement node, String type, void Function(dynamic) e)
    findOptionsAddListener =
    (FindOptionsElement node, String type, void Function(dynamic) e) {
  (node.listeners[type] ??= <void Function(dynamic)>[]).add(e);
};

/// Injectable CSS variable resolver.
String Function(String) findOptionsAsCssVariable = (String name) => name;

/// 1:1: `FindOptionsWidget`.
class FindOptionsWidget extends Widget {
  static const String ID = 'editor.contrib.findOptionsWidget';

  FindOptionsWidget(this._editor, this._state, this._keybindingService) {
    _domNode = findOptionsCreateElement('div');
    _domNode.className = 'findOptionsWidget';
    _domNode.style['display'] = 'none';
    _domNode.style['top'] = '10px';
    _domNode.style['zIndex'] = '12';
    _domNode.setAttribute('role', 'presentation');
    _domNode.setAttribute('aria-hidden', 'true');

    final Map<String, Object?> toggleStyles = <String, Object?>{
      'inputActiveOptionBorder':
          findOptionsAsCssVariable('inputActiveOptionBorder'),
      'inputActiveOptionForeground':
          findOptionsAsCssVariable('inputActiveOptionForeground'),
      'inputActiveOptionBackground':
          findOptionsAsCssVariable('inputActiveOptionBackground'),
    };
    final Map<String, Object?> hoverLifecycleOptions = <String, Object?>{
      'groupId': 'find-options-widget',
    };

    caseSensitive = register(_makeToggle('caseSensitive', <String, Object?>{
      'appendTitle': _keybindingLabelFor('case'),
      'isChecked': _state.matchCase as bool,
      'hoverLifecycleOptions': hoverLifecycleOptions,
      ...toggleStyles,
    }));
    _domNode.appendChild(caseSensitive.domNode);
    register(caseSensitive.onChange(() {
      _state.change(<String, Object?>{'matchCase': caseSensitive.checked}, false);
    }));

    wholeWords = register(_makeToggle('wholeWords', <String, Object?>{
      'appendTitle': _keybindingLabelFor('word'),
      'isChecked': _state.wholeWord as bool,
      'hoverLifecycleOptions': hoverLifecycleOptions,
      ...toggleStyles,
    }));
    _domNode.appendChild(wholeWords.domNode);
    register(wholeWords.onChange(() {
      _state.change(<String, Object?>{'wholeWord': wholeWords.checked}, false);
    }));

    regex = register(_makeToggle('regex', <String, Object?>{
      'appendTitle': _keybindingLabelFor('regex'),
      'isChecked': _state.isRegex as bool,
      'hoverLifecycleOptions': hoverLifecycleOptions,
      ...toggleStyles,
    }));
    _domNode.appendChild(regex.domNode);
    register(regex.onChange(() {
      _state.change(<String, Object?>{'isRegex': regex.checked}, false);
    }));

    _editor.addOverlayWidget(this);

    register(_state.onFindReplaceStateChange((Object e) {
      bool somethingChanged = false;
      final Object? Function(String) changed = (String key) =>
          e is Map ? e[key] : (e as dynamic).toString();
      if (changed('isRegex') == true) {
        regex.checked = _state.isRegex as bool;
        somethingChanged = true;
      }
      if (changed('wholeWord') == true) {
        wholeWords.checked = _state.wholeWord as bool;
        somethingChanged = true;
      }
      if (changed('matchCase') == true) {
        caseSensitive.checked = _state.matchCase as bool;
        somethingChanged = true;
      }
      if (!(_state.isRevealed as bool) && somethingChanged) {
        _revealTemporarily();
      }
    }));

    findOptionsAddListener(_domNode, 'mouseleave', (dynamic e) => _onMouseLeave());
    findOptionsAddListener(_domNode, 'mouseover', (dynamic e) => _onMouseOver());
    _hideSoon = register(RunOnceScheduler(() => _hide(), 2000));
  }

  final dynamic _editor;
  final dynamic _state;
  final dynamic _keybindingService;
  late final FindOptionsElement _domNode;
  late final FindOptionsToggle caseSensitive;
  late final FindOptionsToggle wholeWords;
  late final FindOptionsToggle regex;
  late final RunOnceScheduler _hideSoon;

  /// Replay seam for the temporary-reveal timer.
  RunOnceScheduler get hideSoonForReplay => _hideSoon;

  FindOptionsToggle _makeToggle(String kind, Map<String, Object?> options) {
    final FindOptionsToggle t = findOptionsCreateToggle(kind, options);
    t.checked = options['isChecked'] as bool? ?? false;
    return t;
  }

  String _keybindingLabelFor(String actionId) =>
      _keybindingService.appendKeybinding('', actionId) as String;

  @override
  void dispose() {
    _editor.removeOverlayWidget(this);
    super.dispose();
  }

  String getId() => ID;
  FindOptionsElement getDomNode() => _domNode;
  Object getPosition() => <String, Object?>{'preference': 0};

  /// 1:1: `highlightFindOptions()`.
  void highlightFindOptions() => _revealTemporarily();

  void _revealTemporarily() {
    _show();
    _hideSoon.schedule();
  }

  void _onMouseLeave() => _hideSoon.schedule();
  void _onMouseOver() => _hideSoon.cancel();

  bool _isVisible = false;

  void _show() {
    if (_isVisible) return;
    _isVisible = true;
    _domNode.style['display'] = 'block';
  }

  void _hide() {
    if (!_isVisible) return;
    _isVisible = false;
    _domNode.style['display'] = 'none';
  }
}

class _ToggleDisposable implements IDisposable {
  _ToggleDisposable(this.toggle);
  final FindOptionsToggle toggle;
  @override
  void dispose() {}
}
