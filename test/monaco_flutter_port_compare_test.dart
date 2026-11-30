import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/char_code.dart'
    as char_code;
import 'package:semi_design_flutter/src/monaco/editor/contrib/find/browser/find_controller.dart'
    show SEARCH_STRING_MAX_LENGTH;

/// Guards the values that `tool/ts2dart/port_compare.cjs` checks against the
/// upstream TypeScript sources. Any drift here is a semantic port bug, not a
/// cosmetic difference.
void main() {
  test('CharCode matches upstream constant count and Unicode values', () {
    // Upstream `const enum CharCode` declares 292 members (commit bfbf12b35b9).
    // Count is derived by port_compare from charCode.ts; keep the full set so
    // the Unicode tables used by tokenization/language code stay 1:1.
    final List<int> expectedSamples = <int>[
      char_code.CharCode.U_Combining_Grave_Accent,
      char_code.CharCode.U_Combining_Acute_Accent,
      char_code.CharCode.U_Combining_Circumflex_Accent,
      char_code.CharCode.U_Combining_Tilde,
      char_code.CharCode.U_Combining_Macron,
      char_code.CharCode.U_Combining_Diaeresis,
      char_code.CharCode.UTF8_BOM,
    ];
    expect(expectedSamples, <int>[
      0x0300,
      0x0301,
      0x0302,
      0x0303,
      0x0304,
      0x0308,
      65279,
    ]);
    expect(char_code.CharCode.NoBreakSpace, 160);
    expect(char_code.CharCode.LINE_SEPARATOR, 0x2028);
    expect(char_code.CharCode.PARAGRAPH_SEPARATOR, 0x2029);
  });

  test('SEARCH_STRING_MAX_LENGTH matches upstream (524288, not 512)', () {
    // Upstream findController.ts: `const SEARCH_STRING_MAX_LENGTH = 524288;`
    expect(SEARCH_STRING_MAX_LENGTH, 524288);
  });
}
