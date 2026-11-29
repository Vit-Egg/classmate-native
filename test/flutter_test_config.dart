import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Testy měří rozvržení se skutečnými písmy aplikace (Instrument Sans, Bricolage Grotesque),
/// ne s testovacím písmem, které má jiné rozměry. Platí pro všechny testy ve složce test/.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final f in files) {
      final bytes = File(f).readAsBytesSync();
      loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await loader.load();
  }

  await load('InstrumentSans', ['assets/fonts/InstrumentSans.ttf', 'assets/fonts/InstrumentSans-Italic.ttf']);
  await load('BricolageGrotesque', ['assets/fonts/BricolageGrotesque.ttf']);
  await testMain();
}
