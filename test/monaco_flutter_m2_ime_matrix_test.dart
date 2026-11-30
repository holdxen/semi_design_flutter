import 'package:flutter/services.dart'
    show TextEditingValue, TextRange, TextSelection;
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

/// Logic-level IME matrix: replays representative zh / ja / ko composition
/// sequences through [MonacoTextInputBridge] and asserts the committed text and
/// that each preedit+commit collapses into a single undo step.
///
/// This does not replace real-device IME testing, but it locks down our
/// composition state machine against regressions.
void main() {
  TextEditingValue composing(String text) => TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
        composing: TextRange(start: 0, end: text.length),
      );

  TextEditingValue committed(String text) => TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
        composing: TextRange.empty,
      );

  void replay(List<TextEditingValue> values) {
    final MonacoEditorController c = MonacoEditorController(text: '');
    final MonacoTextInputBridge b = MonacoTextInputBridge(controller: c);
    for (final TextEditingValue v in values) {
      b.updateEditingValue(v);
    }

    final String finalText = values.last.text;
    expect(c.text, finalText);
    expect(b.isComposing, isFalse, reason: 'composition should be committed');

    // The entire preedit + commit must undo in one step.
    c.undo();
    expect(c.text, '', reason: 'single undo removes the whole composition');
    c.dispose();
  }

  group('IME composition matrix', () {
    test('Chinese pinyin: nihao -> 你好', () {
      replay(<TextEditingValue>[
        composing('n'),
        composing('ni'),
        composing('nih'),
        composing('niha'),
        composing('nihao'),
        committed('你好'),
      ]);
    });

    test('Chinese single char: zhong -> 中', () {
      replay(<TextEditingValue>[
        composing('zh'),
        composing('zho'),
        composing('zhon'),
        composing('zhong'),
        committed('中'),
      ]);
    });

    test('Japanese romaji/kana: ka -> か', () {
      replay(<TextEditingValue>[
        composing('k'),
        composing('ka'),
        committed('か'),
      ]);
    });

    test('Korean jamo: 한', () {
      replay(<TextEditingValue>[
        composing('ㅎ'),
        composing('하'),
        composing('한'),
        committed('한'),
      ]);
    });

    test('composition followed by normal typing is separate undo steps', () {
      final MonacoEditorController c = MonacoEditorController(text: '');
      final MonacoTextInputBridge b = MonacoTextInputBridge(controller: c);

      b.updateEditingValue(composing('ni'));
      b.updateEditingValue(committed('你')); // commit (undo step #1)
      b.updateEditingValue(committed('你a')); // normal char (undo step #2)

      expect(c.text, '你a');
      c.undo();
      expect(c.text, '你');
      c.undo();
      expect(c.text, '');
      c.dispose();
    });
  });
}
