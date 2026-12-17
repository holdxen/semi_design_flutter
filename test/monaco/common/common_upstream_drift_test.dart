// Anti-drift guard for `test/monaco/common/` (MON-CORE-21 evidence).
//
// Checks five things:
//   1. `UPSTREAM_MAPPING.json` is well-formed: non-empty, unique Dart targets,
//      and every mapped upstream test file is classified `DIRECT` in the
//      CORE-21 corpus (`test/monaco/audit_core/CORE21_TEST_CORPUS.json`) at the
//      same upstream commit.
//   2. Every mapped Dart test file and every quoted `lib/` target exists.
//   3. If the local VS Code checkout exists, every mapped upstream test source
//      exists and still declares the mapped `suite('...')` names. This makes the
//      mapping claim falsifiable against the real upstream source, not just
//      against this repository.
//   4. Every `*_upstream_test.dart` file in this directory is mapped (no orphan
//      evidence files), and the per-file ported/skipped counts do not claim
//      more upstream cases than the Dart file has `test(...)` declarations.
//   5. The machine-readable totals marker in `README.md`
//      (`<!-- common-totals: ... -->`) agrees with the mapping entry count, the
//      summed case counts, and the actual Dart test/skip declarations on disk.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String _mappingPath = 'test/monaco/common/UPSTREAM_MAPPING.json';
const String _corpusPath = 'test/monaco/audit_core/CORE21_TEST_CORPUS.json';
const String _readmePath = 'test/monaco/common/README.md';
const String _upstreamTestSubdir = 'src/vs/editor/test';
const String _dartDir = 'test/monaco/common';

final RegExp _testDecl = RegExp(r'^\s*test\(', multiLine: true);
final RegExp _readmeTotals = RegExp(
    r'<!-- common-totals: files=(\d+) ported=(\d+) skipped=(\d+) '
    r'outOfScope=(\d+) dartTests=(\d+) dartSkips=(\d+) -->');

int _count(String source, RegExp pattern) =>
    pattern.allMatches(source).length;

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

    test('every upstream-derived Dart file is mapped, counts match the file',
        () {
      final Directory dir = Directory(_dartDir);
      final Set<String> dartFilesOnDisk = <String>{
        for (final FileSystemEntity entity in dir.listSync())
          if (entity is File && entity.path.endsWith('_upstream_test.dart'))
            entity.path,
      };
      expect(dartFilesOnDisk, isNotEmpty);

      final Set<String> mappedDartFiles = <String>{
        for (final Map<String, dynamic> entry in entries)
          entry['dartFile'] as String,
      };
      // Every oracle-derived file must be claimed by exactly one entry; the
      // drift guard itself is named `*_drift_test.dart` and is not listed.
      expect(dartFilesOnDisk, mappedDartFiles);

      for (final Map<String, dynamic> entry in entries) {
        final String source =
            File(entry['dartFile'] as String).readAsStringSync();
        final int testCount = _count(source, _testDecl);
        final int ported = entry['upstreamCasesPorted'] as int;
        final int skipped = entry['upstreamCasesSkipped'] as int;
        final int outOfScope =
            (entry['outOfScopeCases'] as int?) ?? 0;
        expect(ported, greaterThan(0),
            reason: '${entry['upstreamFile']} claims no ported case');
        // One upstream case may be split into several finer-grained Dart
        // tests (e.g. cursorColumns), but never collapsed into fewer.
        expect(ported, lessThanOrEqualTo(testCount),
            reason: '${entry['dartFile']} declares $testCount test(s) but '
                'claims $ported ported upstream case(s)');
        expect(ported + skipped + outOfScope, greaterThan(0));
      }
    });

    test('README totals marker agrees with the mapping and the Dart files',
        () {
      final String readme = File(_readmePath).readAsStringSync();
      final RegExpMatch? match = _readmeTotals.firstMatch(readme);
      expect(match, isNotNull,
          reason: 'README.md must contain the machine-readable totals marker '
              '`<!-- common-totals: files=... ported=... skipped=... '
              'outOfScope=... dartTests=... dartSkips=... -->`');

      final int filesDeclared = int.parse(match!.group(1)!);
      final int portedDeclared = int.parse(match.group(2)!);
      final int skippedDeclared = int.parse(match.group(3)!);
      final int outOfScopeDeclared = int.parse(match.group(4)!);
      final int dartTestsDeclared = int.parse(match.group(5)!);
      final int dartSkipsDeclared = int.parse(match.group(6)!);

      expect(filesDeclared, entries.length,
          reason: 'README files= must equal the mapping entry count');
      expect(portedDeclared,
          entries.fold<int>(
              0, (int sum, Map<String, dynamic> e) => sum + (e['upstreamCasesPorted'] as int)),
          reason: 'README ported= must equal the summed upstreamCasesPorted');
      expect(skippedDeclared,
          entries.fold<int>(
              0, (int sum, Map<String, dynamic> e) => sum + (e['upstreamCasesSkipped'] as int)),
          reason: 'README skipped= must equal the summed upstreamCasesSkipped');
      expect(outOfScopeDeclared,
          entries.fold<int>(
              0, (int sum, Map<String, dynamic> e) => sum + ((e['outOfScopeCases'] as int?) ?? 0)),
          reason: 'README outOfScope= must equal the summed outOfScopeCases');

      int dartTestsOnDisk = 0;
      int dartSkipsOnDisk = 0;
      for (final Map<String, dynamic> entry in entries) {
        final String source =
            File(entry['dartFile'] as String).readAsStringSync();
        dartTestsOnDisk += _count(source, _testDecl);
        dartSkipsOnDisk += _count(source, RegExp('skip:'));
      }
      expect(dartTestsDeclared, dartTestsOnDisk,
          reason: 'README dartTests= must equal the upstream-derived test '
              'declarations on disk');
      expect(dartSkipsDeclared, dartSkipsOnDisk,
          reason: 'README dartSkips= must equal the upstream-derived skipped '
              'test declarations on disk');
    });
  });
}
