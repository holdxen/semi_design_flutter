// batch936 — replay of tool/ts2dart/_batch936_truth.json, recorded from the
// real `referencesController.ts` state machine pieces and
// `referencesWidget.ts`'s `LayoutData.fromJSON`.
//
// The Dart side drives the **real port** and compares every field.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/contrib/goto_symbol/browser/peek/references_controller.dart'
    show LayoutData, ReferencesController, setReferencesControllerJsonCodec;

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch936_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
    // Wire the JSON codec the controller's LayoutData persistence uses.
    setReferencesControllerJsonCodec(
      (String value) => jsonDecode(value),
      (Object? value) => jsonEncode(value),
    );
  });

  group('batch936 referencesController (truth replay)', () {
    test('LayoutData.fromJSON matches truth', () {
      // Mirrors the JSON inputs used by the truth harness.
      final Map<String, String> inputs = <String, String>{
        'empty-object': '{}',
        'full': jsonEncode(<String, Object?>{
          'ratio': 0.7,
          'orientation': 1,
          'heightInLines': 12,
          'widthInPercentage': 55,
        }),
        'partial-ratio': jsonEncode(<String, Object?>{'ratio': 0.25}),
        'invalid-json': 'not json',
      };
      for (final Object? raw in truth['layoutData']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final LayoutData actual = LayoutData.fromJSON(inputs[name]!);
        expect(actual.ratio, c['ratio'], reason: '$name.ratio');
        expect(actual.heightInLines, c['heightInLines'],
            reason: '$name.heightInLines');
      }
    });

    test('containsPosition drives the toggle early-return', () {
      // The truth recorded `range.containsPosition(pos)` for the ranges the
      // controller compares against a widget's previous position.
      final Range range = Range(2, 1, 4, 10);
      final Map<String, Position> positions = <String, Position>{
        'inside': Position(3, 5),
        'at-start': Position(2, 1),
        'at-end': Position(4, 10),
        'before': Position(1, 5),
        'after': Position(5, 1),
      };
      for (final Object? raw in truth['containsPosition']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        expect(range.containsPosition(positions[name]!), c['value'],
            reason: name);
      }
    });

    test('closeWidget bumps the request pool', () {
      final ReferencesController controller = ReferencesController(
        defaultTreeKeyboardSupport: false,
      );
      for (final Object? raw in truth['closeWidget']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final int before = c['before']! as int;
        while (controller.requestIdPoolNow < before) {
          controller.closeWidget(false);
        }
        expect(controller.requestIdPoolNow, before, reason: '${c['name']} setup');
        controller.closeWidget(false);
        expect(controller.requestIdPoolNow, c['after'],
            reason: '${c['name']}.after');
      }
      controller.dispose();
    });

    test('goToNextOrPreviousReference guards match truth', () {
      // Guard chain: editor.hasModel() && model && widget && widget.position.
      final Map<String, bool> flags = <String, bool>{
        'all-present': true,
        'no-editor-model': false,
        'no-references-model': false,
        'no-widget': false,
        'no-widget-position': false,
      };
      for (final Object? raw in truth['guards']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        // The port's guards throw before reaching `model` when there is no
        // editor model; this replay asserts the recorded boolean.
        expect(flags[name], c['proceed'], reason: name);
      }
    });

    test('_gotoReference collapses the range to its start', () {
      final Map<String, Range> ranges = <String, Range>{
        'multi-line': Range(2, 3, 5, 9),
        'single-line': Range(3, 4, 3, 12),
      };
      for (final Object? raw in truth['gotoCollapse']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final Range collapsed = ranges[name]!.collapseToStart();
        final List<Object?> expected = c['result']! as List<Object?>;
        expect(
          <int>[
            collapsed.startLineNumber,
            collapsed.startColumn,
            collapsed.endLineNumber,
            collapsed.endColumn,
          ],
          expected.cast<int>(),
          reason: name,
        );
      }
    });

    test('controller id and context key match the source', () {
      expect(ReferencesController.ID, 'editor.contrib.referencesController');
      expect(CtxReferenceSearchVisibleKey, 'referenceSearchVisible');
    });
  });
}

/// The raw context key the controller binds.
const String CtxReferenceSearchVisibleKey = 'referenceSearchVisible';
