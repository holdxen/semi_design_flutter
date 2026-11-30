// batch938 — replay of tool/ts2dart/_batch938_truth.json, recorded from the
// real `hoverActions.ts` `ShowOrFocusHoverAction.run` decision chain.
//
// The Dart side drives the **real port** and compares the emitted outcome.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/hover/browser/hover_actions.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch938_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _FakeEditor {
  _FakeEditor(this.accessibility);

  final int accessibility;

  bool hasModel() => true;
  Object getPosition() => <String, Object?>{'lineNumber': 3, 'column': 7};
  Object? getOption(Object option) => accessibility;
}

class _FakeController {
  _FakeController({required this.isHoverVisible});

  final bool isHoverVisible;
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch938 hoverActions (truth replay)', () {
    test('runShowOrFocusHover matches truth', () {
      final Map<String, ({Object? focusArgument, bool visible, int a11y})> cases =
          <String, ({Object? focusArgument, bool visible, int a11y})>{
        'hidden-default': (focusArgument: null, visible: false, a11y: 0),
        'hidden-a11y-enabled': (focusArgument: null, visible: false, a11y: 2),
        'hidden-auto-focus': (
          focusArgument: HoverFocusBehavior.autoFocusImmediately,
          visible: false,
          a11y: 0
        ),
        'visible-default': (focusArgument: null, visible: true, a11y: 0),
        'visible-no-auto-focus': (
          focusArgument: HoverFocusBehavior.noAutoFocus,
          visible: true,
          a11y: 0
        ),
        'visible-no-auto-focus-a11y': (
          focusArgument: HoverFocusBehavior.noAutoFocus,
          visible: true,
          a11y: 2
        ),
        'bool-true': (focusArgument: true, visible: false, a11y: 0),
        'bool-false': (focusArgument: false, visible: true, a11y: 0),
        'invalid-string': (focusArgument: 'bogus', visible: true, a11y: 0),
      };

      for (final Object? raw in truth['cases']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final ({Object? focusArgument, bool visible, int a11y}) entry =
            cases[name]!;

        final HoverActionOutcome outcome = runShowOrFocusHover(
          editor: _FakeEditor(entry.a11y),
          controller: _FakeController(isHoverVisible: entry.visible),
          focusArgument: entry.focusArgument,
        );

        // Reconstruct the call the source would make.
        final List<String> expectedCalls =
            (c['calls']! as List<Object?>).cast<String>();
        final List<String> actualCalls = <String>[];
        if (outcome.focusController) {
          actualCalls.add('controller.focus');
        }
        if (outcome.showContentHover) {
          actualCalls.add(
              'showContentHover(${outcome.showRange!.startLineNumber},'
              '${outcome.showRange!.startColumn},focus=${outcome.focus})');
        }
        expect(actualCalls, expectedCalls, reason: name);
      }
    });

    test('scroll / hide / verbosity outcomes', () {
      expect(runHideContentHover(controller: null).hide, isTrue);
      expect(runScrollHover('up').scroll, 'up');
      expect(runScrollHover('bottom').scroll, 'bottom');
      expect(runVerbosityHover(HoverVerbosityAction.increase).verbosity,
          'increase');
      expect(runVerbosityHover(HoverVerbosityAction.decrease).verbosity,
          'decrease');
    });

    test('verbosity target index resolution', () {
      final _VerbosityController controller = _VerbosityController(
        focused: 1,
        supporting: <int>[0, 2],
        count: 3,
      );
      expect(
        resolveHoverVerbosityActionTargetIndex(controller, 'increase'), 0,
      );
      final _VerbosityController focusedSupported = _VerbosityController(
        focused: 2,
        supporting: <int>[0, 2],
        count: 3,
      );
      expect(
        resolveHoverVerbosityActionTargetIndex(focusedSupported, 'increase'), 2);
      expect(
        resolveHoverVerbosityActionTargetIndex(null, 'increase'),
        isNull,
      );
    });

    test('action ids and descriptors match the source', () {
      expect(HoverActionIds.showOrFocusHover, 'editor.action.showHover');
      expect(HoverActionIds.hideHover, 'editor.action.hideHover');
      expect(hoverActionDescriptors.length, 13);
      expect(showOrFocusHoverDescriptor.label, 'Show or Focus Hover');
      expect(HoverFocusBehavior.all.length, 3);
    });
  });
}

class _VerbosityController {
  _VerbosityController({
    required this.focused,
    required this.supporting,
    required this.count,
  });

  final int focused;
  final List<int> supporting;
  final int count;

  int get focusedHoverPartIndex => focused;

  int get hoverPartsCount => count;

  bool doesHoverAtIndexSupportVerbosityAction(int index, String action) =>
      supporting.contains(index);
}
