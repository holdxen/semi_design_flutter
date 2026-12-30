// `colorizedBracketPairs`：语言配置里的「参与括号对着色的括号子集」。
//
// Upstream evidence:
//  * `src/vs/editor/common/languages/languageConfiguration.ts:85`
//    `colorizedBracketPairs?: CharacterPair[]`（per-language 配置字段）；
//  * `src/vs/editor/common/languages/supports/languageBracketsConfiguration.ts:51-57`
//    —— 有声明时 `filterValidBrackets(config.colorizedBracketPairs)`，未声明时
//    回退到 `brackets` 并剔除 `<`...`>`（VS Code issue 132476：很多语言把
//    `<`/`>` 当比较运算符，未显式配置就不给它着色）；`:103-105`
//    `filterValidBrackets` 丢弃空字符串括号；
//  * `src/vs/editor/common/languages/languageConfigurationRegistry.ts:242-273`
//    `combineLanguageConfigurations` 逐字段 `entry.colorizedBracketPairs ||
//    result.colorizedBracketPairs`（`:267`，`[]` 在 JS 里 truthy → 显式空列表
//    覆盖低优先级注册）；`:146-164` `editor.language.colorizedBracketPairs`
//    全局/按语言 override 通过 `getCustomizedLanguageConfig` 合并进同一份
//    resolved config（`validateBracketPairs` 非数组 → `undefined`）。
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart';

List<String> _opens(Iterable<CharacterPair> pairs) =>
    <String>[for (final CharacterPair p in pairs) p.open];

void main() {
  group('LanguageConfiguration.colorizedBracketPairs（languageConfiguration.ts:85）', () {
    test('未声明时回退到 brackets 去掉 <...>（languageBracketsConfiguration.ts:53-57）', () {
      const LanguageConfiguration config = LanguageConfiguration(
        brackets: <CharacterPair>[
          CharacterPair('<', '>'),
          CharacterPair('(', ')'),
          CharacterPair('{', '}'),
        ],
      );
      expect(config.declaredColorizedBracketPairs, isNull);
      expect(_opens(config.effectiveColorizedBracketPairs), <String>['(', '{']);
    });

    test('brackets 里没有 <...> 时回退等于 brackets', () {
      const LanguageConfiguration config = LanguageConfiguration(
        brackets: <CharacterPair>[
          CharacterPair('(', ')'),
          CharacterPair('{', '}'),
        ],
      );
      expect(_opens(config.effectiveColorizedBracketPairs), <String>['(', '{']);
      expect(
        _opens(config.effectiveColorizedBracketPairs),
        _opens(config.brackets),
      );
    });

    test('显式子集原样生效，含 <...>（filterValidBrackets(languageBracketsConfiguration.ts:52）', () {
      const LanguageConfiguration config = LanguageConfiguration(
        brackets: <CharacterPair>[CharacterPair('<', '>')],
        colorizedBracketPairs: <CharacterPair>[
          CharacterPair('/*', '*/'),
          CharacterPair('<', '>'),
        ],
      );
      expect(_opens(config.declaredColorizedBracketPairs!), <String>['/*', '<']);
      expect(
        _opens(config.effectiveColorizedBracketPairs),
        <String>['/*', '<'],
      );
    });

    test('显式空列表保持为空：JS truthiness 里 [] 是已配置（与未声明区分）', () {
      const LanguageConfiguration declaredEmpty = LanguageConfiguration(
        brackets: <CharacterPair>[CharacterPair('(', ')')],
        colorizedBracketPairs: <CharacterPair>[],
      );
      expect(declaredEmpty.declaredColorizedBracketPairs, isEmpty);
      expect(declaredEmpty.effectiveColorizedBracketPairs, isEmpty);

      const LanguageConfiguration absent = LanguageConfiguration(
        brackets: <CharacterPair>[CharacterPair('(', ')')],
      );
      expect(absent.declaredColorizedBracketPairs, isNull);
      expect(_opens(absent.effectiveColorizedBracketPairs), <String>['(']);
    });

    test('空字符串括号对被 filterValidBrackets 丢弃（:103-105）', () {
      const LanguageConfiguration config = LanguageConfiguration(
        brackets: <CharacterPair>[CharacterPair('(', ')')],
        colorizedBracketPairs: <CharacterPair>[
          CharacterPair('', ')'),
          CharacterPair('[', ''),
          CharacterPair('{', '}'),
        ],
      );
      expect(
        _opens(config.effectiveColorizedBracketPairs),
        <String>['{'],
      );
    });

    test('recognizedBracketPairs：已声明 colorized 子集与 brackets 取并集（brackets 顺序在前）', () {
      const LanguageConfiguration config = LanguageConfiguration(
        brackets: <CharacterPair>[CharacterPair('<', '>')],
        colorizedBracketPairs: <CharacterPair>[
          CharacterPair('{', '}'),
          CharacterPair('(', ')'),
        ],
      );
      expect(
        _opens(config.recognizedBracketPairs),
        <String>['<', '{', '('],
      );
    });

    test('recognizedBracketPairs：未声明时等于 brackets（回退子集是其子集，不新增）', () {
      const LanguageConfiguration config = LanguageConfiguration(
        brackets: <CharacterPair>[
          CharacterPair('<', '>'),
          CharacterPair('(', ')'),
        ],
      );
      expect(_opens(config.recognizedBracketPairs), <String>['<', '(']);
    });

    test('recognizedBracketPairs：colorized 里重复的 brackets 对不重复出现', () {
      const LanguageConfiguration config = LanguageConfiguration(
        brackets: <CharacterPair>[CharacterPair('(', ')')],
        colorizedBracketPairs: <CharacterPair>[CharacterPair('(', ')')],
      );
      expect(_opens(config.recognizedBracketPairs), <String>['(']);
    });
  });

  group('combineLanguageConfigurations（languageConfigurationRegistry.ts:267）', () {
    test('高优先级注册的 colorizedBracketPairs 整体替换低优先级', () {
      final LanguageConfigurationRegistry registry = LanguageConfigurationRegistry();
      registry.register(
        'x',
        const LanguageConfiguration(
          colorizedBracketPairs: <CharacterPair>[CharacterPair('{', '}')],
        ),
        0,
      );
      registry.register(
        'x',
        const LanguageConfiguration(
          colorizedBracketPairs: <CharacterPair>[CharacterPair('[', ']')],
        ),
        1,
      );
      expect(
        _opens(registry.get('x')!.colorizedBracketPairs),
        <String>['['],
      );
    });

    test('高优先级未声明时沿用低优先级；显式 [] 覆盖低优先级（[] truthy）', () {
      final LanguageConfigurationRegistry registry = LanguageConfigurationRegistry();
      registry.register(
        'y',
        const LanguageConfiguration(
          colorizedBracketPairs: <CharacterPair>[CharacterPair('{', '}')],
        ),
        0,
      );
      registry.register('y', const LanguageConfiguration(), 1);
      expect(
        _opens(registry.get('y')!.colorizedBracketPairs),
        <String>['{'],
      );

      registry.register(
        'y',
        const LanguageConfiguration(colorizedBracketPairs: <CharacterPair>[]),
        2,
      );
      expect(registry.get('y')!.colorizedBracketPairs, isEmpty);
    });

    test('lower 声明而 winner 未声明 → 不视为完全遮蔽（_shadowsLowerRegistrations）', () {
      final LanguageConfigurationRegistry registry = LanguageConfigurationRegistry();
      registry.register(
        'z',
        const LanguageConfiguration(
          colorizedBracketPairs: <CharacterPair>[CharacterPair('{', '}')],
        ),
        0,
      );
      registry.register(
        'z',
        const LanguageConfiguration(comments: CommentRule(lineComment: '//')),
        1,
      );
      // 组合结果必须保留低优先级的 colorized 子集。
      expect(
        _opens(registry.get('z')!.colorizedBracketPairs),
        <String>['{'],
      );
    });
  });

  group('MonacoLanguageConfiguration.fromJson', () {
    test('解析 colorizedBracketPairs（language-configuration.json 形状）', () {
      final MonacoLanguageConfiguration parsed =
          MonacoLanguageConfiguration.fromJson(<Object?, Object?>{
        'brackets': <Object?>[
          <Object?>['<', '>'],
        ],
        'colorizedBracketPairs': <Object?>[
          <Object?>['/*', '*/'],
          <Object?>['{', '}'],
        ],
      });
      expect(parsed.colorizedBracketPairs, isNotNull);
      final LanguageConfiguration config = parsed.toLanguageConfiguration();
      expect(_opens(config.colorizedBracketPairs), <String>['/*', '{']);
      expect(_opens(config.effectiveColorizedBracketPairs), <String>['/*', '{']);
    });

    test('缺键保持 null（走 brackets 回退）', () {
      final MonacoLanguageConfiguration parsed =
          MonacoLanguageConfiguration.fromJson(<Object?, Object?>{
        'brackets': <Object?>[
          <Object?>['(', ')'],
        ],
      });
      expect(parsed.colorizedBracketPairs, isNull);
      expect(
        _opens(parsed.toLanguageConfiguration().effectiveColorizedBracketPairs),
        <String>['('],
      );
    });

    test('畸形值抛 FormatException 并指明路径（同 brackets 解析约定）', () {
      expect(
        () => MonacoLanguageConfiguration.fromJson(<Object?, Object?>{
          'colorizedBracketPairs': 'nope',
        }),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => MonacoLanguageConfiguration.fromJson(<Object?, Object?>{
          'colorizedBracketPairs': <Object?>[
            <Object?>['only-one'],
          ],
        }),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('LanguageConfigurationService override（languageConfigurationRegistry.ts:146-164）', () {
    test('全局 override 并入 resolved config，变更清空缓存并广播 null-language 事件', () {
      final LanguageConfigurationService service = LanguageConfigurationService();
      service.register(
        'lang',
        const LanguageConfiguration(
          brackets: <CharacterPair>[CharacterPair('<', '>')],
        ),
      );
      // 未配置 → 回退 brackets 去掉 <...> → 空。
      expect(
        service.getLanguageConfiguration('lang').underlyingConfig
            .effectiveColorizedBracketPairs,
        isEmpty,
      );

      final List<LanguageConfigurationServiceChangeEvent> events =
          <LanguageConfigurationServiceChangeEvent>[];
      service.onDidChange(events.add);
      service.setGlobalColorizedBracketPairsOverride(
        <CharacterPair>[CharacterPair('(', ')')],
      );
      expect(
        _opens(service.getLanguageConfiguration('lang').underlyingConfig
            .effectiveColorizedBracketPairs),
        <String>['('],
      );
      expect(events, hasLength(1));
      expect(events.single.languageId, isNull);
      expect(events.single.affects('lang'), isTrue);
      // 设置同值是 no-op（上游回调只在配置真的变化时触发）。
      service.setGlobalColorizedBracketPairsOverride(
        <CharacterPair>[CharacterPair('(', ')')],
      );
      expect(events, hasLength(1));
      // null → 未配置，回退 registered brackets 的回退子集。
      service.setGlobalColorizedBracketPairsOverride(null);
      expect(
        service.getLanguageConfiguration('lang').underlyingConfig
            .effectiveColorizedBracketPairs,
        isEmpty,
      );
      expect(events, hasLength(2));
    });

    test('按语言 override 只影响该语言，且仅对已注册语言广播（:94-99）', () {
      final LanguageConfigurationService service = LanguageConfigurationService();
      service.register(
        'a',
        const LanguageConfiguration(
          brackets: <CharacterPair>[CharacterPair('(', ')')],
        ),
      );
      service.register(
        'b',
        const LanguageConfiguration(
          brackets: <CharacterPair>[CharacterPair('(', ')')],
        ),
      );
      final List<LanguageConfigurationServiceChangeEvent> events =
          <LanguageConfigurationServiceChangeEvent>[];
      service.onDidChange(events.add);
      service.setColorizedBracketPairsOverride(
        'a',
        <CharacterPair>[CharacterPair('{', '}')],
      );
      expect(
        _opens(service.getLanguageConfiguration('a').underlyingConfig
            .effectiveColorizedBracketPairs),
        <String>['{'],
      );
      expect(
        _opens(service.getLanguageConfiguration('b').underlyingConfig
            .effectiveColorizedBracketPairs),
        <String>['('],
      );
      expect(events, hasLength(1));
      expect(events.single.languageId, 'a');
      expect(events.single.affects('a'), isTrue);
      expect(events.single.affects('b'), isFalse);
      // 移除本地 override 回落到注册值。
      service.setColorizedBracketPairsOverride('a', null);
      expect(
        _opens(service.getLanguageConfiguration('a').underlyingConfig
            .effectiveColorizedBracketPairs),
        <String>['('],
      );
      expect(events, hasLength(2));
    });

    test('未注册语言走空配置早退，override 不生效（:131-136）', () {
      final LanguageConfigurationService service = LanguageConfigurationService();
      service.setGlobalColorizedBracketPairsOverride(
        <CharacterPair>[CharacterPair('(', ')')],
      );
      final ResolvedLanguageConfiguration resolved =
          service.getLanguageConfiguration('nope');
      expect(resolved.underlyingConfig.colorizedBracketPairs, isEmpty);
      expect(resolved.underlyingConfig.effectiveColorizedBracketPairs, isEmpty);
    });
  });
}
