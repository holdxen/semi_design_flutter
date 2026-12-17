import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/options_registry.dart';

import 'reference.dart';

bool _same(Object? a, Object? b) {
  if (a is num && b is num) return a == b;
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (!_same(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final Object? key in a.keys) {
      if (!b.containsKey(key) || !_same(a[key], b[key])) return false;
    }
    return true;
  }
  return a == b;
}

void main() {
  // The captured reference comes from the macOS standalone build.
  setUpAll(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
  });
  tearDownAll(() {
    debugDefaultTargetPlatformOverride = null;
  });

  final Map<String, Object?> reference = loadReference('options.json');
  final List<Map<String, Object?>> entries = <Map<String, Object?>>[
    for (final Object? entry in reference['options']! as List<Object?>)
      entry! as Map<String, Object?>,
  ];

  test('the registry covers all 180 upstream option keys', () {
    expect(entries, hasLength(180));
    expect(monacoOptionSpecs, hasLength(180));
    expect(
      monacoOptionSpecs.map((MonacoOptionSpec spec) => spec.key).toSet(),
      entries.map((Map<String, Object?> entry) => entry['key']).toSet(),
    );
  });

  test('model-level options are registered separately', () {
    final List<Map<String, Object?>> modelEntries = <Map<String, Object?>>[
      for (final Object? entry in reference['modelOptions']! as List<Object?>)
        entry! as Map<String, Object?>,
    ];
    expect(monacoModelOptionSpecs, hasLength(modelEntries.length));
    expect(
      monacoModelOptionSpecs.map((MonacoOptionSpec spec) => spec.key).toSet(),
      modelEntries.map((Map<String, Object?> entry) => entry['key']).toSet(),
    );
    for (final Map<String, Object?> entry in modelEntries) {
      final MonacoOptionSpec spec = monacoModelOptionSpecs.firstWhere(
        (MonacoOptionSpec candidate) => candidate.key == entry['key'],
      );
      expect(
        spec.defaultValue,
        entry['default'],
        reason: entry['key'] as String,
      );
      expect(spec.note, isNotEmpty, reason: entry['key'] as String);
    }
  });

  test('every key has a status and matches the captured default', () {
    final MonacoEditorOptions local = MonacoEditorOptions.defaults;
    for (final Map<String, Object?> entry in entries) {
      final String key = entry['key']! as String;
      final MonacoOptionSpec? spec = monacoOptionSpecByKey[key];
      expect(spec, isNotNull, reason: key);
      expect(
        _same(local.optionValue(key), entry['default']),
        isTrue,
        reason:
            'default mismatch for $key: '
            'local=${local.optionValue(key)} upstream=${entry['default']}',
      );
      expect(_same(spec!.defaultValue, entry['default']), isTrue, reason: key);
    }
  });

  test('full and partial option coverage is reported honestly', () {
    final Set<String> implemented = <String>{
      for (final MonacoOptionSpec spec in monacoOptionSpecs)
        if (spec.status == MonacoOptionStatus.implemented) spec.key,
    };
    expect(implemented.length, greaterThanOrEqualTo(40));
    for (final String key in <String>[
      'wordSeparators',
      'multiCursorModifier',
      'cursorBlinking',
      'cursorWidth',
      'folding',
      'foldingMaximumRegions',
      'parameterHints',
      'ariaLabel',
      'domReadOnly',
      'readOnlyMessage',
      'renderLineHighlight',
      'wordWrap',
      'fontSize',
      'matchBrackets',
      'quickSuggestions',
      'inlineSuggest',
      'suggestSelection',
      'snippetSuggestions',
    ]) {
      expect(implemented, contains(key), reason: key);
    }
    final Set<String> partial = <String>{
      for (final MonacoOptionSpec spec in monacoOptionSpecs)
        if (spec.status == MonacoOptionStatus.partial) spec.key,
    };
    for (final String key in <String>[
      'bracketPairGuides',
      'cursorStyle',
      'find',
      'inlayHints',
      'lineNumbers',
      'minimap',
      'tabCompletion',
      'rulers',
      'scrollbar',
      'showFoldingControls',
      'stickyScroll',
      'suggest',
    ]) {
      expect(partial, contains(key), reason: key);
    }
    // Every explicit exception must say why instead of being silently ignored.
    for (final MonacoOptionSpec spec in monacoOptionSpecs) {
      if (spec.status == MonacoOptionStatus.explicitException) {
        expect(spec.note, isNotEmpty, reason: spec.key);
      }
    }
    // Every implemented or partial key names its validation/coverage source.
    for (final Map<String, Object?> entry in entries) {
      if (entry['status'] == 'implemented' || entry['status'] == 'partial') {
        expect(
          entry['coveredBy'],
          isNot(startsWith('—')),
          reason: '${entry['key']} must name a covering test',
        );
      }
    }
  });

  test('option value validation clamps out-of-range inputs', () {
    final MonacoEditorOptions options = MonacoEditorOptions(
      fontSize: 1,
      lineHeight: 999,
      letterSpacing: 99,
      wordWrapColumn: 0,
      tabSize: -3,
      zoomLevel: 99,
      paddingTop: -2,
      paddingBottom: -3,
    );
    expect(options.fontSize, 6);
    expect(options.lineHeight, 150);
    expect(options.letterSpacing, 20);
    expect(options.wordWrapColumn, 1);
    expect(options.tabSize, 1);
    expect(options.zoomLevel, 20);
    expect(options.paddingTop, 0);
    expect(options.paddingBottom, 0);
  });

  test(
    'explicit-exception options can be stored without being silently lost',
    () {
      final MonacoEditorOptions options = MonacoEditorOptions(
        extraOptions: const <String, Object?>{'smoothScrolling': true},
      );
      expect(options.optionValue('smoothScrolling'), isTrue);
      expect(options.optionValue('inertialScroll'), isFalse);
    },
  );
}
