// HTML completion tests.
//
// Two evidence sources:
//   * `reference parity`: every case in the `completion` section of
//     `reference/upstream_html_reference.json`, captured from
//     `vscode-html-languageservice@5.2.0#HTMLCompletion.doComplete` (the entry
//     Monaco's HTML worker calls). Items are compared field by field (label,
//     LSP kind, filterText, insertTextFormat, `sortText: null`, command,
//     replace range + newText, documentation type/length/hash);
//   * `documented format data`: the whole `data` section is compared against the
//     generated `html_language_data.dart` table (descriptions/references in
//     full, so completion documentation cannot drift from its source);
//   * plus upstream-derived edge probes (case handling, provider disabling,
//     entity ordering/documentation template, attribute-value value sets).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/html/html.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

import 'html_test_support.dart';

/// Replaces `{name}` in an entity label template with the captured entity name.
String _entityLabel(HtmlEntityData entity) => entity.label;

void main() {
  final HtmlLanguageService service = HtmlLanguageService();

  group('completion reference parity', () {
    for (final Map<String, dynamic> completionCase
        in referenceSection('completion')) {
      final String name = completionCase['name'] as String;
      test(name, () {
        final HtmlCompletionOptions options = completionOptionsFromJson(
          completionCase['options'] as Map<String, dynamic>,
        );
        final HtmlCompletionList list = service.completion(
          completionCase['text'] as String,
          referencePosition(completionCase['position'] as List<dynamic>),
          options: options,
        );
        final Map<String, dynamic> expected =
            completionCase['result'] as Map<String, dynamic>;
        expect(list.isIncomplete, expected['isIncomplete']);
        expectJsonEquals(
          nonEntityCompletionItems(list)
              .map(completionItemToJson)
              .toList(growable: false),
          expected['items'],
          reason: '$name items',
        );
        _expectEntityGroup(
          name,
          list,
          expected['entityItems'] as Map<String, dynamic>?,
        );
      });
    }
  });

  group('data provider parity (full descriptions)', () {
    test('tags match the captured default provider table', () {
      expectJsonEquals(
        htmlTags.map(_tagToJson).toList(growable: false),
        referenceData()['tags'],
        reason: 'data.tags',
      );
    });

    test('global attributes match the captured table', () {
      expectJsonEquals(
        htmlGlobalAttributes.map(_attributeToJson).toList(growable: false),
        referenceData()['globalAttributes'],
        reason: 'data.globalAttributes',
      );
    });

    test('value sets match the captured table', () {
      expectJsonEquals(
        htmlValueSets.map(_valueSetToJson).toList(growable: false),
        referenceData()['valueSets'],
        reason: 'data.valueSets',
      );
    });

    test('entity table matches the captured object-key order', () {
      final List<Map<String, dynamic>> expected =
          (referenceData()['entities'] as List<dynamic>)
              .cast<Map<String, dynamic>>()
              .where((Map<String, dynamic> entity) {
        return (entity['name'] as String).endsWith(';');
      }).toList(growable: false);
      expect(htmlEntities, hasLength(expected.length));
      for (int i = 0; i < expected.length; i++) {
        expect(htmlEntities[i].name, expected[i]['name'], reason: 'entity $i');
        expect(htmlEntities[i].char, expected[i]['char'], reason: 'entity $i');
      }
    });

    test('void elements match the captured list', () {
      expect(HtmlData.defaults.voidElements, referenceData()['voidElements']);
    });
  });

  group('default provider queries', () {
    test('provideAttributes appends global attributes for every tag', () {
      final List<HtmlAttributeData> divAttributes =
          HtmlData.defaults.provideAttributes('div');
      expect(
        divAttributes.where(
          (HtmlAttributeData attribute) =>
              attribute.name == 'accesskey',
        ),
        hasLength(1),
      );
      // Unknown tags still get the global attribute list.
      expect(
        HtmlData.defaults.provideAttributes('unknown-tag'),
        hasLength(htmlGlobalAttributes.length),
      );
      // The tag's own attributes come first, then the global list.
      final List<HtmlAttributeData> inputAttributes =
          HtmlData.defaults.provideAttributes('input');
      final HtmlTagData? input = HtmlData.defaults.tagDataFor('input');
      expect(
        inputAttributes.take(input!.attributes.length).map(
              (HtmlAttributeData attribute) => attribute.name,
            ),
        input.attributes.map((HtmlAttributeData attribute) => attribute.name),
      );
    });

    test('provideValues concatenates inline values then the value set', () {
      final List<String> values = HtmlData.defaults
          .provideValues('input', 'type')
          .map((HtmlAttributeValueData value) => value.name)
          .toList(growable: false);
      expect(values, isNotEmpty);
      final HtmlAttributeData typeAttribute = HtmlData.defaults
          .provideAttributes('input')
          .firstWhere((HtmlAttributeData attribute) => attribute.name == 'type');
      expect(typeAttribute.valueSet, isNotNull);
      // Upstream value-set names are short ids (the input `type` attribute uses
      // valueSet `t`); the tabs query concatenates inline values then the set.
      final HtmlValueSetData? valueSet =
          HtmlData.defaults.valueSetFor(typeAttribute.valueSet!);
      expect(valueSet, isNotNull);
      expect(
        values,
        <String>[
          for (final HtmlAttributeValueData value in typeAttribute.values)
            value.name,
          for (final HtmlAttributeValueData value in valueSet!.values)
            value.name,
        ],
      );
      // Unknown attribute/tag pairs provide no values.
      expect(HtmlData.defaults.provideValues('div', 'class'), isEmpty);
      expect(
        HtmlData.defaults.provideValues('unknown-tag', 'unknown-attr'),
        isEmpty,
      );
    });

    test('tag lookup is case-insensitive (upstream toLowerCase)', () {
      expect(
        HtmlData.defaults
            .provideAttributes('DIV')
            .map((HtmlAttributeData attribute) => attribute.name),
        HtmlData.defaults
            .provideAttributes('div')
            .map((HtmlAttributeData attribute) => attribute.name),
      );
      expect(
        HtmlData.defaults
            .provideValues('INPUT', 'TYPE')
            .map((HtmlAttributeValueData value) => value.name),
        HtmlData.defaults
            .provideValues('input', 'type')
            .map((HtmlAttributeValueData value) => value.name),
      );
    });

    test('entity lookup keeps the upstream label shape', () {
      final HtmlEntityData amp = HtmlData.defaults.entities.firstWhere(
        (HtmlEntityData entity) => entity.name == 'amp;',
      );
      expect(amp.char, '&');
      expect(amp.label, '&amp;');
      expect(HtmlData.defaults.entityFor('&amp;'), same(amp));
      expect(HtmlData.defaults.entityFor('&does-not-exist;'), isNull);
    });
  });

  group('upstream-derived completion behavior', () {
    test('all 2125 semicolon entities are proposed after attribute values', () {
      final HtmlCompletionList list = service.completion(
        '<div title="&am',
        const Position(1, 16),
      );
      // Upstream `collectAttributeValueSuggestions` appends
      // `collectCharacterEntityProposals` after the provider values.
      expect(entityCompletionItems(list), hasLength(2125));
      expect(nonEntityCompletionItems(list), isEmpty);
    });

    test('attribute proposals are case-insensitive for the tag', () {
      final List<String> upper = nonEntityCompletionItems(
        service.completion('<DIV ', const Position(1, 6)),
      ).map((HtmlCompletionItem item) => item.label).toList(growable: false);
      final List<String> lower = nonEntityCompletionItems(
        service.completion('<div ', const Position(1, 6)),
      ).map((HtmlCompletionItem item) => item.label).toList(growable: false);
      expect(upper, lower);
      // The snippet still uses the lowercase attribute name from the data.
      expect(
        nonEntityCompletionItems(
          service.completion('<DIV ', const Position(1, 6)),
        ).first.textEdit.newText,
        'accesskey="\$1"',
      );
    });

    test('entity documentation is the capture template with the char', () {
      final HtmlCompletionList list = service.completion(
        '<div>&',
        const Position(1, 7),
      );
      for (final HtmlCompletionItem item
          in entityCompletionItems(list).take(20)) {
        final String entityName = item.label.substring(1);
        final HtmlEntityData entity = HtmlData.defaults.entities.firstWhere(
          (HtmlEntityData candidate) => candidate.name == entityName,
        );
        expect(
          item.documentation!.value,
          "Character entity representing '${entity.char}'",
        );
        expect(item.documentation!.isPlainString, isTrue);
        expect(item.kind, HtmlCompletionItemKind.keyword);
        expect(item.insertTextFormat, HtmlInsertTextFormat.plainText);
      }
    });

    test('entity proposals need a `&` before the alphanumeric run', () {
      // `collectCharacterEntityProposals` walks back over letters/digits only
      // and requires `&` directly before that run.
      expect(
        entityCompletionItems(
          service.completion('<div>a', const Position(1, 7)),
        ),
        isEmpty,
      );
      expect(
        entityCompletionItems(
          service.completion('<div>&', const Position(1, 7)),
        ),
        hasLength(2125),
      );
    });

    test('disabled provider keeps only the data-* proposal', () {
      final HtmlCompletionList list = service.completion(
        '<div ',
        const Position(1, 6),
        options: const HtmlCompletionOptions(
          disabledProviderIds: <String>{'html5'},
        ),
      );
      expect(
        list.items.map((HtmlCompletionItem item) => item.label),
        <String>['data-'],
      );
    });

    test('auto-close snippet is suppressed and void tags never close', () {
      expect(
        nonEntityCompletionItems(
          service.completion(
            '<div>',
            const Position(1, 6),
            options: const HtmlCompletionOptions(
              hideAutoCompleteProposals: true,
            ),
          ),
        ),
        isEmpty,
      );
      expect(
        nonEntityCompletionItems(
          service.completion('<br>', const Position(1, 5)),
        ),
        isEmpty,
      );
    });

    test('documentation is plaintext for clients without markdown', () {
      final HtmlLanguageService plaintextService =
          HtmlLanguageService(supportsMarkdown: false);
      final HtmlCompletionList list =
          plaintextService.completion('<div', const Position(1, 5));
      final HtmlCompletionItem divItem = list.items.firstWhere(
        (HtmlCompletionItem item) => item.label == 'div',
      );
      final HtmlCompletionDocumentation documentation = divItem.documentation!;
      expect(documentation.kind, 'plaintext');
      expect(documentation.value, contains('MDN Reference: https://'));
    });
  });
}

void _expectEntityGroup(
  String caseName,
  HtmlCompletionList list,
  Map<String, dynamic>? expected,
) {
  final List<HtmlCompletionItem> entities = entityCompletionItems(list);
  if (expected == null) {
    expect(entities, isEmpty, reason: '$caseName entity group');
    return;
  }
  expect(entities, hasLength(expected['count']), reason: '$caseName count');
  final int kind = expected['kind'] as int;
  final int? insertTextFormat = expected['insertTextFormat'] as int?;
  final List<dynamic> textEditRange = expected['textEditRange'] as List<dynamic>;
  final String template = expected['documentationTemplate'] as String;
  // The captured order is `htmlEntities.entities` order filtered to the names
  // that end with `;`, which is exactly the generated table's order.
  for (int i = 0; i < entities.length; i++) {
    final HtmlCompletionItem item = entities[i];
    final HtmlEntityData entity = htmlEntities[i];
    expect(item.label, _entityLabel(entity), reason: '$caseName entity $i');
    expect(item.kind.lspValue, kind, reason: '$caseName entity $i kind');
    expect(
      item.insertTextFormat?.lspValue,
      insertTextFormat,
      reason: '$caseName entity $i insertTextFormat',
    );
    expect(
      rangeList(item.textEdit.range),
      textEditRange,
      reason: '$caseName entity $i range',
    );
    expect(
      item.textEdit.newText,
      item.label,
      reason: '$caseName entity $i newText',
    );
    expect(
      item.documentation!.value,
      template.replaceAll('{char}', entity.char),
      reason: '$caseName entity $i documentation',
    );
  }
  // Samples captured by the script pin the documentation format explicitly.
  for (final Map<String, dynamic> sample
      in (expected['samples'] as List<dynamic>).cast<Map<String, dynamic>>()) {
    final String label = sample['label'] as String;
    final HtmlCompletionItem item = entities.firstWhere(
      (HtmlCompletionItem candidate) => candidate.label == label,
    );
    expect(item.documentation!.value, sample['documentation'], reason: label);
  }
}

// --- data JSON serialization (capture shape) -------------------------------

Map<String, dynamic> _markupToJson(HtmlMarkupContent? markup) {
  if (markup == null) return <String, dynamic>{};
  return <String, dynamic>{
    'kind': markup.kind,
    'length': markup.value.length,
    'hash': fnv1a32(markup.value),
    'value': markup.value,
  };
}

Map<String, dynamic>? _descriptionToJson(HtmlMarkupContent? markup) {
  if (markup == null) return null;
  return _markupToJson(markup);
}

List<Map<String, dynamic>> _referencesToJson(
  List<HtmlDataReference> references,
) {
  return <Map<String, dynamic>>[
    for (final HtmlDataReference reference in references)
      <String, dynamic>{'name': reference.name, 'url': reference.url},
  ];
}

Map<String, dynamic> _valueToJson(HtmlAttributeValueData value) {
  final Map<String, dynamic> json = <String, dynamic>{
    'name': value.name,
    'description': _descriptionToJson(value.description),
  };
  if (value.references.isNotEmpty) {
    json['references'] = _referencesToJson(value.references);
  }
  return json;
}

Map<String, dynamic> _attributeToJson(HtmlAttributeData attribute) {
  final Map<String, dynamic> json = <String, dynamic>{
    'name': attribute.name,
    'description': _descriptionToJson(attribute.description),
  };
  if (attribute.valueSet != null) json['valueSet'] = attribute.valueSet;
  if (attribute.values.isNotEmpty) {
    json['values'] = attribute.values.map(_valueToJson).toList(growable: false);
  }
  if (attribute.references.isNotEmpty) {
    json['references'] = _referencesToJson(attribute.references);
  }
  return json;
}

Map<String, dynamic> _tagToJson(HtmlTagData tag) {
  final Map<String, dynamic> json = <String, dynamic>{
    'name': tag.name,
    'void': tag.isVoid,
    'description': _descriptionToJson(tag.description),
    'attributes': tag.attributes.map(_attributeToJson).toList(growable: false),
  };
  if (tag.references.isNotEmpty) {
    json['references'] = _referencesToJson(tag.references);
  }
  return json;
}

Map<String, dynamic> _valueSetToJson(HtmlValueSetData valueSet) {
  return <String, dynamic>{
    'name': valueSet.name,
    'values': valueSet.values.map(_valueToJson).toList(growable: false),
  };
}
