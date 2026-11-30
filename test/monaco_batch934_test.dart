// batch934 — replay of tool/ts2dart/_batch934_truth.json, recorded from the
// real `inlayHintsHover.ts` `computeAsync` message assembly.
//
// The Dart side drives the **real port** and compares the emitted markdown
// values and ordinals.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inlay_hints/browser/inlay_hints.dart'
    show InlayHintAnchor, InlayHintItem;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inlay_hints/browser/inlay_hints_controller.dart'
    show RenderedInlayHintLabelPart;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inlay_hints/browser/inlay_hints_hover.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch934_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

InlayHintItem _item(Map<String, Object?> hint) => InlayHintItem(
      hint,
      InlayHintAnchor(Range(1, 1, 1, 3), 'after'),
      <String, Object?>{},
    );

/// `RenderedInlayHintLabelPart.part` reads `label`; the hover assembly reads
/// `part.part['tooltip'|'location'|'command']`, so the item label is the part
/// map itself for array labels.
RenderedInlayHintLabelPart _partFor(
    Map<String, Object?> hint, Map<String, Object?> labelPart) {
  final InlayHintItem item = _item(<String, Object?>{
    ...hint,
    'label': <Object?>[labelPart],
  });
  return RenderedInlayHintLabelPart(item, 0);
}

/// Decodes the source rendering's HTML entities / markdown escapes so the
/// comparison is about the message text rather than `appendText`'s encoding.
String _normalize(String value) => value
    .replaceAll('&nbsp;', ' ')
    .replaceAllMapped(RegExp(r'\\(.)'), (Match m) => m.group(1)!)
    .replaceAll('\\+', '+');

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch934 inlayHintsHover (truth replay)', () {
    test('computeAsync message assembly matches truth', () {
      final Map<String, (Map<String, Object?>, Map<String, Object?>, bool, bool)>
          cases =
          <String, (Map<String, Object?>, Map<String, Object?>, bool, bool)>{
        'string-tooltip': (
          <String, Object?>{'tooltip': 'plain tip'},
          <String, Object?>{},
          false,
          false,
        ),
        // The truth harness passes a markdown-object tooltip; the port's
        // `IMarkdownString` carrier is any object with `value`/`isTrusted`.
        'markdown-tooltip-object': (
          <String, Object?>{
            'tooltip': <String, Object?>{'value': 'md tip', 'isTrusted': true}
          },
          <String, Object?>{},
          false,
          false,
        ),
        'dbl-click-hint': (
          <String, Object?>{'textEdits': <Object?>[<String, Object?>{}]},
          <String, Object?>{},
          false,
          false,
        ),
        'label-part-tooltip': (
          <String, Object?>{},
          <String, Object?>{'tooltip': 'part tip'},
          false,
          false,
        ),
        'location-only': (
          <String, Object?>{},
          <String, Object?>{'location': <String, Object?>{'uri': 'file:///b.ts'}},
          false,
          false,
        ),
        'location-only-meta': (
          <String, Object?>{},
          <String, Object?>{'location': <String, Object?>{'uri': 'file:///b.ts'}},
          true,
          true,
        ),
        'location-and-command': (
          <String, Object?>{},
          <String, Object?>{
            'location': <String, Object?>{'uri': 'file:///b.ts'},
            'command': <String, Object?>{'id': 'c.x', 'title': 'Do X'},
          },
          true,
          false,
        ),
        'command-only': (
          <String, Object?>{},
          <String, Object?>{
            'command': <String, Object?>{'id': 'c.y', 'title': 'Do Y'}
          },
          false,
          false,
        ),
        'nothing': (<String, Object?>{}, <String, Object?>{}, false, false),
      };

      for (final Object? raw in truth['cases']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final (Map<String, Object?>, Map<String, Object?>, bool, bool) entry =
            cases[name]!;

        final List<InlayHintsHoverMessage> actual =
            computeInlayHintsHoverMessages(
          part: _partFor(entry.$1, entry.$2),
          useMetaKey: entry.$3,
          anchorRange: Range(1, 1, 1, 3),
          isMacOverride: entry.$4,
        );

        final List<Map<String, Object?>> expected =
            (c['messages']! as List<Object?>).cast<Map<String, Object?>>();
        expect(actual.length, expected.length,
            reason: '$name message count');
        for (int i = 0; i < expected.length; i++) {
          // `MarkdownString.appendText` in the source converts spaces to
          // `&nbsp;` and escapes markdown punctuation. Compare the decoded
          // text so the assertion targets this file's logic, not rendering.
          expect(_normalize(actual[i].contents.value),
              _normalize(expected[i]['value']! as String),
              reason: '$name[$i].value');
          expect(actual[i].ordinal, expected[i]['ordinal'],
              reason: '$name[$i].ordinal');
        }
      }
    });

    test('hover ordinal and helper ordinals match the source', () {
      expect(InlayHintsHover(editor: <String, Object?>{}).hoverOrdinal, 6);
      expect(inlayHintsProviderHoverOrdinal(0), 2);
      expect(inlayHintsProviderHoverOrdinal(3), 5);
    });
  });
}
