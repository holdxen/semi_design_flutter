// batch923 — replay of tool/ts2dart/_batch923_truth.json, recorded from the
// real `links.ts` `getHoverMessage` (with stubbed `nls` / `platform`).
//
// The Dart side drives the **real port** and compares the rendered markdown.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show IRange, Range;
import 'package:semi_design_flutter/src/monaco/editor/contrib/links/browser/get_links.dart'
    show ILink;
import 'package:semi_design_flutter/src/monaco/base/common/html_content.dart'
    show MarkdownString;
import 'package:semi_design_flutter/src/monaco/editor/contrib/links/browser/links.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch923_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

/// The truth harness's `mkLink(url, tooltip)` uses a url whose `toString()`
/// returns the string; `Link.url` here is that same string carrier.
ILink _mkLink(String? url, [String? tooltip]) =>
    ILink(Range(1, 1, 1, 5), url, tooltip);

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch923 links getHoverMessage (truth replay)', () {
    test('getHoverMessage matches truth', () {
      final Map<String, ILink> links = <String, ILink>{
        'plain-url-meta': _mkLink('https://example.com/a b'),
        'plain-url-alt': _mkLink('https://example.com'),
        'plain-url-mac-meta': _mkLink('https://example.com'),
        'command-url': _mkLink('command:my.command?id=1'),
        'command-url-with-tooltip': _mkLink('command:other.cmd', 'Run it'),
        'no-url': _mkLink(null, 'Hint only'),
        'no-url-no-tooltip': _mkLink(null),
      };

      for (final Object? raw in truth['cases']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final MarkdownString actual = getHoverMessage(
          links[name]!,
          c['useMetaKey']! as bool,
          isMacOverride: c['isMac']! as bool,
        );
        expect(actual.value, c['value'], reason: name);
      }
    });

    test('decoration options carry the hover message and its copy content', () {
      final ILink link = _mkLink('command:my.command?id=1');
      final Map<String, Object?> decoration =
          LinkOccurrence.decoration(link, true);
      expect(decoration['range'], isA<IRange>());
      final LinkDecorationOptions options =
          decoration['options']! as LinkDecorationOptions;
      expect(options.description, 'detected-link');
      expect(options.inlineClassName, 'detected-link');
      expect(options.collapseOnReplaceEdit, isTrue);
      expect(options.hoverMessage, isNotNull);
      expect(options.hoverMessageCopyContent, link.url?.toString());
    });

    test('active decoration switches description and class', () {
      final ILink link = _mkLink('https://example.com');
      final _RecordingAccessor changeAccessor = _RecordingAccessor();
      LinkOccurrence(link, 'dec-1').activate(changeAccessor, false);
      final LinkDecorationOptions? applied = changeAccessor.lastOptions;
      expect(applied, isNotNull);
      expect(applied!.description, 'detected-link-active');
      expect(applied.inlineClassName, 'detected-link-active');
    });

    test('LinkDetector id matches the source', () {
      expect(LinkDetector.ID, 'editor.linkDetector');
    });
  });
}

class _RecordingAccessor {
  LinkDecorationOptions? lastOptions;

  void changeDecorationOptions(String id, LinkDecorationOptions options) {
    lastOptions = options;
  }
}
