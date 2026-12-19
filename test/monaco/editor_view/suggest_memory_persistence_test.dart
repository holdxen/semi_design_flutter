// `editor.suggest.shareSuggestSelections` (`suggestMemory.ts:293-312`):
// upstream `SuggestMemoryService` persists the strategy JSON under
// `StorageScope.PROFILE` when sharing is on and `StorageScope.WORKSPACE`
// otherwise, swapping and reloading the strategy when `editor.suggestSelection`
// changes. The port keeps the memory in widgets, so the host supplies storage
// (`SemiCodeEditor.onSuggestMemorySave/Load`) and the codec
// (`suggest_memory_codec.dart`) carries the records.
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/suggest_memory_codec.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, height: 240, child: child),
    ),
  ),
);

void main() {
  group('codec', () {
    test('round-trips every record field', () {
      final Map<String, ({int touch, CompletionItemKind kind, String insertText})>
          memory = <String, ({int touch, CompletionItemKind kind, String insertText})>{
            'typescript/React': (
              touch: 7,
              kind: CompletionItemKind.snippet,
              insertText: 'React',
            ),
          };
      final Map<String, ({int touch, CompletionItemKind kind, String insertText})>
          restored = <String, ({int touch, CompletionItemKind kind, String insertText})>{}
            ..addEntries(
              (jsonDecode(encodeSuggestMemory(memory)) as List<dynamic>)
                  .map((dynamic e) => Map<String, dynamic>.from(e as Map))
                  .map(
                    (Map<String, dynamic> e) =>
                        MapEntry(e['key'] as String, decodeSuggestMemoryEntry(e)),
                  ),
            );
      expect(
        restored['typescript/React'],
        memory['typescript/React'],
      );
    });

    test('an out-of-range kind falls back instead of throwing', () {
      final Map<String, dynamic> broken = <String, dynamic>{
        'key': 'x/y',
        'touch': 1,
        'kind': 9999,
        'insertText': 'y',
      };
      expect(decodeSuggestMemoryEntry(broken).kind, isNotNull);
    });
  });

  testWidgets('dispose saves under the workspace scope by default', (
    WidgetTester tester,
  ) async {
    final List<String> saved = <String>[];
    final MonacoEditorController controller = MonacoEditorController(text: 'a');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(
        controller: controller,
        onSuggestMemorySave: (String mode, String json) {
          saved.add(mode);
        },
      )),
    );
    await tester.pump();
    await tester.pumpWidget(_host(const SizedBox.shrink()));
    await tester.pump();
    expect(saved, hasLength(1));
    expect(saved.single, startsWith('workspace:'));
  });

  testWidgets('shareSuggestSelections moves the memory to the profile scope', (
    WidgetTester tester,
  ) async {
    final List<String> saved = <String>[];
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a',
      options: MonacoEditorOptions(
        suggest: const MonacoSuggestOptions(shareSuggestSelections: true),
      ),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(
        controller: controller,
        onSuggestMemorySave: (String mode, String json) {
          saved.add(mode);
        },
      )),
    );
    await tester.pump();
    await tester.pumpWidget(_host(const SizedBox.shrink()));
    await tester.pump();
    expect(saved.single, startsWith('profile:'));
  });
}
