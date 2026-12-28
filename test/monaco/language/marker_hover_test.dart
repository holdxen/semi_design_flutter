// Marker hover participant: diagnostics rows of the content hover.
//
// Expectations in this file are derived from upstream (VS Code @ bfbf12b35b9),
// not from the port:
//  * `src/vs/editor/contrib/hover/browser/markerHoverParticipant.ts`
//      `MarkerHover.isValidForHoverAnchor` (`:49-55`),
//      `MarkerHoverParticipant.hoverOrdinal` (`:66`),
//      `computeSync` (`:79-106`),
//      `renderHoverParts` sort (`:112`),
//      `getAccessibleContent` (`:123-129`),
//      `_renderMarkerHover` (`:131-208`) source/code/relatedInformation
//      rendering, `_renderMarkerStatusbar` (`:210-338`) actions and
//      placeholder texts, `getSeverityLabel` (`:37-39`);
//  * `src/vs/base/browser/ui/severityIcon/severityIcon.ts` (`:13-26`) icon
//      classes per severity (hint -> `severity-ignore codicon codicon-info`);
//  * `src/vs/platform/markers/common/markers.ts` (`:62-110`)
//      `MarkerSeverity.compare` / `toString`;
//  * `src/vs/editor/contrib/hover/test/browser/markerHoverParticipant.test.ts`
//      (severity ordering, equal-severity order and input preservation,
//      multiline message, code link href, related information, accessible
//      text);
//  * `src/vs/editor/contrib/hover/browser/contentHoverComputer.ts:29-65`
//      (`_getLineDecorations` containment check).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_hover.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

MarkerData _marker({
  MarkerSeverity severity = MarkerSeverity.warning,
  String message = 'message',
  int startLine = 1,
  int startColumn = 1,
  int endLine = 1,
  int endColumn = 5,
  String? source,
  Object? code,
  List<MarkerRelatedInformation> relatedInformation =
      const <MarkerRelatedInformation>[],
}) => MarkerData(
  range: Range(startLine, startColumn, endLine, endColumn),
  severity: severity,
  message: message,
  source: source,
  code: code,
  relatedInformation: relatedInformation,
);

MarkerHover _hover(MarkerData marker, {Range? range}) =>
    MarkerHover(range: range ?? marker.range, marker: marker);

void main() {
  group('severity label and icon', () {
    test('getSeverityLabel maps hint to Hint and others to toString', () {
      // `markerHoverParticipant.ts:37-39`.
      expect(markerHoverSeverityLabel(MarkerSeverity.hint), 'Hint');
      expect(markerHoverSeverityLabel(MarkerSeverity.info), 'Info');
      expect(markerHoverSeverityLabel(MarkerSeverity.warning), 'Warning');
      expect(markerHoverSeverityLabel(MarkerSeverity.error), 'Error');
    });

    test('SeverityIcon.className maps each severity to its codicon class', () {
      // `severityIcon.ts:13-26` + `MarkerSeverity.toSeverity` (`markers.ts:
      // 102-109`): hint -> Severity.Ignore -> severity-ignore + codicon-info.
      expect(
        markerHoverSeverityClassName(MarkerSeverity.error),
        'codicon codicon-error',
      );
      expect(
        markerHoverSeverityClassName(MarkerSeverity.warning),
        'codicon codicon-warning',
      );
      expect(
        markerHoverSeverityClassName(MarkerSeverity.info),
        'codicon codicon-info',
      );
      expect(
        markerHoverSeverityClassName(MarkerSeverity.hint),
        'severity-ignore codicon codicon-info',
      );
    });

    test('codicon names match the upstream icon classes', () {
      expect(markerHoverSeverityCodicon(MarkerSeverity.error), 'error');
      expect(markerHoverSeverityCodicon(MarkerSeverity.warning), 'warning');
      expect(markerHoverSeverityCodicon(MarkerSeverity.info), 'info');
      expect(markerHoverSeverityCodicon(MarkerSeverity.hint), 'info');
    });
  });

  group('MarkerHover.isValidForHoverAnchor', () {
    test('accepts a Range anchor contained in the part range', () {
      // `markerHoverParticipant.ts:49-55`: startColumn <= anchor.startColumn
      // && endColumn >= anchor.endColumn.
      final MarkerHover hover = _hover(_marker(startColumn: 3, endColumn: 8));
      expect(hover.isValidForHoverAnchor(Range(1, 4, 1, 6)), isTrue);
      expect(hover.isValidForHoverAnchor(Range(1, 3, 1, 8)), isTrue);
      expect(hover.isValidForHoverAnchor(Range(1, 2, 1, 4)), isFalse);
      expect(hover.isValidForHoverAnchor(Range(1, 4, 1, 9)), isFalse);
    });
  });

  group('computeSync', () {
    test('clamps a multi-line marker range to the anchor line', () {
      // `markerHoverParticipant.ts:89-102`: startColumn = decoration start
      // column when the marker starts on the anchor line else 1; endColumn =
      // decoration end column when it ends on that line else lineMaxColumn.
      final MarkerData multiLine = _marker(
        startLine: 1,
        startColumn: 4,
        endLine: 3,
        endColumn: 2,
        message: 'spans lines',
      );
      final List<MarkerHover> hovers = computeMarkerHovers(
        anchor: Range(1, 5, 1, 6),
        lineDecorations: <MarkerData>[multiLine],
        lineCount: 3,
        lineMaxColumn: (int line) => line == 1 ? 20 : 10,
      );
      expect(hovers, hasLength(1));
      expect(hovers.single.range, Range(1, 4, 1, 20));
      expect(hovers.single.marker, same(multiLine));

      // Anchor on the middle line of the same marker: both ends clamp.
      final List<MarkerHover> middle = computeMarkerHovers(
        anchor: Range(2, 3, 2, 3),
        lineDecorations: <MarkerData>[multiLine],
        lineCount: 3,
        lineMaxColumn: (int line) => 10,
      );
      expect(middle.single.range, Range(2, 1, 2, 10));

      // Anchor on the last line: end column stays, start clamps to 1.
      final List<MarkerHover> last = computeMarkerHovers(
        anchor: Range(3, 1, 3, 2),
        lineDecorations: <MarkerData>[multiLine],
        lineCount: 3,
        lineMaxColumn: (int line) => 10,
      );
      expect(last.single.range, Range(3, 1, 3, 2));
    });

    test('skips markers outside the anchor line and invalid anchors', () {
      final MarkerData marker = _marker(startLine: 2, endLine: 2);
      expect(
        computeMarkerHovers(
          anchor: Range(1, 1, 1, 3),
          lineDecorations: <MarkerData>[marker],
          lineCount: 3,
          lineMaxColumn: (_) => 10,
        ),
        isEmpty,
      );
      // Anchor line past the document (`model.isValidRange` false upstream).
      expect(
        computeMarkerHovers(
          anchor: Range(9, 1, 9, 2),
          lineDecorations: <MarkerData>[marker],
          lineCount: 3,
          lineMaxColumn: (_) => 10,
        ),
        isEmpty,
      );
      // Anchor range wider than the line (invalid upstream).
      expect(
        computeMarkerHovers(
          anchor: Range(2, 1, 2, 30),
          lineDecorations: <MarkerData>[marker],
          lineCount: 3,
          lineMaxColumn: (_) => 10,
        ),
        isEmpty,
      );
    });

    test('keeps one part per marker in line-decoration order', () {
      final List<MarkerData> markers = <MarkerData>[
        _marker(message: 'first', startColumn: 1, endColumn: 5),
        _marker(message: 'second', startColumn: 2, endColumn: 4),
      ];
      final List<MarkerHover> hovers = computeMarkerHovers(
        anchor: Range(1, 2, 1, 3),
        lineDecorations: markers,
        lineCount: 1,
        lineMaxColumn: (_) => 5,
      );
      expect(
        hovers.map((MarkerHover h) => (h.marker.message, h.range)),
        <(String, Range)>[
          ('first', Range(1, 1, 1, 5)),
          ('second', Range(1, 2, 1, 4)),
        ],
      );
    });
  });

  group('markerLineMarkersForAnchor', () {
    test('applies the contentHoverComputer containment check', () {
      // `contentHoverComputer.ts:44-64`: startColumn <= anchor.startColumn &&
      // anchor.endColumn <= endColumn (no showIfCollapsed relaxation for
      // markers).
      final List<MarkerData> markers = <MarkerData>[
        _marker(message: 'contains', startColumn: 2, endColumn: 6),
        _marker(message: 'starts after', startColumn: 4, endColumn: 8),
        _marker(message: 'ends before', startColumn: 1, endColumn: 4),
      ];
      final List<MarkerData> matched = markerLineMarkersForAnchor(
        anchor: Range(1, 3, 1, 4),
        markers: markers,
        lineMaxColumn: 10,
      );
      expect(matched.map((MarkerData m) => m.message), <String>[
        'contains',
        'ends before',
      ]);
    });

    test('clamps multi-line markers to the anchor line for containment', () {
      final MarkerData multiLine = _marker(
        startLine: 1,
        startColumn: 5,
        endLine: 2,
        endColumn: 2,
      );
      // On line 2 the marker covers [1, 2].
      expect(
        markerLineMarkersForAnchor(
          anchor: Range(2, 1, 2, 2),
          markers: <MarkerData>[multiLine],
          lineMaxColumn: 10,
        ),
        hasLength(1),
      );
      // An anchor on line 3 is not inside the marker.
      expect(
        markerLineMarkersForAnchor(
          anchor: Range(3, 1, 3, 1),
          markers: <MarkerData>[multiLine],
          lineMaxColumn: 10,
        ),
        isEmpty,
      );
    });
  });

  group('sortMarkerHovers', () {
    test('orders by MarkerSeverity.compare and keeps equal order', () {
      // Upstream test `markerHoverParticipant.test.ts:22-79`: error, warnings
      // in input order, info, hint.
      final MarkerHover hint = _hover(
        _marker(severity: MarkerSeverity.hint, message: 'Hint diagnostic'),
      );
      final MarkerHover info = _hover(
        _marker(severity: MarkerSeverity.info, message: 'Info diagnostic'),
      );
      final MarkerHover firstWarning = _hover(
        _marker(severity: MarkerSeverity.warning, message: 'First warning'),
      );
      final MarkerHover secondWarning = _hover(
        _marker(severity: MarkerSeverity.warning, message: 'Second warning'),
      );
      final MarkerHover error = _hover(
        _marker(severity: MarkerSeverity.error, message: 'Expected to find )'),
      );
      final List<MarkerHover> input = <MarkerHover>[
        hint,
        info,
        firstWarning,
        secondWarning,
        error,
      ];
      final List<MarkerHover> sorted = sortMarkerHovers(input);
      expect(sorted.map((MarkerHover h) => h.marker.message), <String>[
        'Expected to find )',
        'First warning',
        'Second warning',
        'Info diagnostic',
        'Hint diagnostic',
      ]);
      // Input list untouched.
      expect(input.first, same(hint));
      expect(input.last, same(error));
    });
  });

  group('getAccessibleContent', () {
    test('formats severity, message and related information lines', () {
      // `markerHoverParticipant.ts:123-129` and upstream test
      // `markerHoverParticipant.test.ts:82-137`.
      final MarkerHover single = _hover(
        _marker(
          severity: MarkerSeverity.warning,
          message: 'First line\nSecond line',
        ),
      );
      expect(
        markerHoverAccessibleContent(single),
        'Warning: First line\nSecond line',
      );
      final MarkerHover related = _hover(
        _marker(
          severity: MarkerSeverity.warning,
          message: 'First line\nSecond line',
          relatedInformation: <MarkerRelatedInformation>[
            MarkerRelatedInformation(
              resource: Uri(scheme: 'file', path: '/related.ts'),
              message: 'Related message',
              range: Range(2, 3, 2, 6),
            ),
          ],
        ),
      );
      expect(
        markerHoverAccessibleContent(related),
        'Warning: First line\nSecond line\nrelated.ts(2, 3): Related message',
      );
    });

    test('uses the severity labels for every severity', () {
      expect(
        markerHoverAccessibleContent(
          _hover(_marker(severity: MarkerSeverity.error, message: 'boom')),
        ),
        'Error: boom',
      );
      expect(
        markerHoverAccessibleContent(
          _hover(_marker(severity: MarkerSeverity.info, message: 'note')),
        ),
        'Info: note',
      );
      expect(
        markerHoverAccessibleContent(
          _hover(_marker(severity: MarkerSeverity.hint, message: 'hint')),
        ),
        'Hint: hint',
      );
    });

    test('joins several related-information entries with a newline', () {
      final MarkerHover hover = _hover(
        _marker(
          message: 'm',
          relatedInformation: <MarkerRelatedInformation>[
            MarkerRelatedInformation(
              resource: Uri(scheme: 'file', path: '/a/b/one.ts'),
              message: 'one',
              range: Range(1, 1, 1, 2),
            ),
            MarkerRelatedInformation(
              resource: Uri(scheme: 'file', path: '/two.ts'),
              message: 'two',
              range: Range(10, 4, 10, 5),
            ),
          ],
        ),
      );
      expect(
        markerHoverAccessibleContent(hover),
        'Warning: m\none.ts(1, 1): one\ntwo.ts(10, 4): two',
      );
    });
  });

  group('relatedInformation label', () {
    test('renders basename(line, column): ', () {
      // `markerHoverParticipant.ts:183`.
      expect(
        markerHoverRelatedInformationLabel(
          MarkerRelatedInformation(
            resource: Uri(scheme: 'file', path: '/related.ts'),
            message: 'msg',
            range: Range(2, 3, 2, 6),
          ),
        ),
        'related.ts(2, 3): ',
      );
    });

    test('basename falls back to the whole resource for bare URIs', () {
      expect(
        markerHoverBasename(Uri.parse('https://example.com')),
        'https://example.com',
      );
      expect(
        markerHoverBasename(Uri(scheme: 'file', path: '/dir/file.dart')),
        'file.dart',
      );
    });
  });

  group('source / code details', () {
    test('formats source(code), source, (code) like _renderMarkerHover', () {
      // `markerHoverParticipant.ts:174`.
      expect(
        markerHoverDetailsText(_marker(source: 'dart', code: 'unused')),
        'dart(unused)',
      );
      expect(markerHoverDetailsText(_marker(source: 'dart')), 'dart');
      expect(markerHoverDetailsText(_marker(code: 'unused')), '(unused)');
      expect(markerHoverDetailsText(_marker()), '');
    });

    test('a code object is a link, not a plain suffix', () {
      // `:147-176`: `code && typeof code !== 'string'` renders `source` plus
      // `a.code-link` (href = target) with `code.value`.
      final MarkerData linked = _marker(
        source: 'test-source',
        code: MarkerCode(
          'test-code',
          target: Uri.parse('https://example.com/diagnostic'),
        ),
      );
      expect(markerHoverDetailsText(linked), 'test-source');
      final MarkerCode? link = markerHoverCodeLink(linked);
      expect(link, isNotNull);
      expect(link!.value, 'test-code');
      expect(link.target, Uri.parse('https://example.com/diagnostic'));
      expect(markerHoverCodeLink(_marker(code: 'plain')), isNull);
    });

    test('a code object without source still yields no plain suffix', () {
      final MarkerData linked = _marker(
        code: MarkerCode('x', target: Uri.parse('https://example.com')),
      );
      expect(markerHoverDetailsText(linked), '');
      expect(markerHoverCodeLink(linked)?.value, 'x');
    });
  });

  group('status bar model', () {
    test('View Problem only for error, warning and info', () {
      // `markerHoverParticipant.ts:212-225`.
      for (final MarkerSeverity severity in <MarkerSeverity>[
        MarkerSeverity.error,
        MarkerSeverity.warning,
        MarkerSeverity.info,
      ]) {
        expect(markerHoverShowsViewProblem(severity), isTrue);
        final MarkerHoverStatusBarModel model = markerHoverStatusBarModel(
          showStatusBar: true,
          firstPart: _hover(_marker(severity: severity)),
          readOnly: true,
          menuActions: const <MarkerHoverMenuAction>[],
        );
        expect(
          model.actions.map((MarkerHoverStatusBarAction a) => a.label),
          <String>['View Problem'],
        );
        expect(model.actions.single.commandId, 'editor.action.marker.next');
        expect(model.actions.single.isViewProblem, isTrue);
      }
      expect(markerHoverShowsViewProblem(MarkerSeverity.hint), isFalse);
      final MarkerHoverStatusBarModel hintModel = markerHoverStatusBarModel(
        showStatusBar: true,
        firstPart: _hover(_marker(severity: MarkerSeverity.hint)),
        readOnly: true,
        menuActions: const <MarkerHoverMenuAction>[],
      );
      expect(hintModel.actions, isEmpty);
      expect(hintModel.hasContent, isFalse);
    });

    test('no status bar when the first sorted part is hidden', () {
      // `renderHoverParts` only calls `_renderMarkerStatusbar(context,
      // sortedHoverParts[0])` (`:119`), and a hover without parts returns
      // early (`:109-111`).
      final MarkerHoverStatusBarModel model = markerHoverStatusBarModel(
        showStatusBar: false,
        firstPart: _hover(_marker(severity: MarkerSeverity.error)),
        readOnly: false,
        menuActions: const <MarkerHoverMenuAction>[],
        outcome: const MarkerHoverCodeActionsOutcome(hasCodeActions: true),
      );
      // No View Problem action, but the writeable editor still shows the
      // quick fix action (`_renderMarkerStatusbar` runs regardless of
      // `sortedHoverParts[0]`).
      expect(
        model.actions.map((MarkerHoverStatusBarAction a) => a.label),
        <String>['Quick Fix...'],
      );
      expect(model.hasContent, isTrue);

      // With the status bar hidden upstream no action and no placeholder is
      // rendered at all.
      final MarkerHoverStatusBarModel readonlyModel = markerHoverStatusBarModel(
        showStatusBar: false,
        firstPart: _hover(_marker(severity: MarkerSeverity.error)),
        readOnly: true,
        menuActions: const <MarkerHoverMenuAction>[],
      );
      expect(readonlyModel.actions, isEmpty);
      expect(readonlyModel.hasContent, isFalse);
    });

    test('read-only shows only menu actions, never quick fix', () {
      // `:251` `if (!this._editor.getOption(EditorOption.readOnly)) { ... }
      // else { renderMenuActions(); }`.
      final MarkerHoverStatusBarModel model = markerHoverStatusBarModel(
        showStatusBar: true,
        firstPart: _hover(_marker(severity: MarkerSeverity.error)),
        readOnly: true,
        menuActions: const <MarkerHoverMenuAction>[
          MarkerHoverMenuAction(label: 'Fix with Copilot', id: 'chat.fix'),
        ],
        outcome: const MarkerHoverCodeActionsOutcome(
          hasCodeActions: true,
          aiActionLabel: 'Fix with AI',
          aiActionCommandId: 'ai.fix',
        ),
      );
      expect(
        model.actions.map((MarkerHoverStatusBarAction a) => a.label),
        <String>['View Problem', 'Fix with Copilot'],
      );
      expect(model.placeholder, MarkerHoverPlaceholder.hidden);
      expect(model.actions.first.commandId, 'editor.action.marker.next');
    });

    test('writable with quick fixes adds Quick Fix... and AI action', () {
      // `:294-320`: `Quick Fix...` (`quickFixCommandId`) then the AI action
      // (icon `sparkle`) instead of the menu actions.
      final MarkerHoverStatusBarModel model = markerHoverStatusBarModel(
        showStatusBar: true,
        firstPart: _hover(_marker(severity: MarkerSeverity.warning)),
        readOnly: false,
        menuActions: const <MarkerHoverMenuAction>[
          MarkerHoverMenuAction(label: 'Fix with Copilot', id: 'chat.fix'),
        ],
        outcome: const MarkerHoverCodeActionsOutcome(
          hasCodeActions: true,
          aiActionLabel: 'Fix with AI',
          aiActionCommandId: 'ai.fix',
        ),
      );
      expect(
        model.actions.map((MarkerHoverStatusBarAction a) => a.label),
        <String>['View Problem', 'Quick Fix...', 'Fix with AI'],
      );
      expect(model.actions[1].commandId, 'editor.action.quickFix');
      expect(model.actions[1].isQuickFix, isTrue);
      expect(model.actions[2].iconName, 'sparkle');
      expect(model.actions[2].isAiAction, isTrue);
      expect(model.placeholder, MarkerHoverPlaceholder.hidden);
      expect(model.placeholderText, isNull);
    });

    test('writable with quick fixes and no AI keeps menu actions after', () {
      final MarkerHoverStatusBarModel model = markerHoverStatusBarModel(
        showStatusBar: true,
        firstPart: _hover(_marker(severity: MarkerSeverity.info)),
        readOnly: false,
        menuActions: const <MarkerHoverMenuAction>[
          MarkerHoverMenuAction(label: 'Fix with Copilot', id: 'chat.fix'),
        ],
        outcome: const MarkerHoverCodeActionsOutcome(hasCodeActions: true),
      );
      expect(
        model.actions.map((MarkerHoverStatusBarAction a) => a.label),
        <String>['View Problem', 'Quick Fix...', 'Fix with Copilot'],
      );
      expect(model.actions[2].commandId, 'chat.fix');
    });

    test('no quick fixes and no menu actions shows the placeholder', () {
      // `:275-283`: `No quick fixes available` when `menuActions.length === 0`.
      final MarkerHoverStatusBarModel model = markerHoverStatusBarModel(
        showStatusBar: true,
        firstPart: _hover(_marker(severity: MarkerSeverity.error)),
        readOnly: false,
        menuActions: const <MarkerHoverMenuAction>[],
      );
      expect(
        model.actions.map((MarkerHoverStatusBarAction a) => a.label),
        <String>['View Problem'],
      );
      expect(model.placeholder, MarkerHoverPlaceholder.noQuickFixes);
      expect(model.placeholderText, 'No quick fixes available');
    });

    test('no quick fixes but menu actions hide the placeholder', () {
      // `:279-281`: the placeholder is `display = 'none'` and the menu
      // actions render.
      final MarkerHoverStatusBarModel model = markerHoverStatusBarModel(
        showStatusBar: true,
        firstPart: _hover(_marker(severity: MarkerSeverity.error)),
        readOnly: false,
        menuActions: const <MarkerHoverMenuAction>[
          MarkerHoverMenuAction(label: 'Fix with Copilot', id: 'chat.fix'),
        ],
      );
      expect(
        model.actions.map((MarkerHoverStatusBarAction a) => a.label),
        <String>['View Problem', 'Fix with Copilot'],
      );
      expect(model.placeholder, MarkerHoverPlaceholder.hidden);
      expect(model.placeholderText, isNull);
    });

    test('initial placeholder follows the recent-code-actions cache', () {
      final MarkerData marker = _marker(message: 'm');
      // First lookup: `&nbsp;`, then `Checking for quick fixes...` at 200 ms.
      expect(
        markerHoverInitialPlaceholder(
          marker: marker,
          recent: null,
          menuActionCount: 0,
        ),
        MarkerHoverPlaceholder.nbsp,
      );
      expect(
        markerHoverInitialPlaceholder(
          marker: marker,
          recent: null,
          menuActionCount: 0,
          timerElapsed: true,
        ),
        MarkerHoverPlaceholder.checking,
      );
      // Same marker key cached as "no code actions": immediate message.
      final MarkerHoverRecentCodeActions cached = MarkerHoverRecentCodeActions(
        markerKey: marker.makeKey(),
        hasCodeActions: false,
      );
      expect(
        markerHoverInitialPlaceholder(
          marker: marker,
          recent: cached,
          menuActionCount: 0,
        ),
        MarkerHoverPlaceholder.noQuickFixes,
      );
      expect(
        markerHoverInitialPlaceholder(
          marker: marker,
          recent: cached,
          menuActionCount: 1,
        ),
        MarkerHoverPlaceholder.hidden,
      );
      // Same marker with code actions cached: the lookup runs again.
      final MarkerHoverRecentCodeActions withFixes =
          MarkerHoverRecentCodeActions(
            markerKey: marker.makeKey(),
            hasCodeActions: true,
          );
      expect(
        markerHoverInitialPlaceholder(
          marker: marker,
          recent: withFixes,
          menuActionCount: 0,
        ),
        MarkerHoverPlaceholder.nbsp,
      );
      // A different marker clears the cache (`:261`).
      final MarkerHoverRecentCodeActions other = MarkerHoverRecentCodeActions(
        markerKey: _marker(message: 'other').makeKey(),
        hasCodeActions: false,
      );
      expect(
        markerHoverInitialPlaceholder(
          marker: marker,
          recent: other,
          menuActionCount: 0,
        ),
        MarkerHoverPlaceholder.nbsp,
      );
    });

    test('menu actions keep their order and labels', () {
      final MarkerHoverStatusBarModel model = markerHoverStatusBarModel(
        showStatusBar: true,
        firstPart: _hover(_marker(severity: MarkerSeverity.error)),
        readOnly: true,
        menuActions: const <MarkerHoverMenuAction>[
          MarkerHoverMenuAction(label: 'First', id: 'a.first'),
          MarkerHoverMenuAction(label: 'Second', id: 'a.second'),
        ],
      );
      expect(
        model.actions.map((MarkerHoverStatusBarAction a) => a.commandId),
        <String>['editor.action.marker.next', 'a.first', 'a.second'],
      );
    });
  });
}
