// `colorizedBracketPairs` 在括号对着色器（`BracketColorizer`）上的消费。
//
// Upstream evidence:
//  * `src/vs/editor/common/model/bracketPairsTextModelPart/`
//    `colorizedBracketPairsDecorationProvider.ts:67-74` —— 着色装饰来自
//    `getBracketsInRange(range, onlyColorizedBrackets=true)`；
//  * `bracketPairsTree.ts:342` —— `colorize = !onlyColorizedBrackets ||
//    !node.closingBracket || closing.closesColorized(opening)`：只有
//    「闭括号着色集合」里的括号对才有着色槽位，集合外的括号不着色；
//    `:347-371` 只有 colorize 的对才给子节点 +1 层级（集合外的对不贡献
//    嵌套深度）；`levelPerBracketType`（independentColorPoolPerBracketType）
//    同样只在 colorize 时自增（`:346-357`）；
//  * 集合本身来自 `languageBracketsConfiguration.ts:51-57`（声明即用、
//    未声明回退 brackets 去掉 `<`...`>`），由 LanguageConfiguration 的
//    `effectiveColorizedBracketPairs` 解析。
//
// Port 侧约定：`BracketColorizer.bracketPairs` 默认仍是语言无关的
// `()[]{}`（无语言配置时保持旧行为的既定偏差：上游对无配置/plaintext
// 不着色，见 languageConfigurationRegistry.ts:307-320 注册的
// `colorizedBracketPairs: []`）；带语言配置时由接线层传入
// `effectiveColorizedBracketPairs`。
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/bracket_pair_colorizer.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';

List<String> _lines(List<String> l) => l;

String Function(int) _reader(List<String> lines) => (int n) => lines[n - 1];

void main() {
  group('BracketColorizer.bracketPairs（colorized 子集）', () {
    test('默认集合仍是语言无关的 ()[]{ }（无配置旧行为回归守卫）', () {
      final BracketColorizer c = BracketColorizer();
      final Map<int, int> colors =
          c.colorsFor(1, _reader(<String>['x ( y [ z { w } v ] u )']), totalLines: 1);
      expect(colors[2], 0); // (
      expect(colors[6], 1); // [
      expect(colors[10], 2); // {
      expect(colors[14], 2); // }
      expect(colors[18], 1); // ]
      expect(colors[22], 0); // )
    });

    test('子集外的括号不着色（bracketPairsTree.ts:342 colorize 判定）', () {
      final BracketColorizer c = BracketColorizer()
        ..bracketPairs = <CharacterPair>[
          const CharacterPair('/*', '*/'),
          const CharacterPair('<', '>'),
        ];
      // 0:x 1:sp 2:( 3:sp 4:) 5:sp 6:/ 7:* 8:sp 9:a 10:sp 11:* 12:/
      // 13:sp 14:< 15:sp 16:b 17:sp 18:>
      final Map<int, int> colors = c.colorsFor(
        1,
        _reader(<String>['x ( ) /* a */ < b >']),
        totalLines: 1,
      );
      // 子集里的 /* */ <> 都有着色槽位……
      expect(colors.containsKey(6), isTrue, reason: '/ 的着色槽位');
      expect(colors.containsKey(7), isTrue, reason: '* 的着色槽位');
      expect(colors[11], colors[6], reason: '*/ 与 /* 同色');
      expect(colors[12], colors[6]);
      expect(colors[14], isNotNull);
      expect(colors[18], colors[14], reason: '> 与 < 同色');
      // ……() 在子集外，完全不着色。
      expect(colors.containsKey(2), isFalse, reason: '子集外的 ( 不着色');
      expect(colors.containsKey(4), isFalse, reason: '子集外的 ) 不着色');
    });

    test('多字符括号按 token 匹配并整段着色，跨行配对同色', () {
      final BracketColorizer c = BracketColorizer()
        ..bracketPairs = <CharacterPair>[
          const CharacterPair('/*', '*/'),
          const CharacterPair('(', ')'),
        ];
      final List<String> lines = _lines(<String>['/* ( a', ') */']);
      final Map<int, int> line1 = c.colorsFor(1, _reader(lines), totalLines: 2);
      expect(line1[0], 0, reason: '/ 深度 0');
      expect(line1[1], 0, reason: '* 深度 0（同一 token）');
      expect(line1[3], 1, reason: '（( 深度 1）');
      final Map<int, int> line2 = c.colorsFor(2, _reader(lines), totalLines: 2);
      expect(line2[0], 1, reason: ') 与 ( 同色（跨行）');
      expect(line2[2], 0, reason: '*/ 与 /* 同色（跨行）');
      expect(line2[3], 0);
    });

    test('前缀更长的括号优先匹配（<< 与 < 共存）', () {
      final BracketColorizer c = BracketColorizer()
        ..bracketPairs = <CharacterPair>[
          const CharacterPair('<', '>'),
          const CharacterPair('<<', '>>'),
        ];
      final Map<int, int> colors =
          c.colorsFor(1, _reader(<String>['a << b >> c']), totalLines: 1);
      // 0:a 1:sp 2:< 3:< 4:sp 5:b 6:sp 7:> 8:> 9:sp 10:c
      expect(colors[2], 0, reason: '<< 整体匹配，深度 0');
      expect(colors[3], 0, reason: '第二个 < 属于同一 token');
      expect(colors[7], 0, reason: '>> 与 << 同色');
      expect(colors[8], 0);
      expect(colors.containsKey(4), isFalse,
          reason: '不是 < < 逐个匹配（上游 getRegExpStr sort+reverse）');
      // 嵌套同类型仍然逐层递增（换新实例避开行缓存）。
      final BracketColorizer nestedColorizer = BracketColorizer()
        ..bracketPairs = <CharacterPair>[
          const CharacterPair('<', '>'),
          const CharacterPair('<<', '>>'),
        ];
      final Map<int, int> nested =
          nestedColorizer.colorsFor(1, _reader(<String>['<< << >> >>']), totalLines: 1);
      // 0:< 1:< 3:< 4:< 6:> 7:> 9:> 10:>
      expect(nested[0], 0);
      expect(nested[3], 1, reason: '内层 << 深度 1');
      expect(nested[6], 1, reason: '内层 >> 与内层 << 同色');
      expect(nested[9], 0, reason: '外层 >> 与外层 << 同色');
    });

    test('改集合即失效缓存；同集合重设不清缓存语义（结果一致）', () {
      final BracketColorizer c = BracketColorizer();
      final List<String> lines = _lines(<String>['( a )']);
      expect(c.colorsFor(1, _reader(lines), totalLines: 1).containsKey(0),
          isTrue);
      c.bracketPairs = <CharacterPair>[const CharacterPair('[', ']')];
      final Map<int, int> after = c.colorsFor(1, _reader(lines), totalLines: 1);
      expect(after, isEmpty, reason: '() 已不在集合里');
      c.bracketPairs = <CharacterPair>[const CharacterPair('[', ']')];
      final Map<int, int> again = c.colorsFor(1, _reader(lines), totalLines: 1);
      expect(again, isEmpty);
    });
  });

  group('未声明 colorizedBracketPairs 时的 brackets 回退（languageBracketsConfiguration.ts:53-57）', () {
    test('effectiveColorizedBracketPairs 喂给着色器：<> 被剔除，其余照常着色', () {
      const LanguageConfiguration config = LanguageConfiguration(
        brackets: <CharacterPair>[
          CharacterPair('<', '>'),
          CharacterPair('(', ')'),
        ],
      );
      final BracketColorizer c = BracketColorizer()
        ..bracketPairs = config.effectiveColorizedBracketPairs;
      final Map<int, int> colors =
          c.colorsFor(1, _reader(<String>['< a > ( b )']), totalLines: 1);
      // 0:< 1:  2:a 3:  4:> 5:  6:( 7:  8:b 9:  10:)
      expect(colors.containsKey(0), isFalse, reason: '< 不在回退集合里');
      expect(colors.containsKey(4), isFalse, reason: '> 不在回退集合里');
      expect(colors[6], 0, reason: '( 着色');
      expect(colors[10], 0, reason: ') 着色');
    });

    test('显式子集胜出：brackets 是 (){}[] 但声明只着色 <>', () {
      const LanguageConfiguration config = LanguageConfiguration(
        brackets: <CharacterPair>[
          CharacterPair('(', ')'),
          CharacterPair('[', ']'),
          CharacterPair('{', '}'),
        ],
        colorizedBracketPairs: <CharacterPair>[CharacterPair('<', '>')],
      );
      final BracketColorizer c = BracketColorizer()
        ..bracketPairs = config.effectiveColorizedBracketPairs;
      final Map<int, int> colors =
          c.colorsFor(1, _reader(<String>['( < )']), totalLines: 1);
      // 0:( 1:sp 2:< 3:sp 4:)
      expect(colors.containsKey(0), isFalse);
      expect(colors.containsKey(2), isTrue, reason: '< 着色');
      expect(colors.containsKey(4), isFalse, reason: ') 不着色');
    });
  });

  group('independentColorPoolPerBracketType 在自定义子集下不变（:346-357）', () {
    test('false：按总嵌套深度取槽位', () {
      final BracketColorizer c = BracketColorizer()
        ..bracketPairs = <CharacterPair>[
          const CharacterPair('(', ')'),
          const CharacterPair('<', '>'),
        ];
      final Map<int, int> colors =
          c.colorsFor(1, _reader(<String>['( < > )']), totalLines: 1);
      // 0:( 1:  2:< 3:  4:> 5:  6:)
      expect(colors[0], 0);
      expect(colors[2], 1);
      expect(colors[4], 1);
      expect(colors[6], 0);
    });

    test('true：每种开括号各自独立计数（嵌套深度不跨类型累计）', () {
      final BracketColorizer c = BracketColorizer()
        ..bracketPairs = <CharacterPair>[
          const CharacterPair('(', ')'),
          const CharacterPair('<', '>'),
        ]
        ..independentColorPoolPerBracketType = true;
      final Map<int, int> colors =
          c.colorsFor(1, _reader(<String>['( < > )']), totalLines: 1);
      expect(colors[0], 0, reason: '( 第 0 层');
      expect(colors[2], 0, reason: '< 独立计数也是第 0 层');
      expect(colors[4], 0);
      expect(colors[6], 0);
    });

    test('true：同类型嵌套仍逐层递增', () {
      final BracketColorizer c = BracketColorizer()
        ..bracketPairs = <CharacterPair>[
          const CharacterPair('(', ')'),
          const CharacterPair('<', '>'),
        ]
        ..independentColorPoolPerBracketType = true;
      final Map<int, int> colors =
          c.colorsFor(1, _reader(<String>['( < ( ) > )']), totalLines: 1);
      // 0:( 1:sp 2:< 3:sp 4:( 5:sp 6:) 7:sp 8:> 9:sp 10:)
      expect(colors[0], 0, reason: '外层 ( 第 0 层');
      expect(colors[2], 0, reason: '< 独立第 0 层');
      expect(colors[4], 1, reason: '内层 ( 第 1 层');
      expect(colors[6], 1, reason: ') 与内层 ( 同色');
      expect(colors[8], 0, reason: '> 与 < 同色');
      expect(colors[10], 0, reason: ') 与外层 ( 同色');
    });
  });
}
