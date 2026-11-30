// batch939 — replay of tool/ts2dart/_batch939_truth.json, recorded from the
// real `copyPasteController.ts` pure helpers (`isPasteAsEnabled`,
// `isSupportedPasteProvider`, `providerMatchesPreference`,
// `getInitialActiveEditIndex`).
//
// The Dart side drives the **real port** and compares every result.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/data_transfer.dart'
    show VSDataTransfer;
import 'package:semi_design_flutter/src/monaco/base/common/hierarchical_kind.dart'
    show HierarchicalKind;
import 'package:semi_design_flutter/src/monaco/editor/contrib/drop_or_paste_into/browser/copy_paste_controller.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch939_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _FakeProvider implements IDocumentPasteEditProvider {
  _FakeProvider({this.pasteMimeTypes, List<String>? kinds, required this.id})
      : providedPasteEditKinds =
            (kinds ?? <String>[]).map(HierarchicalKind.new).toList();

  @override
  final List<String>? pasteMimeTypes;

  @override
  final List<HierarchicalKind> providedPasteEditKinds;

  @override
  final String id;
}

class _FakeDataTransfer implements VSDataTransfer {
  _FakeDataTransfer(this._types);

  final List<String> _types;

  @override
  bool matches(String pattern) => _types.contains(pattern);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch939 copyPasteController (truth replay)', () {
    test('isPasteAsEnabled matches truth', () {
      final Map<String, Object?> pasteAs = <String, Object?>{
        'enabled': <String, Object?>{'enabled': true},
        'disabled': <String, Object?>{'enabled': false},
        'missing': <String, Object?>{},
      };
      for (final Object? raw in truth['pasteAs']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final bool actual = isPasteAsEnabled(_FakeEditor(pasteAs[name]));
        expect(actual, c['value'] ?? false, reason: name);
      }
    });

    test('isSupportedPasteProvider matches truth', () {
      final Map<String, _FakeProvider> providers =
          <String, _FakeProvider>{
        'mime-match-no-preference': _FakeProvider(
            pasteMimeTypes: <String>['text/plain'], kinds: <String>['a'], id: 'p1'),
        'mime-miss': _FakeProvider(
            pasteMimeTypes: <String>['text/html'], kinds: <String>['a'], id: 'p1'),
        'no-mime-types': _FakeProvider(kinds: <String>['a'], id: 'p1'),
        'only-matches': _FakeProvider(
            pasteMimeTypes: <String>['text/plain'], kinds: <String>['a.b'], id: 'p1'),
        'only-misses': _FakeProvider(
            pasteMimeTypes: <String>['text/plain'], kinds: <String>['c'], id: 'p1'),
        'preferences-matches': _FakeProvider(
            pasteMimeTypes: <String>['text/plain'], kinds: <String>['x.y'], id: 'p1'),
        'preferences-misses': _FakeProvider(
            pasteMimeTypes: <String>['text/plain'], kinds: <String>['z'], id: 'p1'),
        'provider-id-matches': _FakeProvider(
            pasteMimeTypes: <String>['text/plain'], kinds: <String>['z'], id: 'p9'),
        'provider-id-misses': _FakeProvider(
            pasteMimeTypes: <String>['text/plain'], kinds: <String>['z'], id: 'p9'),
      };
      final Map<String, PastePreference?> preferences =
          <String, PastePreference?>{
        'mime-match-no-preference': null,
        'mime-miss': null,
        'no-mime-types': null,
        'only-matches': PastePreference(only: HierarchicalKind('a')),
        'only-misses': PastePreference(only: HierarchicalKind('a')),
        'preferences-matches': PastePreference(preferences: <HierarchicalKind>[
          HierarchicalKind('q'),
          HierarchicalKind('x'),
        ]),
        'preferences-misses':
            PastePreference(preferences: <HierarchicalKind>[HierarchicalKind('q')]),
        'provider-id-matches': const PastePreference(providerId: 'p9'),
        'provider-id-misses': const PastePreference(providerId: 'p1'),
      };

      for (final Object? raw in truth['supported']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final bool actual = isSupportedPasteProvider(
          providers[name]!,
          _FakeDataTransfer(<String>['text/plain']),
          preferences[name],
        );
        expect(actual, c['supported'], reason: name);
      }
    });

    test('getInitialActiveEditIndex matches truth', () {
      // Every recorded case returns 0 (the source passes the whole config
      // object into `new HierarchicalKind(...)`, so nothing matches).
      final Map<String, Object?> configs = <String, Object?>{
        'no-config': null,
        'config-matches-second': <Object?>[<String, Object?>{'kind': 'b'}],
        'config-matches-nested': <Object?>[<String, Object?>{'kind': 'a'}],
        'config-no-match': <Object?>[<String, Object?>{'kind': 'zzz'}],
        'config-not-array': <String, Object?>{'kind': 'b'},
      };
      for (final Object? raw in truth['initialIndex']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final int actual = getInitialActiveEditIndex(
          _FakeConfigService(configs[name]),
          _FakeModel(),
          <DocumentPasteEditLike>[
            DocumentPasteEditLike(kind: HierarchicalKind('a')),
            DocumentPasteEditLike(kind: HierarchicalKind('b')),
          ],
        );
        expect(actual, c['value'], reason: name);
      }
    });

    test('contribution id and command ids match the source', () {
      expect(CopyPasteController.ID,
          'editor.contrib.copyPasteActionController');
      expect(changePasteTypeCommandId, 'editor.changePasteType');
      expect(pasteAsPreferenceConfig, 'editor.pasteAs.preferences');
      expect(pasteWidgetVisibleCtxKey, 'pasteWidgetVisible');
      expect(vscodeClipboardMime, 'application/vnd.code.copymetadata');
    });
  });
}

class _FakeEditor {
  _FakeEditor(this._pasteAs);

  final Object? _pasteAs;

  Object? getOption(Object option) => _pasteAs;
}

class _FakeConfigService {
  _FakeConfigService(this._value);

  final Object? _value;

  Object? getValue(String key, [Object? options]) => _value;
}

class _FakeModel {
  Object get uri => 'file:///a.ts';
}
