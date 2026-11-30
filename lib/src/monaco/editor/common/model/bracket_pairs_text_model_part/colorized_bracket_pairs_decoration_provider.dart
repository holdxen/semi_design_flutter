// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/bracket_pairs_text_model_part/
// colorizedBracketPairsDecorationProvider.ts (128 lines). Translated 1:1.
//
// Adaptations: TextModel / BracketInfo / IModelDecoration are erased and use
// file-local carriers; the theming participant is exposed as a named function
// so headless truth replay can invoke it directly.
// ---------------------------------------------------------------------------

import '../../../../base/common/event.dart' show Emitter, Event;
import '../../../../base/common/lifecycle.dart' show Disposable;
import '../../../../platform/theme/common/theme_service.dart'
    show registerThemingParticipant;
import '../../core/editor_color_registry.dart'
    show
      editorBracketHighlightingForeground1,
      editorBracketHighlightingForeground2,
      editorBracketHighlightingForeground3,
      editorBracketHighlightingForeground4,
      editorBracketHighlightingForeground5,
      editorBracketHighlightingForeground6,
      editorBracketHighlightingUnexpectedBracketForeground;
import '../../core/range.dart' show Range;

/// 1:1: `BracketPairColorizationOptions` carrier.
class BracketPairColorizationOptionsForColorization {
  BracketPairColorizationOptionsForColorization({
    required this.enabled,
    required this.independentColorPoolPerBracketType,
  });

  final bool enabled;
  final bool independentColorPoolPerBracketType;
}

/// 1:1: `BracketInfo` subset.
class BracketInfoForColorization {
  BracketInfoForColorization(
    this.range,
    this.nestingLevel,
    this.nestingLevelOfEqualBracketType,
    this.isInvalid,
  );

  final Range range;
  final int nestingLevel;
  final int nestingLevelOfEqualBracketType;
  final bool isInvalid;
}

/// 1:1: erased `TextModel` subset.
abstract class TextModelForColorization {
  BracketPairColorizationOptionsForColorization get colorizationOptions;
  Event<Object?> get onBracketPairsChanged;
  List<BracketInfoForColorization> getBracketsInRange(Range range);
  int getLineCount();
}

/// 1:1: erased `IModelDecoration` subset.
class ColorizationDecoration {
  ColorizationDecoration(this.id, this.inlineClassName, this.ownerId, this.range);

  final String id;
  final String inlineClassName;
  final int ownerId;
  final Range range;
}

/// 1:1: `class ColorProvider`.
class ColorProvider {
  /// 1:1: `unexpectedClosingBracketClassName`.
  static const String unexpectedClosingBracketClassName =
      'unexpected-closing-bracket';

  /// 1:1: `getInlineClassName`.
  String getInlineClassName(BracketInfoForColorization bracket,
      bool independentColorPoolPerBracketType) {
    if (bracket.isInvalid) {
      return unexpectedClosingBracketClassName;
    }
    return getInlineClassNameOfLevel(independentColorPoolPerBracketType
        ? bracket.nestingLevelOfEqualBracketType
        : bracket.nestingLevel);
  }

  /// 1:1: `getInlineClassNameOfLevel`.
  String getInlineClassNameOfLevel(int level) =>
      'bracket-highlighting-${level % 30}';
}

/// 1:1: `export class ColorizedBracketPairsDecorationProvider`.
class ColorizedBracketPairsDecorationProvider extends Disposable {
  ColorizedBracketPairsDecorationProvider(this._textModel) : super() {
    register(
      _textModel.onBracketPairsChanged((Object? e) {
        _onDidChangeEmitter.fire(null);
      }),
    );
  }

  final TextModelForColorization _textModel;
  final ColorProvider _colorProvider = ColorProvider();
  final Emitter<void> _onDidChangeEmitter = Emitter<void>();
  Event<void> get onDidChange => _onDidChangeEmitter.event;

  late BracketPairColorizationOptionsForColorization colorizationOptions =
      _textModel.colorizationOptions;

  /// 1:1: `handleDidChangeOptions`.
  void handleDidChangeOptions(Object? e) {
    colorizationOptions = _textModel.colorizationOptions;
  }

  /// 1:1: `getDecorationsInRange`.
  List<ColorizationDecoration> getDecorationsInRange(
    Range range, [
    int? ownerId,
    bool? filterOutValidation,
    bool? filterFontDecorations,
    bool? onlyMinimapDecorations,
  ]) {
    if (onlyMinimapDecorations ?? false) {
      return <ColorizationDecoration>[];
    }
    if (ownerId == null) {
      return <ColorizationDecoration>[];
    }
    if (!colorizationOptions.enabled) {
      return <ColorizationDecoration>[];
    }

    return _textModel.getBracketsInRange(range).map((bracket) {
      return ColorizationDecoration(
        'bracket${bracket.range}-${bracket.nestingLevel}',
        _colorProvider.getInlineClassName(
          bracket,
          colorizationOptions.independentColorPoolPerBracketType,
        ),
        0,
        bracket.range,
      );
    }).toList();
  }

  /// 1:1: `getAllDecorations`.
  List<ColorizationDecoration> getAllDecorations(
      [int? ownerId, bool? filterOutValidation, bool? filterFontDecorations]) {
    if (ownerId == null) {
      return <ColorizationDecoration>[];
    }
    if (!colorizationOptions.enabled) {
      return <ColorizationDecoration>[];
    }
    final int lineCount = _textModel.getLineCount();
    return getDecorationsInRange(
      Range(1, 1, lineCount, 1),
      ownerId,
      filterOutValidation,
      filterFontDecorations,
    );
  }
}

/// 1:1: the `registerThemingParticipant` callback from the source.
void bracketPairColorizationTheming(
  dynamic theme,
  dynamic collector, [
  dynamic environment,
]) {
  final List<String> colors = <String>[
    editorBracketHighlightingForeground1,
    editorBracketHighlightingForeground2,
    editorBracketHighlightingForeground3,
    editorBracketHighlightingForeground4,
    editorBracketHighlightingForeground5,
    editorBracketHighlightingForeground6,
  ];
  final ColorProvider colorProvider = ColorProvider();

  collector.addRule(
      '.monaco-editor .${ColorProvider.unexpectedClosingBracketClassName} { color: ${theme.getColor(editorBracketHighlightingUnexpectedBracketForeground)}; }');

  final List<Object> colorValues = colors
      .map<Object>((String c) => theme.getColor(c))
      .where((Object c) => _truthy(c))
      .where((Object c) => !(c as dynamic).isTransparent())
      .toList();

  for (int level = 0; level < 30; level++) {
    final Object color = colorValues[level % colorValues.length];
    collector.addRule(
        '.monaco-editor .${colorProvider.getInlineClassNameOfLevel(level)} { color: $color; }');
  }
}

bool _truthy(Object? value) =>
    value != null && value != false && value != 0 && value.toString().isNotEmpty;

// 1:1: registration performed at module load, like the TS file.
// ignore: unused_element
final Object _registration = registerThemingParticipant(
    (dynamic theme, dynamic collector, dynamic environment) =>
        bracketPairColorizationTheming(theme, collector, environment));
