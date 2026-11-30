// batch929 — replay of tool/ts2dart/_batch929_truth.json, recorded from the
// real `inlayHintsController.ts` `fixSpace`, `InlayHintsCache._key` and
// `RenderedInlayHintLabelPart.part`.
//
// The Dart side drives the **real port** and compares every field.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inlay_hints/browser/inlay_hints.dart'
    show InlayHintAnchor, InlayHintItem;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inlay_hints/browser/inlay_hints_controller.dart'
    show InlayHintsCache, RenderedInlayHintLabelPart, fixSpace;

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch929_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _FakeModel {
  _FakeModel(this.uriString, this.version);

  final String uriString;
  final int version;

  Object get uri => _FakeUri(uriString);

  int getVersionId() => version;
}

class _FakeUri {
  _FakeUri(this._value);

  final String _value;

  @override
  String toString() => _value;
}

/// `InlayHintItem` needs a hint, anchor and provider; only `hint.label` is read.
InlayHintItem _itemWithLabel(Object label) => InlayHintItem(
      <String, Object?>{'label': label},
      InlayHintAnchor(Range(1, 1, 1, 1), 'after'),
      <String, Object?>{},
    );

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch929 inlayHintsController (truth replay)', () {
    test('fixSpace matches truth', () {
      for (final Object? raw in truth['fixSpace']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        expect(fixSpace(c['input']! as String), c['output'],
            reason: c['name'] as String);
      }
    });

    test('InlayHintsCache key matches truth', () {
      final Map<String, _FakeModel> models = <String, _FakeModel>{
        'file-uri': _FakeModel('file:///a.ts', 3),
        'untitled': _FakeModel('untitled:Untitled-1', 1),
        'version-bump': _FakeModel('file:///a.ts', 4),
      };
      for (final Object? raw in truth['cacheKey']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        expect(InlayHintsCache.keyForTest(models[name]!), c['key'],
            reason: name);
      }
    });

    test('cache stores and retrieves per (uri, version)', () {
      final InlayHintsCache cache = InlayHintsCache();
      final _FakeModel v1 = _FakeModel('file:///a.ts', 1);
      final _FakeModel v2 = _FakeModel('file:///a.ts', 2);
      final List<InlayHintItem> items = <InlayHintItem>[_itemWithLabel('x')];
      cache.set(v1, items);
      expect(cache.get(v1), items);
      // A version bump is a different key.
      expect(cache.get(v2), isNull);
      expect(cache.size, greaterThanOrEqualTo(1));
    });

    test('RenderedInlayHintLabelPart.part matches truth', () {
      final List<InlayHintItem> stringItems = <InlayHintItem>[_itemWithLabel('foo')];
      final List<InlayHintItem> arrayItems = <InlayHintItem>[
        _itemWithLabel(<Object?>[
          <String, Object?>{'label': 'a'},
          <String, Object?>{'label': 'b'},
        ]),
      ];
      final Map<String, (List<InlayHintItem>, int)> cases =
          <String, (List<InlayHintItem>, int)>{
        'string-label': (stringItems, 0),
        'array-label-0': (arrayItems, 0),
        'array-label-1': (arrayItems, 1),
      };
      for (final Object? raw in truth['labelPart']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final (List<InlayHintItem>, int) entry = cases[name]!;
        final Map<String, Object?> actual =
            RenderedInlayHintLabelPart(entry.$1.first, entry.$2).part;
        final Map<String, Object?> expected =
            c['part']! as Map<String, Object?>;
        expect(actual['label'], expected['label'], reason: name);
      }
    });
  });
}
