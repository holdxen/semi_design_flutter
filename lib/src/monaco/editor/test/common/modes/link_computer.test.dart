// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/modes/linkComputer.test.ts
// @bfbf12b (286 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../common/core/range.dart' show Range;
import '../../../common/languages/link_computer.dart'
    show ILink, ILinkComputerTarget, computeLinks;

class SimpleLinkComputerTarget implements ILinkComputerTarget {
  SimpleLinkComputerTarget(this._lines);

  final List<String> _lines;

  @override
  int getLineCount() => _lines.length;

  @override
  String getLineContent(int lineNumber) => _lines[lineNumber - 1];
}

List<ILink> myComputeLinks(List<String> lines) =>
    computeLinks(SimpleLinkComputerTarget(lines));

void assertEq(Object? actual, Object? expected) {
  if (actual != expected) {
    throw StateError('mismatch: $actual != $expected');
  }
}

void assertLink(String text, String extractedLink) {
  int startColumn = 0;
  int endColumn = 0;
  int i = 0;
  for (i = 0; i < extractedLink.length; i++) {
    final String chr = extractedLink[i];
    if (chr != ' ' && chr != '\t') {
      startColumn = i + 1;
      break;
    }
  }
  for (i = extractedLink.length - 1; i >= 0; i--) {
    final String chr = extractedLink[i];
    if (chr != ' ' && chr != '\t') {
      endColumn = i + 2;
      break;
    }
  }

  final List<ILink> r = myComputeLinks(<String>[text]);
  if (r.length != 1) {
    throw StateError('mismatch: $r');
  }
  final Range range = r[0].range;
  assertEq(range.startLineNumber, 1);
  assertEq(range.startColumn, startColumn);
  assertEq(range.endLineNumber, 1);
  assertEq(range.endColumn, endColumn);
  assertEq(r[0].url, extractedLink.substring(startColumn - 1, endColumn - 1));
}

void runAll() {
  // suite('Editor Modes - Link Computer')
  {
    // test('Null model')
    final List<ILink> r = computeLinks(null);
    assertEq(r.length, 0);
  }
  // test('Parsing')
  assertLink(
    'x = "http://foo.bar";',
    '     http://foo.bar  ',
  );
  assertLink(
    'x = (http://foo.bar);',
    '     http://foo.bar  ',
  );
  assertLink(
    'x = [http://foo.bar];',
    '     http://foo.bar  ',
  );
  assertLink(
    'x = \'http://foo.bar\';',
    '     http://foo.bar  ',
  );
  assertLink(
    'x =  http://foo.bar ;',
    '     http://foo.bar  ',
  );
  assertLink(
    'x = <http://foo.bar>;',
    '     http://foo.bar  ',
  );
  assertLink(
    'x = {http://foo.bar};',
    '     http://foo.bar  ',
  );
  assertLink(
    '(see http://foo.bar)',
    '     http://foo.bar  ',
  );
  assertLink(
    '[see http://foo.bar]',
    '     http://foo.bar  ',
  );
  assertLink(
    '{see http://foo.bar}',
    '     http://foo.bar  ',
  );
  assertLink(
    '<see http://foo.bar>',
    '     http://foo.bar  ',
  );
  assertLink(
    '<url>http://mylink.com</url>',
    '     http://mylink.com      ',
  );
  assertLink(
    '// Click here to learn more. https://go.microsoft.com/fwlink/?LinkID=513275&clcid=0x409',
    '                             https://go.microsoft.com/fwlink/?LinkID=513275&clcid=0x409',
  );
  assertLink(
    '// Click here to learn more. https://msdn.microsoft.com/en-us/library/windows/desktop/aa365247(v=vs.85).aspx',
    '                             https://msdn.microsoft.com/en-us/library/windows/desktop/aa365247(v=vs.85).aspx',
  );
  assertLink(
    '// https://github.com/projectkudu/kudu/blob/master/Kudu.Core/Scripts/selectNodeVersion.js',
    '   https://github.com/projectkudu/kudu/blob/master/Kudu.Core/Scripts/selectNodeVersion.js',
  );
  assertLink(
    '<!-- !!! Do not remove !!!   WebContentRef(link:https://go.microsoft.com/fwlink/?LinkId=166007, area:Admin, updated:2015, nextUpdate:2016, tags:SqlServer)   !!! Do not remove !!! -->',
    '                                                https://go.microsoft.com/fwlink/?LinkId=166007                                                                                        ',
  );
  assertLink(
    'For instructions, see https://go.microsoft.com/fwlink/?LinkId=166007.</value>',
    '                      https://go.microsoft.com/fwlink/?LinkId=166007         ',
  );
  assertLink(
    'For instructions, see https://msdn.microsoft.com/en-us/library/windows/desktop/aa365247(v=vs.85).aspx.</value>',
    '                      https://msdn.microsoft.com/en-us/library/windows/desktop/aa365247(v=vs.85).aspx         ',
  );
  assertLink(
    'x = "https://en.wikipedia.org/wiki/Zürich";',
    '     https://en.wikipedia.org/wiki/Zürich  ',
  );
  assertLink(
    '請參閱 http://go.microsoft.com/fwlink/?LinkId=761051。',
    '    http://go.microsoft.com/fwlink/?LinkId=761051 ',
  );
  assertLink(
    '（請參閱 http://go.microsoft.com/fwlink/?LinkId=761051）',
    '     http://go.microsoft.com/fwlink/?LinkId=761051 ',
  );
  assertLink(
    'x = "file:///foo.bar";',
    '     file:///foo.bar  ',
  );
  assertLink(
    'x = "file://c:/foo.bar";',
    '     file://c:/foo.bar  ',
  );
  assertLink(
    'x = "file://shares/foo.bar";',
    '     file://shares/foo.bar  ',
  );
  assertLink(
    'x = "file://shäres/foo.bar";',
    '     file://shäres/foo.bar  ',
  );
  assertLink(
    'Some text, then http://www.bing.com.',
    '                http://www.bing.com ',
  );
  assertLink(
    'let url = `http://***/_api/web/lists/GetByTitle(\'Teambuildingaanvragen\')/items`;',
    '           http://***/_api/web/lists/GetByTitle(\'Teambuildingaanvragen\')/items  ',
  );
  assertLink(
    '7. At this point, ServiceMain has been called.  There is no functionality presently in ServiceMain, but you can consult the [MSDN documentation](https://msdn.microsoft.com/en-us/library/windows/desktop/ms687414(v=vs.85).aspx) to add functionality as desired!',
    '                                                                                                                                                 https://msdn.microsoft.com/en-us/library/windows/desktop/ms687414(v=vs.85).aspx                                  ',
  );
  assertLink(
    'let x = "http://[::1]:5000/connect/token"',
    '         http://[::1]:5000/connect/token  ',
  );
  assertLink(
    '2. Navigate to **https://portal.azure.com**',
    '                 https://portal.azure.com  ',
  );
  assertLink(
    'POST|https://portal.azure.com|2019-12-05|',
    '     https://portal.azure.com            ',
  );
  assertLink(
    'aa  https://foo.bar/[this is foo site]  aa',
    '    https://foo.bar/[this is foo site]    ',
  );
  assertLink(
    'aa  http://tree-mark.chips.jp/レーズン＆ベリーミックス  aa',
    '    http://tree-mark.chips.jp/レーズン＆ベリーミックス    ',
  );
  assertLink(
    'aa  https://zh.wikipedia.org/wiki/【我推的孩子】 aa',
    '    https://zh.wikipedia.org/wiki/【我推的孩子】   ',
  );
  assertLink(
    'aa  https://zh.wikipedia.org/wiki/《新青年》编辑部旧址 aa',
    '    https://zh.wikipedia.org/wiki/《新青年》编辑部旧址   ',
  );
  assertLink(
    'aa  https://zh.wikipedia.org/wiki/“常凯申”误译事件 aa',
    '    https://zh.wikipedia.org/wiki/“常凯申”误译事件   ',
  );
  assertLink(
    'https://site.web/page.html: blah blah blah',
    'https://site.web/page.html                ',
  );
  assertLink(
    '"This file has been converted from https://github.com/jeff-hykin/better-c-syntax/blob/master/autogenerated/c.tmLanguage.json",',
    '                                   https://github.com/jeff-hykin/better-c-syntax/blob/master/autogenerated/c.tmLanguage.json  ',
  );
  assertLink(
    ' * {@link https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/Promise/withResolvers|Promise.withResolvers}',
    '          https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/Promise/withResolvers                       ',
  );
}
