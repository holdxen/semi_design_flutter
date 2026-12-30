// Candidate-scored provider walk for `LinkedEditingRangeService` — MON-F-52
// residual (the language-feature services still on the language-id-only
// registry arm).
//
// Upstream evidence (VS Code `src/vs/editor/`, bfbf12b35b9):
//
//  * `contrib/linkedEditing/browser/linkedEditing.ts:456-470`
//        function getLinkedEditingRanges(providers, model, position, token) {
//            const orderedByScore = providers.ordered(model);
//            // in order of score ask the linked editing range provider
//            // until someone response with a good result (good = not null)
//            return first(orderedByScore.map(provider => async () => { … }),
//                result => !!result && arrays.isNonEmptyArray(result?.ranges));
//        }
//    So the walk is `ordered(model)` — candidate-scored — and the winner is
//    the first provider that returns a non-null result with a non-empty
//    `ranges`; a provider that throws is caught (`onUnexpectedExternalError`)
//    and contributes nothing.
//  * `common/languageFeatureRegistry.ts:134-140,158-167` — `ordered(model)`
//    runs `_updateScores(model, recursive)` and visits `_entries` with
//    `_score > 0` in `_compareByScoreAndTime` order (`:210-232`: score
//    descending, non-builtin before builtin, later registration first).
//  * `common/languageFeatureRegistry.ts:171-207` — `_updateScores` scores
//    every selector against the model (`:189`, incl. scheme/pattern/glob and
//    the `shouldSynchronizeModel` sync gate) plus the exclusive takeover
//    (`:191-203`).
//  * `common/languageSelector.ts:45-60,66-68,78-126` — string/filter scoring:
//    10 for an exact language/scheme/pattern match, 5 for `'*'`, 0 otherwise,
//    and 0 for everything (except `hasAccessToAllModels`) on an
//    unsynchronized (> 50 MB) model.
//
// The legacy `providersFor(languageId)` arm only consults
// `LanguageSelector.matches(id)` (`language_features.dart:424-431`), which
// cannot see `scheme`, `globPattern` or the synchronization gate.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/linked_editing.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _documentUri = 'file:///work/main.dart';
const String _untitledUri = 'untitled:Untitled-1';

final LinkedEditingRanges _highRanges = LinkedEditingRanges(
  ranges: <Range>[Range(1, 1, 1, 4)],
);
final LinkedEditingRanges _lowRanges = LinkedEditingRanges(
  ranges: <Range>[Range(1, 2, 1, 5)],
);

class _Provider implements LinkedEditingRangeProvider {
  _Provider(this.name, {this.order, this.throwError = false, this.result});

  final String name;
  final List<String>? order;
  final bool throwError;

  /// Returned verbatim; null → the provider answers "no ranges" (upstream
  /// `undefined`), which the `first(...)` walk skips.
  final LinkedEditingRanges? result;
  int calls = 0;

  @override
  Future<LinkedEditingRanges?> provideLinkedEditingRanges(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls++;
    order?.add(name);
    if (throwError) throw StateError('linked editing failed');
    return result;
  }
}

MonacoEditorController _controller({
  String languageId = 'dart',
  String? documentUri = _documentUri,
}) => MonacoEditorController(
  text: '<div></div>',
  languageId: languageId,
  documentUri: documentUri,
);

void main() {
  group('linkedEditing.ts:457 — providers.ordered(model)', () {
    test('(a) a scheme-only registration the language-id arm misses is reached',
        () async {
      final LinkedEditingRangeService service = LinkedEditingRangeService();
      final _Provider scheme = _Provider('scheme', result: _highRanges);
      service.registry.register(
        selector: const LanguageSelector.filter(scheme: 'file'),
        provider: scheme,
      );
      final MonacoEditorController controller = _controller();
      final LinkedEditingRanges? ranges = await service.provideRanges(
        controller: controller,
        position: const Position(1, 2),
      );
      expect(scheme.calls, 1, reason: 'ordered(model) scores `scheme:"file"` 10');
      expect(ranges, same(_highRanges));
      controller.dispose();
    });

    test('(a) a glob-only registration the language-id arm misses is reached',
        () async {
      final LinkedEditingRangeService service = LinkedEditingRangeService();
      final _Provider glob = _Provider('glob', result: _highRanges);
      service.registry.register(
        selector: const LanguageSelector.globPattern('**/*.dart'),
        provider: glob,
      );
      final MonacoEditorController controller = _controller();
      final LinkedEditingRanges? ranges = await service.provideRanges(
        controller: controller,
        position: const Position(1, 2),
      );
      expect(glob.calls, 1, reason: 'ordered(model) scores the matching glob 10');
      expect(ranges, same(_highRanges));
      controller.dispose();
    });

    test('(a) converse: language matches but the scheme excludes → not reached',
        () async {
      final LinkedEditingRangeService service = LinkedEditingRangeService();
      final _Provider scheme = _Provider('scheme', result: _highRanges);
      service.registry.register(
        selector: const LanguageSelector.filter(
          language: 'dart',
          scheme: 'file',
        ),
        provider: scheme,
      );
      final MonacoEditorController controller = _controller(
        documentUri: _untitledUri,
      );
      expect(
        await service.provideRanges(
          controller: controller,
          position: const Position(1, 2),
        ),
        isNull,
        reason: 'score 0 on an `untitled:` URI → ordered(model) drops it '
            '(languageSelector.ts:82-85)',
      );
      expect(scheme.calls, 0);
      controller.dispose();
    });

    test('(a) converse: language matches but the glob excludes → not reached',
        () async {
      final LinkedEditingRangeService service = LinkedEditingRangeService();
      final _Provider glob = _Provider('glob', result: _highRanges);
      service.registry.register(
        selector: const LanguageSelector.filter(
          language: 'dart',
          globPattern: '**/*.js',
        ),
        provider: glob,
      );
      final MonacoEditorController controller = _controller();
      expect(
        await service.provideRanges(
          controller: controller,
          position: const Position(1, 2),
        ),
        isNull,
        reason: 'languageSelector.ts:124 zeroes the whole filter score',
      );
      expect(glob.calls, 0);
      controller.dispose();
    });

    test('(b) the 50 MB sync gate drops ordinary registrations', () async {
      final _Provider ordinary = _Provider('ordinary', result: _highRanges);
      final _Provider allModels = _Provider('all-models'); // answers null
      final LinkedEditingRangeService service = LinkedEditingRangeService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: ordinary,
      );
      service.registry.register(
        selector: const LanguageSelector.language(
          'dart',
          hasAccessToAllModels: true,
        ),
        provider: allModels,
      );
      final Document tooLarge = Document.create('a' * (kModelSyncLimit + 1));
      final MonacoEditorController big = MonacoEditorController(
        model: tooLarge,
        languageId: 'dart',
        documentUri: _documentUri,
      );
      expect(
        await service.provideRanges(
          controller: big,
          position: const Position(1, 1),
        ),
        isNull,
        reason: 'only the hasAccessToAllModels registration survives, and it '
            'answers null → first(...) finds nothing',
      );
      expect(
        ordinary.calls,
        0,
        reason: 'languageSelector.ts:66-68: score 0 without synchronization',
      );
      expect(allModels.calls, 1, reason: 'hasAccessToAllModels escapes the gate');
      big.dispose();
      tooLarge.dispose();

      // Control: the same registry on a small model still asks the ordinary
      // provider, so the drop above is the size gate alone.
      final Document small = Document.create('ab');
      final MonacoEditorController normal = MonacoEditorController(
        model: small,
        languageId: 'dart',
        documentUri: _documentUri,
      );
      expect(
        await service.provideRanges(
          controller: normal,
          position: const Position(1, 1),
        ),
        same(_highRanges),
        reason: 'all-models answers null, so the walk continues to ordinary',
      );
      expect(ordinary.calls, 1, reason: 'control: small model is synchronized');
      normal.dispose();
      small.dispose();
    });

    test('(c) a plain language-id registration still works (regression)',
        () async {
      final LinkedEditingRangeService service = LinkedEditingRangeService();
      final _Provider plain = _Provider('plain', result: _highRanges);
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: plain,
      );
      final MonacoEditorController withUri = _controller();
      expect(
        await service.provideRanges(
          controller: withUri,
          position: const Position(1, 2),
        ),
        same(_highRanges),
      );
      withUri.dispose();

      final MonacoEditorController withoutUri = _controller(
        documentUri: null,
      );
      expect(
        await service.provideRanges(
          controller: withoutUri,
          position: const Position(1, 2),
        ),
        same(_highRanges),
        reason: 'a candidate without a URI still scores a language-only '
            'selector 10',
      );
      expect(plain.calls, 2);
      withoutUri.dispose();
    });

    test('(d) score order, not registration order, decides the winner '
        '(languageFeatureRegistry.ts:210-232)', () async {
      final List<String> order = <String>[];
      final LinkedEditingRangeService service = LinkedEditingRangeService();
      // Registered in the opposite order to their scores: `language:'dart'`
      // scores 10, `language:'*'` scores 5 (`languageSelector.ts:54-57,91-92`).
      final _Provider high = _Provider(
        'high',
        order: order,
        result: _highRanges,
      );
      final _Provider low = _Provider('low', order: order, result: _lowRanges);
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: high,
      );
      service.registry.register(
        selector: const LanguageSelector.language('*'),
        provider: low,
      );
      final MonacoEditorController controller = _controller();
      expect(
        await service.provideRanges(
          controller: controller,
          position: const Position(1, 2),
        ),
        same(_highRanges),
        reason: 'score 10 is asked before score 5',
      );
      expect(
        order,
        <String>['high'],
        reason: 'first(...) stops at the first non-null, non-empty result, so '
            'the lower-scoring provider is never reached '
            '(linkedEditing.ts:462-468)',
      );
      expect(high.calls, 1);
      expect(low.calls, 0, reason: 'score 5 comes after score 10');
      controller.dispose();
    });

    test('(d) equal scores keep the later registration first', () async {
      // Both answer null, so the whole tie order is observable.
      final List<String> order = <String>[];
      final LinkedEditingRangeService tie = LinkedEditingRangeService();
      tie.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider('first', order: order),
      );
      tie.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider('second', order: order),
      );
      final MonacoEditorController controller = _controller();
      expect(
        await tie.provideRanges(
          controller: controller,
          position: const Position(1, 2),
        ),
        isNull,
      );
      expect(
        order,
        <String>['second', 'first'],
        reason: '`_time` descending on equal scores '
            '(languageFeatureRegistry.ts:226-231)',
      );
      controller.dispose();

      // When both answer non-empty the walk stops at the later registration.
      final List<String> winnerOrder = <String>[];
      final LinkedEditingRangeService both = LinkedEditingRangeService();
      both.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider('first', order: winnerOrder, result: _lowRanges),
      );
      both.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider('second', order: winnerOrder, result: _highRanges),
      );
      final MonacoEditorController c2 = _controller();
      expect(
        await both.provideRanges(
          controller: c2,
          position: const Position(1, 2),
        ),
        same(_highRanges),
        reason: 'first(...) stops at the first non-null, non-empty result',
      );
      expect(winnerOrder, <String>['second']);
      c2.dispose();
    });

    test('(d) first non-empty wins: null and empty answers fall through',
        () async {
      final LinkedEditingRangeService service = LinkedEditingRangeService();
      // Registered best-first: the tie rule (`_time` descending) then asks
      // them null → empty → good, which is the order `first(...)` needs to
      // demonstrate the fall-through.
      final _Provider goodFirst = _Provider('good', result: _lowRanges);
      final _Provider emptySecond = _Provider(
        'empty',
        result: LinkedEditingRanges(ranges: <Range>[]),
      );
      final _Provider nullLast = _Provider('null'); // answers null
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: goodFirst,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: emptySecond,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: nullLast,
      );
      final MonacoEditorController controller = _controller();
      expect(
        await service.provideRanges(
          controller: controller,
          position: const Position(1, 2),
        ),
        same(_lowRanges),
        reason: 'linkedEditing.ts:468 — `!!result && isNonEmptyArray(ranges)`',
      );
      expect(nullLast.calls, 1);
      expect(emptySecond.calls, 1);
      expect(goodFirst.calls, 1);
      controller.dispose();
    });

    test('(f) a throwing provider is isolated (onUnexpectedExternalError)',
        () async {
      final List<String> order = <String>[];
      final LinkedEditingRangeService service = LinkedEditingRangeService();
      // `good` is registered first, so the tie rule asks `boom` first: the
      // throw happens before any result exists and must be swallowed.
      final _Provider good = _Provider(
        'good',
        order: order,
        result: _highRanges,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: good,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider('boom', order: order, throwError: true),
      );
      final MonacoEditorController controller = _controller();
      expect(
        await service.provideRanges(
          controller: controller,
          position: const Position(1, 2),
        ),
        same(_highRanges),
      );
      expect(
        order,
        <String>['boom', 'good'],
        reason: 'the throw is caught and the walk continues '
            '(linkedEditing.ts:464-466)',
      );
      expect(good.calls, 1);
      controller.dispose();

      // A throwing provider on its own yields null instead of an error.
      final LinkedEditingRangeService alone = LinkedEditingRangeService();
      alone.registry.register(
        selector: const LanguageSelector.filter(scheme: 'file'),
        provider: _Provider('boom', throwError: true),
      );
      final MonacoEditorController c2 = _controller();
      expect(
        await alone.provideRanges(
          controller: c2,
          position: const Position(1, 2),
        ),
        isNull,
      );
      c2.dispose();
    });

    test('(g) the legacy providersFor(languageId) arm is unchanged', () async {
      final LinkedEditingRangeService service = LinkedEditingRangeService();
      final _Provider scheme = _Provider('scheme', result: _highRanges);
      service.registry.register(
        selector: const LanguageSelector.filter(
          language: 'dart',
          scheme: 'file',
        ),
        provider: scheme,
      );
      final _Provider other = _Provider('other', result: _lowRanges);
      service.registry.register(
        selector: const LanguageSelector.language('json'),
        provider: other,
      );
      // Language-id-only: the scheme constraint is invisible here, exactly as
      // before this gap was closed.
      final List<LinkedEditingRangeProvider> dartProviders = service.registry
          .providersFor('dart');
      expect(dartProviders, hasLength(1));
      expect(dartProviders.single, same(scheme));
      final List<LinkedEditingRangeProvider> jsonProviders = service.registry
          .providersFor('json');
      expect(jsonProviders, hasLength(1));
      expect(jsonProviders.single, same(other));
      expect(service.registry.providersFor('go'), isEmpty);

      // … while the service itself no longer uses that arm.
      final MonacoEditorController controller = _controller(
        documentUri: _untitledUri,
      );
      expect(
        await service.provideRanges(
          controller: controller,
          position: const Position(1, 2),
        ),
        isNull,
      );
      expect(scheme.calls, 0, reason: 'the service scores the candidate');
      controller.dispose();
    });
  });
}
