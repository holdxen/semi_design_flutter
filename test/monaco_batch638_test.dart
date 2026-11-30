// 1:1 replay of colorizedBracketPairsDecorationProvider.ts.
// Truth: tool/ts2dart/_batch638_truth.cjs -> batch638_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/event.dart' show Emitter, Event;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/colorized_bracket_pairs_decoration_provider.dart'
    show
        BracketInfoForColorization,
        BracketPairColorizationOptionsForColorization,
        ColorizedBracketPairsDecorationProvider,
        TextModelForColorization,
        bracketPairColorizationTheming;

class _Model implements TextModelForColorization {
  _Model(this._options) {
    _options = _options;
  }
  BracketPairColorizationOptionsForColorization _options;
  final Emitter<Object?> _emitter = Emitter<Object?>();

  @override
  BracketPairColorizationOptionsForColorization get colorizationOptions => _options;
  void setOptions(BracketPairColorizationOptionsForColorization o) => _options = o;
  @override
  Event<Object?> get onBracketPairsChanged => _emitter.event;
  void fire() => _emitter.fire(null);
  @override
  List<BracketInfoForColorization> getBracketsInRange(Range range) =>
      <BracketInfoForColorization>[
        BracketInfoForColorization(Range(1, 1, 1, 2), 0, 0, false),
        BracketInfoForColorization(Range(1, 3, 1, 4), 4, 1, false),
        BracketInfoForColorization(Range(2, 1, 2, 2), 2, 2, true),
      ];
  @override
  int getLineCount() => 2;
}

class _Theme {
  Object getColor(String id) => _Color(id);
}

class _Color {
  _Color(this.id);
  final String id;
  bool isTransparent() => false;
  @override
  String toString() => '#$id';
}

class _Collector {
  final List<String> rules = <String>[];
  void addRule(String rule) => rules.add(rule);
}

final Map<String, dynamic> _truth =
    jsonDecode(File('tool/ts2dart/batch638_truth.json').readAsStringSync())
        as Map<String, dynamic>;
List<Object?> _c(int i) => (_truth['cases'] as List)[i] as List<Object?>;

Object? _project(List<dynamic> decorations) => decorations.map((dynamic d) {
      return <String, Object?>{
        'id': d.id,
        'cls': d.inlineClassName,
        'range': d.range.toString(),
        'owner': d.ownerId,
      };
    }).toList();

void main() {
  final _Model model = _Model(BracketPairColorizationOptionsForColorization(
    enabled: true,
    independentColorPoolPerBracketType: false,
  ));
  final ColorizedBracketPairsDecorationProvider provider =
      ColorizedBracketPairsDecorationProvider(model);
  int fired = 0;
  provider.onDidChange((_) => fired++);
  model.fire();

  group('colorizedBracketPairsDecorationProvider.ts (1:1 truth replay)', () {
    test('onDidChange', () => expect(fired, _c(0)[1]));
    test('default', () {
      expect(jsonEncode(_project(provider.getDecorationsInRange(Range(1, 1, 2, 3), 1))),
          jsonEncode(_c(1)[1]));
    });
    test('noOwner', () {
      expect(jsonEncode(provider.getDecorationsInRange(Range(1, 1, 2, 3))), '[]');
    });
    test('minimap', () {
      expect(jsonEncode(provider.getDecorationsInRange(Range(1, 1, 2, 3), 1, false, false, true)), '[]');
    });
    test('all', () {
      expect(jsonEncode(_project(provider.getAllDecorations(1))), jsonEncode(_c(4)[1]));
    });
    test('independent', () {
      model.setOptions(BracketPairColorizationOptionsForColorization(
        enabled: true,
        independentColorPoolPerBracketType: true,
      ));
      provider.handleDidChangeOptions(null);
      expect(jsonEncode(_project(provider.getDecorationsInRange(Range(1, 1, 2, 3), 1))),
          jsonEncode(_c(5)[1]));
    });
    test('disabled', () {
      model.setOptions(BracketPairColorizationOptionsForColorization(
        enabled: false,
        independentColorPoolPerBracketType: true,
      ));
      provider.handleDidChangeOptions(null);
      expect(jsonEncode(provider.getDecorationsInRange(Range(1, 1, 2, 3), 1)), '[]');
      expect(jsonEncode(provider.getAllDecorations(1)), '[]');
    });
    test('theming', () {
      final _Collector collector = _Collector();
      bracketPairColorizationTheming(_Theme(), collector);
      const Map<String, String> ids = <String, String>{
        'editorBracketHighlight.foreground1': 'c1',
        'editorBracketHighlight.foreground2': 'c2',
        'editorBracketHighlight.foreground3': 'c3',
        'editorBracketHighlight.foreground4': 'c4',
        'editorBracketHighlight.foreground5': 'c5',
        'editorBracketHighlight.foreground6': 'c6',
        'editorBracketHighlight.unexpectedBracket.foreground': 'cu',
      };
      final List<String> normalized = collector.rules
          .map((String r) => ids.entries.fold<String>(
              r, (String acc, MapEntry<String, String> e) => acc.replaceAll(e.key, e.value)))
          .toList();
      expect(jsonEncode(normalized), jsonEncode(_c(8)[1]));
    });
  });
}
