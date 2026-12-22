import 'package:cadence_desktop/place.dart';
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
}
