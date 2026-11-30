// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/color_picker/browser/defaultDocumentColorProvider.ts
// @bfbf12b
// Translated 1:1. `IColorInformation`/`IColorPresentation`/`ITextModel` are
// erased interfaces (common/languages.ts + model.ts); carried by local value
// classes. `Color.Format.CSS` -> the ported `ColorFormatCSS` carrier.
// ---------------------------------------------------------------------------

import '../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../base/common/color.dart' show Color, ColorFormatCSS, RGBA;
import '../../../../base/common/lifecycle.dart' show Disposable;
import '../../../common/core/range.dart' show Range;

/// 1:1: `interface IColor` carrier.
class ColorInfo {
  ColorInfo(this.red, this.green, this.blue, this.alpha);
  final num red;
  final num green;
  final num blue;
  final num alpha;
}

/// 1:1: `interface IColorInformation` carrier.
class ColorInformation {
  ColorInformation(this.range, this.color);
  final Range range;
  final ColorInfo color;
}

/// 1:1: `interface IColorPresentation` carrier.
class ColorPresentation {
  ColorPresentation(this.label, this.textEdit);
  final String label;
  final ColorTextEdit textEdit;
}

/// 1:1: `interface ISingleEditOperation` carrier (textEdit).
class ColorTextEdit {
  ColorTextEdit(this.range, this.text);
  final Range range;
  final String text;
}

/// Minimal `IEditorWorkerService` surface used here.
abstract class EditorWorkerServiceForColors {
  Future<List<ColorInformation>?> computeDefaultDocumentColors(Object uri);
}

/// 1:1: `export class DefaultDocumentColorProvider`
class DefaultDocumentColorProvider {
  DefaultDocumentColorProvider(this._editorWorkerService);

  final EditorWorkerServiceForColors _editorWorkerService;

  /// 1:1: `provideDocumentColors(model, _token)`
  Future<List<ColorInformation>?> provideDocumentColors(
      Object model, CancellationToken token) {
    return _editorWorkerService.computeDefaultDocumentColors(
        (model as dynamic).uri as Object);
  }

  /// 1:1: `provideColorPresentations(_model, colorInfo, _token)`
  List<ColorPresentation> provideColorPresentations(Object? model,
      ColorInformation colorInfo, CancellationToken token) {
    final Range range = colorInfo.range;
    final ColorInfo colorFromInfo = colorInfo.color;
    final Color color = Color(RGBA(
      (255 * colorFromInfo.red).round(),
      (255 * colorFromInfo.green).round(),
      (255 * colorFromInfo.blue).round(),
      colorFromInfo.alpha as num,
    ));

    final String rgb = ColorFormatCSS.formatRGB(color);
    final String hsl = ColorFormatCSS.formatHSL(color);
    final String hex = ColorFormatCSS.formatHexA(color, true);

    final List<ColorPresentation> colorPresentations = <ColorPresentation>[];
    colorPresentations.add(ColorPresentation(
        rgb, ColorTextEdit(range, rgb)));
    colorPresentations.add(ColorPresentation(
        hsl, ColorTextEdit(range, hsl)));
    colorPresentations.add(ColorPresentation(
        hex, ColorTextEdit(range, hex)));
    return colorPresentations;
  }
}

/// 1:1: `export class DefaultDocumentColorProviderFeature extends Disposable`
class DefaultDocumentColorProviderFeature extends Disposable {
  DefaultDocumentColorProviderFeature(
      Object languageFeaturesService, EditorWorkerServiceForColors editorWorkerService) {
    // 1:1: `_languageFeaturesService.colorProvider.register('*', new DefaultDocumentColorProvider(...))`
    (languageFeaturesService as dynamic).colorProvider.register(
        '*', DefaultDocumentColorProvider(editorWorkerService));
  }
}
