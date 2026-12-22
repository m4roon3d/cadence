// Everything that needs the phone itself. An iPhone version answers the same calls in Swift.
import 'package:flutter/services.dart';

import 'store.dart';

class Phone {
  Phone._() {
    _c.setMethodCallHandler((call) async {
      final a = call.arguments;
      switch (call.method) {
        case 'words': onWords?.call('${a['text']}', '${a['live']}');
        case 'level': onLevel?.call((a as num).toDouble());
        case 'done': onDone?.call(a['text'] as String?, a['wav'] as String?, (a['secs'] as num).toDouble());
        case 'failed': onFailed?.call('$a');
        case 'intent': onIntent?.call(a as Map);
        case 'meetingStopped': onMeetingStopped?.call('$a');
        case 'played': onPlayed?.call();
      }
    });
  }
  static final it = Phone._();
  static const _c = MethodChannel('cadence/native');

  void Function(String text, String live)? onWords;
  void Function(double level)? onLevel;
  void Function(String? text, String? wav, double secs)? onDone;
  void Function(String message)? onFailed;
  void Function(Map m)? onIntent;
  void Function(String path)? onMeetingStopped;
  void Function()? onPlayed;
  /// Picks an audio file and brings it in. Null if nothing was picked; {'failed': true} if it couldn't be read.
  Future<Map?> importAudio() => _c.invokeMethod<Map>('importAudio');
  Future<bool> askCalendar() async => await _c.invokeMethod<bool>('askCalendar') ?? false;
  Future<Map?> eventAt(DateTime at) => _c.invokeMethod<Map>('eventAt', {'at': at.millisecondsSinceEpoch});
  Future<bool> email(List<String> to, String subject, String body) async => await _c.invokeMethod<bool>('email', {'to': to, 'subject': subject, 'body': body}) ?? false;
  /// Plays a recording. Returns its length in seconds, or null if it can't be played.
  Future<double?> play(String path) => _c.invokeMethod<double>('play', {'path': path});
  Future<void> stopPlay() => _c.invokeMethod('stopPlay');

  Future<bool> askNotify() async => await _c.invokeMethod<bool>('askNotify') ?? false;
  Future<bool> meetStart(String path) async => await _c.invokeMethod<bool>('meetStart', {'path': path}) ?? false;
  Future<void> meetStop() => _c.invokeMethod('meetStop');
  /// The recording in progress, if any, and when it started.
  Future<(String?, DateTime?)> meetState() async {
    final m = await _c.invokeMapMethod<String, Object?>('meetState');
    final at = (m?['since'] as num?)?.toInt() ?? 0;
    return (m?['path'] as String?, at > 0 ? DateTime.fromMillisecondsSinceEpoch(at) : null);
  }
  Future<void> remind(String id, DateTime at) => _c.invokeMethod('remind', {'id': id, 'at': at.millisecondsSinceEpoch});
  Future<void> unremind(String id) => _c.invokeMethod('unremind', {'id': id});
  /// Offline mode: whether the language is on the phone: ready, download, pending or none.
  Future<String> offlineLanguage(String lang) async => await _c.invokeMethod<String>('offlineLanguage', {'lang': lang}) ?? 'none';
  Future<void> offlineDownload(String lang) => _c.invokeMethod('offlineDownload', {'lang': lang});
  /// Writes out a recording on the phone. Returns its turns and, if it failed, why.
  Future<(List<Line>, String)> hearFile(String path, String lang) async {
    final m = await _c.invokeMapMethod<String, Object?>('hearFile', {'path': path, 'lang': lang});
    final lines = [for (final l in (m?['lines'] as List? ?? []).whereType<Map>()) Line('', '${l['at'] ?? ''}', '${l['text'] ?? ''}')];
    return (lines, '${m?['note'] ?? ''}');
  }
  /// Sets the morning brief from what is saved as 'brief', or turns it off.
  Future<void> brief() => _c.invokeMethod('brief');
  Future<void> exactAlarms() => _c.invokeMethod('exactAlarms');
  Future<bool> calendar(String title, DateTime? at, bool timed, String details) async => await _c.invokeMethod<bool>('calendar', {'title': title, 'at': at?.millisecondsSinceEpoch, 'timed': timed, 'details': details}) ?? false;

  /// What opened the app: shared text, or a request to start talking.
  Future<Map?> launch() => _c.invokeMethod<Map>('launch');
  Future<List<String>?> contacts() async => (await _c.invokeMethod<List>('contacts'))?.cast<String>();
  Future<bool> saveFile(String name, String text, [String mime = 'application/json']) async => await _c.invokeMethod<bool>('saveFile', {'name': name, 'text': text, 'mime': mime}) ?? false;
  Future<String?> openFile() => _c.invokeMethod<String>('openFile');

  Future<String> dir() async => (await _c.invokeMethod<String>('dir'))!;
  Future<Map<String, bool>> status() async => (await _c.invokeMapMethod<String, bool>('status')) ?? {};
  Future<bool> askMic() async => await _c.invokeMethod<bool>('askMic') ?? false;
  Future<void> openKeyboards() => _c.invokeMethod('openKeyboards');
  Future<void> openBubble() => _c.invokeMethod('openBubble');
  Future<void> openApp() => _c.invokeMethod('openApp');
  Future<void> openUrl(String url) => _c.invokeMethod('openUrl', {'url': url});
  Future<void> share(String text) => _c.invokeMethod('share', {'text': text});
  Future<void> start(String engine, String lang, [List<String> bias = const []]) => _c.invokeMethod('start', {'engine': engine, 'lang': lang, 'bias': bias});
  Future<void> stop() => _c.invokeMethod('stop');
  Future<void> cancel() => _c.invokeMethod('cancel');
}
