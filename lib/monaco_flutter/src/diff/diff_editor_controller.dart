import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../controller/monaco_editor_controller.dart';
import '../controller/monaco_editor_options.dart';
import '../render/decorations.dart';
import 'diff_model.dart';

/// Owns the original + modified editors of a diff view and keeps their added /
/// removed line decorations in sync with the computed [DiffModel].
class DiffEditorController extends ChangeNotifier {
  DiffEditorController({required String original, required String modified})
      : originalController = MonacoEditorController(
          text: '',
          options: const MonacoEditorOptions(readOnly: true),
        ),
        modifiedController = MonacoEditorController(text: '') {
    _apply(original, modified);
  }

  final MonacoEditorController originalController;
  final MonacoEditorController modifiedController;

  late DiffModel _model;
  late String _original;
  late String _modified;

  DiffModel get model => _model;
  String get original => _original;
  String get modified => _modified;

  void setOriginal(String text) {
    if (text == _original) return;
    _apply(text, _modified);
  }

  void setModified(String text) {
    if (text == _modified) return;
    _apply(_original, text);
  }

  void _apply(String original, String modified) {
    _original = original;
    _modified = modified;
    _model = DiffModel.compute(original, modified);

    originalController.setText(original);
    modifiedController.setText(modified);

    final List<MonacoDecoration> origDecor = <MonacoDecoration>[];
    for (int i = 0; i < _model.originalLines.length; i++) {
      if (_model.originalLines[i].type == DiffLineType.delete) {
        origDecor.add(MonacoDecoration(
          startLine: i + 1,
          endLine: i + 1,
          wholeLineBackground: const Color(0x22FF0000),
        ));
      }
    }
    originalController.setDecorations(origDecor);

    final List<MonacoDecoration> modDecor = <MonacoDecoration>[];
    for (int i = 0; i < _model.modifiedLines.length; i++) {
      if (_model.modifiedLines[i].type == DiffLineType.insert) {
        modDecor.add(MonacoDecoration(
          startLine: i + 1,
          endLine: i + 1,
          wholeLineBackground: const Color(0x2200AA00),
        ));
      }
    }
    modifiedController.setDecorations(modDecor);

    notifyListeners();
  }

  @override
  void dispose() {
    originalController.dispose();
    modifiedController.dispose();
    super.dispose();
  }
}
