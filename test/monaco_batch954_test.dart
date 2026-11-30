// batch954 — replay of tool/ts2dart/_batch954_truth.json, recorded from the
// real `suggestController.ts` (`LineSuffix.delta`, `PriorityRegistry`,
// `getOverwriteInfo`, the telemetry firstIndex logic, `_alertCompletionItem`).
//
// The Dart side drives the **real port** and compares every value.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import 'package:semi_design_flutter/src/monaco/base/common/uri.dart'
    show URI;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show IPosition, Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/contrib/suggest/browser/suggest_controller.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch954_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _Model implements ITextModelForLineSuffix {
  _Model({required this.disposed});

  final bool disposed;

  @override
  int getLineMaxColumn(int lineNumber) => 20;
  @override
  // Mirrors the harness: only column 3 maps to 100, everything else 104.
  int getOffsetAt(IPosition position) => position.column == 3 ? 100 : 104;
  @override
  IPosition getPositionAt(int offset) => Position(5, offset - 100 + 1);
  @override
  bool isDisposed() => disposed;
  @override
  void changeDecorations(void Function(Object accessor) callback) =>
      callback(_Accessor());
  @override
  Range? getDecorationRange(String id) => Range(5, 6, 5, 7);
}

class _Accessor {
  String? marker;
  String addDecoration(Range range, Map<String, Object?> options) => 'm1';
  void removeDecoration(String id) {}
}

class _Item implements ISuggestItemForOverwrite {
  @override
  IPosition get position => Position(1, 5);
  @override
  IPosition get editStart => Position(1, 2);
  @override
  IPosition get editInsertEnd => Position(1, 7);
  @override
  IPosition get editReplaceEnd => Position(1, 9);
}

class _Selector {
  _Selector(this.priority);

  final int priority;
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch954 suggestController (truth replay)', () {
    test('LineSuffix.delta matches truth', () {
      for (final Object? raw in truth['lineSuffixDelta']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final bool disabled = c['disabled']! as bool;
        final bool sameLine = c['sameLine']! as bool;
        final LineSuffix sut = LineSuffix.forReplay(
          _Model(disposed: disabled),
          Position(5, 3),
          c['hasMarker'] == true ? 'm1' : null,
        );
        final int actual =
            sut.delta(Position(sameLine ? 5 : 6, 4));
        expect(actual, c['result'],
            reason: 'disabled=$disabled sameLine=$sameLine '
                'marker=${c['hasMarker']}');
        sut.dispose();
      }
    });

    test('PriorityRegistry keeps items ordered by priority desc', () {
      for (final Object? raw in truth['priorityRegistry']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final List<int> priorities =
            (c['input']! as List<Object?>).cast<int>();

        final PriorityRegistry<_Selector> registry =
            PriorityRegistry<_Selector>((_Selector s) => s.priority);
        for (final int p in priorities) {
          registry.register(_Selector(p));
        }
        expect(
          registry.itemsOrderedByPriorityDesc
              .map((_Selector s) => s.priority)
              .toList(),
          (c['order']! as List<Object?>).cast<int>(),
          reason: 'input=$priorities',
        );
      }
    });

    test('duplicate registration throws', () {
      final PriorityRegistry<_Selector> registry =
          PriorityRegistry<_Selector>((_Selector s) => s.priority);
      final _Selector a = _Selector(1);
      registry.register(a);
      expect(() => registry.register(a), throwsStateError);
    });

    test('registry dispose removes the item', () {
      final PriorityRegistry<_Selector> registry =
          PriorityRegistry<_Selector>((_Selector s) => s.priority);
      final _Selector a = _Selector(5);
      final _Selector b = _Selector(1);
      registry.register(a);
      final dynamic sub = registry.register(b);
      expect(registry.itemsOrderedByPriorityDesc.length, 2);
      (sub as dynamic).dispose();
      expect(registry.itemsOrderedByPriorityDesc, <_Selector>[a]);
    });

    test('getOverwriteInfo math matches truth', () {
      for (final Object? raw in truth['overwriteInfo']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final ({int overwriteBefore, int overwriteAfter}) actual =
            computeOverwriteInfo(
          item: _Item(),
          toggleMode: c['toggleMode']! as bool,
          insertModeReplace: c['insertMode'] == 'replace',
          editorColumn: c['editorColumn']! as int,
          suffixDelta: c['suffixDelta']! as int,
        );
        expect(
          <String, Object?>{
            'overwriteBefore': actual.overwriteBefore,
            'overwriteAfter': actual.overwriteAfter,
          },
          <String, Object?>{
            'overwriteBefore': c['overwriteBefore'],
            'overwriteAfter': c['overwriteAfter'],
          },
          reason: 'insertMode=${c['insertMode']} toggle=${c['toggleMode']} '
              'col=${c['editorColumn']} suffix=${c['suffixDelta']}',
        );
      }
    });

    test('telemetry firstIndex matches truth', () {
      for (final Object? raw in truth['firstIndex']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final List<String> labels =
            (c['labels']! as List<Object?>).cast<String>();
        expect(computeFirstIndex(labels, c['accepted']! as String),
            c['result'],
            reason: 'accepted=${c['accepted']} len=${labels.length}');
      }
    });

    test('additional-edits alert message matches truth', () {
      for (final Object? raw in truth['alert']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final int n = c['n']! as int;
        expect(additionalEditsAlertMessage('x', n), c['message'],
            reason: 'n=$n');
      }
    });

    test('SuggestController delegates to the widget host', () async {
      final _Widget widget = _Widget();
      suggestWidgetFactory = (Object editor) => widget;
      final _Editor editor = _Editor();
      final SuggestController sut = SuggestController(editor);

      sut.focusSuggestion();
      expect(widget.calls, contains('show'));

      await sut.toggleSuggestionDetails();
      expect(widget.calls, contains('toggleDetails'));

      final List<Object?> inserted = <Object?>[];
      sut.insertSuggestionHook = (Object item, int flags) {
        inserted.add(<String, Object?>{'item': item, 'flags': flags});
      };
      widget.selected = 'item-a';
      sut.acceptSelectedSuggestion(true, false);
      expect(inserted.length, 1);
      final Map<String, Object?> record =
          inserted.single! as Map<String, Object?>;
      expect(record['item'], 'item-a');
      expect(record['flags'],
          InsertFlags.None | InsertFlags.KeepAlternativeSuggestions);

      expect(SuggestController.ID, 'editor.contrib.suggestController');
      expect(InsertFlags.AlternativeOverwriteConfig, 8);
      expect(InsertFlags.NoBeforeUndoStop, 1);
      expect(InsertFlags.NoAfterUndoStop, 2);
      sut.dispose();
    });

    test('accepted-suggestion telemetry payload shape', () {
      final Map<String, Object?> payload = buildAcceptedSuggestionTelemetry(
        extensionId: '',
        providerId: '',
        kind: 3,
        uri: URI.parse('file:///a/b/c.dart'),
        languageId: 'dart',
        providerResolves: false,
        itemResolved: true,
        resolveDuration: 5,
        commandDuration: 6,
        additionalEditsAsync: 7,
        index: 1,
        firstIndex: -1,
      );
      expect(payload['extensionId'], 'unknown');
      expect(payload['providerId'], 'unknown');
      expect(payload['kind'], 3);
      expect(payload['languageId'], 'dart');
      expect(payload['resolveInfo'], -1); // provider does not resolve
      expect(payload['resolveDuration'], 5);
      expect(payload['commandDuration'], 6);
      expect(payload['additionalEditsAsync'], 7);
      expect(payload['index'], 1);
      expect(payload['firstIndex'], -1);
      expect(payload['fileExtension'], '.dart');
      expect(payload['basenameHash'], isA<String>());

      final Map<String, Object?> resolved = buildAcceptedSuggestionTelemetry(
        extensionId: 'ext',
        providerId: 'prov',
        kind: 1,
        uri: URI.parse('file:///a/b/c.ts'),
        languageId: 'typescript',
        providerResolves: true,
        itemResolved: false,
        resolveDuration: 0,
        commandDuration: 0,
        additionalEditsAsync: 0,
        index: 0,
        firstIndex: 0,
      );
      expect(resolved['resolveInfo'], 0);
    });
  });
}

class _Widget implements SuggestWidgetLike {
  final List<String> calls = <String>[];
  Object? selected;

  @override
  bool get isFocused => false;
  @override
  bool get isDetailsVisible => false;
  @override
  Future<void> toggleDetails() async => calls.add('toggleDetails');
  @override
  Object? get selectedItem => selected;
  @override
  Object? get value => null;
  @override
  Future<void> show() async => calls.add('show');
}

class _Editor {
  bool hasModel() => true;
  Object getOption(int id) => <String, Object?>{'insertMode': 'insert'};
  IPosition getPosition() => Position(1, 4);
}
