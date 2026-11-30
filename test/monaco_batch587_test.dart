// 1:1 replay of editor/browser/widget/diff_editor/registrations.contribution.ts.
// Truth: tool/ts2dart/_batch587_truth.cjs -> batch587_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/browser/widget/diff_editor/registrations.contribution.dart'
    as reg;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch587_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('diff editor registrations match real TS truth', () {
    expect(<Object?>[
      reg.diffMoveBorder,
      reg.diffMoveBorderActive,
      reg.diffEditorUnchangedRegionShadow,
    ], expected['colors']);
    expect(<Object?>[reg.diffInsertIcon, reg.diffRemoveIcon], expected['icons']);

    final Map<String, reg.DiffDecorationOptions> decorations =
        <String, reg.DiffDecorationOptions>{
      'diffLineAddDecorationBackgroundWithIndicator':
          reg.diffLineAddDecorationBackgroundWithIndicator,
      'diffLineDeleteDecorationBackgroundWithIndicator':
          reg.diffLineDeleteDecorationBackgroundWithIndicator,
      'diffLineAddDecorationBackground': reg.diffLineAddDecorationBackground,
      'diffLineDeleteDecorationBackground':
          reg.diffLineDeleteDecorationBackground,
      'diffAddDecoration': reg.diffAddDecoration,
      'diffWholeLineAddDecoration': reg.diffWholeLineAddDecoration,
      'diffAddDecorationEmpty': reg.diffAddDecorationEmpty,
      'diffDeleteDecoration': reg.diffDeleteDecoration,
      'diffWholeLineDeleteDecoration': reg.diffWholeLineDeleteDecoration,
      'diffDeleteDecorationEmpty': reg.diffDeleteDecorationEmpty,
    };
    final List<Object?> actual = decorations.entries.map((e) {
      final reg.DiffDecorationOptions o = e.value;
      return <Object?>[
        e.key,
        o.className,
        o.description,
        o.isWholeLine,
        o.marginClassName,
        o.linesDecorationsClassName,
        o.shouldFillLineOnLineBreak,
      ];
    }).toList();
    expect(actual, expected['decorations']);
  });
}
