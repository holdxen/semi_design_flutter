// 1:1 replay of editor/contrib/hover/browser/contentHoverStatusBar.ts.
// Truth: tool/ts2dart/_batch563_truth.cjs -> batch563_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/lifecycle.dart'
    show IDisposable, toDisposable;
import '../lib/src/monaco/editor/contrib/hover/browser/content_hover_status_bar.dart'
    show
        EditorHoverStatusBar,
        HoverBarAction,
        HoverBarActionOptions,
        HoverBarActionRenderer,
        IHoverDelegateFactoryForHoverBar,
        IHoverServiceForHoverBar,
        IKeybindingServiceForHoverBar,
        IStatusBarKeybinding,
        IStatusBarNode,
        StatusBarDomEnvironment;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch563_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Node implements IStatusBarNode {
  _Node(this.description, this.events);
  @override
  final String description;
  final List<Object?> events;
  @override
  int tabIndex = -1;
  @override
  final List<IStatusBarNode> children = <IStatusBarNode>[];
  @override
  IStatusBarNode appendChild(IStatusBarNode child) {
    events.add('append:$description:${child.description}');
    children.add(child);
    return child;
  }
}

class _Keybinding implements IStatusBarKeybinding {
  _Keybinding(this.label);
  @override
  String getLabel() => label;
  final String label;
}

class _Keybindings implements IKeybindingServiceForHoverBar {
  _Keybindings(this.label);
  final String? label;
  @override
  IStatusBarKeybinding? lookupKeybinding(String commandId) =>
      label == null ? null : _Keybinding(label!);
}

class _HoverService implements IHoverServiceForHoverBar {
  _HoverService(this.events);
  final List<Object?> events;
  @override
  IDisposable setupManagedHover(Object delegate, Object container, Object label) {
    events.add('hover:$delegate:${(container as _Node).description}:$label');
    return toDisposable(() {});
  }
}

class _DelegateFactory implements IHoverDelegateFactoryForHoverBar {
  @override
  Object getDefaultHoverDelegate(String kind) => 'delegate:$kind';
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  (EditorHoverStatusBar, List<Object?>) mk(String? label) {
    final List<Object?> events = <Object?>[];
    final StatusBarDomEnvironment env = StatusBarDomEnvironment(
      createNode: (String description) => _Node(
          description.replaceFirst('.', ''), events),
      append: (IStatusBarNode parent, IStatusBarNode child) =>
          parent.appendChild(child),
    );
    final HoverBarActionRenderer renderer = (
      Object parent,
      HoverBarActionOptions options,
      String? keybindingLabel,
    ) {
      events.add('action:${options.label}:${options.iconClass ?? 'undefined'}:${keybindingLabel ?? 'null'}');
      return HoverBarAction(_Node('actionDom', events), options.label,
          toDisposable(() {}));
    };
    final EditorHoverStatusBar bar = EditorHoverStatusBar(
      _Keybindings(label),
      _HoverService(events),
      _DelegateFactory(),
      renderer,
      env,
    );
    return (bar, events);
  }

  test('EditorHoverStatusBar matches real TS truth', () {
    final (EditorHoverStatusBar bar, List<Object?> events) = mk('Ctrl+.');
    bar.addAction(HoverBarActionOptions(
      label: 'Fix',
      iconClass: 'icon',
      commandId: 'cmd',
      run: (Object target) {},
    ));
    expect(events, expected['add']);
    expect(<Object?>[bar.hasContent, bar.actions.length], expected['content']);

    events.clear();
    bar.append(_Node('extra', events));
    expect(events, expected['append']);

    events.clear();
    bar.dispose();
    expect(events, expected['dispose']);

    final (EditorHoverStatusBar noKb, List<Object?> noKbEvents) = mk(null);
    noKb.addAction(HoverBarActionOptions(
      label: 'Fix',
      commandId: 'cmd',
      run: (Object target) {},
    ));
    expect(noKbEvents, expected['noKeybinding']);
  });
}
