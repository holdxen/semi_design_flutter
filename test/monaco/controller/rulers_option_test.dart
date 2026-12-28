// Upstream `EditorRulers` / `IRulerOption` parity (`editorOptions.ts:4101-4162`,
// `clampedInt` at `editorOptions.ts:1286-1297`).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';

void main() {
  group('EditorRulers.validate (editorOptions.ts:4112-4133)', () {
    test('default is empty and optionValue reports upstream empty list', () {
      final MonacoEditorOptions options = MonacoEditorOptions.defaults;
      expect(options.rulers, isEmpty);
      expect(options.rulerOptions, isEmpty);
      expect(options.optionValue('rulers'), isEmpty);
    });

    test(
      'numbers become {column, color: null}, sorted ascending, no dedup',
      () {
        final MonacoEditorOptions options = MonacoEditorOptions(
          rulers: <int>[100, 40, 40],
        );
        expect(options.rulers, <int>[40, 40, 100]);
        expect(options.rulerOptions, <MonacoRulerOption>[
          MonacoRulerOption(column: 40),
          MonacoRulerOption(column: 40),
          MonacoRulerOption(column: 100),
        ]);
        expect(options.optionValue('rulers'), <Map<String, Object?>>[
          <String, Object?>{'column': 40, 'color': null},
          <String, Object?>{'column': 40, 'color': null},
          <String, Object?>{'column': 100, 'color': null},
        ]);
      },
    );

    test(
      'object {column, color} form and mixed int/map lists are supported',
      () {
        final MonacoEditorOptions options = MonacoEditorOptions(
          rulers: <Object?>[
            120,
            <String, Object?>{'column': 80, 'color': '#00ff00'},
          ],
        );
        expect(options.rulers, <int>[80, 120]);
        expect(options.rulerOptions, <MonacoRulerOption>[
          const MonacoRulerOption(column: 80, color: '#00ff00'),
          const MonacoRulerOption(column: 120),
        ]);
        expect(options.optionValue('rulers'), <Map<String, Object?>>[
          <String, Object?>{'column': 80, 'color': '#00ff00'},
          <String, Object?>{'column': 120, 'color': null},
        ]);
      },
    );

    test(
      'non-array input falls back to default [] (validate & constructor)',
      () {
        for (final Object? input in <Object?>[
          null,
          80,
          '80,100',
          <String, Object?>{'column': 80},
          true,
          <int>{80, 100}, // JS Set is not Array.isArray
        ]) {
          expect(
            MonacoEditorOptions.validateRulers(input),
            isEmpty,
            reason: 'input=$input',
          );
          final MonacoEditorOptions options = MonacoEditorOptions(
            rulers: input,
          );
          expect(options.rulers, isEmpty);
          expect(options.rulerOptions, isEmpty);
        }
      },
    );

    test(
      'null/bool/string items are skipped; map {} is an object (column 0)',
      () {
        final List<MonacoRulerOption> rulers =
            MonacoEditorOptions.validateRulers(<Object?>[
              80,
              null,
              true,
              false,
              '90',
              60,
              <String, Object?>{},
            ]);
        expect(rulers, <MonacoRulerOption>[
          const MonacoRulerOption(column: 0),
          const MonacoRulerOption(column: 60),
          const MonacoRulerOption(column: 80),
        ]);
      },
    );

    test(
      'clampedInt(value, 0, 0, 10000): parseInt, default 0, clamp, |0 trunc',
      () {
        final List<MonacoRulerOption> rulers =
            MonacoEditorOptions.validateRulers(<Object?>[
              -5,
              20000,
              80.5,
              '80px',
              'abc',
              '  +25ch',
              double.nan,
              double.infinity,
              double.negativeInfinity,
              <String, Object?>{'column': '120abc'},
              <String, Object?>{'column': '80px'},
              <String, Object?>{'column': true},
              <String, Object?>{'column': null},
              <String, Object?>{'column': -1.5},
            ]);
        // Top-level string elements ('80px', 'abc', '  +25ch') are SKIPPED by
        // EditorRulers.validate; only numbers or object/map elements push.
        // Inside a map, `column` strings DO go through parseInt ('80px'→80).
        expect(rulers.map((MonacoRulerOption r) => r.column).toList(), <int>[
          0,
          0,
          0,
          0,
          0,
          0,
          80,
          80,
          120,
          10000,
          10000,
        ]);
        for (final MonacoRulerOption ruler in rulers) {
          expect(ruler.color, isNull);
        }
      },
    );

    test(
      'color is preserved verbatim (including empty string), null if missing',
      () {
        final List<MonacoRulerOption>
        rulers = MonacoEditorOptions.validateRulers(<Object?>[
          <String, Object?>{'column': 30, 'color': ''},
          <String, Object?>{'column': 40},
          <String, Object?>{'column': 50, 'color': null},
          <String, Object?>{'column': 60, 'color': 'rgb(1, 2, 3)'},
          // Non-string color values normalize to null (browser drops invalid
          // CSS colors too, so both render with editorRuler.foreground).
          <String, Object?>{'column': 70, 'color': 123},
        ]);
        expect(rulers[0].color, '');
        expect(rulers[1].color, isNull);
        expect(rulers[2].color, isNull);
        expect(rulers[3].color, 'rgb(1, 2, 3)');
        expect(rulers[4].color, isNull);
      },
    );

    test('sort is stable for equal columns (ties keep input order)', () {
      final List<MonacoRulerOption> rulers = MonacoEditorOptions.validateRulers(
        <Object?>[
          <String, Object?>{'column': 50, 'color': '#111111'},
          50,
          <String, Object?>{'column': 50, 'color': '#222222'},
          <String, Object?>{'column': 10, 'color': '#aaaaaa'},
        ],
      );
      expect(rulers.map((MonacoRulerOption r) => r.column), <int>[
        10,
        50,
        50,
        50,
      ]);
      expect(rulers[1].color, '#111111');
      expect(rulers[2].color, isNull);
      expect(rulers[3].color, '#222222');
    });
  });

  group('MonacoRulerOption and MonacoEditorOptions integration', () {
    test('MonacoRulerOption copyWith / == / hashCode / toMap / toJson', () {
      const MonacoRulerOption a = MonacoRulerOption(
        column: 80,
        color: '#ff0000',
      );
      const MonacoRulerOption b = MonacoRulerOption(
        column: 80,
        color: '#ff0000',
      );
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
      expect(a.toMap(), <String, Object?>{'column': 80, 'color': '#ff0000'});
      expect(a.toJson(), a.toMap());
      expect(
        a.copyWith(column: 90),
        const MonacoRulerOption(column: 90, color: '#ff0000'),
      );
      // Explicit color: null clears a non-null color.
      expect(a.copyWith(color: null).color, isNull);
      expect(a.toString(), contains('80'));
    });

    test(
      'copyWith preserves rulers by default and updates via ints or maps',
      () {
        final MonacoEditorOptions base = MonacoEditorOptions(
          rulers: <Object?>[
            <String, Object?>{'column': 80, 'color': '#123456'},
            40,
          ],
        );
        final MonacoEditorOptions unchanged = base.copyWith(fontSize: 16);
        expect(unchanged.rulerOptions, base.rulerOptions);
        expect(unchanged.rulers, <int>[40, 80]);

        final MonacoEditorOptions ints = base.copyWith(
          rulers: const <int>[30, 10],
        );
        expect(ints.rulers, <int>[10, 30]);
        expect(
          ints.rulerOptions.every((MonacoRulerOption r) => r.color == null),
          isTrue,
        );

        final MonacoEditorOptions maps = base.copyWith(
          rulers: <Map<String, Object?>>[
            <String, Object?>{'column': 60, 'color': '#abcdef'},
          ],
        );
        expect(maps.rulerOptions, const <MonacoRulerOption>[
          MonacoRulerOption(column: 60, color: '#abcdef'),
        ]);

        final MonacoEditorOptions cleared = base.copyWith(
          rulers: const <int>[],
        );
        expect(cleared.rulers, isEmpty);
        expect(cleared.rulerOptions, isEmpty);
      },
    );

    test(
      '== and hashCode compare normalized rulers; sorting makes lists equal',
      () {
        final MonacoEditorOptions a = MonacoEditorOptions(
          rulers: <int>[20, 10],
        );
        final MonacoEditorOptions b = MonacoEditorOptions(
          rulers: <int>[10, 20],
        );
        expect(a, equals(b));
        expect(a.hashCode, b.hashCode);
        expect(
          MonacoEditorOptions(rulers: const <int>[10]),
          equals(
            MonacoEditorOptions(
              rulers: <Map<String, Object?>>[
                <String, Object?>{'column': 10},
              ],
            ),
          ),
        );
        expect(
          MonacoEditorOptions(
            rulers: <Map<String, Object?>>[
              <String, Object?>{'column': 80, 'color': '#111111'},
            ],
          ),
          isNot(
            equals(
              MonacoEditorOptions(
                rulers: <Map<String, Object?>>[
                  <String, Object?>{'column': 80, 'color': '#222222'},
                ],
              ),
            ),
          ),
        );
      },
    );

    test(
      'extraOptions["rulers"] overrides typed field via effectiveRulerOptions',
      () {
        final MonacoEditorOptions options = MonacoEditorOptions(
          rulers: const <int>[100],
          extraOptions: <String, Object?>{
            'rulers': <Object?>[
              <String, Object?>{'column': 30, 'color': '#123456'},
            ],
          },
        );
        // Typed field still reports the typed constructor input; consumers and
        // optionValue('rulers') use effectiveRulerOptions (upstream validate).
        expect(options.rulers, <int>[100]);
        expect(options.effectiveRulerOptions, const <MonacoRulerOption>[
          MonacoRulerOption(column: 30, color: '#123456'),
        ]);
        expect(options.optionValue('rulers'), <Map<String, Object?>>[
          <String, Object?>{'column': 30, 'color': '#123456'},
        ]);
      },
    );

    test(
      'backwards compatible: List<int> field type and typed variables work',
      () {
        final List<int> columns = MonacoEditorOptions(rulers: <int>[90, 10])
            .rulers;
        expect(columns, <int>[10, 90]);
        final List<MonacoRulerOption> typed = MonacoEditorOptions(
          rulers: const <MonacoRulerOption>[
            MonacoRulerOption(column: 100, color: '#ff00ff'),
          ],
        ).rulerOptions;
        expect(typed.single.color, '#ff00ff');
      },
    );
  });
}
