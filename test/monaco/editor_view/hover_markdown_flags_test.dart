// The hover pipeline carries `IMarkdownString` flags from provider to renderer.
//
// Reference (VS Code @ bfbf12b35b9):
// - `src/vs/editor/common/languages.ts` `Hover.contents: IMarkdownString[]`
//   (the provider result is an array of `MarkdownString`s with flags, not a
//   plain string);
// - `src/vs/editor/contrib/hover/browser/markdownHoverParticipant.ts:180-196`
//   puts the provider's `contents` into `MarkdownHover` verbatim;
// - `:120-133` builds the long-line warning markdown with `isTrusted: true`;
// - `src/vs/workbench/api/common/extHostTypeConverters.ts:369-397`
//   `MarkdownString.fromMany/from` keeps `isTrusted`, `supportThemeIcons`,
//   `supportHtml`, `supportAlertSyntax`, `baseUri` and collects `uris`;
// - `src/vs/editor/contrib/inlayHints/browser/inlayHintsHover.ts:135`: the
//   `Execute Command` hint markdown is `{ isTrusted: true }`;
// - `src/vs/editor/contrib/hover/browser/markdownHoverParticipant.ts:558-576`
//   `_updateRenderedHoverPart` re-queries with the result's own flags.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/code_lens.dart'
    show MonacoCommand;
import 'package:semi_design_flutter/src/monaco/language/inlay_hint.dart';
import 'package:semi_design_flutter/src/monaco/language/inlay_hint_hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart'
    show MonacoLocation;
import 'package:semi_design_flutter/src/monaco/language/markdown_string.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

class _PlainHover implements HoverProvider {
  const _PlainHover(this.contents);

  final String contents;

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async => MonacoHover(contents: contents);
}

class _FlaggedHover implements HoverProvider {
  const _FlaggedHover(this.markdown);

  final MonacoMarkdownString markdown;

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async => MonacoHover(contents: markdown.value, markdown: markdown);
}

class _VerbosityHover implements HoverVerbosityProvider {
  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async => MonacoHover(contents: 'short', canIncreaseVerbosity: true);

  @override
  Future<MonacoHover?> provideHoverWithVerbosity(
    Document model,
    Position position,
    CancellationToken token,
    MonacoHoverContext context,
  ) async => MonacoHover(
    contents: '`detailed` <b>x</b>',
    markdown: const MonacoMarkdownString(
      '`detailed` <b>x</b>',
      isTrusted: true,
      supportHtml: true,
      supportThemeIcons: true,
      supportAlertSyntax: true,
      baseUri: 'https://example.com/',
    ),
    canIncreaseVerbosity: true,
  );
}

void main() {
  test('MonacoHoverPart defaults to an untrusted plain markdown string', () {
    const MonacoHoverPart part = MonacoHoverPart(contents: 'plain', ordinal: 0);
    expect(part.markdown, isNull);
    final MonacoMarkdownString markdown = part.markdownContents;
    expect(markdown.value, 'plain');
    expect(markdown.isTrusted, isFalse);
    expect(markdown.supportHtml, isFalse);
    expect(markdown.supportThemeIcons, isFalse);
    expect(markdown.supportAlertSyntax, isFalse);
    expect(markdown.baseUri, isNull);
  });

  test(
    'HoverService forwards the provider MarkdownString flags to the part',
    () async {
      const MonacoMarkdownString input = MonacoMarkdownString(
        r'<kbd>Ctrl</kbd> $(zap) [run](command:doFoo)',
        isTrusted: true,
        supportHtml: true,
        supportThemeIcons: true,
        supportAlertSyntax: true,
        baseUri: 'https://example.com/base/',
      );
      final HoverService service = HoverService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: const _FlaggedHover(input),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final MonacoHover? hover = await service.provideHover(
        controller: controller,
        position: const Position(1, 1),
      );
      expect(hover, isNotNull);
      expect(hover!.contents, input.value);
      expect(hover.parts.single.markdown, input);
      expect(hover.parts.single.markdownContents.isTrusted, isTrue);
      expect(hover.parts.single.markdownContents.supportHtml, isTrue);
      expect(hover.parts.single.markdownContents.supportThemeIcons, isTrue);
      expect(hover.parts.single.markdownContents.supportAlertSyntax, isTrue);
      expect(
        hover.parts.single.markdownContents.baseUri,
        'https://example.com/base/',
      );
    },
  );

  test(
    'a plain-string provider result has no flags (backward compatible)',
    () async {
      final HoverService service = HoverService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: const _PlainHover('plain hover'),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final MonacoHover? hover = await service.provideHover(
        controller: controller,
        position: const Position(1, 1),
      );
      expect(hover!.markdown, isNull);
      expect(hover.parts.single.markdown, isNull);
      expect(hover.parts.single.markdownContents.value, 'plain hover');
      expect(hover.parts.single.markdownContents.isTrusted, isFalse);
    },
  );

  test('the long-line warning part carries isTrusted: true', () async {
    // `markdownHoverParticipant.ts:120-132`: `{ value, isTrusted: true }`.
    final MonacoEditorController controller = MonacoEditorController(
      text: 'aaaa bbbb cccc dddd eeee ffff',
      options: MonacoEditorOptions(
        extraOptions: <String, Object?>{'stopRenderingLineAfter': 10},
      ),
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[Selection(1, 20, 1, 20)]);
    final MonacoHover? hover = await HoverService().provideHover(
      controller: controller,
      position: const Position(1, 20),
    );
    final MonacoHoverPart warning = hover!.parts.first;
    expect(warning.markdownContents.isTrusted, isTrue);
    // `markdownHoverParticipant.ts:128-131`: the warning's link is
    // `[Don't Show Again](command:HIDE_LONG_LINE_WARNING_HOVER_ACTION_ID)`
    // and the markdown is `{ value, isTrusted: true }`.
    expect(
      warning.contents,
      contains(
        '[Don\'t Show Again](command:${HoverService.kHideLongLineWarningActionId})',
      ),
    );
    expect(warning.markdownContents.value, warning.contents);
    expect(warning.markdownContents.isTrusted, isTrue);
  });

  test('inlay hint command link part carries isTrusted: true', () {
    final InlayHintItem locationItem = InlayHintItem(
      MonacoInlayHint(
        position: const Position(1, 4),
        label: 'x',
        labelParts: <InlayHintLabelPart>[
          InlayHintLabelPart(
            label: 'cmd',
            location: MonacoLocation(range: Range(1, 1, 1, 1)),
            command: const MonacoCommand(id: 'a.b', title: 'AB'),
          ),
        ],
      ),
      InlayHintAnchor(Range(1, 1, 1, 4), InlayHintAnchorDirection.after),
      _NullInlayHintProvider(),
    );
    final List<MonacoHoverPart> locationOnly = InlayHintsHover.computeParts(
      part: RenderedInlayHintLabelPart(locationItem, 0),
      multiCursorModifier: MonacoMultiCursorModifier.altKey,
      isMacintosh: false,
    );
    // location + command → "Go to Definition (...), right click for more",
    // a plain sentence (not a link).
    final MonacoHoverPart hintPart = locationOnly.firstWhere(
      (MonacoHoverPart p) => p.ordinal == InlayHintsHover.linkHintOrdinal,
    );
    expect(hintPart.markdown, isNull);
    expect(hintPart.contents, contains('Go to Definition'));

    final InlayHintItem commandItem = InlayHintItem(
      MonacoInlayHint(
        position: const Position(1, 4),
        label: 'x',
        labelParts: <InlayHintLabelPart>[
          InlayHintLabelPart(
            label: 'cmd',
            command: const MonacoCommand(id: 'a.b', title: 'AB'),
          ),
        ],
      ),
      InlayHintAnchor(Range(1, 1, 1, 4), InlayHintAnchorDirection.after),
      _NullInlayHintProvider(),
    );
    final List<MonacoHoverPart> commandOnly = InlayHintsHover.computeParts(
      part: RenderedInlayHintLabelPart(commandItem, 0),
      multiCursorModifier: MonacoMultiCursorModifier.altKey,
      isMacintosh: false,
    );
    final MonacoHoverPart commandHintPart = commandOnly.firstWhere(
      (MonacoHoverPart p) => p.ordinal == InlayHintsHover.linkHintOrdinal,
    );
    expect(commandHintPart.markdownContents.isTrusted, isTrue);
    expect(commandHintPart.contents, startsWith('[Execute Command]('));
  });

  test('a verbosity update replaces the part and keeps the new flags', () async {
    // `markdownHoverParticipant.ts:558-576`: `_updateRenderedHoverPart` renders
    // the provider's new result in place of the old part.
    final HoverService service = HoverService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _VerbosityHover(),
    );
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
      languageId: 'dart',
    );
    addTearDown(controller.dispose);
    final MonacoHover? hover = await service.provideHover(
      controller: controller,
      position: const Position(1, 1),
    );
    expect(hover!.parts.single.markdown, isNull);
    final MonacoHover? updated = await service.updateHoverVerbosityLevel(
      hover: hover,
      partIndex: 0,
      action: MonacoHoverVerbosityAction.increase,
      controller: controller,
      position: const Position(1, 1),
    );
    expect(updated, isNotNull);
    final MonacoMarkdownString markdown =
        updated!.parts.single.markdownContents;
    expect(markdown.isTrusted, isTrue);
    expect(markdown.supportHtml, isTrue);
    expect(markdown.supportThemeIcons, isTrue);
    expect(markdown.supportAlertSyntax, isTrue);
    expect(markdown.baseUri, 'https://example.com/');
    expect(updated.contents, markdown.value);
  });
}

class _NullInlayHintProvider implements InlayHintProvider {
  @override
  Future<List<MonacoInlayHint>?> provideInlayHints(
    Document model,
    Range range,
    CancellationToken token,
  ) async => const <MonacoInlayHint>[];
}
