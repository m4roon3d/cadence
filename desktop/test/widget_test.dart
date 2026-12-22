import 'package:cadence_desktop/main.dart';
import 'package:cadence_desktop/place.dart';
import 'package:flutter/services.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('window titles map to the kind of writing', () {
    expect(placeForTitle('Inbox - ramanaa@example.com - Outlook'), 'email');
    expect(placeForTitle('Inbox (3) - Gmail - Google Chrome'), 'email');
    expect(placeForTitle('main.dart - cadence - Visual Studio Code'), 'code');
    expect(placeForTitle('WhatsApp'), 'message');
    expect(placeForTitle('Q1 plan - Google Docs - Google Chrome'), 'note');
    expect(placeForTitle('Some other window'), 'message');
  });
  test('shortcuts are named without debug names', () {
    expect(shortcutText(HotKey(key: PhysicalKeyboardKey.space, modifiers: [HotKeyModifier.control, HotKeyModifier.shift])), 'Ctrl+Shift+Space');
    expect(keyName(PhysicalKeyboardKey.keyD), 'D');
    expect(keyName(PhysicalKeyboardKey.f9), 'F9');
  });
}
