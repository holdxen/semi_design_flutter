// Generates the snake_case filename migration map for lib/src/monaco.
//
// Rules (validated against `lints/core.yaml` `file_names` empirically):
//   - the lint accepts `^[a-z0-9_]+(\.[a-z0-9_]+)*$`, so dotted suffixes
//     (*.test.dart / *.d.dart / *.all.dart / *.wgsl.dart / *.worker.dart) stay;
//   - only the **stem segments** are snake_cased (PascalCase / lowerCamel /
//     hyphens are folded into underscores);
//   - the five colliding pairs get a manual suffix on the smaller/re-export
//     side so no two sources map to one target.
//
// Usage:
//   dart run tool/rename/gen_snake_map.dart          # write the map
//   dart run tool/rename/gen_snake_map.dart --check  # only report
import 'dart:convert';
import 'dart:io';

const String root = 'lib/src/monaco';

/// Stem -> stem overrides for files whose laddered snake_case name collides.
/// Keys are POSIX paths relative to [root].
const Map<String, String> collisions = <String, String>{
  'languages/features/css/css.worker.dart': 'css.worker_entry',
  'languages/features/typescript/ts.worker.dart': 'ts.worker_entry',
  'languages/features/html/html.worker.dart': 'html.worker_entry',
  'languages/features/json/json.worker.dart': 'json.worker_entry',
  'editor/contrib/placeholderText/browser/placeholderText.contribution.dart':
      'placeholder_text.contribution_reexport',
};

String snakeSegment(String segment) {
  if (segment.isEmpty) return segment;
  String s = segment.replaceAll('-', '_');
  s = s.replaceAllMapped(
      RegExp(r'([a-z0-9])([A-Z])'), (Match m) => '${m[1]}_${m[2]}');
  s = s.replaceAllMapped(
      RegExp(r'([A-Z]+)([A-Z][a-z])'), (Match m) => '${m[1]}_${m[2]}');
  s = s.replaceAll(RegExp(r'__+'), '_');
  return s.toLowerCase();
}

String snakeStem(String stem) {
  final List<String> parts = stem.split('.');
  return parts.map(snakeSegment).join('.');
}

void main(List<String> args) {
  final bool checkOnly = args.contains('--check');
  final Directory dir = Directory(root);
  if (!dir.existsSync()) {
    stderr.writeln('missing $root');
    exit(2);
  }

  final Map<String, String> map = <String, String>{};
  final Map<String, String> reverse = <String, String>{};
  final List<String> problems = <String>[];

  final List<File> files = dir
      .listSync(recursive: true)
      .whereType<File>()
      .where((File f) => f.path.endsWith('.dart'))
      .toList()
    ..sort((File a, File b) => a.path.compareTo(b.path));

  for (final File f in files) {
    final String rel = f.path.substring(root.length + 1);
    if (!rel.endsWith('.dart')) continue;
    final String stem = rel.substring(0, rel.length - 5);
    final String dirPart = stem.contains('/')
        ? stem.substring(0, stem.lastIndexOf('/') + 1)
        : '';
    final String baseStem = stem.substring(dirPart.length);

    final String override = collisions[rel] ?? '';
    final String newStem = override.isNotEmpty ? override : snakeStem(baseStem);
    final String newRel = '$dirPart$newStem.dart';

    if (newRel == rel) continue;

    final String? clash = reverse[newRel];
    if (clash != null) {
      problems.add('COLLISION: $rel and $clash both -> $newRel');
    }
    reverse[newRel] = rel;
    map[rel] = newRel;
  }

  // Verify no target already exists on disk except when it is itself a source.
  final Set<String> sources = map.keys.toSet();
  for (final MapEntry<String, String> e in map.entries) {
    final File target = File('$root/${e.value}');
    if (target.existsSync() && !sources.contains(e.value)) {
      problems.add('TARGET EXISTS: ${e.value} (from ${e.key})');
    }
  }

  // Verify the lint regex is satisfied.
  final RegExp lint = RegExp(r'^[a-z0-9_]+(\.[a-z0-9_]+)*$');
  final RegExp okNoUpper = RegExp(r'^[a-z0-9_]+$');
  for (final String newRel in map.values) {
    final String base = newRel.substring(newRel.lastIndexOf('/') + 1);
    final String stem = base.substring(0, base.length - 5);
    if (!lint.hasMatch(stem)) problems.add('LINT FAIL: $newRel');
  }

  // Directories that need snake_casing (validated: no collisions).
  final Set<String> allDirs = <String>{};
  for (final File f in files) {
    final List<String> parts =
        f.path.substring(root.length + 1).split('/');
    for (int i = 1; i < parts.length; i++) {
      allDirs.add(parts.sublist(0, i).join('/'));
    }
  }
  final Map<String, String> dirMap = <String, String>{};
  for (final String d in allDirs) {
    final String nd = d.split('/').map(snakeSegment).join('/');
    if (nd != d) dirMap[d] = nd;
  }
  // Directory collisions must be impossible under per-segment mapping, but
  // verify anyway.
  final Map<String, String> dirReverse = <String, String>{};
  for (final MapEntry<String, String> e in dirMap.entries) {
    final String? clash = dirReverse[e.value];
    if (clash != null) problems.add('DIR COLLISION: ${e.key} and $clash -> ${e.value}');
    dirReverse[e.value] = e.key;
    if (!okNoUpper.hasMatch(e.value.split('/').last)) {
      problems.add('DIR LINT FAIL: ${e.value}');
    }
  }

  final Map<String, Object?> out = <String, Object?>{
    'generatedAt': DateTime.now().toIso8601String(),
    'root': root,
    'fileCount': files.length,
    'renameCount': map.length,
    'dirCount': dirMap.length,
    'renames': map,
    'dirs': dirMap,
  };

  if (checkOnly) {
    stdout.writeln('would rename ${map.length} of ${files.length} files');
  } else {
    final File outFile = File('tool/rename/snake_map.json');
    outFile.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(out) + '\n');
    stdout.writeln('wrote ${outFile.path} '
        '(${map.length} renames of ${files.length} files)');
  }

  if (problems.isEmpty) {
    stdout.writeln('OK: no collisions, no pre-existing targets, lint clean');
  } else {
    stdout.writeln('PROBLEMS (${problems.length}):');
    for (final String p in problems) {
      stdout.writeln('  $p');
    }
    exitCode = 1;
  }
}
