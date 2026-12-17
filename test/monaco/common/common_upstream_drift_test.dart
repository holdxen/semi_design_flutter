// Anti-drift guard for `test/monaco/common/` (MON-CORE-21 evidence).
//
// Checks three things:
//   1. `UPSTREAM_MAPPING.json` is well-formed: non-empty, unique Dart targets,
//      and every mapped upstream test file is classified `DIRECT` in the
//      CORE-21 corpus (`test/monaco/audit_core/CORE21_TEST_CORPUS.json`) at the
//      same upstream commit.
//   2. Every mapped Dart test file and every quoted `lib/` target exists.
//   3. If the local VS Code checkout exists, every mapped upstream test source
//      exists and still declares the mapped `suite('...')` names. This makes the
//      mapping claim falsifiable against the real upstream source, not just
//      against this repository.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String _mappingPath = 'test/monaco/common/UPSTREAM_MAPPING.json';
const String _corpusPath = 'test/monaco/audit_core/CORE21_TEST_CORPUS.json';
const String _upstreamTestSubdir = 'src/vs/editor/test';

Map<String, dynamic> _readJson(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

List<Map<String, dynamic>> _entries(Map<String, dynamic> mapping) =>
    (mapping['entries'] as List<dynamic>).cast<Map<String, dynamic>>();

void main() {
  final Map<String, dynamic> mapping = _readJson(_mappingPath);
  final List<Map<String, dynamic>> entries = _entries(mapping);

  group('test/monaco/common mapping drift', () {
    test('mapping shape is well-formed', () {
      expect(mapping['schemaVersion'], 1);
      expect(mapping['upstreamRepo'], 'microsoft/vscode');
      expect(mapping['upstreamCommit'], isNotEmpty);
      expect(mapping['upstreamTestRoot'], _upstreamTestSubdir);
      expect(entries, isNotEmpty);

      final Set<String> dartFiles = <String>{};
      final Set<String> upstreamFiles = <String>{};
      for (final Map<String, dynamic> entry in entries) {
        expect(entry['upstreamFile'], isA<String>());
        expect(entry['dartFile'], isA<String>());
        expect(entry['libTargets'], isA<List<dynamic>>());
        expect(entry['upstreamSuites'], isA<List<dynamic>>());
        expect(entry['upstreamCasesPorted'], isA<int>());
        expect(entry['upstreamCasesSkipped'], isA<int>());

        final String upstreamFile = entry['upstreamFile'] as String;
        final String dartFile = entry['dartFile'] as String;
        expect(upstreamFile, startsWith('common/'));
        expect(upstreamFile, endsWith('.test.ts'));
        expect(dartFile, startsWith('test/monaco/common/'));
        expect(dartFile, endsWith('.dart'));
        expect(upstreamFiles.add(upstreamFile), isTrue,
            reason: 'duplicate upstreamFile $upstreamFile');
        expect(dartFiles.add(dartFile), isTrue,
            reason: 'duplicate dartFile $dartFile');
        expect((entry['libTargets'] as List<dynamic>), isNotEmpty);
        expect((entry['upstreamSuites'] as List<dynamic>), isNotEmpty);
      }
    });

    test('baseline commit matches the CORE-21 corpus provenance', () {
      if (!File(_corpusPath).existsSync()) {
        // Corpus lives in a sibling evidence directory; missing it is not a
        // mapping failure.
        return;
      }
      final Map<String, dynamic> corpus = _readJson(_corpusPath);
      final Map<String, dynamic> upstream =
          corpus['upstream'] as Map<String, dynamic>;
      // The corpus stores the plain checkout name (`vscode`); the mapping may
      // also spell it as `microsoft/vscode`.
      expect(upstream['repo'], anyOf('vscode', 'microsoft/vscode'));
      expect(upstream['commit'], mapping['upstreamCommit'],
          reason: 'mapping commit must equal the audited CORE-21 corpus commit');
      expect(upstream['path'], _upstreamTestSubdir);
    });

    test('every mapped upstream file is a DIRECT test file in the corpus', () {
      if (!File(_corpusPath).existsSync()) {
        return;
      }
      final Map<String, dynamic> corpus = _readJson(_corpusPath);
      final Map<String, Map<String, dynamic>> byPath =
          <String, Map<String, dynamic>>{
        for (final dynamic raw in corpus['files'] as List<dynamic>)
          (raw as Map<String, dynamic>)['path'] as String: raw,
      };

      for (final Map<String, dynamic> entry in entries) {
        final String upstreamPath =
            '$_upstreamTestSubdir/${entry['upstreamFile']}';
        final Map<String, dynamic>? record = byPath[upstreamPath];
        expect(record, isNotNull,
            reason: '$upstreamPath is not listed in CORE21_TEST_CORPUS.json');
        expect(record!['kind'], 'test',
            reason: '$upstreamPath should be a test file');
        expect(record['portability'], 'DIRECT',
            reason: '$upstreamPath must stay DIRECT to remain portable');
      }
    });

    test('every mapped Dart test file and lib target exists', () {
      for (final Map<String, dynamic> entry in entries) {
        final String dartFile = entry['dartFile'] as String;
        expect(File(dartFile).existsSync(), isTrue,
            reason: 'missing Dart test $dartFile');
        for (final dynamic target in entry['libTargets'] as List<dynamic>) {
          expect(File(target as String).existsSync(), isTrue,
              reason: 'missing lib target $target for $dartFile');
        }
      }
    });

    test('upstream checkout: mapped sources exist and declare the suites',
        () {
      final String? home = Platform.environment['HOME'];
      if (home == null) return;
      final Directory upstreamTest =
          Directory('$home/Documents/Code/Html/vscode/$_upstreamTestSubdir');
      if (!upstreamTest.existsSync()) return;

      for (final Map<String, dynamic> entry in entries) {
        final File source =
            File('${upstreamTest.path}/${entry['upstreamFile']}');
        expect(source.existsSync(), isTrue,
            reason: 'mapped upstream source is missing: ${source.path}');
        final String content = source.readAsStringSync();
        for (final dynamic suite in entry['upstreamSuites'] as List<dynamic>) {
          expect(content, contains("suite('$suite'"),
              reason: '${source.path} no longer declares suite($suite)');
        }
      }
    });
  });
}
