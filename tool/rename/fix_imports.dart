// Idempotent content fixer for the post-rename monaco tree.
//
// The tree has ALREADY been renamed (files + dirs are snake_case). Some
// import/export/part specifiers still point at pre-rename paths. This pass
// works purely off the current on-disk layout: for every directive that does
// not resolve to an existing file, it looks for the unique existing file whose
// snake_case form matches, and rewrites the specifier.
//
// Usage:
//   dart run tool/rename/fix_imports.dart --dry-run
//   dart run tool/rename/fix_imports.dart
import 'dart:io';

const String monacoRoot = 'lib/src/monaco';
bool dryRun = false;

void main(List<String> args) {
  dryRun = args.contains('--dry-run');

  // ---- build the set of existing files, keyed by both current and
  //      "snake_case-normalised" path so a stale specifier can be matched.
  final List<String> allFiles = <String>[];
  for (final String base in <String>[monacoRoot, 'lib/monaco_flutter', 'test', 'example']) {
    final Directory d = Directory(base);
    if (!d.existsSync()) continue;
    for (final FileSystemEntity e in d.listSync(recursive: true)) {
      if (e is File && e.path.endsWith('.dart')) allFiles.add(e.path);
    }
  }
  final Set<String> existing = allFiles.toSet();

  /// snake_case-normalises a path segment (dirs already are; stale ones aren't).
  String normSeg(String s) {
    String t = s.replaceAll('-', '_');
    t = t.replaceAllMapped(RegExp(r'([a-z0-9])([A-Z])'), (m) => '${m[1]}_${m[2]}');
    t = t.replaceAllMapped(RegExp(r'([A-Z]+)([A-Z][a-z])'), (m) => '${m[1]}_${m[2]}');
    return t.replaceAll(RegExp(r'__+'), '_').toLowerCase();
  }

  String normPath(String p) => p.split('/').map(normSeg).join('/');

  // index: normalised path -> actual path
  final Map<String, String> byNorm = <String, String>{};
  for (final String f in allFiles) {
    byNorm[normPath(f)] = f;
  }

  /// Resolves [spec] against the directory of [importer] (absolute-ish path).
  String? resolve(String importer, String spec) {
    if (spec.contains(':') && !spec.startsWith('package:semi_design_flutter/')) {
      return null;
    }
    String rel;
    if (spec.startsWith('package:semi_design_flutter/')) {
      rel = 'lib/${spec.substring('package:semi_design_flutter/'.length)}';
    } else {
      final List<String> base = importer.split('/')..removeLast();
      for (final String seg in spec.split('/')) {
        if (seg.isEmpty || seg == '.') continue;
        if (seg == '..') {
          if (base.isEmpty) return null;
          base.removeLast();
        } else {
          base.add(seg);
        }
      }
      rel = base.join('/');
    }
    return rel;
  }

  final RegExp directive =
      RegExp(r"^(\s*)(import|export|part)\s+'([^']+)'(.*)$", multiLine: true);

  int filesTouched = 0;
  int directivesFixed = 0;
  final List<String> unresolved = <String>[];

  for (final String file in allFiles) {
    // Only touch files whose directives can point into the monaco tree.
    // Unrelated semi_* components must not be rewritten.
    final String content = File(file).readAsStringSync();
    if (!content.contains('src/monaco/') &&
        !RegExp(r"'(\.{1,2}/)*[a-zA-Z_]+/").hasMatch(content) &&
        !file.startsWith('$monacoRoot/')) {
      continue;
    }
    final String original = content;
    final String updated = original.replaceAllMapped(directive, (Match m) {
      final String indent = m[1]!;
      final String keyword = m[2]!;
      final String spec = m[3]!;
      final String rest = m[4]!;

      final String? target = resolve(file, spec);
      if (target == null) return m[0]!; // dart:/external package
      if (existing.contains(target)) return m[0]!; // already good

      final String? actual = byNorm[normPath(target)];
      if (actual == null) {
        unresolved.add('$file -> $spec');
        return m[0]!;
      }

      // Rebuild the specifier in the author's original style.
      final String newSpec;
      if (spec.startsWith('package:semi_design_flutter/')) {
        newSpec =
            'package:semi_design_flutter/${actual.substring('lib/'.length)}';
      } else {
        final List<String> from = file.split('/')..removeLast();
        final List<String> to = actual.split('/');
        int common = 0;
        while (common < from.length &&
            common < to.length - 1 &&
            from[common] == to[common]) {
          common++;
        }
        final List<String> parts = <String>[
          ...List<String>.filled(from.length - common, '..'),
          ...to.sublist(common),
        ];
        newSpec = parts.join('/');
        if (spec.startsWith('.') && !newSpec.startsWith('.')) {
          // keep the './' style
        } else if (!spec.startsWith('.') && newSpec.startsWith('.')) {
          // author used bare; drop leading './' if present
        }
      }
      if (newSpec == spec) return m[0]!;
      directivesFixed++;
      return "$indent$keyword '$newSpec'$rest";
    });

    if (updated != original) {
      if (!dryRun) File(file).writeAsStringSync(updated);
      filesTouched++;
    }
  }

  stdout.writeln('files with fixed directives: $filesTouched');
  stdout.writeln('directives rewritten: $directivesFixed');
  if (unresolved.isNotEmpty) {
    stdout.writeln('unresolved (${unresolved.length}):');
    for (final String u in unresolved.take(25)) {
      stdout.writeln('  $u');
    }
  }
}
