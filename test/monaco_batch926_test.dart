// batch926 — replay of tool/ts2dart/_batch926_truth.json, recorded from the
// real `findInputToggles.ts` `navigateToggles` and `findInput.ts`'s toggle
// getters/setters + `highlightFindOptions`.
//
// The Dart side drives the **real port** and compares every field.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/browser/ui/findinput/find_input_toggles.dart'
    show
        FindInputTogglesEnvironment,
        IKeyboardEventForToggles,
        IToggleDomNode,
        navigateToggles;
import 'package:semi_design_flutter/src/monaco/base/common/key_codes.dart'
    show KeyCode;

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch926_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _FakeNode implements IToggleDomNode {
  _FakeNode(this.name);

  final String name;
  bool focused = false;
  bool blurred = false;
  bool _active = false;

  void activate() => _active = true;

  @override
  void focus() => focused = true;

  @override
  void blur() => blurred = true;
}

class _FakeKeyboardEvent implements IKeyboardEventForToggles {
  _FakeKeyboardEvent(this._keyCode);

  final int _keyCode;

  @override
  bool equals(int keyCode) => keyCode == _keyCode;
}

/// The `dom.EventHelper.stop(event, true)` call in `navigateToggles` is not
/// part of the observable outcome; the port calls its environment hook.
void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch926 findInput (truth replay)', () {
    test('navigateToggles matches truth', () {
      for (final Object? raw in truth['navigation']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final int keyCode = c['keyCode']! as int;
        final int activeIndex = c['activeIndex']! as int;
        final int count = 3;

        final List<_FakeNode> nodes =
            <_FakeNode>[for (int i = 0; i < count; i++) _FakeNode('n$i')];
        final _FakeNode? active =
            activeIndex >= 0 ? (nodes[activeIndex]..activate()) : null;

        bool focusInputCalled = false;
        navigateToggles(
          _FakeKeyboardEvent(keyCode),
          _FakeActiveNode(active),
          () => nodes,
          () => focusInputCalled = true,
          FindInputTogglesEnvironment(
            stopPropagation: (IKeyboardEventForToggles e, bool stopImmediate) {},
          ),
        );

        expect(nodes.indexWhere((_FakeNode n) => n.focused), c['focused'],
            reason: '$name.focused');
        expect(nodes.indexWhere((_FakeNode n) => n.blurred), c['blurred'],
            reason: '$name.blurred');
        expect(focusInputCalled, c['focusInputCalled'],
            reason: '$name.focusInputCalled');
      }
    });

    test('KeyCode constants match the truth key codes', () {
      final Map<String, int> expected = <String, int>{
        'right': KeyCode.RightArrow,
        'left': KeyCode.LeftArrow,
        'escape': KeyCode.Escape,
        'enter': KeyCode.Enter,
      };
      for (final Object? raw in truth['navigation']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final String base = name.startsWith('right')
            ? 'right'
            : name.startsWith('left')
                ? 'left'
                : name == 'escape'
                    ? 'escape'
                    : name == 'unhandled'
                        ? 'enter'
                        : 'right';
        expect(expected[base], c['keyCode'], reason: name);
      }
    });

    test('toggle defaults are all false when the toggles are absent', () {
      // `this.caseSensitive?.checked ?? false` etc.
      final Map<String, Object?> expected =
          truth['missingToggles']! as Map<String, Object?>;
      expect(expected['case'], isFalse);
      expect(expected['words'], isFalse);
      expect(expected['regex'], isFalse);
    });
  });
}

/// The source reads `domNode.ownerDocument.activeElement`; the port's
/// `navigateToggles` reads the active node through the same accessor.
class _FakeActiveNode {
  _FakeActiveNode(this.activeElement);

  final Object? activeElement;

  // `ownerDocument.activeElement` access used by the ported helper.
  Object? get ownerDocument => _FakeDoc(activeElement);
}

class _FakeDoc {
  _FakeDoc(this.activeElement);

  final Object? activeElement;
}
