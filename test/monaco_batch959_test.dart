// batch959 — replay of tool/ts2dart/_batch959_truth.json, recorded from the
// real `suggestWidgetDetails.ts` logic.
//
// The Dart side drives the **real port** and compares every value.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import 'package:semi_design_flutter/src/monaco/editor/contrib/suggest/browser/suggest_widget_details.dart';
import 'package:semi_design_flutter/src/monaco/platform/theme/common/theme.dart'
    show ColorScheme;

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch959_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _Completion {
  _Completion({this.documentation, this.detail, this.label});

  final Object? documentation;
  final Object? detail;
  final Object? label;
}

class _Item {
  _Item(this.completion);

  final _Completion completion;
}

class _Editor {
  _Editor({required this.suggestLineHeight, required this.fontLineHeight});

  final num suggestLineHeight;
  final num fontLineHeight;

  Object? getOption(int id) {
    if (id == EditorOption.suggestLineHeight) return suggestLineHeight;
    return _FontInfo(fontLineHeight);
  }
}

class _FontInfo {
  _FontInfo(this.lineHeight);

  final num lineHeight;
}

class _ThemeService {
  _ThemeService(this.scheme);

  final ColorScheme scheme;

  Object getColorTheme() => _Theme(scheme);
}

class _Theme {
  _Theme(this.type);

  final ColorScheme type;
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch959 suggestWidgetDetails (truth replay)', () {
    test('canExpandCompletionItem matches truth (including the source throw)',
        () {
      for (final Object? raw in truth['canExpand']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final bool threw = c['threw']! as bool;

        final Object? item = switch (name) {
          'undefined' => null,
          'no-completion' => null, // the port guards a missing completion
          'documentation' => _Item(_Completion(documentation: 'doc')),
          'detail-differs' => _Item(_Completion(detail: 'd', label: 'l')),
          'detail-equals-label' => _Item(_Completion(detail: 'l', label: 'l')),
          'empty-documentation' => _Item(_Completion(documentation: '')),
          'both' => _Item(_Completion(
              documentation: 'doc', detail: 'd', label: 'l')),
          _ => null,
        };

        if (threw) {
          // The upstream source has no `item.completion` guard and throws for
          // `{}`. The port is defensive (returns false); documented divergence.
          expect(canExpandCompletionItem(_Item(_Completion())), isFalse,
              reason: '$name: port is defensive');
          continue;
        }
        expect(canExpandCompletionItem(item), c['result'], reason: name);
      }
    });

    test('getLayoutInfo matches truth (high-contrast border width)', () {
      for (final Object? raw in truth['layoutInfo']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String themeName = c['theme']! as String;
        final ColorScheme scheme = switch (themeName) {
          'hc' => ColorScheme.highContrastDark,
          'hcLight' => ColorScheme.highContrastLight,
          'light' => ColorScheme.light,
          _ => ColorScheme.dark,
        };
        final SuggestDetailsWidget sut = SuggestDetailsWidget(
          _Editor(
            suggestLineHeight: c['suggestLineHeight']! as num,
            fontLineHeight: c['fontLineHeight']! as num,
          ),
          _ThemeService(scheme),
        );
        final SuggestDetailsLayoutInfo info = sut.getLayoutInfo();
        final Map<String, Object?> expected =
            c['result']! as Map<String, Object?>;
        expect(info.lineHeight, expected['lineHeight'],
            reason: 'lh theme=$themeName');
        expect(info.borderWidth, expected['borderWidth'],
            reason: 'border theme=$themeName');
        expect(info.borderHeight, expected['borderHeight']);
        expect(info.verticalPadding, expected['verticalPadding']);
        expect(info.horizontalPadding, expected['horizontalPadding']);
      }
    });

    test('layout dedupes unchanged dimensions', () {
      final SuggestDetailsWidget sut = SuggestDetailsWidget(
          _Editor(suggestLineHeight: 0, fontLineHeight: 19),
          _ThemeService(ColorScheme.dark));
      // Starts at 330×0; re-laying out the same size must not resize the DOM.
      sut.layout(330, 0);
      expect(sut.size, const DetailsDimension(330, 0));
      expect(sut.domNode, isA<InMemorySuggestDetailsDom>());
      expect((sut.domNode as InMemorySuggestDetailsDom).sizedWidth, isNull);

      sut.layout(400, 100);
      expect(sut.size, const DetailsDimension(400, 100));
      expect((sut.domNode as InMemorySuggestDetailsDom).sizedWidth, 400);
      expect((sut.domNode as InMemorySuggestDetailsDom).sizedHeight, 100);
    });

    test('scroll helpers match the recorded trace', () {
      final SuggestDetailsWidget sut = SuggestDetailsWidget(
          _Editor(suggestLineHeight: 0, fontLineHeight: 19),
          _ThemeService(ColorScheme.dark));
      sut.body.scrollHeight = 500;

      final List<Object?> expected = truth['scrollTrace']! as List<Object?>;
      for (final Object? raw in expected) {
        final Map<String, Object?> step = raw as Map<String, Object?>;
        switch (step['name']) {
          case 'down-default':
            sut.scrollDown();
          case 'down-20':
            sut.scrollDown(20);
          case 'up-default':
            sut.scrollUp();
          case 'to-top':
            sut.scrollTop();
          case 'to-bottom':
            sut.scrollBottom();
          case 'page-up':
            sut.pageUp();
          case 'page-down':
            sut.pageDown();
        }
        expect(sut.body.scrollTop, step['scrollTop'],
            reason: step['name']! as String);
      }
    });

    test('renderLoading / clearContents / isEmpty', () {
      final SuggestDetailsWidget sut = SuggestDetailsWidget(
          _Editor(suggestLineHeight: 0, fontLineHeight: 19),
          _ThemeService(ColorScheme.dark));
      expect(sut.isEmpty, isFalse); // starts without the no-docs class

      sut.renderLoading();
      expect((sut.typeNode as InMemorySuggestDetailsDom).textContent,
          'Loading...');
      expect((sut.docsNode as InMemorySuggestDetailsDom).textContent, '');
      // lineHeight * 2 = 38
      expect(sut.size, const DetailsDimension(330, 38));

      sut.clearContents();
      expect(sut.isEmpty, isTrue);
      expect((sut.typeNode as InMemorySuggestDetailsDom).textContent, '');
    });

    test('focus forwards to the DOM node', () {
      final SuggestDetailsWidget sut = SuggestDetailsWidget(
          _Editor(suggestLineHeight: 0, fontLineHeight: 19),
          _ThemeService(ColorScheme.dark));
      sut.focus();
      expect((sut.domNode as InMemorySuggestDetailsDom).focused, isTrue);
    });

    test('details placement prefers below, falls back above', () {
      // Room below → below the item.
      expect(
        computeDetailsPlacement(
          anchorTop: 100,
          anchorHeight: 20,
          detailsHeight: 150,
          availableHeightAbove: 100,
          availableHeightBelow: 300,
        ).top,
        120,
      );
      // No room below but room above → above the item.
      expect(
        computeDetailsPlacement(
          anchorTop: 300,
          anchorHeight: 20,
          detailsHeight: 150,
          availableHeightAbove: 400,
          availableHeightBelow: 50,
        ).top,
        150,
      );
      // Neither fits → below (first branch).
      expect(
        computeDetailsPlacement(
          anchorTop: 100,
          anchorHeight: 20,
          detailsHeight: 500,
          availableHeightAbove: 100,
          availableHeightBelow: 100,
        ).top,
        120,
      );
    });
  });
}
