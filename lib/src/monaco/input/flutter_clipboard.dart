// Flutter Clipboard adapter for the controller's clipboard seam.
import 'package:flutter/services.dart';

import '../controller/clipboard.dart';

class FlutterMonacoClipboard implements MonacoClipboard {
  const FlutterMonacoClipboard();

  @override
  Future<String?> readText() async {
    final ClipboardData? data = await Clipboard.getData(Clipboard.kTextPlain);
    return data?.text;
  }

  @override
  Future<void> writeText(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
  }
}
