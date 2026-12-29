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

  test('standalone options are generated and kept separate', () {
    final List<Map<String, Object?>> standaloneEntries = <Map<String, Object?>>[
      for (final Object? entry
          in reference['standaloneOptions']! as List<Object?>)
        entry! as Map<String, Object?>,
    ];
    final List<String> expectedKeys = <String>[
      'maxTokenizationLineLength',
      'suggest.fitWidthToDetails',
    ];
    expect(
      standaloneEntries.map((Map<String, Object?> e) => e['key']).toList(),
      expectedKeys,
    );
    expect(monacoStandaloneOptionSpecs, hasLength(2));
    expect(
      monacoStandaloneOptionSpecs
          .map((MonacoOptionSpec spec) => spec.key)
          .toList(),
      expectedKeys,
    );
    for (final Map<String, Object?> entry in standaloneEntries) {
      final String key = entry['key']! as String;
      final MonacoOptionSpec? spec = monacoStandaloneOptionSpecByKey[key];
      expect(spec, isNotNull, reason: key);
      expect(spec!.type, entry['type'], reason: key);
      expect(spec.defaultValue, entry['default'], reason: key);
      expect(spec.status.name, entry['status'], reason: key);
      expect(spec.note, entry['note'], reason: key);
      // Standalone specs must not leak into the 180 EditorOption keys or the
      // 7 model-level keys.
      expect(monacoOptionSpecByKey.containsKey(key), isFalse, reason: key);
      expect(
        monacoModelOptionSpecs.any((MonacoOptionSpec m) => m.key == key),
        isFalse,
        reason: key,
      );
    }
    expect(
      monacoStandaloneOptionSpecByKey['maxTokenizationLineLength']!
          .defaultValue,
      20000,
    );
    expect(
      monacoStandaloneOptionSpecByKey['maxTokenizationLineLength']!.status,
      MonacoOptionStatus.partial,
    );
    expect(
      monacoStandaloneOptionSpecByKey['suggest.fitWidthToDetails']!
          .defaultValue,
      false,
    );
    expect(
      monacoStandaloneOptionSpecByKey['suggest.fitWidthToDetails']!.status,
      MonacoOptionStatus.implemented,
    );
    // wave154: `editor.stablePeek` is a configuration-schema key, not one of
    // the 180 `EditorOption` keys and not a standalone construction option.
    final List<Map<String, Object?>> configEntries = <Map<String, Object?>>[
      for (final Object? entry
          in reference['configSchemaOptions']! as List<Object?>)
        entry! as Map<String, Object?>,
    ];
    expect(
      configEntries.map((Map<String, Object?> e) => e['key']).toList(),
      <String>['stablePeek'],
    );
    expect(monacoConfigOptionSpecs, hasLength(1));
    final MonacoOptionSpec spec = monacoConfigOptionSpecs.single;
    expect(spec.key, 'stablePeek');
    expect(configEntries.single['type'], 'boolean');
    expect(spec.type, 'boolean');
    expect(configEntries.single['default'], isFalse);
    expect(spec.defaultValue, isFalse);
    expect(configEntries.single['status'], 'implemented');
    expect(spec.status, MonacoOptionStatus.implemented);
    expect(spec.note, configEntries.single['note']);
    expect(monacoConfigOptionSpecByKey['stablePeek'], same(spec));
    // Folded into the shared key lookup, but absent from the three other
    // groups so a regeneration cannot move it into the 180-key defaults.
    expect(monacoOptionSpecByKey['stablePeek'], same(spec));
    expect(
      monacoOptionSpecs.any((MonacoOptionSpec s) => s.key == 'stablePeek'),
      isFalse,
    );
    expect(
      monacoModelOptionSpecs.any((MonacoOptionSpec s) => s.key == 'stablePeek'),
      isFalse,
    );
    expect(
      monacoStandaloneOptionSpecs.any(
        (MonacoOptionSpec s) => s.key == 'stablePeek',
      ),
      isFalse,
    );
    expect(configEntries, hasLength(monacoConfigOptionSpecs.length));

    // 180 editor + 7 model + 2 standalone + 1 config-schema = 190 registry
    // specs.
    expect(
      monacoOptionSpecs.length +
          monacoModelOptionSpecs.length +
          monacoStandaloneOptionSpecs.length +
          monacoConfigOptionSpecs.length,
      190,
    );
  });

  test('generated docs and registry metadata stay in sync', () {
    for (final Map<String, Object?> entry in entries) {
      final String key = entry['key']! as String;
      final MonacoOptionSpec spec = monacoOptionSpecByKey[key]!;
      expect(spec.status.name, entry['status'], reason: key);
      expect(spec.note, entry['note'] ?? '', reason: key);
    }
    for (final Object? raw in reference['modelOptions']! as List<Object?>) {
      final Map<String, Object?> entry = raw! as Map<String, Object?>;
      final String key = entry['key']! as String;
      final MonacoOptionSpec spec = monacoModelOptionSpecs.singleWhere(
        (MonacoOptionSpec candidate) => candidate.key == key,
      );
      expect(spec.status.name, entry['status'], reason: key);
      expect(spec.note, entry['note'] ?? '', reason: key);
    }
    for (final Object? raw
        in reference['configSchemaOptions']! as List<Object?>) {
      final Map<String, Object?> entry = raw! as Map<String, Object?>;
      final String key = entry['key']! as String;
      final MonacoOptionSpec spec = monacoConfigOptionSpecByKey[key]!;
      expect(spec.status.name, entry['status'], reason: key);
      expect(spec.note, entry['note'] ?? '', reason: key);
    }
  });

  test('status totals reconcile across the 190 registry specs', () {
    int count(Iterable<MonacoOptionSpec> specs, MonacoOptionStatus status) =>
        specs.where((MonacoOptionSpec spec) => spec.status == status).length;
    int implemented(Iterable<MonacoOptionSpec> specs) =>
        count(specs, MonacoOptionStatus.implemented);
    int partial(Iterable<MonacoOptionSpec> specs) =>
        count(specs, MonacoOptionStatus.partial);
    int exceptions(Iterable<MonacoOptionSpec> specs) =>
        count(specs, MonacoOptionStatus.explicitException);

    // 180 editor options: 92 implemented / 13 partial / 75 exceptions.
    expect(implemented(monacoOptionSpecs), 92);
    expect(partial(monacoOptionSpecs), 13);
    expect(exceptions(monacoOptionSpecs), 75);
    // 7 model-level options: 4 implemented / 1 partial / 2 exceptions.
    expect(implemented(monacoModelOptionSpecs), 4);
    expect(partial(monacoModelOptionSpecs), 1);
    expect(exceptions(monacoModelOptionSpecs), 2);
    // 2 standalone options: 1 implemented / 1 partial / 0 exceptions.
    expect(implemented(monacoStandaloneOptionSpecs), 1);
    expect(partial(monacoStandaloneOptionSpecs), 1);
    expect(exceptions(monacoStandaloneOptionSpecs), 0);
    // 1 config-schema option: 1 implemented / 0 partial / 0 exceptions.
    expect(implemented(monacoConfigOptionSpecs), 1);
    expect(partial(monacoConfigOptionSpecs), 0);
    expect(exceptions(monacoConfigOptionSpecs), 0);

    final List<MonacoOptionSpec> all = <MonacoOptionSpec>[
      ...monacoOptionSpecs,
      ...monacoModelOptionSpecs,
      ...monacoStandaloneOptionSpecs,
      ...monacoConfigOptionSpecs,
    ];
    expect(all, hasLength(190));
    expect(implemented(all), 98);
    expect(partial(all), 15);
    expect(exceptions(all), 77);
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
      'renderLineHighlightOnlyWhenFocus',
      'renderFinalNewline',
      'rulers',
      'wordWrap',
      'fontSize',
      'matchBrackets',
      'quickSuggestions',
      'inlineSuggest',
      'suggestSelection',
      'snippetSuggestions',
      // wave136: metadata cleanup — these were wired in earlier waves but the
      // registry still claimed they were value-only exceptions.
      'overtypeOnPaste',
      'autoIndentOnPaste',
      'autoIndentOnPasteWithinString',
      'autoClosingComments',
      'autoClosingDelete',
      'comments',
      'copyWithSyntaxHighlighting',
      // wave169: banner/hover/exclude commands/locale auto-detect all wired.
      'unicodeHighlight',
      // wave170: block opposite/glyph widths and fold hover modes verified.
      'cursorStyle',
      'showFoldingControls',
      // wave173: ClickLinkGesture state machine + middle-click action wired.
      'mouseMiddleClickAction',
      // wave174: inlay definition click opens peek per option.
      'definitionLinkOpensInPeek',
    ]) {
      expect(implemented, contains(key), reason: key);
    }
    final Set<String> partial = <String>{
      for (final MonacoOptionSpec spec in monacoOptionSpecs)
        if (spec.status == MonacoOptionStatus.partial) spec.key,
    };
    for (final String key in <String>[
      'bracketPairGuides',
      'find',
      'inlayHints',
      'lineNumbers',
      'minimap',
      'tabCompletion',
      'scrollbar',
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
