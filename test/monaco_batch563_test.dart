// 1:1 replay of editor/contrib/hover/browser/contentHoverStatusBar.ts.
// Truth: tool/ts2dart/_batch563_truth.cjs -> batch563_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/contrib/hover/browser/contentHoverStatusBar.dart'
    show
        ContentHoverStatusBarEnvironment,
        EditorHoverStatusBar,
        HoverAction,
        HoverActionOptions,
        IStatusBarElement;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch563_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Element implements IStatusBarElement {
  _Element(this.id, this.events);
  final String id;
  final List<Object?> events;
  @override
  IStatusBarElement get classList => this;
  @override
  void setClassName(String className) {}
  @override
  IStatusBarElement appendChild(IStatusBarElement child) {
    events.add('append:$id:${child.id}');
    return child;
  }

  @override
  void remove() => events.add('remove:$id');
}

class _Action implements HoverAction {
  _Action(this.options, this.events);
  final HoverActionOptions options;
  final List<Object?> events;
  @override
  IStatusBarElement get actionContainer => _Element('actionDom', events);
  @override
  String get actionRenderedLabel => options.label;
  @override
  void dispose() {}
}

class _KeybindingService {
  _KeybindingService(this.label);
  final String? label;
  Object? lookupKeybinding(String id) =>
      label == null ? null : _Keybinding(label!);
}

class _Keybinding {
  _Keybinding(this.label);
  final String label;
  String getLabel() => label;
}

ContentHoverStatusBarEnvironment _env(List<Object?> events) =>
    ContentHoverStatusBarEnvironment(
      createElement: (String selector) => _Element(
          selector.replaceFirst('.', ''), events),
      createAction: (IStatusBarElement parent, HoverActionOptions options,
          String? keybindingLabel) {
        events.add('action:${options.label}:${options.iconClass ?? 'undefined'}:${keybindingLabel ?? 'null'}');
        return _Action(options, events);
      },
      setupManagedHover: (Object delegate, IStatusBarElement container,
          String label) {
        events.add('hover:$delegate:${container.id}:$label');
      },
      defaultHoverDelegate: 'delegate:element',
    );

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('EditorHoverStatusBar matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    final EditorHoverStatusBar bar = EditorHoverStatusBar(
        _KeybindingService('Ctrl+.'), const <String, Object>{}, _env(events));
    bar.addAction(HoverActionOptions(
      label: 'Fix',
      iconClass: 'icon',
      commandId: 'cmd',
      run: (Object target) {},
    ));
    expect(events, expected['add']);
    expect(<Object?>[bar.hasContent, bar.actions.length], expected['content']);

    events.clear();
    bar.append(_Element('extra', events));
    expect(events, expected['append']);

    events.clear();
    bar.dispose();
    expect(events, expected['dispose']);

    final List<Object?> noKbEvents = <Object?>[];
    final EditorHoverStatusBar noKb = EditorHoverStatusBar(
        _KeybindingService(null), const <String, Object>{}, _env(noKbEvents));
    noKb.addAction(HoverActionOptions(
      label: 'Fix',
      commandId: 'cmd',
      run: (Object target) {},
    ));
    expect(noKbEvents, expected['noKeybinding']);
  });
}
