// 1:1 replay of editor/contrib/unicode_highlighter/browser/bannerController.ts.
// Truth: tool/ts2dart/_batch618_truth.cjs -> batch618_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/contrib/unicode_highlighter/browser/banner_controller.dart'
    show
      BannerController,
      BannerControllerEnvironment,
      IBannerActionBar,
      IBannerElement, IBannerItem;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch618_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Element implements IBannerElement {
  _Element(this.id, this.events);
  @override
  final String id;
  final List<Object?> events;
  @override
  final Map<String, Object?> attributes = <String, Object?>{};
  @override
  int tabIndex = 0;
  @override
  String innerText = '';
  @override
  void setAttribute(String key, Object value) {
    attributes[key] = value;
    events.add(<Object?>['attr', id, key, value]);
  }

  @override
  IBannerElement appendChild(IBannerElement child) {
    events.add(<Object?>['append', id, child.id]);
    return child;
  }

  @override
  void clear() => events.add(<Object?>['clearNode', id]);
}

class _ActionBar implements IBannerActionBar {
  _ActionBar(this.events, this.container);
  final List<Object?> events;
  final IBannerElement container;
  @override
  void push(Object action, [Map<String, Object?> options = const <String, Object?>{}]) {
    events.add(<Object?>['push', (action as Map<String, Object?>)['id']]);
  }

  @override
  void setFocusable(bool value) => events.add(<Object?>['focusable', value]);
}

class _Editor {
  _Editor(this.events);
  final List<Object?> events;
  void setBanner(Object? el, int height) => events.add(<Object?>[
        'setBanner',
        el == null ? null : (el as IBannerElement).id,
        height,
      ]);
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('banner controller matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    int nodeId = 0;
    IBannerElement mk(String selector) {
      final _Element el = _Element('$selector#${nodeId++}', events);
      events.add(<Object?>['create', el.id]);
      return el;
    }

    final BannerControllerEnvironment env = BannerControllerEnvironment(
      createElement: mk,
      append: (IBannerElement parent, IBannerElement child) =>
          parent.appendChild(child),
      clearNode: (IBannerElement node) => (node as _Element).clear(),
      createActionBar: (IBannerElement container) {
        events.add(<Object?>['actionBar', container.id]);
        return _ActionBar(events, container);
      },
      createAction: (String id, String title, String className, bool enabled,
              void Function() cb) =>
          <String, Object?>{'id': id, 'title': title, 'className': className},
      createLink: (IBannerElement container, Map<String, Object?> desc) {
        events.add(<Object?>['link', '', null]);
      },
      renderMarkdown: (Object message) => mk('md'),
      iconSelector: (Object icon) => '.codicon-$icon',
      iconClassName: (Object icon) => 'codicon-$icon',
      closeIcon: 'close',
    );
    final Object editor = _Editor(events);
    final BannerController controller = BannerController(editor, env);
    expect(events, expected['ctor']);

    events.clear();
    controller.show(IBannerItem(
      id: 'b',
      icon: '.codicon-info',
      message: 'hello',
      ariaLabel: 'label',
      actions: <Map<String, Object?>>[<String, Object?>{'id': 'a1'}],
      onClose: () => events.add('onClose'),
    ));
    expect(events, expected['show']);

    events.clear();
    controller.hide();
    expect(events, expected['hide']);
  });
}
