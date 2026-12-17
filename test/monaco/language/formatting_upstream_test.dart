// Upstream-derived tests for the `format` contrib (MON-F-22).
//
// Upstream has no dedicated format unit test file; these cases are derived from
// `src/vs/editor/contrib/format/browser/format.ts` and `formatActions.ts`
// (provider selection, `FormattingConflicts`, cancellation through
// `EditorStateCancellationTokenSource`, range merging / intersecting edits,
// `FormattingEdit.execute` undo stops and selection tracking).
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection s(int sl, int sc, int pl, int pc) => Selection(sl, sc, pl, pc);
Selection caret(int line, int column) => s(line, column, line, column);

MonacoTextEdit edit(int sl, int sc, int el, int ec, String text) =>
    MonacoTextEdit(range: Range(sl, sc, el, ec), newText: text);

Future<void> flush() => Future<void>.delayed(Duration.zero);

class _DocProvider implements DocumentFormattingProvider {
  _DocProvider(this.onProvide, {this.extensionId});

  final Future<List<MonacoTextEdit>?> Function(
    Document model,
    CancellationToken token,
  ) onProvide;
  final String? extensionId;
  int calls = 0;
  Document? lastModel;
  CancellationToken? lastToken;

  @override
  Future<List<MonacoTextEdit>?> provideDocumentFormattingEdits(
    Document model,
    CancellationToken token,
  ) {
    calls++;
    lastModel = model;
    lastToken = token;
    return onProvide(model, token);
  }
}

class _IdentityDocProvider extends _DocProvider
    implements FormattingProviderIdentity {
  _IdentityDocProvider(
    super.onProvide, {
    required String super.extensionId,
  });
}

class _RangeProvider implements DocumentRangeFormattingProvider {
  _RangeProvider(this.onProvide, {this.extensionId});

  final Future<List<MonacoTextEdit>?> Function(
    Document model,
    Range range,
    CancellationToken token,
  ) onProvide;
  final String? extensionId;
  int calls = 0;
  final List<Range> requestedRanges = <Range>[];
  CancellationToken? lastToken;

  @override
  Future<List<MonacoTextEdit>?> provideDocumentRangeFormattingEdits(
    Document model,
    Range range,
    CancellationToken token,
  ) {
    calls++;
    requestedRanges.add(range);
    lastToken = token;
    return onProvide(model, range, token);
  }
}

class _IdentityRangeProvider extends _RangeProvider
    implements FormattingProviderIdentity {
  _IdentityRangeProvider(
    super.onProvide, {
    required String super.extensionId,
  });
}

class _PluralRangeProvider extends _RangeProvider
    implements DocumentRangesFormattingProvider {
  _PluralRangeProvider(super.onProvide);

  int pluralCalls = 0;
  List<Range>? lastRanges;

  @override
  Future<List<MonacoTextEdit>?> provideDocumentRangesFormattingEdits(
    Document model,
    List<Range> ranges,
    CancellationToken token,
  ) {
    pluralCalls++;
    lastRanges = List<Range>.of(ranges);
    lastToken = token;
    return onProvide(model, ranges.first, token);
  }
}

void main() {
  group('document formatting provider selection', () {
    test('selects the highest-priority provider and calls only that one',
        () async {
      final List<String> calls = <String>[];
      final DocumentFormattingService service = DocumentFormattingService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _DocProvider((Document model, CancellationToken token) async {
          calls.add('low');
          return <MonacoTextEdit>[edit(1, 1, 1, 4, 'LOW')];
        }),
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _DocProvider((Document model, CancellationToken token) async {
          calls.add('high');
          return <MonacoTextEdit>[edit(1, 1, 1, 4, 'HIGH')];
        }),
        priority: 10,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
        languageId: 'dart',
        formattingService: service,
      );
      addTearDown(controller.dispose);

      expect(controller.executeCommand('editor.action.formatDocument'), isTrue);
      await flush();
      expect(controller.value, 'HIGH bar');
      expect(calls, <String>['high']);
      controller.undo();
      expect(controller.value, 'foo bar');
    });

    test('range formatter acts as a synthetic document formatter', () async {
      final DocumentRangeFormattingService rangeService =
          DocumentRangeFormattingService();
      final _RangeProvider provider = _RangeProvider((
        Document model,
        Range range,
        CancellationToken token,
      ) async {
        return <MonacoTextEdit>[
          MonacoTextEdit(range: range, newText: 'FULL'),
        ];
      });
      rangeService.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar\nbaz',
        languageId: 'dart',
        rangeFormattingService: rangeService,
      );
      addTearDown(controller.dispose);

      // `formatDocument` is available when only a range provider exists.
      controller.executeCommand('editor.action.formatDocument');
      await flush();
      expect(controller.value, 'FULL');
      expect(provider.calls, 1);
      expect(
        provider.requestedRanges.single.startLineNumber,
        1,
      );
      expect(provider.requestedRanges.single.endLineNumber, 2);
      expect(provider.requestedRanges.single.endColumn, 4);
    });

    test(
      'document providers come first and the conflict selector can choose a '
      'synthetic range formatter',
      () async {
        final DocumentFormattingService service = DocumentFormattingService();
        final _DocProvider docProvider = _DocProvider((
          Document model,
          CancellationToken token,
        ) async {
          return <MonacoTextEdit>[edit(1, 1, 1, 4, 'DOC')];
        });
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: docProvider,
          priority: 10,
        );
        final DocumentRangeFormattingService rangeService =
            DocumentRangeFormattingService();
        final _RangeProvider rangeProvider = _RangeProvider((
          Document model,
          Range range,
          CancellationToken token,
        ) async {
          return <MonacoTextEdit>[
            MonacoTextEdit(range: range, newText: 'RANGE'),
          ];
        });
        rangeService.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: rangeProvider,
        );
        final List<FormattingKind> kinds = <FormattingKind>[];
        final List<FormattingMode> modes = <FormattingMode>[];
        final MonacoDisposable disposeSelector =
            FormattingConflicts.setFormatterSelector(
          (
            List<Object> formatters,
            Document document,
            FormattingMode mode,
            FormattingKind kind,
          ) async {
            kinds.add(kind);
            modes.add(mode);
            expect(document.getValue(), 'foo bar');
            expect(formatters.first, same(docProvider));
            expect(
              formatters.last,
              isA<RangeAsDocumentFormattingProvider>(),
            );
            return formatters.whereType<RangeAsDocumentFormattingProvider>().first;
          },
        );
        addTearDown(disposeSelector);

        final MonacoEditorController controller = MonacoEditorController(
          text: 'foo bar',
          languageId: 'dart',
          formattingService: service,
          rangeFormattingService: rangeService,
        );
        addTearDown(controller.dispose);

        controller.executeCommand('editor.action.formatDocument');
        await flush();
        expect(controller.value, 'RANGE');
        expect(docProvider.calls, 0);
        expect(rangeProvider.calls, 1);
        expect(kinds, <FormattingKind>[FormattingKind.file]);
        expect(modes, <FormattingMode>[FormattingMode.explicit]);
      },
    );

    test('a range provider with the same extension id is not duplicated',
        () async {
      final DocumentFormattingService service = DocumentFormattingService();
      final _IdentityDocProvider docProvider = _IdentityDocProvider(
        (Document model, CancellationToken token) async =>
            <MonacoTextEdit>[edit(1, 1, 1, 4, 'DOC')],
        extensionId: 'publisher.ext',
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: docProvider,
      );
      final DocumentRangeFormattingService rangeService =
          DocumentRangeFormattingService();
      final _IdentityRangeProvider rangeProvider = _IdentityRangeProvider(
        (Document model, Range range, CancellationToken token) async =>
            <MonacoTextEdit>[edit(1, 1, 1, 4, 'RANGE')],
        extensionId: 'publisher.ext',
      );
      rangeService.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: rangeProvider,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
        languageId: 'dart',
        formattingService: service,
        rangeFormattingService: rangeService,
      );
      addTearDown(controller.dispose);

      final List<DocumentFormattingProvider> formatters =
          service.documentFormattersFor(
        'dart',
        rangeFormattingService: rangeService,
      );
      expect(formatters, <DocumentFormattingProvider>[docProvider]);

      controller.executeCommand('editor.action.formatDocument');
      await flush();
      expect(controller.value, 'DOC bar');
      expect(rangeProvider.calls, 0);
    });

    test('a conflict selector returning null cancels formatting', () async {
      final DocumentFormattingService service = DocumentFormattingService();
      final _DocProvider provider = _DocProvider((
        Document model,
        CancellationToken token,
      ) async {
        return <MonacoTextEdit>[edit(1, 1, 1, 4, 'FMT')];
      });
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final List<FormattingKind> kinds = <FormattingKind>[];
      final MonacoDisposable disposeSelector =
          FormattingConflicts.setFormatterSelector(
        (
          List<Object> formatters,
          Document document,
          FormattingMode mode,
          FormattingKind kind,
        ) async {
          kinds.add(kind);
          return null;
        },
      );
      addTearDown(disposeSelector);
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
        languageId: 'dart',
        formattingService: service,
      );
      addTearDown(controller.dispose);

      controller.executeCommand('editor.action.formatDocument');
      await flush();
      expect(controller.value, 'foo bar');
      expect(provider.calls, 0);
      expect(kinds, <FormattingKind>[FormattingKind.file]);
    });

    test('a throwing provider is isolated (no edits, no crash)', () async {
      final DocumentFormattingService service = DocumentFormattingService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _DocProvider((Document model, CancellationToken token) async {
          throw StateError('boom');
        }),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
        languageId: 'dart',
        formattingService: service,
      );
      addTearDown(controller.dispose);

      expect(controller.executeCommand('editor.action.formatDocument'), isTrue);
      await flush();
      expect(controller.value, 'foo bar');
    });

    test('a pre-cancelled token does not call the provider', () async {
      final DocumentFormattingService service = DocumentFormattingService();
      final _DocProvider provider = _DocProvider((
        Document model,
        CancellationToken token,
      ) async {
        return <MonacoTextEdit>[edit(1, 1, 1, 4, 'FMT')];
      });
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller =
          MonacoEditorController(text: 'foo', languageId: 'dart');
      addTearDown(controller.dispose);
      final CancellationTokenSource cts = CancellationTokenSource();
      cts.cancel();
      expect(
        await service.provideFormatting(
          controller: controller,
          token: cts.token,
        ),
        isNull,
      );
      expect(provider.calls, 0);
    });
  });

  group('formatDocument command', () {
    test('applies multiple edits as one undo step', () async {
      final DocumentFormattingService service = DocumentFormattingService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _DocProvider((Document model, CancellationToken token) async {
          return <MonacoTextEdit>[
            edit(1, 1, 1, 4, 'AA'),
            edit(2, 1, 2, 4, 'BB'),
          ];
        }),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo\nbar',
        languageId: 'dart',
        formattingService: service,
      );
      addTearDown(controller.dispose);

      controller.executeCommand('editor.action.formatDocument');
      await flush();
      expect(controller.value, 'AA\nBB');
      controller.undo();
      expect(controller.value, 'foo\nbar');
      controller.redo();
      expect(controller.value, 'AA\nBB');
    });

    test('format edits are a separate undo step from preceding typing',
        () async {
      final DocumentFormattingService service = DocumentFormattingService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _DocProvider((Document model, CancellationToken token) async {
          return <MonacoTextEdit>[edit(1, 1, 1, 4, 'Z')];
        }),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo',
        languageId: 'dart',
        formattingService: service,
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 4)]);
      controller.applyTextInput(
        'fooX',
        selectionAnchorOffset: 4,
        selectionExtentOffset: 4,
      );
      expect(controller.value, 'fooX');

      controller.executeCommand('editor.action.formatDocument');
      await flush();
      expect(controller.value, 'ZX');
      controller.undo();
      expect(
        controller.value,
        'fooX',
        reason: 'undoing formatting must keep the typed text',
      );
      controller.undo();
      expect(controller.value, 'foo');
    });

    test('model change while the provider runs cancels the request', () async {
      final Completer<List<MonacoTextEdit>?> completer =
          Completer<List<MonacoTextEdit>?>();
      final DocumentFormattingService service = DocumentFormattingService();
      final _DocProvider provider = _DocProvider((
        Document model,
        CancellationToken token,
      ) {
        return completer.future;
      });
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo',
        languageId: 'dart',
        formattingService: service,
      );
      addTearDown(controller.dispose);

      controller.executeCommand('editor.action.formatDocument');
      await flush();
      expect(provider.calls, 1);
      expect(provider.lastToken!.isCancelled, isFalse);

      controller.value = 'changed';
      await flush();
      expect(
        provider.lastToken!.isCancelled,
        isTrue,
        reason: 'EditorStateCancellationTokenSource cancels on value change',
      );
      completer.complete(<MonacoTextEdit>[edit(1, 1, 1, 4, 'FMT')]);
      await flush();
      expect(controller.value, 'changed');
    });

    test('selection change while the provider runs cancels formatting',
        () async {
      final Completer<List<MonacoTextEdit>?> completer =
          Completer<List<MonacoTextEdit>?>();
      final DocumentFormattingService service = DocumentFormattingService();
      final _DocProvider provider = _DocProvider((
        Document model,
        CancellationToken token,
      ) {
        return completer.future;
      });
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
        languageId: 'dart',
        formattingService: service,
      );
      addTearDown(controller.dispose);

      controller.executeCommand('editor.action.formatDocument');
      await flush();
      controller.setSelections(<Selection>[caret(1, 4)]);
      await flush();
      expect(provider.lastToken!.isCancelled, isTrue);
      completer.complete(<MonacoTextEdit>[edit(1, 1, 1, 4, 'FMT')]);
      await flush();
      expect(controller.value, 'foo bar');
    });
  });

  group('formatSelection command', () {
    test('an empty selection formats the whole line', () async {
      final DocumentRangeFormattingService service =
          DocumentRangeFormattingService();
      final _RangeProvider provider = _RangeProvider((
        Document model,
        Range range,
        CancellationToken token,
      ) async {
        return <MonacoTextEdit>[
          MonacoTextEdit(range: range, newText: 'FULL'),
        ];
      });
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar\nbaz',
        languageId: 'dart',
        rangeFormattingService: service,
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 5)]);

      controller.executeCommand('editor.action.formatSelection');
      await flush();
      expect(controller.value, 'FULL\nbaz');
      final Range requested = provider.requestedRanges.single;
      expect(requested.startLineNumber, 1);
      expect(requested.startColumn, 1);
      expect(requested.endLineNumber, 1);
      expect(requested.endColumn, 8);
    });

    test('touching selections are merged before the provider is called',
        () async {
      final DocumentRangeFormattingService service =
          DocumentRangeFormattingService();
      final _RangeProvider provider = _RangeProvider((
        Document model,
        Range range,
        CancellationToken token,
      ) async {
        return const <MonacoTextEdit>[];
      });
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar baz',
        languageId: 'dart',
        rangeFormattingService: service,
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[s(1, 2, 1, 5), s(1, 5, 1, 7)]);

      controller.executeCommand('editor.action.formatSelection');
      await flush();
      expect(provider.calls, 1);
      final Range requested = provider.requestedRanges.single;
      expect(requested.startLineNumber, 1);
      expect(requested.startColumn, 2);
      expect(requested.endLineNumber, 1);
      expect(requested.endColumn, 7);
    });

    test(
      'intersecting edits merge the ranges and recompute the provider call',
      () async {
        final DocumentRangeFormattingService service =
            DocumentRangeFormattingService();
        final List<String> requested = <String>[];
        final _RangeProvider provider = _RangeProvider((
          Document model,
          Range range,
          CancellationToken token,
        ) async {
          final String key =
              '${range.startLineNumber}:${range.startColumn}-'
              '${range.endLineNumber}:${range.endColumn}';
          requested.add(key);
          if (key == '1:1-1:3') {
            // edit intersects the second range (1:5-1:7)
            return <MonacoTextEdit>[edit(1, 2, 1, 6, 'XXX')];
          }
          if (key == '1:5-1:7') {
            return <MonacoTextEdit>[edit(1, 5, 1, 7, 'YYY')];
          }
          if (key == '1:1-1:7') {
            return <MonacoTextEdit>[edit(1, 1, 1, 7, 'MERGED')];
          }
          return const <MonacoTextEdit>[];
        });
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: provider,
        );
        final MonacoEditorController controller = MonacoEditorController(
          text: 'abcdefghij',
          languageId: 'dart',
          rangeFormattingService: service,
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[s(1, 1, 1, 3), s(1, 5, 1, 7)]);

        controller.executeCommand('editor.action.formatSelection');
        await flush();
        expect(requested, <String>['1:1-1:3', '1:5-1:7', '1:1-1:7']);
        expect(controller.value, 'MERGEDghij');
      },
    );

    test('a plural range provider receives all normalized ranges once',
        () async {
      final DocumentRangeFormattingService service =
          DocumentRangeFormattingService();
      final _PluralRangeProvider provider = _PluralRangeProvider((
        Document model,
        Range range,
        CancellationToken token,
      ) async {
        return <MonacoTextEdit>[edit(1, 1, 1, 3, 'AA')];
      });
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abcdef\nghijkl',
        languageId: 'dart',
        rangeFormattingService: service,
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[s(1, 1, 1, 3), s(2, 1, 2, 3)]);

      controller.executeCommand('editor.action.formatSelection');
      await flush();
      expect(provider.pluralCalls, 1);
      expect(provider.calls, 0);
      expect(provider.lastRanges!.length, 2);
      expect(provider.lastRanges![0].startLineNumber, 1);
      expect(provider.lastRanges![1].startLineNumber, 2);
      expect(controller.value, 'AAcdef\nghijkl');
    });

    test('applies edits for multiple selections and maps the selections',
        () async {
      final DocumentRangeFormattingService service =
          DocumentRangeFormattingService();
      final _RangeProvider provider = _RangeProvider((
        Document model,
        Range range,
        CancellationToken token,
      ) async {
        return <MonacoTextEdit>[
          MonacoTextEdit(
            range: range,
            newText: range.startLineNumber == 1 ? 'AA' : 'BB',
          ),
        ];
      });
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo\nbar',
        languageId: 'dart',
        rangeFormattingService: service,
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[s(1, 1, 1, 4), s(2, 1, 2, 4)]);

      controller.executeCommand('editor.action.formatSelection');
      await flush();
      expect(controller.value, 'AA\nBB');
      expect(controller.selections.length, 2);
      expect(controller.selections[0].startLineNumber, 1);
      expect(controller.selections[0].startColumn, 1);
      expect(controller.selections[0].endColumn, 3);
      expect(controller.selections[1].startLineNumber, 2);
      expect(controller.selections[1].endColumn, 3);
    });

    test('selection is tracked through the formatting edit', () async {
      final DocumentRangeFormattingService service =
          DocumentRangeFormattingService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _RangeProvider((
          Document model,
          Range range,
          CancellationToken token,
        ) async {
          return <MonacoTextEdit>[
            MonacoTextEdit(range: range, newText: 'FORMATTED'),
          ];
        }),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
        languageId: 'dart',
        rangeFormattingService: service,
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[s(1, 2, 1, 4)]);

      controller.executeCommand('editor.action.formatSelection');
      await flush();
      expect(controller.value, 'fFORMATTED bar');
      final Selection selection = controller.selections.single;
      expect(selection.startColumn, 2);
      expect(selection.endColumn, 11);
    });

    test('selection change while the provider runs cancels formatting', () async {
      final Completer<List<MonacoTextEdit>?> completer =
          Completer<List<MonacoTextEdit>?>();
      final DocumentRangeFormattingService service =
          DocumentRangeFormattingService();
      final _RangeProvider provider = _RangeProvider((
        Document model,
        Range range,
        CancellationToken token,
      ) {
        return completer.future;
      });
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
        languageId: 'dart',
        rangeFormattingService: service,
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[s(1, 1, 1, 4)]);

      controller.executeCommand('editor.action.formatSelection');
      await flush();
      controller.setSelections(<Selection>[caret(1, 1)]);
      await flush();
      expect(provider.lastToken!.isCancelled, isTrue);
      completer.complete(<MonacoTextEdit>[edit(1, 1, 1, 4, 'FMT')]);
      await flush();
      expect(controller.value, 'foo bar');
    });

    test('selection formatting is a separate undo step and is undoable',
        () async {
      final DocumentRangeFormattingService service =
          DocumentRangeFormattingService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _RangeProvider((
          Document model,
          Range range,
          CancellationToken token,
        ) async {
          return <MonacoTextEdit>[
            MonacoTextEdit(range: range, newText: 'X'),
          ];
        }),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
        languageId: 'dart',
        rangeFormattingService: service,
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[s(1, 2, 1, 4)]);
      controller.applyTextInput(
        'foo bar!',
        selectionAnchorOffset: 9,
        selectionExtentOffset: 9,
      );
      controller.setSelections(<Selection>[s(1, 2, 1, 4)]);
      controller.executeCommand('editor.action.formatSelection');
      await flush();
      expect(controller.value, 'fX bar!');
      controller.undo();
      expect(controller.value, 'foo bar!');
      controller.undo();
      expect(controller.value, 'foo bar');
    });
  });
}
