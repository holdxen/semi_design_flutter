// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/tokens/
// tokenizationFontDecorationsProvider.ts (160 lines). Translated 1:1.
//
// Adaptations: ITextModel / TokenizationTextModelPart / IModelDecoration are
// erased interfaces represented by file-local carriers; IFontTokenOption is
// carried as a structural Map, matching textModelEvents.dart convention.
// ---------------------------------------------------------------------------

import '../../../../base/common/event.dart' show Emitter, Event;
import '../../../../base/common/lifecycle.dart' show Disposable;
import '../../languages/supports/tokenization.dart'
    show classNameForFontTokenDecorations;
import '../../core/position.dart' show Position;
import '../../core/ranges/offset_range.dart' show OffsetRange;
import '../../core/range.dart' show Range;
import '../decoration_provider.dart'
    show
        LineFontChangingDecoration,
        LineHeightChangingDecoration;
import '../mirror_text_model.dart' show IModelContentChange;
import '../text_model_string_edit.dart' show offsetEditFromContentChanges;
import './annotations.dart'
    show
        AnnotatedString,
        AnnotationsUpdate,
        IAnnotatedString,
        IAnnotation,
        IAnnotationUpdate;

/// 1:1: erased `IFontTokenOption` (structural Map).
typedef FontTokenOption = Map<String, dynamic>;

/// 1:1: erased `IModelContentChangedEvent` subset.
class ModelContentChangedEventForProvider {
  ModelContentChangedEventForProvider(this.changes);
  final List<IModelContentChange> changes;
}

/// 1:1: `IFontTokenAnnotation`.
class FontTokenAnnotation {
  FontTokenAnnotation(this.decorationId, this.fontToken);
  final String decorationId;
  final FontTokenOption fontToken;
}

/// 1:1: erased `IModelFontTokensChangedEvent` / `FontTokensUpdate`.
class FontTokensChangeForProvider {
  FontTokensChangeForProvider(this.annotations);
  final List<IAnnotationUpdate<FontTokenOption>> annotations;
}

class FontTokensChangedEventForProvider {
  FontTokensChangedEventForProvider(this.changes);
  final FontTokensChangeForProvider changes;
}

/// 1:1: erased `TokenizationTextModelPart` subset.
abstract class TokenizationTextModelPartForProvider {
  Event<FontTokensChangedEventForProvider> get onDidChangeFontTokens;
}

/// 1:1: erased `ITextModel` subset.
abstract class TextModelForProvider {
  Position getPositionAt(int offset);
  int getOffsetAt(Position position);
  int getLineMaxColumn(int lineNumber);
  int getLineCount();
}

/// 1:1: erased `IModelDecoration` subset.
class FontTokenDecoration {
  FontTokenDecoration(this.id, this.options, this.ownerId, this.range);
  final String id;
  final Map<String, Object?> options;
  final int ownerId;
  final Range range;
}

/// 1:1: `export class TokenizationFontDecorationProvider`.
class TokenizationFontDecorationProvider extends Disposable {
  TokenizationFontDecorationProvider(
      this.textModel, this.tokenizationTextModelPart)
      : super() {
    register(
      tokenizationTextModelPart.onDidChangeFontTokens((fontChanges) {
        final Set<int> linesChanged = <int>{};
        final List<IAnnotationUpdate<FontTokenAnnotation>> fontTokenAnnotations =
            <IAnnotationUpdate<FontTokenAnnotation>>[];

        final Set<LineHeightChangingDecoration> affectedLineHeights =
            <LineHeightChangingDecoration>{};
        final Set<LineFontChangingDecoration> affectedLineFonts =
            <LineFontChangingDecoration>{};

        for (final IAnnotationUpdate<FontTokenOption> annotation
            in fontChanges.changes.annotations) {
          final Position startPosition =
              textModel.getPositionAt(annotation.range.start);
          final int lineNumber = startPosition.lineNumber;

          late final IAnnotationUpdate<FontTokenAnnotation> fontTokenAnnotation;
          if (annotation.annotation == null) {
            fontTokenAnnotation = IAnnotationUpdate<FontTokenAnnotation>(
                annotation.range, null);
          } else {
            final String decorationId =
                'tokenization-font-decoration-${TokenizationFontDecorationProvider.DECORATION_COUNT}';
            final FontTokenAnnotation fontTokenDecoration = FontTokenAnnotation(
                decorationId, annotation.annotation!);
            fontTokenAnnotation = IAnnotationUpdate<FontTokenAnnotation>(
                annotation.range, fontTokenDecoration);
            TokenizationFontDecorationProvider.DECORATION_COUNT++;

            final num? lhm = annotation.annotation!['lineHeightMultiplier'];
            if (lhm != null && lhm != 0) {
              affectedLineHeights.add(LineHeightChangingDecoration(
                  0, decorationId, lineNumber, lhm));
            }
            affectedLineFonts
                .add(LineFontChangingDecoration(0, decorationId, lineNumber));
          }
          fontTokenAnnotations.add(fontTokenAnnotation);

          if (!linesChanged.contains(lineNumber)) {
            final int lineNumberStartOffset =
                textModel.getOffsetAt(Position(lineNumber, 1));
            final int lineNumberEndOffset = textModel.getOffsetAt(
                Position(lineNumber, textModel.getLineMaxColumn(lineNumber)));
            final OffsetRange lineOffsetRange =
                OffsetRange(lineNumberStartOffset, lineNumberEndOffset);
            final List<IAnnotation<FontTokenAnnotation>> lineAnnotations =
                _fontAnnotatedString.getAnnotationsIntersecting(lineOffsetRange);
            for (final IAnnotation<FontTokenAnnotation> annotation
                in lineAnnotations) {
              final String decorationId = annotation.annotation.decorationId;
              affectedLineHeights.add(LineHeightChangingDecoration(
                  0, decorationId, lineNumber, null));
              affectedLineFonts
                  .add(LineFontChangingDecoration(0, decorationId, lineNumber));
            }
            linesChanged.add(lineNumber);
          }
        }
        _fontAnnotatedString.setAnnotations(
            AnnotationsUpdate.create(fontTokenAnnotations));
        _onDidChangeLineHeight.fire(affectedLineHeights);
        _onDidChangeFont.fire(affectedLineFonts);
      }),
    );
  }

  /// 1:1: `private static DECORATION_COUNT = 0`.
  static int DECORATION_COUNT = 0;

  final TextModelForProvider textModel;
  final TokenizationTextModelPartForProvider tokenizationTextModelPart;

  final Emitter<Set<LineHeightChangingDecoration>> _onDidChangeLineHeight =
      Emitter<Set<LineHeightChangingDecoration>>();
  Event<Set<LineHeightChangingDecoration>> get onDidChangeLineHeight =>
      _onDidChangeLineHeight.event;

  final Emitter<Set<LineFontChangingDecoration>> _onDidChangeFont =
      Emitter<Set<LineFontChangingDecoration>>();
  Event<Set<LineFontChangingDecoration>> get onDidChangeFont =>
      _onDidChangeFont.event;

  IAnnotatedString<FontTokenAnnotation> _fontAnnotatedString =
      AnnotatedString<FontTokenAnnotation>();

  /// 1:1: `handleDidChangeContent`.
  void handleDidChangeContent(ModelContentChangedEventForProvider change) {
    final List<IModelContentChange> contentChanges = change.changes;
    final edits = offsetEditFromContentChanges(contentChanges);
    final List<IAnnotation<FontTokenAnnotation>> deletedAnnotations =
        _fontAnnotatedString.applyEdit(edits);
    if (deletedAnnotations.isEmpty) {
      return;
    }
    final Set<LineHeightChangingDecoration> affectedLineHeights =
        <LineHeightChangingDecoration>{};
    final Set<LineFontChangingDecoration> affectedLineFonts =
        <LineFontChangingDecoration>{};
    for (final IAnnotation<FontTokenAnnotation> deletedAnnotation
        in deletedAnnotations) {
      final Position startPosition =
          textModel.getPositionAt(deletedAnnotation.range.start);
      final int lineNumber = startPosition.lineNumber;
      final String decorationId = deletedAnnotation.annotation.decorationId;
      affectedLineHeights.add(
          LineHeightChangingDecoration(0, decorationId, lineNumber, null));
      affectedLineFonts
          .add(LineFontChangingDecoration(0, decorationId, lineNumber));
    }
    _onDidChangeLineHeight.fire(affectedLineHeights);
    _onDidChangeFont.fire(affectedLineFonts);
  }

  /// 1:1: `getDecorationsInRange`.
  List<FontTokenDecoration> getDecorationsInRange(
    Range range, [
    int? ownerId,
    bool? filterOutValidation,
    bool? filterFontDecorations,
    bool? onlyMinimapDecorations,
  ]) {
    final int startOffsetOfRange =
        textModel.getOffsetAt(range.getStartPosition());
    final int endOffsetOfRange = textModel.getOffsetAt(range.getEndPosition());
    final List<IAnnotation<FontTokenAnnotation>> annotations =
        _fontAnnotatedString.getAnnotationsIntersecting(
            OffsetRange(startOffsetOfRange, endOffsetOfRange));

    final List<FontTokenDecoration> decorations = <FontTokenDecoration>[];
    for (final IAnnotation<FontTokenAnnotation> annotation in annotations) {
      final FontTokenAnnotation anno = annotation.annotation;
      final bool affectsFont = (anno.fontToken['fontFamily'] ?? '').toString().isNotEmpty ||
          ((anno.fontToken['fontSizeMultiplier'] ?? 0) as num) != 0;
      if (!(affectsFont && (filterFontDecorations ?? false))) {
        final Position annotationStartPosition =
            textModel.getPositionAt(annotation.range.start);
        final Position annotationEndPosition =
            textModel.getPositionAt(annotation.range.endExclusive);
        final Range range = Range.fromPositions(
            annotationStartPosition, end: annotationEndPosition);
        final FontTokenAnnotation anno = annotation.annotation;
        final String className = classNameForFontTokenDecorations(
          (anno.fontToken['fontFamily'] ?? '').toString(),
          (anno.fontToken['fontSizeMultiplier'] ?? 0) as num,
        );
        decorations.add(FontTokenDecoration(
          anno.decorationId,
          <String, Object?>{
            'description': 'FontOptionDecoration',
            'inlineClassName': className,
            'lineHeight': anno.fontToken['lineHeightMultiplier'],
            'affectsFont': affectsFont,
          },
          0,
          range,
        ));
      }
    }
    return decorations;
  }

  /// 1:1: `getAllDecorations`.
  List<FontTokenDecoration> getAllDecorations(
      [int? ownerId, bool? filterOutValidation]) {
    final int lineCount = textModel.getLineCount();
    return getDecorationsInRange(
      Range(1, 1, lineCount, textModel.getLineMaxColumn(lineCount)),
      ownerId,
      filterOutValidation,
    );
  }
}
