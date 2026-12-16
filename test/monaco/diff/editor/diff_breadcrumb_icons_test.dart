import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon.dart';

Widget _host(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

void main() {
  group('symbolKindCodiconName', () {
    test('maps every LSP SymbolKind like upstream SymbolKinds.toIcon', () {
      const Map<String, String> expected = <String, String>{
        'file': 'symbol-file',
        'module': 'symbol-module',
        'namespace': 'symbol-namespace',
        'package': 'symbol-package',
        'class': 'symbol-class',
        'method': 'symbol-method',
        'property': 'symbol-property',
        'field': 'symbol-field',
        'constructor': 'symbol-constructor',
        'enum': 'symbol-enum',
        'interface': 'symbol-interface',
        'function': 'symbol-function',
        'variable': 'symbol-variable',
        'constant': 'symbol-constant',
        'string': 'symbol-string',
        'number': 'symbol-number',
        'boolean': 'symbol-boolean',
        'array': 'symbol-array',
        'object': 'symbol-object',
        'key': 'symbol-key',
        'null': 'symbol-null',
        'enumMember': 'symbol-enum-member',
        'struct': 'symbol-struct',
        'event': 'symbol-event',
        'operator': 'symbol-operator',
        'typeParameter': 'symbol-type-parameter',
      };

      for (final MapEntry<String, String> entry in expected.entries) {
        expect(
          symbolKindCodiconName(entry.key),
          entry.value,
          reason: 'kind ${entry.key}',
        );
        expect(
          Codicon.byName(entry.value),
          isNotNull,
          reason: '${entry.value} must exist in the codicon table',
        );
      }
    });

    test('normalises case, whitespace and kebab/snake separators', () {
      expect(symbolKindCodiconName('enum-member'), 'symbol-enum-member');
      expect(symbolKindCodiconName('enum_member'), 'symbol-enum-member');
      expect(symbolKindCodiconName('EnumMember'), 'symbol-enum-member');
      expect(symbolKindCodiconName('typeParameter'), 'symbol-type-parameter');
      expect(symbolKindCodiconName('type-parameter'), 'symbol-type-parameter');
      expect(symbolKindCodiconName('  Class  '), 'symbol-class');
    });

    test('missing and unknown kinds degrade to null instead of guessing', () {
      expect(symbolKindCodiconName(null), isNull);
      expect(symbolKindCodiconName(''), isNull);
      expect(symbolKindCodiconName('   '), isNull);
      expect(symbolKindCodiconName('mystery'), isNull);
      // Already a codicon name: still unknown as a symbol kind name.
      expect(symbolKindCodiconName('symbol-class'), isNull);
    });
  });

  group('buildDiffBreadcrumbKindIcon', () {
    testWidgets('renders the mapped symbol codicon', (
      WidgetTester tester,
    ) async {
      final Widget? icon = buildDiffBreadcrumbKindIcon(
        'class',
        key: const ValueKey<String>('icon'),
        size: 13,
        color: const Color(0xFF112233),
      );
      expect(icon, isNotNull);

      await tester.pumpWidget(_host(icon!));
      final CodiconIcon codicon = tester.widget<CodiconIcon>(
        find.byKey(const ValueKey<String>('icon')),
      );
      expect(codicon.icon, Codicon.byName('symbol-class'));
      expect(codicon.icon, Codicon.symbolClass);
      expect(codicon.size, 13);
      expect(codicon.color, const Color(0xFF112233));
      expect(tester.takeException(), isNull);
    });

    testWidgets('returns null for an absent or unknown kind', (
      WidgetTester tester,
    ) async {
      expect(buildDiffBreadcrumbKindIcon(null), isNull);
      expect(buildDiffBreadcrumbKindIcon('mystery'), isNull);
      expect(buildDiffBreadcrumbKindIcon(''), isNull);
      expect(tester.takeException(), isNull);
    });
  });

  group('buildDiffBreadcrumbSeparator', () {
    testWidgets('uses the upstream chevron-right codicon', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(buildDiffBreadcrumbSeparator(size: 12)));
      final CodiconIcon icon = tester.widget<CodiconIcon>(
        find.byType(CodiconIcon),
      );
      expect(icon.icon, Codicon.byName('chevron-right'));
      expect(icon.icon, Codicon.chevronRight);
      expect(icon.size, 12);
      expect(tester.takeException(), isNull);
    });
  });
}
