import 'dart:io';

import 'package:flutter/services.dart';

/// Loads the app's bundled faces and the Material icon font, so a test lays
/// text out with the real glyph widths (the default test font is far wider)
/// and a golden shows real type. Call from setUpAll.
Future<void> loadAppFonts() async {
  Future<void> load(String family, String path) async {
    final file = File(path);
    if (!file.existsSync()) return;
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
    await loader.load();
  }

  await load('SofiaSans', 'assets/fonts/SofiaSans.ttf');
  await load('SofiaSansCondensed', 'assets/fonts/SofiaSansCondensed.ttf');
  await load('Commissioner', 'assets/fonts/Commissioner.ttf');
  await load('JetBrainsMono', 'assets/fonts/JetBrainsMono.ttf');
  // The icon font ships with the SDK; flutter_tester runs from inside it.
  var root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) {
    final exe = Platform.resolvedExecutable;
    final at = exe.indexOf('/bin/cache/');
    if (at > 0) root = exe.substring(0, at);
  }
  if (root != null) {
    await load('MaterialIcons', '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  }
}
