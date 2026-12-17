// Shared IO helpers for the MON-CORE-19 / MON-CORE-21 audit-evidence drift
// tests. This file is *not* a test on its own; it only loads the JSON
// artifacts written next to it and offers small typed accessors.
//
// The artifacts are produced by an audit-time generator (see README.md); the
// tests below pin them against the repo and against the local VS Code checkout
// so they cannot silently drift.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Directory holding the audit artifacts (repo-relative; `flutter test` runs
/// from the project root).
const String kAuditCoreDir = 'test/monaco/audit_core';

/// Upstream VS Code checkout recorded in `PORTING_MONACO_MANIFEST.json`.
/// Tests that need it skip their upstream re-check when it is absent.
const String kVscodeRoot = '/Users/zhouguiqing/Documents/Code/Html/vscode';

/// Manifest that owns the audited entries (read-only for this task).
const String kManifestPath = 'PORTING_MONACO_MANIFEST.json';

/// `src/vs/editor/test` inside the recorded VS Code checkout.
const String kUpstreamTestRoot =
    '$kVscodeRoot/src/vs/editor/test';

/// `src/vs/editor/contrib` inside the recorded VS Code checkout.
const String kUpstreamContribRoot =
    '$kVscodeRoot/src/vs/editor/contrib';

bool get hasVscodeCheckout => Directory(kVscodeRoot).existsSync();

Map<String, dynamic> readJsonMap(String repoRelativePath) {
  final File file = File(repoRelativePath);
  if (!file.existsSync()) {
    fail('missing audit artifact: $repoRelativePath (run the audit generator)');
  }
  final Object? decoded = jsonDecode(file.readAsStringSync());
  if (decoded is! Map<String, dynamic>) {
    fail('expected a JSON object at $repoRelativePath');
  }
  return decoded;
}

/// Loads one of the audit JSON artifacts from [kAuditCoreDir].
Map<String, dynamic> readAuditJson(String fileName) =>
    readJsonMap('$kAuditCoreDir/$fileName');

List<Map<String, dynamic>> mapList(Object? value, String context) {
  if (value is! List) {
    fail('$context: expected a list, got ${value.runtimeType}');
  }
  final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
  for (final Object? item in value) {
    if (item is! Map<String, dynamic>) {
      fail('$context: expected list of objects, got ${item.runtimeType}');
    }
    out.add(item);
  }
  return out;
}

List<String> stringList(Object? value, String context) {
  if (value is! List) {
    fail('$context: expected a list, got ${value.runtimeType}');
  }
  final List<String> out = <String>[];
  for (final Object? item in value) {
    if (item is! String) {
      fail('$context: expected list of strings, got ${item.runtimeType}');
    }
    out.add(item);
  }
  return out;
}

int intValue(Object? value, String context) {
  if (value is int) {
    return value;
  }
  if (value is num) {
    return value.toInt();
  }
  fail('$context: expected a number, got ${value.runtimeType}');
}

Map<String, int> intCountMap(Object? value, String context) {
  if (value is! Map) {
    fail('$context: expected a map, got ${value.runtimeType}');
  }
  final Map<String, int> out = <String, int>{};
  for (final MapEntry<Object?, Object?> entry in value.entries) {
    if (entry.key is! String) {
      fail('$context: non-string key ${entry.key.runtimeType}');
    }
    out[entry.key as String] = intValue(entry.value, '$context.${entry.key}');
  }
  return out;
}

/// Manifest entry lookup by id; fails when the entry disappeared.
Map<String, dynamic> manifestEntry(
  Map<String, dynamic> manifest,
  String id,
) {
  final List<Map<String, dynamic>> entries =
      mapList(manifest['entries'], 'manifest.entries');
  for (final Map<String, dynamic> entry in entries) {
    if (entry['id'] == id) {
      return entry;
    }
  }
  fail('manifest entry $id is missing; the audit evidence would be stale');
}

/// Recursively lists files under [root] as POSIX paths relative to [root].
List<String> listFilesRecursive(String root) {
  final Directory dir = Directory(root);
  if (!dir.existsSync()) {
    return <String>[];
  }
  final List<String> out = <String>[];
  for (final FileSystemEntity entity in dir.listSync(recursive: true)) {
    if (entity is! File) {
      continue;
    }
    final String rel = entity.path.substring(dir.path.length + 1);
    out.add(rel.replaceAll('\\', '/'));
  }
  out.sort();
  return out;
}

int lineCount(String path) {
  final File file = File(path);
  if (!file.existsSync()) {
    fail('upstream file disappeared: $path');
  }
  return file.readAsLinesSync().length;
}
