// Upstream-derived tests for the marker navigation widget
// (`contrib/gotoError/browser/gotoErrorWidget.ts`, MON-F-23).
//
// Expectations come from `gotoErrorWidget.ts` (`MarkerNavigationWidget`,
// `MessageWidget`), `gotoErrorWidget.css` (severity icon, `.stale`,
// `.details`, `.code-link`, `.filename`), `severityIcon.ts` (severity
// codicons), `zoneWidget.ts` (arrow) and `gotoError.ts` (TitleMenu actions and
// the "{0} of {1} problem(s)" description).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon_data.dart'
    show Codicon;
import 'package:semi_design_flutter/src/monaco/codicon/codicon_widget.dart';
import 'package:semi_design_flutter/src/monaco/controller/marker_navigation.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/goto_error_widget.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

final SemiCodeTheme _theme = SemiCodeTheme.fromThemeColors(const <String, int>{
  'editor.background': 0xFF1E1E1E,
  'editor.foreground': 0xFFD4D4D4,
  'editorMarkerNavigationError.background': 0xFFF14C4C,
  'editorMarkerNavigationError.headerBackground': 0x1AF14C4C,
  'editorMarkerNavigationWarning.background': 0xFFCCA700,
  'editorMarkerNavigationWarning.headerBackground': 0x1ACCA700,
  'editorMarkerNavigation.background': 0xFF252526,
  'peekViewTitleLabel.foreground': 0xFFCCCCCC,
  'peekViewTitleDescription.foreground': 0xFF9D9D9D,
  'textLink.activeForeground': 0xFF4E9CD8,
  'problemsErrorIcon.foreground': 0xFFF14C4C,
  'problemsWarningIcon.foreground': 0xFFCCA700,
  'problemsInfoIcon.foreground': 0xFF59A4F9,
});

MarkerData _marker({
  MarkerSeverity severity = MarkerSeverity.error,
  String message = 'boom',
  String? source,
  Object? code,
  List<MarkerRelatedInformation> related = const <MarkerRelatedInformation>[],
  int startLine = 2,
  int startColumn = 3,
}) => MarkerData(
  range: Range(startLine, startColumn, startLine, startColumn + 1),
  severity: severity,
  message: message,
  source: source,
  code: code,
  relatedInformation: related,
);

MarkerNavigationState _state(
  MarkerData marker, {
  int index = 2,
  int total = 3,
  bool stale = false,
}) => MarkerNavigationState(
  coordinate: MarkerCoordinate(
    marker: marker,
    model: Object(),
    index: index,
    total: total,
  ),
  position: const Position(2, 3),
  stale: stale,
);

const MarkerNavigationGeometry _geometry = MarkerNavigationGeometry(
  anchorRowTop: 50,
  anchorLineHeight: 18,
  anchorColumnLeft: 20,
  viewportWidth: 400,
  viewportHeight: 300,
);

Future<void> _pump(
  WidgetTester tester,
  MarkerNavigationOverlay overlay, {
  MarkerNavigationGeometry geometry = _geometry,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 400,
          height: 300,
          child: Stack(
            children: <Widget>[
              MarkerNavigationOverlay(
                navigation: overlay.navigation,
                title: overlay.title,
                theme: overlay.theme,
                geometry: geometry,
                onClose: overlay.onClose,
                onNext: overlay.onNext,
                onPrevious: overlay.onPrevious,
                onOpenRelatedInformation: overlay.onOpenRelatedInformation,
                onOpenCodeLink: overlay.onOpenCodeLink,
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

String _textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey<String>(key))).data!;

void main() {
  group('upstream presentation helpers', () {
    test('severity codicons match SeverityIcon.className', () {
      // `severityIcon.ts`: Error -> Codicon.error, Warning -> Codicon.warning,
      // Info -> Codicon.info, Ignore -> `severity-ignore codicon-info`; markers
      // map Hint -> Severity.Ignore (`MarkerSeverity.toSeverity`).
      expect(markerNavigationSeverityCodicon(MarkerSeverity.error), 'error');
      expect(
        markerNavigationSeverityCodicon(MarkerSeverity.warning),
        'warning',
      );
      expect(markerNavigationSeverityCodicon(MarkerSeverity.info), 'info');
      expect(markerNavigationSeverityCodicon(MarkerSeverity.hint), 'info');
    });

    test('head description is "{0} of {1} problem(s)"', () {
      // `MarkerNavigationWidget.showAtMarker`: markerCount > 1 -> "problems",
      // otherwise "problem".
      expect(markerNavigationIndexLabel(1, 1), '1 of 1 problem');
      expect(markerNavigationIndexLabel(2, 3), '2 of 3 problems');
      expect(markerNavigationIndexLabel(1, 3), '1 of 3 problems');
    });

    test('required height in lines is 3 + min(17, message lines + related)', () {
      // `MessageWidget.getHeightInLines() = min(17, _lines)` and
      // `computeRequiredHeight() = 3 + getHeightInLines()`; `_lines` counts the
      // message lines plus one block line and one line per related diagnostic.
      final MarkerData single = _marker(message: 'one');
      expect(markerNavigationMessageLineCount(single), 1);
      expect(markerNavigationHeightInLines(single), 4);

      final MarkerData multiline = _marker(message: 'one\ntwo\nthree');
      expect(markerNavigationHeightInLines(multiline), 6);

      final MarkerData withRelated = _marker(
        message: 'one',
        related: <MarkerRelatedInformation>[
          MarkerRelatedInformation(
            resource: Uri.parse('file:///work/a.dart'),
            message: 'r1',
            range: Range(1, 1, 1, 2),
          ),
          MarkerRelatedInformation(
            resource: Uri.parse('file:///work/b.dart'),
            message: 'r2',
            range: Range(2, 1, 2, 2),
          ),
        ],
      );
      expect(markerNavigationMessageLineCount(withRelated), 4);
      expect(markerNavigationHeightInLines(withRelated), 7);

      // The message block never exceeds 17 lines.
      final MarkerData huge = _marker(
        message: List<String>.generate(40, (int i) => 'line $i').join('\n'),
      );
      expect(markerNavigationHeightInLines(huge), 20);
    });

    test('aria label is "{severity}: {message} at {line}:{column}."', () {
      // `MessageWidget.getAriaLabel`: the severity label, message and
      // startLineNumber:startColumn, prefixed by the target line's content.
      final MarkerData marker = _marker(message: 'boom');
      expect(markerNavigationAriaLabel(marker), 'Error: boom at 2:3.');
      expect(
        markerNavigationAriaLabel(marker, lineContent: 'value = 1;'),
        'value = 1;, Error: boom at 2:3.',
      );
      expect(
        markerNavigationAriaLabel(
          _marker(severity: MarkerSeverity.warning, message: 'careful'),
        ),
        'Warning: careful at 2:3.',
      );
    });

    test('details render source and (string code); object code is a link', () {
      // `MessageWidget.update`: `.details` contains `.source` then either a
      // `.code` span `(code)` for string codes or an `a.code-link`.
      expect(
        markerNavigationDetailsText(_marker(source: 'dart', code: 'unused')),
        'dart(unused)',
      );
      expect(markerNavigationDetailsText(_marker(code: 'unused')), '(unused)');
      expect(markerNavigationDetailsText(_marker(source: 'dart')), 'dart');

      final MarkerCodeLink link = MarkerCodeLink(
        value: 'rule-1',
        target: Uri.parse('https://example.com/rule-1'),
      );
      final MarkerData withLink = _marker(source: 'dart', code: link);
      expect(markerNavigationDetailsText(withLink), 'dart');
      expect(markerNavigationCodeLink(withLink), same(link));
      expect(markerNavigationCodeLink(_marker(code: 'unused')), isNull);
    });

    test('related labels are "basename(startLine, startColumn): "', () {
      // `MessageWidget.update`: `${basename}(related.startLineNumber,
      // related.startColumn): `.
      final MarkerRelatedInformation related = MarkerRelatedInformation(
        resource: Uri.parse('file:///work/lib/other.dart'),
        message: 'defined here',
        range: Range(4, 7, 4, 9),
      );
      expect(markerNavigationRelatedLabel(related), 'other.dart(4, 7): ');
    });

    test('placement prefers below the anchor line and flips when needed', () {
      // The upstream zone widget is inserted after the line (`ZoneWidget`
      // position preference BELOW); this overlay keeps that preference, flips
      // above when the viewport has no room below and clamps to the viewport.
      final MarkerNavigationPlacement below = markerNavigationPlacement(
        geometry: _geometry,
        estimatedHeight: 80,
      );
      expect(below.placeAbove, isFalse);
      expect(below.top, 50 + 18 + 4);
      expect(below.width, 360);
      // Aligns to the anchor column, clamped inside the viewport.
      expect(below.left, 20);

      final MarkerNavigationPlacement flipped = markerNavigationPlacement(
        geometry: const MarkerNavigationGeometry(
          anchorRowTop: 200,
          anchorLineHeight: 18,
          anchorColumnLeft: 300,
          viewportWidth: 400,
          viewportHeight: 300,
        ),
        estimatedHeight: 80,
      );
      expect(flipped.placeAbove, isTrue);
      expect(flipped.top, 200 - 80 - 4);
      // 300 > 400 - 360 - 8, so the left edge clamps.
      expect(flipped.left, 32);

      final MarkerNavigationPlacement clamped = markerNavigationPlacement(
        geometry: const MarkerNavigationGeometry(
          anchorRowTop: 290,
          anchorLineHeight: 18,
          anchorColumnLeft: 20,
          viewportWidth: 200,
          viewportHeight: 100,
        ),
        estimatedHeight: 300,
      );
      // No room above or below: the popup is pinned to the viewport top.
      expect(clamped.top, 0);
      expect(clamped.width, 184);
      expect(clamped.left, 8);
    });
  });

  group('MarkerNavigationOverlay', () {
    testWidgets('head shows title, description, severity codicon and actions', (
      WidgetTester tester,
    ) async {
      int next = 0;
      int previous = 0;
      int close = 0;
      final MarkerNavigationOverlay overlay = MarkerNavigationOverlay(
        navigation: _state(_marker(source: 'dart', code: 'unused')),
        title: 'main.dart',
        theme: _theme,
        geometry: _geometry,
        onNext: () => next++,
        onPrevious: () => previous++,
        onClose: () => close++,
      );
      await _pump(tester, overlay);

      expect(
        find.byKey(const ValueKey<String>('monaco-marker-navigation')),
        findsOneWidget,
      );
      expect(_textOf(tester, 'monaco-marker-title'), 'main.dart');
      expect(_textOf(tester, 'monaco-marker-index'), '2 of 3 problems');
      expect(_textOf(tester, 'monaco-marker-message'), 'boom');
      expect(_textOf(tester, 'monaco-marker-details'), 'dart(unused)');
      expect(_textOf(tester, 'monaco-marker-location'), 'Line 2, Column 3');
      // `_fillTitleIcon` renders `SeverityIcon.className(_severity)`.
      final CodiconIcon icon = tester.widget<CodiconIcon>(
        find.byKey(const ValueKey<String>('monaco-marker-severity-icon')),
      );
      expect(icon.icon, Codicon.byName('error'));

      // `MarkerNavigationWidget.TitleMenu`: `marker-navigation-next`
      // (arrowDown) and `marker-navigation-previous` (arrowUp).
      await tester.tap(
        find.byKey(const ValueKey<String>('monaco-marker-next')),
      );
      await tester.pump();
      expect(next, 1);
      await tester.tap(
        find.byKey(const ValueKey<String>('monaco-marker-previous')),
      );
      await tester.pump();
      expect(previous, 1);
      await tester.tap(
        find.byKey(const ValueKey<String>('monaco-marker-navigation-close')),
      );
      await tester.pump();
      expect(close, 1);

      // The arrow is drawn above the frame (the popup sits below the line).
      final Offset arrow = tester.getTopLeft(
        find.byKey(const ValueKey<String>('monaco-marker-arrow')),
      );
      final Offset frame = tester.getTopLeft(
        find.byKey(const ValueKey<String>('monaco-marker-navigation')),
      );
      expect(arrow.dy, lessThan(frame.dy));
      expect(
        tester
            .getSize(
              find.byKey(const ValueKey<String>('monaco-marker-navigation')),
            )
            .width,
        markerNavigationPlacement(
          geometry: _geometry,
          estimatedHeight: markerNavigationEstimatedHeight(
            _state(_marker(source: 'dart', code: 'unused')).coordinate.marker,
          ),
        ).width,
      );
    });

    testWidgets(
      'warning severity uses the warning codicon and header colours',
      (WidgetTester tester) async {
        final MarkerNavigationOverlay overlay = MarkerNavigationOverlay(
          navigation: _state(
            _marker(severity: MarkerSeverity.warning, message: 'careful'),
          ),
          title: 'b.dart',
          theme: _theme,
          geometry: _geometry,
        );
        await _pump(tester, overlay);

        final CodiconIcon icon = tester.widget<CodiconIcon>(
          find.byKey(const ValueKey<String>('monaco-marker-severity-icon')),
        );
        expect(icon.icon, Codicon.byName('warning'));
        final ({Color frame, Color header, Color body}) colors =
            markerNavigationColors(_theme, MarkerSeverity.warning);
        expect(colors.frame.toARGB32(), 0xFFCCA700);
        expect(colors.header.toARGB32(), 0x1ACCA700);
      },
    );

    testWidgets('object code renders an openable code link', (
      WidgetTester tester,
    ) async {
      // `MessageWidget.update`: `a.code-link` click -> `openerService.open(code.target)`.
      final MarkerCodeLink link = MarkerCodeLink(
        value: 'rule-1',
        target: Uri.parse('https://example.com/rule-1'),
      );
      final List<MarkerCodeLink> opened = <MarkerCodeLink>[];
      final MarkerNavigationOverlay overlay = MarkerNavigationOverlay(
        navigation: _state(_marker(code: link)),
        title: 'main.dart',
        theme: _theme,
        geometry: _geometry,
        onOpenCodeLink: opened.add,
      );
      await _pump(tester, overlay);

      expect(
        find.byKey(const ValueKey<String>('monaco-marker-code-link')),
        findsOneWidget,
      );
      // The string form `(code)` is not rendered for the object form.
      expect(
        find.byKey(const ValueKey<String>('monaco-marker-details')),
        findsNothing,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('monaco-marker-code-link')),
      );
      await tester.pump();
      expect(opened, hasLength(1));
      expect(opened.single.value, 'rule-1');
      expect(opened.single.target.toString(), 'https://example.com/rule-1');
    });

    testWidgets('related information rows open their location', (
      WidgetTester tester,
    ) async {
      // `MarkerNavigationWidget.onDidSelectRelatedInformation`: clicking
      // `a.filename` opens the related resource and closes the popup.
      final List<MarkerRelatedInformation> related = <MarkerRelatedInformation>[
        MarkerRelatedInformation(
          resource: Uri.parse('file:///work/lib/a.dart'),
          message: 'defined a',
          range: Range(1, 2, 1, 4),
        ),
        MarkerRelatedInformation(
          resource: Uri.parse('file:///work/lib/b.dart'),
          message: 'defined b',
          range: Range(5, 1, 5, 3),
        ),
      ];
      final List<MarkerRelatedInformation> opened =
          <MarkerRelatedInformation>[];
      final MarkerNavigationOverlay overlay = MarkerNavigationOverlay(
        navigation: _state(_marker(related: related)),
        title: 'main.dart',
        theme: _theme,
        geometry: _geometry,
        onOpenRelatedInformation: opened.add,
      );
      await _pump(tester, overlay);

      expect(
        find.byKey(const ValueKey<String>('monaco-marker-related')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('monaco-marker-related-0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('monaco-marker-related-1')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('monaco-marker-related-1')),
      );
      await tester.pump();
      expect(opened, hasLength(1));
      expect(opened.single.message, 'defined b');
    });

    testWidgets('stale popups dim the content like `.marker-widget > .stale`', (
      WidgetTester tester,
    ) async {
      // `.monaco-editor .marker-widget > .stale { opacity: 0.6; font-style: italic; }`
      final MarkerNavigationOverlay overlay = MarkerNavigationOverlay(
        navigation: _state(_marker(message: 'gone'), stale: true),
        title: 'main.dart',
        theme: _theme,
        geometry: _geometry,
      );
      await _pump(tester, overlay);

      expect(
        find.byKey(const ValueKey<String>('monaco-marker-stale')),
        findsOneWidget,
      );
      final Opacity opacity = tester.widget<Opacity>(
        find.ancestor(
          of: find.byKey(const ValueKey<String>('monaco-marker-message')),
          matching: find.byType(Opacity),
        ),
      );
      expect(opacity.opacity, 0.6);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('monaco-marker-stale')),
            )
            .style!
            .fontStyle,
        FontStyle.italic,
      );
    });

    testWidgets(
      'no room below the line flips the popup above with a down arrow',
      (WidgetTester tester) async {
        final MarkerNavigationOverlay overlay = MarkerNavigationOverlay(
          navigation: _state(_marker()),
          title: 'main.dart',
          theme: _theme,
          geometry: const MarkerNavigationGeometry(
            anchorRowTop: 250,
            anchorLineHeight: 18,
            anchorColumnLeft: 40,
            viewportWidth: 400,
            viewportHeight: 300,
          ),
        );
        await _pump(
          tester,
          overlay,
          geometry: const MarkerNavigationGeometry(
            anchorRowTop: 250,
            anchorLineHeight: 18,
            anchorColumnLeft: 40,
            viewportWidth: 400,
            viewportHeight: 300,
          ),
        );

        final Offset arrow = tester.getTopLeft(
          find.byKey(const ValueKey<String>('monaco-marker-arrow')),
        );
        final Offset frame = tester.getTopLeft(
          find.byKey(const ValueKey<String>('monaco-marker-navigation')),
        );
        // The arrow is below the frame when the popup sits above the line.
        expect(arrow.dy, greaterThan(frame.dy));
      },
    );
  });

  testWidgets('a single problem uses the singular description', (
    WidgetTester tester,
  ) async {
    final MarkerNavigationOverlay overlay = MarkerNavigationOverlay(
      navigation: _state(_marker(), index: 1, total: 1),
      title: 'main.dart',
      theme: _theme,
      geometry: _geometry,
    );
    await _pump(tester, overlay);
    expect(_textOf(tester, 'monaco-marker-index'), '1 of 1 problem');
  });
}
