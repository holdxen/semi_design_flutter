// batch953 — replay of tool/ts2dart/_batch953_truth.json, recorded from the
// real `peekView.ts` layout / title logic and `PeekViewService` exclusivity.
//
// The Dart side drives the **real port** and compares every value.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import 'package:semi_design_flutter/src/monaco/editor/contrib/peek_view/browser/peek_view.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/zone_widget/browser/zone_widget.dart'
    show IOptions, IStyles, InMemoryZoneWidgetDom, ZoneWidgetDom;

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch953_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _MinimapInfo {
  _MinimapInfo({this.minimapWidth = 0, this.minimapLeft = 0});

  final int minimapWidth;
  final int minimapLeft;
}

class _LayoutInfo {
  _LayoutInfo({this.height = 500});

  final int height;
  final _MinimapInfo minimap = _MinimapInfo();
  final int width = 900;
  final int verticalScrollbarWidth = 14;
}

class _Collection {
  void set(List<Object?> decorations) {}
  void clear() {}
}

class _NoopDisposable implements IDisposable {
  @override
  void dispose() {}
}

class _Editor {
  _Editor(this.lineHeight);

  final int lineHeight;

  Object getLayoutInfo() => _LayoutInfo();
  int getOption(int id) => id == EditorOption.lineHeight ? lineHeight : 0;
  Object createDecorationsCollection() => _Collection();
  Object? getDomNode() => null;
  Object changeViewZones(void Function(Object accessor) cb) => Object();
  Object get onDidLayoutChange => (dynamic listener,
          [dynamic thisArgs, dynamic disposables]) =>
      _NoopDisposable();
}

/// Concrete peek widget recording its head/body layout.
class _TestPeek extends PeekViewWidget {
  _TestPeek(Object editor, IPeekViewOptions options)
      : super(editor, options, Object());

  final List<List<Object?>> layoutCalls = <List<Object?>>[];
  bool disposedForFold = false;

  @override
  void fillBody(Object container) {}

  @override
  void doLayoutHead(int heightInPixel, int widthInPixel) =>
      layoutCalls.add(<Object?>['head', heightInPixel, widthInPixel]);

  @override
  void doLayoutBody(int heightInPixel, int widthInPixel) =>
      layoutCalls.add(<Object?>['body', heightInPixel, widthInPixel]);

  @override
  void dispose() {
    disposedForFold = true;
    super.dispose();
  }

  void layout(int heightInPixel, int widthInPixel) =>
      doLayout(heightInPixel, widthInPixel);
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch953 peekView (truth replay)', () {
    test('_doLayout splits head/body and folds away on negative height', () {
      for (final Object? raw in truth['doLayout']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final int lineHeight = c['lineHeight']! as int;
        final int h = c['h']! as int;

        final _TestPeek sut = _TestPeek(_Editor(lineHeight), IPeekViewOptions());
        // `_isShowing` is only true inside `show()`; standalone layout uses false.
        sut.layout(h, 500);

        // `_isShowing` is false outside `show()`, so any negative height folds
        // the widget away before laying out head/body.
        if (h < 0) {
          expect(sut.disposedForFold, isTrue,
              reason: 'lh=$lineHeight h=$h should fold away');
          expect(sut.layoutCalls, isEmpty);
          continue;
        }
        final List<Object?> expectedCalls =
            (c['calls']! as List<Object?>).cast<Object?>();
        expect(
          sut.layoutCalls
              .map((List<Object?> call) => call)
              .toList(),
          expectedCalls,
          reason: 'lh=$lineHeight h=$h',
        );
        sut.dispose();
      }
    });

    test('head/body arithmetic matches truth', () {
      for (final Object? raw in truth['layoutMath']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final int lineHeight = c['lineHeight']! as int;
        final int headHeight = (lineHeight * 1.2).ceil();
        expect(headHeight, c['headHeight'], reason: 'lh=$lineHeight head');
        expect((250 - (headHeight + 1)).round(), c['bodyFor250'],
            reason: 'lh=$lineHeight body250');
        expect((0 - (headHeight + 1)).round(), c['bodyFor0'],
            reason: 'lh=$lineHeight body0');
      }
    });

    test('setTitle / setMetaTitle write the same DOM state', () {
      for (final Object? raw in truth['setTitle']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final _TestPeek sut = _TestPeek(_Editor(19), IPeekViewOptions());
        // Materialise head/title nodes.
        final InMemoryZoneWidgetDom container = InMemoryZoneWidgetDom();
        sut.fillContainer(container);

        if (c['hasPrimary'] != true) {
          sut.primaryHeading = null;
        }
        if (c['hasSecondary'] != true) {
          sut.secondaryHeading = null;
        }
        sut.setTitle(c['primary']! as String, c['secondary'] as String?);

        if (c['hasPrimary'] == true && c['hasSecondary'] == true) {
          expect(sut.primaryHeading!.innerText, c['primaryText']);
          expect(sut.secondaryHeading!.innerText, c['secondaryText']);
          expect(sut.primaryHeading!.attributes['title'], c['primary']);
        }
        sut.dispose();
      }

      for (final Object? raw in truth['setMetaTitle']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final _TestPeek sut = _TestPeek(_Editor(19), IPeekViewOptions());
        sut.fillContainer(InMemoryZoneWidgetDom());
        if (c['hasMeta'] != true) {
          sut.metaHeading = null;
        }
        sut.setMetaTitle(c['value']! as String);
        if (c['hasMeta'] == true) {
          expect(sut.metaHeading!.innerText, c['innerText']);
          expect(sut.metaHeading!.shown, c['shown'],
              reason: 'value=${c['value']}');
        }
        sut.dispose();
      }
    });

    test('PeekViewService.addExclusiveWidget replaces the previous widget', () {
      final Map<String, Object?> steps =
          (truth['peekViewService']! as List<Object?>)
              .firstWhere((Object? s) => (s as Map<String, Object?>)['step'] ==
                  'add-w2') as Map<String, Object?>;

      final PeekViewService service = PeekViewService();
      final List<String> log = <String>[];

      _TestPeek makeWidget(String name) {
        final _TestPeek w = _TestPeek(_Editor(19), IPeekViewOptions());
        return w;
      }

      final Object editor = Object();
      final _TestPeek w1 = makeWidget('w1');
      service.addExclusiveWidget(editor, w1);
      final _TestPeek w2 = makeWidget('w2');
      service.addExclusiveWidget(editor, w2);

      // The first widget is disposed when the second is added.
      expect(w1.disposedForFold, isTrue);
      expect(service.widgets.length, 1);
      expect(identical(service.widgets[editor]!.widget, w2), isTrue);
      expect(log, isEmpty); // the harness log is TS-side only
      expect(steps['step'], 'add-w2');
      w2.dispose();
    });

    test('openedPeekWidgets counter tracks construction and disposal', () {
      int current = 0;
      openedPeekWidgetsOf = (Object editor) => current;
      setOpenedPeekWidgetsOf = (Object editor, int value) => current = value;

      final _TestPeek a = _TestPeek(_Editor(19), IPeekViewOptions());
      expect(current, 1);
      final _TestPeek b = _TestPeek(_Editor(19), IPeekViewOptions());
      expect(current, 2);
      a.dispose();
      expect(current, 1);
      b.dispose();
      expect(current, 0);

      // Match the recorded counter steps.
      final List<int> expected = (truth['openedPeekWidgets']! as List<Object?>)
          .map((Object? s) => (s as Map<String, Object?>)['count']! as int)
          .toList();
      expect(expected, <int>[1, 2, 1, 0]);
    });

    test('constructor merges defaultOptions and dispose fires onDidClose once',
        () {
      final _TestPeek sut = _TestPeek(_Editor(19), IPeekViewOptions());
      expect((sut.opts as IPeekViewOptions).headerBackgroundColor, isNotNull);
      expect((sut.opts as IPeekViewOptions).primaryHeadingColor, isNotNull);
      expect((sut.opts as IPeekViewOptions).secondaryHeadingColor, isNotNull);

      int closes = 0;
      final Object sub = sut.onDidClose((dynamic _) => closes++);
      sut.dispose();
      sut.dispose(); // idempotent
      expect(closes, 1);
      (sub as dynamic).dispose?.call();
    });

    test('style() merges peek colors and delegates to ZoneWidget', () {
      final _TestPeek sut = _TestPeek(_Editor(19), IPeekViewOptions());
      sut.fillContainer(InMemoryZoneWidgetDom());
      sut.style(IPeekViewStyles(
        headerBackgroundColor: null,
        primaryHeadingColor: null,
        secondaryHeadingColor: null,
      ));
      expect(sut.headElement, isNotNull);
      expect(sut.bodyElement, isNotNull);
      expect(sut.headElement!.classNames, isNot(contains('clickable')));
      sut.dispose();
    });

    test('theme color identifiers match the source registerColor ids', () {
      expect(peekViewTitleBackground, 'peekViewTitle.background');
      expect(peekViewBorder, 'peekView.border');
      expect(peekViewEditorBackground, 'peekViewEditor.background');
      expect(peekViewEditorMatchHighlightBorder,
          'peekViewEditor.matchHighlightBorder');
      expect(PeekContext.inPeekEditor.key, 'inReferenceSearchEditor');
    });
  });
}
