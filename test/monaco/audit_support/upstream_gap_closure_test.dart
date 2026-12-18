// MON-SUP-01 / MON-SUP-02 缺口收口的回归测试（本仓内断言，不依赖上游 checkout）。
//
// 与 `upstream_audit_support_reference_test.dart` 的分工：
//   * 那个文件逐字段对照上游运行时采集的参照 JSON（证明与上游等价）；
//   * 本文件在**仓库内**用上游测试原例的期望值做持续回归（不需要 Node / 上游
//     checkout 也能跑），并覆盖 Dart 侧独有的边界与集成点。
//
// 覆盖的上游条目：
//   * MON-SUP-01 SUP-02（contextkey）：`<` / `<=` / `>` / `>=` 比较算子。
//     期望值取自上游 `src/vs/platform/contextkey/test/common/contextkey.test.ts`
//     的 'Greater, GreaterEquals, Smaller, SmallerEquals evaluate' 用例。
//   * MON-SUP-01 SUP-04（markers）：`IMarkerData.makeKey` / `makeKey` 的
//     `¦` 分隔与转义、缺失字段、hint 无显示名。
//   * MON-SUP-02 LSP-08（utils）：`Disposable` / `DisposableStore` 批量注册、
//     逆序无关的注册顺序释放、幂等、clear 后可复用、自注册守卫。
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/support/disposable_store.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// Upstream `createContext({...})` in `contextkey.test.ts`.
ContextKeyService _context([Map<String, Object?> values = const <String, Object?>{}]) =>
    ContextKeyService(values);

/// Upstream `checkEvaluate(expr, ctx, expected)` in
/// 'Greater, GreaterEquals, Smaller, SmallerEquals evaluate'.
///
/// The full upstream matrix (50 rows) lives in the reference JSON; this is the
/// checkout-free subset that guards the same expectation values.
void _checkEvaluate(
  String expression,
  Map<String, Object?> values,
  bool expected,
) {
  expect(
    _context(values).evaluate(expression),
    expected,
    reason: '$expression <- $values',
  );
}

MarkerData _marker({
  required Range range,
  required MarkerSeverity severity,
  required String message,
  String? source,
  Object? code,
}) =>
    MarkerData(
      range: range,
      severity: severity,
      message: message,
      source: source,
      code: code,
    );

void main() {
  group('SUP-02 contextkey: comparison operators (upstream test matrix)', () {
    test('greater: > numeric and string values', () {
      _checkEvaluate('a > 1', <String, Object?>{}, false);
      _checkEvaluate('a > 1', <String, Object?>{'a': 0}, false);
      _checkEvaluate('a > 1', <String, Object?>{'a': 1}, false);
      _checkEvaluate('a > 1', <String, Object?>{'a': 2}, true);
      _checkEvaluate('a > 1', <String, Object?>{'a': '0'}, false);
      _checkEvaluate('a > 1', <String, Object?>{'a': '1'}, false);
      _checkEvaluate('a > 1', <String, Object?>{'a': '2'}, true);
      _checkEvaluate('a > 1', <String, Object?>{'a': 'a'}, false);
    });

    test('greater: > multi-digit and float right-hand sides', () {
      _checkEvaluate('a > 10', <String, Object?>{'a': 2}, false);
      _checkEvaluate('a > 10', <String, Object?>{'a': 11}, true);
      _checkEvaluate('a > 10', <String, Object?>{'a': '11'}, true);
      _checkEvaluate('a > 10', <String, Object?>{'a': '2'}, false);
      _checkEvaluate('a > 1.1', <String, Object?>{'a': 1}, false);
      _checkEvaluate('a > 1.1', <String, Object?>{'a': 2}, true);
      _checkEvaluate('a > 1.1', <String, Object?>{'a': 11}, true);
      _checkEvaluate('a > 1.1', <String, Object?>{'a': '1.1'}, false);
      _checkEvaluate('a > 1.1', <String, Object?>{'a': '2'}, true);
      _checkEvaluate('a > 1.1', <String, Object?>{'a': '11'}, true);
    });

    test('greater: string right-hand side is never a comparison', () {
      // 上游把不可解析的字符串右值保留为 string，`evaluate` 直接返回 false。
      _checkEvaluate('a > b', <String, Object?>{'a': 'b'}, false);
      _checkEvaluate('a > b', <String, Object?>{'a': 'c'}, false);
      _checkEvaluate('a > b', <String, Object?>{'a': 1000}, false);
    });

    test('greater-equals / smaller / smaller-equals', () {
      _checkEvaluate('a >= 2', <String, Object?>{'a': '1'}, false);
      _checkEvaluate('a >= 2', <String, Object?>{'a': '2'}, true);
      _checkEvaluate('a >= 2', <String, Object?>{'a': '3'}, true);
      _checkEvaluate('a < 2', <String, Object?>{'a': '1'}, true);
      _checkEvaluate('a < 2', <String, Object?>{'a': '2'}, false);
      _checkEvaluate('a < 2', <String, Object?>{'a': '3'}, false);
      _checkEvaluate('a <= 2', <String, Object?>{'a': '1'}, true);
      _checkEvaluate('a <= 2', <String, Object?>{'a': '2'}, true);
      _checkEvaluate('a <= 2', <String, Object?>{'a': '3'}, false);
    });

    test('comparison negation evaluates the mirrored operator', () {
      // 上游 `negate()` 把比较节点换成镜像算子：
      //   !(a > 0)  -> a <= 0    !(a >= 0) -> a < 0
      //   !(a < 0)  -> a >= 0    !(a <= 0) -> a > 0
      // 所以求值结果 = 镜像算子的结果（对照上游运行时采集值）。
      _checkEvaluate('!(a > 0)', <String, Object?>{'a': 1}, false);
      _checkEvaluate('!(a > 0)', <String, Object?>{'a': 0}, true);
      _checkEvaluate('!(a <= 0)', <String, Object?>{'a': -1}, false);
      _checkEvaluate('!(a <= 0)', <String, Object?>{'a': 0}, false);
      _checkEvaluate('!(a < 0)', <String, Object?>{'a': -1}, false);
      _checkEvaluate('!(a < 0)', <String, Object?>{'a': 0}, true);
      _checkEvaluate('!(a >= 0)', <String, Object?>{'a': 0}, false);
      _checkEvaluate('!(a >= 0)', <String, Object?>{'a': 1}, false);
    });

    test('comparisons compose with && / || and keep && precedence', () {
      expect(
        _context(<String, Object?>{'a': 2, 'b': true})
            .evaluate('a >= 1 && a < 3'),
        isTrue,
      );
      expect(
        _context(<String, Object?>{'a': 3, 'b': true})
            .evaluate('a >= 1 && a < 3'),
        isFalse,
      );
      // `a > 0 || b` 在上游序列化为 `b || a > 0`，两者求值相同。
      expect(
        _context(<String, Object?>{'a': 0, 'b': true}).evaluate('a > 0 || b'),
        isTrue,
      );
      expect(
        _context(<String, Object?>{'a': 1, 'b': false}).evaluate('(a > 0 || b) && b'),
        isFalse,
      );
    });

    test('left-hand value is parsed like JS parseFloat (prefix parse, NaN)', () {
      // `parseFloat('  2  ') === 2`、`parseFloat('2px') === 2`。
      expect(_context(<String, Object?>{'a': '  2  '}).evaluate('a > 1'), isTrue);
      expect(_context(<String, Object?>{'a': '2px'}).evaluate('a > 1'), isTrue);
      // NaN 与任何数值比较都是 false，包括 <= / >=。
      for (final String expression in <String>[
        'a < 1',
        'a <= 1',
        'a > 1',
        'a >= 1',
      ]) {
        expect(
          _context(<String, Object?>{'a': 'x'}).evaluate(expression),
          isFalse,
          reason: expression,
        );
        expect(
          _context(<String, Object?>{}).evaluate(expression),
          isFalse,
          reason: 'missing key: $expression',
        );
      }
    });

    test('quoted numeric right-hand side is normalised to a number', () {
      expect(_context(<String, Object?>{'a': 5}).evaluate('a > "3"'), isTrue);
      expect(_context(<String, Object?>{'a': 5}).evaluate('a <= "5"'), isTrue);
      expect(_context(<String, Object?>{'a': 5}).evaluate('a > "x"'), isFalse);
    });

    test('<= / >= win over < / > at the operator level', () {
      // `a <= 2` 必须被解析成 SmallerEquals，而不是 `a < ( =2 )` 之类的残句。
      expect(_context(<String, Object?>{'a': 2}).evaluate('a <= 2'), isTrue);
      expect(_context(<String, Object?>{'a': 2}).evaluate('a >= 2'), isTrue);
      expect(_context(<String, Object?>{'a': 2}).evaluate('a <=2'), isTrue);
      expect(_context(<String, Object?>{'a': 2}).evaluate('a>= 2'), isTrue);
    });

    test('comparison operators do not disturb == / != / in / =~', () {
      final ContextKeyService keys = _context(<String, Object?>{
        'a': 2,
        'lang': 'dart',
        'supported': <String>['dart', 'json'],
      });
      expect(keys.evaluate("a == 2 && lang == 'dart'"), isTrue);
      expect(keys.evaluate('a != 3'), isTrue);
      expect(keys.evaluate('lang in supported'), isTrue);
      expect(keys.evaluate('lang =~ /da.*/'), isTrue);
      expect(keys.evaluate('a > 1 && lang in supported'), isTrue);
    });
  });

  group('SUP-04 markers: IMarkerData.makeKey', () {
    test('joins fields with ¦ and puts an empty segment at both ends', () {
      final MarkerData marker = _marker(
        range: Range(3, 5, 3, 12),
        severity: MarkerSeverity.error,
        message: 'expected ;',
        source: 'ts',
        code: 'TS1005',
      );
      expect(marker.makeKey(), '¦ts¦TS1005¦Error¦expected ;¦3¦5¦3¦12¦');
      expect(
        marker.makeKeyOptionalMessage(false),
        '¦ts¦TS1005¦Error¦¦3¦5¦3¦12¦',
        reason: 'useMessage=false 时 message 段为空',
      );
    });

    test('absent source/code/severity-name become empty segments', () {
      final MarkerData marker = _marker(
        // Hint 在上游没有显示字符串。
        range: Range(1, 1, 1, 1),
        severity: MarkerSeverity.hint,
        message: 'm',
      );
      expect(marker.makeKey(), '¦¦¦¦m¦1¦1¦1¦1¦');
    });

    test('¦ inside source/code/message is escaped as \\¦', () {
      final MarkerData marker = _marker(
        range: Range(1, 1, 1, 2),
        severity: MarkerSeverity.warning,
        message: 'm¦n',
        source: 'a¦b',
        code: 'c¦d',
      );
      expect(marker.makeKey(), '¦a\\¦b¦c\\¦d¦Warning¦m\\¦n¦1¦1¦1¦2¦');
    });

    test('code object form uses its value', () {
      final MarkerData marker = _marker(
        range: Range(1, 1, 1, 5),
        severity: MarkerSeverity.error,
        message: 'unused',
        source: 'eslint',
        code: const MarkerCode('no-unused-vars', target: 'https://eslint.org/x'),
      );
      expect(marker.makeKey(), '¦eslint¦no-unused-vars¦Error¦unused¦1¦1¦1¦5¦');
    });

    test('non-string, non-MarkerCode code is rejected like upstream', () {
      // 上游只做 `typeof code === 'string'` 检查，数字 code 会读 `code.value`
      // 并抛 TypeError；Dart 侧以 ArgumentError 拒绝，而不是伪造 key。
      final MarkerData marker = _marker(
        range: Range(1, 1, 1, 1),
        severity: MarkerSeverity.error,
        message: 'm',
        code: 2322,
      );
      expect(marker.makeKey, throwsArgumentError);
      expect(() => marker.makeKeyOptionalMessage(false), throwsArgumentError);
    });

    test('makeKey is stable for equal inputs and differs on any field change', () {
      MarkerData build({int line = 2, String message = 'm'}) => _marker(
        range: Range(line, 1, line, 2),
        severity: MarkerSeverity.info,
        message: message,
        source: 's',
        code: 'c',
      );
      expect(build().makeKey(), build().makeKey());
      expect(build().makeKey(), isNot(build(line: 3).makeKey()));
      // useMessage=true 时 message 参与 key；上游默认（makeKey）包含 message。
      expect(build().makeKey(), isNot(build(message: 'n').makeKey()));
    });

    test('MarkerSeverity display strings match upstream (_displayStrings)', () {
      expect(MarkerSeverity.error.displayString, 'Error');
      expect(MarkerSeverity.warning.displayString, 'Warning');
      expect(MarkerSeverity.info.displayString, 'Info');
      expect(MarkerSeverity.hint.displayString, '');
      expect(MarkerSeverity.error.displayStringPlural, 'Errors');
      expect(MarkerSeverity.warning.displayStringPlural, 'Warnings');
      expect(MarkerSeverity.info.displayStringPlural, 'Infos');
      expect(MarkerSeverity.hint.displayStringPlural, '');
    });
  });

  group('LSP-08 utils: Disposable / DisposableStore', () {
    test('add returns the disposable and keeps insertion order', () {
      final List<String> released = <String>[];
      final DisposableStore store = DisposableStore();
      final _Fake a = _Fake('a', released);
      expect(identical(store.add(a), a), isTrue);
      store
        ..add(_Fake('b', released))
        ..add(_Fake('c', released));
      expect(store.size, 3);
      store.dispose();
      expect(released, <String>['a', 'b', 'c']);
    });

    test('dispose is idempotent and marks the store disposed', () {
      final List<String> released = <String>[];
      final DisposableStore store = DisposableStore()
        ..add(_Fake('a', released));
      store.dispose();
      expect(store.isDisposed, isTrue);
      store.dispose();
      expect(released, <String>['a']);
      expect(store.size, 0);
    });

    test('clear releases without marking disposed; store stays reusable', () {
      final List<String> released = <String>[];
      final DisposableStore store = DisposableStore()
        ..add(_Fake('first', released));
      store.clear();
      expect(store.isDisposed, isFalse);
      expect(released, <String>['first']);
      store.add(_Fake('second', released));
      store.dispose();
      expect(released, <String>['first', 'second']);
    });

    test('registering the same instance twice releases it once', () {
      final List<String> released = <String>[];
      final _Fake fake = _Fake('x', released);
      final DisposableStore store = DisposableStore()
        ..add(fake)
        ..add(fake);
      expect(store.size, 1);
      store.dispose();
      expect(released, <String>['x']);
    });

    test('registering a store on itself throws', () {
      final DisposableStore store = DisposableStore();
      expect(() => store.add(store), throwsStateError);
    });

    test('adding to a disposed store warns (opt-out) and does not register', () {
      final List<String> warnings = <String>[];
      final void Function(String)? previous = disposableStoreWarn;
      disposableStoreWarn = warnings.add;
      try {
        final DisposableStore store = DisposableStore()..dispose();
        store.add(_Fake('late', <String>[]));
        expect(store.size, 0, reason: '上游不注册，附加对象泄漏');
        expect(warnings.single, contains('already been disposed of'));

        warnings.clear();
        DisposableStore.disableDisposedWarning = true;
        store.add(_Fake('late', <String>[]));
        expect(warnings, isEmpty);
      } finally {
        DisposableStore.disableDisposedWarning = false;
        disposableStoreWarn = previous;
      }
    });

    test('a throwing disposable still clears the store (upstream try/finally)', () {
      final List<String> released = <String>[];
      final DisposableStore store = DisposableStore()
        ..add(_Fake('a', released))
        ..add(_Throwing())
        ..add(_Fake('c', released));
      expect(store.dispose, throwsStateError);
      expect(released, <String>['a']);
      expect(store.size, 0);
    });

    test('Disposable base class releases registered children once', () {
      final List<String> released = <String>[];
      final _Owner owner = _Owner(released);
      owner.dispose();
      owner.dispose();
      expect(released, <String>['child']);
      // None 是上游的空操作单例，调用多少次都无副作用。
      Disposable.none
        ..dispose()
        ..dispose();
    });

    test('Disposable cannot register itself', () {
      expect(() => _SelfOwner().registerSelf(), throwsStateError);
    });

    test('DisposableStore aggregates a feature-style registration set', () {
      // 对应上游 LspDiagnosticsFeature / LspClient 的用法：一次 store 聚合
      // 多个注册，dispose 时全部释放。
      final List<String> released = <String>[];
      final DisposableStore store = DisposableStore();
      for (final String name in <String>['provider', 'listener', 'command']) {
        store.add(_Fake(name, released));
      }
      store.dispose();
      expect(released, <String>['provider', 'listener', 'command']);
      expect(store.size, 0);
    });
  });
}

class _Fake implements DisposableLike {
  _Fake(this.label, this.released);

  final String label;
  final List<String> released;

  @override
  void dispose() => released.add(label);
}

class _Throwing implements DisposableLike {
  @override
  void dispose() => throw StateError('boom');
}

class _Owner extends Disposable {
  _Owner(List<String> released) {
    register(_Fake('child', released));
  }
}

class _SelfOwner extends Disposable {
  void registerSelf() => register(this);
}
