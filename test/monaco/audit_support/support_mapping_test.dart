// 防漂移测试：校验 `LSP_CLIENT_MAPPING.json` 与本仓 / 上游 checkout 保持一致。
//
// 目的：`MON-SUP-02` 的证据表是审计结论的一部分。一旦 Dart 侧 `lib/src/monaco/lsp/`
// 或 `test/monaco/lsp/` 的文件被改名/删除，映射表就会静默过期并重新变成「无证据」。
// 本测试把这类漂移变成红灯：
//
//  1. JSON 结构合法（schemaVersion / upstreamRepo / upstreamCommit / entries）。
//  2. 每个 entry 都有 `status` + 非空 `evidence`，且 status 在词表内。
//  3. 引用的本地 Dart 文件与测试文件必须真实存在。
//  4. `stats` 与 `entries` 实际统计一致（总数、按 status 分组、测试文件/用例数）。
//  5. 上游 checkout 存在时，校验每个 entry 的 `upstreamPath` 存在（缺失则跳过而非失败，
//     因为 CI 环境通常没有 Monaco checkout）。
//
// 只读测试：不写任何文件，不改 `lib/`、manifest 或 docs。

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 仓库根目录：从当前工作目录向上查找含 `pubspec.yaml` 的目录。
Directory _findRepoRoot() {
  Directory dir = Directory.current;
  for (int i = 0; i < 8; i++) {
    if (File('${dir.path}/pubspec.yaml').existsSync()) {
      return dir;
    }
    final Directory parent = dir.parent;
    if (parent.path == dir.path) {
      break;
    }
    dir = parent;
  }
  return Directory.current;
}

/// 上游 Monaco checkout：默认路径可用才启用上游校验。
Directory? _findUpstreamCheckout(Map<String, Object?> mapping) {
  final Object? configured = mapping['upstreamCheckoutDefault'];
  final List<String> candidates = <String>[
    if (configured is String) configured,
    '${Platform.environment['HOME'] ?? ''}/Documents/Code/Html/monaco-editor',
  ];
  for (final String path in candidates) {
    if (path.isEmpty) {
      continue;
    }
    final Directory dir = Directory(path);
    if (dir.existsSync()) {
      return dir;
    }
  }
  return null;
}

void main() {
  final Directory repoRoot = _findRepoRoot();
  final File mappingFile =
      File('${repoRoot.path}/test/monaco/audit_support/LSP_CLIENT_MAPPING.json');

  late Map<String, Object?> mapping;
  late List<Map<String, Object?>> entries;

  setUpAll(() {
    expect(
      mappingFile.existsSync(),
      isTrue,
      reason: '映射表缺失：${mappingFile.path}',
    );
    mapping = jsonDecode(mappingFile.readAsStringSync()) as Map<String, Object?>;
    entries = (mapping['entries']! as List<Object?>)
        .cast<Map<String, Object?>>();
  });

  group('schema', () {
    test('顶层字段齐全且非空', () {
      expect(mapping['schemaVersion'], isA<int>());
      expect(mapping['schemaVersion'], greaterThanOrEqualTo(1));
      expect(mapping['auditEntry'], 'MON-SUP-02');
      expect(mapping['upstreamRepo'], isA<String>());
      expect((mapping['upstreamRepo']! as String), isNotEmpty);
      expect(mapping['upstreamCommit'], isA<String>());
      // 提交号是短 SHA 或完整 SHA，必须是十六进制。
      expect(
        mapping['upstreamCommit']! as String,
        matches(RegExp(r'^[0-9a-f]{7,40}$')),
        reason: 'upstreamCommit 必须是 git SHA',
      );
      expect(mapping['upstreamPath'] ?? mapping['upstreamRoot'], isNotNull);
      expect(mapping['localRoot'], isA<String>());
      expect(mapping['localTestRoot'], isA<String>());
      expect(entries, isNotEmpty);
    });

    test('status 词表覆盖 JSON 中出现的所有取值', () {
      final Map<String, Object?> vocabulary =
          (mapping['statusVocabulary']! as Map<Object?, Object?>)
              .cast<String, Object?>();
      expect(
        vocabulary.keys.toSet(),
        <String>{'implemented', 'partial', 'missing', 'not-applicable'},
      );
      for (final Map<String, Object?> entry in entries) {
        expect(
          vocabulary.containsKey(entry['status']),
          isTrue,
          reason: '${entry['id']} 的 status `${entry['status']}` 不在词表内',
        );
      }
    });

    test('entry id 唯一', () {
      final List<String> ids =
          entries.map((Map<String, Object?> e) => e['id']! as String).toList();
      expect(ids.toSet().length, ids.length, reason: '存在重复 entry id');
    });
  });

  group('entries', () {
    test('每个 entry 都有 status 与非空 evidence', () {
      for (final Map<String, Object?> entry in entries) {
        final String id = entry['id']! as String;
        expect(entry['status'], isA<String>(), reason: '$id 缺少 status');
        final Object? evidence = entry['evidence'];
        expect(evidence, isA<List<Object?>>(), reason: '$id 缺少 evidence 数组');
        final List<Object?> evidenceItems = (evidence! as List<Object?>);
        expect(
          evidenceItems,
          isNotEmpty,
          reason: '$id 的 evidence 为空',
        );
        for (final Object? item in evidenceItems) {
          expect(item, isA<String>(), reason: '$id 的 evidence 项必须是字符串');
          expect((item! as String).trim(), isNotEmpty, reason: '$id evidence 空白项');
        }
      }
    });

    test('每个 entry 都有 upstream 与 local 定位字段', () {
      for (final Map<String, Object?> entry in entries) {
        final String id = entry['id']! as String;
        expect(entry['upstreamModule'], isA<String>(), reason: '$id 缺 upstreamModule');
        expect(entry['upstreamPath'], isA<String>(), reason: '$id 缺 upstreamPath');
        expect(entry['localFiles'], isA<List<Object?>>(), reason: '$id 缺 localFiles');
        expect(entry['tests'], isA<List<Object?>>(), reason: '$id 缺 tests');
      }
    });

    test('非 not-applicable 的 entry 必须引用至少一个本地文件', () {
      for (final Map<String, Object?> entry in entries) {
        if (entry['status'] == 'not-applicable') {
          continue;
        }
        final String id = entry['id']! as String;
        expect(
          (entry['localFiles']! as List<Object?>),
          isNotEmpty,
          reason: '$id 状态为 ${entry['status']} 却没有本地实现文件',
        );
      }
    });

    test('implemented 的 entry 必须引用至少一个测试文件', () {
      for (final Map<String, Object?> entry in entries) {
        if (entry['status'] != 'implemented') {
          continue;
        }
        final String id = entry['id']! as String;
        expect(
          (entry['tests']! as List<Object?>),
          isNotEmpty,
          reason: '$id 声称 implemented 却没有测试证据',
        );
      }
    });

    test('引用的本地 Dart 文件与测试文件必须存在', () {
      final List<String> missing = <String>[];
      for (final Map<String, Object?> entry in entries) {
        final String id = entry['id']! as String;
        final List<String> paths = <String>[
          ...(entry['localFiles']! as List<Object?>).cast<String>(),
          ...(entry['tests']! as List<Object?>).cast<String>(),
        ];
        for (final String path in paths) {
          final File file = File('${repoRoot.path}/$path');
          if (!file.existsSync()) {
            missing.add('$id -> $path');
          }
        }
      }
      expect(missing, isEmpty, reason: '以下引用路径不存在：\n${missing.join('\n')}');
    });

    test('本地路径必须落在 lib/src/monaco/lsp/ 或 test/monaco/lsp/ 之下', () {
      for (final Map<String, Object?> entry in entries) {
        final String id = entry['id']! as String;
        for (final Object? raw in (entry['localFiles']! as List<Object?>)) {
          final String path = raw! as String;
          expect(
            path.startsWith('lib/src/monaco/lsp/'),
            isTrue,
            reason: '$id 的本地实现文件越界：$path',
          );
        }
        for (final Object? raw in (entry['tests']! as List<Object?>)) {
          final String path = raw! as String;
          expect(
            path.startsWith('test/monaco/lsp/'),
            isTrue,
            reason: '$id 的测试文件越界：$path',
          );
        }
      }
    });
  });

  group('stats', () {
    test('total 与 byStatus 和 entries 一致', () {
      final Map<String, Object?> stats =
          (mapping['stats']! as Map<Object?, Object?>).cast<String, Object?>();
      expect(stats['total'], entries.length);

      final Map<String, int> actual = <String, int>{
        'implemented': 0,
        'partial': 0,
        'missing': 0,
        'not-applicable': 0,
      };
      for (final Map<String, Object?> entry in entries) {
        final String status = entry['status']! as String;
        actual[status] = (actual[status] ?? 0) + 1;
      }

      final Map<String, Object?> declared =
          (stats['byStatus']! as Map<Object?, Object?>).cast<String, Object?>();
      expect(declared.keys.toSet(), actual.keys.toSet());
      for (final String status in actual.keys) {
        expect(
          declared[status],
          actual[status],
          reason: 'byStatus[$status] 与实际条目数不一致',
        );
      }
      // 分组之和必须等于总数，防止漏计新 status。
      expect(
        actual.values.reduce((int a, int b) => a + b),
        entries.length,
      );
    });

    test('本地文件/测试统计与实际磁盘一致', () {
      final Map<String, Object?> stats =
          (mapping['stats']! as Map<Object?, Object?>).cast<String, Object?>();

      final List<File> topLevel = Directory('${repoRoot.path}/lib/src/monaco/lsp')
          .listSync()
          .whereType<File>()
          .where((File f) => f.path.endsWith('.dart'))
          .toList();
      expect(
        stats['localTopLevelFiles'],
        topLevel.length,
        reason: 'lib/src/monaco/lsp/ 顶层 .dart 文件数已变化',
      );

      final List<File> subdirFiles = Directory('${repoRoot.path}/lib/src/monaco/lsp')
          .listSync(recursive: true)
          .whereType<File>()
          .where((File f) => f.path.endsWith('.dart'))
          .toList();
      expect(
        stats['localSubdirFiles'],
        subdirFiles.length - topLevel.length,
        reason: 'lib/src/monaco/lsp/ 子目录 .dart 文件数已变化',
      );

      final List<File> testFiles = Directory('${repoRoot.path}/test/monaco/lsp')
          .listSync()
          .whereType<File>()
          .where((File f) =>
              f.path.endsWith('.dart') && !f.path.contains('/support/'))
          .toList();
      expect(
        stats['localTestFiles'],
        testFiles.length,
        reason: 'test/monaco/lsp/ 测试文件数已变化',
      );

      int testCount = 0;
      final RegExp testCall = RegExp(r'^\s*(?:test|testWidgets)\(', multiLine: true);
      for (final File file in testFiles) {
        testCount += testCall.allMatches(file.readAsStringSync()).length;
      }
      expect(
        stats['localTestCount'],
        testCount,
        reason: 'test/monaco/lsp/ 用例数已变化（新增测试后请同步 JSON 统计）',
      );
    });

    test('上游模块计数与 entries 分类一致', () {
      final Map<String, Object?> stats =
          (mapping['stats']! as Map<Object?, Object?>).cast<String, Object?>();
      final int coreCount = entries
          .where((Map<String, Object?> e) =>
              !(e['id']! as String).startsWith('LSP-F'))
          .length;
      final int featureCount = entries.length - coreCount;
      expect(stats['coreModuleCount'], coreCount);
      expect(stats['languageFeatureModuleCount'], featureCount);
    });
  });

  group('upstream', () {
    test('上游 checkout 存在时，每个 upstreamPath 都必须存在', () {
      final Directory? upstream = _findUpstreamCheckout(mapping);
      if (upstream == null) {
        // CI 环境没有 Monaco checkout：跳过而不是失败。
        return;
      }
      // `upstreamPath` 已含 `monaco-lsp-client/` 前缀，相对 checkout 根目录。
      final List<String> missing = <String>[];
      for (final Map<String, Object?> entry in entries) {
        final String path = entry['upstreamPath']! as String;
        if (!File('${upstream.path}/$path').existsSync()) {
          missing.add('${entry['id']} -> $path');
        }
      }
      expect(
        missing,
        isEmpty,
        reason: '上游 checkout 已变化，以下模块路径不存在：\n${missing.join('\n')}',
      );
    });

    test('上游 checkout 存在时，languageFeatures 模块数与被映射的 feature 数一致', () {
      final Directory? upstream = _findUpstreamCheckout(mapping);
      if (upstream == null) {
        return;
      }
      final Directory featuresDir = Directory(
        '${upstream.path}/${mapping['upstreamRoot']}src/adapters/languageFeatures',
      );
      if (!featuresDir.existsSync()) {
        return;
      }
      final int actualFeatureModules = featuresDir
          .listSync()
          .whereType<File>()
          .where((File f) =>
              f.path.endsWith('.ts') && !f.path.endsWith('common.ts'))
          .length;
      // 只统计 `Lsp*Feature.ts`（common.ts 是共用助手，单独映射为 LSP-F23）。
      final RegExp featureModule = RegExp(r'/languageFeatures/Lsp\w+Feature\.ts$');
      final int mappedFeatures = entries
          .where((Map<String, Object?> e) =>
              featureModule.hasMatch(e['upstreamPath']! as String))
          .length;
      expect(
        mappedFeatures,
        actualFeatureModules,
        reason: '上游新增/删除 language feature 模块后需要更新映射表',
      );
    });
  });
}
