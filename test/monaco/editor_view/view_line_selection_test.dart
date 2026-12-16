import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/selection_geometry.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

EditorLayerGeometry _geometry(int viewLineCount) => EditorLayerGeometry(
  viewport: const Size(400, 200),
  scrollTop: 0,
  scrollLeft: 0,
  lineHeight: 20,
  charWidth: 8,
  contentLeft: 0,
  paddingTop: 0,
  firstVisibleLine: 1,
  lastVisibleLine: viewLineCount,
);

void main() {
  test('selection pieces follow wrapped view lines', () {
    final Document document = Document.create('abcdefgh');
    final TextModel model = TextModel.wrap(document);
    final ViewModel viewModel = ViewModel(model)..setWrapColumn(4);
    addTearDown(() {
      viewModel.dispose();
      model.dispose();
    });
    expect(viewModel.viewLineCount, 2);

    final List<SelectionPiece> pieces = selectionPieces(
      geometry: _geometry(2),
      document: document,
      viewModel: viewModel,
      selection: Range(1, 2, 1, 7),
    );
    expect(pieces, hasLength(2));
    expect(pieces[0].lineNumber, 1);
    expect(pieces[0].rect.left, 8); // column 2
    expect(pieces[0].rect.right, 32); // end of the first wrapped row
    expect(pieces[1].lineNumber, 2);
    expect(pieces[1].rect.left, 0);
    expect(pieces[1].rect.right, 16); // two characters on the second row
  });

  test('selection pieces skip folded model lines and use view rows', () {
    final Document document = Document.create('head\na\nb\nc\ntail');
    final TextModel model = TextModel.wrap(document);
    final ViewModel viewModel = ViewModel(model)
      ..setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 1, endLine: 4),
      ]);
    addTearDown(() {
      viewModel.dispose();
      model.dispose();
    });
    expect(viewModel.viewLineCount, 2);

    final List<SelectionPiece> pieces = selectionPieces(
      geometry: _geometry(2),
      document: document,
      viewModel: viewModel,
      selection: Range(1, 2, 5, 2),
    );
    expect(pieces, hasLength(2));
    expect(pieces[0].lineNumber, 1);
    expect(pieces[0].rect.left, 8);
    expect(pieces[0].rect.right, 40); // "head" + newline width
    expect(pieces[1].lineNumber, 2);
    expect(pieces[1].rect.left, 0);
    expect(pieces[1].rect.right, 8);
  });
}
