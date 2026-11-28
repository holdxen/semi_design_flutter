// 1:1 replay of typescript/register.ts defaults lifecycle & registration.
// Truth: tool/ts2dart/_batch654_truth.cjs -> batch654_truth.json.
// The real ported Emitter has no fire counter, so fire counts are replayed as
// listener increments from a subscription placed before the first fire — equal
// to the TS stub's absolute count on a fresh instance. `ctor:fireAfterCtor`
// counts constructor-internal fires that happen before any listener can attach;
// it is verified behaviorally (all five options are set after the ctor).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/languages/features/typescript/register.dart'
    show
        getJavaScriptWorker,
        getMode,
        getTypeScriptWorker,
        javascriptDefaults,
        JsxEmit,
        LanguageServiceDefaultsImpl,
        mathRandom,
        modeConfigurationDefault,
        ModuleKind,
        ModuleResolutionKind,
        NewLineKind,
        registerTypescriptDefaults,
        scheduleOnDidExtraLibsFire,
        ScriptTarget,
        typescriptDefaults,
        typescriptVersion,
        TypescriptRegistrationEnvironment;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch654_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = <String, Object?>{
  for (final Object? raw in (_truth['cases'] as List))
    (raw as List)[0] as String: (raw as List)[1],
};

/// Synchronous replacement for the `window.setTimeout(cb, 0)` seam.
final List<void Function()> _pendingTimers = <void Function()>[];
int _scheduleSync(void Function() callback) {
  _pendingTimers.add(callback);
  return _pendingTimers.length;
}

void _flushTimers() {
  while (_pendingTimers.isNotEmpty) {
    _pendingTimers.removeAt(0)();
  }
}

LanguageServiceDefaultsImpl _freshImpl() => LanguageServiceDefaultsImpl(
      <String, Object?>{'target': 99},
      <String, Object?>{'noSemanticValidation': false},
      <String, Object?>{},
      <String, Object?>{},
      <String, Object?>{'completionItems': true},
    );

void main() {
  setUp(() {
    // 1:1: swap the `window.setTimeout` / `Math.random` seams for headless replay.
    scheduleOnDidExtraLibsFire = _scheduleSync;
    mathRandom = () => 0.123456;
    _pendingTimers.clear();
  });

  tearDown(_pendingTimers.clear);

  group('register.ts (1:1 truth replay)', () {
    test('numeric enums keep TS values', () {
      expect(ModuleKind.CommonJS, _t['enum:ModuleKind.CommonJS']);
      expect(ModuleKind.ESNext, _t['enum:ModuleKind.ESNext']);
      expect(JsxEmit.ReactJSXDev, _t['enum:JsxEmit.ReactJSXDev']);
      expect(NewLineKind.LineFeed, _t['enum:NewLineKind.LineFeed']);
      expect(ScriptTarget.Latest, _t['enum:ScriptTarget.Latest']);
      expect(ScriptTarget.JSON, _t['enum:ScriptTarget.JSON']);
      expect(ModuleResolutionKind.NodeJs, _t['enum:ModuleResolutionKind.NodeJs']);
    });

    test('ctor sets all five options (fires happen before listeners can attach)',
        () {
      final LanguageServiceDefaultsImpl impl = _freshImpl();
      // behaviorally equivalent to `ctor:fireAfterCtor = 5`
      expect(jsonEncode(impl.getCompilerOptions()), _t['ctor:compilerOptions']);
      expect(jsonEncode(impl.workerOptions), _t['ctor:workerOptions']);
      expect(jsonEncode(impl.modeConfiguration), _t['ctor:modeConfiguration']);
      expect(impl.getEagerModelSync(), _t['ctor:eagerModelSync']);
      impl.setCompilerOptions(null);
      expect(jsonEncode(impl.getCompilerOptions()), _t['ctor:setCompilerOptionsNull']);
      impl.setDiagnosticsOptions(null);
      expect(jsonEncode(impl.getDiagnosticsOptions()), _t['ctor:setDiagnosticsOptionsNull']);
    });

    test('addExtraLib versioning lifecycle', () {
      final LanguageServiceDefaultsImpl impl = _freshImpl();
      int libsFires = 0;
      impl.onDidExtraLibsChange(() => libsFires++);

      final IDisposable d1 =
          impl.addExtraLib('declare const a: number;', 'file:///libs/a.d.ts');
      expect(jsonEncode(impl.getExtraLibs()['file:///libs/a.d.ts']), _t['lib:add1']);
      expect(_pendingTimers.length, _t['lib:fireScheduled']);
      // same content same path -> no-op
      final int timersBefore = _pendingTimers.length;
      final IDisposable dNoop =
          impl.addExtraLib('declare const a: number;', 'file:///libs/a.d.ts');
      // 1:1: content unchanged and no fire scheduled (`json|true` in the truth)
      final List<String> noopTruth =
          (_t['lib:noopSameContent'] as String).split('|');
      expect(jsonEncode(impl.getExtraLibs()['file:///libs/a.d.ts']), noopTruth[0]);
      expect((_pendingTimers.length == timersBefore).toString(), noopTruth[1]);
      dNoop.dispose();
      expect(jsonEncode(impl.getExtraLibs()['file:///libs/a.d.ts']),
          _t['lib:noopDisposeSafe']);
      // same path different content -> v2 (flush resets the debounce guard)
      _flushTimers();
      final IDisposable d2 =
          impl.addExtraLib('declare const b: string;', 'file:///libs/a.d.ts');
      expect((impl.getExtraLibs()['file:///libs/a.d.ts']! as Map)['version'], _t['lib:add2Version']);
      // dispose removes the lib; a stale dispose is a no-op
      d2.dispose();
      expect(impl.getExtraLibs()['file:///libs/a.d.ts'], isNull);
      d2.dispose(); // stale
      expect(impl.getExtraLibs()['file:///libs/a.d.ts'], isNull);
      _flushTimers(); // 1:1: truth flushes here before the re-add
      // re-add resumes at removed+1
      final IDisposable d3 =
          impl.addExtraLib('declare const c: boolean;', 'file:///libs/a.d.ts');
      expect((impl.getExtraLibs()['file:///libs/a.d.ts']! as Map)['version'], _t['lib:reAddVersion']);
      _flushTimers();
      expect(libsFires, _t['lib:firesFlushed']);
      // stale d1 (v1) must not remove v3
      d1.dispose();
      expect((impl.getExtraLibs()['file:///libs/a.d.ts']! as Map)['version'],
          _t['lib:staleDisposeKeepsV3']);
    });

    test('random extra lib path format', () {
      final LanguageServiceDefaultsImpl impl = _freshImpl();
      impl.addExtraLib('// random lib');
      final String randomKey = impl
          .getExtraLibs()
          .keys
          .firstWhere((String k) => !k.startsWith('file:///'));
      expect(RegExp(r'^ts:extralib-[0-9a-z]+$').hasMatch(randomKey),
          _t['lib:randomPathFormat']);
    });

    test('setExtraLibs records removed versions and resumes at removed+1', () {
      final LanguageServiceDefaultsImpl impl = _freshImpl();
      // bring a.d.ts to v3 and remove it (removed = 3), like the truth sequence
      impl.addExtraLib('a', 'file:///libs/a.d.ts');
      _flushTimers();
      final IDisposable d2 =
          impl.addExtraLib('b', 'file:///libs/a.d.ts'); // v2
      d2.dispose(); // removed = 2
      impl.addExtraLib('c', 'file:///libs/a.d.ts'); // v3
      _flushTimers();
      impl.setExtraLibs(<Map<String, Object?>>[
        <String, Object?>{'content': 'libX', 'filePath': 'file:///libs/x.d.ts'},
      ]);
      expect((impl.getExtraLibs()['file:///libs/x.d.ts']! as Map)['version'], _t['setlibs:xVersion']);
      expect(impl.getExtraLibs()['file:///libs/a.d.ts'], isNull); // old gone
      // re-adding a previously-removed path resumes at removed+1 (= 4)
      impl.addExtraLib('a again', 'file:///libs/a.d.ts');
      expect((impl.getExtraLibs()['file:///libs/a.d.ts']! as Map)['version'],
          _t['setlibs:reAddAfterRemoved']);
      _flushTimers();
      impl.setExtraLibs(<Map<String, Object?>>[]);
      expect(impl.getExtraLibs().length, _t['setlibs:emptyClears']);
      // filePath '' falls through to a random path (1:1 with `||`)
      impl.setExtraLibs(<Map<String, Object?>>[
        <String, Object?>{'content': 'blank', 'filePath': ''},
      ]);
      expect(RegExp(r'^ts:extralib-').hasMatch(impl.getExtraLibs().keys.first),
          _t['setlibs:emptyPathRandom']);
      _flushTimers();
    });

    test('fire-on-did-change debounces to one fire', () {
      final LanguageServiceDefaultsImpl impl = _freshImpl();
      int libsFires = 0;
      impl.onDidExtraLibsChange(() => libsFires++);
      impl.addExtraLib('x1', 'file:///libs/d1.d.ts');
      impl.addExtraLib('x2', 'file:///libs/d2.d.ts');
      expect(_pendingTimers.length, _t['debounce:scheduledOnce']);
      _flushTimers();
      expect(libsFires, _t['debounce:firedOnce']);
      impl.addExtraLib('x3', 'file:///libs/d3.d.ts');
      expect(_pendingTimers.length, _t['debounce:reschedules']);
      _flushTimers();
    });

    test('onDidChange fires per setter; eager sync does not fire', () {
      final LanguageServiceDefaultsImpl impl = _freshImpl();
      int changes = 0;
      impl.onDidChange(() => changes++);
      impl.setCompilerOptions(<String, Object?>{'target': 7});
      impl.setDiagnosticsOptions(<String, Object?>{});
      impl.setWorkerOptions(<String, Object?>{});
      impl.setInlayHintsOptions(<String, Object?>{});
      impl.setModeConfiguration(<String, Object?>{});
      expect(changes, _t['onchange:count']);
      impl.setEagerModelSync(true);
      expect(changes, _t['onchange:eagerNoFire']);
      expect(impl.getEagerModelSync(), _t['eager:get']);
      impl.setMaximumWorkerIdleTime(999);
      expect(changes, _t['idle:no-op']);
      int libEvents = 0;
      impl.onDidExtraLibsChange(() => libEvents++);
      impl.addExtraLib('c', 'file:///libs/c.d.ts');
      _flushTimers();
      expect(libEvents, _t['onlibschange:fired']);
    });

    test('module-level defaults, modeConfigurationDefault and version', () {
      expect(jsonEncode(typescriptDefaults.getCompilerOptions()),
          _t['defaults:tsCompiler']);
      expect(jsonEncode(typescriptDefaults.getDiagnosticsOptions()),
          _t['defaults:tsDiagnostics']);
      expect(jsonEncode(javascriptDefaults.getCompilerOptions()),
          _t['defaults:jsCompiler']);
      expect(jsonEncode(javascriptDefaults.getDiagnosticsOptions()),
          _t['defaults:jsDiagnostics']);
      expect(jsonEncode(typescriptDefaults.modeConfiguration), _t['defaults:tsMode']);
      expect(jsonEncode(modeConfigurationDefault), _t['defaults:tsMode']);
      expect(typescriptVersion, _t['defaults:version']);
    });

    test('registration wiring: onLanguage + dynamic getMode + worker getters',
        () async {
      final List<String> ids = <String>[];
      final List<List<Object?>> setupCalls = <List<Object?>>[];
      final _FakeMode modeObj = _FakeMode(setupCalls);
      final TypescriptRegistrationEnvironment env = TypescriptRegistrationEnvironment(
        getMode: () async => modeObj,
        onLanguage: (String languageId, void Function() callback) {
          ids.add(languageId);
          callback();
          return _FakeDisposable();
        },
      );
      registerTypescriptDefaults(env);
      expect(jsonEncode(ids), _t['reg:ids']);
      // 1:1: the TS truth awaits the onLanguage callbacks before asserting the
      // setup calls; pump the microtask queue so the `getMode().then(...)` runs.
      await Future<void>.delayed(Duration.zero);
      expect(jsonEncode(setupCalls), _t['reg:setupCalls']);
      expect(await getTypeScriptWorker(env), _t['reg:tsWorker']);
      expect(await getJavaScriptWorker(env), _t['reg:jsWorker']);
      await getMode(env); // resolves to the mode module via the seam
    });
  });
}

class _FakeDisposable implements IDisposable {
  @override
  void dispose() {}
}

/// 1:1: `typeof mode` stand-in for the dynamic `import('./tsMode')` seam.
class _FakeMode {
  _FakeMode(this.setupCalls);
  final List<List<Object?>> setupCalls;
  void setupTypeScript(Object defaults) =>
      setupCalls.add(<Object?>['ts', identical(defaults, typescriptDefaults)]);
  void setupJavaScript(Object defaults) =>
      setupCalls.add(<Object?>['js', identical(defaults, javascriptDefaults)]);
  Future<Object> getTypeScriptWorker() async => 'TSW';
  Future<Object> getJavaScriptWorker() async => 'JSW';
}
