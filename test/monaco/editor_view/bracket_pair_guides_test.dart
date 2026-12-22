// Upstream-derived tests for bracket-pair guides (wave135, MON-F-51).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/config/editorOptions.ts:4963-5080`
//     — `IGuidesOptions` / `GuideOptions`: defaults
//     `{bracketPairs:false, bracketPairsHorizontal:'active',
//     highlightActiveBracketPair:true, indentation:true,
//     highlightActiveIndentation:true}`, allowed values and `primitiveSet`
//     fallback;
//   * `src/vs/editor/common/model/guidesTextModelPart.ts:274-461`
//     — `getLinesBracketGuides`: which pairs get a guide
//     (`includeInactive`), `guideVisibleColumn = min(startVisible, endVisible,
//     minVisibleColumnIndentation + 1)`, the 30%-fallback colours' class levels,
//     horizontal top/bottom lines, single-line pair underline, and the
//     `forWrappedLinesAfterColumn` / `forWrappedLinesBeforeOrAtColumn` flags;
//   * `src/vs/editor/common/viewModel/viewModelLines.ts:586-665`
//     — `getViewLinesBracketGuides`: when the opening line's vertical guide is
//     dropped (non-wrapped rows contain the opening column), the horizontal
//     end column mapping;
//   * `src/vs/editor/browser/viewParts/indentGuides/indentGuides.ts:113-232,268-345`
//     — `prepareRender` / `getGuidesByLine`: bracket guide replaces an indent
//     guide at the same column; active indent guide disabled on lines that
//     carry bracket guides unless `highlightActiveIndentation === 'always'`;
//     `visibleRange.endLineNumber + 1` query; theme colour resolution
//     (`editorBracketPairGuide.backgroundN` → `editorBracketHighlight.foregroundN`
//     at 30% alpha; active: `activeBackgroundN` → `foregroundN`; transparent
//     slots dropped);
//   * `src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/`
//     — pairs come from the language configuration's `brackets`, tokenization
//     aware (comments/strings/regexes skipped), unmatched closers ignored,
//     unclosed openers never draw a guide;
//   * `src/vs/editor/common/core/editorColorRegistry.ts:79-100`
//     — colour ids + registered defaults (dark: `#FFD700/#DA70D6/#179FFF`,
//     light: `#0431FA/#319331/#7B3814`, hc-dark `#87CEFA` for 3).
//
// The editor-level tests use a registered language configuration for the
// bracket set (the port's default registry does not register `plaintext`'s
// brackets — a tracked pre-existing gap) and a custom `SemiCodeTheme` whose
// theme colours make the resolved palette exact.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/background_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/bracket_pair_guides.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/indent_guides_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';

import 'upstream_feature_support.dart';

// ---------------------------------------------------------------------------
// Recording canvas + layout helpers
// ---------------------------------------------------------------------------

class _RecordedLine {
  const _RecordedLine(this.p1, this.p2, this.paint);

  final Offset p1;
  final Offset p2;
  final Paint paint;
}

class _GuideCanvas implements Canvas {
  final List<_RecordedLine> lines = <_RecordedLine>[];

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) {
    lines.add(_RecordedLine(p1, p2, paint));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

bool _isVertical(_RecordedLine line) => (line.p1.dx - line.p2.dx).abs() < 1e-6;
bool _isHorizontal(_RecordedLine line) =>
    (line.p1.dy - line.p2.dy).abs() < 1e-6;

/// `Paint.color` round-trips through a 32-bit int (its getter rebuilds float
/// channels with Float32 precision), so paint colours are compared by ARGB.
int _argb(Color color) =>
    (color.a * 255).round() << 24 |
    (color.r * 255).round() << 16 |
    (color.g * 255).round() << 8 |
    (color.b * 255).round();

const double _charWidth = 8;
const double _lineHeight = 20;
const double _contentLeft = 50;

const List<CharacterPair> _brackets = <CharacterPair>[
  CharacterPair('(', ')'),
  CharacterPair('[', ']'),
  CharacterPair('{', '}'),
];

const BracketGuideColorPalette _palette = BracketGuideColorPalette(
  inactive: <Color>[Color(0xFF100000), Color(0xFF200000), Color(0xFF300000)],
  active: <Color>[Color(0xFF110000), Color(0xFF210000), Color(0xFF310000)],
);

EditorLayerGeometry _geometry({
  int firstVisibleLine = 1,
  int lastVisibleLine = 40,
}) => EditorLayerGeometry(
  viewport: const Size(800, 800),
  scrollTop: 0,
  scrollLeft: 0,
  lineHeight: _lineHeight,
  charWidth: _charWidth,
  contentLeft: _contentLeft,
  paddingTop: 0,
  firstVisibleLine: firstVisibleLine,
  lastVisibleLine: lastVisibleLine,
);

typedef _GuideLayout = ({
  Document document,
  EditorLayerGeometry geometry,
  List<IndentGuideRow> rows,
});

/// Computes the rows exactly the way `SemiCodeEditor._indentGuideRowsForContext`
/// does (`computeSimpleIndentGuides` + `attachBracketPairGuides`), with explicit
/// inputs so each upstream rule can be pinned in isolation.
_GuideLayout _layout(
  String text, {
  MonacoBracketGuideMode bracketPairs = MonacoBracketGuideMode.all,
  MonacoBracketGuideMode bracketPairsHorizontal = MonacoBracketGuideMode.active,
  bool highlightActiveBracketPair = true,
  MonacoHighlightActiveIndentation highlightActiveIndentation =
      MonacoHighlightActiveIndentation.on,
  bool indentation = true,
  Range? selection,
  Position? activePosition,
  List<Position>? caretPositions,
  BracketGuideColorPalette palette = _palette,
  List<CharacterPair> brackets = _brackets,
  int tabSize = 4,
  int? firstVisibleLine,
  int? lastVisibleLine,
  Document? document,
  List<BracketPairInfo>? scannedPairs,
  bool independentColorPoolPerBracketType = false,
  ViewModel? viewModel,
  LanguageTokenizationRegistry? tokenizers,
  String languageId = '',
}) {
  final Document doc = document ?? Document.create(text);
  final EditorLayerGeometry geometry = _geometry(
    firstVisibleLine: firstVisibleLine ?? 1,
    lastVisibleLine: lastVisibleLine ?? doc.getLineCount(),
  );
  final Range sel = selection ?? Range(1, 1, 1, 1);
  final EditorLayerContext context = EditorLayerContext(
    canvas: _GuideCanvas(),
    document: doc,
    geometry: geometry,
    selection: sel,
    selections: <Range>[sel],
    focused: true,
    caretPositions: caretPositions ?? const <Position>[],
    viewModel: viewModel,
  );
  final List<IndentGuideRow> indentRows = indentation
      ? computeSimpleIndentGuides(
          context,
          tabSize: tabSize,
          highlightActiveIndentGuide:
              highlightActiveIndentation !=
              MonacoHighlightActiveIndentation.off,
        )
      : const <IndentGuideRow>[];
  final List<IndentGuideRow> rows = attachBracketPairGuides(
    context,
    indentRows: indentRows,
    bracketPairs: bracketPairs,
    bracketPairsHorizontal: bracketPairsHorizontal,
    highlightActiveBracketPair: highlightActiveBracketPair,
    highlightActiveIndentation: highlightActiveIndentation,
    brackets: brackets,
    palette: palette,
    tokenizationRegistry: tokenizers,
    languageId: languageId,
    independentColorPoolPerBracketType: independentColorPoolPerBracketType,
    tabSize: tabSize,
    activePosition: activePosition,
    scannedPairs: scannedPairs,
  );
  return (document: doc, geometry: geometry, rows: rows);
}

/// Paints [layout]'s rows through the real layer (via the layer-level test
/// hook) and returns the recorded `drawLine` calls.
List<_RecordedLine> _paintLayout(
  _GuideLayout layout, {
  Color? guideColor = const Color(0xFFCCCCCC),
  Color? activeGuideColor = const Color(0xFF999999),
}) {
  indentGuideRowsForContext = (EditorLayerContext context) => layout.rows;
  try {
    final _GuideCanvas canvas = _GuideCanvas();
    EditorIndentGuidesLayer(
      guideColor: guideColor,
      activeGuideColor: activeGuideColor,
      tabSize: 4,
    ).paint(
      EditorLayerContext(
        canvas: canvas,
        document: layout.document,
        geometry: layout.geometry,
        selection: Range(1, 1, 1, 1),
        selections: <Range>[Range(1, 1, 1, 1)],
        focused: true,
      ),
    );
    return canvas.lines;
  } finally {
    indentGuideRowsForContext = null;
  }
}

Map<int, IndentGuideRow> _rowsByLine(_GuideLayout layout) =>
    <int, IndentGuideRow>{
      for (final IndentGuideRow row in layout.rows) row.lineNumber: row,
    };

int _rowOf(_GuideLayout layout, _RecordedLine line) =>
    (line.p1.dy / layout.geometry.lineHeight).floor() + 1;

/// The x coordinate `IndentGuidesOverlay.prepareRender` uses for a
/// `visibleColumn` guide: `leftOffset + (visibleColumn - 1) * spaceWidth`
/// (plus the layer's half-line-width centring).
double _visibleColumnX(_GuideLayout layout, int row, int visibleColumn) =>
    layout.geometry.columnLeft(1, lineNumber: row) +
    (visibleColumn - 1) * layout.geometry.charWidth +
    0.5;

double _columnX(_GuideLayout layout, int row, int column) =>
    layout.geometry.columnLeft(column, lineNumber: row);

List<_RecordedLine> _verticals(
  _GuideLayout layout,
  List<_RecordedLine> lines,
  int row,
) => <_RecordedLine>[
  for (final _RecordedLine line in lines)
    if (_isVertical(line) && _rowOf(layout, line) == row) line,
]..sort((_RecordedLine a, _RecordedLine b) => a.p1.dx.compareTo(b.p1.dx));

List<_RecordedLine> _horizontals(
  _GuideLayout layout,
  List<_RecordedLine> lines,
  int row,
) => <_RecordedLine>[
  for (final _RecordedLine line in lines)
    if (_isHorizontal(line) && _rowOf(layout, line) == row) line,
]..sort((_RecordedLine a, _RecordedLine b) => a.p1.dx.compareTo(b.p1.dx));

// ---------------------------------------------------------------------------
// Theme / controller helpers for the mounted-editor tests
// ---------------------------------------------------------------------------

/// Theme with explicit bracket guide colours so the resolved palette is exact:
/// slot 0 inactive `0xFFA10001`, active `0xFFB10001`; slot 1 inactive
/// `0xFFA20002`, active `0xFFB20002`.
SemiCodeTheme _guideTheme() => const SemiCodeTheme(
  themeColors: <String, int>{
    'editorBracketPairGuide.background1': 0xFFA10001,
    'editorBracketPairGuide.background2': 0xFFA20002,
    'editorBracketPairGuide.activeBackground1': 0xFFB10001,
    'editorBracketPairGuide.activeBackground2': 0xFFB20002,
    'editorBracketHighlight.foreground1': 0xFFC10001,
    'editorBracketHighlight.foreground2': 0xFFC20002,
  },
  colors: EditorLayerColors(
    background: Color(0xFFFFFFFF),
    foreground: Color(0xFF000000),
    selection: Color(0xFFADD6FF),
    currentLine: Color(0x00000000),
    indentGuide: Color(0xFFCCCCCC),
    indentGuideActive: Color(0xFF999999),
  ),
);

const Color _indentInactive = Color(0xFFCCCCCC);
const Color _indentActive = Color(0xFF999999);
const Color _bracketInactive0 = Color(0xFFA10001);
const Color _bracketInactive1 = Color(0xFFA20002);
const Color _bracketActive0 = Color(0xFFB10001);
const Color _bracketActive1 = Color(0xFFB20002);

LanguageConfigurationRegistry _guidesRegistry() =>
    LanguageConfigurationRegistry()..register(
      'guideslang',
      const LanguageConfiguration(brackets: _brackets),
    );

EditorLayerStackView _underlayStack(WidgetTester tester) =>
    tester.widget<EditorLayerStackView>(
      find.byKey(const ValueKey<String>('editor-underlays')),
    );

/// Paints the mounted editor's real indent-guides layer into a recording
/// canvas, exactly like the existing indent-guide tests do.
List<_RecordedLine> _paintMountedGuides(WidgetTester tester) {
  final EditorLayerStackView stack = _underlayStack(tester);
  final EditorIndentGuidesLayer layer = stack.layers
      .whereType<EditorIndentGuidesLayer>()
      .single;
  final _GuideCanvas canvas = _GuideCanvas();
  layer.paint(
    EditorLayerContext(
      canvas: canvas,
      document: stack.document,
      geometry: stack.geometry,
      selection: stack.selection,
      selections: stack.selections,
      caretPositions: stack.caretPositions,
      focused: stack.focused,
      viewModel: stack.viewModel,
    ),
  );
  return canvas.lines;
}

Future<void> _mount(WidgetTester tester, SemiCodeEditor editor) async {
  await tester.pumpWidget(featureHost(editor));
  await tester.pump(const Duration(milliseconds: 1));
  await tester.pump();
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1));
  await tester.pump();
}

void main() {
  tearDown(() {
    indentGuideRowsForContext = null;
  });

  // -------------------------------------------------------------------------
  // Pair scan: language-configuration brackets, tokenization, nesting
  // -------------------------------------------------------------------------
  group('scanBracketPairs — language configuration brackets', () {
    test(
      'only the configured brackets count, multi-character pairs included',
      () {
        // `(` is not configured, so `(c)` must not become a pair.
        final Document doc = Document.create(r'${a} {b} (c) [d]');
        final List<BracketPairInfo> pairs = scanBracketPairs(
          doc,
          const <CharacterPair>[
            CharacterPair(r'${', '}'),
            CharacterPair('{', '}'),
            CharacterPair('[', ']'),
          ],
        );
        expect(pairs, hasLength(3));
        // `${a}`: opening `${` spans columns 1..3, closing `}` at column 4.
        expect(pairs[0].openLine, 1);
        expect(pairs[0].openColumn, 1);
        expect(pairs[0].openEndColumn, 3);
        expect(pairs[0].closeColumn, 4);
        expect(pairs[0].closeEndColumn, 5);
        expect(pairs[0].nestingLevel, 0);
        expect(pairs[0].minVisibleColumnIndentation, 2);
        // `{b}` at columns 6..9 (the `}` closes `{`, not `${`: `}` matches both
        // and the stack top wins).
        expect(pairs[1].openColumn, 6);
        expect(pairs[1].openEndColumn, 7);
        expect(pairs[1].closeColumn, 8);
        expect(pairs[1].closeEndColumn, 9);
        expect(pairs[1].nestingLevel, 0);
        // `[d]` at columns 14..17.
        expect(pairs[2].openColumn, 14);
        expect(pairs[2].closeColumn, 16);
        expect(pairs[2].closeEndColumn, 17);
      },
    );

    test('nesting levels, equal-type levels and min visible indentation', () {
      final Document doc = Document.create('{\n  [\n    x\n  ]\n}');
      final List<BracketPairInfo> pairs = scanBracketPairs(doc, _brackets);
      expect(pairs, hasLength(2));
      // Outer `{}` first (document order by opening position).
      expect(pairs[0].openLine, 1);
      expect(pairs[0].openColumn, 1);
      expect(pairs[0].closeLine, 5);
      expect(pairs[0].closeColumn, 1);
      expect(pairs[0].nestingLevel, 0);
      expect(pairs[0].nestingLevelOfEqualBracketType, 0);
      // Minimum first-non-whitespace visible column between the brackets: the
      // `[` on line 2 at visual column 2 (0-based).
      expect(pairs[0].minVisibleColumnIndentation, 2);
      // Inner `[]`.
      expect(pairs[1].openLine, 2);
      expect(pairs[1].openColumn, 3);
      expect(pairs[1].closeLine, 4);
      expect(pairs[1].closeColumn, 3);
      expect(pairs[1].nestingLevel, 1);
      expect(pairs[1].nestingLevelOfEqualBracketType, 0);
      expect(pairs[1].minVisibleColumnIndentation, 4);
    });

    test('equal-type nesting counts only same-opening pairs', () {
      final Document doc = Document.create(
        '{\n  {\n    [\n    ]\n  }\n  [\n  ]\n}',
      );
      final List<BracketPairInfo> pairs = scanBracketPairs(doc, _brackets);
      // pairs: outer {}, inner {}, inner [], sibling [], all sorted by opening.
      expect(pairs, hasLength(4));
      expect(pairs.map((BracketPairInfo p) => p.nestingLevel), <int>[
        0,
        1,
        2,
        1,
      ]);
      expect(
        pairs.map((BracketPairInfo p) => p.nestingLevelOfEqualBracketType),
        <int>[0, 1, 0, 0],
      );
      // The nested `[` is at total level 2 but its own bracket type's level 0.
      expect(pairs[2].openColumn, 5);
    });

    test('brackets in string/comment tokens are skipped when a tokenizer is '
        'registered', () {
      const List<CharacterPair> jsonBrackets = <CharacterPair>[
        CharacterPair('{', '}'),
        CharacterPair('[', ']'),
      ];
      final Document doc = Document.create('{\n  "a": "[ ]",\n  "b": [1]\n}');
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register('json', const JsonTokenizer());
      final List<BracketPairInfo> tokenAware = scanBracketPairs(
        doc,
        jsonBrackets,
        tokenizationRegistry: registry,
        languageId: 'json',
      );
      // Only the object and the array on line 3; the `[ ]` inside the string on
      // line 2 is a `string.value` token (`ignoreBracketsInToken`).
      expect(
        tokenAware.map((BracketPairInfo p) => '${p.openLine}:${p.openColumn}'),
        <String>['1:1', '3:8'],
      );
      expect(tokenAware[1].closeLine, 3);
      expect(tokenAware[1].closeColumn, 10);

      // Without a tokenizer every character is searchable (`nullTokenize`'s
      // `Other`): the string bracket would be paired too. This pins that the
      // skip comes from the token stream.
      final List<BracketPairInfo> structural = scanBracketPairs(
        doc,
        jsonBrackets,
      );
      expect(structural, hasLength(3));
    });

    test('unclosed openers keep nesting but never close; unmatched closers are '
        'ignored', () {
      final Document doc = Document.create('(\n  {\n    x\n  }\n]');
      final List<BracketPairInfo> pairs = scanBracketPairs(doc, _brackets);
      expect(pairs, hasLength(2));
      // `(` is unclosed (no closing bracket): its range ends at EOF.
      expect(pairs[0].openLine, 1);
      expect(pairs[0].closeLine, isNull);
      expect(pairs[0].rangeEndLine, 5);
      expect(pairs[0].rangeEndColumn, 2);
      // The `{}` inside it is closed and nested one level deep.
      expect(pairs[1].openLine, 2);
      expect(pairs[1].closeLine, 4);
      expect(pairs[1].nestingLevel, 1);
      // `]` has no `[` on the stack → unexpected closing bracket, no pair.
    });
  });

  // -------------------------------------------------------------------------
  // Pure guide computation + layer painting
  // -------------------------------------------------------------------------
  group('bracketPairGuides defaults and modes', () {
    test('default (bracketPairs off) paints only the indentation guides', () {
      final _GuideLayout layout = _layout(
        '{\n  foo\n}',
        bracketPairs: MonacoBracketGuideMode.off,
      );
      final Map<int, IndentGuideRow> rows = _rowsByLine(layout);
      expect(rows.keys, <int>[2]);
      expect(rows[2]!.levels, <int>[1]);
      expect(rows[2]!.bracketGuides, isEmpty);
      final List<_RecordedLine> lines = _paintLayout(layout);
      expect(lines, hasLength(1));
      expect(_isVertical(lines.single), isTrue);
      expect(lines.single.p1.dx, _visibleColumnX(layout, 2, 1));
      // Cursor on line 1: `getActiveIndentGuide` highlights the child scope on
      // line 2 (`indent = 1`), so the plain indent guide is the active one.
      expect(rows[2]!.activeLevel, 1);
      expect(_argb(lines.single.paint.color), _argb(_indentActive));
    });

    test('a layer without an indentation-guide colour still paints bracket '
        'guides', () {
      // `prepareRender` returns early only when both `indentation` and
      // `bracketPairs` are disabled; the theme's `editorIndentGuide.*` colour
      // being absent must not hide bracket guides.
      final _GuideLayout layout = _layout(
        '{\n  foo\n}',
        bracketPairs: MonacoBracketGuideMode.all,
        bracketPairsHorizontal: MonacoBracketGuideMode.off,
        indentation: false,
        selection: Range(2, 3, 2, 3),
      );
      final List<_RecordedLine> lines = _paintLayout(
        layout,
        guideColor: null,
        activeGuideColor: null,
      );
      expect(lines, hasLength(1));
      expect(_isVertical(lines.single), isTrue);
      expect(lines.single.p1.dx, _visibleColumnX(layout, 2, 1));
      expect(_argb(lines.single.paint.color), _argb(_palette.active[0]));
    });

    test('bracketPairs off keeps the option default value upstream', () {
      expect(
        MonacoEditorOptions.defaults.bracketPairs,
        MonacoBracketGuideMode.off,
      );
      expect(
        MonacoEditorOptions.defaults.bracketPairsHorizontal,
        MonacoBracketGuideMode.active,
      );
      expect(MonacoEditorOptions.defaults.highlightActiveBracketPair, isTrue);
      expect(MonacoEditorOptions.defaults.showIndentGuides, isTrue);
      expect(
        MonacoEditorOptions.defaults.highlightActiveIndentation,
        MonacoHighlightActiveIndentation.on,
      );
      expect(
        MonacoEditorOptions.defaults.optionValue('bracketPairGuides'),
        <String, Object?>{
          'bracketPairs': false,
          'bracketPairsHorizontal': 'active',
          'highlightActiveBracketPair': true,
          'indentation': true,
          'highlightActiveIndentation': true,
        },
      );
    });

    test('bracketPairs all draws every pair, vertical only on the line after '
        'the opener for a non-wrapped block', () {
      // `getLinesBracketGuides` emits the vertical guide on lines
      // `[start, end)` (closing line excluded when the closer starts its line);
      // `getViewLinesBracketGuides` then drops the guide on the row containing
      // the opening bracket column (`forWrappedLinesAfterColumn`), so for
      // `{\n  foo\n}` the visible vertical is on line 2 at the `{` column.
      final _GuideLayout layout = _layout(
        '{\n  foo\n}',
        bracketPairs: MonacoBracketGuideMode.all,
        bracketPairsHorizontal: MonacoBracketGuideMode.off,
      );
      final Map<int, IndentGuideRow> rows = _rowsByLine(layout);
      // Line 2 carries the bracket guide at the same column as its indent
      // guide (column 1), so `getGuidesByLine` replaces the indent guide.
      expect(rows[2]!.levels, isEmpty);
      expect(rows[2]!.bracketGuides, hasLength(1));
      final BracketGuide guide = rows[2]!.bracketGuides.single;
      expect(guide.vertical, isTrue);
      expect(guide.visibleColumn, 1);
      expect(guide.level, 0);
      expect(guide.active, isFalse);
      expect(guide.color, _palette.inactive[0]);
      expect(
        rows.containsKey(1),
        isFalse,
        reason: 'opener row has no vertical guide',
      );

      final List<_RecordedLine> lines = _paintLayout(layout);
      expect(lines, hasLength(1));
      expect(lines.single.p1.dx, _visibleColumnX(layout, 2, 1));
      expect(lines.single.p1.dy, 20, reason: 'row 2 top');
      expect(lines.single.p2.dy, 40, reason: 'row 2 bottom');
      expect(_argb(lines.single.paint.color), _argb(_palette.inactive[0]));
    });

    test('bracketPairs active draws only the active bracket pair', () {
      final _GuideLayout layout = _layout(
        '{\n  [\n    x\n  ]\n}',
        bracketPairs: MonacoBracketGuideMode.active,
        bracketPairsHorizontal: MonacoBracketGuideMode.off,
        indentation: false,
        // Caret strictly inside both pairs → innermost (`[]`) is active.
        selection: Range(3, 5, 3, 5),
      );
      final Map<int, IndentGuideRow> rows = _rowsByLine(layout);
      // Only the active `[]` (nesting level 1) is drawn: its vertical guide is
      // on line 3 at the `[` column (3).
      expect(rows[3]!.bracketGuides, hasLength(1));
      final BracketGuide guide = rows[3]!.bracketGuides.single;
      expect(guide.visibleColumn, 3);
      expect(guide.active, isTrue);
      expect(guide.level, 1);
      expect(guide.color, _palette.active[1]);
      for (final int line in <int>[1, 2, 4, 5]) {
        expect(
          rows[line]?.bracketGuides ?? const <BracketGuide>[],
          isEmpty,
          reason: 'the inactive outer {} must not be drawn on line $line',
        );
      }
      final List<_RecordedLine> lines = _paintLayout(layout);
      expect(lines, hasLength(1));
      expect(lines.single.p1.dx, _visibleColumnX(layout, 3, 3));
      expect(_argb(lines.single.paint.color), _argb(_palette.active[1]));
    });

    test(
      'bracketPairs active with the caret outside every pair draws nothing',
      () {
        final _GuideLayout layout = _layout(
          '{\n  foo\n}',
          bracketPairs: MonacoBracketGuideMode.active,
          bracketPairsHorizontal: MonacoBracketGuideMode.all,
          selection: Range(1, 1, 1, 1),
        );
        expect(
          layout.rows.every((IndentGuideRow r) => r.bracketGuides.isEmpty),
          isTrue,
        );
        // The indent guide is back because no bracket guide replaces it.
        expect(_rowsByLine(layout)[2]!.levels, <int>[1]);
      },
    );

    test('bracketPairs all with the caret inside makes that pair active while '
        'inactive pairs stay visible', () {
      final _GuideLayout layout = _layout(
        '{\n  [\n    x\n  ]\n}',
        bracketPairs: MonacoBracketGuideMode.all,
        bracketPairsHorizontal: MonacoBracketGuideMode.off,
        selection: Range(3, 5, 3, 5),
      );
      final Map<int, IndentGuideRow> rows = _rowsByLine(layout);
      // `{}` (level 0, inactive): vertical on lines 2, 3, 4 at column 1.
      for (final int line in <int>[2, 3, 4]) {
        final BracketGuide outer = rows[line]!.bracketGuides.firstWhere(
          (BracketGuide g) => g.visibleColumn == 1,
        );
        expect(outer.active, isFalse);
        expect(outer.color, _palette.inactive[0]);
      }
      // `[]` (level 1, active): vertical only on line 3 at column 3.
      expect(rows[2]!.bracketGuides, hasLength(1));
      expect(rows[4]!.bracketGuides, hasLength(1));
      expect(rows[3]!.bracketGuides, hasLength(2));
      final BracketGuide inner = rows[3]!.bracketGuides.firstWhere(
        (BracketGuide g) => g.visibleColumn == 3,
      );
      expect(inner.active, isTrue);
      expect(inner.color, _palette.active[1]);

      final List<_RecordedLine> lines = _paintLayout(layout);
      expect(_verticals(layout, lines, 2), hasLength(1));
      expect(_verticals(layout, lines, 3), hasLength(2));
      expect(_verticals(layout, lines, 4), hasLength(1));
      expect(
        _verticals(layout, lines, 3).map((l) => _argb(l.paint.color)).toList(),
        <int>[_argb(_palette.inactive[0]), _argb(_palette.active[1])],
      );
    });

    test('moving the caret to a surrounding pair moves the active colour', () {
      // Caret on line 2, column 2: strictly inside `{}` but before the `[` on
      // the same line (`position.column <= range.startColumn` is not inside the
      // inner pair, `Range.strictContainsPosition`).
      final _GuideLayout layout = _layout(
        '{\n  [\n    x\n  ]\n}',
        bracketPairs: MonacoBracketGuideMode.all,
        bracketPairsHorizontal: MonacoBracketGuideMode.off,
        selection: Range(2, 2, 2, 2),
      );
      final Map<int, IndentGuideRow> rows = _rowsByLine(layout);
      final BracketGuide outerOnRow2 = rows[2]!.bracketGuides.single;
      expect(outerOnRow2.visibleColumn, 1);
      expect(outerOnRow2.active, isTrue);
      expect(outerOnRow2.color, _palette.active[0]);
      final BracketGuide innerOnRow3 = rows[3]!.bracketGuides.firstWhere(
        (BracketGuide g) => g.visibleColumn == 3,
      );
      expect(innerOnRow3.active, isFalse);
      expect(innerOnRow3.color, _palette.inactive[1]);
    });
  });

  group('bracketPairsHorizontal: top/bottom lines, single-line pairs', () {
    // `if (x) {`:
    //   `(` col 4, `)` col 6 (single-line pair, not active when the caret is in
    //   the block), `{` col 8.
    const String text = 'if (x) {\n  foo\n}';

    test('active: horizontal start line for the active pair, none for off', () {
      final _GuideLayout active = _layout(
        text,
        bracketPairs: MonacoBracketGuideMode.all,
        bracketPairsHorizontal: MonacoBracketGuideMode.active,
        selection: Range(2, 3, 2, 3),
      );
      final List<_RecordedLine> activeLines = _paintLayout(active);
      // Line 1: the active `{}` block's start horizontal from the guide column
      // (1) to the opening bracket start column (8). `()` is inactive → no
      // underline.
      final List<_RecordedLine> row1Horizontals = _horizontals(
        active,
        activeLines,
        1,
      );
      expect(row1Horizontals, hasLength(1));
      expect(row1Horizontals.single.p1.dx, _columnX(active, 1, 1));
      expect(row1Horizontals.single.p2.dx, _columnX(active, 1, 8));
      // `endColumn` is the model column 8, the opening bracket start.
      expect(row1Horizontals.single.p1.dy, 19.5, reason: 'bottom of row 1');
      expect(
        _argb(row1Horizontals.single.paint.color),
        _argb(_palette.active[0]),
      );
      // Line 2: vertical at the guide column (1).
      expect(_verticals(active, activeLines, 2), hasLength(1));
      expect(
        _verticals(active, activeLines, 2).single.p1.dx,
        _visibleColumnX(active, 2, 1),
      );
      expect(
        _argb(_verticals(active, activeLines, 2).single.paint.color),
        _argb(_palette.active[0]),
      );
      // No end horizontal: closing `}` starts at the guide column.
      expect(_horizontals(active, activeLines, 3), isEmpty);

      final _GuideLayout off = _layout(
        text,
        bracketPairs: MonacoBracketGuideMode.all,
        bracketPairsHorizontal: MonacoBracketGuideMode.off,
        selection: Range(2, 3, 2, 3),
      );
      final List<_RecordedLine> offLines = _paintLayout(off);
      expect(
        offLines.every(_isVertical),
        isTrue,
        reason: 'no horizontal guides',
      );
      expect(offLines, hasLength(1));
    });

    test('all: single-line pair underline and the block horizontal both draw', () {
      // Caret outside every pair (line 1, column 1) → no active pair, so both
      // the single-line `()` underline and the `{}` start horizontal are drawn
      // in the inactive palette.
      final _GuideLayout layout = _layout(
        text,
        bracketPairs: MonacoBracketGuideMode.all,
        bracketPairsHorizontal: MonacoBracketGuideMode.all,
        selection: Range(1, 1, 1, 1),
      );
      final List<_RecordedLine> lines = _paintLayout(layout);
      final List<_RecordedLine> row1Horizontals = _horizontals(
        layout,
        lines,
        1,
      );
      expect(row1Horizontals, hasLength(2));
      // `()` underline: opening bracket at column 4 → opening end column 5,
      // closing bracket at column 6 (`IndentGuide(-1, openEnd, ..., endColumn)`).
      final _RecordedLine underline = row1Horizontals.firstWhere(
        (l) => l.p1.dx == _columnX(layout, 1, 5),
      );
      expect(underline.p2.dx, _columnX(layout, 1, 6));
      expect(underline.p1.dy, 19.5);
      expect(_argb(underline.paint.color), _argb(_palette.inactive[0]));
      // `{}` start horizontal: guide column 1 → opening bracket start column 8.
      final _RecordedLine blockStart = row1Horizontals.firstWhere(
        (l) => l.p1.dx == _columnX(layout, 1, 1),
      );
      expect(blockStart.p2.dx, _columnX(layout, 1, 8));
      expect(_argb(blockStart.paint.color), _argb(_palette.inactive[0]));
      // Vertical on row 2 at visible column 1 (the `{` column on line 1).
      expect(_verticals(layout, lines, 2), hasLength(1));
      expect(
        _verticals(layout, lines, 2).single.p1.dx,
        _visibleColumnX(layout, 2, 1),
      );
    });

    test('a single-line pair alone (bracketPairs active, caret inside it) '
        'draws its underline only', () {
      final _GuideLayout layout = _layout(
        'foo(a, b)',
        bracketPairs: MonacoBracketGuideMode.active,
        bracketPairsHorizontal: MonacoBracketGuideMode.active,
        selection: Range(1, 5, 1, 5), // inside `()`
      );
      expect(layout.rows, hasLength(1));
      final BracketGuide guide = layout.rows.single.bracketGuides.single;
      expect(guide.horizontal, isTrue);
      expect(guide.vertical, isFalse);
      expect(guide.column, 5, reason: 'opening bracket end column');
      expect(guide.endColumn, 9, reason: 'closing bracket start column');
      expect(guide.active, isTrue);
      expect(guide.color, _palette.active[0]);
      final List<_RecordedLine> lines = _paintLayout(layout);
      expect(lines, hasLength(1));
      expect(lines.single.p1.dx, _columnX(layout, 1, 5));
      expect(lines.single.p2.dx, _columnX(layout, 1, 9));
      expect(lines.single.p1.dy, 20 - 0.5, reason: 'bottom edge of row 1');
      expect(_argb(lines.single.paint.color), _argb(_palette.active[0]));

      // horizontal off → no guides at all for a single-line pair.
      final _GuideLayout off = _layout(
        'foo(a, b)',
        bracketPairs: MonacoBracketGuideMode.active,
        bracketPairsHorizontal: MonacoBracketGuideMode.off,
        selection: Range(1, 5, 1, 5),
      );
      expect(off.rows, isEmpty);
    });
  });

  group('active bracket pair highlight + colour slots', () {
    const String text = '{\n  [\n    x\n  ]\n}';

    test('highlightActiveBracketPair on uses activeBackgroundN, off uses '
        'backgroundN for the same active pair', () {
      final _GuideLayout on = _layout(
        text,
        bracketPairs: MonacoBracketGuideMode.all,
        bracketPairsHorizontal: MonacoBracketGuideMode.off,
        selection: Range(3, 5, 3, 5),
      );
      final _GuideLayout off = _layout(
        text,
        bracketPairs: MonacoBracketGuideMode.all,
        bracketPairsHorizontal: MonacoBracketGuideMode.off,
        highlightActiveBracketPair: false,
        selection: Range(3, 5, 3, 5),
      );
      final BracketGuide onInner = _rowsByLine(
        on,
      )[3]!.bracketGuides.firstWhere((BracketGuide g) => g.visibleColumn == 3);
      final BracketGuide offInner = _rowsByLine(
        off,
      )[3]!.bracketGuides.firstWhere((BracketGuide g) => g.visibleColumn == 3);
      // The active pair is still the active pair; only the colour changes.
      expect(onInner.active, isTrue);
      expect(offInner.active, isTrue);
      expect(onInner.color, _palette.active[1]);
      expect(offInner.color, _palette.inactive[1]);
      // Inactive pairs keep the inactive palette in both cases.
      final BracketGuide offOuter = _rowsByLine(off)[2]!.bracketGuides.single;
      expect(offOuter.color, _palette.inactive[0]);
    });

    test('nesting colour slot uses nestingLevel; independentColorPoolPerBracketType '
        'uses the equal-bracket-type level', () {
      final _GuideLayout slots = _layout(
        text,
        bracketPairs: MonacoBracketGuideMode.all,
        bracketPairsHorizontal: MonacoBracketGuideMode.off,
        selection: Range(3, 5, 3, 5),
      );
      final BracketGuide inner = _rowsByLine(
        slots,
      )[3]!.bracketGuides.firstWhere((BracketGuide g) => g.visibleColumn == 3);
      expect(inner.level, 1);
      expect(inner.color, _palette.active[1]);

      final _GuideLayout independent = _layout(
        text,
        bracketPairs: MonacoBracketGuideMode.all,
        bracketPairsHorizontal: MonacoBracketGuideMode.off,
        independentColorPoolPerBracketType: true,
        selection: Range(3, 5, 3, 5),
      );
      final BracketGuide independentInner = _rowsByLine(
        independent,
      )[3]!.bracketGuides.firstWhere((BracketGuide g) => g.visibleColumn == 3);
      // `[` has no enclosing `[`, so its equal-type level is 0 (slot 0) rather
      // than the total nesting level 1.
      expect(independentInner.level, 0);
      expect(independentInner.color, _palette.active[0]);
    });

    test('built-in themes resolve foreground1..3 and cycle over three slots', () {
      // `editorBracketHighlight.foreground4..6` are transparent defaults, so
      // the resolved palette has three slots; the guide background defaults are
      // transparent too → bracket foreground at 30% alpha (inactive) / opaque
      // (active) (`indentGuides.ts:281-310`).
      final BracketGuideColorPalette light = resolveBracketGuidePalette(
        SemiCodeTheme.vs.themeColors,
        isDark: false,
      );
      expect(light.length, 3);
      expect(light.active.map(_argb).toList(), <int>[
        0xFF0431FA,
        0xFF319331,
        0xFF7B3814,
      ]);
      expect(light.inactive[0], const Color(0xFF0431FA).withValues(alpha: 0.3));

      final BracketGuideColorPalette dark = resolveBracketGuidePalette(
        SemiCodeTheme.vsDark.themeColors,
        isDark: true,
      );
      expect(dark.length, 3);
      expect(dark.active.map(_argb).toList(), <int>[
        0xFFFFD700,
        0xFFDA70D6,
        0xFF179FFF,
      ]);
      // High-contrast dark: foreground3's registered default is #87CEFA and the
      // captured theme table already carries it.
      final BracketGuideColorPalette hcDark = resolveBracketGuidePalette(
        SemiCodeTheme.hcBlack.themeColors,
        isDark: true,
        isHighContrast: true,
      );
      expect(_argb(hcDark.active[2]), 0xFF87CEFA);

      // Missing keys fall back to the registered defaults for the base theme
      // (a theme table without any bracket colour still yields the defaults).
      final BracketGuideColorPalette fallback = resolveBracketGuidePalette(
        const <String, int>{},
        isDark: true,
      );
      expect(fallback.active.map(_argb).toList(), <int>[
        0xFFFFD700,
        0xFFDA70D6,
        0xFF179FFF,
      ]);
    });

    test('theme palette: guide background wins, then bracket foreground at 30% '
        'alpha; transparent slots are dropped', () {
      // Only foreground1 is transparent in the built-in themes; slot 3..6
      // (index 2..5) fall back to the registered light defaults when the theme
      // table omits them.
      final BracketGuideColorPalette resolved = resolveBracketGuidePalette(
        const <String, int>{
          'editorBracketPairGuide.background1': 0xFF010203,
          'editorBracketPairGuide.activeBackground1': 0xFF040506,
          'editorBracketHighlight.foreground1': 0xFF111111,
          'editorBracketHighlight.foreground2': 0xFF222222,
        },
        isDark: false,
      );
      expect(resolved.inactive[0], const Color(0xFF010203));
      expect(resolved.active[0], const Color(0xFF040506));
      // Slot 2: no guide colour → foreground2 at 30% alpha (inactive),
      // foreground2 opaque (active).
      expect(
        resolved.inactive[1],
        const Color(0xFF222222).withValues(alpha: 0.3),
      );
      expect(resolved.active[1], const Color(0xFF222222));
      // Slot 3: foreground3 omitted → registered light default 0xFF7B3814.
      expect(resolved.active[2], const Color(0xFF7B3814));
      // The built-in `vs`-like table already carries foreground3, so only the
      // three registered foreground colours contribute.
      expect(resolved.length, 3);

      // A fully transparent foreground1 with no guide override drops slot 1;
      // foreground4..6 are transparent in every base theme.
      final BracketGuideColorPalette sparse = resolveBracketGuidePalette(
        const <String, int>{
          'editorBracketHighlight.foreground1': 0x00000000,
          'editorBracketHighlight.foreground2': 0xFF222222,
          'editorBracketHighlight.foreground3': 0xFF333333,
          'editorBracketHighlight.foreground4': 0x00000000,
          'editorBracketHighlight.foreground5': 0x00000000,
          'editorBracketHighlight.foreground6': 0x00000000,
        },
        isDark: false,
      );
      expect(sparse.length, 2, reason: 'slots 2 and 3 only');
      expect(sparse.active[0], const Color(0xFF222222));
      expect(
        sparse.inactive[0],
        const Color(0xFF222222).withValues(alpha: 0.3),
      );
    });
  });

  group('indentation guides vs bracket guides', () {
    // 2-space block: indent guides at column 1 everywhere; bracket guide at
    // column 3 on line 2 (`{` column 10 → guide column 3) — different columns.
    const String text = '  if (x) {\n    foo\n  }';

    test('highlightActiveIndentation on suppresses the active indent on lines '
        'with bracket guides; always keeps it; off never highlights', () {
      Map<int, IndentGuideRow> rowsFor(MonacoHighlightActiveIndentation mode) =>
          _rowsByLine(
            _layout(
              text,
              bracketPairs: MonacoBracketGuideMode.all,
              bracketPairsHorizontal: MonacoBracketGuideMode.active,
              highlightActiveIndentation: mode,
              selection: Range(2, 5, 2, 5),
            ),
          );

      final Map<int, IndentGuideRow> on = rowsFor(
        MonacoHighlightActiveIndentation.on,
      );
      // Line 1 carries the block's start horizontal guide (guide column 1 → the
      // `{` at column 10), line 2 the vertical guide at column 3.
      expect(on[1]!.bracketGuides, hasLength(1));
      expect(on[1]!.bracketGuides.single.horizontal, isTrue);
      expect(on[1]!.bracketGuides.single.visibleColumn, 3);
      expect(
        on[1]!.bracketGuides.single.endColumn,
        10,
        reason: 'opening bracket start',
      );
      expect(on[2]!.bracketGuides, hasLength(1));
      expect(on[2]!.bracketGuides.single.vertical, isTrue);
      expect(on[2]!.bracketGuides.single.visibleColumn, 3);
      // Active indent guide computed by computeSimpleIndentGuides, then removed
      // by the merge because the rows carry bracket guides.
      expect(on[1]!.activeLevel, isNull);
      expect(on[2]!.activeLevel, isNull);
      // Line 3 has no bracket guides → its active indent guide survives.
      expect(on[3]!.bracketGuides, isEmpty);
      expect(on[3]!.activeLevel, 1);
      // Indent guides at column 1 stay on lines 1 and 2 (the bracket guide is
      // at column 3, a different column).
      expect(on[1]!.levels, <int>[1]);
      expect(on[2]!.levels, <int>[1]);

      final Map<int, IndentGuideRow> always = rowsFor(
        MonacoHighlightActiveIndentation.always,
      );
      expect(always[1]!.activeLevel, 1);
      expect(always[2]!.activeLevel, 1);
      expect(always[3]!.activeLevel, 1);
      expect(always[2]!.levels, <int>[1]);

      final Map<int, IndentGuideRow> off = rowsFor(
        MonacoHighlightActiveIndentation.off,
      );
      expect(off[1]!.activeLevel, isNull);
      expect(off[2]!.activeLevel, isNull);
      expect(off[3]!.activeLevel, isNull);

      // Paint: on → line 2 has the plain indent guide (column 1, colour
      // 0xFFCCCCCC) and the active bracket guide (column 3, active slot 0).
      final _GuideLayout onLayout = _layout(
        text,
        bracketPairs: MonacoBracketGuideMode.all,
        bracketPairsHorizontal: MonacoBracketGuideMode.active,
        selection: Range(2, 5, 2, 5),
      );
      final List<_RecordedLine> onLines = _paintLayout(onLayout);
      final List<_RecordedLine> row2Verticals = _verticals(
        onLayout,
        onLines,
        2,
      );
      expect(row2Verticals, hasLength(2));
      expect(row2Verticals[0].p1.dx, _visibleColumnX(onLayout, 2, 1));
      expect(_argb(row2Verticals[0].paint.color), _argb(_indentInactive));
      expect(row2Verticals[1].p1.dx, _visibleColumnX(onLayout, 2, 3));
      expect(_argb(row2Verticals[1].paint.color), _argb(_palette.active[0]));
      // Line 1: indent guide at column 1 is active (the bracket horizontal is
      // at column 3 → visibleColumn 3, so it does not replace the column-1
      // indent guide) — but active highlighting is suppressed (on).
      final List<_RecordedLine> row1Verticals = _verticals(
        onLayout,
        onLines,
        1,
      );
      expect(row1Verticals, hasLength(1));
      expect(_argb(row1Verticals.single.paint.color), _argb(_indentInactive));
      expect(_horizontals(onLayout, onLines, 1), hasLength(1));

      final _GuideLayout alwaysLayout = _layout(
        text,
        bracketPairs: MonacoBracketGuideMode.all,
        bracketPairsHorizontal: MonacoBracketGuideMode.active,
        highlightActiveIndentation: MonacoHighlightActiveIndentation.always,
        selection: Range(2, 5, 2, 5),
      );
      final List<_RecordedLine> alwaysLines = _paintLayout(alwaysLayout);
      expect(
        _argb(_verticals(alwaysLayout, alwaysLines, 2)[0].paint.color),
        _argb(_indentActive),
      );
      expect(
        _argb(_verticals(alwaysLayout, alwaysLines, 1).single.paint.color),
        _argb(_indentActive),
      );
    });

    test('a vertical bracket guide at the same column replaces the indent guide '
        '(even with highlightActiveIndentation always)', () {
      // 4-space indent → indent guide at column 1; block at column 1 → bracket
      // vertical at column 1 too on line 2.
      final _GuideLayout layout = _layout(
        '{\n    foo\n}',
        bracketPairs: MonacoBracketGuideMode.all,
        bracketPairsHorizontal: MonacoBracketGuideMode.off,
        highlightActiveIndentation: MonacoHighlightActiveIndentation.always,
        selection: Range(2, 5, 2, 5),
      );
      final Map<int, IndentGuideRow> rows = _rowsByLine(layout);
      // Upstream: `!peeked || peeked.visibleColumn !== indentGuide ||
      // peeked.horizontalLine` → a vertical bracket at the indent column means
      // no indent guide is pushed, so the active indent disappears too.
      expect(rows[2]!.levels, isEmpty);
      expect(rows[2]!.activeLevel, isNull);
      expect(rows[2]!.bracketGuides, hasLength(1));
      expect(rows[2]!.bracketGuides.single.visibleColumn, 1);
    });

    test(
      'indentation false keeps bracket guides and drops all indent guides',
      () {
        // 8-space body: indent guides at columns 1 and 5; bracket vertical at
        // column 1 replaces column 1, leaving only the column-5 indent guide.
        const String body = 'if (x) {\n        foo\n}';
        final _GuideLayout withIndent = _layout(
          body,
          bracketPairs: MonacoBracketGuideMode.all,
          bracketPairsHorizontal: MonacoBracketGuideMode.off,
          selection: Range(2, 5, 2, 5),
        );
        final Map<int, IndentGuideRow> withRows = _rowsByLine(withIndent);
        expect(withRows[2]!.levels, <int>[5]);
        expect(withRows[2]!.activeLevel, isNull);
        final List<_RecordedLine> withLines = _paintLayout(withIndent);
        expect(_verticals(withIndent, withLines, 2), hasLength(2));
        expect(
          _argb(_verticals(withIndent, withLines, 2)[0].paint.color),
          _argb(_palette.active[0]),
        );
        expect(
          _argb(_verticals(withIndent, withLines, 2)[1].paint.color),
          _argb(_indentInactive),
        );

        final _GuideLayout noIndent = _layout(
          body,
          bracketPairs: MonacoBracketGuideMode.all,
          bracketPairsHorizontal: MonacoBracketGuideMode.off,
          indentation: false,
          selection: Range(2, 5, 2, 5),
        );
        final Map<int, IndentGuideRow> noRows = _rowsByLine(noIndent);
        expect(noRows.keys, <int>[2], reason: 'only rows with bracket guides');
        expect(noRows[2]!.levels, isEmpty);
        final List<_RecordedLine> noLines = _paintLayout(noIndent);
        expect(noLines, hasLength(1));
        expect(noLines.single.p1.dx, _visibleColumnX(noIndent, 2, 1));
        expect(_argb(noLines.single.paint.color), _argb(_palette.active[0]));
      },
    );
  });

  group('unpaired brackets and out-of-view pairs', () {
    test(
      'unmatched closing brackets and unclosed openers produce no guide',
      () {
        final _GuideLayout unmatched = _layout('foo) bar]');
        expect(unmatched.rows, isEmpty);

        final _GuideLayout unclosed = _layout('{\n  foo');
        final Map<int, IndentGuideRow> unclosedRows = _rowsByLine(unclosed);
        // Only the indent guide of line 2; the unclosed `{` never draws.
        expect(unclosedRows.keys, <int>[2]);
        expect(unclosedRows[2]!.bracketGuides, isEmpty);
        expect(unclosedRows[2]!.levels, <int>[1]);

        // An unclosed outer opener still nests the closed inner pair: `[]` is
        // closed and gets its guide; `{` is not closed and gets none.
        final _GuideLayout mixed = _layout('{\n  [\n    x\n  ]\n');
        final Map<int, IndentGuideRow> mixedRows = _rowsByLine(mixed);
        expect(mixedRows[3]!.bracketGuides, hasLength(1));
        final BracketGuide inner = mixedRows[3]!.bracketGuides.single;
        expect(inner.visibleColumn, 3);
        expect(inner.level, 1, reason: 'the unclosed `{` still encloses `[]`');
        for (final int line in <int>[2, 4]) {
          expect(mixedRows[line]!.bracketGuides, isEmpty, reason: 'line $line');
        }
      },
    );

    test('pairs outside the visible range are not drawn; a pair spanning the '
        'viewport draws on each visible row', () {
      // 21 lines: `{` line 1, `  a` line 2, `}` line 3, filler lines 4..18,
      // a second `[`/`]` block on lines 19..21.
      final List<String> lines = <String>[
        '{',
        '  a',
        '}',
        for (int i = 4; i <= 18; i++) 'x',
        '[',
        '  b',
        ']',
      ];
      final String text = lines.join('\n');
      expect(lines.length, 21);

      // Lines 8..12 are filler only → no pairs intersect the range.
      final _GuideLayout middle = _layout(
        text,
        firstVisibleLine: 8,
        lastVisibleLine: 12,
      );
      expect(middle.rows, isEmpty);

      // Lines 1..2: only the `{}` block. Its vertical guide sits on line 2 at
      // column 1 (the opener line's vertical is dropped by the wrapper).
      final _GuideLayout top = _layout(
        text,
        firstVisibleLine: 1,
        lastVisibleLine: 2,
      );
      expect(_rowsByLine(top)[2]!.bracketGuides, hasLength(1));
      expect(_rowsByLine(top)[2]!.bracketGuides.single.visibleColumn, 1);
      expect(_rowsByLine(top).containsKey(1), isFalse);

      // A pair spanning the whole viewport: lines 1..21, visible 8..12 →
      // vertical guide at column 1 on every visible row (the query's
      // `visibleEndLineNumber + 1` makes the last visible row included).
      final _GuideLayout spanning = _layout(
        '{\n${List<String>.filled(18, '  x').join('\n')}\n}',
        firstVisibleLine: 8,
        lastVisibleLine: 12,
      );
      final List<_RecordedLine> spanLines = _paintLayout(spanning);
      for (final int row in <int>[8, 9, 10, 11, 12]) {
        final List<_RecordedLine> verticals = _verticals(
          spanning,
          spanLines,
          row,
        );
        expect(verticals, hasLength(1), reason: 'row $row');
        expect(verticals.single.p1.dx, _visibleColumnX(spanning, row, 1));
        expect(
          _argb(verticals.single.paint.color),
          _argb(_palette.inactive[0]),
        );
      }
      expect(spanLines, hasLength(5));
    });

    test('a closing bracket line with text before the closing bracket gets a '
        'vertical guide on the closing line and a bottom horizontal', () {
      // `|x}` on line 3: `hasTextBeforeClosingBracket` → vertical guide runs
      // through the closing line and the end horizontal is at the bottom
      // (`top: false → border-bottom`), from the guide column to the `}` at
      // column 4.
      final _GuideLayout layout = _layout(
        '{\n  foo\n  x }',
        bracketPairs: MonacoBracketGuideMode.all,
        bracketPairsHorizontal: MonacoBracketGuideMode.all,
        selection: Range(2, 3, 2, 3),
      );
      final List<_RecordedLine> lines = _paintLayout(layout);
      // Rows 1..3: line 1 has no vertical (opener), line 2 vertical col 1,
      // line 3 vertical col 1 + bottom horizontal.
      expect(_verticals(layout, lines, 2), hasLength(1));
      expect(_verticals(layout, lines, 3), hasLength(1));
      expect(
        _verticals(layout, lines, 3).single.p1.dx,
        _visibleColumnX(layout, 3, 1),
      );
      final List<_RecordedLine> row3Horizontals = _horizontals(
        layout,
        lines,
        3,
      );
      expect(row3Horizontals, hasLength(1));
      // Bottom edge of row 3: top 40 + height 20 - 0.5 = 59.5.
      expect(row3Horizontals.single.p1.dy, 59.5);
      expect(row3Horizontals.single.p1.dx, _columnX(layout, 3, 1));
      expect(row3Horizontals.single.p2.dx, _columnX(layout, 3, 5));
      expect(
        _argb(row3Horizontals.single.paint.color),
        _argb(_palette.active[0]),
      );
      // The start horizontal (line 1): `{` at column 1 == guide column → none.
      expect(_horizontals(layout, lines, 1), isEmpty);
    });
  });

  // -------------------------------------------------------------------------
  // Mounted SemiCodeEditor: option values, live repaint, language switch
  // -------------------------------------------------------------------------
  group('SemiCodeEditor bracket-pair guide wiring', () {
    testWidgets('live option changes repaint: all/active/off, horizontal '
        'modes, highlightActiveBracketPair and cursor-driven active pair', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'if (x) {\n  foo\n}',
        languageId: 'guideslang',
        languageConfigurations: _guidesRegistry(),
        options: MonacoEditorOptions(
          detectIndentation: false,
          tabSize: 4,
          bracketPairs: MonacoBracketGuideMode.all,
          bracketPairsHorizontal: MonacoBracketGuideMode.all,
        ),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(2, 3, 2, 3)]);
      await _mount(
        tester,
        SemiCodeEditor(controller: controller, theme: _guideTheme()),
      );

      EditorLayerGeometry g() => _underlayStack(tester).geometry;
      List<_RecordedLine> verticalOn(List<_RecordedLine> lines, int row) =>
          <_RecordedLine>[
            for (final _RecordedLine line in lines)
              if (_isVertical(line) &&
                  (line.p1.dy / g().lineHeight).floor() + 1 == row)
                line,
          ]..sort((a, b) => a.p1.dx.compareTo(b.p1.dx));
      List<_RecordedLine> horizontalOn(List<_RecordedLine> lines, int row) =>
          <_RecordedLine>[
            for (final _RecordedLine line in lines)
              if (_isHorizontal(line) &&
                  (line.p1.dy / g().lineHeight).floor() + 1 == row)
                line,
          ]..sort((a, b) => a.p1.dx.compareTo(b.p1.dx));

      // Initial: cursor in `{}` → active. `{}` start horizontal (col 1 → 8) and
      // row-2 vertical (col 1) use the active slot 0 colour; the inactive `()`
      // underline (open-end col 5 → close col 6) uses the inactive slot 0.
      List<_RecordedLine> lines = _paintMountedGuides(tester);
      expect(lines, hasLength(3), reason: 'two horizontals + one vertical');
      expect(horizontalOn(lines, 1), hasLength(2));
      expect(horizontalOn(lines, 1)[0].p2.dx, g().columnLeft(8, lineNumber: 1));
      expect(
        _argb(horizontalOn(lines, 1)[0].paint.color),
        _argb(_bracketActive0),
      );
      expect(horizontalOn(lines, 1)[1].p1.dx, g().columnLeft(5, lineNumber: 1));
      expect(horizontalOn(lines, 1)[1].p2.dx, g().columnLeft(6, lineNumber: 1));
      expect(
        _argb(horizontalOn(lines, 1)[1].paint.color),
        _argb(_bracketInactive0),
      );
      expect(verticalOn(lines, 2), hasLength(1));
      expect(
        verticalOn(lines, 2).single.p1.dx,
        g().columnLeft(1, lineNumber: 2) + 0.5,
      );
      expect(
        _argb(verticalOn(lines, 2).single.paint.color),
        _argb(_bracketActive0),
      );
      // The column-1 indent guide on row 2 is replaced by the vertical bracket
      // guide; no other indent guide is painted.
      expect(
        lines.where((l) => _argb(l.paint.color) == _argb(_indentInactive)),
        isEmpty,
      );
      expect(
        lines.where((l) => _argb(l.paint.color) == _argb(_indentActive)),
        isEmpty,
      );

      // bracketPairs → active, horizontal → active: only the active `{}`; the
      // single-line `()` underline is gone.
      controller.options = controller.options.copyWith(
        bracketPairs: MonacoBracketGuideMode.active,
        bracketPairsHorizontal: MonacoBracketGuideMode.active,
      );
      await _settle(tester);
      lines = _paintMountedGuides(tester);
      expect(lines, hasLength(2));
      expect(horizontalOn(lines, 1), hasLength(1));
      expect(
        _argb(horizontalOn(lines, 1).single.paint.color),
        _argb(_bracketActive0),
      );
      expect(
        _argb(verticalOn(lines, 2).single.paint.color),
        _argb(_bracketActive0),
      );

      // horizontal → off: vertical only.
      controller.options = controller.options.copyWith(
        bracketPairsHorizontal: MonacoBracketGuideMode.off,
      );
      await _settle(tester);
      lines = _paintMountedGuides(tester);
      expect(lines, hasLength(1));
      expect(verticalOn(lines, 2), hasLength(1));
      expect(_argb(lines.single.paint.color), _argb(_bracketActive0));

      // highlightActiveBracketPair → false: the active pair's guides use the
      // inactive colour; restore horizontal all to see the other pair too.
      controller.options = controller.options.copyWith(
        bracketPairs: MonacoBracketGuideMode.all,
        bracketPairsHorizontal: MonacoBracketGuideMode.all,
        highlightActiveBracketPair: false,
      );
      await _settle(tester);
      lines = _paintMountedGuides(tester);
      expect(lines, hasLength(3));
      for (final _RecordedLine line in lines) {
        expect(
          _argb(line.paint.color),
          _argb(_bracketInactive0),
          reason: 'no active highlight → inactive slot 0 everywhere',
        );
      }

      // Move the cursor inside the single-line `()` (line 1, column 5): the
      // active pair becomes `()`, so its underline is active (slot 0) while
      // the `{}` start horizontal and row-2 vertical are inactive.
      controller.options = controller.options.copyWith(
        highlightActiveBracketPair: true,
      );
      await _settle(tester);
      controller.setSelections(<Selection>[Selection(1, 5, 1, 5)]);
      await _settle(tester);
      lines = _paintMountedGuides(tester);
      expect(lines, hasLength(3));
      final List<_RecordedLine> row1 = horizontalOn(lines, 1);
      expect(row1, hasLength(2));
      expect(
        _argb(
          row1
              .firstWhere((l) => l.p1.dx == g().columnLeft(5, lineNumber: 1))
              .paint
              .color,
        ),
        _argb(_bracketActive0),
      );
      expect(
        _argb(
          row1
              .firstWhere((l) => l.p1.dx == g().columnLeft(1, lineNumber: 1))
              .paint
              .color,
        ),
        _argb(_bracketInactive0),
      );
      expect(
        _argb(verticalOn(lines, 2).single.paint.color),
        _argb(_bracketInactive0),
      );

      // bracketPairs → off: bracket guides vanish; the active indent guide
      // (column 1, active colour) is back on row 2 and no horizontal remains.
      controller.options = controller.options.copyWith(
        bracketPairs: MonacoBracketGuideMode.off,
      );
      await _settle(tester);
      controller.setSelections(<Selection>[Selection(2, 3, 2, 3)]);
      await _settle(tester);
      lines = _paintMountedGuides(tester);
      expect(lines, hasLength(1));
      expect(_argb(lines.single.paint.color), _argb(_indentActive));
      expect(lines.single.p1.dx, g().columnLeft(1, lineNumber: 2) + 0.5);
      expect(lines.every(_isVertical), isTrue);
    });

    testWidgets('indentation off still renders bracket guides; both off removes '
        'the layer', (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'if (x) {\n        foo\n}',
        languageId: 'guideslang',
        languageConfigurations: _guidesRegistry(),
        options: MonacoEditorOptions(
          detectIndentation: false,
          tabSize: 4,
          showIndentGuides: false,
          bracketPairs: MonacoBracketGuideMode.off,
        ),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(2, 5, 2, 5)]);
      await _mount(
        tester,
        SemiCodeEditor(controller: controller, theme: _guideTheme()),
      );
      expect(
        _underlayStack(tester).layers.whereType<EditorIndentGuidesLayer>(),
        isEmpty,
        reason: 'indentation off + bracketPairs off → no guide layer',
      );

      // Turn bracket guides on: the layer is installed even though
      // `editor.guides.indentation` is off (`indentGuides.ts:113-116`).
      controller.options = controller.options.copyWith(
        bracketPairs: MonacoBracketGuideMode.all,
        bracketPairsHorizontal: MonacoBracketGuideMode.off,
      );
      await _settle(tester);
      expect(
        _underlayStack(tester).layers.whereType<EditorIndentGuidesLayer>(),
        hasLength(1),
      );
      final EditorLayerGeometry g = _underlayStack(tester).geometry;
      List<_RecordedLine> lines = _paintMountedGuides(tester);
      // Only the bracket vertical at column 1; no indent guides at all (the
      // 8-space line would show column-5 indent guide when indentation is on).
      expect(lines, hasLength(1));
      expect(lines.single.p1.dx, g.columnLeft(1, lineNumber: 2) + 0.5);
      expect(_argb(lines.single.paint.color), _argb(_bracketActive0));

      // indentation on → column-5 indent guide joins (column 1 is replaced by
      // the bracket guide); active indent highlight is suppressed (default on)
      // because the line has bracket guides.
      controller.options = controller.options.copyWith(showIndentGuides: true);
      await _settle(tester);
      lines = _paintMountedGuides(tester);
      expect(lines, hasLength(2));
      lines.sort((a, b) => a.p1.dx.compareTo(b.p1.dx));
      expect(lines[0].p1.dx, g.columnLeft(1, lineNumber: 2) + 0.5);
      expect(_argb(lines[0].paint.color), _argb(_bracketActive0));
      expect(lines[1].p1.dx, g.columnLeft(5, lineNumber: 2) + 0.5);
      expect(_argb(lines[1].paint.color), _argb(_indentInactive));

      // Both off → layer removed again.
      controller.options = controller.options.copyWith(
        showIndentGuides: false,
        bracketPairs: MonacoBracketGuideMode.off,
      );
      await _settle(tester);
      expect(
        _underlayStack(tester).layers.whereType<EditorIndentGuidesLayer>(),
        isEmpty,
      );
    });

    testWidgets('bracketPairColorization off does not affect guides; '
        'independentColorPoolPerBracketType changes the nested guide slot', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: '{\n  [\n    x\n  ]\n}',
        languageId: 'guideslang',
        languageConfigurations: _guidesRegistry(),
        options: MonacoEditorOptions(
          detectIndentation: false,
          tabSize: 4,
          bracketPairs: MonacoBracketGuideMode.all,
          bracketPairsHorizontal: MonacoBracketGuideMode.off,
          bracketPairColorization: false,
        ),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(3, 5, 3, 5)]);
      await _mount(
        tester,
        SemiCodeEditor(controller: controller, theme: _guideTheme()),
      );
      List<_RecordedLine> lines = _paintMountedGuides(tester);
      // Row 2: `{}` at column 1. Row 3: `{}` at column 1 + active `[]` at
      // column 3. Row 4: `{}` at column 1.
      final EditorLayerGeometry g = _underlayStack(tester).geometry;
      List<_RecordedLine> onRow(int row) => <_RecordedLine>[
        for (final _RecordedLine line in lines)
          if (_isVertical(line) &&
              (line.p1.dy / g.lineHeight).floor() + 1 == row)
            line,
      ]..sort((a, b) => a.p1.dx.compareTo(b.p1.dx));
      expect(onRow(2), hasLength(1));
      expect(onRow(3), hasLength(2));
      expect(onRow(4), hasLength(1));
      expect(_argb(onRow(3)[0].paint.color), _argb(_bracketInactive0));
      expect(
        _argb(onRow(3)[1].paint.color),
        _argb(_bracketActive1),
        reason: 'nesting level 1 → slot 1',
      );
      // Colorization off: no token colours, but guides are still painted.
      expect(lines, hasLength(4));

      // independentColorPoolPerBracketType → the inner `[]` uses its own
      // bracket type's level 0 (slot 0).
      controller.options = controller.options.copyWith(
        independentColorPoolPerBracketType: true,
      );
      await _settle(tester);
      lines = _paintMountedGuides(tester);
      expect(onRow(3), hasLength(2));
      expect(_argb(onRow(3)[1].paint.color), _argb(_bracketActive0));
      expect(lines, hasLength(4));
    });

    testWidgets('switching language and changing the language configuration '
        'refresh the guides', (WidgetTester tester) async {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()
            ..register(
              'bracketsA',
              const LanguageConfiguration(
                brackets: <CharacterPair>[CharacterPair('{', '}')],
              ),
            )
            ..register(
              'bracketsB',
              const LanguageConfiguration(
                brackets: <CharacterPair>[
                  CharacterPair('{', '}'),
                  CharacterPair('[', ']'),
                ],
              ),
            );
      final MonacoEditorController controller = MonacoEditorController(
        text: '{\n  [\n    x\n  ]\n}',
        languageId: 'bracketsA',
        languageConfigurations: registry,
        options: MonacoEditorOptions(
          detectIndentation: false,
          tabSize: 4,
          bracketPairs: MonacoBracketGuideMode.all,
          bracketPairsHorizontal: MonacoBracketGuideMode.off,
        ),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(3, 5, 3, 5)]);
      await _mount(
        tester,
        SemiCodeEditor(controller: controller, theme: _guideTheme()),
      );

      EditorLayerGeometry g() => _underlayStack(tester).geometry;
      Map<int, List<_RecordedLine>> byRow(List<_RecordedLine> lines) {
        final Map<int, List<_RecordedLine>> out = <int, List<_RecordedLine>>{};
        for (final _RecordedLine line in lines) {
          final int row = (line.p1.dy / g().lineHeight).floor() + 1;
          out.putIfAbsent(row, () => <_RecordedLine>[]).add(line);
        }
        return out;
      }

      // bracketsA: only `{}` is configured. Caret inside it → active: rows 2,
      // 3, 4 vertical at column 1 in active slot 0. No `[]` guide.
      List<_RecordedLine> lines = _paintMountedGuides(tester);
      Map<int, List<_RecordedLine>> rows = byRow(lines);
      expect(rows.keys.toSet(), <int>{2, 3, 4});
      for (final int row in <int>[2, 3, 4]) {
        expect(rows[row], hasLength(1), reason: 'row $row');
        expect(
          rows[row]!.single.p1.dx,
          g().columnLeft(1, lineNumber: row) + 0.5,
        );
        expect(_argb(rows[row]!.single.paint.color), _argb(_bracketActive0));
      }

      // bracketsB adds `[]`: now the innermost active pair is `[]` (slot 1),
      // `{}` becomes inactive (slot 0) and gets an extra row-3 vertical at
      // column 3.
      controller.languageId = 'bracketsB';
      await _settle(tester);
      expect(controller.languageConfiguration, isNotNull);
      lines = _paintMountedGuides(tester);
      rows = byRow(lines);
      expect(rows[2], hasLength(1));
      expect(_argb(rows[2]!.single.paint.color), _argb(_bracketInactive0));
      expect(rows[4], hasLength(1));
      expect(_argb(rows[4]!.single.paint.color), _argb(_bracketInactive0));
      expect(rows[3], hasLength(2));
      expect(_argb(rows[3]!.first.paint.color), _argb(_bracketInactive0));
      expect(rows[3]!.last.p1.dx, g().columnLeft(3, lineNumber: 3) + 0.5);
      expect(_argb(rows[3]!.last.paint.color), _argb(_bracketActive1));

      // A higher-priority language-configuration registration removing `[]`
      // (only `{}`) refreshes the guide set through the configuration service
      // event: back to `{}` active, no `[]` guide, no column-3 line.
      final MonacoDisposable override = registry.register(
        'bracketsB',
        const LanguageConfiguration(
          brackets: <CharacterPair>[CharacterPair('{', '}')],
        ),
        1,
      );
      addTearDown(override);
      await _settle(tester);
      lines = _paintMountedGuides(tester);
      rows = byRow(lines);
      expect(rows.keys.toSet(), <int>{2, 3, 4});
      for (final int row in <int>[2, 3, 4]) {
        expect(rows[row], hasLength(1), reason: 'row $row');
        expect(
          rows[row]!.single.p1.dx,
          g().columnLeft(1, lineNumber: row) + 0.5,
        );
        expect(_argb(rows[row]!.single.paint.color), _argb(_bracketActive0));
      }

      // Disposing the override restores `[]`: the nested guide returns.
      override();
      await _settle(tester);
      lines = _paintMountedGuides(tester);
      rows = byRow(lines);
      expect(rows[3], hasLength(2));
      expect(_argb(rows[3]!.last.paint.color), _argb(_bracketActive1));
    });

    testWidgets('JSON tokenization hides brackets inside strings from the '
        'guides', (WidgetTester tester) async {
      // `json` is a default-registry language (brackets `{}`/`[]`) with a
      // built-in tokenizer. The `[ ]` inside the string on line 2 must not
      // become a bracket pair (it would otherwise draw a horizontal guide).
      final MonacoEditorController controller = MonacoEditorController(
        text: '{\n  "a": "[ ]",\n  "b": [1]\n}',
        languageId: 'json',
        options: MonacoEditorOptions(
          detectIndentation: false,
          tabSize: 4,
          bracketPairs: MonacoBracketGuideMode.all,
          bracketPairsHorizontal: MonacoBracketGuideMode.all,
        ),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(2, 3, 2, 3)]);
      await _mount(
        tester,
        SemiCodeEditor(controller: controller, theme: _guideTheme()),
      );
      final EditorLayerGeometry g = _underlayStack(tester).geometry;
      final List<_RecordedLine> lines = _paintMountedGuides(tester);
      int rowOf(_RecordedLine l) => (l.p1.dy / g.lineHeight).floor() + 1;
      // Outer `{}` active: vertical at column 1 on rows 2 and 3 (line 4 is the
      // closing line); no horizontal lines for the block (brackets at column 1
      // and the guide column is 1).
      expect(lines.where((l) => rowOf(l) == 2), hasLength(1));
      expect(
        _argb(lines.where((l) => rowOf(l) == 2).single.paint.color),
        _argb(_bracketActive0),
      );
      expect(
        lines.where((l) => rowOf(l) == 3),
        hasLength(2),
        reason: 'block vertical + the real [1] underline',
      );
      final List<_RecordedLine> row3Horizontals = lines
          .where((l) => rowOf(l) == 3 && _isHorizontal(l))
          .toList();
      expect(
        row3Horizontals,
        hasLength(1),
        reason: 'the string [ ] is not a pair',
      );
      // `[1]` on line 3: opening `[` at column 8 → underline columns 9..10.
      expect(row3Horizontals.single.p1.dx, g.columnLeft(9, lineNumber: 3));
      expect(row3Horizontals.single.p2.dx, g.columnLeft(10, lineNumber: 3));
      // `[1]` is nested inside `{}` → total nesting level 1 → palette slot 1.
      expect(
        _argb(row3Horizontals.single.paint.color),
        _argb(_bracketInactive1),
      );
      // No guide at all on the string line besides the block vertical.
      expect(lines.where((l) => rowOf(l) == 2 && _isHorizontal(l)), isEmpty);
    });

    testWidgets('wrapped block: bracket guide column mapping and the wrapped '
        'filters', (WidgetTester tester) async {
      // `foo(a, b, c)` wrapped at 6 columns (`bounded`): `foo(a,` / ` b, c)`
      // with the `()` single-line pair split across the two rows. Upstream
      // maps the underline's start/end columns per wrapped row.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo(a, b, c)',
        languageId: 'guideslang',
        languageConfigurations: _guidesRegistry(),
        options: MonacoEditorOptions(
          detectIndentation: false,
          tabSize: 4,
          bracketPairs: MonacoBracketGuideMode.all,
          bracketPairsHorizontal: MonacoBracketGuideMode.all,
          // `on` wraps at the viewport width and overrides `wordWrapColumn`;
          // `bounded` takes the smaller of the viewport and the column.
          wordWrap: MonacoWordWrap.bounded,
          wordWrapColumn: 6,
        ),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(1, 5, 1, 5)]);
      await _mount(
        tester,
        SemiCodeEditor(controller: controller, theme: _guideTheme()),
      );
      final EditorLayerGeometry g = _underlayStack(tester).geometry;
      final List<_RecordedLine> lines = _paintMountedGuides(tester);
      // The `()` underline starts after `(` (column 5) on the first wrapped row
      // and continues to the row end; on the second row it spans the row from
      // its first column to the closing bracket's column.
      final List<_RecordedLine> horizontals =
          lines.where(_isHorizontal).toList()
            ..sort((a, b) => a.p1.dy.compareTo(b.p1.dy));
      expect(
        horizontals,
        isNotEmpty,
        reason: 'single-line pair underline across wrapped rows',
      );
      for (final _RecordedLine line in horizontals) {
        expect(_argb(line.paint.color), _argb(_bracketActive0));
      }
      // Row 2 (second wrapped row) horizontal ends at the `)` column.
      final List<_RecordedLine> row2 = horizontals
          .where((l) => (l.p1.dy / g.lineHeight).floor() + 1 == 2)
          .toList();
      expect(row2, hasLength(1));
      // On wrapped row 2 the model column 12 (`)`) maps to view column
      // `12 - 7 + 1 = 6`.
      expect(row2.single.p1.dx, g.columnLeft(1, lineNumber: 2));
      expect(row2.single.p2.dx, g.columnLeft(6, lineNumber: 2));
    });
  });
}
