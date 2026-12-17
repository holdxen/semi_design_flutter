// MON-CORE-19 审计证据防漂移测试（只读）。
//
// 数据来源：test/monaco/audit_core/CORE19_CONTRIBUTIONS.json（审计时生成）。
// 断言目标：
//  1. 清单非空且结构完整（60 个 contrib 目录 / 53 有 feature 归属 / 7 个额外贡献）；
//  2. 逐项状态只用 IMPLEMENTED/PARTIAL/MISSING/SUBSTITUTE，统计数与条目自洽；
//  3. 每条引用的 lib 路径真实存在（MISSING 项不得填造 Flutter 位置）；
//  4. 上游 checkout 存在时，逐文件复核路径与行数；
//  5. manifest 中 MON-CORE-19 的 file_index/统计仍与审计记录一致（防止清单静默漂移）。

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'audit_core_io.dart';

const Set<String> _allowedStatuses = <String>{
  'IMPLEMENTED',
  'PARTIAL',
  'MISSING',
  'SUBSTITUTE',
};

void main() {
  final Map<String, dynamic> audit = readAuditJson('CORE19_CONTRIBUTIONS.json');
  final Map<String, dynamic> stats =
      audit['stats'] as Map<String, dynamic>;
  final List<Map<String, dynamic>> items =
      mapList(audit['items'], 'core19.items');
  final Map<String, dynamic> ownership =
      audit['dir_feature_ownership'] as Map<String, dynamic>;

  group('MON-CORE-19 清单完整性', () {
    test('清单非空：7 个额外贡献、60 个 contrib 目录', () {
      expect(audit['audit_id'], 'MON-CORE-19');
      expect(items, hasLength(7));
      expect(ownership, hasLength(60));
      expect(intValue(stats['upstream_contrib_dirs'], 'stats.upstream_contrib_dirs'),
          60);
      expect(intValue(stats['dirs_with_feature_owner'], 'stats.dirs_with_feature_owner'),
          53);
      expect(intValue(stats['additional_dirs'], 'stats.additional_dirs'), 7);
    });

    test('7 个额外目录恰好是没有 feature owner 的目录', () {
      final List<String> empty =
          <String>[
            for (final MapEntry<String, dynamic> entry in ownership.entries)
              if ((entry.value as List<dynamic>).isEmpty) entry.key,
          ]..sort();
      final List<String> declared =
          stringList(stats['additional_dir_names'], 'stats.additional_dir_names')
            ..sort();
      expect(empty, hasLength(7));
      expect(declared, empty);

      final List<String> itemDirs =
          <String>[for (final Map<String, dynamic> i in items) i['contrib'] as String]
            ..sort();
      expect(itemDirs, empty);
    });

    test('每个条目都有上游文件、状态和证据', () {
      for (final Map<String, dynamic> item in items) {
        final String id = item['id'] as String;
        expect(mapList(item['upstream_files'], '$id.upstream_files'),
            isNotEmpty);
        expect(intValue(item['upstream_file_count'], '$id.upstream_file_count'),
            greaterThan(0));
        expect(intValue(item['upstream_lines'], '$id.upstream_lines'),
            greaterThan(0));
        expect(stringList(item['evidence'], '$id.evidence'), isNotEmpty);
        expect(item['upstream_behavior'], isA<String>());
        expect((item['upstream_behavior'] as String).length, greaterThan(20));
      }
    });
  });

  group('MON-CORE-19 状态与统计自洽', () {
    test('状态取值合法且只出现 4 种合法值', () {
      for (final Map<String, dynamic> item in items) {
        expect(_allowedStatuses, contains(item['status']),
            reason: '${item['id']} 使用了未定义状态 ${item['status']}');
      }
    });

    test('by_status 与条目逐一计数一致', () {
      final Map<String, int> declared =
          intCountMap(stats['by_status'], 'stats.by_status');
      final Map<String, int> computed = <String, int>{};
      for (final Map<String, dynamic> item in items) {
        final String status = item['status'] as String;
        computed[status] = (computed[status] ?? 0) + 1;
      }
      expect(declared, computed);
      expect(computed.values.fold<int>(0, (int a, int b) => a + b), 7);
    });

    test('文件数与行数统计等于逐项求和', () {
      int files = 0;
      int impl = 0;
      int lines = 0;
      for (final Map<String, dynamic> item in items) {
        files += intValue(item['upstream_file_count'], 'file_count');
        impl += stringList(item['upstream_impl_files'], 'impl').length;
        lines += intValue(item['upstream_lines'], 'upstream_lines');
      }
      expect(intValue(stats['additional_files'], 'stats.additional_files'), files);
      expect(intValue(stats['additional_impl_files'], 'stats.additional_impl_files'),
          impl);
      expect(intValue(stats['additional_lines'], 'stats.additional_lines'), lines);
      expect(files, 20);
      expect(impl, 12);
    });

    test('file_index 与 7 个额外目录的 20 个文件吻合', () {
      expect(stats['file_index_matches_additional_dirs'], isTrue);
      final Map<String, dynamic> cmp = stats['additional_impl_files_vs_file_index_runtime']
          as Map<String, dynamic>;
      expect(intValue(cmp['audited_impl_files'], 'audited_impl_files'),
          intValue(cmp['manifest_file_index_runtime_files'], 'runtime_files'));
      expect(intValue(cmp['audited_style_files'], 'audited_style_files'),
          intValue(cmp['manifest_file_index_style_files'], 'style_files'));
      expect(intValue(cmp['audited_test_files'], 'audited_test_files'),
          intValue(cmp['manifest_file_index_test_files'], 'test_files'));
      expect(intValue(stats['manifest_core19_file_index_total'], 'file_index_total'),
          20);
    });

    test('MISSING 项不得声明 Flutter 实现位置', () {
      for (final Map<String, dynamic> item in items) {
        final String status = item['status'] as String;
        final List<String> flutterFiles =
            stringList(item['flutter_files'], 'flutter_files');
        if (status == 'MISSING') {
          expect(flutterFiles, isEmpty,
              reason: '${item['id']} 是 MISSING 却声明了实现位置');
          expect(stringList(item['gaps'], 'gaps'), isNotEmpty);
        } else {
          expect(flutterFiles, isNotEmpty,
              reason: '${item['id']} 有实现却未给出位置');
          expect(stringList(item['flutter_symbols'], 'flutter_symbols'), isNotEmpty);
        }
      }
    });
  });

  group('MON-CORE-19 引用的 lib 路径存在', () {
    test('所有 flutter_files 都是存在的 lib 文件', () {
      int checked = 0;
      for (final Map<String, dynamic> item in items) {
        for (final String path in stringList(item['flutter_files'], 'flutter_files')) {
          expect(path, startsWith('lib/'),
              reason: '${item['id']} 引用了非 lib 路径 $path');
          expect(File(path).existsSync(), isTrue,
              reason: '${item['id']} 引用的 lib 路径不存在: $path');
          checked++;
        }
      }
      expect(checked, greaterThanOrEqualTo(12));
    });
  });

  group('MON-CORE-19 上游复核（本地 VS Code checkout）', () {
    test('7 个上游目录与 20 个文件均存在且行数一致', () {
      if (!hasVscodeCheckout) {
        markTestSkipped('VS Code checkout 不存在，跳过上游文件复核');
        return;
      }
      for (final Map<String, dynamic> item in items) {
        final String dir = '$kUpstreamContribRoot/${item['contrib']}';
        expect(Directory(dir).existsSync(), isTrue, reason: '缺少上游目录 $dir');
        final List<Map<String, dynamic>> files =
            mapList(item['upstream_files'], 'upstream_files');
        expect(files, hasLength(intValue(item['upstream_file_count'], 'count')));
        int lines = 0;
        for (final Map<String, dynamic> file in files) {
          final String relPath = file['path'] as String;
          final String path = '$kVscodeRoot/$relPath';
          expect(File(path).existsSync(), isTrue, reason: '缺少上游文件 $path');
          final int expected = intValue(file['lines'], '$relPath.lines');
          expect(lineCount(path), expected, reason: '上游行数漂移: $path');
          lines += expected;
        }
        expect(lines, intValue(item['upstream_lines'], 'upstream_lines'));
      }
    });

    test('目录归属没有新增未审计的空 owner 目录', () {
      if (!hasVscodeCheckout) {
        markTestSkipped('VS Code checkout 不存在，跳过 contrib 目录枚举复核');
        return;
      }
      final List<String> actual =
          listFilesRecursive(kUpstreamContribRoot)
              .map((String p) => p.split('/').first)
              .toSet()
              .toList()
            ..sort();
      final Set<String> actualDirs = <String>{...actual};
      expect(actualDirs.length, 60,
          reason: '上游 contrib 顶层目录数变化，需重新审计 CORE-19');
      expect(ownership.keys.toSet(), actualDirs);
    });
  });

  group('MON-CORE-19 manifest 交叉校验', () {
    test('manifest 中该条目仍存在且计数与审计记录一致', () {
      final Map<String, dynamic> manifest = readJsonMap(kManifestPath);
      final Map<String, dynamic> entry = manifestEntry(manifest, 'MON-CORE-19');
      expect(entry['kind'], 'core');
      final Map<String, dynamic> source = entry['source'] as Map<String, dynamic>;
      expect(intValue(source['file_count'], 'CORE-19 source.file_count'),
          intValue(stats['manifest_core19_file_count'], 'audit source file_count'));
      expect(mapList(source['files'], 'source.files'),
          hasLength(intValue(stats['manifest_core19_source_files'], 'source files')));
      final Map<String, dynamic> fileIndex = entry['file_index'] as Map<String, dynamic>;
      expect(intValue(fileIndex['files'], 'file_index.files'),
          intValue(stats['manifest_core19_file_index_total'], 'file_index_total'));
      expect(intValue(fileIndex['runtime_files'], 'runtime_files'), 12);
      expect(intValue(fileIndex['style_files'], 'style_files'), 4);
      expect(intValue(fileIndex['test_or_example_files'], 'test_files'), 4);
    });
  });
}
