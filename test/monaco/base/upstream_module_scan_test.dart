// Re-derives the `src/vs/base` dependency inventory that `README.md` documents,
// from the local VS Code checkout.
//
// This is the grounding for MON-CORE-18's scope statement: the port is judged
// against the base modules the editor half of Upstream actually imports, not
// against all 576 files of `src/vs/base`.
//
// The test is skipped, not failed, when the checkout is missing or is at a
// different commit (the counts are frozen for `bfbf12b35b9`, VS Code 1.148.0).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String _expectedCommit = 'bfbf12b35b9978b92b2d341e81ade49f2b18c68c';

/// Number of distinct import specifiers (including legacy `uri` and
/// `observable` spellings without `.js`).
const int _expectedCommonSpecifiers = 70;

/// Number of module paths after normalising the legacy spellings.
const int _expectedCommonModules = 68;

const int _expectedBrowserModules = 51;

String get _vscodeRoot =>
    Platform.environment['UPSTREAM_VSCODE'] ??
    '${Platform.environment['HOME']}/Documents/Code/Html/vscode';

final RegExp _importPattern = RegExp(
  r"from\s+'[^']*base/(common|browser)/([^']+)'",
);

/// Scans `src/vs/editor/**/*.ts` and returns `(specifier count, normalised
/// module paths)` for the requested base layer.
({Set<String> specifiers, Set<String> modules}) _scan(String layer) {
  final Set<String> specifiers = <String>{};
  final Directory editor = Directory('$_vscodeRoot/src/vs/editor');
  for (final FileSystemEntity entity in editor.listSync(
    recursive: true,
    followLinks: false,
  )) {
    if (entity is! File || !entity.path.endsWith('.ts')) continue;
    final String content = entity.readAsStringSync();
    for (final RegExpMatch match in _importPattern.allMatches(content)) {
      if (match.group(1) != layer) continue;
      final String specifier = match.group(2)!;
      specifiers.add(specifier);
    }
  }
  final Set<String> modules = specifiers
      .map((String s) => s.endsWith('.js') ? s.substring(0, s.length - 3) : s)
      .toSet();
  return (specifiers: specifiers, modules: modules);
}

void main() {
  test('editor base/common dependency inventory matches the README', () {
    final Directory editor = Directory('$_vscodeRoot/src/vs/editor');
    if (!editor.existsSync()) {
      markTestSkipped('VS Code checkout not available at $_vscodeRoot');
      return;
    }
    final ProcessResult head = Process.runSync('git', <String>[
      '-C',
      _vscodeRoot,
      'rev-parse',
      'HEAD',
    ]);
    if (head.exitCode != 0 ||
        !(head.stdout as String).trim().startsWith(_expectedCommit)) {
      markTestSkipped(
        'VS Code checkout is not at $_expectedCommit '
        '(got ${(head.stdout as String).trim()})',
      );
      return;
    }

    final ({Set<String> specifiers, Set<String> modules}) common = _scan(
      'common',
    );
    final ({Set<String> specifiers, Set<String> modules}) browser = _scan(
      'browser',
    );

    expect(common.specifiers, hasLength(_expectedCommonSpecifiers));
    expect(common.modules, hasLength(_expectedCommonModules));
    expect(browser.modules, hasLength(_expectedBrowserModules));

    // The README makes specific claims about which modules are mirrored 1:1;
    // those modules must really be part of the editor's import inventory.
    for (final String module in <String>[
      'strings',
      'charCode',
      'buffer',
      'arrays',
      'arraysFind',
      'map',
      'assert',
      'cancellation',
      'diff/diff',
    ]) {
      expect(
        common.modules,
        contains(module),
        reason: 'the ported base module $module is not imported by editor code',
      );
    }
  });

  test('every captured base source exists in the checkout', () {
    final Directory editor = Directory('$_vscodeRoot/src/vs/editor');
    if (!editor.existsSync()) {
      markTestSkipped('VS Code checkout not available at $_vscodeRoot');
      return;
    }
    for (final String file in <String>[
      'strings.ts',
      'arrays.ts',
      'arraysFind.ts',
      'map.ts',
      'assert.ts',
      'charCode.ts',
      'cancellation.ts',
    ]) {
      expect(
        File('$_vscodeRoot/src/vs/base/common/$file').existsSync(),
        isTrue,
        reason: 'captured source $file',
      );
    }
  });
}
