// The few Windows calls Cadence needs: which window you were in, getting back to it, and pasting.
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

class Win {
  /// The window you were typing in. Kept as an opaque handle.
  static Object? foreground() => GetForegroundWindow();

  static String title(Object? h) {
    if (h is! HWND) return '';
    final n = GetWindowTextLength(h).value;
    if (n <= 0) return '';
    final b = wsalloc(n + 1);
    try {
      GetWindowText(h, b, n + 1);
      return b.toDartString();
    } finally {
      free(b);
    }
  }

  static void focus(Object? h) {
    if (h is HWND) SetForegroundWindow(h);
  }

  static void _keys(List<(VIRTUAL_KEY, bool)> keys) {
    final input = calloc<INPUT>(keys.length);
    try {
      for (final (i, (vk, up)) in keys.indexed) {
        input[i].type = INPUT_KEYBOARD;
        input[i].ki.wVk = vk;
        input[i].ki.dwFlags = up ? KEYEVENTF_KEYUP : KEYBD_EVENT_FLAGS(0);
      }
      SendInput(keys.length, input, sizeOf<INPUT>());
    } finally {
      free(input);
    }
  }

  /// Lets go of any keys still held from the shortcut, then presses Ctrl+V.
  static void paste() => _keys([
        (VK_SHIFT, true), (VK_MENU, true), (VK_LWIN, true), (VK_RWIN, true), (VK_SPACE, true),
        (VK_CONTROL, false), (VIRTUAL_KEY(0x56), false), (VIRTUAL_KEY(0x56), true), (VK_CONTROL, true),
      ]);

  static (int, int) screen() => (GetSystemMetrics(SM_CXSCREEN), GetSystemMetrics(SM_CYSCREEN));

  static void beep({bool start = true}) => MessageBeep(start ? MB_OK : MB_ICONASTERISK);

  /// Held open while Cadence runs; a second copy can't take the same port.
  static ServerSocket? lock;

  /// False when Cadence is already running, so a second copy can step aside.
  static Future<bool> firstCopy() async {
    try {
      lock = await ServerSocket.bind(InternetAddress.loopbackIPv4, 47613);
      return true;
    } on SocketException {
      return false;
    }
  }
}
