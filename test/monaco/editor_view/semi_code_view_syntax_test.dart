// End-to-end: `SemiCodeView` with a real grammar renders coloured text.
//
// The layer below (`editor_line_syntax_test.dart`) proves the render object builds the
// right span tree from spans; this proves the widget actually hands it spans. The gap
// between the two is exactly where a wiring mistake hides.
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/textmate_code_theme.dart';
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart';

const String _fixtures = '/tmp/ref-vscode-textmate/src/test-cases/first-mate/fixtures';

Widget _host(Widget child) => Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 600, height: 300, child: child),
        ),
      ),
    );

/// A theme that colours strings green and numbers red, over the JSON grammar.
TextMateCodeTheme? _jsonTheme() {
  final File f = File('$_fixtures/json.json');
  if (!f.existsSync()) return null;
  return TextMateCodeTheme.fromGrammar(
    rawGrammar: parseRawGrammar(f.readAsStringSync(), f.path),
    rawTheme: <String, Object?>{
      'settings': <Object?>[
        <String, Object?>{
          'settings': <String, Object?>{
            'foreground': '#111111',
            'background': '#ffffff',
          },
        },
        <String, Object?>{
          'scope': 'string',
          'settings': <String, Object?>{'foreground': '#00aa00'},
        },
        <String, Object?>{
          'scope': 'constant.numeric',
          'settings': <String, Object?>{'foreground': '#cc0000'},
        },
      ],
    },
  );
}

/// The painted span tree of the first row whose text matches.
TextSpan _rowSpan(WidgetTester tester, String text) {
  final Iterable<EditorLineWidget> rows =
      tester.widgetList<EditorLineWidget>(find.byType(EditorLineWidget));
  final EditorLineWidget row = rows.firstWhere(
    (EditorLineWidget r) => r.line.text == text,
    orElse: () => fail('no row with text "$text" among '
        '${rows.map((EditorLineWidget r) => r.line.text).toList()}'),
  );
  final RenderEditorLine render = tester.renderObject<RenderEditorLine>(
    find.byWidget(row),
  );
  return render.debugTextSpan;
}

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  group('highlighted rendering', () {
    testWidgets('a document without a highlighter renders plain text',
        (WidgetTester tester) async {
      await tester.pumpWidget(_host(const _Scrolled(text: '{"a": 1}')));
      final TextSpan span = _rowSpan(tester, '{"a": 1}');
      expect(span.text, '{"a": 1}',
          reason: 'no highlighter means one run in the base style');
      expect(span.children, isNull);
    });

    testWidgets('with a highlighter the row is split into coloured runs',
        (WidgetTester tester) async {
      final TextMateCodeTheme? tm = _jsonTheme();
      if (tm == null) {
        markTestSkipped('upstream fixtures not available');
        return;
      }
      addTearDown(tm.dispose);

      await tester.pumpWidget(_host(_Scrolled(
        text: '{"a": 1}',
        highlighter: tm.highlighter,
      )));

      final TextSpan span = _rowSpan(tester, '{"a": 1}');
      expect(span.children, isNotNull, reason: 'the row must have runs');
      final List<TextSpan> runs =
          span.children!.cast<TextSpan>();

      // Concatenating the runs must reproduce the line exactly — a lost run would be
      // invisible text.
      expect(runs.map((TextSpan r) => r.text).join(), '{"a": 1}');

      // The key `"a"` is at 1..4 and must be green; the number `1` at 6..7 red.
      expect(
        runs.any((TextSpan r) => r.style?.color == const Color(0xFF00AA00)),
        isTrue,
        reason: 'the string colour must appear',
      );
      expect(
        runs.any((TextSpan r) => r.style?.color == const Color(0xFFCC0000)),
        isTrue,
        reason: 'the numeric colour must appear',
      );
    });

    testWidgets('colours are stable across a scroll', (WidgetTester tester) async {
      final TextMateCodeTheme? tm = _jsonTheme();
      if (tm == null) {
        markTestSkipped('upstream fixtures not available');
        return;
      }
      addTearDown(tm.dispose);

      final StringBuffer sb = StringBuffer();
      for (int i = 0; i < 200; i++) {
        sb.writeln('{"n": $i}');
      }

      await tester.pumpWidget(_host(_Scrolled(
        text: sb.toString(),
        highlighter: tm.highlighter,
      )));

      // Row 1 uses an int; scroll far enough that line 100 is on screen. The
      // highlighter must tokenize forward from line 1 rather than starting cold.
      await tester.pumpWidget(_host(_Scrolled(
        text: sb.toString(),
        highlighter: tm.highlighter,
        scrollTop: 100 * 20.0,
      )));

      final Iterable<EditorLineWidget> rows =
          tester.widgetList<EditorLineWidget>(find.byType(EditorLineWidget));
      expect(rows, isNotEmpty);
      // Every materialised row after the jump must be highlighted.
      for (final EditorLineWidget row in rows) {
        expect(row.line.hasSyntaxSpans, isTrue,
            reason: 'row ${row.line.lineNumber} ("${row.line.text}") '
                'lost its spans after scrolling');
      }
    });

    testWidgets('a theme colour can be looked up by scope',
        (WidgetTester tester) async {
      final TextMateCodeTheme? tm = _jsonTheme();
      if (tm == null) {
        markTestSkipped('upstream fixtures not available');
        return;
      }
      addTearDown(tm.dispose);

      expect(tm.colorForScope(<String>['string.quoted.double.json']),
          const Color(0xFF00AA00));
      expect(tm.colorForScope(<String>['this.scope.does.not.exist']), isNull);
    });
  });
}

/// A `SemiCodeView` whose scroll offset the test controls.
class _Scrolled extends StatefulWidget {
  const _Scrolled({
    required this.text,
    this.highlighter,
    this.scrollTop = 0,
  });

  final String text;
  final SyntaxHighlighter? highlighter;
  final double scrollTop;

  @override
  State<_Scrolled> createState() => _ScrolledState();
}

class _ScrolledState extends State<_Scrolled> {
  late final EditorScrollState _scroll = EditorScrollState();

  @override
  void initState() {
    super.initState();
    if (widget.scrollTop != 0) {
      // Applied after metrics arrive; `applyMetrics` is what makes the offset legal.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scroll.setScrollPosition(top: widget.scrollTop);
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SemiCodeView(
      text: widget.text,
      highlighter: widget.highlighter,
      scrollState: _scroll,
    );
  }
}
