// audit_core 汇总一致性测试（只读）。
//
// 断言 3 件事：
//  1. 三份产物（CORE19/CORE21/SUMMARY）都存在且非空，SUMMARY 的统计镜像与
//     原始 JSON 完全一致（避免“汇总与明细漂移”）；
//  2. README 中的关键数字来自同一份数据（DIRECT/NEEDS_HARNESS/N_A、485、33/33 等）；
//  3. 建议 manifest 文案与 manifest 内部不一致点都有记录，且两条 CORE 的
//     “能否转 VERIFIED” 结论没有被记成 true。

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'audit_core_io.dart';

/// README 里必须出现的数字短语（由 JSON 计算后注入，防止文档漂移）。
List<String> _readmeMustContain(Map<String, dynamic> core21Stats) {
  final Map<String, int> ports = intCountMap(
      core21Stats['by_portability'], 'by_portability');
  return <String>[
    'MON-CORE-19',
    'MON-CORE-21',
    '485',
    '113',
    '235',
    'DIRECT ${ports['DIRECT']} / NEEDS_HARNESS ${ports['NEEDS_HARNESS']} / '
        'N_A ${ports['N_A']}',
    '33/33',
  ];
}

void main() {
  final Map<String, dynamic> summary = readAuditJson('AUDIT_CORE_SUMMARY.json');
  final Map<String, dynamic> core19 = readAuditJson('CORE19_CONTRIBUTIONS.json');
  final Map<String, dynamic> core21 = readAuditJson('CORE21_TEST_CORPUS.json');

  group('产物完整性', () {
    test('三份 JSON 与 README 都存在且非空', () {
      for (final String name in <String>[
        'CORE19_CONTRIBUTIONS.json',
        'CORE21_TEST_CORPUS.json',
        'AUDIT_CORE_SUMMARY.json',
        'README.md',
      ]) {
        final File file = File('$kAuditCoreDir/$name');
        expect(file.existsSync(), isTrue, reason: '缺少产物 $name');
        expect(file.lengthSync(), greaterThan(0), reason: '产物为空 $name');
      }
      expect(readAuditJson('CORE19_CONTRIBUTIONS.json'), isNotEmpty);
      expect(readAuditJson('CORE21_TEST_CORPUS.json'), isNotEmpty);
      expect(summary, isNotEmpty);
    });

    test('summary.artifacts 指向真实文件', () {
      final Map<String, dynamic> artifacts =
          summary['artifacts'] as Map<String, dynamic>;
      expect(artifacts.keys, hasLength(4));
      expect(File('$kAuditCoreDir/README.md').existsSync(), isTrue);
      expect(artifacts.containsKey('CORE19_CONTRIBUTIONS.json'), isTrue);
    });
  });

  group('汇总与明细一致', () {
    test('CORE-19 统计镜像一致', () {
      final Map<String, dynamic> mirrored =
          (summary['core19'] as Map<String, dynamic>)['stats']
              as Map<String, dynamic>;
      expect(mirrored, core19['stats']);
      final Map<String, dynamic> itemsById =
          (summary['core19'] as Map<String, dynamic>)['items_by_status']
              as Map<String, dynamic>;
      final Map<String, dynamic> expected = <String, dynamic>{
        for (final Map<String, dynamic> item
            in mapList(core19['items'], 'core19.items'))
          item['id'] as String: item['status'] as String,
      };
      expect(itemsById, expected);
    });

    test('CORE-21 统计镜像一致', () {
      final Map<String, dynamic> mirrored =
          (summary['core21'] as Map<String, dynamic>)['stats']
              as Map<String, dynamic>;
      expect(mirrored, core21['stats']);
      final List<Map<String, dynamic>> cats =
          mapList((summary['core21'] as Map<String, dynamic>)['categories'], 'cats');
      expect(cats, hasLength(mapList(core21['categories'], 'core21.categories').length));
    });

    test('findings 与明细一致', () {
      final List<Map<String, dynamic>> mirrored =
          mapList((summary['core21'] as Map<String, dynamic>)['findings'], 'findings');
      expect(mirrored, mapList(core21['findings'], 'core21.findings'));
    });
  });

  group('README 数字防漂移', () {
    test('README 包含由 JSON 计算的关键统计', () {
      final String readme = File('$kAuditCoreDir/README.md').readAsStringSync();
      for (final String needle
          in _readmeMustContain(core21['stats'] as Map<String, dynamic>)) {
        expect(readme, contains(needle), reason: 'README 缺少 "$needle"');
      }
      expect(readme, contains('PARTIAL'));
      expect(readme, contains('UNVERIFIED'));
    });
  });

  group('结论与建议文案', () {
    test('两条 CORE 都没有被记录为可转 VERIFIED', () {
      for (final String key in <String>['core19', 'core21']) {
        final Map<String, dynamic> part = summary[key] as Map<String, dynamic>;
        final Map<String, dynamic> verdict = part['verdict'] as Map<String, dynamic>;
        expect(verdict['can_move_to_verified'], isFalse,
            reason: '$key 不应声称可转 VERIFIED');
        expect((verdict['reason'] as String).trim(), isNotEmpty);
        expect(verdict['recommended_status'], isA<String>());
      }
    });

    test('建议 manifest 文案覆盖两条 CORE', () {
      final Map<String, dynamic> rec =
          summary['recommended_manifest_text'] as Map<String, dynamic>;
      expect(rec.keys.toSet(), <String>{'MON-CORE-19', 'MON-CORE-21'});
      final Map<String, dynamic> c19 = rec['MON-CORE-19'] as Map<String, dynamic>;
      expect(c19['status_recommended'], 'PARTIAL');
      expect((c19['status_basis'] as String).trim(), isNotEmpty);
      expect(mapList(c19['differences_add'], 'differences_add'), isNotEmpty);
      expect(stringList(c19['open_issues_recommended'], 'open_issues'), isNotEmpty);
      expect(stringList(c19['evidence_add'], 'evidence_add'), isNotEmpty);
      final Map<String, dynamic> c21 = rec['MON-CORE-21'] as Map<String, dynamic>;
      expect(c21['status_recommended'], contains('UNVERIFIED'));
      expect(mapList(c21['differences_update'], 'differences_update'), isNotEmpty);
      expect(stringList(c21['open_issues_recommended'], 'open_issues'), isNotEmpty);
    });

    test('manifest 内部不一致点已记录（485 vs 267）', () {
      final List<Map<String, dynamic>> inconsistencies =
          mapList(summary['manifest_inconsistencies'], 'inconsistencies');
      expect(inconsistencies, isNotEmpty);
      final Map<String, dynamic> c21 = inconsistencies.firstWhere(
        (Map<String, dynamic> i) => i['entry'] == 'MON-CORE-21',
        orElse: () => <String, dynamic>{},
      );
      expect(c21, isNotEmpty);
      final List<dynamic> values = c21['values'] as List<dynamic>;
      expect(values, <dynamic>[485, 267]);
      expect((c21['note'] as String), contains('485'));
    });
  });

  group('lib 路径与上游基线', () {
    test('baselines 记录了固定 commit', () {
      final Map<String, dynamic> baselines = summary['baselines'] as Map<String, dynamic>;
      final Map<String, dynamic> vscode = baselines['vscode'] as Map<String, dynamic>;
      expect(vscode['commit'],
          'bfbf12b35b9978b92b2d341e81ade49f2b18c68c');
      expect(vscode['path'], kVscodeRoot);
    });

    test('CORE-19 的 lib 路径全部存在（汇总层复检）', () {
      final List<Map<String, dynamic>> items =
          mapList(core19['items'], 'core19.items');
      for (final Map<String, dynamic> item in items) {
        for (final String path in stringList(item['flutter_files'], 'flutter_files')) {
          expect(File(path).existsSync(), isTrue,
              reason: '${item['id']} -> $path 不存在');
        }
      }
    });
  });
}
