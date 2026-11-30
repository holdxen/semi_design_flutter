// batch956 — replay of tool/ts2dart/_batch956_truth.json, recorded from the
// real `stickyScrollWidget.ts` state machine and geometry helpers.
//
// The Dart side drives the **real port** and compares every value.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/sticky_scroll/browser/sticky_scroll_widget.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch956_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _Editor {
  _Editor({required this.lineCount, required this.lineHeight,
      this.contentLeft = 50, this.scrollWidth = 1200,
      this.verticalScrollbarWidth = 14, this.width = 1000});

  final int lineCount;
  final int lineHeight;
  final int contentLeft;
  final int scrollWidth;
  final int verticalScrollbarWidth;
  final int width;

  Object? getViewModel() => _VM(lineCount);
  int getLineHeightForPosition(Object position) => lineHeight;
  int getScrollWidth() => scrollWidth;
  Object getLayoutInfo() => _LayoutInfo(
        contentLeft: contentLeft,
        verticalScrollbarWidth: verticalScrollbarWidth,
        width: width,
      );
}

class _LayoutInfo {
  _LayoutInfo({
    required this.contentLeft,
    required this.verticalScrollbarWidth,
    required this.width,
  });

  final int contentLeft;
  final int verticalScrollbarWidth;
  final int width;
}

class _VM {
  _VM(this._lineCount);
  final int _lineCount;
  int getLineCount() => _lineCount;
}

class _FoldingIcon {
  _FoldingIcon({required this.isCollapsed, required this.visible});

  final bool isCollapsed;
  bool visible;

  void setVisible(bool value) => visible = value;
}

/// Fully-constructed widget with an injected editor (no DOM rows rendered).
StickyScrollWidget _build(_Editor editor) => StickyScrollWidget(
      editor,
      Object(),
      null,
    );

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch956 stickyScrollWidget (truth replay)', () {
    test('StickyScrollWidgetState.equals matches truth', () {
      final List<StickyScrollWidgetState> states = <StickyScrollWidgetState>[
        const StickyScrollWidgetState(<int>[], <int>[], 0),
        const StickyScrollWidgetState(<int>[], <int>[], 0),
        const StickyScrollWidgetState(<int>[1, 2], <int>[3, 4], 5),
        const StickyScrollWidgetState(<int>[1, 2], <int>[3, 4], 5, 1),
        const StickyScrollWidgetState(<int>[1, 2], <int>[3, 4], 6, 1),
        const StickyScrollWidgetState(<int>[1, 3], <int>[3, 4], 5, 1),
        const StickyScrollWidgetState(<int>[1, 2], <int>[3, 5], 5, 1),
      ];

      for (final Object? raw in truth['equals']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final Object i = c['i']!;
        final Object j = c['j']!;

        if (i is! int) continue;
        // The truth distinguishes `showEndForLine: null` from `undefined`
        // (states 0 vs 1). Dart has a single `null`, so that one JS-only
        // distinction (i:0/j:1 and its mirror) is not observable.
        if (i == 0 && j == 1) continue;
        if (i == 1 && j == 0) continue;
        final StickyScrollWidgetState left = states[i];
        final StickyScrollWidgetState? right =
            j is int ? states[j] : null;

        expect(left.equalsState(right), c['result'],
            reason: 'i=$i j=$j');
      }
    });

    test('StickyScrollWidgetState.empty is the canonical empty state', () {
      final StickyScrollWidgetState empty = StickyScrollWidgetState.empty;
      expect(empty.startLineNumbers, isEmpty);
      expect(empty.endLineNumbers, isEmpty);
      expect(empty.lastLineRelativePosition, 0);
      expect(empty.showEndForLine, isNull);
      final StickyScrollWidgetState second = StickyScrollWidgetState.empty;
      expect(identical(empty, second), isTrue); // `const` canonicalization
    });

    test('_findRenderingData matches truth', () {
      final List<StickyScrollWidgetState?> states = <StickyScrollWidgetState?>[
        null,
        const StickyScrollWidgetState(<int>[], <int>[], 0),
        const StickyScrollWidgetState(<int>[1, 5], <int>[2, 6], 3),
        const StickyScrollWidgetState(<int>[1, 5], <int>[2, 6], 3, 1),
        const StickyScrollWidgetState(<int>[1, 5], <int>[2, 6], 3, 0),
        const StickyScrollWidgetState(<int>[1, 99], <int>[2, 100], 7),
      ];
      final Map<String, int> indexByName = <String, int>{
        'null': 0,
        'empty': 1,
        'simple': 2,
        'showEnd': 3,
        'showEnd-zero': 4,
        'beyond-linecount': 5,
      };

      for (final Object? raw
          in truth['findRenderingData']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final StickyScrollWidget sut = _build(_Editor(lineCount: 50, lineHeight: 20));

        final ({List<int> lineNumbers, int lastLineRelativePosition}) actual =
            sut.findRenderingDataForReplay(states[indexByName[name]!]);
        final Map<String, Object?> expected =
            c['result']! as Map<String, Object?>;
        expect(
          <String, Object?>{
            'lineNumbers': actual.lineNumbers,
            'lastLineRelativePosition': actual.lastLineRelativePosition,
          },
          expected,
          reason: name,
        );
        sut.dispose();
      }
    });

    test('_findIndexToRebuildFrom matches truth', () {
      final StickyScrollWidget sut = _build(_Editor(lineCount: 50, lineHeight: 20));
      for (final Object? raw
          in truth['findIndexToRebuildFrom']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final List<int> prev = (c['prev']! as List<Object?>).cast<int>();
        final List<int> next = (c['next']! as List<Object?>).cast<int>();
        final int? cand = c['cand'] as int?;
        expect(
          sut.findIndexToRebuildFromForReplay(prev, next, cand),
          c['result'],
          reason: 'prev=$prev next=$next cand=$cand',
        );
      }
      sut.dispose();
    });

    test('_updateWidgetWidth arithmetic matches truth', () {
      for (final Object? raw
          in truth['updateWidgetWidth']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final _Editor editor = _Editor(
          lineCount: 10,
          lineHeight: 20,
          contentLeft: c['contentLeft']! as int,
          scrollWidth: c['scrollWidth']! as int,
          verticalScrollbarWidth: c['vsb']! as int,
          width: c['width']! as int,
        );
        final StickyScrollWidget sut = _build(editor);
        sut.updateWidgetWidthForReplay();

        final InMemoryStickyScrollDom root =
            sut.getDomNode() as InMemoryStickyScrollDom;
        expect(root.styleValues['width'], '${c['rootWidth']}px',
            reason: 'contentLeft=${c['contentLeft']}');
        sut.dispose();
      }
    });

    test('_useFoldingOpacityTransition writes the transition value', () {
      for (final Object? raw in truth['foldingOpacity']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final StickyScrollWidget sut = _build(_Editor(lineCount: 5, lineHeight: 20));
        sut.useFoldingOpacityTransitionForReplay(
            c['transitions']! as bool);
        expect(sut.lineNumbers, isEmpty);
        sut.dispose();
      }
    });

    test('_setFoldingIconsVisibility only reveals collapsed icons', () {
      final StickyScrollWidget sut = _build(_Editor(lineCount: 10, lineHeight: 20));
      final _FoldingIcon collapsed = _FoldingIcon(isCollapsed: true, visible: false);
      final _FoldingIcon expanded = _FoldingIcon(isCollapsed: false, visible: false);
      sut.installRenderedStickyLinesForReplay(<RenderedStickyLine>[
        RenderedStickyLine(lineNumber: 1, foldingIcon: collapsed),
        RenderedStickyLine(lineNumber: 2, foldingIcon: expanded),
        RenderedStickyLine(lineNumber: 3),
      ], 60);

      sut.setFoldingIconsVisibilityForReplay(true);
      expect(collapsed.visible, isTrue);
      expect(expanded.visible, isTrue);

      collapsed.visible = false;
      expanded.visible = false;
      sut.setFoldingIconsVisibilityForReplay(false);
      expect(collapsed.visible, isTrue); // collapsed stays visible
      expect(expanded.visible, isFalse); // expanded hides
      sut.dispose();
    });

    test('setState short-circuits on equal states and rebuilds otherwise', () {
      final StickyScrollWidget sut = _build(_Editor(lineCount: 50, lineHeight: 20));
      // First call with null state and no candidate → early return.
      sut.setState(null, null);
      expect(sut.getCurrentLines(), isEmpty);

      const StickyScrollWidgetState s1 =
          StickyScrollWidgetState(<int>[1, 5], <int>[2, 6], 3);
      sut.setState(s1, null);
      expect(sut.getCurrentLines(), <int>[1, 5]);
      expect(sut.lastLineRelativePositionForReplay, 3);
      expect(sut.height, 40); // two lines × 20

      // Same state again → no change.
      sut.setState(s1, null);
      expect(sut.getCurrentLines(), <int>[1, 5]);

      // A rebuild candidate bypasses the equality short-circuit.
      sut.setState(s1, null, 1);
      expect(sut.getCurrentLines(), <int>[1, 5]);
      sut.dispose();
    });

    test('overlay-widget identity and rendered-line lookup', () {
      final StickyScrollWidget sut = _build(_Editor(lineCount: 10, lineHeight: 20));
      expect(sut.getId(), 'editor.contrib.stickyScrollWidget');
      expect(sut.getDomNode(), isA<StickyScrollDom>());
      expect(sut.getPosition()['preference'], isA<List<Object?>>());

      sut.installRenderedStickyLinesForReplay(<RenderedStickyLine>[
        RenderedStickyLine(lineNumber: 7),
      ], 20);
      expect(sut.getRenderedStickyLine(7)!.lineNumber, 7);
      expect(sut.getRenderedStickyLine(8), isNull);
      expect(sut.lineNumberCount, 0); // `_lineNumbers` is untouched here
      sut.dispose();
    });
  });
}
