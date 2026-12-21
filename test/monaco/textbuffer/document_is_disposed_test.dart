// Upstream-derived tests for `Document.isDisposed`.
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/model.ts:972` — `ITextModel.isDisposed(): boolean`;
//   * `src/vs/editor/common/model/textModel.ts:259` — `private _isDisposed`;
//     `:374` initialised to `false`; `:418` set to `true` in `dispose()`
//     (`:414-432`); `:645-646` `isDisposed()` returns `_isDisposed`.
//
// The port's model layer is `Document` (`lib/src/monaco/textbuffer/document.dart`);
// upstream's `_assertNotDisposed()` guards (`textModel.ts:443-447`) are not
// ported, so these tests pin the flag and disposal semantics only.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

void main() {
  group('Document.isDisposed', () {
    test('is false while alive and true after dispose', () {
      final Document document = Document.create('abc\ndef');
      expect(document.isDisposed, isFalse);

      document.dispose();
      expect(document.isDisposed, isTrue);
    });

    test('a fresh document starts alive', () {
      final Document document = Document.create('');
      addTearDown(document.dispose);
      expect(document.isDisposed, isFalse);
    });

    test('repeated dispose is a no-op and keeps isDisposed true', () {
      final Document document = Document.create('abc');
      int contentEvents = 0;
      document.addContentListener((DocumentContentChangedEvent event) {
        contentEvents++;
      });

      document.dispose();
      expect(document.isDisposed, isTrue);
      // Listeners were released by the first dispose (existing behaviour).
      document.setValue('xyz');
      expect(contentEvents, 0);

      // A second dispose must not throw or re-run the release; upstream's
      // `IDisposable.dispose` contract is idempotent.
      expect(() => document.dispose(), returnsNormally);
      expect(document.isDisposed, isTrue);
      document.setValue('again');
      expect(contentEvents, 0);
    });

    test('TextModel.dispose disposes its document', () {
      final TextModel model = TextModel.wrap(Document.create('abc'))..attach();
      expect(model.document.isDisposed, isFalse);

      model.dispose();
      expect(model.document.isDisposed, isTrue);
    });
  });
}
