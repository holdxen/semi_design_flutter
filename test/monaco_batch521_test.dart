// 1:1 replay of editor/test/common/services/textResourceConfigurationService.test.ts.
import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/test/common/services/text_resource_configuration_service.test.dart'
    as official;

void main() {
  test('the official TextResourceConfigurationService suite runs', () async {
    await official.runAll();
  });
}
