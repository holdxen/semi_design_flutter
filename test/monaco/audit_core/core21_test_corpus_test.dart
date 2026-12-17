// MON-CORE-21 审计证据防漂移测试（只读）。
//
// 数据来源：test/monaco/audit_core/CORE21_TEST_CORPUS.json（审计时生成）。
// 断言目标：
//  1. 485 个上游测试文件清单非空且与上游 checkout 逐文件一致；
//  2. kind / 可移植性分类统计自洽（DIRECT 309 / NEEDS_HARNESS 34 / N_A 142）；
//  3. 映射结论仍成立：0 个文件被其它 manifest 条目引用；
//  4. 引用的 Dart 对照测试路径真实存在；
//  5. manifest 计数（485 vs file_index 267）与审计记录一致，且不一致本身被记录。

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'audit_core_io.dart';

const Set<String> _allowedKinds = <String>{
  'test',
  'helper',
  'snapshot',
  'fixture',
  'doc',
  'other',
};

const Set<String> _allowedPortability = <String>{
  'DIRECT',
  'NEEDS_HARNESS',
  'N_A',
};

void main() {
  final Map<String, dynamic> audit = readAuditJson('CORE21_TEST_CORPUS.json');
  final Map<String, dynamic> stats = audit['stats'] as Map<String, dynamic>;
  final List<Map<String, dynamic>> files =
      mapList(audit['files'], 'core21.files');
  final List<Map<String, dynamic>> categories =
      mapList(audit['categories'], 'core21.categories');

  group('MON-CORE-21 清单完整性', () {
    test('清单非空且文件数统计一致', () {
      expect(audit['audit_id'], 'MON-CORE-21');
      expect(files, hasLength(intValue(stats['total_files'], 'stats.total_files')));
      expect(files, hasLength(485));
      expect(files.map((Map<String, dynamic> f) => f['path']).toSet(), hasLength(485),
          reason: '文件路径必须唯一');
      expect(categories, hasLength(28));
      expect(intValue(stats['manifest_source_file_count'], 'source.file_count'), 485);
      expect(intValue(stats['test_ts_files'], 'test_ts_files'), 113);
      expect(intValue(stats['helper_ts_files'], 'helper_ts_files'), 22);
    });

    test('每个文件都有路径/kind/可移植性与理由', () {
      for (final Map<String, dynamic> file in files) {
        final String path = file['path'] as String;
        expect(path, startsWith('src/vs/editor/test/'));
        expect(_allowedKinds, contains(file['kind']), reason: '$path kind');
        expect(_allowedPortability, contains(file['portability']), reason: '$path portability');
        expect((file['portability_reason'] as String).trim(), isNotEmpty,
            reason: '$path 缺少可移植性理由');
        // 上游有 3 个空语料文件（deletion/2.tst、invalid-ranges/1.tst、
        // trivial/1.txt），行数 0 是预期输入，不是缺数据。
        expect(intValue(file['lines'], '$path.lines'), greaterThanOrEqualTo(0));
        expect(file['impl_dir'], startsWith('src/vs/editor/'));
      }
    });
  });

  group('MON-CORE-21 分类统计自洽', () {
    test('kind 统计等于逐文件计数', () {
      final Map<String, int> declared = intCountMap(stats['by_kind'], 'stats.by_kind');
      final Map<String, int> computed = <String, int>{};
      for (final Map<String, dynamic> file in files) {
        final String kind = file['kind'] as String;
        computed[kind] = (computed[kind] ?? 0) + 1;
      }
      expect(declared, computed);
      expect(computed['test'], 113);
      expect(computed['helper'], 22);
      expect(computed['snapshot'], 114);
      expect(computed['fixture'], 235);
      expect(computed['doc'], 1);
      expect(computed.values.fold<int>(0, (int a, int b) => a + b), 485);
    });

    test('可移植性统计等于逐文件计数（DIRECT 309 / NEEDS_HARNESS 34 / N_A 142）', () {
      final Map<String, int> declared =
          intCountMap(stats['by_portability'], 'stats.by_portability');
      final Map<String, int> computed = <String, int>{};
      for (final Map<String, dynamic> file in files) {
        final String port = file['portability'] as String;
        computed[port] = (computed[port] ?? 0) + 1;
      }
      expect(declared, computed);
      expect(computed['DIRECT'], 309);
      expect(computed['NEEDS_HARNESS'], 34);
      expect(computed['N_A'], 142);
    });

    test('目录聚合覆盖全部文件且用例数一致', () {
      final int total = categories
          .map((Map<String, dynamic> c) => intValue(c['files'], 'files'))
          .fold<int>(0, (int a, int b) => a + b);
      expect(total, 485);
      final int cases = categories
          .map((Map<String, dynamic> c) => intValue(c['test_case_count'], 'cases'))
          .fold<int>(0, (int a, int b) => a + b);
      expect(cases, intValue(stats['test_case_count_total'], 'test_case_count_total'));
      for (final Map<String, dynamic> category in categories) {
        expect((category['category'] as String).trim(), isNotEmpty);
        expect(intCountMap(category['portability'], 'category.portability'),
            isNotEmpty);
      }
    });

    test('映射结论仍成立：0 个文件映射到其它条目', () {
      expect(intValue(stats['files_mapped_to_other_manifest_entries'], 'mapped'), 0);
      expect(intValue(stats['unmapped_files'], 'unmapped_files'), 485);
      for (final Map<String, dynamic> file in files) {
        final List<String> candidates =
            stringList(file['candidate_manifest_entries'], 'candidates');
        // 候选来自“impl 目录 owner”，不是 source 引用；这里只保证字段类型稳定。
        expect(candidates, isNotNull);
      }
    });
  });

  group('MON-CORE-21 引用的 Dart 对照测试存在', () {
    test('所有 dart_counterparts 路径都存在', () {
      int checked = 0;
      for (final Map<String, dynamic> file in files) {
        for (final String path in stringList(file['dart_counterparts'], 'counterparts')) {
          expect(path, startsWith('test/monaco/'));
          expect(File(path).existsSync(), isTrue,
              reason: '${file['path']} 引用的 Dart 对照测试不存在: $path');
          checked++;
        }
      }
      expect(checked, greaterThan(0));
      expect(intValue(stats['files_with_dart_counterpart'], 'with_counterpart'),
          greaterThan(0));
    });
  });

  group('MON-CORE-21 上游复核（本地 VS Code checkout）', () {
    test('485 个上游测试文件与 checkout 逐文件一致', () {
      if (!hasVscodeCheckout) {
        markTestSkipped('VS Code checkout 不存在，跳过上游文件复核');
        return;
      }
      final List<String> actual = listFilesRecursive(kUpstreamTestRoot)
          .map((String p) => 'src/vs/editor/test/$p')
          .toList();
      expect(actual, hasLength(485),
          reason: '上游 src/vs/editor/test 文件数变化，需重新盘点 CORE-21');
      final Set<String> declared =
          <String>{for (final Map<String, dynamic> f in files) f['path'] as String};
      expect(declared, actual.toSet());
    });
  });

  group('MON-CORE-21 manifest 交叉校验', () {
    test('manifest 计数与审计记录一致且不一致点被显式记录', () {
      final Map<String, dynamic> manifest = readJsonMap(kManifestPath);
      final Map<String, dynamic> entry = manifestEntry(manifest, 'MON-CORE-21');
      expect(entry['kind'], 'core');
      final Map<String, dynamic> source = entry['source'] as Map<String, dynamic>;
      expect(intValue(source['file_count'], 'source.file_count'),
          intValue(stats['manifest_source_file_count'], 'audited source count'));
      expect(mapList(source['files'], 'source.files'), hasLength(485));
      final Map<String, dynamic> fileIndex = entry['file_index'] as Map<String, dynamic>;
      expect(intValue(fileIndex['files'], 'file_index.files'),
          intValue(stats['manifest_file_index_files'], 'audited file_index'));
      expect(intValue(fileIndex['test_or_example_files'], 'test_or_example_files'),
          intValue(stats['manifest_file_index_files'], 'audited file_index'));
    });

    test('F5 记录了 485 与 267 的计数冲突', () {
      final List<Map<String, dynamic>> findings =
          mapList(audit['findings'], 'core21.findings');
      final Map<String, dynamic> f5 = findings.firstWhere(
        (Map<String, dynamic> f) => f['id'] == 'MON-CORE-21-F5',
        orElse: () => <String, dynamic>{},
      );
      expect(f5, isNotEmpty, reason: '缺少 MANIFEST 计数冲突 finding');
      expect(f5['summary'] as String, contains('267'));
      expect(f5['summary'] as String, contains('485'));
    });
  });
}
