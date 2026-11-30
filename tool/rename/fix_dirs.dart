// Second pass: snake_case any directory still containing uppercase letters.
// The first pass only collected directories that held a *renamed file*, which
// missed dirs whose files were already snake_case (e.g. features/codeEditor/
// containing only register.d.dart).
import 'dart:io';

const String monacoRoot = 'lib/src/monaco';
bool dryRun = false;

String snakeSegment(String seg) {
  String s = seg.replaceAll('-', '_');
  s = s.replaceAllMapped(
      RegExp(r'([a-z0-9])([A-Z])'), (m) => '${m[1]}_${m[2]}');
  s = s.replaceAllMapped(
      RegExp(r'([A-Z]+)([A-Z][a-z])'), (m) => '${m[1]}_${m[2]}');
  s = s.replaceAll(RegExp(r'__+'), '_');
  return s.toLowerCase();
}

void main(List<String> args) {
  dryRun = args.contains('--dry-run');

  final List<Directory> dirs = <Directory>[];
  for (final FileSystemEntity e
      in Directory(monacoRoot).listSync(recursive: true)) {
    if (e is Directory && e.path.split('/').last.contains(RegExp(r'[A-Z]'))) {
      dirs.add(e);
    }
  }
  dirs.sort((a, b) => a.path.split('/').length.compareTo(b.path.split('/').length));

  // old abs path -> new abs path, for import rewriting afterwards.
  final Map<String, String> moved = <String, String>{};
  for (final Directory d in dirs.toList()) {
    // Skip if an ancestor already moved.
    final String current = d.path;
    if (!Directory(current).existsSync()) continue;
    final int slash = current.lastIndexOf('/');
    final String parent = current.substring(0, slash);
    final String base = current.substring(slash + 1);
    final String newBase = snakeSegment(base);
    if (newBase == base) continue;
    final String target = '$parent/$newBase';
    if (Directory(target).existsSync()) {
      stderr.writeln('  TARGET EXISTS: $target');
      continue;
    }
    if (!dryRun) {
      final ProcessResult r =
          Process.runSync('git', <String>['mv', current, target]);
      if (r.exitCode != 0) Directory(current).renameSync(target);
    }
    moved[current] = target;
    stdout.writeln('${dryRun ? "would move" : "moved"} ${current.substring(monacoRoot.length + 1)} -> $newBase');
  }
  stdout.writeln('dirs processed: ${moved.length}');

  if (dryRun || moved.isEmpty) return;

  // Rewrite directives that reference any moved directory.
  final List<File> targets = <File>[
    ...Directory(monacoRoot).listSync(recursive: true).whereType<File>(),
    ...Directory('test').listSync(recursive: true).whereType<File>(),
    ...Directory('lib/monaco_flutter').listSync(recursive: true).whereType<File>(),
    ...Directory('example').listSync(recursive: true).whereType<File>(),
  ].where((File f) => f.path.endsWith('.dart')).toList();

  final RegExp directive =
      RegExp(r"^(\s*)(import|export|part)\s+'([^']+)'(.*)$", multiLine: true);
  int touched = 0;
  for (final File f in targets) {
    final String original = f.readAsStringSync();
    String updated = original;
    for (final MapEntry<String, String> e in moved.entries) {
      final String oldSeg = e.key;
      final String newSeg = e.value;
      // Match the moved directory as a path segment sequence.
      updated = updated.replaceAll(oldSeg, newSeg);
      updated = updated.replaceAll('/${oldSeg.substring(monacoRoot.length + 1)}/', '/${newSeg.substring(monacoRoot.length + 1)}/');
    }
    // Handle relative/package forms by segment name only (safe: these are
    // distinctive camelCase directory names).
    for (final MapEntry<String, String> e in moved.entries) {
      final String base = e.key.split('/').last;
      final String newBase = e.value.split('/').last;
      updated = updated.replaceAll('/$base/', '/$newBase/');
      updated = updated.replaceAll("'$base/", "'$newBase/");
    }
    if (updated != original) {
      f.writeAsStringSync(updated);
      touched++;
    }
  }
  stdout.writeln('files touched: $touched');
}
