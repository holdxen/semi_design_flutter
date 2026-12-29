// Code-action lightbulb icon/title computation and gutter-vs-widget placement.
//
// 1:1 port of `contrib/codeAction/browser/lightBulbWidget.ts`:
//  * `computeLightBulbInfo` (lines 65-101): validActions guard, the five icon
//    variants (`allAIFixes` > `hasAutoFix` (+`hasAIFix`) > `hasAIFix` > plain),
//    `autoRun` when every action is AI and there is a single valid action, and
//    the four title variants;
//  * the five glyphs are the same codicons upstream registers for the gutter
//    aliases (`gutter-lightbulb` → `Codicon.lightBulb`,
//    `gutter-lightbulb-auto-fix` → `Codicon.lightbulbAutofix`,
//    `gutter-lightbulb-sparkle` → `Codicon.lightbulbSparkle`,
//    `gutter-lightbulb-aifix-auto-fix` → `Codicon.lightbulbSparkleAutofix`,
//    `gutter-lightbulb-sparkle-filled` → `Codicon.sparkleFilled`), so the
//    non-gutter and gutter variants share [LightBulbIcon] values and only
//    differ in where they are rendered;
//  * `LightBulbWidget.update` (lines 293-418) placement heuristics: the
//    `onlyWithEmptySelection` / no-text-focus / `lightbulb.enabled === off` /
//    no-model early hides, `lineHasSpace = spaceWidth * indent > 22`, the
//    folded-line test (`lineNumber > 2 && top(line) === top(line - 1)`), the
//    glyph-margin-decoration check, and the above/below/effective-line search
//    that ends with the gutter variant when the line is blocked above and
//    below.
//
// Flutter-free: [LightBulbIcon] is a pure enum; `semi_code_editor.dart` maps
// it onto `Codicon` / `CodiconIcon`.
import 'code_action.dart';

/// The five lightbulb codicon glyphs (`LightBulbWidget` gutter aliases and
/// their non-gutter equivalents).
enum LightBulbIcon {
  /// `Codicon.lightBulb` (`gutter-lightbulb`).
  lightBulb,

  /// `Codicon.lightbulbAutofix` (`gutter-lightbulb-auto-fix`).
  lightbulbAutofix,

  /// `Codicon.lightbulbSparkle` (`gutter-lightbulb-sparkle`).
  lightbulbSparkle,

  /// `Codicon.lightbulbSparkleAutofix` (`gutter-lightbulb-aifix-auto-fix`).
  lightbulbSparkleAutofix,

  /// `Codicon.sparkleFilled` (`gutter-lightbulb-sparkle-filled`).
  sparkleFilled,
}

/// Upstream `LightBulbInfo` (`lightBulbWidget.ts:42-49`), minus the
/// `CodeActionSet`/`CodeActionTrigger` objects, which the port does not model.
class LightBulbInfo {
  const LightBulbInfo({
    required this.icon,
    required this.autoRun,
    required this.title,
    required this.isGutter,
    required this.validActions,
  });

  final LightBulbIcon icon;
  final bool autoRun;

  /// `Run: <firstAction.title>` when [autoRun], otherwise one of the three
  /// "Show Code Actions..." variants.
  final String title;
  final bool isGutter;

  /// The valid actions snapshot this info was computed from.
  final List<CodeAction> validActions;
}

/// Aggregate `CodeActionSet` flags (`codeAction.ts:85-95`):
///  * `hasAutoFix` = some valid action is a `quickfix` kind AND `isPreferred`;
///  * `hasAIFix` = some valid action has `isAI`;
///  * `allAIFixes` = every valid action has `isAI` (upstream `[].every(...)`
///    is `true`, which is why `computeLightBulbInfo` checks the valid count
///    first).
class CodeActionSetInfo {
  const CodeActionSetInfo({
    required this.validActions,
    required this.hasAutoFix,
    required this.hasAIFix,
    required this.allAIFixes,
  });

  final List<CodeAction> validActions;
  final bool hasAutoFix;
  final bool hasAIFix;
  final bool allAIFixes;
}

bool _isPreferredQuickFix(CodeAction action) {
  final String? kind = action.kind;
  return kind != null &&
      codeActionKindContains('quickfix', kind) &&
      action.isPreferred;
}

/// Builds the upstream `CodeActionSet` flags from a list of valid (non
/// disabled) actions. Provider order is preserved.
CodeActionSetInfo codeActionSetInfoOf(List<CodeAction> validActions) {
  final List<CodeAction> valid = List<CodeAction>.unmodifiable(validActions);
  return CodeActionSetInfo(
    validActions: valid,
    hasAutoFix: valid.any(_isPreferredQuickFix),
    hasAIFix: valid.any((CodeAction action) => action.isAI),
    allAIFixes: valid.every((CodeAction action) => action.isAI),
  );
}

/// 1:1 port of upstream `computeLightBulbInfo`
/// (`lightBulbWidget.ts:65-101`). Returns null when there are no valid
/// actions.
LightBulbInfo? computeLightBulbInfo(
  List<CodeAction> validActions, {
  String? preferredKbLabel,
  String? quickFixKbLabel,
  bool forGutter = false,
}) => computeLightBulbInfoFromSet(
  codeActionSetInfoOf(validActions),
  preferredKbLabel: preferredKbLabel,
  quickFixKbLabel: quickFixKbLabel,
  forGutter: forGutter,
);

/// Same as [computeLightBulbInfo] but for a precomputed [CodeActionSetInfo]
/// (the port's stand-in for upstream `CodeActionSet`).
LightBulbInfo? computeLightBulbInfoFromSet(
  CodeActionSetInfo actions, {
  String? preferredKbLabel,
  String? quickFixKbLabel,
  bool forGutter = false,
}) {
  if (actions.validActions.isEmpty) {
    return null;
  }

  LightBulbIcon icon;
  bool autoRun = false;
  if (actions.allAIFixes) {
    icon = LightBulbIcon.sparkleFilled;
    if (actions.validActions.length == 1) {
      autoRun = true;
    }
  } else if (actions.hasAutoFix) {
    icon = actions.hasAIFix
        ? LightBulbIcon.lightbulbSparkleAutofix
        : LightBulbIcon.lightbulbAutofix;
  } else if (actions.hasAIFix) {
    icon = LightBulbIcon.lightbulbSparkle;
  } else {
    icon = LightBulbIcon.lightBulb;
  }

  String title;
  if (autoRun) {
    title = 'Run: ${actions.validActions.first.title}';
  } else if (actions.hasAutoFix &&
      preferredKbLabel != null &&
      preferredKbLabel.isNotEmpty) {
    title =
        'Show Code Actions. Preferred Quick Fix Available ($preferredKbLabel)';
  } else if (!actions.hasAutoFix &&
      quickFixKbLabel != null &&
      quickFixKbLabel.isNotEmpty) {
    title = 'Show Code Actions ($quickFixKbLabel)';
  } else {
    title = 'Show Code Actions';
  }

  return LightBulbInfo(
    icon: icon,
    autoRun: autoRun,
    title: title,
    isGutter: forGutter,
    validActions: actions.validActions,
  );
}

/// Result of upstream `LightBulbWidget.update`'s placement search
/// (`lightBulbWidget.ts:276-418`): where the widget (or the gutter decoration)
/// is shown, or [hidden].
class LightBulbPlacement {
  const LightBulbPlacement._({
    required this.visible,
    this.isGutter = false,
    this.lineNumber = 1,
    this.column = 1,
    this.gutterDecorationLine,
  });

  /// Nothing shown (the widget's `_state` and `_gutterState` stay hidden).
  static const LightBulbPlacement hidden = LightBulbPlacement._(visible: false);

  final bool visible;

  /// True when the gutter decoration is used instead of the content widget
  /// (`renderGutterLightbub` / `_addGutterDecoration`).
  final bool isGutter;

  /// Content-widget anchor line (`effectiveLineNumber`), 1-based.
  final int lineNumber;

  /// Content-widget anchor column (`effectiveColumnNumber`), 1-based.
  final int column;

  /// Model line of the gutter decoration (the selection's start line:
  /// `renderGutterLightbub` uses `selection.startLineNumber`), or null when
  /// no gutter decoration is drawn.
  final int? gutterDecorationLine;
}

/// Input for [computeCodeLightBulbPlacement].
class LightBulbUpdateContext {
  const LightBulbUpdateContext({
    required this.validActionCount,
    required this.selectionIsEmpty,
    required this.hasTextFocus,
    required this.lightbulbEnabled,
    required this.modelAvailable,
    required this.cursorLine,
    required this.cursorColumn,
    required this.selectionStartLine,
    required this.lineCount,
    required this.lineContentAt,
    required this.tabSize,
    required this.spaceWidth,
    required this.lineTop,
    this.hasOtherGlyphDecoration = false,
    this.onlyWithEmptySelection = false,
  });

  final int validActionCount;

  /// `selection.isEmpty()` (`LightBulbWidget.update:299`).
  final bool selectionIsEmpty;
  final bool hasTextFocus;

  /// `EditorOption.lightbulb.enabled !== ShowLightbulbIconMode.Off`.
  final bool lightbulbEnabled;
  final bool modelAvailable;
  final int cursorLine;
  final int cursorColumn;

  /// `selection.startLineNumber`, the line the gutter decoration is placed on.
  final int selectionStartLine;
  final int lineCount;

  /// `model.getLineContent(lineNumber)` for any 1-based model line.
  final String Function(int lineNumber) lineContentAt;
  final int tabSize;
  final double spaceWidth;

  /// `getTopForLineNumber(line)` (raw layout top, before scroll).
  final double Function(int lineNumber) lineTop;

  /// A glyph-margin decoration other than a lightbulb one on the cursor line
  /// (`LightBulbWidget.update:325-337`).
  final bool hasOtherGlyphDecoration;

  /// `LightBulbWidget.onlyWithEmptySelection` (workbench inline chat sets it
  /// through `CodeActionController.onlyLightBulbWithEmptySelection`).
  final bool onlyWithEmptySelection;
}

/// Port of `LightBulbWidget.update`'s placement/visibility search
/// (`lightBulbWidget.ts:293-418`). [LightBulbPlacement.hidden] covers the
/// early returns and the "cannot show above/below and inline would overlay
/// the cursor" branch.
LightBulbPlacement computeCodeLightBulbPlacement(LightBulbUpdateContext c) {
  if (c.validActionCount <= 0) return LightBulbPlacement.hidden;
  if (c.onlyWithEmptySelection && !c.selectionIsEmpty) {
    return LightBulbPlacement.hidden;
  }
  if (!c.hasTextFocus) return LightBulbPlacement.hidden;
  if (!c.lightbulbEnabled) return LightBulbPlacement.hidden;
  if (!c.modelAvailable) return LightBulbPlacement.hidden;

  final int lineNumber = c.cursorLine.clamp(1, c.lineCount);
  final int column = c.cursorColumn;
  final int indent = computeCodeIndentLevel(
    c.lineContentAt(lineNumber),
    c.tabSize,
  );
  final bool lineHasSpace = c.spaceWidth * indent > 22;
  bool isFolded(int line) => line > 2 && c.lineTop(line) == c.lineTop(line - 1);

  int effectiveLineNumber = lineNumber;
  int effectiveColumnNumber = 1;
  if (!lineHasSpace) {
    // Checks if line is empty or starts with any amount of whitespace
    if (lineNumber > 1 && !isFolded(lineNumber - 1)) {
      final bool endLine = lineNumber == c.lineCount;
      final bool prevLineEmptyOrIndented = _isLineEmptyOrIndented(
        c.lineContentAt(lineNumber - 1),
        effectiveColumnNumber,
      );
      final bool nextLineEmptyOrIndented =
          !endLine &&
          _isLineEmptyOrIndented(
            c.lineContentAt(lineNumber + 1),
            effectiveColumnNumber,
          );
      final bool currLineEmptyOrIndented = _isLineEmptyOrIndented(
        c.lineContentAt(lineNumber),
        effectiveColumnNumber,
      );
      final bool notEmpty =
          !nextLineEmptyOrIndented && !prevLineEmptyOrIndented;

      // Check above and below. If both are blocked, display the lightbulb in
      // the gutter.
      if (!nextLineEmptyOrIndented &&
          !prevLineEmptyOrIndented &&
          !c.hasOtherGlyphDecoration) {
        return LightBulbPlacement._(
          visible: true,
          isGutter: true,
          lineNumber: effectiveLineNumber,
          column: effectiveColumnNumber,
          gutterDecorationLine: c.selectionStartLine,
        );
      } else if (prevLineEmptyOrIndented ||
          endLine ||
          (prevLineEmptyOrIndented && !currLineEmptyOrIndented)) {
        effectiveLineNumber -= 1;
      } else if (nextLineEmptyOrIndented ||
          (notEmpty && currLineEmptyOrIndented)) {
        effectiveLineNumber += 1;
      }
    } else if (lineNumber == 1 &&
        (lineNumber == c.lineCount ||
            (!_isLineEmptyOrIndented(
                  c.lineContentAt(lineNumber + 1),
                  effectiveColumnNumber,
                ) &&
                !_isLineEmptyOrIndented(
                  c.lineContentAt(lineNumber),
                  effectiveColumnNumber,
                )))) {
      // Special checks for first line blocked vs. not blocked.
      if (c.hasOtherGlyphDecoration) {
        // Upstream sets `_gutterState` then calls `gutterHide()`; the content
        // widget stays hidden (`lightBulbWidget.ts:382-390`).
        return LightBulbPlacement.hidden;
      }
      return LightBulbPlacement._(
        visible: true,
        isGutter: true,
        lineNumber: effectiveLineNumber,
        column: effectiveColumnNumber,
        gutterDecorationLine: c.selectionStartLine,
      );
    } else if (lineNumber < c.lineCount && !isFolded(lineNumber + 1)) {
      effectiveLineNumber += 1;
    } else if (column * c.spaceWidth < 22) {
      // Cannot show the lightbulb above/below and showing it inline would
      // overlay the cursor...
      return LightBulbPlacement.hidden;
    }
    effectiveColumnNumber =
        RegExp(r'^\S\s*$').hasMatch(c.lineContentAt(effectiveLineNumber))
        ? 2
        : 1;
  }

  return LightBulbPlacement._(
    visible: true,
    lineNumber: effectiveLineNumber,
    column: effectiveColumnNumber,
  );
}

/// `computeIndentLevel` (`common/model/utils.ts:13-35`): leading spaces plus
/// tab stops; returns -1 for an all-whitespace line.
int computeCodeIndentLevel(String lineContent, int tabSize) {
  int indent = 0;
  int index = 0;
  final int length = lineContent.length;
  while (index < length) {
    final int chr = lineContent.codeUnitAt(index);
    if (chr == 0x20) {
      indent++;
    } else if (chr == 0x09) {
      indent = indent - indent % tabSize + tabSize;
    } else {
      break;
    }
    index++;
  }
  if (index == length) return -1;
  return indent;
}

bool _isLineEmptyOrIndented(String lineContent, int effectiveColumn) =>
    RegExp(r'^\s*$|^\s+').hasMatch(lineContent) ||
    lineContent.length <= effectiveColumn;
