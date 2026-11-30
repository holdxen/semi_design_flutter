// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/services/languagesRegistry.test.ts
// @bfbf12b (306 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../base/common/uri.dart' show URI;
import '../../../common/languages/language.dart'
    show ILanguageExtensionPoint, ILanguageNameIdPair;
import '../../../common/services/languages_registry.dart' show LanguagesRegistry;

void assertEq(Object? actual, Object? expected) {
  if (actual != expected) {
    throw StateError('mismatch: $actual != $expected');
  }
}

bool _eq(Object? a, Object? b) {
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (!_eq(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is URI && b is URI) {
    return a.toString() == b.toString();
  }
  return a == b;
}

void assertList(Object? actual, Object? expected) {
  if (actual is! List || expected is! List || actual.length != expected.length) {
    throw StateError('mismatch: $actual != $expected');
  }
  for (int i = 0; i < actual.length; i++) {
    if (!_eq(actual[i], expected[i])) {
      throw StateError('mismatch: $actual != $expected');
    }
  }
}

void assertNames(LanguagesRegistry registry, List<ILanguageNameIdPair> expected) {
  final List<ILanguageNameIdPair> actual =
      registry.getSortedRegisteredLanguageNames();
  assertList(
    actual.map((ILanguageNameIdPair p) => <String>[p.languageName, p.languageId]).toList(),
    expected.map((ILanguageNameIdPair p) => <String>[p.languageName, p.languageId]).toList(),
  );
}

ILanguageExtensionPoint lang(String id,
        {List<String>? extensions,
        List<String>? aliases,
        List<String>? mimetypes,
        List<String>? filenames,
        URI? configuration}) =>
    ILanguageExtensionPoint(
      id: id,
      extensions: extensions,
      aliases: aliases,
      mimetypes: mimetypes,
      filenames: filenames,
      configuration: configuration,
    );

void runAll() {
  {
    final LanguagesRegistry registry = LanguagesRegistry(false);
    registry.registerLanguages(<ILanguageExtensionPoint>[
      lang('outputLangId', aliases: <String>[], mimetypes: <String>['outputLanguageMimeType']),
    ]);
    assertNames(registry, <ILanguageNameIdPair>[]);
    registry.dispose();
  }
  {
    final LanguagesRegistry registry = LanguagesRegistry(false);
    registry.registerLanguages(<ILanguageExtensionPoint>[
      lang('langId', aliases: <String>['LangName'], mimetypes: <String>['bla']),
    ]);
    assertNames(registry, <ILanguageNameIdPair>[
      const ILanguageNameIdPair('LangName', 'langId')
    ]);
    assertEq(registry.getLanguageName('langId'), 'LangName');
    registry.dispose();
  }
  {
    final LanguagesRegistry registry = LanguagesRegistry(false);
    registry.registerLanguages(<ILanguageExtensionPoint>[
      lang('langId', mimetypes: <String>['bla']),
    ]);
    assertNames(registry, <ILanguageNameIdPair>[
      const ILanguageNameIdPair('langId', 'langId')
    ]);
    assertEq(registry.getLanguageName('langId'), 'langId');
    registry.dispose();
  }
  {
    final LanguagesRegistry registry = LanguagesRegistry(false);
    registry.registerLanguages(<ILanguageExtensionPoint>[
      lang('langId', extensions: <String>['.ext1'], aliases: <String>['LangName'], mimetypes: <String>['bla']),
    ]);
    registry.registerLanguages(<ILanguageExtensionPoint>[
      lang('langId', extensions: <String>['.ext2'], mimetypes: <String>['bla']),
    ]);
    assertNames(registry, <ILanguageNameIdPair>[
      const ILanguageNameIdPair('LangName', 'langId')
    ]);
    assertEq(registry.getLanguageName('langId'), 'LangName');
    registry.dispose();
  }
  {
    final LanguagesRegistry registry = LanguagesRegistry(false);
    registry.registerLanguages(<ILanguageExtensionPoint>[
      lang('langId', extensions: <String>['.ext1'], aliases: <String>['LangName'], mimetypes: <String>['bla']),
    ]);
    registry.registerLanguages(<ILanguageExtensionPoint>[
      lang('langId', extensions: <String>['.ext2'], aliases: <String>['BetterLanguageName'], mimetypes: <String>['bla']),
    ]);
    assertNames(registry, <ILanguageNameIdPair>[
      const ILanguageNameIdPair('BetterLanguageName', 'langId')
    ]);
    assertEq(registry.getLanguageName('langId'), 'BetterLanguageName');
    registry.dispose();
  }
  {
    final LanguagesRegistry registry = LanguagesRegistry(false);
    registry.registerLanguages(<ILanguageExtensionPoint>[lang('langId')]);
    assertEq(registry.getMimeType('langId'), 'text/x-langId');
    registry.dispose();
  }
  {
    final LanguagesRegistry registry = LanguagesRegistry(false);
    registry.registerLanguages(<ILanguageExtensionPoint>[
      lang('langId', mimetypes: <String>['text/langId', 'text/langId2']),
    ]);
    assertEq(registry.getMimeType('langId'), 'text/langId');
    registry.dispose();
  }
  {
    final LanguagesRegistry registry = LanguagesRegistry(false);
    registry.registerLanguages(<ILanguageExtensionPoint>[lang('langId')]);
    registry.registerLanguages(<ILanguageExtensionPoint>[
      lang('langId', mimetypes: <String>['text/langId']),
    ]);
    assertEq(registry.getMimeType('langId'), 'text/x-langId');
    registry.dispose();
  }
  {
    final LanguagesRegistry registry = LanguagesRegistry(false);
    registry.registerLanguages(<ILanguageExtensionPoint>[lang('a')]);
    assertNames(registry, <ILanguageNameIdPair>[const ILanguageNameIdPair('a', 'a')]);
    assertEq(registry.getLanguageIdByLanguageName('a'), 'a');
    assertEq(registry.getLanguageName('a'), 'a');

    registry.registerLanguages(<ILanguageExtensionPoint>[
      lang('a', aliases: <String>['A1', 'A2']),
    ]);
    assertNames(registry, <ILanguageNameIdPair>[const ILanguageNameIdPair('A1', 'a')]);
    assertEq(registry.getLanguageIdByLanguageName('a'), 'a');
    assertEq(registry.getLanguageIdByLanguageName('a1'), 'a');
    assertEq(registry.getLanguageIdByLanguageName('a2'), 'a');
    assertEq(registry.getLanguageName('a'), 'A1');

    registry.registerLanguages(<ILanguageExtensionPoint>[
      lang('a', aliases: <String>['A3', 'A4']),
    ]);
    assertNames(registry, <ILanguageNameIdPair>[const ILanguageNameIdPair('A3', 'a')]);
    assertEq(registry.getLanguageIdByLanguageName('a'), 'a');
    assertEq(registry.getLanguageIdByLanguageName('a1'), 'a');
    assertEq(registry.getLanguageIdByLanguageName('a2'), 'a');
    assertEq(registry.getLanguageIdByLanguageName('a3'), 'a');
    assertEq(registry.getLanguageIdByLanguageName('a4'), 'a');
    assertEq(registry.getLanguageName('a'), 'A3');
    registry.dispose();
  }
  {
    final LanguagesRegistry registry = LanguagesRegistry(false);
    registry.registerLanguages(<ILanguageExtensionPoint>[lang('a')]);
    assertNames(registry, <ILanguageNameIdPair>[const ILanguageNameIdPair('a', 'a')]);
    assertEq(registry.getLanguageIdByLanguageName('a'), 'a');
    assertEq(registry.getLanguageName('a'), 'a');
    registry.registerLanguages(<ILanguageExtensionPoint>[
      lang('b', aliases: <String>[]),
    ]);
    assertNames(registry, <ILanguageNameIdPair>[const ILanguageNameIdPair('a', 'a')]);
    assertEq(registry.getLanguageIdByLanguageName('a'), 'a');
    assertEq(registry.getLanguageIdByLanguageName('b'), 'b');
    assertEq(registry.getLanguageName('a'), 'a');
    assertEq(registry.getLanguageName('b'), null);
    registry.dispose();
  }
  {
    final LanguagesRegistry registry = LanguagesRegistry(false);
    registry.registerLanguages(<ILanguageExtensionPoint>[
      lang('a', aliases: <String>['aName'], extensions: <String>['aExt']),
    ]);
    assertList(registry.getExtensions('a'), <String>['aExt']);
    registry.registerLanguages(<ILanguageExtensionPoint>[
      lang('a', extensions: <String>['aExt2']),
    ]);
    assertList(registry.getExtensions('a'), <String>['aExt', 'aExt2']);
    registry.dispose();
  }
  {
    final LanguagesRegistry registry = LanguagesRegistry(false);
    registry.registerLanguages(<ILanguageExtensionPoint>[
      lang('a', extensions: <String>['aExt3']),
    ]);
    assertEq(registry.getExtensions('a')[0], 'aExt3');
    registry.registerLanguages(<ILanguageExtensionPoint>[
      lang('a', configuration: URI.file('conf.json'), extensions: <String>['aExt']),
    ]);
    assertEq(registry.getExtensions('a')[0], 'aExt');
    registry.registerLanguages(<ILanguageExtensionPoint>[
      lang('a', extensions: <String>['aExt2']),
    ]);
    assertEq(registry.getExtensions('a')[0], 'aExt');
    registry.dispose();
  }
  {
    final LanguagesRegistry registry = LanguagesRegistry(false);
    registry.registerLanguages(<ILanguageExtensionPoint>[
      lang('a', aliases: <String>['aName'], filenames: <String>['aFilename']),
    ]);
    assertList(registry.getFilenames('a'), <String>['aFilename']);
    registry.registerLanguages(<ILanguageExtensionPoint>[
      lang('a', filenames: <String>['aFilename2']),
    ]);
    assertList(registry.getFilenames('a'), <String>['aFilename', 'aFilename2']);
    registry.dispose();
  }
  {
    final LanguagesRegistry registry = LanguagesRegistry(false);
    registry.registerLanguages(<ILanguageExtensionPoint>[
      lang('a', aliases: <String>['aName'], configuration: URI.file('/path/to/aFilename')),
    ]);
    assertList(registry.getConfigurationFiles('a'), <URI>[URI.file('/path/to/aFilename')]);
    assertList(registry.getConfigurationFiles('aname'), <URI>[]);
    assertList(registry.getConfigurationFiles('aName'), <URI>[]);
    registry.registerLanguages(<ILanguageExtensionPoint>[
      lang('a', configuration: URI.file('/path/to/aFilename2')),
    ]);
    assertList(registry.getConfigurationFiles('a'), <URI>[
      URI.file('/path/to/aFilename'),
      URI.file('/path/to/aFilename2'),
    ]);
    assertList(registry.getConfigurationFiles('aname'), <URI>[]);
    assertList(registry.getConfigurationFiles('aName'), <URI>[]);
    registry.dispose();
  }
}
