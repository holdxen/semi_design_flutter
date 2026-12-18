// 非默认 `ILinesDiffComputerOptions` 的 Upstream 运行时对照测试。
//
// 参照物 `test/monaco/diff/reference/options/*.expected.diff.json` 由
// `test/monaco/diff/tools/capture_option_variants.mjs` 用上游真实 diff 源码
// （esbuild 打包 `src/vs/editor/common/diff/linesDiffComputers.ts` 后在 Node 执行）
// 采集，见同目录 README。本测试只读 JSON，不需要 Node 或上游 checkout。
//
// 覆盖的三组变异（每组只翻转一个选项，相对 `fixtures.test.ts` 的默认值）：
//   * `subwords`  —— advanced + `extendToSubwords: true`（6 个 fixture 产生差异）
//   * `trimFalse` —— `ignoreTrimWhitespace: false`（2 个格子产生差异）
//   * `trimTrue`  —— `ignoreTrimWhitespace: true`（51 个格子产生差异）
//
// 测试分三层，任何一层失败都算失败（JSON 缺失/格子缺失一律失败，不用「跳过」掩盖）：
//   1. 元数据自洽：index.json 的 included/excluded 必须恰好覆盖 58×2×3 个格子，
//      且 sha256 与文件一致；
//   2. 逐字段对照：每个 included 格子用 Dart 重算并与上游参照 `equals`；
//   3. 结构性断言（与采集脚本重复，不依赖 Node）：子词「只扩不缩」、moves 不变、
//      legacy moves 恒空。
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/diff.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// 与上游一致：`Number.MAX_SAFE_INTEGER`。
const int _maxSafeInteger = 9007199254740991;

const String _fixturesRoot = 'test/monaco/diff/fixtures';
const String _referenceRoot = 'test/monaco/diff/reference/options';

String _read(String path) {
  final File file = File(path);
  if (!file.existsSync()) {
    fail(
      '上游参照缺失：$path\n'
      '用 test/monaco/diff/tools/capture_option_variants.mjs 重新采集'
      '（见 reference/options/README.md）。',
    );
  }
  return file.readAsStringSync();
}

String _normalize(String text) =>
    text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

class _FixtureInput {
  _FixtureInput({
    required this.folder,
    required this.firstFileName,
    required this.secondFileName,
    required this.firstContent,
    required this.secondContent,
  });

  final String folder;
  final String firstFileName;
  final String secondFileName;
  final String firstContent;
  final String secondContent;

  List<String> get firstLines => firstContent.split('\n');
  List<String> get secondLines => secondContent.split('\n');
}

_FixtureInput _readFixture(String folder) {
  final Directory dir = Directory('$_fixturesRoot/$folder');
  String? firstFileName;
  String? secondFileName;
  for (final FileSystemEntity entity in dir.listSync()) {
    final String name = entity.uri.pathSegments.last;
    if (name.startsWith('1.')) firstFileName = name;
    if (name.startsWith('2.')) secondFileName = name;
  }
  if (firstFileName == null || secondFileName == null) {
    throw StateError('missing 1.*/2.* in $folder');
  }
  return _FixtureInput(
    folder: folder,
    firstFileName: firstFileName,
    secondFileName: secondFileName,
    firstContent: _normalize(
        File('$_fixturesRoot/$folder/$firstFileName').readAsStringSync()),
    secondContent: _normalize(
        File('$_fixturesRoot/$folder/$secondFileName').readAsStringSync()),
  );
}

// --- 序列化（与上游 `fixtures.test.ts` 逐字一致） -------------------------------

String _formatRange(Range range, List<String> lines) {
  final bool toLastChar =
      range.endColumn == lines[range.endLineNumber - 1].length + 1;
  return '[${range.startLineNumber},${range.startColumn} -> '
      '${range.endLineNumber},${range.endColumn}${toLastChar ? ' EOL' : ''}]';
}

/// 已按 `fixtures.test.ts` 序列化好的 change。
///
/// 测试里既有「直接拿参照 JSON 当期望」的对照，也有「Dart 两种选项输出互相比」的
/// 断言；两者都用这个轻量结构（`diffs` + `moves`），避免为一个 `LinesDiff`
/// 编造 `content` / `fileName`。
class _SerializedDiff {
  _SerializedDiff(this.diffs, this.moves);

  final List<Map<String, Object?>> diffs;
  final List<Map<String, Object?>> moves;

  @override
  bool operator ==(Object other) =>
      other is _SerializedDiff &&
      _deepEquals(diffs, other.diffs) &&
      _deepEquals(moves, other.moves);

  @override
  int get hashCode => Object.hash(jsonEncode(diffs), jsonEncode(moves));
}

_SerializedDiff _serializeDiff(
  LinesDiff diff,
  List<String> originalLines,
  List<String> modifiedLines,
) {
  return _SerializedDiff(
    _getDiffs(diff.changes, originalLines, modifiedLines),
    diff.moves
        .map<Map<String, Object?>>((MovedText v) => <String, Object?>{
              'originalRange': v.lineRangeMapping.original.toString(),
              'modifiedRange': v.lineRangeMapping.modified.toString(),
              'changes': _getDiffs(v.changes, originalLines, modifiedLines),
            })
        .toList(),
  );
}

List<Map<String, Object?>> _getDiffs(
  List<DetailedLineRangeMapping> changes,
  List<String> originalLines,
  List<String> modifiedLines,
) {
  for (final DetailedLineRangeMapping c in changes) {
    RangeMapping.assertSorted(c.innerChanges ?? const <RangeMapping>[]);
  }
  return changes.map<Map<String, Object?>>((DetailedLineRangeMapping c) {
    return <String, Object?>{
      'originalRange': c.original.toString(),
      'modifiedRange': c.modified.toString(),
      'innerChanges': c.innerChanges
          ?.map<Map<String, Object?>>((RangeMapping ic) => <String, Object?>{
                'originalRange':
                    _formatRange(ic.originalRange, originalLines),
                'modifiedRange':
                    _formatRange(ic.modifiedRange, modifiedLines),
              })
          .toList(),
    };
  }).toList();
}

/// 参照文件里一个格子的完整序列化（含 `original` / `modified` 的 content）。
Map<String, Object?> _serializeFixtureCell(
  LinesDiff diff,
  _FixtureInput fixture,
) {
  final List<Map<String, Object?>> moves = diff.moves
      .map<Map<String, Object?>>((MovedText v) => <String, Object?>{
            'originalRange': v.lineRangeMapping.original.toString(),
            'modifiedRange': v.lineRangeMapping.modified.toString(),
            'changes': _getDiffs(
                v.changes, fixture.firstLines, fixture.secondLines),
          })
      .toList();
  return <String, Object?>{
    'original': <String, Object?>{
      'content': fixture.firstContent,
      'fileName': './${fixture.firstFileName}',
    },
    'modified': <String, Object?>{
      'content': fixture.secondContent,
      'fileName': './${fixture.secondFileName}',
    },
    'diffs':
        _getDiffs(diff.changes, fixture.firstLines, fixture.secondLines),
    if (moves.isNotEmpty) 'moves': moves,
  };
}

// --- 关键路径（对应上游 `assertDiffCorrectness`） -------------------------------

int _offsetOf(List<int> lineStarts, Position position) =>
    lineStarts[position.lineNumber - 1] + position.column - 1;

List<int> _lineStarts(String text) {
  final List<int> starts = <int>[0];
  for (int i = 0; i < text.length; i++) {
    if (text.codeUnitAt(i) == 0x0A) starts.add(i + 1);
  }
  return starts;
}

/// 把全部 innerChanges 应用到原文，必须重建 modified
/// （上游 `assertDiffCorrectness`；`ignoreTrimWhitespace == false` 时才成立）。
String _applyInnerChanges(
  LinesDiff diff,
  String original,
  String modified,
) {
  final ArrayText modifiedText = ArrayText(modified.split('\n'));
  final List<(int, int, String)> edits = <(int, int, String)>[];
  for (final DetailedLineRangeMapping c in diff.changes) {
    final List<RangeMapping> inner = c.innerChanges ??
        <RangeMapping>[
          c.toRangeMapping2(original.split('\n'), modified.split('\n'))
        ];
    for (final RangeMapping m in inner) {
      final String replacement = modifiedText.getValueOfRange(m.modifiedRange);
      edits.add((
        _offsetOf(_lineStarts(original), m.originalRange.getStartPosition()),
        _offsetOf(_lineStarts(original), m.originalRange.getEndPosition()),
        replacement,
      ));
    }
  }
  edits.sort(((int, int, String) a, (int, int, String) b) => a.$1 - b.$1);
  final StringBuffer out = StringBuffer();
  int cursor = 0;
  for (final (int start, int end, String text) in edits) {
    if (start < cursor) {
      throw StateError('overlapping innerChanges');
    }
    out.write(original.substring(cursor, start));
    out.write(text);
    cursor = end;
  }
  out.write(original.substring(cursor));
  return out.toString();
}

// --- 结构性断言（与 capture_option_variants.mjs 的同名断言一一对应） -------------

/// [extendToSubwords] 的去重语义：innerChange 条数不变时逐条「只扩不缩」。
List<String> _assertSubwordNeverShrinks(LinesDiff baseline, LinesDiff toggled) {
  final List<RangeMapping> base =
      baseline.changes.expand((DetailedLineRangeMapping c) =>
          c.innerChanges ?? const <RangeMapping>[]).toList();
  final List<RangeMapping> sub =
      toggled.changes.expand((DetailedLineRangeMapping c) =>
          c.innerChanges ?? const <RangeMapping>[]).toList();
  if (base.length != sub.length) return const <String>[];
  final List<String> failures = <String>[];
  for (int i = 0; i < base.length; i++) {
    final Range b = base[i].originalRange;
    final Range s = sub[i].originalRange;
    if (b.startLineNumber != s.startLineNumber ||
        b.endLineNumber != s.endLineNumber ||
        s.startColumn > b.startColumn ||
        s.endColumn < b.endColumn) {
      failures.add('innerChange #$i shrank: $b -> $s');
    }
  }
  return failures;
}

/// 每个 change 的「字符列跨度 + 跨行数」总和；子词扩展后不得减少。
///
/// 采集脚本（JS）里 `c.original.toString()` 的 `Range` 带列信息，所以脚本直接对
/// `Range` 求和；Dart 的 `DetailedLineRangeMapping.original/modified` 是
/// `LineRange`（只有行）。这里改用同口径的**字符级**等价量：把每个 change 的
/// `innerChanges` 的列跨度 + 行跨度逐条累加（`innerChanges` 是行跨度的来源）。
int _totalChangeWidth(LinesDiff diff) {
  int width(Range r) =>
      r.endColumn - r.startColumn + (r.endLineNumber - r.startLineNumber);
  return diff.changes.fold<int>(0, (int acc, DetailedLineRangeMapping c) {
    final List<RangeMapping> inner = c.innerChanges ?? const <RangeMapping>[];
    final int innerWidth = inner.fold<int>(
        0, (int a, RangeMapping m) => a + width(m.originalRange) + width(m.modifiedRange));
    final int lineWidth = (c.original.endLineNumberExclusive - c.original.startLineNumber) +
        (c.modified.endLineNumberExclusive - c.modified.startLineNumber);
    return acc + innerWidth + lineWidth;
  });
}

/// move 集合（行区间）不受 options 影响。
String _moveKeys(LinesDiff diff) => diff.moves
    .map((MovedText v) =>
        '${v.lineRangeMapping.original}|${v.lineRangeMapping.modified}')
    .join(',');


// --- sha256（纯 Dart，避免为测试引入 `crypto` 依赖） ------------------------------

const List<int> _k = <int>[
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
  0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
  0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
  0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
  0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
  0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
  0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
  0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
  0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

int _rotr(int x, int n) => ((x >> n) | (x << (32 - n))) & 0xFFFFFFFF;

/// RFC 6234 SHA-256（只用于校验参照文件的完整性）。
String _sha256Hex(List<int> input) {
  final List<int> h = <int>[
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
    0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
  ];
  final int bitLength = input.length * 8;
  final List<int> data = List<int>.of(input)..add(0x80);
  while (data.length % 64 != 56) {
    data.add(0);
  }
  for (int i = 7; i >= 0; i--) {
    data.add((bitLength >> (i * 8)) & 0xFF);
  }
  final List<int> w = List<int>.filled(64, 0);
  for (int chunk = 0; chunk < data.length; chunk += 64) {
    for (int i = 0; i < 16; i++) {
      final int o = chunk + i * 4;
      w[i] = (data[o] << 24) | (data[o + 1] << 16) | (data[o + 2] << 8) | data[o + 3];
    }
    for (int i = 16; i < 64; i++) {
      final int s0 = _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
      final int s1 = _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xFFFFFFFF;
    }
    int a = h[0], b = h[1], c = h[2], d = h[3];
    int e = h[4], f = h[5], g = h[6], hh = h[7];
    for (int i = 0; i < 64; i++) {
      final int s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
      final int ch = (e & f) ^ ((~e & 0xFFFFFFFF) & g);
      final int t1 = (hh + s1 + ch + _k[i] + w[i]) & 0xFFFFFFFF;
      final int s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
      final int maj = (a & b) ^ (a & c) ^ (b & c);
      final int t2 = (s0 + maj) & 0xFFFFFFFF;
      hh = g;
      g = f;
      f = e;
      e = (d + t1) & 0xFFFFFFFF;
      d = c;
      c = b;
      b = a;
      a = (t1 + t2) & 0xFFFFFFFF;
    }
    h[0] = (h[0] + a) & 0xFFFFFFFF;
    h[1] = (h[1] + b) & 0xFFFFFFFF;
    h[2] = (h[2] + c) & 0xFFFFFFFF;
    h[3] = (h[3] + d) & 0xFFFFFFFF;
    h[4] = (h[4] + e) & 0xFFFFFFFF;
    h[5] = (h[5] + f) & 0xFFFFFFFF;
    h[6] = (h[6] + g) & 0xFFFFFFFF;
    h[7] = (h[7] + hh) & 0xFFFFFFFF;
  }
  return h.map((int v) => v.toRadixString(16).padLeft(8, '0')).join();
}

// --- 参照模型 -----------------------------------------------------------------

class _Variant {
  _Variant(this.id, this.file, this.document);

  final String id;
  final String file;
  final Map<String, Object?> document;

  Map<String, Object?>? cell(String folder, String algorithm) {
    final Map<String, Object?>? byAlgorithm =
        document[folder] as Map<String, Object?>?;
    return byAlgorithm?[algorithm] as Map<String, Object?>?;
  }
}

ILinesDiffComputerOptions _options(Map<String, Object?> json) {
  final Object? max = json['maxComputationTimeMs'];
  return ILinesDiffComputerOptions(
    ignoreTrimWhitespace: json['ignoreTrimWhitespace']! as bool,
    // 上游用 `Number.MAX_SAFE_INTEGER`；JSON 里就是 9007199254740991。
    maxComputationTimeMs: max is num ? max.toInt() : _maxSafeInteger,
    computeMoves: json['computeMoves']! as bool,
    extendToSubwords: json['extendToSubwords']! as bool,
  );
}

Map<String, Object?> _diff(
  String algorithm,
  _FixtureInput fixture,
  Map<String, Object?> options,
) {
  final ILinesDiffComputerOptions opts = _options(options);
  final LinesDiff diff = algorithm == 'legacy'
      ? LegacyLinesDiffComputer()
          .computeDiff(fixture.firstLines, fixture.secondLines, opts)
      : DefaultLinesDiffComputer()
          .computeDiff(fixture.firstLines, fixture.secondLines, opts);
  return _serializeFixtureCell(diff, fixture);
}

void main() {
  final Map<String, Object?> index =
      jsonDecode(_read('$_referenceRoot/index.json')) as Map<String, Object?>;

  final List<String> folders = Directory(_fixturesRoot)
      .listSync()
      .whereType<Directory>()
      .map<String>((Directory d) =>
          d.uri.pathSegments.where((String s) => s.isNotEmpty).last)
      .toList()
    ..sort();

  final List<Map<String, Object?>> variants =
      (index['variants']! as List<Object?>).cast<Map<String, Object?>>();

  final Map<String, _Variant> variantById = <String, _Variant>{
    for (final Map<String, Object?> v in variants)
      v['id']! as String: _Variant(
        v['id']! as String,
        v['file']! as String,
        jsonDecode(_read('$_referenceRoot/${v['file']}'))
            as Map<String, Object?>,
      ),
  };

  group('option variants reference', () {
    test('index covers every (fixture, algorithm, variant) cell exactly once', () {
      expect(folders.length, 58, reason: 'fixture corpus changed');
      expect(variants.length, 3);
      expect(variants.map((Map<String, Object?> v) => v['id']).toList(),
          <String>['subwords', 'trimFalse', 'trimTrue']);
      expect(index['fixtures'], 58);

      const Map<String, List<String>> algorithmsByVariant =
          <String, List<String>>{
        'subwords': <String>['advanced'],
        'trimFalse': <String>['legacy', 'advanced'],
        'trimTrue': <String>['legacy', 'advanced'],
      };

      int dimension = 0;
      final Set<String> seen = <String>{};
      for (final Map<String, Object?> variant in variants) {
        final String id = variant['id']! as String;
        final List<String> algorithms = algorithmsByVariant[id]!;
        dimension += folders.length * algorithms.length;
        for (final Map<String, Object?> cell
            in (variant['included']! as List<Object?>)
                .cast<Map<String, Object?>>()) {
          final String key =
              '$id/${cell['fixture']}/${cell['algorithm']}';
          expect(seen.add(key), isTrue, reason: 'duplicate cell $key');
        }
        for (final Map<String, Object?> cell
            in (variant['excluded']! as List<Object?>)
                .cast<Map<String, Object?>>()) {
          final String key =
              '$id/${cell['fixture']}/${cell['algorithm']}';
          expect(seen.add(key), isTrue, reason: 'duplicate cell $key');
        }
        expect(
          variant['includedCount'],
          (variant['included']! as List<Object?>).length,
          reason: '$id includedCount drifted',
        );
        expect(
          variant['excludedCount'],
          (variant['excluded']! as List<Object?>).length,
          reason: '$id excludedCount drifted',
        );
        expect(variant['invariantFailures'], isEmpty,
            reason: '$id captured with invariant failures');
        // 采集脚本必须把「该格有没有落盘」与 index 对齐。
        for (final Map<String, Object?> cell
            in (variant['included']! as List<Object?>)
                .cast<Map<String, Object?>>()) {
          expect(
            variantById[id]!
                .cell(cell['fixture']! as String, cell['algorithm']! as String),
            isNotNull,
            reason: '${cell['fixture']}/${cell['algorithm']} missing from '
                '${variant['file']}',
          );
        }
      }
      // 每个 variant 只列它自己涉及的算法：subwords 只有 advanced（58 格），
      // trimFalse / trimTrue 各 116 格（58 × 2）。legacy × extendToSubwords 在
      // 上游根本不存在，不计入维度。
      expect(dimension, 58 * (1 + 2 + 2));
      expect(index['totalIncluded'], seen.length - (index['totalExcluded']! as int));
    });

    test('file sha256 matches index', () {
      for (final Map<String, Object?> file
          in (index['files']! as List<Object?>).cast<Map<String, Object?>>()) {
        final String path = '$_referenceRoot/${file['file']}';
        final String digest = _sha256Hex(File(path).readAsBytesSync());
        expect(digest, file['sha256'], reason: '$path drifted');
      }
    });

    test('variant headers declare the option they capture', () {
      for (final Map<String, Object?> variant in variants) {
        final _Variant loaded = variantById[variant['id']]!;
        expect(loaded.document['variant'], variant['id']);
        expect(loaded.document['algorithms'], variant['algorithms']);
        expect(loaded.document['toggles'], variant['toggles']);
        expect(loaded.document['optionJson'], variant['optionJson']);
      }
    });

    test('every included cell of every variant matches upstream runtime output',
        () {
      final List<String> mismatches = <String>[];
      int compared = 0;
      for (final Map<String, Object?> variant in variants) {
        final _Variant loaded = variantById[variant['id']]!;
        for (final Map<String, Object?> cell
            in (variant['included']! as List<Object?>)
                .cast<Map<String, Object?>>()) {
          final String folder = cell['fixture']! as String;
          final String algorithm = cell['algorithm']! as String;
          final _FixtureInput fixture = _readFixture(folder);
          final Map<String, Object?> actual = _diff(
            algorithm,
            fixture,
            cell['optionJson']! as Map<String, Object?>,
          );
          final Map<String, Object?>? expected =
              loaded.cell(folder, algorithm);
          compared++;
          if (!_deepEquals(actual, expected)) {
            mismatches.add('${variant['id']}/$folder/$algorithm');
          }
        }
      }
      expect(compared, index['totalIncluded']);
      expect(mismatches, isEmpty, reason: 'mismatched cells: $mismatches');
    });
  });

  /// 每个 included 格子一个独立用例：失败信息定位到 (variant, fixture, 算法)。
  for (final Map<String, Object?> variant in variants) {
    final _Variant loaded = variantById[variant['id']]!;
    for (final Map<String, Object?> cell
        in (variant['included']! as List<Object?>).cast<Map<String, Object?>>()) {
      final String folder = cell['fixture']! as String;
      final String algorithm = cell['algorithm']! as String;
      test('${variant['id']} $folder $algorithm matches upstream', () {
        final _FixtureInput fixture = _readFixture(folder);
        expect(
          _diff(algorithm, fixture, cell['optionJson']! as Map<String, Object?>),
          equals(loaded.cell(folder, algorithm)),
        );
      });
    }
  }

  group('option semantics', () {
    test('excluded cells reproduce the *.expected.diff.json output', () {
      // excluded 的两种原因（默认侧 / 变异无差异）都意味着：用该格的选项运行，
      // 结果必须与默认选项的 `*.expected.diff.json` 完全一致。
      final List<String> mismatches = <String>[];
      int compared = 0;
      for (final Map<String, Object?> variant in variants) {
        for (final Map<String, Object?> cell
            in (variant['excluded']! as List<Object?>)
                .cast<Map<String, Object?>>()) {
          final String folder = cell['fixture']! as String;
          final String algorithm = cell['algorithm']! as String;
          // 每个 excluded 格子都带上「该格在该 variant 下应使用的选项」：
          //   * defaultSide —— 默认值那侧，即 `*.expected.diff.json` 的选项；
          //   * 其余（unsupported / noObservableDifference）—— toggles 翻转后的选项。
          // 两者运行结果都必须与 `*.expected.diff.json` 逐字段相同。
          final _FixtureInput fixture = _readFixture(folder);
          final Map<String, Object?> actual = _diff(
            algorithm,
            fixture,
            _variantOptionsForExcludedCell(variant, folder, cell),
          );
          compared++;
          if (!_deepEquals(actual, _readExistingExpected(folder, algorithm))) {
            mismatches.add('${variant['id']}/$folder/$algorithm');
          }
        }
      }
      expect(compared, index['totalExcluded']);
      expect(mismatches, isEmpty, reason: 'mismatched excluded cells: $mismatches');
    });

    test('subwords keeps every fixture covered by a reference file', () {
      final Map<String, Object?> variant = variants.firstWhere(
          (Map<String, Object?> v) => v['id'] == 'subwords');
      final Set<String> covered = <String>{
        for (final Map<String, Object?> cell
            in (variant['included']! as List<Object?>)
                .cast<Map<String, Object?>>())
          cell['fixture']! as String,
      };
      expect(covered.length, 6);
      // 其余 52 个 fixture 在子词模式下与默认输出相同，由既有 expected 覆盖。
      expect(folders.length - covered.length, 52);
    });

    test('subwords structural invariants: never shrink, moves unchanged', () {
      final Map<String, Object?> variant = variants.firstWhere(
          (Map<String, Object?> v) => v['id'] == 'subwords');
      final List<String> innerChangeCountChanged =
          (variant['innerChangeCountChanged']! as List<Object?>)
              .cast<String>();
      final List<String> failures = <String>[];
      final List<String> actuallyChanged = <String>[];
      for (final String folder in folders) {
        final _FixtureInput fixture = _readFixture(folder);
        final Map<String, Object?> baselineOptions =
            <String, Object?>{
          ...(variant['baselineOptions']! as Map<String, Object?>),
          'ignoreTrimWhitespace': folder.contains('trimws'),
        };
        final Map<String, Object?> toggledOptions = <String, Object?>{
          ...(variant['optionJson']! as Map<String, Object?>),
          'ignoreTrimWhitespace': folder.contains('trimws'),
        };
        final ILinesDiffComputerOptions base = _options(baselineOptions);
        final ILinesDiffComputerOptions sub = _options(toggledOptions);
        final DefaultLinesDiffComputer computer = DefaultLinesDiffComputer();
        final LinesDiff baseline = computer.computeDiff(
            fixture.firstLines, fixture.secondLines, base);
        final LinesDiff toggled = computer.computeDiff(
            fixture.firstLines, fixture.secondLines, sub);

        failures.addAll(_assertSubwordNeverShrinks(baseline, toggled)
            .map((String m) => '$folder: $m'));
        if (_totalChangeWidth(toggled) < _totalChangeWidth(baseline)) {
          failures.add('$folder: total change width shrank '
              '(${_totalChangeWidth(baseline)} -> ${_totalChangeWidth(toggled)})');
        }
        if (_moveKeys(baseline) != _moveKeys(toggled)) {
          failures.add('$folder: moves changed under extendToSubwords');
        }
        if (_serializeDiff(baseline, fixture.firstLines, fixture.secondLines) !=
            _serializeDiff(toggled, fixture.firstLines, fixture.secondLines)) {
          actuallyChanged.add(folder);
        }
      }
      expect(failures, isEmpty, reason: 'subword invariants: $failures');
      // 上游运行时数据：58 个 fixture 中恰好 6 个产生差异。
      expect(actuallyChanged, <String>[
        'method-splitting',
        'noisy-move1',
        'random-match-2',
        'ts-example2-ts',
        'ts-fragmented-eager-diffing',
        'word-shared-letters',
      ]);
      // innerChange 条数变化（上游扩展后重新分配，随后仍只扩不缩）。
      expect(innerChangeCountChanged, <String>[
        'subwords/noisy-move1/advanced: 22 -> 20',
        'subwords/random-match-2/advanced: 7 -> 5',
        'subwords/word-shared-letters/advanced: 12 -> 11',
      ]);
    });

    test('legacy moves are always empty', () {
      for (final String folder in folders) {
        final _FixtureInput fixture = _readFixture(folder);
        for (final bool ignoreTrimWhitespace in <bool>[false, true]) {
          final LinesDiff diff = LegacyLinesDiffComputer().computeDiff(
            fixture.firstLines,
            fixture.secondLines,
            ILinesDiffComputerOptions(
              ignoreTrimWhitespace: ignoreTrimWhitespace,
              maxComputationTimeMs: _maxSafeInteger,
              computeMoves: true,
              extendToSubwords: true,
            ),
          );
          expect(diff.moves, isEmpty, reason: '$folder legacy moves');
        }
      }
    });

    test('trimWhitespace change counts move in both directions (no monotonicity)',
        () {
      // 记录上游真实行为：`ignoreTrimWhitespace: false` 的 change 数既可能多于
      // 也可能少于 `true`。这里断言的正是「不是单调的」，防止后人把
      // `count(false) >= count(true)` 当成不变量写进代码。
      final List<String> increased = <String>[];
      final List<String> decreased = <String>[];
      for (final String folder in folders) {
        final _FixtureInput fixture = _readFixture(folder);
        for (final (String, ILinesDiffComputer) algorithm
            in <(String, ILinesDiffComputer)>[
          ('legacy', LegacyLinesDiffComputer()),
          ('advanced', DefaultLinesDiffComputer()),
        ]) {
          LinesDiff run(bool ignoreTrimWhitespace) =>
              algorithm.$2.computeDiff(
                fixture.firstLines,
                fixture.secondLines,
                ILinesDiffComputerOptions(
                  ignoreTrimWhitespace: ignoreTrimWhitespace,
                  maxComputationTimeMs: _maxSafeInteger,
                  computeMoves: true,
                ),
              );
          final int withoutTrim = run(false).changes.length;
          final int withTrim = run(true).changes.length;
          if (withTrim > withoutTrim) increased.add('${algorithm.$1}/$folder');
          if (withTrim < withoutTrim) decreased.add('${algorithm.$1}/$folder');
        }
      }
      expect(increased, isNotEmpty);
      expect(decreased, isNotEmpty);
      expect(increased.first, 'legacy/false-positive-move');
      expect(decreased.first, 'legacy/just-whitespace');
    });

    test('trimFalse reconstructs the modified document', () {
      // `ignoreTrimWhitespace: false` 时上游 `assertDiffCorrectness` 要求把
      // innerChanges 应用到原文能重建 modified；这里对两个校验语料 + 6 个
      // 子词差异语料都做一遍（advanced 算法）。
      const List<String> samples = <String>[
        'invalid-diff-trimws',
        'issue-202147-trimws',
        'method-splitting',
        'noisy-move1',
        'random-match-2',
        'ts-example2-ts',
        'ts-fragmented-eager-diffing',
        'word-shared-letters',
      ];
      for (final String folder in samples) {
        final _FixtureInput fixture = _readFixture(folder);
        final LinesDiff diff = DefaultLinesDiffComputer().computeDiff(
          fixture.firstLines,
          fixture.secondLines,
          const ILinesDiffComputerOptions(
            ignoreTrimWhitespace: false,
            maxComputationTimeMs: _maxSafeInteger,
            computeMoves: true,
          ),
        );
        expect(
          _applyInnerChanges(diff, fixture.firstContent, fixture.secondContent),
          fixture.secondContent,
          reason: '$folder innerChanges must reconstruct modified',
        );
      }
    });
  });
}


/// 某个 excluded 格子在该 variant 下「应当与 `*.expected.diff.json` 相同」的选项。
///
///   * `defaultSide`（该格取值就是 fixtures.test.ts 的默认值）：直接沿用默认选项；
///   * `unsupported`（legacy 不读 extendToSubwords）：翻转后的选项，legacy 忽略它；
///   * `noObservableDifference`：翻转后的选项，上游在这两个取值上输出相同。
///
/// 三种情况都必须与 `*.expected.diff.json` 逐字段一致 —— 这正是「excluded 不代表
/// 未覆盖」的依据。
Map<String, Object?> _variantOptionsForExcludedCell(
  Map<String, Object?> variant,
  String folder,
  Map<String, Object?> cell,
) {
  final bool isDefaultSide = (cell['reasons']! as List<Object?>)
      .any((Object? r) => (r! as String).startsWith('该格就是 fixtures.test.ts'));
  return <String, Object?>{
    ...(variant['optionJson']! as Map<String, Object?>),
    'ignoreTrimWhitespace': isDefaultSide
        ? folder.contains('trimws')
        : (variant['toggles']! as Map<String, Object?>)['ignoreTrimWhitespace']
            as bool? ??
            folder.contains('trimws'),
  };
}

Map<String, Object?> _readExistingExpected(String folder, String algorithm) {
  return jsonDecode(
    _read('$_fixturesRoot/$folder/$algorithm.expected.diff.json'),
  ) as Map<String, Object?>;
}

/// 深比较（与 `expect(actual, equals(expected))` 语义一致，但返回 bool）。
bool _deepEquals(Object? a, Object? b) {
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final Object? key in a.keys) {
      if (!b.containsKey(key)) return false;
      if (!_deepEquals(a[key], b[key])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (!_deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}
