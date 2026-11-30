// batch869 mirror data table (record-replay, no hand-written expectations).
// Rendered into
//   lib/src/monaco/editor/contrib/section_headers/test/browser/sectionHeaders.test.dart
// by tool/ts2dart/_gen_batch869.py.
//
// The official tree has no sectionHeaders.test.ts, so the truth embedded below
// is the byte-for-byte output of tool/ts2dart/_batch869_truth.cjs, which drives
// the REAL TypeScript SectionHeaderDetector (with real findSectionHeaders /
// TextModel / RunOnceScheduler). Every expected value in test/monaco_batch869_test.dart
// comes from this table — never from a hand-written assertion.
//
// truth md5 = 432a5306134db0b751dca7ed0669f63b
// ---------------------------------------------------------------------------

// ignore_for_file: non_constant_identifier_names

import 'dart:convert' show base64, jsonDecode, utf8;

const String batch869TruthMd5 = '432a5306134db0b751dca7ed0669f63b';

const String _batch869TruthB64 =
    'eyJzb3VyY2UiOiJzZWN0aW9uSGVhZGVycy50cyIsImNhc2VzIjpbeyJuYW1lIjoibWluaW1hcCBk'
    'aXNhYmxlZDogbm8gZGVjb3JhdGlvbnMiLCJtaW5pbWFwS2V5Ijoib2ZmIiwidGV4dCI6Ii8vIE1B'
    'Uks6IEFscGhhXG5jb25zdCB4ID0gMTtcbi8vIE1BUks6IEJldGFcbiIsImxhbmd1YWdlSWQiOm51'
    'bGwsImRlZmVyV29ya2VyIjpmYWxzZSwic3RlcHMiOlt7Im9wIjoiZWxhcHNlIiwibXMiOjB9LHsi'
    'b3AiOiJjaGVja3BvaW50IiwibmFtZSI6ImFmdGVyLXNjaGVkdWxlLTAifSx7Im9wIjoiZWxhcHNl'
    'IiwibXMiOjI1MH0seyJvcCI6ImNoZWNrcG9pbnQiLCJuYW1lIjoiYWZ0ZXItMjUwIn1dLCJjaGVj'
    'a3BvaW50cyI6W3sibmFtZSI6ImFmdGVyLXNjaGVkdWxlLTAiLCJzY2hlZHVsZWQiOmZhbHNlLCJk'
    'ZWNvcmF0aW9uQ2FsbHMiOltdLCJvY2N1cnJlbmNlcyI6e30sImNvbGxlY3Rpb25DbGVhcnMiOjAs'
    'IndvcmtlckNhbGxzIjpbXX0seyJuYW1lIjoiYWZ0ZXItMjUwIiwic2NoZWR1bGVkIjpmYWxzZSwi'
    'ZGVjb3JhdGlvbkNhbGxzIjpbXSwib2NjdXJyZW5jZXMiOnt9LCJjb2xsZWN0aW9uQ2xlYXJzIjow'
    'LCJ3b3JrZXJDYWxscyI6W119XX0seyJuYW1lIjoibWFyayBoZWFkZXJzOiB0d28gZGVjb3JhdGlv'
    'bnMgd2l0aCB0ZXh0cyIsIm1pbmltYXBLZXkiOiJtYXJrIiwidGV4dCI6Ii8vIE1BUks6IEFscGhh'
    'XG5jb25zdCB4ID0gMTtcbi8vIE1BUks6IEJldGEgLSBTZWN0aW9uXG5jb25zdCB5ID0gMjtcbiIs'
    'Imxhbmd1YWdlSWQiOm51bGwsImRlZmVyV29ya2VyIjpmYWxzZSwic3RlcHMiOlt7Im9wIjoiZWxh'
    'cHNlIiwibXMiOjB9LHsib3AiOiJjaGVja3BvaW50IiwibmFtZSI6ImFmdGVyLXNjaGVkdWxlLTAi'
    'fSx7Im9wIjoiZWxhcHNlIiwibXMiOjI1MH0seyJvcCI6ImNoZWNrcG9pbnQiLCJuYW1lIjoiYWZ0'
    'ZXItMjUwIn0seyJvcCI6ImVsYXBzZSIsIm1zIjoyNTB9LHsib3AiOiJjaGVja3BvaW50IiwibmFt'
    'ZSI6ImFmdGVyLWlkbGUtMjUwIn1dLCJjaGVja3BvaW50cyI6W3sibmFtZSI6ImFmdGVyLXNjaGVk'
    'dWxlLTAiLCJzY2hlZHVsZWQiOmZhbHNlLCJkZWNvcmF0aW9uQ2FsbHMiOlt7Im9sZERlY29yYXRp'
    'b25zIjpbXSwibmV3RGVjb3JhdGlvbnMiOlt7InJhbmdlIjp7InN0YXJ0TGluZU51bWJlciI6MSwi'
    'c3RhcnRDb2x1bW4iOjQsImVuZExpbmVOdW1iZXIiOjEsImVuZENvbHVtbiI6MTV9LCJkZXNjcmlw'
    'dGlvbiI6InNlY3Rpb24taGVhZGVyIiwic3RpY2tpbmVzcyI6MywiY29sbGFwc2VPblJlcGxhY2VF'
    'ZGl0Ijp0cnVlLCJtaW5pbWFwIjp7ImNvbG9yIjoiIiwicG9zaXRpb24iOjEsInNlY3Rpb25IZWFk'
    'ZXJTdHlsZSI6MSwic2VjdGlvbkhlYWRlclRleHQiOiJBbHBoYSJ9fSx7InJhbmdlIjp7InN0YXJ0'
    'TGluZU51bWJlciI6Mywic3RhcnRDb2x1bW4iOjQsImVuZExpbmVOdW1iZXIiOjMsImVuZENvbHVt'
    'biI6MjR9LCJkZXNjcmlwdGlvbiI6InNlY3Rpb24taGVhZGVyIiwic3RpY2tpbmVzcyI6MywiY29s'
    'bGFwc2VPblJlcGxhY2VFZGl0Ijp0cnVlLCJtaW5pbWFwIjp7ImNvbG9yIjoiIiwicG9zaXRpb24i'
    'OjEsInNlY3Rpb25IZWFkZXJTdHlsZSI6MSwic2VjdGlvbkhlYWRlclRleHQiOiJCZXRhIC0gU2Vj'
    'dGlvbiJ9fV0sIm5ld0lkcyI6WyJkZWMxIiwiZGVjMiJdfV0sIm9jY3VycmVuY2VzIjp7ImRlYzEi'
    'OnsicmFuZ2UiOnsic3RhcnRMaW5lTnVtYmVyIjoxLCJzdGFydENvbHVtbiI6NCwiZW5kTGluZU51'
    'bWJlciI6MSwiZW5kQ29sdW1uIjoxNX0sInRleHQiOiJBbHBoYSIsImhhc1NlcGFyYXRvckxpbmUi'
    'OmZhbHNlLCJzaG91bGRCZUluQ29tbWVudHMiOnRydWV9LCJkZWMyIjp7InJhbmdlIjp7InN0YXJ0'
    'TGluZU51bWJlciI6Mywic3RhcnRDb2x1bW4iOjQsImVuZExpbmVOdW1iZXIiOjMsImVuZENvbHVt'
    'biI6MjR9LCJ0ZXh0IjoiQmV0YSAtIFNlY3Rpb24iLCJoYXNTZXBhcmF0b3JMaW5lIjpmYWxzZSwi'
    'c2hvdWxkQmVJbkNvbW1lbnRzIjp0cnVlfX0sImNvbGxlY3Rpb25DbGVhcnMiOjAsIndvcmtlckNh'
    'bGxzIjpbeyJmaW5kUmVnaW9uU2VjdGlvbkhlYWRlcnMiOmZhbHNlLCJmaW5kTWFya1NlY3Rpb25I'
    'ZWFkZXJzIjp0cnVlLCJtYXJrU2VjdGlvbkhlYWRlclJlZ2V4IjoiTUFSSzpcXHMqKD88bGFiZWw+'
    'LiopJCIsImJsb2NrQ29tbWVudFN0YXJ0VG9rZW4iOiIvKiIsImJsb2NrQ29tbWVudEVuZFRva2Vu'
    'IjoiKi8iLCJmb2xkaW5nU3RhcnQiOiJeXFxzKlxcL1xcL1xccyojcmVnaW9uXFxiIiwiZm9sZGlu'
    'Z0VuZCI6Il5cXHMqXFwvXFwvXFxzKiNlbmRyZWdpb25cXGIifV19LHsibmFtZSI6ImFmdGVyLTI1'
    'MCIsInNjaGVkdWxlZCI6ZmFsc2UsImRlY29yYXRpb25DYWxscyI6W10sIm9jY3VycmVuY2VzIjp7'
    'ImRlYzEiOnsicmFuZ2UiOnsic3RhcnRMaW5lTnVtYmVyIjoxLCJzdGFydENvbHVtbiI6NCwiZW5k'
    'TGluZU51bWJlciI6MSwiZW5kQ29sdW1uIjoxNX0sInRleHQiOiJBbHBoYSIsImhhc1NlcGFyYXRv'
    'ckxpbmUiOmZhbHNlLCJzaG91bGRCZUluQ29tbWVudHMiOnRydWV9LCJkZWMyIjp7InJhbmdlIjp7'
    'InN0YXJ0TGluZU51bWJlciI6Mywic3RhcnRDb2x1bW4iOjQsImVuZExpbmVOdW1iZXIiOjMsImVu'
    'ZENvbHVtbiI6MjR9LCJ0ZXh0IjoiQmV0YSAtIFNlY3Rpb24iLCJoYXNTZXBhcmF0b3JMaW5lIjpm'
    'YWxzZSwic2hvdWxkQmVJbkNvbW1lbnRzIjp0cnVlfX0sImNvbGxlY3Rpb25DbGVhcnMiOjAsIndv'
    'cmtlckNhbGxzIjpbXX0seyJuYW1lIjoiYWZ0ZXItaWRsZS0yNTAiLCJzY2hlZHVsZWQiOmZhbHNl'
    'LCJkZWNvcmF0aW9uQ2FsbHMiOltdLCJvY2N1cnJlbmNlcyI6eyJkZWMxIjp7InJhbmdlIjp7InN0'
    'YXJ0TGluZU51bWJlciI6MSwic3RhcnRDb2x1bW4iOjQsImVuZExpbmVOdW1iZXIiOjEsImVuZENv'
    'bHVtbiI6MTV9LCJ0ZXh0IjoiQWxwaGEiLCJoYXNTZXBhcmF0b3JMaW5lIjpmYWxzZSwic2hvdWxk'
    'QmVJbkNvbW1lbnRzIjp0cnVlfSwiZGVjMiI6eyJyYW5nZSI6eyJzdGFydExpbmVOdW1iZXIiOjMs'
    'InN0YXJ0Q29sdW1uIjo0LCJlbmRMaW5lTnVtYmVyIjozLCJlbmRDb2x1bW4iOjI0fSwidGV4dCI6'
    'IkJldGEgLSBTZWN0aW9uIiwiaGFzU2VwYXJhdG9yTGluZSI6ZmFsc2UsInNob3VsZEJlSW5Db21t'
    'ZW50cyI6dHJ1ZX19LCJjb2xsZWN0aW9uQ2xlYXJzIjowLCJ3b3JrZXJDYWxscyI6W119XX0seyJu'
    'YW1lIjoicmVnaW9uIGhlYWRlcnM6IGZvbGRpbmcgbWFya2VycyBiZWNvbWUgZGVjb3JhdGlvbnMi'
    'LCJtaW5pbWFwS2V5IjoicmVnaW9uIiwidGV4dCI6Ii8vICNyZWdpb24gU2VjdGlvbiBBXG5jb25z'
    'dCBhID0gMTtcbi8vICNlbmRyZWdpb25cbi8vICNyZWdpb24gU2VjdGlvbiBCXG5jb25zdCBiID0g'
    'Mjtcbi8vICNlbmRyZWdpb25cbiIsImxhbmd1YWdlSWQiOm51bGwsImRlZmVyV29ya2VyIjpmYWxz'
    'ZSwic3RlcHMiOlt7Im9wIjoiZWxhcHNlIiwibXMiOjB9LHsib3AiOiJjaGVja3BvaW50IiwibmFt'
    'ZSI6ImFmdGVyLXNjaGVkdWxlLTAifSx7Im9wIjoiZWxhcHNlIiwibXMiOjI1MH0seyJvcCI6ImNo'
    'ZWNrcG9pbnQiLCJuYW1lIjoiYWZ0ZXItMjUwIn1dLCJjaGVja3BvaW50cyI6W3sibmFtZSI6ImFm'
    'dGVyLXNjaGVkdWxlLTAiLCJzY2hlZHVsZWQiOmZhbHNlLCJkZWNvcmF0aW9uQ2FsbHMiOlt7Im9s'
    'ZERlY29yYXRpb25zIjpbXSwibmV3RGVjb3JhdGlvbnMiOlt7InJhbmdlIjp7InN0YXJ0TGluZU51'
    'bWJlciI6MSwic3RhcnRDb2x1bW4iOjExLCJlbmRMaW5lTnVtYmVyIjoxLCJlbmRDb2x1bW4iOjIx'
    'fSwiZGVzY3JpcHRpb24iOiJzZWN0aW9uLWhlYWRlciIsInN0aWNraW5lc3MiOjMsImNvbGxhcHNl'
    'T25SZXBsYWNlRWRpdCI6dHJ1ZSwibWluaW1hcCI6eyJjb2xvciI6IiIsInBvc2l0aW9uIjoxLCJz'
    'ZWN0aW9uSGVhZGVyU3R5bGUiOjEsInNlY3Rpb25IZWFkZXJUZXh0IjoiU2VjdGlvbiBBIn19LHsi'
    'cmFuZ2UiOnsic3RhcnRMaW5lTnVtYmVyIjo0LCJzdGFydENvbHVtbiI6MTEsImVuZExpbmVOdW1i'
    'ZXIiOjQsImVuZENvbHVtbiI6MjF9LCJkZXNjcmlwdGlvbiI6InNlY3Rpb24taGVhZGVyIiwic3Rp'
    'Y2tpbmVzcyI6MywiY29sbGFwc2VPblJlcGxhY2VFZGl0Ijp0cnVlLCJtaW5pbWFwIjp7ImNvbG9y'
    'IjoiIiwicG9zaXRpb24iOjEsInNlY3Rpb25IZWFkZXJTdHlsZSI6MSwic2VjdGlvbkhlYWRlclRl'
    'eHQiOiJTZWN0aW9uIEIifX1dLCJuZXdJZHMiOlsiZGVjMSIsImRlYzIiXX1dLCJvY2N1cnJlbmNl'
    'cyI6eyJkZWMxIjp7InJhbmdlIjp7InN0YXJ0TGluZU51bWJlciI6MSwic3RhcnRDb2x1bW4iOjEx'
    'LCJlbmRMaW5lTnVtYmVyIjoxLCJlbmRDb2x1bW4iOjIxfSwidGV4dCI6IlNlY3Rpb24gQSIsImhh'
    'c1NlcGFyYXRvckxpbmUiOmZhbHNlLCJzaG91bGRCZUluQ29tbWVudHMiOmZhbHNlfSwiZGVjMiI6'
    'eyJyYW5nZSI6eyJzdGFydExpbmVOdW1iZXIiOjQsInN0YXJ0Q29sdW1uIjoxMSwiZW5kTGluZU51'
    'bWJlciI6NCwiZW5kQ29sdW1uIjoyMX0sInRleHQiOiJTZWN0aW9uIEIiLCJoYXNTZXBhcmF0b3JM'
    'aW5lIjpmYWxzZSwic2hvdWxkQmVJbkNvbW1lbnRzIjpmYWxzZX19LCJjb2xsZWN0aW9uQ2xlYXJz'
    'IjowLCJ3b3JrZXJDYWxscyI6W3siZmluZFJlZ2lvblNlY3Rpb25IZWFkZXJzIjp0cnVlLCJmaW5k'
    'TWFya1NlY3Rpb25IZWFkZXJzIjpmYWxzZSwibWFya1NlY3Rpb25IZWFkZXJSZWdleCI6Ik1BUks6'
    'XFxzKig/PGxhYmVsPi4qKSQiLCJibG9ja0NvbW1lbnRTdGFydFRva2VuIjoiLyoiLCJibG9ja0Nv'
    'bW1lbnRFbmRUb2tlbiI6IiovIiwiZm9sZGluZ1N0YXJ0IjoiXlxccypcXC9cXC9cXHMqI3JlZ2lv'
    'blxcYiIsImZvbGRpbmdFbmQiOiJeXFxzKlxcL1xcL1xccyojZW5kcmVnaW9uXFxiIn1dfSx7Im5h'
    'bWUiOiJhZnRlci0yNTAiLCJzY2hlZHVsZWQiOmZhbHNlLCJkZWNvcmF0aW9uQ2FsbHMiOltdLCJv'
    'Y2N1cnJlbmNlcyI6eyJkZWMxIjp7InJhbmdlIjp7InN0YXJ0TGluZU51bWJlciI6MSwic3RhcnRD'
    'b2x1bW4iOjExLCJlbmRMaW5lTnVtYmVyIjoxLCJlbmRDb2x1bW4iOjIxfSwidGV4dCI6IlNlY3Rp'
    'b24gQSIsImhhc1NlcGFyYXRvckxpbmUiOmZhbHNlLCJzaG91bGRCZUluQ29tbWVudHMiOmZhbHNl'
    'fSwiZGVjMiI6eyJyYW5nZSI6eyJzdGFydExpbmVOdW1iZXIiOjQsInN0YXJ0Q29sdW1uIjoxMSwi'
    'ZW5kTGluZU51bWJlciI6NCwiZW5kQ29sdW1uIjoyMX0sInRleHQiOiJTZWN0aW9uIEIiLCJoYXNT'
    'ZXBhcmF0b3JMaW5lIjpmYWxzZSwic2hvdWxkQmVJbkNvbW1lbnRzIjpmYWxzZX19LCJjb2xsZWN0'
    'aW9uQ2xlYXJzIjowLCJ3b3JrZXJDYWxscyI6W119XX0seyJuYW1lIjoic2hvdWxkQmVJbkNvbW1l'
    'bnRzIGZpbHRlciBrZWVwcyBvbmx5IGNvbW1lbnQgdG9rZW5zIiwibWluaW1hcEtleSI6Im1hcmsi'
    'LCJ0ZXh0IjoiLy8gTUFSSzogSW4gY29tbWVudFxuY29uc3QgcyA9IFwiLy8gTUFSSzogSW4gc3Ry'
    'aW5nXCI7XG4vLyBNQVJLOiBBbm90aGVyIGNvbW1lbnRcbiIsImxhbmd1YWdlSWQiOiJzZWN0aW9u'
    'VGVzdCIsImRlZmVyV29ya2VyIjpmYWxzZSwic3RlcHMiOlt7Im9wIjoiZWxhcHNlIiwibXMiOjB9'
    'LHsib3AiOiJjaGVja3BvaW50IiwibmFtZSI6ImFmdGVyLXNjaGVkdWxlLTAifSx7Im9wIjoiZWxh'
    'cHNlIiwibXMiOjI1MH0seyJvcCI6ImNoZWNrcG9pbnQiLCJuYW1lIjoiYWZ0ZXItMjUwIn1dLCJj'
    'aGVja3BvaW50cyI6W3sibmFtZSI6ImFmdGVyLXNjaGVkdWxlLTAiLCJzY2hlZHVsZWQiOmZhbHNl'
    'LCJkZWNvcmF0aW9uQ2FsbHMiOlt7Im9sZERlY29yYXRpb25zIjpbXSwibmV3RGVjb3JhdGlvbnMi'
    'Olt7InJhbmdlIjp7InN0YXJ0TGluZU51bWJlciI6MSwic3RhcnRDb2x1bW4iOjQsImVuZExpbmVO'
    'dW1iZXIiOjEsImVuZENvbHVtbiI6MjB9LCJkZXNjcmlwdGlvbiI6InNlY3Rpb24taGVhZGVyIiwi'
    'c3RpY2tpbmVzcyI6MywiY29sbGFwc2VPblJlcGxhY2VFZGl0Ijp0cnVlLCJtaW5pbWFwIjp7ImNv'
    'bG9yIjoiIiwicG9zaXRpb24iOjEsInNlY3Rpb25IZWFkZXJTdHlsZSI6MSwic2VjdGlvbkhlYWRl'
    'clRleHQiOiJJbiBjb21tZW50In19LHsicmFuZ2UiOnsic3RhcnRMaW5lTnVtYmVyIjozLCJzdGFy'
    'dENvbHVtbiI6NCwiZW5kTGluZU51bWJlciI6MywiZW5kQ29sdW1uIjoyNX0sImRlc2NyaXB0aW9u'
    'Ijoic2VjdGlvbi1oZWFkZXIiLCJzdGlja2luZXNzIjozLCJjb2xsYXBzZU9uUmVwbGFjZUVkaXQi'
    'OnRydWUsIm1pbmltYXAiOnsiY29sb3IiOiIiLCJwb3NpdGlvbiI6MSwic2VjdGlvbkhlYWRlclN0'
    'eWxlIjoxLCJzZWN0aW9uSGVhZGVyVGV4dCI6IkFub3RoZXIgY29tbWVudCJ9fV0sIm5ld0lkcyI6'
    'WyJkZWMxIiwiZGVjMiJdfV0sIm9jY3VycmVuY2VzIjp7ImRlYzEiOnsicmFuZ2UiOnsic3RhcnRM'
    'aW5lTnVtYmVyIjoxLCJzdGFydENvbHVtbiI6NCwiZW5kTGluZU51bWJlciI6MSwiZW5kQ29sdW1u'
    'IjoyMH0sInRleHQiOiJJbiBjb21tZW50IiwiaGFzU2VwYXJhdG9yTGluZSI6ZmFsc2UsInNob3Vs'
    'ZEJlSW5Db21tZW50cyI6dHJ1ZX0sImRlYzIiOnsicmFuZ2UiOnsic3RhcnRMaW5lTnVtYmVyIjoz'
    'LCJzdGFydENvbHVtbiI6NCwiZW5kTGluZU51bWJlciI6MywiZW5kQ29sdW1uIjoyNX0sInRleHQi'
    'OiJBbm90aGVyIGNvbW1lbnQiLCJoYXNTZXBhcmF0b3JMaW5lIjpmYWxzZSwic2hvdWxkQmVJbkNv'
    'bW1lbnRzIjp0cnVlfX0sImNvbGxlY3Rpb25DbGVhcnMiOjAsIndvcmtlckNhbGxzIjpbeyJmaW5k'
    'UmVnaW9uU2VjdGlvbkhlYWRlcnMiOmZhbHNlLCJmaW5kTWFya1NlY3Rpb25IZWFkZXJzIjp0cnVl'
    'LCJtYXJrU2VjdGlvbkhlYWRlclJlZ2V4IjoiTUFSSzpcXHMqKD88bGFiZWw+LiopJCIsImJsb2Nr'
    'Q29tbWVudFN0YXJ0VG9rZW4iOiIvKiIsImJsb2NrQ29tbWVudEVuZFRva2VuIjoiKi8iLCJmb2xk'
    'aW5nU3RhcnQiOiJeXFxzKlxcL1xcL1xccyojcmVnaW9uXFxiIiwiZm9sZGluZ0VuZCI6Il5cXHMq'
    'XFwvXFwvXFxzKiNlbmRyZWdpb25cXGIifV19LHsibmFtZSI6ImFmdGVyLTI1MCIsInNjaGVkdWxl'
    'ZCI6ZmFsc2UsImRlY29yYXRpb25DYWxscyI6W10sIm9jY3VycmVuY2VzIjp7ImRlYzEiOnsicmFu'
    'Z2UiOnsic3RhcnRMaW5lTnVtYmVyIjoxLCJzdGFydENvbHVtbiI6NCwiZW5kTGluZU51bWJlciI6'
    'MSwiZW5kQ29sdW1uIjoyMH0sInRleHQiOiJJbiBjb21tZW50IiwiaGFzU2VwYXJhdG9yTGluZSI6'
    'ZmFsc2UsInNob3VsZEJlSW5Db21tZW50cyI6dHJ1ZX0sImRlYzIiOnsicmFuZ2UiOnsic3RhcnRM'
    'aW5lTnVtYmVyIjozLCJzdGFydENvbHVtbiI6NCwiZW5kTGluZU51bWJlciI6MywiZW5kQ29sdW1u'
    'IjoyNX0sInRleHQiOiJBbm90aGVyIGNvbW1lbnQiLCJoYXNTZXBhcmF0b3JMaW5lIjpmYWxzZSwi'
    'c2hvdWxkQmVJbkNvbW1lbnRzIjp0cnVlfX0sImNvbGxlY3Rpb25DbGVhcnMiOjAsIndvcmtlckNh'
    'bGxzIjpbXX1dfSx7Im5hbWUiOiJzdGFsZSBtb2RlbCB2ZXJzaW9uIGRyb3BzIHJlc29sdmVkIGhl'
    'YWRlcnMiLCJtaW5pbWFwS2V5IjoibWFyayIsInRleHQiOiIvLyBNQVJLOiBCZWZvcmUgY2hhbmdl'
    'XG5jb25zdCB4ID0gMTtcbiIsImxhbmd1YWdlSWQiOm51bGwsImRlZmVyV29ya2VyIjp0cnVlLCJz'
    'dGVwcyI6W3sib3AiOiJlbGFwc2UiLCJtcyI6MH0seyJvcCI6ImNoZWNrcG9pbnQiLCJuYW1lIjoi'
    'YWZ0ZXItc2NoZWR1bGUtMCJ9LHsib3AiOiJzZXRWYWx1ZSIsInRleHQiOiIvLyBNQVJLOiBBZnRl'
    'ciBjaGFuZ2VcbmNvbnN0IHggPSAyO1xuIn0seyJvcCI6InJlc29sdmVEZWZlcnJlZCJ9LHsib3Ai'
    'OiJlbGFwc2UiLCJtcyI6MH0seyJvcCI6ImNoZWNrcG9pbnQiLCJuYW1lIjoiYWZ0ZXItc3RhbGUt'
    'cmVzb2x2ZSJ9LHsib3AiOiJlbGFwc2UiLCJtcyI6MjUwfSx7Im9wIjoiY2hlY2twb2ludCIsIm5h'
    'bWUiOiJhZnRlci0yNTAifV0sImNoZWNrcG9pbnRzIjpbeyJuYW1lIjoiYWZ0ZXItc2NoZWR1bGUt'
    'MCIsInNjaGVkdWxlZCI6ZmFsc2UsImRlY29yYXRpb25DYWxscyI6W10sIm9jY3VycmVuY2VzIjp7'
    'fSwiY29sbGVjdGlvbkNsZWFycyI6MCwid29ya2VyQ2FsbHMiOlt7ImZpbmRSZWdpb25TZWN0aW9u'
    'SGVhZGVycyI6ZmFsc2UsImZpbmRNYXJrU2VjdGlvbkhlYWRlcnMiOnRydWUsIm1hcmtTZWN0aW9u'
    'SGVhZGVyUmVnZXgiOiJNQVJLOlxccyooPzxsYWJlbD4uKikkIiwiYmxvY2tDb21tZW50U3RhcnRU'
    'b2tlbiI6Ii8qIiwiYmxvY2tDb21tZW50RW5kVG9rZW4iOiIqLyIsImZvbGRpbmdTdGFydCI6Il5c'
    'XHMqXFwvXFwvXFxzKiNyZWdpb25cXGIiLCJmb2xkaW5nRW5kIjoiXlxccypcXC9cXC9cXHMqI2Vu'
    'ZHJlZ2lvblxcYiJ9XX0seyJuYW1lIjoiYWZ0ZXItc3RhbGUtcmVzb2x2ZSIsInNjaGVkdWxlZCI6'
    'ZmFsc2UsImRlY29yYXRpb25DYWxscyI6W10sIm9jY3VycmVuY2VzIjp7fSwiY29sbGVjdGlvbkNs'
    'ZWFycyI6MCwid29ya2VyQ2FsbHMiOltdfSx7Im5hbWUiOiJhZnRlci0yNTAiLCJzY2hlZHVsZWQi'
    'OmZhbHNlLCJkZWNvcmF0aW9uQ2FsbHMiOltdLCJvY2N1cnJlbmNlcyI6e30sImNvbGxlY3Rpb25D'
    'bGVhcnMiOjAsIndvcmtlckNhbGxzIjpbXX1dfSx7Im5hbWUiOiJ0b2tlbiBjaGFuZ2Ugc2NoZWR1'
    'bGVzIGEgMTAwMG1zIHJlY29tcHV0ZSIsIm1pbmltYXBLZXkiOiJtYXJrIiwidGV4dCI6Ii8vIE1B'
    'Uks6IEFscGhhXG5jb25zdCB4ID0gMTtcbiIsImxhbmd1YWdlSWQiOm51bGwsImRlZmVyV29ya2Vy'
    'IjpmYWxzZSwic3RlcHMiOlt7Im9wIjoiZWxhcHNlIiwibXMiOjB9LHsib3AiOiJjaGVja3BvaW50'
    'IiwibmFtZSI6ImFmdGVyLXNjaGVkdWxlLTAifSx7Im9wIjoiZW1pdCIsImV2ZW50Ijoib25EaWRD'
    'aGFuZ2VNb2RlbFRva2VucyJ9LHsib3AiOiJjaGVja3BvaW50IiwibmFtZSI6ImFmdGVyLXRva2Vu'
    'LWNoYW5nZSJ9LHsib3AiOiJlbGFwc2UiLCJtcyI6OTk5fSx7Im9wIjoiY2hlY2twb2ludCIsIm5h'
    'bWUiOiJhZnRlci05OTkifSx7Im9wIjoiZWxhcHNlIiwibXMiOjF9LHsib3AiOiJjaGVja3BvaW50'
    'IiwibmFtZSI6ImFmdGVyLTEwMDAifV0sImNoZWNrcG9pbnRzIjpbeyJuYW1lIjoiYWZ0ZXItc2No'
    'ZWR1bGUtMCIsInNjaGVkdWxlZCI6ZmFsc2UsImRlY29yYXRpb25DYWxscyI6W3sib2xkRGVjb3Jh'
    'dGlvbnMiOltdLCJuZXdEZWNvcmF0aW9ucyI6W3sicmFuZ2UiOnsic3RhcnRMaW5lTnVtYmVyIjox'
    'LCJzdGFydENvbHVtbiI6NCwiZW5kTGluZU51bWJlciI6MSwiZW5kQ29sdW1uIjoxNX0sImRlc2Ny'
    'aXB0aW9uIjoic2VjdGlvbi1oZWFkZXIiLCJzdGlja2luZXNzIjozLCJjb2xsYXBzZU9uUmVwbGFj'
    'ZUVkaXQiOnRydWUsIm1pbmltYXAiOnsiY29sb3IiOiIiLCJwb3NpdGlvbiI6MSwic2VjdGlvbkhl'
    'YWRlclN0eWxlIjoxLCJzZWN0aW9uSGVhZGVyVGV4dCI6IkFscGhhIn19XSwibmV3SWRzIjpbImRl'
    'YzEiXX1dLCJvY2N1cnJlbmNlcyI6eyJkZWMxIjp7InJhbmdlIjp7InN0YXJ0TGluZU51bWJlciI6'
    'MSwic3RhcnRDb2x1bW4iOjQsImVuZExpbmVOdW1iZXIiOjEsImVuZENvbHVtbiI6MTV9LCJ0ZXh0'
    'IjoiQWxwaGEiLCJoYXNTZXBhcmF0b3JMaW5lIjpmYWxzZSwic2hvdWxkQmVJbkNvbW1lbnRzIjp0'
    'cnVlfX0sImNvbGxlY3Rpb25DbGVhcnMiOjAsIndvcmtlckNhbGxzIjpbeyJmaW5kUmVnaW9uU2Vj'
    'dGlvbkhlYWRlcnMiOmZhbHNlLCJmaW5kTWFya1NlY3Rpb25IZWFkZXJzIjp0cnVlLCJtYXJrU2Vj'
    'dGlvbkhlYWRlclJlZ2V4IjoiTUFSSzpcXHMqKD88bGFiZWw+LiopJCIsImJsb2NrQ29tbWVudFN0'
    'YXJ0VG9rZW4iOiIvKiIsImJsb2NrQ29tbWVudEVuZFRva2VuIjoiKi8iLCJmb2xkaW5nU3RhcnQi'
    'OiJeXFxzKlxcL1xcL1xccyojcmVnaW9uXFxiIiwiZm9sZGluZ0VuZCI6Il5cXHMqXFwvXFwvXFxz'
    'KiNlbmRyZWdpb25cXGIifV19LHsibmFtZSI6ImFmdGVyLXRva2VuLWNoYW5nZSIsInNjaGVkdWxl'
    'ZCI6dHJ1ZSwiZGVjb3JhdGlvbkNhbGxzIjpbXSwib2NjdXJyZW5jZXMiOnsiZGVjMSI6eyJyYW5n'
    'ZSI6eyJzdGFydExpbmVOdW1iZXIiOjEsInN0YXJ0Q29sdW1uIjo0LCJlbmRMaW5lTnVtYmVyIjox'
    'LCJlbmRDb2x1bW4iOjE1fSwidGV4dCI6IkFscGhhIiwiaGFzU2VwYXJhdG9yTGluZSI6ZmFsc2Us'
    'InNob3VsZEJlSW5Db21tZW50cyI6dHJ1ZX19LCJjb2xsZWN0aW9uQ2xlYXJzIjowLCJ3b3JrZXJD'
    'YWxscyI6W119LHsibmFtZSI6ImFmdGVyLTk5OSIsInNjaGVkdWxlZCI6dHJ1ZSwiZGVjb3JhdGlv'
    'bkNhbGxzIjpbXSwib2NjdXJyZW5jZXMiOnsiZGVjMSI6eyJyYW5nZSI6eyJzdGFydExpbmVOdW1i'
    'ZXIiOjEsInN0YXJ0Q29sdW1uIjo0LCJlbmRMaW5lTnVtYmVyIjoxLCJlbmRDb2x1bW4iOjE1fSwi'
    'dGV4dCI6IkFscGhhIiwiaGFzU2VwYXJhdG9yTGluZSI6ZmFsc2UsInNob3VsZEJlSW5Db21tZW50'
    'cyI6dHJ1ZX19LCJjb2xsZWN0aW9uQ2xlYXJzIjowLCJ3b3JrZXJDYWxscyI6W119LHsibmFtZSI6'
    'ImFmdGVyLTEwMDAiLCJzY2hlZHVsZWQiOmZhbHNlLCJkZWNvcmF0aW9uQ2FsbHMiOlt7Im9sZERl'
    'Y29yYXRpb25zIjpbImRlYzEiXSwibmV3RGVjb3JhdGlvbnMiOlt7InJhbmdlIjp7InN0YXJ0TGlu'
    'ZU51bWJlciI6MSwic3RhcnRDb2x1bW4iOjQsImVuZExpbmVOdW1iZXIiOjEsImVuZENvbHVtbiI6'
    'MTV9LCJkZXNjcmlwdGlvbiI6InNlY3Rpb24taGVhZGVyIiwic3RpY2tpbmVzcyI6MywiY29sbGFw'
    'c2VPblJlcGxhY2VFZGl0Ijp0cnVlLCJtaW5pbWFwIjp7ImNvbG9yIjoiIiwicG9zaXRpb24iOjEs'
    'InNlY3Rpb25IZWFkZXJTdHlsZSI6MSwic2VjdGlvbkhlYWRlclRleHQiOiJBbHBoYSJ9fV0sIm5l'
    'd0lkcyI6WyJkZWMyIl19XSwib2NjdXJyZW5jZXMiOnsiZGVjMiI6eyJyYW5nZSI6eyJzdGFydExp'
    'bmVOdW1iZXIiOjEsInN0YXJ0Q29sdW1uIjo0LCJlbmRMaW5lTnVtYmVyIjoxLCJlbmRDb2x1bW4i'
    'OjE1fSwidGV4dCI6IkFscGhhIiwiaGFzU2VwYXJhdG9yTGluZSI6ZmFsc2UsInNob3VsZEJlSW5D'
    'b21tZW50cyI6dHJ1ZX19LCJjb2xsZWN0aW9uQ2xlYXJzIjowLCJ3b3JrZXJDYWxscyI6W3siZmlu'
    'ZFJlZ2lvblNlY3Rpb25IZWFkZXJzIjpmYWxzZSwiZmluZE1hcmtTZWN0aW9uSGVhZGVycyI6dHJ1'
    'ZSwibWFya1NlY3Rpb25IZWFkZXJSZWdleCI6Ik1BUks6XFxzKig/PGxhYmVsPi4qKSQiLCJibG9j'
    'a0NvbW1lbnRTdGFydFRva2VuIjoiLyoiLCJibG9ja0NvbW1lbnRFbmRUb2tlbiI6IiovIiwiZm9s'
    'ZGluZ1N0YXJ0IjoiXlxccypcXC9cXC9cXHMqI3JlZ2lvblxcYiIsImZvbGRpbmdFbmQiOiJeXFxz'
    'KlxcL1xcL1xccyojZW5kcmVnaW9uXFxiIn1dfV19LHsibmFtZSI6ImNvbnRlbnQgY2hhbmdlIHNj'
    'aGVkdWxlcyBhIDI1MG1zIHJlY29tcHV0ZSIsIm1pbmltYXBLZXkiOiJtYXJrIiwidGV4dCI6Ii8v'
    'IE1BUks6IEFscGhhXG5jb25zdCB4ID0gMTtcbiIsImxhbmd1YWdlSWQiOm51bGwsImRlZmVyV29y'
    'a2VyIjpmYWxzZSwic3RlcHMiOlt7Im9wIjoiZWxhcHNlIiwibXMiOjB9LHsib3AiOiJjaGVja3Bv'
    'aW50IiwibmFtZSI6ImFmdGVyLXNjaGVkdWxlLTAifSx7Im9wIjoiZW1pdCIsImV2ZW50Ijoib25E'
    'aWRDaGFuZ2VNb2RlbENvbnRlbnQifSx7Im9wIjoiY2hlY2twb2ludCIsIm5hbWUiOiJhZnRlci1j'
    'b250ZW50LWNoYW5nZSJ9LHsib3AiOiJlbGFwc2UiLCJtcyI6MjQ5fSx7Im9wIjoiY2hlY2twb2lu'
    'dCIsIm5hbWUiOiJhZnRlci0yNDkifSx7Im9wIjoiZWxhcHNlIiwibXMiOjF9LHsib3AiOiJjaGVj'
    'a3BvaW50IiwibmFtZSI6ImFmdGVyLTI1MCJ9XSwiY2hlY2twb2ludHMiOlt7Im5hbWUiOiJhZnRl'
    'ci1zY2hlZHVsZS0wIiwic2NoZWR1bGVkIjpmYWxzZSwiZGVjb3JhdGlvbkNhbGxzIjpbeyJvbGRE'
    'ZWNvcmF0aW9ucyI6W10sIm5ld0RlY29yYXRpb25zIjpbeyJyYW5nZSI6eyJzdGFydExpbmVOdW1i'
    'ZXIiOjEsInN0YXJ0Q29sdW1uIjo0LCJlbmRMaW5lTnVtYmVyIjoxLCJlbmRDb2x1bW4iOjE1fSwi'
    'ZGVzY3JpcHRpb24iOiJzZWN0aW9uLWhlYWRlciIsInN0aWNraW5lc3MiOjMsImNvbGxhcHNlT25S'
    'ZXBsYWNlRWRpdCI6dHJ1ZSwibWluaW1hcCI6eyJjb2xvciI6IiIsInBvc2l0aW9uIjoxLCJzZWN0'
    'aW9uSGVhZGVyU3R5bGUiOjEsInNlY3Rpb25IZWFkZXJUZXh0IjoiQWxwaGEifX1dLCJuZXdJZHMi'
    'OlsiZGVjMSJdfV0sIm9jY3VycmVuY2VzIjp7ImRlYzEiOnsicmFuZ2UiOnsic3RhcnRMaW5lTnVt'
    'YmVyIjoxLCJzdGFydENvbHVtbiI6NCwiZW5kTGluZU51bWJlciI6MSwiZW5kQ29sdW1uIjoxNX0s'
    'InRleHQiOiJBbHBoYSIsImhhc1NlcGFyYXRvckxpbmUiOmZhbHNlLCJzaG91bGRCZUluQ29tbWVu'
    'dHMiOnRydWV9fSwiY29sbGVjdGlvbkNsZWFycyI6MCwid29ya2VyQ2FsbHMiOlt7ImZpbmRSZWdp'
    'b25TZWN0aW9uSGVhZGVycyI6ZmFsc2UsImZpbmRNYXJrU2VjdGlvbkhlYWRlcnMiOnRydWUsIm1h'
    'cmtTZWN0aW9uSGVhZGVyUmVnZXgiOiJNQVJLOlxccyooPzxsYWJlbD4uKikkIiwiYmxvY2tDb21t'
    'ZW50U3RhcnRUb2tlbiI6Ii8qIiwiYmxvY2tDb21tZW50RW5kVG9rZW4iOiIqLyIsImZvbGRpbmdT'
    'dGFydCI6Il5cXHMqXFwvXFwvXFxzKiNyZWdpb25cXGIiLCJmb2xkaW5nRW5kIjoiXlxccypcXC9c'
    'XC9cXHMqI2VuZHJlZ2lvblxcYiJ9XX0seyJuYW1lIjoiYWZ0ZXItY29udGVudC1jaGFuZ2UiLCJz'
    'Y2hlZHVsZWQiOnRydWUsImRlY29yYXRpb25DYWxscyI6W10sIm9jY3VycmVuY2VzIjp7ImRlYzEi'
    'OnsicmFuZ2UiOnsic3RhcnRMaW5lTnVtYmVyIjoxLCJzdGFydENvbHVtbiI6NCwiZW5kTGluZU51'
    'bWJlciI6MSwiZW5kQ29sdW1uIjoxNX0sInRleHQiOiJBbHBoYSIsImhhc1NlcGFyYXRvckxpbmUi'
    'OmZhbHNlLCJzaG91bGRCZUluQ29tbWVudHMiOnRydWV9fSwiY29sbGVjdGlvbkNsZWFycyI6MCwi'
    'd29ya2VyQ2FsbHMiOltdfSx7Im5hbWUiOiJhZnRlci0yNDkiLCJzY2hlZHVsZWQiOnRydWUsImRl'
    'Y29yYXRpb25DYWxscyI6W10sIm9jY3VycmVuY2VzIjp7ImRlYzEiOnsicmFuZ2UiOnsic3RhcnRM'
    'aW5lTnVtYmVyIjoxLCJzdGFydENvbHVtbiI6NCwiZW5kTGluZU51bWJlciI6MSwiZW5kQ29sdW1u'
    'IjoxNX0sInRleHQiOiJBbHBoYSIsImhhc1NlcGFyYXRvckxpbmUiOmZhbHNlLCJzaG91bGRCZUlu'
    'Q29tbWVudHMiOnRydWV9fSwiY29sbGVjdGlvbkNsZWFycyI6MCwid29ya2VyQ2FsbHMiOltdfSx7'
    'Im5hbWUiOiJhZnRlci0yNTAiLCJzY2hlZHVsZWQiOmZhbHNlLCJkZWNvcmF0aW9uQ2FsbHMiOlt7'
    'Im9sZERlY29yYXRpb25zIjpbImRlYzEiXSwibmV3RGVjb3JhdGlvbnMiOlt7InJhbmdlIjp7InN0'
    'YXJ0TGluZU51bWJlciI6MSwic3RhcnRDb2x1bW4iOjQsImVuZExpbmVOdW1iZXIiOjEsImVuZENv'
    'bHVtbiI6MTV9LCJkZXNjcmlwdGlvbiI6InNlY3Rpb24taGVhZGVyIiwic3RpY2tpbmVzcyI6Mywi'
    'Y29sbGFwc2VPblJlcGxhY2VFZGl0Ijp0cnVlLCJtaW5pbWFwIjp7ImNvbG9yIjoiIiwicG9zaXRp'
    'b24iOjEsInNlY3Rpb25IZWFkZXJTdHlsZSI6MSwic2VjdGlvbkhlYWRlclRleHQiOiJBbHBoYSJ9'
    'fV0sIm5ld0lkcyI6WyJkZWMyIl19XSwib2NjdXJyZW5jZXMiOnsiZGVjMiI6eyJyYW5nZSI6eyJz'
    'dGFydExpbmVOdW1iZXIiOjEsInN0YXJ0Q29sdW1uIjo0LCJlbmRMaW5lTnVtYmVyIjoxLCJlbmRD'
    'b2x1bW4iOjE1fSwidGV4dCI6IkFscGhhIiwiaGFzU2VwYXJhdG9yTGluZSI6ZmFsc2UsInNob3Vs'
    'ZEJlSW5Db21tZW50cyI6dHJ1ZX19LCJjb2xsZWN0aW9uQ2xlYXJzIjowLCJ3b3JrZXJDYWxscyI6'
    'W3siZmluZFJlZ2lvblNlY3Rpb25IZWFkZXJzIjpmYWxzZSwiZmluZE1hcmtTZWN0aW9uSGVhZGVy'
    'cyI6dHJ1ZSwibWFya1NlY3Rpb25IZWFkZXJSZWdleCI6Ik1BUks6XFxzKig/PGxhYmVsPi4qKSQi'
    'LCJibG9ja0NvbW1lbnRTdGFydFRva2VuIjoiLyoiLCJibG9ja0NvbW1lbnRFbmRUb2tlbiI6Iiov'
    'IiwiZm9sZGluZ1N0YXJ0IjoiXlxccypcXC9cXC9cXHMqI3JlZ2lvblxcYiIsImZvbGRpbmdFbmQi'
    'OiJeXFxzKlxcL1xcL1xccyojZW5kcmVnaW9uXFxiIn1dfV19LHsibmFtZSI6ImRpc3Bvc2UgY2xl'
    'YXJzIGRlY29yYXRpb25zIGFuZCBjYW5jZWxzIHNjaGVkdWxlciIsIm1pbmltYXBLZXkiOiJtYXJr'
    'IiwidGV4dCI6Ii8vIE1BUks6IEFscGhhXG5jb25zdCB4ID0gMTtcbiIsImxhbmd1YWdlSWQiOm51'
    'bGwsImRlZmVyV29ya2VyIjpmYWxzZSwic3RlcHMiOlt7Im9wIjoiZWxhcHNlIiwibXMiOjB9LHsi'
    'b3AiOiJjaGVja3BvaW50IiwibmFtZSI6ImFmdGVyLXNjaGVkdWxlLTAifSx7Im9wIjoiZGlzcG9z'
    'ZSJ9LHsib3AiOiJjaGVja3BvaW50IiwibmFtZSI6ImFmdGVyLWRpc3Bvc2UifV0sImNoZWNrcG9p'
    'bnRzIjpbeyJuYW1lIjoiYWZ0ZXItc2NoZWR1bGUtMCIsInNjaGVkdWxlZCI6ZmFsc2UsImRlY29y'
    'YXRpb25DYWxscyI6W3sib2xkRGVjb3JhdGlvbnMiOltdLCJuZXdEZWNvcmF0aW9ucyI6W3sicmFu'
    'Z2UiOnsic3RhcnRMaW5lTnVtYmVyIjoxLCJzdGFydENvbHVtbiI6NCwiZW5kTGluZU51bWJlciI6'
    'MSwiZW5kQ29sdW1uIjoxNX0sImRlc2NyaXB0aW9uIjoic2VjdGlvbi1oZWFkZXIiLCJzdGlja2lu'
    'ZXNzIjozLCJjb2xsYXBzZU9uUmVwbGFjZUVkaXQiOnRydWUsIm1pbmltYXAiOnsiY29sb3IiOiIi'
    'LCJwb3NpdGlvbiI6MSwic2VjdGlvbkhlYWRlclN0eWxlIjoxLCJzZWN0aW9uSGVhZGVyVGV4dCI6'
    'IkFscGhhIn19XSwibmV3SWRzIjpbImRlYzEiXX1dLCJvY2N1cnJlbmNlcyI6eyJkZWMxIjp7InJh'
    'bmdlIjp7InN0YXJ0TGluZU51bWJlciI6MSwic3RhcnRDb2x1bW4iOjQsImVuZExpbmVOdW1iZXIi'
    'OjEsImVuZENvbHVtbiI6MTV9LCJ0ZXh0IjoiQWxwaGEiLCJoYXNTZXBhcmF0b3JMaW5lIjpmYWxz'
    'ZSwic2hvdWxkQmVJbkNvbW1lbnRzIjp0cnVlfX0sImNvbGxlY3Rpb25DbGVhcnMiOjAsIndvcmtl'
    'ckNhbGxzIjpbeyJmaW5kUmVnaW9uU2VjdGlvbkhlYWRlcnMiOmZhbHNlLCJmaW5kTWFya1NlY3Rp'
    'b25IZWFkZXJzIjp0cnVlLCJtYXJrU2VjdGlvbkhlYWRlclJlZ2V4IjoiTUFSSzpcXHMqKD88bGFi'
    'ZWw+LiopJCIsImJsb2NrQ29tbWVudFN0YXJ0VG9rZW4iOiIvKiIsImJsb2NrQ29tbWVudEVuZFRv'
    'a2VuIjoiKi8iLCJmb2xkaW5nU3RhcnQiOiJeXFxzKlxcL1xcL1xccyojcmVnaW9uXFxiIiwiZm9s'
    'ZGluZ0VuZCI6Il5cXHMqXFwvXFwvXFxzKiNlbmRyZWdpb25cXGIifV19LHsibmFtZSI6ImFmdGVy'
    'LWRpc3Bvc2UiLCJzY2hlZHVsZWQiOmZhbHNlLCJkZWNvcmF0aW9uQ2FsbHMiOltdLCJvY2N1cnJl'
    'bmNlcyI6eyJkZWMxIjp7InJhbmdlIjp7InN0YXJ0TGluZU51bWJlciI6MSwic3RhcnRDb2x1bW4i'
    'OjQsImVuZExpbmVOdW1iZXIiOjEsImVuZENvbHVtbiI6MTV9LCJ0ZXh0IjoiQWxwaGEiLCJoYXNT'
    'ZXBhcmF0b3JMaW5lIjpmYWxzZSwic2hvdWxkQmVJbkNvbW1lbnRzIjp0cnVlfX0sImNvbGxlY3Rp'
    'b25DbGVhcnMiOjEsIndvcmtlckNhbGxzIjpbXX1dfV19Cg==';

Map<String, Object?> batch869Truth() =>
    (jsonDecode(utf8.decode(base64.decode(_batch869TruthB64))) as Map)
        .cast<String, Object?>();

class SectionHeadersStep {
  SectionHeadersStep(this.op, {this.ms = 0, this.name = '', this.event = '', this.text = ''});

  final String op;
  final int ms;
  final String name;
  final String event;
  final String text;
}

class SectionHeadersCheckpoint {
  SectionHeadersCheckpoint({
    required this.name,
    required this.scheduled,
    required this.decorationCalls,
    required this.occurrences,
    required this.collectionClears,
    required this.workerCalls,
  });

  final String name;
  final bool scheduled;
  final List<Object?> decorationCalls;
  final Map<String, Object?> occurrences;
  final int collectionClears;
  final List<Object?> workerCalls;
}

class SectionHeadersMirrorCase {
  SectionHeadersMirrorCase({
    required this.name,
    required this.minimapKey,
    required this.text,
    required this.languageId,
    required this.deferWorker,
    required this.steps,
    required this.checkpoints,
  });

  final String name;
  final String minimapKey;
  final String text;
  final String languageId;
  final bool deferWorker;
  final List<SectionHeadersStep> steps;
  final List<SectionHeadersCheckpoint> checkpoints;
}

List<SectionHeadersMirrorCase> _parseCases() {
  final List<Object?> rawCases = batch869Truth()['cases']! as List<Object?>;
  return rawCases.map<SectionHeadersMirrorCase>((Object? rawCase) {
    final Map<String, Object?> c = (rawCase! as Map).cast<String, Object?>();
    final List<Object?> rawSteps = c['steps']! as List<Object?>;
    final List<Object?> rawCheckpoints = c['checkpoints']! as List<Object?>;
    return SectionHeadersMirrorCase(
      name: c['name']! as String,
      minimapKey: c['minimapKey']! as String,
      text: c['text']! as String,
      languageId: c['languageId'] as String? ?? 'sectionTest',
      deferWorker: c['deferWorker']! as bool,
      steps: rawSteps.map<SectionHeadersStep>((Object? rawStep) {
        final Map<String, Object?> s = (rawStep! as Map).cast<String, Object?>();
        return SectionHeadersStep(
          s['op']! as String,
          ms: s['ms'] as int? ?? 0,
          name: s['name'] as String? ?? '',
          event: s['event'] as String? ?? '',
          text: s['text'] as String? ?? '',
        );
      }).toList(),
      checkpoints: rawCheckpoints.map<SectionHeadersCheckpoint>((Object? rawCheckpoint) {
        final Map<String, Object?> ck =
            (rawCheckpoint! as Map).cast<String, Object?>();
        return SectionHeadersCheckpoint(
          name: ck['name']! as String,
          scheduled: ck['scheduled']! as bool,
          decorationCalls: ck['decorationCalls']! as List<Object?>,
          occurrences: (ck['occurrences']! as Map).cast<String, Object?>(),
          collectionClears: ck['collectionClears']! as int,
          workerCalls: ck['workerCalls']! as List<Object?>,
        );
      }).toList(),
    );
  }).toList();
}

final List<SectionHeadersMirrorCase> sectionHeadersCases = _parseCases();
