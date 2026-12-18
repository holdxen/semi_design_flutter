// MON-SUP-01 / MON-SUP-02 上游参照对照测试。
//
// 参照物 `test/monaco/diff/reference/audit-support/upstream_reference.json` 由
// `test/monaco/diff/tools/collect_audit_support_reference.mjs` 用上游**真实源码**
// 采集（esbuild 打包后在 Node 执行，见该脚本头注释）：
//
//   * VS Code `bfbf12b35b9`
//       - `src/vs/platform/markers/common/markers.ts` → `IMarkerData.makeKey*`、
//         `MarkerSeverity.toString/toStringPlural`（SUP-04 缺口）
//       - `src/vs/platform/contextkey/common/contextkey.ts` → `<`/`<=`/`>`/`>=`
//         比较表达式（SUP-02 缺口）
//   * monaco-editor `85549d05`
//       - `monaco-lsp-client/src/utils.ts` → `Disposable` / `DisposableStore`
//         （LSP-08 缺口）
//
// 本测试只读 JSON，不需要 Node 或上游 checkout；每个用例逐字段比对 Dart 移植
// 与上游运行时产物。JSON 缺失/字段缺失一律失败（不能用「跳过」掩盖）。
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/support/disposable_store.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _referencePath =
    'test/monaco/diff/reference/audit-support/upstream_reference.json';

Map<String, Object?> _loadReference() {
  final File file = File(_referencePath);
  if (!file.existsSync()) {
    fail(
      '上游参照缺失：$_referencePath\n'
      '用 test/monaco/diff/tools/collect_audit_support_reference.mjs 重新采集。',
    );
  }
  return jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
}

/// 参照文件用上游 `MarkerSeverity.*` 成员名（`Error`/`Warning`/`Info`/`Hint`），
/// Dart 枚举是 lowerCamel（`MarkerSeverity.error`），按数值对齐。
MarkerSeverity _severityByName(String name) => switch (name) {
  'Hint' => MarkerSeverity.hint,
  'Info' => MarkerSeverity.info,
  'Warning' => MarkerSeverity.warning,
  'Error' => MarkerSeverity.error,
  _ => throw StateError('unknown severity $name'),
};

/// 把上游扁平的 `start/end*` 字段转成 Dart 的 [Range]。
/// 反向映射：Dart 枚举 → 上游 `MarkerSeverity` 成员名。
String _upstreamName(MarkerSeverity severity) => switch (severity) {
  MarkerSeverity.hint => 'Hint',
  MarkerSeverity.info => 'Info',
  MarkerSeverity.warning => 'Warning',
  MarkerSeverity.error => 'Error',
};

MarkerData _markerFromJson(Map<String, Object?> input) {
  final Object? code = input['code'];
  return MarkerData(
    range: Range(
      input['startLineNumber']! as int,
      input['startColumn']! as int,
      input['endLineNumber']! as int,
      input['endColumn']! as int,
    ),
    severity: _severityByName(input['severity']! as String),
    message: input['message']! as String,
    source: input['source'] as String?,
    code: code is Map
        ? MarkerCode(
            code['value']! as String,
            target: code['target'] as String?,
          )
        : code,
  );
}

void main() {
  // 在声明阶段就加载：下面的 marker / comparison 用例在 `test()` 调用时就展开，
  // 用 `setUpAll` 赋值会触发 late 未初始化。
  final Map<String, Object?> reference = _loadReference();

  group('upstream reference metadata', () {
    test('记录了 VS Code / monaco-editor 的 commit 与被采集模块的 sha256', () {
      final Map<String, Object?> upstream =
          (reference['upstream']! as Map<Object?, Object?>)
              .cast<String, Object?>();
      final Map<String, Object?> vscode =
          (upstream['vscode']! as Map<Object?, Object?>).cast<String, Object?>();
      final Map<String, Object?> monaco =
          (upstream['monacoEditor']! as Map<Object?, Object?>)
              .cast<String, Object?>();
      expect(vscode['commitShort'], matches(RegExp(r'^[0-9a-f]{7,12}$')));
      expect(monaco['commitShort'], matches(RegExp(r'^[0-9a-f]{7,12}$')));
      for (final Map<String, Object?> repo in <Map<String, Object?>>[
        vscode,
        monaco,
      ]) {
        final Map<String, Object?> modules =
            (repo['modules']! as Map<Object?, Object?>)
                .cast<String, Object?>();
        expect(modules, isNotEmpty);
        for (final Map<String, Object?> module
            in modules.values.cast<Map<String, Object?>>()) {
          expect(module['path'], isA<String>());
          expect(
            module['sha256'],
            matches(RegExp(r'^[0-9a-f]{64}$')),
            reason: '模块哈希必须记录，否则无法判断上游是否已漂移',
          );
        }
      }
      // 被采集的上游模块必须落在各自 checkout 的预期位置。
      final Map<String, Object?> markers =
          ((vscode['modules']! as Map<Object?, Object?>)['markers']!
                  as Map<Object?, Object?>)
              .cast<String, Object?>();
      expect(markers['path'], 'src/vs/platform/markers/common/markers.ts');
      final Map<String, Object?> contextkey =
          ((vscode['modules']! as Map<Object?, Object?>)['contextkey']!
                  as Map<Object?, Object?>)
              .cast<String, Object?>();
      expect(contextkey['path'], 'src/vs/platform/contextkey/common/contextkey.ts');
      final Map<String, Object?> utils =
          ((monaco['modules']! as Map<Object?, Object?>)['utils']!
                  as Map<Object?, Object?>)
              .cast<String, Object?>();
      expect(utils['path'], 'monaco-lsp-client/src/utils.ts');
    });
  });

  // ---------------------------------------------------------------------------
  // MON-SUP-01 SUP-04：`IMarkerData.makeKey` / `makeKeyOptionalMessage`
  // ---------------------------------------------------------------------------
  group('MON-SUP-01 markers: IMarkerData.makeKey matches upstream runtime', () {
    final Map<String, Object?> markerKey =
        (reference['markerKey']! as Map<Object?, Object?>)
            .cast<String, Object?>();
    final List<Map<String, Object?>> cases =
        (markerKey['cases']! as List<Object?>).cast<Map<String, Object?>>();

    test('分隔符与上游一致', () {
      expect(markerKey['separator'], '¦');
      expect(cases, isNotEmpty);
    });

    test('语料覆盖与上游一致（9 个输入）', () {
      expect(cases.length, 9);
      expect(
        cases.map((Map<String, Object?> c) => c['id']).toList(),
        <String>[
          'full',
          'minimal',
          'no-source-no-code',
          'code-object',
          'empty-message',
          'separator-escape-source',
          'all-empty-fields',
          'multi-digit',
          'numeric-code-throws',
        ],
      );
    });

    for (final Map<String, Object?> testCase in cases) {
      final String id = testCase['id']! as String;
      final Map<String, Object?> input =
          (testCase['input']! as Map<Object?, Object?>).cast<String, Object?>();

      test('$id: makeKey', () {
        final Map<String, Object?> expected =
            (testCase['makeKey']! as Map<Object?, Object?>)
                .cast<String, Object?>();
        if (expected.containsKey('throws')) {
          // 上游对数字 code 抛 TypeError（`code.value` 为 undefined）；
          // Dart 侧必须同样拒绝，而不是伪造一个 key。
          expect(
            () => _markerFromJson(input).makeKey(),
            throwsArgumentError,
          );
          return;
        }
        expect(_markerFromJson(input).makeKey(), expected['value']);
      });

      test('$id: makeKeyOptionalMessage(true)', () {
        final Map<String, Object?> expected =
            (testCase['makeKeyOptionalMessageTrue']! as Map<Object?, Object?>)
                .cast<String, Object?>();
        if (expected.containsKey('throws')) {
          expect(
            () => _markerFromJson(input).makeKeyOptionalMessage(true),
            throwsArgumentError,
          );
          return;
        }
        expect(
          _markerFromJson(input).makeKeyOptionalMessage(true),
          expected['value'],
        );
      });

      test('$id: makeKeyOptionalMessage(false)', () {
        final Map<String, Object?> expected =
            (testCase['makeKeyOptionalMessageFalse']! as Map<Object?, Object?>)
                .cast<String, Object?>();
        if (expected.containsKey('throws')) {
          expect(
            () => _markerFromJson(input).makeKeyOptionalMessage(false),
            throwsArgumentError,
          );
          return;
        }
        expect(
          _markerFromJson(input).makeKeyOptionalMessage(false),
          expected['value'],
        );
      });
    }

    test('makeKey 等价于 makeKeyOptionalMessage(true)（上游实现如此）', () {
      final MarkerData marker = _markerFromJson(
        (cases.first['input']! as Map<Object?, Object?>)
            .cast<String, Object?>(),
      );
      expect(marker.makeKey(), marker.makeKeyOptionalMessage(true));
      expect(marker.makeKey(), isNot(marker.makeKeyOptionalMessage(false)));
    });

    test('MarkerSeverity.displayString / displayStringPlural 与上游一致', () {
      final List<Map<String, Object?>> severities =
          ((reference['markerKey']! as Map<Object?, Object?>)['severityStrings']!
                  as List<Object?>)
              .cast<Map<String, Object?>>();
      expect(severities, isNotEmpty);
      // 上游只为数值 1/2/4/8 定义了名字；0/3 是未知数值，必须回退为空串。
      // 这里按 name 映射回 Dart 枚举，未知数值直接断言上游产物为空串。
      for (final Map<String, Object?> entry in severities) {
        final String name = entry['name']! as String;
        final String expected = entry['toString']! as String;
        final String expectedPlural = entry['toStringPlural']! as String;
        final MarkerSeverity? severity = <MarkerSeverity>[
          MarkerSeverity.hint,
          MarkerSeverity.info,
          MarkerSeverity.warning,
          MarkerSeverity.error,
        ].where((MarkerSeverity s) => _upstreamName(s) == name).firstOrNull;
        if (severity == null) {
          expect(
            expected,
            '',
            reason: '${entry['name']} 是未知数值，上游返回空串',
          );
          expect(expectedPlural, '');
          continue;
        }
        expect(severity.value, entry['value']);
        expect(severity.displayString, expected, reason: name);
        expect(severity.displayStringPlural, expectedPlural, reason: name);
      }
      // Hint 在上游没有显示字符串（`_displayStrings[Hint]` 未设置）。
      expect(MarkerSeverity.hint.displayString, '');
      expect(MarkerSeverity.hint.displayStringPlural, '');
    });
  });

  // ---------------------------------------------------------------------------
  // MON-SUP-02 LSP-08：`Disposable` / `DisposableStore`
  // ---------------------------------------------------------------------------
  group('MON-SUP-02 LSP-08: DisposableStore matches upstream runtime', () {
    final Map<String, Object?> disposableStore =
        (reference['disposableStore']! as Map<Object?, Object?>)
            .cast<String, Object?>();

    /// 复现采集脚本里的同一组操作，返回与上游 `events` 等价的轨迹。
    List<String> replayTrace(
      List<String> consoleWarnings,
    ) {
      final List<String> events = <String>[];
      final void Function(String)? previous = disposableStoreWarn;
      disposableStoreWarn = consoleWarnings.add;
      try {
        final DisposableStore store = DisposableStore();
        events.add('initial-add-order:');
        store.add(_Recording(events, 'a'));
        store.add(_Recording(events, 'b'));
        store.add(_Recording(events, 'c'));
        store.dispose();
        events.add('after-first-dispose');
        store.dispose();
        store.clear();
        events.add('after-second-dispose-and-clear');

        final _Recording leaked = _Recording(events, 'leaked');
        final _Recording returned = store.add(leaked);
        events.add('add-after-dispose-returned-same:${identical(returned, leaked)}');
        store.dispose();
        events.add('after-third-dispose');

        final DisposableStore selfStore = DisposableStore();
        String selfAddError = '';
        try {
          selfStore.add(selfStore);
        } on StateError catch (e) {
          selfAddError = e.message;
        }
        events.add('self-add-threw:${selfAddError.isNotEmpty}');
        selfStore.dispose();

        final DisposableStore clearable = DisposableStore();
        clearable.add(_Recording(events, 'clear-1'));
        clearable.clear();
        clearable.add(_Recording(events, 'clear-2'));
        clearable.dispose();
        events.add('after-clear-then-add-then-dispose');

        final DisposableStore setStore = DisposableStore();
        int sameDisposeCount = 0;
        final DisposableLike same = _Counting(() => sameDisposeCount++);
        setStore.add(same);
        setStore.add(same);
        setStore.dispose();
        events.add('same-instance-dispose-count:$sameDisposeCount');

        final _SampleDisposable sample = _SampleDisposable();
        sample.dispose();
        sample.dispose();
        events.add(
          'disposable-register-dispose-count:${sample.registeredDisposeCount}',
        );
        int noneDisposes = 0;
        Disposable.none.dispose();
        noneDisposes++;
        events.add('disposable-none-disposes:$noneDisposes');

        final StringBuffer selfRegisterError = StringBuffer();
        _SelfRegistering(selfRegisterError).dispose();
        events.add(
          'disposable-self-register-threw:${selfRegisterError.isNotEmpty}',
        );

        expect(
          DisposableStore.disableDisposedWarning,
          disposableStore['disableDisposedWarningDefault'],
          reason: 'DISABLE_DISPOSED_WARNING 默认值必须与上游一致',
        );
        expect(sameDisposeCount, disposableStore['sameInstanceDisposeCount']);
        expect(
          sample.registeredDisposeCount,
          disposableStore['disposableRegisterDisposeCount'],
        );
        expect(selfAddError, disposableStore['selfAddError']);
        expect(
          selfRegisterError.toString(),
          disposableStore['selfRegisterError'],
        );
        return events;
      } finally {
        disposableStoreWarn = previous;
      }
    }

    test('完整操作轨迹逐条与上游一致', () {
      final List<String> warnings = <String>[];
      final List<String> actual = replayTrace(warnings);
      final List<String> expected =
          (disposableStore['events']! as List<Object?>).cast<String>();
      expect(actual, expected);
    });

    test('对已 dispose 的 store 再次 add：警告文本与上游一致且不注册', () {
      final List<String> warnings = <String>[];
      replayTrace(warnings);
      final List<String> expectedWarnings =
          (disposableStore['consoleWarnings']! as List<Object?>).cast<String>();
      expect(expectedWarnings, hasLength(1));
      expect(warnings, expectedWarnings);
    });

    test('DISABLE_DISPOSED_WARNING 抑制警告且仍不注册', () {
      final List<String> warnings = <String>[];
      final DisposableStore store = DisposableStore();
      store.dispose();
      final _Recording late = _Recording(warnings, 'late');
      final void Function(String)? previous = disposableStoreWarn;
      disposableStoreWarn = warnings.add;
      DisposableStore.disableDisposedWarning = true;
      try {
        store.add(late);
      } finally {
        DisposableStore.disableDisposedWarning = false;
        disposableStoreWarn = previous;
      }
      expect(warnings, isEmpty);
      expect(store.size, 0);
    });

    test('clear 不标记 disposed，之后仍可继续 add', () {
      final List<String> events = <String>[];
      final DisposableStore store = DisposableStore()
        ..add(_Recording(events, 'one'));
      store.clear();
      expect(store.isDisposed, isFalse);
      expect(store.size, 0);
      store.add(_Recording(events, 'two'));
      expect(store.size, 1);
      store.dispose();
      expect(events, <String>['one', 'two']);
    });

    test('dispose 幂等：第二次调用不再释放（上游 _isDisposed 守卫）', () {
      final List<String> events = <String>[];
      final DisposableStore store = DisposableStore()
        ..add(_Recording(events, 'x'));
      store.dispose();
      store.dispose();
      expect(events, <String>['x']);
    });

    test('某个 disposable 抛错时其余仍被释放且集合已清空（上游 try/finally）', () {
      final List<String> events = <String>[];
      final DisposableStore store = DisposableStore()
        ..add(_Recording(events, 'a'))
        ..add(_Throwing())
        ..add(_Recording(events, 'c'));
      expect(store.dispose, throwsStateError);
      expect(events, <String>['a']);
      expect(store.size, 0, reason: '上游 finally 会清空 _toDispose');
    });
  });

  // ---------------------------------------------------------------------------
  // MON-SUP-01 SUP-02：contextkey 的 < / <= / > / >=
  // ---------------------------------------------------------------------------
  group('MON-SUP-01 SUP-02: context key comparisons match upstream runtime',
      () {
    final List<Map<String, Object?>> comparisons =
        (reference['contextKeyComparisons']! as List<Object?>)
            .cast<Map<String, Object?>>();

    test('语料同时覆盖 4 个比较算子与上游测试原例', () {
      expect(comparisons, isNotEmpty);
      final Set<String> types = comparisons
          .map((Map<String, Object?> c) => c['type']! as String)
          .toSet();
      expect(types, contains('_ContextKeyGreaterExpr'));
      expect(types, contains('_ContextKeyGreaterEqualsExpr'));
      expect(types, contains('_ContextKeySmallerExpr'));
      expect(types, contains('_ContextKeySmallerEqualsExpr'));
    });

    // 每个上游用例一个 test，失败时能直接定位表达式与上下文。
    for (int i = 0; i < comparisons.length; i++) {
      final Map<String, Object?> entry = comparisons[i];
      final String expression = entry['expression']! as String;
      final Map<String, Object?> values =
          (entry['values']! as Map<Object?, Object?>).cast<String, Object?>();
      test('[$i] $expression <- ${jsonEncode(values)}', () {
        final ContextKeyService service = ContextKeyService(values);
        expect(service.evaluate(expression), entry['evaluates']);
      });
    }

    test('比较算子与 ==/!=/in/=~ 共存且 <= 优先于 <、>= 优先于 >', () {
      final ContextKeyService service = ContextKeyService(<String, Object?>{
        'a': 2,
        'b': 2,
        'lanes': <String>['x', 'y'],
      });
      expect(service.evaluate('a <= 2'), isTrue);
      expect(service.evaluate('a >= 2'), isTrue);
      expect(service.evaluate('b < 2'), isFalse);
      expect(service.evaluate('b > 2'), isFalse);
      expect(service.evaluate("a == 2 && b != 3"), isTrue);
      expect(service.evaluate('a > 1 && a in lanes'), isFalse);
    });

    test('右值是带引号字符串时按上游归一化：数值串参与比较，非数值串恒 false', () {
      final ContextKeyService service = ContextKeyService(<String, Object?>{
        'a': 5,
      });
      // 上游 `withFloatOrStr` 把可解析的字符串右值转成数字。
      expect(service.evaluate('a > "3"'), isTrue);
      expect(service.evaluate('a > 3'), isTrue);
      // 不可解析的字符串右值保留为 string，evaluate 直接返回 false。
      expect(service.evaluate('a > "x"'), isFalse);
      expect(service.evaluate('a <= "x"'), isFalse);
    });
  });
}

/// Records its own dispose into [events], like the collector's `{ dispose() {} }`
/// objects.
class _Recording implements DisposableLike {
  _Recording(this.events, this.label);

  final List<String> events;
  final String label;

  @override
  void dispose() => events.add(label);
}

class _Counting implements DisposableLike {
  _Counting(this.onDispose);

  final void Function() onDispose;

  @override
  void dispose() => onDispose();
}

class _Throwing implements DisposableLike {
  @override
  void dispose() => throw StateError('boom');
}

/// Upstream `class Sample extends Disposable { constructor() { super();
/// this._register({ dispose() { baseDisposeCount++; } }); } }`.
class _SampleDisposable extends Disposable {
  int registeredDisposeCount = 0;

  _SampleDisposable() {
    register(_Counting(() => registeredDisposeCount++));
  }
}

/// Upstream `class SelfRegistering extends Disposable { constructor() {
/// super(); try { this._register(this); } catch { ... } } }`.
class _SelfRegistering extends Disposable {
  _SelfRegistering(StringBuffer errorSink) {
    try {
      register(this);
    } on StateError catch (e) {
      errorSink.write(e.message);
    }
  }
}
