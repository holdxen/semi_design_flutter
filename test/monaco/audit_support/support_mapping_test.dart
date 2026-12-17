// 防漂移测试：校验 `LSP_CLIENT_MAPPING.json` / `PLATFORM_MAPPING.json`
// 与本仓 / 上游 checkout 保持一致。
//
// 目的：`MON-SUP-02`（Monaco LSP client）与 `MON-SUP-01`（VS Code
// `src/vs/platform` 平台层）的证据表都是审计结论的一部分。一旦 Dart 侧被映射的
// 文件被改名/删除，映射表就会静默过期并重新变成「无证据」。本测试把这类漂移
// 变成红灯：
//
//  1. JSON 结构合法（schemaVersion / upstreamRepo / upstreamCommit / entries）。
//  2. 每个 entry 都有 `status` + 非空 `evidence`，且 status 在词表内。
//  3. 引用的本地 Dart 文件与测试文件必须真实存在。
//  4. `stats` 与 `entries` 实际统计一致（总数、按 status 分组、测试文件/用例数）。
//  5. 上游 checkout 存在时，校验每个 entry 的 `upstreamPath` 存在（缺失则跳过而非
//     失败，因为 CI 环境通常没有 Monaco / VS Code checkout）。
//
// 两组校验互相独立：SUP-02 用 `missing` 词表，SUP-01 用 `not-ported` 词表。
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

/// 上游 VS Code checkout（MON-SUP-01 的 `src/vs/platform` 基线）。
///
/// 与 [_findUpstreamCheckout] 分开：两个条目的上游仓库不同，不能共用默认路径。
Directory? _findVscodeCheckout(Map<String, Object?> mapping) {
  final Object? configured = mapping['upstreamCheckoutDefault'];
  final List<String> candidates = <String>[
    if (configured is String) configured,
    '${Platform.environment['HOME'] ?? ''}/Documents/Code/Html/vscode',
  ];
  for (final String path in candidates) {
    if (path.isEmpty) {
      continue;
    }
    final Directory dir = Directory(path);
    // 只在目录确实含 src/vs/platform 时才认作 VS Code checkout。
    if (dir.existsSync() &&
        Directory('${dir.path}/src/vs/platform').existsSync()) {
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

  // ---------------------------------------------------------------------------
  // MON-SUP-01：VS Code `src/vs/platform` → Dart 能力入口映射。
  //
  // 与上面的 SUP-02 校验相互独立：两份 JSON 各校验各的，互不依赖。这里的
  // 「本地路径必须存在」是核心防漂移手段——平台层的 Dart 入口大多是既有文件，
  // 一旦被改名/删除，本组测试立刻变红，映射表不会静默过期。
  // ---------------------------------------------------------------------------
  final File platformFile = File(
    '${repoRoot.path}/test/monaco/audit_support/PLATFORM_MAPPING.json',
  );

  late Map<String, Object?> platformMapping;
  late List<Map<String, Object?>> platformEntries;

  group('MON-SUP-01 platform schema', () {
    setUpAll(() {
      expect(
        platformFile.existsSync(),
        isTrue,
        reason: '平台映射表缺失：${platformFile.path}',
      );
      platformMapping =
          jsonDecode(platformFile.readAsStringSync()) as Map<String, Object?>;
      platformEntries = (platformMapping['entries']! as List<Object?>)
          .cast<Map<String, Object?>>();
    });

    test('顶层字段齐全且非空', () {
      expect(platformMapping['schemaVersion'], isA<int>());
      expect(platformMapping['schemaVersion'], greaterThanOrEqualTo(1));
      expect(platformMapping['auditEntry'], 'MON-SUP-01');
      expect(platformMapping['upstreamRepo'], isA<String>());
      expect((platformMapping['upstreamRepo']! as String), isNotEmpty);
      expect(
        platformMapping['upstreamCommit']! as String,
        matches(RegExp(r'^[0-9a-f]{7,40}$')),
        reason: 'upstreamCommit 必须是 git SHA',
      );
      expect(platformMapping['upstreamRoot'], isA<String>());
      expect(
        (platformMapping['upstreamRoot']! as String),
        startsWith('src/vs/platform'),
        reason: 'MON-SUP-01 的上游范围是 src/vs/platform',
      );
      expect(platformMapping['localRoot'], 'lib/src/monaco/');
      expect(platformMapping['localTestRoot'], 'test/monaco/');
      expect(platformEntries, isNotEmpty);
    });

    test('status 词表覆盖 JSON 中出现的所有取值', () {
      final Map<String, Object?> vocabulary =
          (platformMapping['statusVocabulary']! as Map<Object?, Object?>)
              .cast<String, Object?>();
      expect(
        vocabulary.keys.toSet(),
        <String>{'implemented', 'partial', 'not-ported', 'not-applicable'},
        reason: 'MON-SUP-01 使用 not-ported（而非 missing）表示未移植',
      );
      for (final Map<String, Object?> entry in platformEntries) {
        expect(
          vocabulary.containsKey(entry['status']),
          isTrue,
          reason: '${entry['id']} 的 status `${entry['status']}` 不在词表内',
        );
      }
    });

    test('entry id 唯一', () {
      final List<String> ids = platformEntries
          .map((Map<String, Object?> e) => e['id']! as String)
          .toList();
      expect(ids.toSet().length, ids.length, reason: '存在重复 entry id');
      // 与 SUP-02 的 LSP-* 前缀区分开，避免两份表混读。
      for (final String id in ids) {
        expect(id, startsWith('SUP-'), reason: 'MON-SUP-01 条目应以 SUP- 前缀命名');
      }
    });
  });

  group('MON-SUP-01 platform entries', () {
    setUpAll(() {
      platformMapping =
          jsonDecode(platformFile.readAsStringSync()) as Map<String, Object?>;
      platformEntries = (platformMapping['entries']! as List<Object?>)
          .cast<Map<String, Object?>>();
    });

    test('每个 entry 都有 status 与非空 evidence', () {
      for (final Map<String, Object?> entry in platformEntries) {
        final String id = entry['id']! as String;
        expect(entry['status'], isA<String>(), reason: '$id 缺少 status');
        final Object? evidence = entry['evidence'];
        expect(evidence, isA<List<Object?>>(), reason: '$id 缺少 evidence 数组');
        final List<Object?> evidenceItems = evidence! as List<Object?>;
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
      for (final Map<String, Object?> entry in platformEntries) {
        final String id = entry['id']! as String;
        expect(entry['upstreamModule'], isA<String>(), reason: '$id 缺 upstreamModule');
        expect(entry['upstreamPath'], isA<String>(), reason: '$id 缺 upstreamPath');
        expect(
          (entry['upstreamPath']! as String),
          startsWith('src/vs/platform/'),
          reason: '$id 的 upstreamPath 必须落在 src/vs/platform/ 下',
        );
        expect(entry['localFiles'], isA<List<Object?>>(), reason: '$id 缺 localFiles');
        expect(entry['tests'], isA<List<Object?>>(), reason: '$id 缺 tests');
        expect(entry['notes'], isA<String>(), reason: '$id 缺 notes');
        expect(
          (entry['notes']! as String).trim(),
          isNotEmpty,
          reason: '$id 的 notes 为空（每条都要写清移植结论或未移植原因）',
        );
      }
    });

    test('implemented / partial 必须同时引用本地实现与测试', () {
      for (final Map<String, Object?> entry in platformEntries) {
        final String id = entry['id']! as String;
        final String status = entry['status']! as String;
        if (status != 'implemented' && status != 'partial') {
          continue;
        }
        expect(
          (entry['localFiles']! as List<Object?>),
          isNotEmpty,
          reason: '$id 状态为 $status 却没有本地实现文件',
        );
        expect(
          (entry['tests']! as List<Object?>),
          isNotEmpty,
          reason: '$id 状态为 $status 却没有测试证据',
        );
      }
    });

    test('not-ported 必须记录 gaps，且引用了本地文件时须说明替代路径', () {
      for (final Map<String, Object?> entry in platformEntries) {
        if (entry['status'] != 'not-ported') {
          continue;
        }
        final String id = entry['id']! as String;
        final List<String> gaps =
            (entry['gaps']! as List<Object?>).cast<String>();
        expect(
          gaps,
          isNotEmpty,
          reason: '$id 标为 not-ported 但没有记录 gaps（缺少什么）',
        );
        // not-ported 允许引用「替代接缝」的本地文件与测试（例如 storage 用
        // CommandsHistoryStorage 代替 IStorageService），但 notes 必须写清替代路径，
        // 否则读者无法判断这是遗漏还是有意裁剪。
        if ((entry['localFiles']! as List<Object?>).isNotEmpty) {
          final String notes = entry['notes']! as String;
          expect(
            notes.length,
            greaterThan(30),
            reason: '$id 有本地替代文件，notes 必须解释替代路径与裁剪理由',
          );
        }
      }
    });

    test('引用的本地 Dart 文件与测试文件必须存在', () {
      final List<String> missing = <String>[];
      for (final Map<String, Object?> entry in platformEntries) {
        final String id = entry['id']! as String;
        final List<String> paths = <String>[
          ...(entry['localFiles']! as List<Object?>).cast<String>(),
          ...(entry['tests']! as List<Object?>).cast<String>(),
        ];
        for (final String path in paths) {
          if (!File('${repoRoot.path}/$path').existsSync()) {
            missing.add('$id -> $path');
          }
        }
      }
      expect(missing, isEmpty, reason: '以下引用路径不存在：\n${missing.join('\n')}');
    });

    test('本地路径必须落在 lib/src/monaco/ 或 test/monaco/ 之下', () {
      for (final Map<String, Object?> entry in platformEntries) {
        final String id = entry['id']! as String;
        for (final Object? raw in (entry['localFiles']! as List<Object?>)) {
          expect(
            (raw! as String).startsWith('lib/src/monaco/'),
            isTrue,
            reason: '$id 的本地实现文件越界：$raw',
          );
        }
        for (final Object? raw in (entry['tests']! as List<Object?>)) {
          expect(
            (raw! as String).startsWith('test/monaco/'),
            isTrue,
            reason: '$id 的测试文件越界：$raw',
          );
        }
      }
    });

    test('任务要求的 16 个 platform 模块全部有映射条目', () {
      final List<String> required =
          (platformMapping['requiredModules']! as List<Object?>).cast<String>();
      expect(
        required.toSet(),
        <String>{
          'commands', 'contextkey', 'keybinding', 'markers', 'actions',
          'opener', 'notification', 'quickinput', 'instantiation', 'editor',
          'webWorker', 'theme', 'storage', 'files', 'telemetry',
          'configuration',
        },
        reason: 'requiredModules 必须与 MON-SUP-01 任务要求的 16 个模块一致',
      );
      final Set<String> mapped = platformEntries
          .map((Map<String, Object?> e) => e['upstreamModule']! as String)
          .toSet();
      final List<String> uncovered = required
          .where((String m) => !mapped.contains(m))
          .toList();
      expect(uncovered, isEmpty, reason: '以下模块没有任何映射条目：$uncovered');
    });
  });

  group('MON-SUP-01 platform stats', () {
    setUpAll(() {
      platformMapping =
          jsonDecode(platformFile.readAsStringSync()) as Map<String, Object?>;
      platformEntries = (platformMapping['entries']! as List<Object?>)
          .cast<Map<String, Object?>>();
    });

    test('total 与 byStatus 和 entries 一致', () {
      final Map<String, Object?> stats =
          (platformMapping['stats']! as Map<Object?, Object?>)
              .cast<String, Object?>();
      expect(stats['total'], platformEntries.length);

      final Map<String, int> actual = <String, int>{
        'implemented': 0,
        'partial': 0,
        'not-ported': 0,
        'not-applicable': 0,
      };
      for (final Map<String, Object?> entry in platformEntries) {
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
      expect(
        actual.values.reduce((int a, int b) => a + b),
        platformEntries.length,
      );
    });

    test('distinct 文件计数与实际引用集合一致', () {
      final Map<String, Object?> stats =
          (platformMapping['stats']! as Map<Object?, Object?>)
              .cast<String, Object?>();
      final Set<String> localFiles = <String>{};
      final Set<String> testFiles = <String>{};
      for (final Map<String, Object?> entry in platformEntries) {
        localFiles.addAll(
          (entry['localFiles']! as List<Object?>).cast<String>(),
        );
        testFiles.addAll((entry['tests']! as List<Object?>).cast<String>());
      }
      expect(
        stats['distinctLocalFiles'],
        localFiles.length,
        reason: 'distinctLocalFiles 与 entries 实际引用的去重文件数不一致',
      );
      expect(
        stats['distinctTestFiles'],
        testFiles.length,
        reason: 'distinctTestFiles 与 entries 实际引用的去重测试数不一致',
      );
    });

    test('模块覆盖统计与 entries 一致', () {
      final Map<String, Object?> stats =
          (platformMapping['stats']! as Map<Object?, Object?>)
              .cast<String, Object?>();
      final List<String> required =
          (platformMapping['requiredModules']! as List<Object?>).cast<String>();
      final Set<String> mapped = platformEntries
          .map((Map<String, Object?> e) => e['upstreamModule']! as String)
          .toSet();
      final int covered = required.where(mapped.contains).length;
      expect(stats['requiredModuleCount'], required.length);
      expect(stats['requiredModulesCovered'], covered);
      expect(
        (stats['requiredModulesMissing']! as List<Object?>),
        isEmpty,
        reason: 'requiredModulesMissing 必须为空（16 个模块都要有条目）',
      );
    });
  });

  group('MON-SUP-01 platform upstream', () {
    setUpAll(() {
      platformMapping =
          jsonDecode(platformFile.readAsStringSync()) as Map<String, Object?>;
      platformEntries = (platformMapping['entries']! as List<Object?>)
          .cast<Map<String, Object?>>();
    });

    test('上游 checkout 存在时，每个 upstreamPath 与 relatedPath 都必须存在', () {
      final Directory? upstream = _findVscodeCheckout(platformMapping);
      if (upstream == null) {
        // CI 环境没有 VS Code checkout：跳过而不是失败。
        return;
      }
      final List<String> missing = <String>[];
      for (final Map<String, Object?> entry in platformEntries) {
        final String id = entry['id']! as String;
        final List<Object?> related =
            (entry['upstreamRelatedPaths'] as List<Object?>?) ??
                const <Object?>[];
        final List<String> paths = <String>[
          entry['upstreamPath']! as String,
          ...related.cast<String>(),
        ];
        for (final String path in paths) {
          if (!File('${upstream.path}/$path').existsSync()) {
            missing.add('$id -> $path');
          }
        }
      }
      expect(
        missing,
        isEmpty,
        reason: '上游 checkout 已变化，以下 platform 路径不存在：\n${missing.join('\n')}',
      );
    });

    test('上游 checkout 存在时，条目仍落在 src/vs/platform 现有模块目录内', () {
      final Directory? upstream = _findVscodeCheckout(platformMapping);
      if (upstream == null) {
        return;
      }
      final Directory platformRoot =
          Directory('${upstream.path}/src/vs/platform');
      if (!platformRoot.existsSync()) {
        return;
      }
      final Set<String> topLevelDirs = platformRoot
          .listSync()
          .whereType<Directory>()
          .map((Directory d) => d.uri.pathSegments.where((String s) => s.isNotEmpty).last)
          .toSet();
      final List<String> orphaned = <String>[];
      for (final Map<String, Object?> entry in platformEntries) {
        // src/vs/platform/<module>/...
        final List<String> segments =
            (entry['upstreamPath']! as String).split('/');
        if (segments.length < 4) {
          orphaned.add('${entry['id']} -> ${entry['upstreamPath']}');
          continue;
        }
        final String module = segments[3];
        if (!topLevelDirs.contains(module)) {
          orphaned.add('${entry['id']} -> $module');
        }
      }
      expect(
        orphaned,
        isEmpty,
        reason: '以下条目指向的 platform 模块目录已不存在：\n${orphaned.join('\n')}',
      );
    });
  });
}
