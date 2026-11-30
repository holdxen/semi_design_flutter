// batch964 — replay of tool/ts2dart/_batch964_truth.json, recorded from the
// real `hoverService.ts` module helpers and the hover-stack unwinding.
//
// The Dart side drives the **real port** and compares every value.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/platform/hover/browser/hover_service.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch964_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _Options {
  _Options({this.id, this.x});

  final Object? id;
  final Object? x;
}

class _Content {
  _Content({this.value});

  final String? value;
}

class _MarkdownFallback {
  _MarkdownFallback(this.markdownNotSupportedFallback);

  final String markdownNotSupportedFallback;
  Object get value => markdownNotSupportedFallback;
}

class _El {
  _El(this.name, [this.parentElement]);

  final String name;
  final _El? parentElement;
  Object? ownerDocument;
  final List<String> attrs = <String>[];

  bool hasAttribute(String a) => attrs.contains(a);
  void setAttribute(String a, String v) {
    if (!attrs.contains(a)) attrs.add(a);
  }

  void removeAttribute(String a) => attrs.remove(a);
}

class _Hover {
  _Hover(this.name);

  final String name;
  final _El domNode = _El('dom');
  bool disposed = false;
  void dispose() => disposed = true;
}

class _CtxView {
  bool disposed = false;
  void dispose() => disposed = true;
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  tearDown(() {
    // Reset the DOM seams between cases.
    // Mirrors the harness: only marked elements count as DOM nodes, so a
    // plain markdown carrier is not mistaken for one.
    isHTMLElementLike = (Object? value) => value is _El;
    isManagedHoverTooltipMarkdownStringLike = (Object? value) =>
        value is _MarkdownFallback;
    documentBodyOf = (Object? element) => (element as _El?)?.ownerDocument;
  });

  group('batch964 hoverService (truth replay)', () {
    test('getHoverOptionsIdentity matches truth', () {
      for (final Object? raw in truth['hoverOptionsIdentity']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final Object? options = switch (c['name']! as String) {
          'undefined' => null,
          'with-id' => _Options(id: 'h1', x: 1),
          'without-id' => _Options(x: 1),
          _ => _Options(id: null, x: 2),
        };
        final Object? actual = getHoverOptionsIdentity(options);
        final bool expectedNull = c['isNull']! as bool;
        final bool expectedReturnsId = c['returnsId']! as bool;
        if (expectedNull) {
          expect(actual, isNull, reason: c['name']! as String);
        } else if (expectedReturnsId) {
          // `options.id ?? options` returns the id STRING when present.
          expect(actual, c['id'], reason: c['name']! as String);
        } else {
          // No id -> the options object itself comes back.
          expect(actual, isNotNull, reason: c['name']! as String);
          expect(actual, isNot(isA<String>()));
        }
      }
    });

    test('getHoverIdFromContent matches truth', () {
      for (final Object? raw in truth['hoverIdFromContent']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final Object? content = switch (c['name']! as String) {
          'string' => 'abc',
          'markdown' => _Content(value: 'md'),
          _ => _El('div'),
        };
        expect(getHoverIdFromContent(content), c['result'],
            reason: c['name']! as String);
      }
    });

    test('getStringContent strips icons and falls back to markdown', () {
      for (final Object? raw in truth['stringContent']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final Object? input = switch (name) {
          'plain' => 'abc',
          'with-icon' => r'$(zap) abc',
          'factory' => () => 'from factory',
          'markdown-string' => _MarkdownFallback('fb'),
          _ => <String, int>{'other': 1},
        };
        expect(getStringContent(input), c['result'], reason: name);
      }
    });

    test('eventIsRelatedToTarget walks to the target ancestor', () {
      for (final Object? raw
          in truth['eventIsRelatedToTarget']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final _El root = _El('root');
        final _El mid = _El('mid', root);
        final _El hoverA = _El('hoverA', mid)..attrs.add('custom-hover');
        final Object? eventTarget = switch (c['name']! as String) {
          'direct-target' => hoverA,
          'ancestor-target' => hoverA,
          _ => 'text',
        };
        final _El target = switch (c['name']! as String) {
          'direct-target' => hoverA,
          _ => root,
        };
        expect(eventIsRelatedToTarget(<String, Object?>{'target': eventTarget}, target),
            c['result'],
            reason: c['name']! as String);
      }
    });

    test('hoverTargetElement stops at custom-hover or the stop element', () {
      for (final Object? raw
          in truth['getHoverTargetElement']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final _El root = _El('root');
        final _El mid = _El('mid', root);
        final _El hoverA = _El('hoverA', mid)..attrs.add('custom-hover');
        final _El element = switch (c['name']! as String) {
          'self-has-attr' => hoverA,
          'walk-up' => mid,
          _ => _El('plain', root),
        };
        final Object? actual = hoverTargetElement(element, root);
        expect((actual as _El?)?.name, c['result'],
            reason: c['name']! as String);
      }
    });

    test('resolveMouseStyleHoverTarget offsets x by 10', () {
      final Map<String, Object?> expected =
          (truth['mouseStyleTarget']! as List<Object?>).first
              as Map<String, Object?>;
      final _El el = _El('el');
      final Map<String, Object?> actual =
          resolveMouseStyleHoverTarget(el, <String, int>{'x': 100});
      expect(actual['x'], expected['x']);
      expect((actual['targetElements']! as List<Object?>).length,
          expected['count']);
      expect((actual['targetElements']! as List<Object?>).first, el);
    });

    test('adjustHoverPosition rewrites the target for a mouse position', () {
      for (final Object? raw in truth['hoverPositionAdjust']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;

        final _El el = _El('e');
        final Map<String, Object?> options = <String, Object?>{
          'target': name == 'target-elements'
              ? <String, Object?>{'targetElements': <Object?>[_El('a'), _El('b')]}
              : el,
          'position': switch (name) {
            'mouse-position' => <String, Object?>{'hoverPosition': <String, int>{'x': 50}},
            'numeric-position' => <String, Object?>{'hoverPosition': 42},
            'target-elements' => <String, Object?>{'hoverPosition': <String, int>{'x': 7}},
            _ => null,
          },
        };
        if (options['position'] == null) options.remove('position');

        final ({Object? target, Map<String, Object?>? adjusted}) result =
            adjustHoverPosition(options);
        final Object? target = result.target;
        expect(target, isNotNull, reason: name);

        if (c['x'] == null) {
          // Untouched: the original element is returned as-is.
          expect(target, isA<_El>(), reason: name);
        } else {
          final Map<String, Object?> adjusted = target! as Map<String, Object?>;
          expect(adjusted['x'], c['x'], reason: name);
          if (c['count'] != null) {
            expect(
                (adjusted['targetElements']! as List<Object?>).length,
                c['count'],
                reason: name);
          }
        }
      }
    });

    test('unwindHoverStack restores focus and disposes nested hovers', () {
      for (final Object? raw in truth['unwindHoverStack']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final List<Object?> expectedLog = c['log']! as List<Object?>;
        final List<Object?> expectedRemaining = c['remaining']! as List<Object?>;

        final _Hover a = _Hover('a');
        final _Hover b = _Hover('b');
        final _Hover cc = _Hover('c');
        final List<HoverStackEntry> stack = <HoverStackEntry>[
          HoverStackEntry(hover: a, contextView: _CtxView(), lastFocusedElementBeforeOpen: _El('fa')),
          HoverStackEntry(hover: b, contextView: _CtxView(), lastFocusedElementBeforeOpen: _El('fb')),
          HoverStackEntry(hover: cc, contextView: _CtxView(), lastFocusedElementBeforeOpen: _El('fc')),
        ];

        final Object target = switch (name) {
          'pop-middle-focus' => b,
          'pop-only-nofocus' => a,
          _ => _Hover('z'),
        };
        if (name == 'pop-only-nofocus') stack.removeRange(1, stack.length);
        if (name == 'not-in-stack') stack.removeRange(1, stack.length);

        final _El? restoreTo = switch (name) {
          'pop-middle-focus' => _El('fb'),
          _ => null,
        };

        final List<String> log = unwindHoverStack(
          stack,
          target,
          isAncestorOfActiveElement: (_) => restoreTo != null,
          focusElement: (_) {},
        );

        expect(log, expectedLog, reason: '$name.log');
        expect(
          stack
              .map((HoverStackEntry e) => (e.hover as _Hover).name)
              .toList(),
          expectedRemaining,
          reason: '$name.remaining',
        );
      }
    });

    test('NativeHover maintains the title attribute', () {
      final _El el = _El('target');
      final NativeHover hover = NativeHover(el, r'$(zap) hello');
      expect(el.attrs, contains('title'));

      hover.update(null);
      expect(el.attrs, isNot(contains('title')));

      hover.dispose();
    });
  });
}
