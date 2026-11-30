// batch962 — replay of tool/ts2dart/_batch962_truth.json, recorded from the
// real `renameWidget.ts` sizing logic and the `findWidget.ts` key handlers.
//
// The Dart side drives the **real port** and compares every value.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/rename/browser/rename_widget.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch962_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _Textarea {
  _Textarea({
    required this.selectionStart,
    required this.selectionEnd,
    required this.value,
  });

  final int selectionStart;
  final int selectionEnd;
  final String value;
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch962 renameWidget / findWidget helpers (truth replay)', () {
    test('stopPropagationForMultiLineUpwards matches truth', () {
      for (final Object? raw in truth['stopUp']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String value = c['value']! as String;
        final bool hasTa = c['hasTa']! as bool;
        final _Textarea? ta = hasTa
            ? _Textarea(
                selectionStart: c['selStart']! as int,
                selectionEnd: 0,
                value: 'x')
            : null;
        bool stopped = false;
        stopPropagationForMultiLineUpwards(
          value: value,
          selectionStart: ta?.selectionStart,
          textarea: ta,
          stopPropagation: () => stopped = true,
        );
        expect(stopped, c['stopped'],
            reason: 'value=${jsonEncode(value)} selStart=${c['selStart']} '
                'hasTa=$hasTa');
      }
    });

    test('stopPropagationForMultiLineDownwards matches truth', () {
      for (final Object? raw in truth['stopDown']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final bool hasTa = c['hasTa']! as bool;
        final _Textarea? ta = hasTa
            ? _Textarea(
                selectionStart: 0,
                selectionEnd: c['selEnd']! as int,
                value: 'x' * (c['taLen']! as int))
            : null;
        bool stopped = false;
        stopPropagationForMultiLineDownwards(
          value: c['value']! as String,
          selectionEnd: ta?.selectionEnd,
          textareaValueLength: ta?.value.length,
          textarea: ta,
          stopPropagation: () => stopped = true,
        );
        expect(stopped, c['stopped'],
            reason: 'value=${jsonEncode(c['value'])} selEnd=${c['selEnd']} '
                'taLen=${c['taLen']} hasTa=$hasTa');
      }
    });

    test('_computeLabelFontSize is 0.8 × editor font size', () {
      for (final Object? raw in truth['labelFont']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        expect(computeLabelFontSize(c['editorFontSize']! as num), c['result'],
            reason: 'font=${c['editorFontSize']}');
      }
    });

    test('RenameCandidateView layout info adds 2 × padding', () {
      for (final Object? raw in truth['layoutInfo']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final ({num totalHeight}) info = renameCandidateViewLayoutInfo(
            lineHeight: c['lineHeight']! as num);
        expect(info.totalHeight, c['totalHeight'],
            reason: 'lineHeight=${c['lineHeight']}');
        expect(RENAME_CANDIDATE_VIEW_PADDING, 10);
      }
    });

    test('position preference flips at candidateViewHeight × 6', () {
      for (final Object? raw in truth['preference']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final List<int> actual = computePositionPreference(
          availableBelow: c['availableBelow']! as num,
          candidateViewHeight: c['candidateViewHeight']! as num,
        );
        final List<String> expected =
            (c['preference']! as List<Object?>).cast<String>();
        final List<String> actualNames = actual
            .map((int p) => p == RenamePositionPreference.BELOW
                ? 'BELOW'
                : p == RenamePositionPreference.ABOVE
                    ? 'ABOVE'
                    : 'EXACT')
            .toList();
        expect(actualNames, expected,
            reason: 'lh=${c['lineHeight']} below=${c['availableBelow']}');
      }
    });

    test('afterRender height allocation matches truth', () {
      for (final Object? raw in truth['afterRender']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final int position = c['pos'] == 'BELOW'
            ? RenamePositionPreference.BELOW
            : RenamePositionPreference.ABOVE;
        expect(
          computeCandidateListHeight(
            position: position,
            availableAbove: c['availableAbove']! as num,
            availableBelow: c['availableBelow']! as num,
            labelHeight: c['labelHeight']! as num,
            inputBoxHeight: c['inputBoxHeight']! as num,
          ),
          c['height'],
          reason: 'pos=${c['pos']}',
        );
      }
    });

    test('_pickListHeight caps at 7 candidates', () {
      for (final Object? raw in truth['pickHeight']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        expect(
          pickListHeight(
            nCandidates: c['n']! as int,
            candidateViewHeight: c['candidateViewHeight']! as num,
            availableHeight: c['availableHeight']! as num,
          ),
          c['result'],
          reason: 'n=${c['n']} available=${c['availableHeight']}',
        );
      }
    });

    test('_pickListWidth uses the longest candidate and a minimum', () {
      for (final Object? raw in truth['pickWidth']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final List<String> names =
            (c['names']! as List<Object?>).cast<String>();
        expect(
          pickListWidth(
            candidateNames: names,
            typicalHalfwidthCharacterWidth: c['charWidth']! as num,
            minimumWidth: c['minimumWidth']! as num,
          ),
          c['result'],
          reason: 'names=${names.length} charWidth=${c['charWidth']} '
              'min=${c['minimumWidth']}',
        );
      }
    });

    test('find widget size constants match the source', () {
      final Map<String, Object?> expected =
          truth['findConstants']! as Map<String, Object?>;
      expect(FindWidgetConstants.FIND_WIDGET_INITIAL_WIDTH,
          expected['FIND_WIDGET_INITIAL_WIDTH']);
      expect(FindWidgetConstants.PART_WIDTH, expected['PART_WIDTH']);
      expect(FindWidgetConstants.FIND_INPUT_AREA_WIDTH,
          expected['FIND_INPUT_AREA_WIDTH']);
      expect(FindWidgetConstants.FIND_INPUT_AREA_HEIGHT,
          expected['FIND_INPUT_AREA_HEIGHT']);
    });
  });
}
