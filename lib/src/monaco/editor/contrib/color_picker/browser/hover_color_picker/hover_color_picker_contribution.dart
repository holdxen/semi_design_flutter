// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/color_picker/browser/hover_color_picker/hoverColorPickerContribution.ts
// (54 lines). Translated 1:1. Do not refactor.
//
// Adaptations: editor / hover controller are opaque carriers;
// `isOnColorDecorator` is an injectable seam (hoverColorPicker.ts pending).
// ---------------------------------------------------------------------------

import '../../../../../base/common/lifecycle.dart' show Disposable;
import '../../../../common/config/editor_options.dart' show EditorOption;
import '../../../../common/core/range.dart' show Range;

/// 1:1: `HoverStartMode` subset.
class HoverStartMode {
  const HoverStartMode._();
  static const int Immediate = 1;
}

/// 1:1: `HoverStartSource` subset.
class HoverStartSource {
  const HoverStartSource._();
  static const int Click = 2;
}

/// 1:1: `isOnColorDecorator(mouseEvent)` seam.
bool Function(Object mouseEvent) isOnColorDecoratorForContribution =
    (Object mouseEvent) => false;

/// 1:1: `HoverColorPickerContribution`.
class HoverColorPickerContribution extends Disposable {
  HoverColorPickerContribution(this._editor) {
    register((_editor as dynamic).onMouseDown((Object e) => onMouseDown(e)));
  }

  static const String ID = 'editor.contrib.colorContribution';
  static const int RECOMPUTE_TIME = 1000; // ms

  final Object _editor;

  void onMouseDown(Object mouseEvent) {
    final Object colorDecoratorsActivatedOn =
        (_editor as dynamic).getOption(EditorOption.colorDecoratorsActivatedOn)
            as Object;
    if (colorDecoratorsActivatedOn != 'click' &&
        colorDecoratorsActivatedOn != 'clickAndHover') {
      return;
    }
    if (!isOnColorDecoratorForContribution(mouseEvent)) {
      return;
    }
    final Object? hoverController =
        (_editor as dynamic).getContribution('contentHover') as Object?;
    if (hoverController == null) {
      return;
    }
    if ((hoverController as dynamic).isColorPickerVisible == true) {
      return;
    }
    final Object? targetRange = (mouseEvent as dynamic).target.range;
    if (targetRange == null) {
      return;
    }
    final dynamic t = targetRange;
    final Range range = Range(
      t.startLineNumber as int,
      (t.startColumn as int) + 1,
      t.endLineNumber as int,
      (t.endColumn as int) + 1,
    );
    (hoverController as dynamic).showContentHover(
      range,
      HoverStartMode.Immediate,
      HoverStartSource.Click,
      false,
    );
  }
}
