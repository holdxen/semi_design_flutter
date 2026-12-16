// M0 IME feasibility spike.
//
// This is not the editor input bridge; it is the smallest TextInputClient that
// can prove the approach: focus opens a connection, the platform's
// TextEditingValue arrives (including a composing range), and closing the
// connection is safe. The real bridge (M2) will diff this value against the
// document and route commits through the command layer.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _ImeSpike extends StatefulWidget {
  const _ImeSpike({super.key, required this.onValue});

  final ValueChanged<TextEditingValue> onValue;

  @override
  State<_ImeSpike> createState() => _ImeSpikeState();
}

class _ImeSpikeState extends State<_ImeSpike> with TextInputClient {
  final FocusNode focusNode = FocusNode();
  TextInputConnection? connection;
  TextEditingValue value = TextEditingValue.empty;

  @override
  void initState() {
    super.initState();
    focusNode.addListener(_handleFocus);
  }

  void _handleFocus() {
    if (focusNode.hasFocus) {
      connection ??= TextInput.attach(
        this,
        const TextInputConfiguration(
          inputType: TextInputType.multiline,
          autocorrect: false,
          enableSuggestions: false,
          smartDashesType: SmartDashesType.disabled,
          smartQuotesType: SmartQuotesType.disabled,
        ),
      )
        ..setEditingState(value)
        ..show();
    } else {
      connection?.close();
      connection = null;
    }
  }

  @override
  void dispose() {
    focusNode.removeListener(_handleFocus);
    connection?.close();
    connection = null;
    focusNode.dispose();
    super.dispose();
  }

  @override
  TextEditingValue? get currentTextEditingValue => value;

  @override
  AutofillScope? get currentAutofillScope => null;

  @override
  void updateEditingValue(TextEditingValue newValue) {
    setState(() {
      value = newValue;
    });
    widget.onValue(newValue);
  }

  @override
  void performAction(TextInputAction action) {}

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}

  @override
  void showAutocorrectionPromptRect(int start, int end) {}

  @override
  void connectionClosed() {
    connection = null;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: focusNode,
      child: Text(value.text.isEmpty ? '<empty>' : value.text),
    );
  }
}

void main() {
  testWidgets('TextInputClient receives composing updates and commits', (
    WidgetTester tester,
  ) async {
    final List<TextEditingValue> updates = <TextEditingValue>[];
    final GlobalKey<_ImeSpikeState> key = GlobalKey<_ImeSpikeState>();

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: _ImeSpike(key: key, onValue: updates.add),
      ),
    );

    key.currentState!.focusNode.requestFocus();
    await tester.pump();
    expect(key.currentState!.connection, isNotNull);

    const TextEditingValue composing = TextEditingValue(
      text: 'ni',
      selection: TextSelection.collapsed(offset: 2),
      composing: TextRange(start: 0, end: 2),
    );
    tester.testTextInput.updateEditingValue(composing);
    await tester.pump();
    expect(updates, hasLength(1));
    expect(updates.last.composing, const TextRange(start: 0, end: 2));
    expect(find.text('ni'), findsOneWidget);

    const TextEditingValue committed = TextEditingValue(
      text: '你',
      selection: TextSelection.collapsed(offset: 1),
      composing: TextRange.empty,
    );
    tester.testTextInput.updateEditingValue(committed);
    await tester.pump();
    expect(updates, hasLength(2));
    expect(updates.last.composing, TextRange.empty);
    expect(updates.last.text, '你');
    expect(find.text('你'), findsOneWidget);

    key.currentState!.focusNode.unfocus();
    await tester.pump();
    expect(key.currentState!.connection, isNull);
  });
}
