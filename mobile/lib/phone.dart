// Everything that needs the phone itself. An iPhone version answers the same calls in Swift.
import 'package:flutter/services.dart';

class Phone {
  Phone._() {
    _c.setMethodCallHandler((call) async {
      final a = call.arguments;
      switch (call.method) {
        case 'words': onWords?.call('${a['text']}', '${a['live']}');
        case 'level': onLevel?.call((a as num).toDouble());
        case 'done': onDone?.call(a['text'] as String?, a['wav'] as String?, (a['secs'] as num).toDouble());
        case 'failed': onFailed?.call('$a');
      }
    });
  }
  static final it = Phone._();
  static const _c = MethodChannel('cadence/native');

  void Function(String text, String live)? onWords;
  void Function(double level)? onLevel;
  void Function(String? text, String? wav, double secs)? onDone;
  void Function(String message)? onFailed;

  Future<String> dir() async => (await _c.invokeMethod<String>('dir'))!;
  Future<Map<String, bool>> status() async => (await _c.invokeMapMethod<String, bool>('status')) ?? {};
  Future<bool> askMic() async => await _c.invokeMethod<bool>('askMic') ?? false;
  Future<void> openKeyboards() => _c.invokeMethod('openKeyboards');
  Future<void> openBubble() => _c.invokeMethod('openBubble');
  Future<void> openApp() => _c.invokeMethod('openApp');
  Future<void> openUrl(String url) => _c.invokeMethod('openUrl', {'url': url});
  Future<void> share(String text) => _c.invokeMethod('share', {'text': text});
  Future<void> start(String engine, String lang) => _c.invokeMethod('start', {'engine': engine, 'lang': lang});
  Future<void> stop() => _c.invokeMethod('stop');
  Future<void> cancel() => _c.invokeMethod('cancel');
}
