import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

void main() {
  testWidgets('two axes overflow independently', (tester) async {
    await tester.pumpWidget(
      SemiApp(
        builder: (_, _) => Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(
              width: 200,
              height: 200,
              child: SemiScrollArea(
                thumbVisibility: true,
                child: Column(
                  children: [
                    SizedBox(
                      height: 100,
                      child: ListView.builder(
                        key: const ValueKey('h'),
                        scrollDirection: Axis.horizontal,
                        itemExtent: 40,
                        itemCount: 10,
                        itemBuilder: (_, i) => Text('h$i'),
                      ),
                    ),
                    SizedBox(
                      height: 100,
                      child: ListView.builder(
                        key: const ValueKey('v'),
                        itemExtent: 40,
                        itemCount: 10,
                        itemBuilder: (_, i) => Text('v$i'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // ignore: avoid_print
    print('h=${tester.getSize(find.byKey(const ValueKey('h')))} v=${tester.getSize(find.byKey(const ValueKey('v')))}');
    expect(tester.getSize(find.byKey(const ValueKey('h'))), const Size(192, 100));
    expect(tester.getSize(find.byKey(const ValueKey('v'))), const Size(192, 92));
  });
}
