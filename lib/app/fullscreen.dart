import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Celá obrazovka: F11 přepíná, Esc ji ukončí.
/// Windows – vlastní kanál „classmate/window“ v runneru (okno bez rámečku přes celý monitor);
/// Android – skryje systémové lišty (režim immersive), třeba s připojenou klávesnicí.
class Fullscreen {
  static const _channel = MethodChannel('classmate/window');
  static bool _on = false;
  static bool get isOn => _on;

  static Future<void> set(bool on) async {
    if (Platform.isWindows) {
      try {
        _on = await _channel.invokeMethod<bool>('setFullscreen', on) ?? on;
      } on MissingPluginException {
        _on = false; // testy, jiné platformy
      }
    } else if (Platform.isAndroid) {
      await SystemChrome.setEnabledSystemUIMode(on ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
      _on = on;
    }
  }

  static Future<void> toggle() => set(!_on);
}

/// Klávesy pro celou aplikaci: F11 (celá obrazovka), Esc (ukončí celou obrazovku).
/// Poslouchá klávesnici globálně, takže funguje i při psaní do pole; Esc se „spotřebuje“ jen v celé obrazovce,
/// jinak dál zavírá dialogy jako obvykle.
class AppKeys extends StatefulWidget {
  const AppKeys({super.key, required this.child});
  final Widget child;

  /// Rozhodne o jedné klávese; true = obslouženo.
  static bool handle(KeyEvent e) {
    if (e is! KeyDownEvent) return false;
    if (e.logicalKey == LogicalKeyboardKey.f11) {
      Fullscreen.toggle();
      return true;
    }
    if (e.logicalKey == LogicalKeyboardKey.escape && Fullscreen.isOn) {
      Fullscreen.set(false);
      return true;
    }
    return false;
  }

  @override
  State<AppKeys> createState() => _AppKeysState();
}

class _AppKeysState extends State<AppKeys> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(AppKeys.handle);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(AppKeys.handle);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
