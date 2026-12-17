// Integration-seam tests for the CSS provider bindings
// (`lib/src/monaco/languages/css/css_provider_bindings.dart`): the diagnostics
// publisher/binding against a real `MarkerService` + `Document`, and the
// provider adapters that wrap the pure `CssLanguageService` in the existing
// language provider interfaces. Behaviour mirrors upstream
// `DiagnosticsAdapter` (validate on attach, debounce, clear on detach).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css_provider_bindings.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

void main() {
  group('CssDiagnosticsPublisher', () {
    test('validate writes markers under the owner and returns them', () {
      final MarkerService markers = MarkerService();
      final CssDiagnosticsPublisher publisher = CssDiagnosticsPublisher(
        service: CssLanguageService(),
        markers: markers,
      );
      final Document model = Document.create('a { color: red');

      final List<MarkerData> data = publisher.validate(model);
      expect(data, isNotEmpty);
      expect(
        markers.read(resource: model, owner: publisher.owner),
        hasLength(data.length),
      );
    });

    test('clear removes this owner\'s markers only', () {
      final MarkerService markers = MarkerService();
      final CssDiagnosticsPublisher publisher = CssDiagnosticsPublisher(
        service: CssLanguageService(),
        markers: markers,
      );
      final Document model = Document.create('a { color: red');
      publisher.validate(model);
      markers.setMarkers(model, 'other', <MarkerData>[
        MarkerData(
          range: Range(1, 1, 1, 2),
          message: 'x',
          severity: MarkerSeverity.info,
        ),
      ]);

      publisher.clear(model);
      expect(markers.read(resource: model, owner: publisher.owner), isEmpty);
      expect(markers.read(resource: model, owner: 'other'), hasLength(1));
    });

    test('valid document yields no markers', () {
      final MarkerService markers = MarkerService();
      final CssDiagnosticsPublisher publisher = CssDiagnosticsPublisher(
        service: CssLanguageService(),
        markers: markers,
      );
      final Document model = Document.create('a { color: red; }');
      expect(publisher.validate(model), isEmpty);
      expect(markers.read(resource: model), isEmpty);
    });
  });

  group('CssDiagnosticsBinding', () {
    test('attach validates immediately when validateOnAttach', () {
      final MarkerService markers = MarkerService();
      final CssDiagnosticsPublisher publisher = CssDiagnosticsPublisher(
        service: CssLanguageService(),
        markers: markers,
      );
      final CssDiagnosticsBinding binding =
          CssDiagnosticsBinding(publisher: publisher);
      final Document model = Document.create('a { color: red');

      binding.attach(model);
      expect(markers.read(resource: model, owner: publisher.owner), isNotEmpty);
      binding.dispose();
    });

    test('detach clears the model\'s markers', () {
      final MarkerService markers = MarkerService();
      final CssDiagnosticsPublisher publisher = CssDiagnosticsPublisher(
        service: CssLanguageService(),
        markers: markers,
      );
      final CssDiagnosticsBinding binding =
          CssDiagnosticsBinding(publisher: publisher);
      final Document model = Document.create('a { color: red');
      binding.attach(model);
      binding.detach(model);
      expect(markers.read(resource: model, owner: publisher.owner), isEmpty);
    });

    test('validateNow re-validates the current text', () {
      final MarkerService markers = MarkerService();
      final CssDiagnosticsPublisher publisher = CssDiagnosticsPublisher(
        service: CssLanguageService(),
        markers: markers,
      );
      final CssDiagnosticsBinding binding =
          CssDiagnosticsBinding(publisher: publisher);
      final Document model = Document.create('a { color: red');
      binding.attach(model);
      expect(markers.read(resource: model, owner: publisher.owner), isNotEmpty);

      // Fix the text and validate synchronously.
      model.setValue('a { color: red; }');
      final List<MarkerData> data = binding.validateNow(model);
      expect(data, isEmpty);
      expect(markers.read(resource: model, owner: publisher.owner), isEmpty);
      binding.dispose();
    });

    test('content change schedules a debounced revalidation', () async {
      final MarkerService markers = MarkerService();
      final CssDiagnosticsPublisher publisher = CssDiagnosticsPublisher(
        service: CssLanguageService(),
        markers: markers,
      );
      final CssDiagnosticsBinding binding = CssDiagnosticsBinding(
        publisher: publisher,
        debounce: const Duration(milliseconds: 10),
      );
      final Document model = Document.create('a { color: red; }');
      binding.attach(model);
      expect(markers.read(resource: model, owner: publisher.owner), isEmpty);

      model.setValue('a { color: red');
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(markers.read(resource: model, owner: publisher.owner), isNotEmpty);
      binding.dispose();
    });
  });
}
