// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/services/languagesAssociations.test.ts
// @bfbf12b — all ten cases preserved.
// ---------------------------------------------------------------------------

import '../../../../base/common/uri.dart' show URI;
import '../../../common/services/languages_associations.dart'
    show
        ILanguageAssociation,
        getMimeTypes,
        registerConfiguredLanguageAssociation,
        registerPlatformLanguageAssociation;

void _platform(String id, String mime, {String? extension, String? filename,
        String? filepattern, RegExp? firstline}) =>
    registerPlatformLanguageAssociation(ILanguageAssociation(
        id: id,
        mime: mime,
        extension: extension,
        filename: filename,
        filepattern: filepattern,
        firstline: firstline));

void _configured(String id, String mime, {String? extension}) =>
    registerConfiguredLanguageAssociation(ILanguageAssociation(
        id: id, mime: mime, extension: extension));

void _assertMimes(URI uri, List<String> expected, [String? firstLine]) {
  final List<String> guess = getMimeTypes(uri, firstLine);
  assert(_listEq(guess, expected), 'expected $expected, got $guess');
}

bool _listEq(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// 1:1: `test('Dynamically Register Text Mime')`
void testDynamicallyRegisterTextMime() {
  _assertMimes(URI.file('foo.monaco'), <String>['application/unknown']);
  _platform('monaco', 'text/monaco', extension: '.monaco');
  _assertMimes(URI.file('foo.monaco'), <String>['text/monaco', 'text/plain']);
  _assertMimes(URI.file('.monaco'), <String>['text/monaco', 'text/plain']);
  _platform('codefile', 'text/code', filename: 'Codefile');
  _assertMimes(URI.file('Codefile'), <String>['text/code', 'text/plain']);
  _assertMimes(URI.file('foo.Codefile'), <String>['application/unknown']);
  _platform('docker', 'text/docker', filepattern: 'Docker*');
  _assertMimes(URI.file('Docker-debug'), <String>['text/docker', 'text/plain']);
  _assertMimes(URI.file('docker-PROD'), <String>['text/docker', 'text/plain']);
  _platform('niceregex', 'text/nice-regex', firstline: RegExp('RegexesAreNice'));
  _assertMimes(URI.file('Randomfile.noregistration'),
      <String>['text/nice-regex', 'text/plain'], 'RegexesAreNice');
  _assertMimes(URI.file('Randomfile.noregistration'),
      <String>['application/unknown'], 'RegexesAreNotNice');
  _assertMimes(URI.file('Codefile'), <String>['text/code', 'text/plain'],
      'RegexesAreNice');
}

/// 1:1: `test('Mimes Priority')`
void testMimesPriority() {
  _platform('monaco', 'text/monaco', extension: '.monaco');
  _platform('foobar', 'text/foobar', firstline: RegExp('foobar'));
  _assertMimes(URI.file('foo.monaco'), <String>['text/monaco', 'text/plain']);
  _assertMimes(URI.file('foo.monaco'), <String>['text/monaco', 'text/plain'], 'foobar');
  _platform('docker', 'text/winner', filename: 'dockerfile');
  _platform('docker', 'text/looser', filepattern: 'dockerfile*');
  _assertMimes(URI.file('dockerfile'), <String>['text/winner', 'text/plain']);
  _platform('azure-looser', 'text/azure-looser', firstline: RegExp('azure'));
  _platform('azure-winner', 'text/azure-winner', firstline: RegExp('azure'));
  _assertMimes(URI.file('azure'), <String>['text/azure-winner', 'text/plain'], 'azure');
}

/// 1:1: `test('Specificity priority 1')`
void testSpecificity1() {
  _platform('monaco2', 'text/monaco2', extension: '.monaco2');
  _platform('monaco2', 'text/specific-monaco2', filename: 'specific.monaco2');
  _assertMimes(URI.file('specific.monaco2'),
      <String>['text/specific-monaco2', 'text/plain']);
  _assertMimes(URI.file('foo.monaco2'), <String>['text/monaco2', 'text/plain']);
}

/// 1:1: `test('Specificity priority 2')`
void testSpecificity2() {
  _platform('monaco3', 'text/specific-monaco3', filename: 'specific.monaco3');
  _platform('monaco3', 'text/monaco3', extension: '.monaco3');
  _assertMimes(URI.file('specific.monaco3'),
      <String>['text/specific-monaco3', 'text/plain']);
  _assertMimes(URI.file('foo.monaco3'), <String>['text/monaco3', 'text/plain']);
}

/// 1:1: `test('Mimes Priority - Longest Extension wins')`
void testLongestExtension() {
  _platform('monaco', 'text/monaco', extension: '.monaco');
  _platform('monaco', 'text/monaco-xml', extension: '.monaco.xml');
  _platform('monaco', 'text/monaco-xml-build', extension: '.monaco.xml.build');
  _assertMimes(URI.file('foo.monaco'), <String>['text/monaco', 'text/plain']);
  _assertMimes(URI.file('foo.monaco.xml'),
      <String>['text/monaco-xml', 'text/plain']);
  _assertMimes(URI.file('foo.monaco.xml.build'),
      <String>['text/monaco-xml-build', 'text/plain']);
}

/// 1:1: `test('Mimes Priority - User configured wins')`
void testConfiguredWins() {
  _configured('monaco', 'text/monaco', extension: '.monaco.xnl');
  _platform('monaco', 'text/monaco-xml', extension: '.monaco.xml');
  _assertMimes(URI.file('foo.monaco.xnl'),
      <String>['text/monaco', 'text/plain']);
}

/// 1:1: `test('Mimes Priority - Pattern matches on path if specified')`
void testPatternOnPath() {
  _platform('monaco', 'text/monaco', filepattern: '**/dot.monaco.xml');
  _platform('other', 'text/other', filepattern: '*ot.other.xml');
  _assertMimes(URI.file('/some/path/dot.monaco.xml'),
      <String>['text/monaco', 'text/plain']);
}

/// 1:1: `test('Mimes Priority - Last registered mime wins')`
void testLastRegisteredWins() {
  _platform('monaco', 'text/monaco', filepattern: '**/dot.monaco.xml');
  _platform('other', 'text/other', filepattern: '**/dot.monaco.xml');
  _assertMimes(URI.file('/some/path/dot.monaco.xml'),
      <String>['text/other', 'text/plain']);
}

/// 1:1: `test('Data URIs')`
void testDataUris() {
  _platform('data', 'text/data', extension: '.data');
  _assertMimes(URI.parse('data:;label:something.data;description:data,'),
      <String>['text/data', 'text/plain']);
}

/// 1:1: `test('Shebang detection for TypeScript runtimes')`
void testShebang() {
  _platform('typescript', 'text/typescript',
      firstline: RegExp(r'^#!.*\b(deno|bun|ts-node)\b'));
  const shebangOk = <String>['text/typescript', 'text/plain'];
  _assertMimes(URI.file('script'), shebangOk, '#!/usr/bin/env deno');
  _assertMimes(URI.file('script'), shebangOk, '#!/usr/bin/env -S deno -A');
  _assertMimes(URI.file('script'), shebangOk, '#!/usr/bin/deno');
  _assertMimes(URI.file('script'), shebangOk, '#!/usr/bin/env bun');
  _assertMimes(URI.file('script'), shebangOk, '#!/usr/bin/env -S bun run');
  _assertMimes(URI.file('script'), shebangOk, '#!/usr/bin/env ts-node');
  _assertMimes(URI.file('script'), shebangOk, '#!/usr/bin/env -S ts-node --esm');
  _assertMimes(URI.file('script'), <String>['application/unknown'], '#!/usr/bin/env node');
  _assertMimes(URI.file('script'), <String>['application/unknown'], '#!/usr/bin/env python');
  _assertMimes(URI.file('script'), <String>['application/unknown'], '#!/bin/bash');
}

void runAll() {
  testDynamicallyRegisterTextMime();
  testMimesPriority();
  testSpecificity1();
  testSpecificity2();
  testLongestExtension();
  testConfiguredWins();
  testPatternOnPath();
  testLastRegisteredWins();
  testDataUris();
  testShebang();
}
