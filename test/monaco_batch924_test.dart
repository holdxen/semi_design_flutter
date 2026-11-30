// batch924 — replay of tool/ts2dart/_batch924_truth.json, recorded from the
// real `unicodeHighlighter.ts` helpers (`resolveOptions`, `codePointToHex`,
// `renderCodePointAsInlineCode`, `formatCodePointMarkdown`, `computeReason`).
//
// The Dart side drives the **real port** and compares every field.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/services/unicode_text_model_highlighter.dart'
    show UnicodeHighlighterOptions;
import 'package:semi_design_flutter/src/monaco/editor/contrib/unicode_highlighter/browser/unicode_highlighter.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch924_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

UnicodeHighlighterOptions _reasonOptions() => UnicodeHighlighterOptions(
      nonBasicASCII: true,
      ambiguousCharacters: true,
      invisibleCharacters: true,
      includeComments: true,
      includeStrings: true,
      allowedCodePoints: const <int>[],
      allowedLocales: const <String>[],
    );

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch924 unicodeHighlighter helpers (truth replay)', () {
    test('resolveOptions matches truth', () {
      final Map<String, Object?> baseOptions = <String, Object?>{
        'nonBasicASCII': inUntrustedWorkspaceValue,
        'ambiguousCharacters': true,
        'invisibleCharacters': false,
        'includeComments': inUntrustedWorkspaceValue,
        'includeStrings': inUntrustedWorkspaceValue,
        'allowedCharacters': <int, bool>{},
        'allowedLocales': <String>['en'],
      };
      final List<(bool, Map<String, Object?>)> cases =
          <(bool, Map<String, Object?>)>[
        (true, baseOptions),
        (false, baseOptions),
        (
          true,
          <String, Object?>{
            ...baseOptions,
            'nonBasicASCII': false,
            'includeComments': false,
            'includeStrings': true,
          }
        ),
      ];

      final List<Object?> recorded = truth['resolved']! as List<Object?>;
      expect(recorded.length, cases.length);
      for (int i = 0; i < cases.length; i++) {
        final Map<String, Object?> expected = recorded[i]! as Map<String, Object?>;
        final UnicodeResolvedOptions actual =
            resolveOptions(cases[i].$1, cases[i].$2);
        expect(actual.nonBasicASCII, expected['nonBasicASCII'],
            reason: 'case $i nonBasicASCII');
        expect(actual.ambiguousCharacters, expected['ambiguousCharacters'],
            reason: 'case $i ambiguousCharacters');
        expect(actual.invisibleCharacters, expected['invisibleCharacters'],
            reason: 'case $i invisibleCharacters');
        expect(actual.includeComments, expected['includeComments'],
            reason: 'case $i includeComments');
        expect(actual.includeStrings, expected['includeStrings'],
            reason: 'case $i includeStrings');
        expect(actual.allowedLocales, expected['allowedLocales'],
            reason: 'case $i allowedLocales');
      }
    });

    test('codePointToHex matches truth', () {
      for (final Object? raw in truth['hex']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        expect(codePointToHex(c['cp']! as int), c['hex'],
            reason: 'cp ${c['cp']}');
      }
    });

    test('renderCodePointAsInlineCode matches truth', () {
      for (final Object? raw in truth['inline']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        expect(renderCodePointAsInlineCode(c['cp']! as int), c['rendered'],
            reason: 'cp ${c['cp']}');
      }
    });

    test('formatCodePointMarkdown matches truth', () {
      for (final Object? raw in truth['markdown']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        expect(formatCodePointMarkdown(c['cp']! as int), c['markdown'],
            reason: 'cp ${c['cp']}');
      }
    });

    test('computeReason matches truth', () {
      for (final Object? raw in truth['reasons']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final Object? actual = computeReason(c['char']! as String, _reasonOptions());
        final Object? expected = c['reason'];
        if (expected == null) {
          expect(actual, isNull, reason: 'cp ${c['codePoint']}');
        } else {
          final Map<String, Object?> expectedMap = expected as Map<String, Object?>;
          expect(actual, isA<Map<String, Object?>>(),
              reason: 'cp ${c['codePoint']}');
          expect((actual! as Map<String, Object?>)['kind'], expectedMap['kind'],
              reason: 'cp ${c['codePoint']} kind');
        }
      }
    });

    test('decoration cache reuses entries per (hideInComments, hideInStrings)', () {
      final UnicodeHighlighterDecorations decorations =
          UnicodeHighlighterDecorations();
      final UnicodeHighlighterOptions shown = UnicodeHighlighterOptions(
        nonBasicASCII: true,
        ambiguousCharacters: true,
        invisibleCharacters: true,
        includeComments: true,
        includeStrings: true,
        allowedCodePoints: <int>[],
        allowedLocales: <String>[],
      );
      final UnicodeHighlighterOptions hidden = UnicodeHighlighterOptions(
        nonBasicASCII: true,
        ambiguousCharacters: true,
        invisibleCharacters: true,
        includeComments: false,
        includeStrings: false,
        allowedCodePoints: <int>[],
        allowedLocales: <String>[],
      );
      final UnicodeHighlightDecorationOptions first =
          decorations.getDecorationFromOptions(shown);
      final UnicodeHighlightDecorationOptions again =
          decorations.getDecorationFromOptions(shown);
      final UnicodeHighlightDecorationOptions second =
          decorations.getDecorationFromOptions(hidden);
      expect(identical(first, again), isTrue);
      expect(identical(first, second), isFalse);
      expect(first.hideInCommentTokens, isFalse);
      expect(second.hideInCommentTokens, isTrue);
      expect(first.description, 'unicode-highlight');
      expect(first.showIfCollapsed, isTrue);
      expect(decorations.cacheSize, 2);
    });

    test('shouldDecorateAllRanges mirrors `!info.hasMore`', () {
      expect(shouldDecorateAllRanges(false), isTrue);
      expect(shouldDecorateAllRanges(true), isFalse);
    });

    test('contribution id and action ids match the source', () {
      expect(UnicodeHighlighter.ID, 'editor.contrib.unicodeHighlighter');
      expect(disableHighlightingOfAmbiguousCharactersActionId,
          'editor.action.unicodeHighlight.disableHighlightingOfAmbiguousCharacters');
      expect(disableHighlightingInCommentsShortLabel,
          'Disable Highlight In Comments');
    });
  });
}
