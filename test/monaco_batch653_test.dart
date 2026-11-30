// 1:1 replay of typescript/tsWorker.ts host methods, diagnostics clearing,
// lib guards, delegation paths & create(). Truth: tool/ts2dart/_batch653_truth.cjs
// -> batch653_truth.json (real lib/lib.ts + real vscode-uri on the TS side).
// JSON.stringify drops `undefined` properties, so null `file` keys are omitted
// in _diagJson to stay byte-equal with the truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/uri.dart' show URI;
import 'package:semi_design_flutter/src/monaco/languages/features/css/css_worker.dart'
    show IWorkerContext, MirrorModel;
import 'package:semi_design_flutter/src/monaco/languages/features/typescript/lib/lib.dart'
    show libFileMap;
import 'package:semi_design_flutter/src/monaco/languages/features/typescript/ts_worker.dart'
    show
        createTsWorker,
        CustomTSWebWorkerFactory,
        ScriptSnapshot,
        TsServicesEnvironment,
        TypeScriptWorker,
        ICreateData;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch653_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = <String, Object?>{
  for (final Object? raw in (_truth['cases'] as List))
    (raw as List)[0] as String: (raw as List)[1],
};

class _Ctx implements IWorkerContext {
  _Ctx(this.models);
  @override
  final List<MirrorModel> models;
  @override
  List<MirrorModel> getMirrorModels() => models;
}

class _Service {
  String? lastSyntacticFile;
  List<Object?>? lastCompletionsArgs;
  List<Object?>? lastEntryDetailsArgs;
  List<Object?>? lastEmitArgs;
  Object? lastCodeFixesFormat;
  Object? lastCodeFixesPreferences;
  List<Object?>? lastInlayArgs;

  Map<String, Object?> diagWithFile() => <String, Object?>{
        'message': 'm1', 'code': 100, 'category': 'error',
        'file': <String, Object?>{'fileName': 'a.ts', 'extra': 'CYCLIC'},
      };
  Map<String, Object?> diagNoRel() => <String, Object?>{
        'message': 'm2', 'code': 200, 'category': 'warning',
        'file': <String, Object?>{'fileName': 'a.ts', 'extra': 'CYCLIC'},
      };
  Map<String, Object?> diagA() => <String, Object?>{
        'message': 'm3', 'code': 300, 'category': 'error',
        'file': <String, Object?>{'fileName': 'a.ts', 'extra': 'CYCLIC'},
        'relatedInformation': <Map<String, Object?>>[
          <String, Object?>{
            'message': 'r1', 'code': 1, 'category': 'error',
            'file': <String, Object?>{'fileName': 'b.ts', 'extra': 'CYCLIC'},
          },
        ],
      };
  Map<String, Object?> diagFileNull() =>
      <String, Object?>{'message': 'm4', 'code': 400, 'category': 'suggestion'};

  Map<String, Object?>? lastEmitPayload;
  Map<String, Object?> getEmitOutput(String f, bool? dts, bool? force) {
    lastEmitArgs = <Object?>[f, dts, force];
    return lastEmitPayload!;
  }

  List<Map<String, Object?>> getSyntacticDiagnostics(String f) {
    lastSyntacticFile = f;
    return <Map<String, Object?>>[diagA(), diagNoRel()];
  }

  List<Map<String, Object?>> getSemanticDiagnostics(String f) =>
      <Map<String, Object?>>[diagWithFile()];
  List<Map<String, Object?>> getSuggestionDiagnostics(String f) => <Map<String, Object?>>[];
  List<Map<String, Object?>> getCompilerOptionsDiagnostics() =>
      <Map<String, Object?>>[diagFileNull()];
  Object getCompletionsAtPosition(String f, int p, Object? o) {
    lastCompletionsArgs = <Object?>[f, p, o];
    return <String, Object?>{'completions': true};
  }

  Object getCompletionEntryDetails(
      String f, int p, String e, Object? a, Object? b, Object? c, Object? d) {
    lastEntryDetailsArgs = <Object?>[f, p, e, <Object?>[a, b, c, d]];
    return <String, Object?>{'details': true};
  }

  Object getSignatureHelpItems(String f, int p, Object? o) =>
      <String, Object?>{'sig': true};
  Object getQuickInfoAtPosition(String f, int p) => <String, Object?>{'quick': true};
  List<Object> getDocumentHighlights(String f, int p, List<String> files) => <Object>['hl'];
  List<Object> getDefinitionAtPosition(String f, int p) => <Object>['def'];
  List<Object> getReferencesAtPosition(String f, int p) => <Object>['ref'];
  Object getNavigationTree(String f) => <String, Object?>{'tree': true};
  List<Object> getFormattingEditsForDocument(String f, Object? o) => <Object>['fmt'];
  List<Object> getFormattingEditsForRange(String f, int s, int e, Object? o) =>
      <Object>['fmtr'];
  List<Object> getFormattingEditsAfterKeystroke(String f, int p, String ch, Object? o) =>
      <Object>['fmtk'];
  List<Object> findRenameLocations(String f, int p, bool s, bool c, bool pre) =>
      <Object>['ren'];
  Object getRenameInfo(String f, int p, Object? o) => <String, Object?>{'canRename': true};
  List<Object> getCodeFixesAtPosition(String f, int s, int e, List<int> codes,
      Object? fmt, Object? pref) {
    lastCodeFixesFormat = fmt;
    lastCodeFixesPreferences = pref;
    if (f == 'file:///src/boom.ts') {
      throw StateError('codefix boom');
    }
    return <Object>['fix'];
  }

  List<Object> provideInlayHints(String f, Object? span, Object? pref) {
    lastInlayArgs = <Object?>[f, span, pref];
    return <Object>['hint'];
  }
}

class _Env implements TsServicesEnvironment {
  _Env();
  Object? lastHost;
  final _Service service = _Service();
  final List<String> warns = <String>[];
  void Function(String path)? importScriptsHook;
  CustomTSWebWorkerFactory? customTSWorkerFactory;

  @override
  Object Function(Object host) get createLanguageService => (Object host) {
        lastHost = host;
        return service;
      };
  @override
  Object get scriptKindTS => 1;
  @override
  Object get scriptKindTSX => 2;
  @override
  Object get scriptKindJS => 3;
  @override
  Object get scriptKindJSX => 4;
  @override
  void Function(String message) get warn => (String m) => warns.add(m);
  @override
  void Function(String path)? get importScripts => importScriptsHook;
}

/// Mirrors JSON.stringify: `undefined` (`null`) members are omitted.
Map<String, Object?> _diagJson(Map<String, Object?> d) {
  final Object? rel = d['relatedInformation'];
  return <String, Object?>{
    'message': d['message'],
    'code': d['code'],
    'category': d['category'],
    if (d['file'] != null)
      'file': <String, Object?>{'fileName': (d['file']! as Map)['fileName']},
    if (rel != null)
      'relatedInformation': (rel as List)
          .map<Map<String, Object?>>((Object? r) => <String, Object?>{
                'message': (r! as Map)['message'],
                'code': (r as Map)['code'],
                'category': (r as Map)['category'],
                if (r['file'] != null)
                  'file': <String, Object?>{
                    'fileName': (r['file']! as Map)['fileName'],
                  },
              })
          .toList(),
  };
}

class _CustomWorker extends TypeScriptWorker {
  _CustomWorker(IWorkerContext ctx, ICreateData createData, TsServicesEnvironment env)
      : super(ctx, env, createData) {
    customMarker = true;
  }
  bool customMarker = false;
}

void main() {
  final _Env env = _Env();
  final ICreateData baseData = ICreateData(
    compilerOptions: <String, Object?>{'target': 99, 'allowJs': false},
    extraLibs: <String, Object?>{
      'file:///libs/my.d.ts': <String, Object?>{
        'content': 'declare const x: number;',
        'version': 3,
      },
    },
    inlayHintsOptions: <String, Object?>{'includeInlayParameterTypeHints': true},
  );
  final List<MirrorModel> models = <MirrorModel>[
    MirrorModel(uri: URI.parse('file:///src/a.ts'), version: 5, value: 'const a = 1;'),
    MirrorModel(uri: URI.parse('file:///lib.d.ts'), version: 1, value: 'lib'),
    MirrorModel(uri: URI.parse('file:///src/a%20b.ts'), version: 2, value: 'spaced'),
  ];
  final TypeScriptWorker w = TypeScriptWorker(_Ctx(models), env, baseData);

  group('tsWorker.ts (1:1 truth replay)', () {
    test('host wiring + settings + script file names + versions', () {
      expect(identical(env.lastHost, w), _t['host:lshostIsWorker']);
      expect(jsonEncode(w.getCompilationSettings()), _t['host:compilationSettings']);
      expect(jsonEncode(w.getExtraLibs()), _t['host:extraLibs']);
      expect(jsonEncode(w.getScriptFileNames()), _t['files:scriptFileNames']);
      expect(w.getScriptVersion('file:///src/a.ts'), _t['ver:model']);
      expect(w.getScriptVersion('file:///src/a b.ts'), _t['ver:modelSkipEncoding']);
      expect(w.getScriptVersion('lib.esnext.full.d.ts'), _t['ver:defaultLib']);
      expect(w.getScriptVersion('file:///libs/my.d.ts'), _t['ver:extraLib']);
      expect(jsonEncode(w.getScriptVersion('file:///none.ts')), _t['ver:missing']);
    });

    test('getScriptText priority + snapshot + scriptKind', () async {
      expect((await w.getScriptText('file:///src/a.ts'))!.length, _t['text:model']);
      expect((await w.getScriptText('lib.d.ts'))!.length, _t['text:lib']);
      expect((await w.getScriptText('es5'))!.length, _t['text:libized']);
      expect(await w.getScriptText('file:///libs/my.d.ts'), _t['text:extraLib']);
      expect(await w.getScriptText('file:///none.ts'), _t['text:missing']);
      expect(w.readFile('lib.d.ts') != null, _t['text:readFile']);
      expect(w.fileExists('lib.d.ts') == true && w.fileExists('nope.ts') == false,
          _t['text:fileExists']);
      final ScriptSnapshot snap = w.getScriptSnapshot('file:///src/a.ts')!;
      expect(snap.getText(0, 5), _t['snap:text']);
      expect(snap.getLength(), _t['snap:length']);
      expect(snap.getChangeRange() == null, _t['snap:changeRange']);
      expect(w.getScriptSnapshot('file:///none.ts'), isNull);
      expect(w.getScriptKind('file:///x.ts'), _t['kind:ts']);
      expect(w.getScriptKind('file:///x.tsx'), _t['kind:tsx']);
      expect(w.getScriptKind('file:///x.js'), _t['kind:js']);
      expect(w.getScriptKind('file:///x.jsx'), _t['kind:jsx']);
      expect(w.getScriptKind('file:///x.txt'), _t['kind:defaultNoJs']);
      final _Env jsEnv = _Env();
      final TypeScriptWorker wJs = TypeScriptWorker(_Ctx(<MirrorModel>[]), jsEnv, ICreateData(
        compilerOptions: <String, Object?>{'target': 99, 'allowJs': true},
        extraLibs: <String, Object?>{},
      ));
      expect(wJs.getScriptKind('file:///x.txt'), _t['kind:defaultJs']);
    });

    test('default lib file name matrix + lib files', () async {
      expect(w.getCurrentDirectory(), _t['dir:current']);
      expect(w.getDefaultLibFileName(<String, Object?>{'target': 99}), _t['lib:target99']);
      expect(w.getDefaultLibFileName(<String, Object?>{'target': 2}), _t['lib:target2']);
      expect(w.getDefaultLibFileName(<String, Object?>{'target': 7}), _t['lib:target7']);
      expect(w.getDefaultLibFileName(<String, Object?>{'target': 1}), _t['lib:target1']);
      expect(w.getDefaultLibFileName(<String, Object?>{'target': 0}), _t['lib:target0']);
      expect(w.getDefaultLibFileName(<String, Object?>{}), _t['lib:targetUndefined']);
      final _Env esEnv = _Env();
      final TypeScriptWorker wEs = TypeScriptWorker(_Ctx(<MirrorModel>[]), esEnv, ICreateData(
        compilerOptions: <String, Object?>{'target': 2},
        extraLibs: <String, Object?>{
          'lib.es2015.full.d.ts': <String, Object?>{'content': '//', 'version': 1},
        },
      ));
      expect(wEs.getDefaultLibFileName(<String, Object?>{'target': 2}),
          _t['lib:target2ViaExtraLibs']);
      expect(w.isDefaultLibFileName('lib.esnext.full.d.ts') == true
          && w.isDefaultLibFileName('foo.ts') == false, _t['lib:isDefault']);
      final Map<String, String> libs = await w.getLibFiles();
      expect(libs.length, _t['libfiles:keys']);
      expect(libs.keys.first, _t['libfiles:firstKey']);
      expect(libs['lib.d.ts']!.length, _t['libfiles:libDtsLen']);
    });

    test('clearFiles deep clone via diagnostics', () async {
      final List<Map<String, Object?>> dgs =
          await w.getSyntacticDiagnostics('file:///src/a.ts');
      expect(dgs.length, _t['clear:count']);
      expect(jsonEncode(_diagJson(dgs[0])), _t['clear:first']);
      expect(jsonEncode(_diagJson(dgs[1])), _t['clear:noRel']);
      // originals untouched (fixtures still carry the cyclic `extra` field)
      final _Env probe = _Env();
      TypeScriptWorker(_Ctx(<MirrorModel>[]), probe, ICreateData(
        compilerOptions: <String, Object?>{},
        extraLibs: <String, Object?>{},
      ));
      final List<Map<String, Object?>> fixtures = probe.service.getSyntacticDiagnostics('x');
      expect((fixtures[0]['file'] as Map)['extra'] == 'CYCLIC', _t['clear:origUntouched']);
      expect(jsonEncode(env.service.lastSyntacticFile), _t['clear:delegateArg']);
      expect(jsonEncode(_diagJson((await w.getSemanticDiagnostics('file:///src/a.ts'))[0])),
          _t['sem:cleared']);
      expect(jsonEncode(await w.getSuggestionDiagnostics('file:///src/a.ts')),
          _t['sug:empty']);
      final List<Map<String, Object?>> copts =
          await w.getCompilerOptionsDiagnostics('file:///src/a.ts');
      expect(copts[0]['file'], isNull);
      expect(jsonEncode(_diagJson(copts[0])), _t['copts:first']);
    });

    test('lib-guard branches', () async {
      const String LIB = 'file:///lib.d.ts';
      expect(jsonEncode(await w.getSyntacticDiagnostics(LIB)), _t['guards:syntactic']);
      expect(jsonEncode(await w.getSemanticDiagnostics(LIB)), _t['guards:semantic']);
      expect(jsonEncode(await w.getSuggestionDiagnostics(LIB)), _t['guards:suggestion']);
      expect(jsonEncode(await w.getCompilerOptionsDiagnostics(LIB)),
          _t['guards:compilerOptions']);
      expect(await w.getCompletionsAtPosition(LIB, 5), _t['guards:completions']);
      expect(await w.getSignatureHelpItems(LIB, 5, <String, Object?>{}),
          _t['guards:signatureHelp']);
      expect(await w.getQuickInfoAtPosition(LIB, 5), _t['guards:quickInfo']);
      expect(await w.getDocumentHighlights(LIB, 5, <String>[]), _t['guards:docHighlights']);
      expect(await w.getDefinitionAtPosition(LIB, 5), _t['guards:definition']);
      expect(await w.getReferencesAtPosition(LIB, 5), _t['guards:references']);
      expect(await w.getNavigationTree(LIB), _t['guards:navigationTree']);
      expect(jsonEncode(await w.getFormattingEditsForDocument(LIB, <String, Object?>{})),
          _t['guards:fmtDoc']);
      expect(jsonEncode(await w.getFormattingEditsForRange(LIB, 0, 1, <String, Object?>{})),
          _t['guards:fmtRange']);
      expect(jsonEncode(await w.getFormattingEditsAfterKeystroke(
          LIB, 0, '{', <String, Object?>{})), _t['guards:fmtKey']);
      expect(await w.findRenameLocations(LIB, 5, true, false, true),
          _t['guards:renameLocations']);
      expect(jsonEncode(await w.getRenameInfo(LIB, 5, <String, Object?>{})),
          _t['guards:renameInfo']);
      expect(jsonEncode(await w.getEmitOutput(LIB)), _t['guards:emitOutput']);
      expect(jsonEncode(await w.getCodeFixesAtPosition(
          LIB, 0, 1, <int>[100], <String, Object?>{})), _t['guards:codeFixes']);
      expect(jsonEncode(await w.provideInlayHints(LIB, 0, 10)), _t['guards:inlayHints']);
    });

    test('hit delegation paths', () async {
      const String F = 'file:///src/a.ts';
      expect(jsonEncode(await w.getCompletionsAtPosition(F, 7)), _t['hit:completions']);
      expect(jsonEncode(env.service.lastCompletionsArgs), _t['hit:completionsArgs']);
      expect(jsonEncode(await w.getCompletionEntryDetails(F, 7, 'foo')),
          _t['hit:entryDetails']);
      expect(jsonEncode(env.service.lastEntryDetailsArgs), _t['hit:entryDetailsArgs']);
      expect(jsonEncode(await w.getSignatureHelpItems(F, 7, <String, Object?>{'trigger': 'x'})),
          _t['hit:signatureHelp']);
      expect(jsonEncode(await w.getQuickInfoAtPosition(F, 7)), _t['hit:quickInfo']);
      expect(jsonEncode(await w.getDocumentHighlights(F, 7, <String>['a.ts'])),
          _t['hit:docHighlights']);
      expect(jsonEncode(await w.getDefinitionAtPosition(F, 7)), _t['hit:definition']);
      expect(jsonEncode(await w.getReferencesAtPosition(F, 7)), _t['hit:references']);
      expect(jsonEncode(await w.getNavigationTree(F)), _t['hit:navigationTree']);
      expect(jsonEncode(await w.getFormattingEditsForDocument(
          F, <String, Object?>{'tabSize': 2})), _t['hit:fmtDoc']);
      expect(jsonEncode(await w.getFormattingEditsForRange(F, 0, 3, <String, Object?>{})),
          _t['hit:fmtRange']);
      expect(jsonEncode(await w.getFormattingEditsAfterKeystroke(
          F, 0, '{', <String, Object?>{})), _t['hit:fmtKey']);
      expect(jsonEncode(await w.findRenameLocations(F, 7, true, false, true)),
          _t['hit:renameLocations']);
      expect(jsonEncode(await w.getRenameInfo(
          F, 7, <String, Object?>{'allowRenameOfImportPath': true})),
          _t['hit:renameInfo']);
    });

    test('getEmitOutput clearing + code fixes + inlay hints', () async {
      const String F = 'file:///src/a.ts';
      env.service.lastEmitPayload = <String, Object?>{
        'outputFiles': <Map<String, Object?>>[
          <String, Object?>{'name': 'a.js'}
        ],
        'emitSkipped': false,
        'diagnostics': <Map<String, Object?>>[env.service.diagWithFile()],
      };
      final Map<String, Object?> eo1 = await w.getEmitOutput(F, false, true);
      expect(jsonEncode(_diagJson(
          (eo1['diagnostics']! as List).first as Map<String, Object?>)),
          _t['emit:diagCleared']);
      expect(jsonEncode(<Object?>[eo1['outputFiles'], eo1['emitSkipped']]), _t['emit:rest']);
      expect(jsonEncode(env.service.lastEmitArgs), _t['emit:args']);
      env.service.lastEmitPayload = <String, Object?>{
        'outputFiles': <Object>[],
        'emitSkipped': true,
      };
      final Map<String, Object?> eo2 = await w.getEmitOutput(F);
      expect(jsonEncode(<String, Object?>{
        'outputFiles': eo2['outputFiles'],
        'emitSkipped': eo2['emitSkipped'],
      }), _t['emit:noDiag']);
      expect(eo2.containsKey('diagnostics') && eo2['diagnostics'] == null,
          _t['emit:noDiagKeyPresent']);
      expect(jsonEncode(await w.getCodeFixesAtPosition(
          F, 0, 5, <int>[100], <String, Object?>{'tabSize': 2})), _t['fix:normal']);
      expect(jsonEncode(env.service.lastCodeFixesFormat), _t['fix:preferences']);
      expect(jsonEncode(await w.getCodeFixesAtPosition(
          'file:///src/boom.ts', 0, 5, <int>[100], <String, Object?>{})), _t['fix:throw']);
      expect(jsonEncode(await w.provideInlayHints(F, 3, 9)), _t['inlay:normal']);
      expect(jsonEncode(<Object?>[
        env.service.lastInlayArgs![0],
        env.service.lastInlayArgs![1],
        env.service.lastInlayArgs![2],
      ]), isNotNull); // args captured; span/preferences checked below
      final List<Object?> inlay = env.service.lastInlayArgs!;
      expect(jsonEncode(inlay[1]), _t['inlay:span']);
      expect(jsonEncode(inlay[2]), _t['inlay:preferences']);
      final _Env noInlayEnv = _Env();
      final TypeScriptWorker wNoInlay = TypeScriptWorker(_Ctx(<MirrorModel>[]), noInlayEnv,
          ICreateData(
        compilerOptions: <String, Object?>{'target': 99},
        extraLibs: <String, Object?>{},
      ));
      await wNoInlay.provideInlayHints(F, 3, 9);
      expect(jsonEncode(noInlayEnv.service.lastInlayArgs![2]),
          _t['inlay:defaultPreferences']);
    });

    test('updateExtraLibs', () async {
      final Map<String, Object?> newLibs = <String, Object?>{
        'file:///new.ts': <String, Object?>{'content': 'let y;', 'version': 9},
      };
      await w.updateExtraLibs(newLibs);
      expect(jsonEncode(w.getExtraLibs()), _t['upd:extraLibs']);
      expect(jsonEncode(w.getScriptFileNames()), _t['upd:scriptFileNames']);
    });

    test('create(): plain / no importScripts / missing factory / custom factory', () {
      final _Env plainEnv = _Env();
      final TypeScriptWorker plain = createTsWorker(_Ctx(models), plainEnv, ICreateData(
        compilerOptions: baseData.compilerOptions,
        extraLibs: baseData.extraLibs,
      ));
      expect(plain is TypeScriptWorker
          && identical(plain.getCompilationSettings(), baseData.compilerOptions),
          _t['create:plain']);

      final _Env noImportEnv = _Env();
      final TypeScriptWorker noImport = createTsWorker(_Ctx(<MirrorModel>[]), noImportEnv,
          ICreateData(
        compilerOptions: baseData.compilerOptions,
        extraLibs: baseData.extraLibs,
        customWorkerPath: 'custom.js',
      ));
      expect(noImport is TypeScriptWorker, _t['create:noImportScripts']);
      expect(jsonEncode(noImportEnv.warns.first), _t['create:warn']);

      final _Env missingEnv = _Env();
      missingEnv.importScriptsHook = (String path) {};
      Object? threw;
      try {
        createTsWorker(_Ctx(<MirrorModel>[]), missingEnv, ICreateData(
          compilerOptions: baseData.compilerOptions,
          extraLibs: baseData.extraLibs,
          customWorkerPath: 'custom.js',
        ));
      } catch (e) {
        threw = e is StateError ? e.message : e.toString();
      }
      expect(threw, _t['create:missingFactoryThrow']);

      // custom factory: importScripts sets env.customTSWorkerFactory as a side
      // effect (1:1 with `self.importScripts` setting `self.customTSWorkerFactory`).
      Map<String, Object?>? factoryArgs;
      final _Env customEnv = _Env();
      customEnv.importScriptsHook = (String path) {
        customEnv.customTSWorkerFactory =
            (TypeScriptWorker Function(IWorkerContext, TsServicesEnvironment, ICreateData) cls,
                Object tsc, Map<String, String> libs) {
          factoryArgs = <String, Object?>{
            'classIsFn': cls is Function,
            'tscIsTs': identical(tsc, customEnv),
            'libsIsLib': identical(libs, libFileMap),
          };
          return (IWorkerContext ctx, TsServicesEnvironment env2, ICreateData cd) =>
              _CustomWorker(ctx, cd, env2);
        };
      };
      final TypeScriptWorker custom = createTsWorker(_Ctx(models), customEnv, ICreateData(
        compilerOptions: baseData.compilerOptions,
        extraLibs: baseData.extraLibs,
        customWorkerPath: 'custom.js',
      ));
      expect(jsonEncode(factoryArgs), _t['create:factoryArgs']);
      expect(custom is _CustomWorker
          && (custom as _CustomWorker).customMarker
          && identical(custom.getCompilationSettings(), baseData.compilerOptions)
          && custom.getScriptFileNames().first == 'file:///src/a.ts',
          _t['create:customInstance']);
    });
  });
}
