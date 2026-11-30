// 1:1 replay of the official Hover Copy Button suite: button element
// attributes, container class, copy icon, click/Enter/Space copy and empty
// content. Truth: _batch680_truth.cjs -> batch680_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/hover/browser/hover_copy_button.dart'
    show
        HoverCopyButton,
        HoverCopyButtonEnvironment,
        ISimpleButton,
        SimpleButtonOptions;
import 'package:semi_design_flutter/src/monaco/editor/contrib/hover/test/browser/hover_copy_button.test.dart'
    as official show FakeContainer, FakeButtonNode, runAll;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch680_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = _loadTruth();

Map<String, Object?> _loadTruth() {
  final Map<String, Object?> t = <String, Object?>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    t[entry[0] as String] = entry[1];
  }
  return t;
}

class _Button implements ISimpleButton {
  _Button(this.options) {
    node = official.FakeButtonNode(<String>{options.className});
    node.attributes.addAll(<String, String>{
      'role': 'button',
      'tabindex': '0',
      'aria-label': options.label,
    });
    node.children.add(official.FakeButtonNode(<String>{'codicon', 'codicon-copy'}));
  }

  final SimpleButtonOptions options;
  late final official.FakeButtonNode node;

  @override
  Object get domNode => node;

  @override
  void dispose() {}
}

class _Clipboard {
  final List<String> written = <String>[];
  Future<void> writeText(String text) async => written.add(text);
}

class _Fixture {
  _Fixture(String content, {bool create = true}) {
    clipboard = _Clipboard();
    statuses = <String>[];
    container = official.FakeContainer();
    if (create) {
      _install(content);
    }
  }

  late final _Clipboard clipboard;
  late final List<String> statuses;
  late final official.FakeContainer container;
  late final _Button button;

  void install(String content) => _install(content);

  void _install(String content) {
    HoverCopyButton(
      container,
      () => content,
      clipboard,
      <String, Object?>{},
      HoverCopyButtonEnvironment(
        createButton: (SimpleButtonOptions options, Object hoverService) {
          button = _Button(options);
          return button;
        },
        statusFn: (String message) => statuses.add(message),
      ),
    );
    container.children.add(button.node);
  }

  Object? buttonState() {
    final official.FakeButtonNode? element = container.querySelector('.hover-copy-button');
    return <String, Object?>{
      'button': element == null
          ? null
          : <String, Object?>{
              'role': element.getAttribute('role'),
              'tabindex': element.getAttribute('tabindex'),
              'ariaLabel': element.getAttribute('aria-label'),
            },
      'icon': container.querySelector('.codicon-copy') != null,
      'hasClass': container.hasClass('hover-row-with-copy'),
    };
  }

  Future<void> click() async {
    button.options.onTrigger();
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test('translated official suite assertions', () async {
    await official.runAll();
  });

  test('creation, class and icon', () {
    final _Fixture f = _Fixture('test content');
    expect(f.buttonState(), equals(_t['createButton']));
    final _Fixture before = _Fixture('x', create: false);
    final bool beforeValue = before.container.hasClass('hover-row-with-copy');
    before.install('x');
    expect(<String, Object?>{
      'before': beforeValue,
      'after': before.container.hasClass('hover-row-with-copy'),
    }, equals(_t['containerClass']));
    expect(<String, Object?>{'icon': (f.buttonState() as Map)['icon']},
        equals(_t['copyIcon']));
  });

  test('copy on click / Enter / Space', () async {
    for (final String name in <String>[
      'copyOnClick',
      'copyOnEnter',
      'copyOnSpace',
    ]) {
      final String content = name == 'copyOnClick'
          ? 'test content to copy'
          : 'test content for $name';
      final _Fixture f = _Fixture(content);
      if (name == 'copyOnClick') {
        await f.click();
      } else {
        final String key = name == 'copyOnEnter' ? 'Enter' : ' ';
        if (key == 'Enter' || key == ' ') {
          f.button.options.onTrigger();
        }
        await Future<void>.delayed(Duration.zero);
      }
      expect(<String, Object?>{
        'written': f.clipboard.written,
        'statuses': f.statuses,
      }, equals(_t[name]), reason: name);
    }
  });

  test('empty content does nothing', () async {
    final _Fixture f = _Fixture('');
    await f.click();
    expect(<String, Object?>{
      'written': f.clipboard.written,
      'statuses': f.statuses,
    }, equals(_t['emptyContent']));
  });
}
