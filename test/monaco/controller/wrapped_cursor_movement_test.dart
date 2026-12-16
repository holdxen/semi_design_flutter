import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

void main() {
  test('Up/Down moves by view line and remembers the visual column', () {
    final Document document = Document.create('abcdefgh');
    final TextModel model = TextModel.wrap(document);
    final ViewModel viewModel = ViewModel(model)..setWrapColumn(4);
    final MonacoEditorController controller = MonacoEditorController(
      model: document,
    );
    controller.attachViewModel(viewModel);
    addTearDown(() {
      controller.dispose();
      viewModel.dispose();
      model.dispose();
    });
    expect(viewModel.viewLineCount, 2);

    // Model column 7 is view line 2, column 3.
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 7)),
    ]);
    controller.executeCommand('cursorUp');
    expect(controller.primarySelection.positionLineNumber, 1);
    expect(controller.primarySelection.positionColumn, 3);

    controller.executeCommand('cursorDown');
    expect(controller.primarySelection.positionLineNumber, 1);
    expect(controller.primarySelection.positionColumn, 7);
  });

  test('Home uses the current wrapped view row', () {
    final Document document = Document.create('abcdefgh');
    final TextModel model = TextModel.wrap(document);
    final ViewModel viewModel = ViewModel(model)..setWrapColumn(4);
    final MonacoEditorController controller = MonacoEditorController(
      model: document,
    );
    controller.attachViewModel(viewModel);
    addTearDown(() {
      controller.dispose();
      viewModel.dispose();
      model.dispose();
    });

    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 7)),
    ]);
    controller.executeCommand('cursorHome');
    expect(controller.primarySelection.positionColumn, 5);
  });

  test('vertical movement skips collapsed model lines', () {
    final Document document = Document.create('one\ntwo\nthree\nfour\nfive');
    final TextModel model = TextModel.wrap(document);
    final ViewModel viewModel = ViewModel(model)
      ..setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 1, endLine: 4),
      ]);
    final MonacoEditorController controller = MonacoEditorController(
      model: document,
    );
    controller.attachViewModel(viewModel);
    addTearDown(() {
      controller.dispose();
      viewModel.dispose();
      model.dispose();
    });

    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(5, 1)),
    ]);
    controller.executeCommand('cursorUp');
    expect(controller.primarySelection.positionLineNumber, 1);
  });
}
