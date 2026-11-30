// Applies the snake_case migration for lib/src/monaco: directories, files, and
// every relative / package import, export, part and path string literal.
//
// Usage:
//   dart run tool/rename/apply_snake_map.dart --dry-run
//   dart run tool/rename/apply_snake_map.dart
//
// Design notes:
//   * renames run bottom-up (deepest dir first) so parent renames never
//     invalidate already-queued child paths;
//   * import rewriting resolves each specifier against the importing file's
//     pre-migration location, so no string prefix matching is involved;
//   * doc comments (`// Port of vscode/...`) are untouched: they point at the
//     TypeScript sources, not at Dart files.
import 'dart:convert';
import 'dart:io';

const String monacoRoot = 'lib/src/monaco';
const String mapPath = 'tool/rename/snake_map.json';
const String ledgerPath = 'lib/src/monaco/PORT_PROGRESS.md';

bool dryRun = false;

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

String snakeRelPath(String relPath) =>
    relPath.split('/').map(snakeSegment).join('/');

/// Full old -> new path maps, covering every file AND directory under
/// [monacoRoot], keyed by POSIX path relative to [monacoRoot].
class RenamePlan {
  RenamePlan(this.dirs, this.files);

  /// old dir rel -> new dir rel (both relative to monacoRoot)
  final Map<String, String> dirs;
  /// old file rel -> new file rel
  final Map<String, String> files;

  /// Translates a pre-migration rel path (file or dir) to its post state.
  String translate(String rel) {
    if (files.containsKey(rel)) return files[rel]!;
    if (dirs.containsKey(rel)) return dirs[rel]!;
    // A path whose parent moved but which was not itself renamed.
    for (final MapEntry<String, String> e in dirs.entries) {
      if (rel.startsWith('${e.key}/')) {
        return '${e.value}${rel.substring(e.key.length)}';
      }
    }
    return rel;
  }
}

RenamePlan buildPlan(Map<String, String> fileRenames) {
  final Map<String, String> dirs = <String, String>{};
  final Set<String> allDirs = <String>{};
  for (final String rel in fileRenames.keys) {
    final List<String> parts = rel.split('/');
    for (int i = 1; i < parts.length; i++) {
      allDirs.add(parts.sublist(0, i).join('/'));
    }
  }
  for (final String d in allDirs) {
    final String nd = snakeRelPath(d);
    if (nd != d) dirs[d] = nd;
  }
  return RenamePlan(dirs, Map<String, String>.of(fileRenames));
}

/// Resolves `spec` (as written in [importerOld], a monacoRoot-relative path)
/// to a monacoRoot-relative path, or null when it points outside.
String? resolveSpecifier(String importerOld, String spec) {
  if (spec.contains(':')) return null; // package:/dart: schemes
  if (!spec.startsWith('.')) {
    // Bare relative: resolve against the importer's directory.
    final List<String> base = importerOld.split('/')..removeLast();
    for (final String seg in spec.split('/')) {
      if (seg == '.' || seg.isEmpty) continue;
      if (seg == '..') {
        if (base.isEmpty) return null;
        base.removeLast();
      } else {
        base.add(seg);
      }
    }
    return base.join('/');
  }
  final List<String> base = importerOld.split('/')..removeLast();
  for (final String seg in spec.split('/')) {
    if (seg == '.' || seg.isEmpty) continue;
    if (seg == '..') {
      if (base.isEmpty) return null;
      base.removeLast();
    } else {
      base.add(seg);
    }
  }
  return base.join('/');
}

/// Rewrites import/export/part/part-of directives and monaco path literals in
/// one Dart source. Returns the new content (or the original when unchanged).
String rewriteDart(
  String content,
  String importerOld, {
  required RenamePlan plan,
  required bool importerInsideMonaco,
}) {
  String mapRel(String rel) {
    final String mapped = plan.translate(rel);
    return mapped;
  }

  // ---- import / export / part '...' ----
  final RegExp directive =
      RegExp(r"^(\s*)(import|export|part)\s+'([^']+)'(.*)$", multiLine: true);
  content = content.replaceAllMapped(directive, (Match m) {
    final String indent = m[1]!;
    final String keyword = m[2]!;
    final String spec = m[3]!;
    final String rest = m[4]!;

    if (spec.startsWith('package:semi_design_flutter/src/monaco/')) {
      const String pkg = 'package:semi_design_flutter/src/monaco/';
      final String rel = spec.substring(pkg.length);
      final String mapped = mapRel(rel);
      if (mapped == rel) return m[0]!;
      return "$indent$keyword '$pkg$mapped'$rest";
    }
    // Dart also accepts bare relative specifiers (no leading './'), e.g.
    // `export 'observableInternal/index.dart'`. Treat anything that resolves
    // inside the monaco tree as relative.
    if (!spec.startsWith('.') && !importerInsideMonaco) return m[0]!;
    if (!spec.startsWith('.') && spec.contains(':') ) return m[0]!;

    // Relative specifier: resolve from the importer's OLD location.
    // When the importer lives inside monaco we translate through the plan;
    // otherwise (e.g. monaco_flutter) we must first translate the importer's
    // own path, which the caller passes as `importerOld` already translated.
    final String? targetOld = resolveSpecifier(importerOld, spec);
    if (targetOld == null) return m[0]!;
    final String targetNew = mapRel(targetOld);

    // Rebuild a relative specifier from the NEW importer path to targetNew.
    final String importerNew = mapRel(importerOld);
    final String rebuilt =
        relativeSpecifier(importerNew, targetNew, spec.contains('package:'));
    if (rebuilt == spec) return m[0]!;
    return "$indent$keyword '$rebuilt'$rest";
  });

  // ---- part of 'uri' ----
  final RegExp partOf =
      RegExp(r"^(\s*part\s+of\s+)'([^']+)'(.*)$", multiLine: true);
  content = content.replaceAllMapped(partOf, (Match m) {
    final String spec = m[2]!;
    if (spec.startsWith('package:semi_design_flutter/src/monaco/')) {
      const String pkg = 'package:semi_design_flutter/src/monaco/';
      final String rel = spec.substring(pkg.length);
      final String mapped = mapRel(rel);
      return mapped == rel
          ? m[0]!
          : "${m[1]}'$pkg$mapped'${m[3]}";
    }
    if (!spec.startsWith('.') && (!importerInsideMonaco || spec.contains(':'))) {
      return m[0]!;
    }
    final String? targetOld = resolveSpecifier(importerOld, spec);
    if (targetOld == null) return m[0]!;
    final String targetNew = mapRel(targetOld);
    // Preserve the author's style: bare specifiers stay bare, './' stays './'.
    final String rebuilt = relativeSpecifier(
        mapRel(importerOld), targetNew, false,
        bare: !spec.startsWith('.'));
    return rebuilt == spec ? m[0]! : "${m[1]}'$rebuilt'${m[3]}";
  });

  // ---- path string literals (tests read engine sources by path) ----
  final RegExp literal = RegExp(r"'lib/src/monaco/([A-Za-z0-9_/.\-]+\.dart)'");
  content = content.replaceAllMapped(literal, (Match m) {
    final String rel = m[1]!;
    final String mapped = mapRel(rel);
    return mapped == rel
        ? m[0]!
        : "'lib/src/monaco/$mapped'";
  });

  return content;
}

/// Computes the relative specifier from [fromFileNew] (a monacoRoot-relative
/// file path) to [toTargetNew] (monacoRoot-relative), preserving a trailing
/// '.dart'.
String relativeSpecifier(
    String fromFileNew, String toTargetNew, bool wasPackage,
    {bool bare = false}) {
  final List<String> from = fromFileNew.split('/')..removeLast();
  final List<String> to = toTargetNew.split('/');

  int common = 0;
  while (common < from.length &&
      common < to.length - 1 &&
      from[common] == to[common]) {
    common++;
  }
  final List<String> up = List<String>.filled(from.length - common, '..');
  final List<String> down = to.sublist(common);
  final List<String> all = <String>[...up, ...down];
  String rel = all.join('/');
  if (!rel.startsWith('.') && !bare) rel = './$rel';
  return rel;
}

void main(List<String> args) {
  dryRun = args.contains('--dry-run');
  final File mapFile = File(mapPath);
  if (!mapFile.existsSync()) {
    stderr.writeln('missing $mapPath; run gen_snake_map.dart first');
    exit(2);
  }
  final Map<String, Object?> raw =
      jsonDecode(mapFile.readAsStringSync()) as Map<String, Object?>;
  final Map<String, String> fileRenames =
      (raw['renames']! as Map<String, Object?>)
          .map((String k, Object? v) => MapEntry<String, String>(k, v! as String));

  final RenamePlan plan = buildPlan(fileRenames);
  stdout.writeln('plan: ${plan.files.length} files, ${plan.dirs.length} dirs');

  // ---------------------------------------------------------------- directories
  // Walk PARENTS-FIRST (shallow -> deep) and always address children through
  // their CURRENT (already-migrated) parent path. Renaming a parent moves all
  // descendants with it, so the child's on-disk location differs from the key
  // recorded in the plan.
  final List<String> dirsByDepth = plan.dirs.keys.toList()
    ..sort((String a, String b) => a.split('/').length.compareTo(b.split('/').length));
  int dirsRenamed = 0;
  for (final String oldRel in dirsByDepth) {
    final String slash = oldRel.contains('/')
        ? oldRel.substring(0, oldRel.lastIndexOf('/'))
        : '';
    final String baseName = oldRel.contains('/')
        ? oldRel.substring(oldRel.lastIndexOf('/') + 1)
        : oldRel;
    final String currentParent = slash.isEmpty ? '' : plan.translate(slash);
    final String currentRel =
        currentParent.isEmpty ? baseName : '$currentParent/$baseName';

    // Trust the plan for the segment: it already folded in the collision
    // overrides, and re-deriving would bypass them.
    final String newBase = plan.dirs[oldRel]!.split('/').last;
    if (newBase == baseName) {
      // Only an ancestor moved; this segment keeps its name.
      continue;
    }
    final String targetRel = currentParent.isEmpty
        ? newBase
        : '$currentParent/$newBase';

    final Directory src = Directory('$monacoRoot/$currentRel');
    final Directory dst = Directory('$monacoRoot/$targetRel');
    if (!src.existsSync()) {
      stdout.writeln('  skip missing dir $currentRel');
      continue;
    }
    if (dst.existsSync()) {
      stderr.writeln('  DIR TARGET EXISTS: $targetRel');
      exitCode = 1;
      continue;
    }
    if (!dryRun) {
      final ProcessResult r = Process.runSync(
          'git', <String>['mv', src.path, dst.path]);
      if (r.exitCode != 0) src.renameSync(dst.path);
    }
    dirsRenamed++;
  }
  stdout.writeln('dirs renamed: $dirsRenamed');

  // --------------------------------------------------------------------- files
  // Directories are already migrated, so resolve each file's CURRENT path and
  // only snake-case its basename in place.
  final List<String> fileOldPaths = plan.files.keys.toList();
  int filesRenamed = 0;
  for (final String oldRel in fileOldPaths) {
    final int slash = oldRel.lastIndexOf('/');
    final String oldDir = slash < 0 ? '' : oldRel.substring(0, slash);
    final String baseName = slash < 0 ? oldRel : oldRel.substring(slash + 1);

    final String currentDir = oldDir.isEmpty ? '' : plan.translate(oldDir);
    // Trust the plan for the basename (collision overrides live there).
    final String newBase = plan.files[oldRel]!.split('/').last;
    if (newBase == baseName) {
      // Only the parent directory moved; the file name is already final.
      continue;
    }
    final String currentRel =
        currentDir.isEmpty ? baseName : '$currentDir/$baseName';
    final String targetRel = currentDir.isEmpty ? newBase : '$currentDir/$newBase';

    final File src = File('$monacoRoot/$currentRel');
    final File dst = File('$monacoRoot/$targetRel');
    if (!src.existsSync()) {
      stdout.writeln('  skip missing file $currentRel');
      continue;
    }
    if (dst.existsSync()) {
      stderr.writeln('  FILE TARGET EXISTS: $targetRel');
      exitCode = 1;
      continue;
    }
    if (!dryRun) {
      final ProcessResult r =
          Process.runSync('git', <String>['mv', src.path, dst.path]);
      if (r.exitCode != 0) src.renameSync(dst.path);
    }
    filesRenamed++;
  }
  stdout.writeln('files renamed: $filesRenamed');

  // ------------------------------------------------- directive / literal pass
  if (dryRun) {
    stdout.writeln('dry run: skipping content rewrite');
    return;
  }

  final List<File> targets = <File>[
    ...Directory('lib').listSync(recursive: true).whereType<File>(),
    ...Directory('test').listSync(recursive: true).whereType<File>(),
    ...Directory('example').listSync(recursive: true).whereType<File>(),
    ...Directory('tool').listSync(recursive: true).whereType<File>(),
  ].where((File f) => f.path.endsWith('.dart')).toList();

  int touched = 0;
  for (final File f in targets) {
    final String original = f.readAsStringSync();
    final String path = f.path;
    final bool insideMonaco = path.startsWith('$monacoRoot/');

    // The importer's OLD monacoRoot-relative path: if the file lives inside
    // monaco it has already moved, so invert the plan to recover the old path.
    String importerOld;
    if (insideMonaco) {
      final String nowRel = path.substring(monacoRoot.length + 1);
      importerOld = invert(plan, nowRel);
    } else {
      importerOld = path; // outside monaco: only literals/package paths matter
    }

    final String updated = rewriteDart(original, importerOld,
        plan: plan, importerInsideMonaco: insideMonaco);
    if (updated != original) {
      f.writeAsStringSync(updated);
      touched++;
    }
  }
  stdout.writeln('dart files rewritten: $touched');

  // -------------------------------------------------------------------- ledger
  final File ledger = File(ledgerPath);
  if (ledger.existsSync()) {
    String text = ledger.readAsStringSync();
    int rows = 0;
    for (final MapEntry<String, String> e in plan.files.entries) {
      final String oldPath = 'lib/src/monaco/${e.key}';
      final String newPath = 'lib/src/monaco/${e.value}';
      if (text.contains(oldPath)) {
        text = text.replaceAll(oldPath, newPath);
        rows++;
      }
    }
    // Directories appear inside the same paths; sweep them too.
    for (final MapEntry<String, String> e in plan.dirs.entries) {
      final String oldPath = 'lib/src/monaco/${e.key}/';
      final String newPath = 'lib/src/monaco/${e.value}/';
      text = text.replaceAll(oldPath, newPath);
    }
    ledger.writeAsStringSync(text);
    stdout.writeln('ledger path cells updated: $rows');
  }
}

/// Maps a POST-migration monacoRoot-relative path back to its pre-migration
/// path, so directive rewriting can resolve relative specifiers as the source
/// they were written against.
String invert(RenamePlan plan, String newRel) {
  if (plan.files.containsValue(newRel)) {
    for (final MapEntry<String, String> e in plan.files.entries) {
      if (e.value == newRel) return e.key;
    }
  }
  // Longest matching dir prefix wins (deepest mapping is most specific).
  MapEntry<String, String>? best;
  for (final MapEntry<String, String> e in plan.dirs.entries) {
    if (newRel == e.value || newRel.startsWith('${e.value}/')) {
      if (best == null ||
          e.value.length > best.value.length) {
        best = e;
      }
    }
  }
  if (best != null) {
    return '${best.key}${newRel.substring(best.value.length)}';
  }
  return newRel;
}
