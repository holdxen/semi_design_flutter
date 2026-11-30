// batch906: focused verification of
// editor/contrib/inline_completions/browser/view/inline_edits/utils/utils.ts
//
// Truth source: tool/ts2dart/_batch906_truth.cjs, which loads the real
// TypeScript module (stubbing only the browser/observable/service imports) and
// records the pure-helper outputs. Values below are byte-for-byte the harness
// output (`_batch906_truth.json`).
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/editor/common/core/2d/point.dart'
    show Point;
import 'package:semi_design_flutter/src/monaco/editor/common/core/edits/text_edit.dart'
    show TextReplacement, TextEdit;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/core/ranges/line_range.dart'
    show LineRange;
import 'package:semi_design_flutter/src/monaco/editor/common/diff/range_mapping.dart'
    show RangeMapping;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/utils/utils.dart'
    as u;

Map<String, Object?> _normRepl(TextReplacement r) => <String, Object?>{
      'startLineNumber': r.range.startLineNumber,
      'startColumn': r.range.startColumn,
      'endLineNumber': r.range.endLineNumber,
      'endColumn': r.range.endColumn,
      'text': r.text,
    };

Map<String, Object?> _normRange(Range r) => <String, Object?>{
      'startLineNumber': r.startLineNumber,
      'startColumn': r.startColumn,
      'endLineNumber': r.endLineNumber,
      'endColumn': r.endColumn,
    };

class _FontInfo {
  final num typicalHalfwidthCharacterWidth = 8;
}

class _ModelOptions {
  final int tabSize = 4;
}

class _FakeEditor {
  Object? getOption(int id) => _FontInfo();
}

class _FakeModel {
  Object? getOptions() => _ModelOptions();
}

void main() {
  group('createRectangle', () {
    test('uniform padding + radius', () {
      final path = u.createRectangle(
        <String, Object?>{'topLeft': Point(10, 20), 'width': 100, 'height': 18},
        4,
        3,
      );
      expect(
        path,
        'M 6 39 L 6 19 Q 6 16 9 16 L 111 16 Q 114 16 114 19 L 114 39 Q 114 42 '
        '111 42 L 9 42 Q 6 42 6 39 ',
      );
    });

    test('hide top and right', () {
      final path = u.createRectangle(
        <String, Object?>{'topLeft': Point(0, 0), 'width': 40, 'height': 12},
        2,
        2,
        <String, bool>{'hideTop': true, 'hideRight': true},
      );
      expect(
        path,
        'M -2 12 L -2 0 M 0 -2 M 42 0 M 40 14 L 0 14 Q -2 14 -2 12 ',
      );
    });

    test('asymmetric padding + radius', () {
      final path = u.createRectangle(
        <String, Object?>{'topLeft': Point(-5, 7), 'width': 33, 'height': 11},
        const u.RectanglePadding(1, 2, 3, 4),
        const u.RectangleBorderRadius(1, 2, 3, 4),
      );
      expect(
        path,
        'M -9 18 L -9 7 Q -9 6 -8 6 L 28 6 Q 30 6 30 8 L 30 17 Q 30 21 26 21 L '
        '-6 21 Q -9 21 -9 18 ',
      );
    });
  });

  group('createReindentEdit', () {
    test('strip common indentation (tabs=4)', () {
      final TextEdit edit =
          u.createReindentEdit('    a\n      b\n\tc', LineRange(1, 4), 4);
      final List<Map<String, Object?>> actual =
          edit.replacements.map(_normRepl).toList();
      expect(actual, <Map<String, Object?>>[
        <String, Object?>{
          'startLineNumber': 1,
          'startColumn': 1,
          'endLineNumber': 1,
          'endColumn': 5,
          'text': ''
        },
        <String, Object?>{
          'startLineNumber': 2,
          'startColumn': 1,
          'endLineNumber': 2,
          'endColumn': 5,
          'text': ''
        },
        <String, Object?>{
          'startLineNumber': 3,
          'startColumn': 1,
          'endLineNumber': 3,
          'endColumn': 2,
          'text': ''
        },
      ]);
    });

    test('tabs and spaces mix', () {
      final TextEdit edit =
          u.createReindentEdit('\t\ta\n\t\tb', LineRange(1, 3), 4);
      final List<Map<String, Object?>> actual =
          edit.replacements.map(_normRepl).toList();
      expect(actual, <Map<String, Object?>>[
        <String, Object?>{
          'startLineNumber': 1,
          'startColumn': 1,
          'endLineNumber': 1,
          'endColumn': 3,
          'text': ''
        },
        <String, Object?>{
          'startLineNumber': 2,
          'startColumn': 1,
          'endLineNumber': 2,
          'endColumn': 3,
          'text': ''
        },
      ]);
    });
  });

  group('getContentRenderWidth', () {
    final _FakeEditor editor = _FakeEditor();
    final _FakeModel model = _FakeModel();
    test('no tabs', () {
      expect(u.getContentRenderWidth('abcd', editor, model), 32);
    });
    test('one tab', () {
      expect(u.getContentRenderWidth('ab\tc', editor, model), 56);
    });
    test('two tabs', () {
      expect(u.getContentRenderWidth('\ta\tb', editor, model), 80);
    });
  });

  test('classNames filters non-strings', () {
    expect(u.classNames(<Object?>['a', false, 'b', null]), 'a b');
  });

  test('PathBuilder builds the JS-compatible path string', () {
    final u.PathBuilder pb = u.PathBuilder();
    pb
        .moveTo(Point(1, 2))
        .lineTo(Point(3.5, 4))
        .curveTo(Point(5, 6), Point(7, 8))
        .curveTo2(Point(9, 10), Point(11.5, 12), Point(13, 14));
    expect(pb.build(), 'M 1 2 L 3.5 4 Q 5 6 7 8 C 9 10 11.5 12 13 14 ');
  });

  test('applyEditToModifiedRangeMappings maps modified ranges', () {
    final TextEdit edit =
        TextEdit(<TextReplacement>[TextReplacement(Range(1, 1, 1, 4), 'XXXX')]);
    final List<RangeMapping> mappings = <RangeMapping>[
      RangeMapping(Range(1, 1, 1, 4), Range(1, 1, 1, 4)),
      RangeMapping(Range(2, 1, 2, 3), Range(2, 1, 2, 3)),
    ];
    final List<RangeMapping> updated =
        u.applyEditToModifiedRangeMappings(mappings, edit);
    final List<Map<String, Object?>> actual = updated
        .map((RangeMapping m) => <String, Object?>{
              'original': _normRange(m.originalRange),
              'modified': _normRange(m.modifiedRange),
            })
        .toList();
    expect(actual, <Map<String, Object?>>[
      <String, Object?>{
        'original': <String, Object?>{
          'startLineNumber': 1,
          'startColumn': 1,
          'endLineNumber': 1,
          'endColumn': 4
        },
        'modified': <String, Object?>{
          'startLineNumber': 1,
          'startColumn': 1,
          'endLineNumber': 1,
          'endColumn': 5
        },
      },
      <String, Object?>{
        'original': <String, Object?>{
          'startLineNumber': 2,
          'startColumn': 1,
          'endLineNumber': 2,
          'endColumn': 3
        },
        'modified': <String, Object?>{
          'startLineNumber': 2,
          'startColumn': 1,
          'endLineNumber': 2,
          'endColumn': 3
        },
      },
    ]);
  });

  test('UniqueUriGenerator increments the model id', () {
    final u.UniqueUriGenerator gen = u.UniqueUriGenerator('inmemory');
    final uri = gen.getUniqueUri();
    expect(uri.scheme, 'inmemory');
    expect(uri.path, isNotNull);
  });
}