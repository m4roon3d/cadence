// The few Windows calls Cadence needs: which window you were in, getting back to it, and pasting.
import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

class Win {
  static int foreground() => GetForegroundWindow();

  static String title(int h) {
    if (h == 0) return '';
    final n = GetWindowTextLength(h);
    if (n <= 0) return '';
    final b = wsalloc(n + 1);
    try {
      GetWindowText(h, b, n + 1);
      return b.toDartString();
    } finally {
      free(b);
    }
  }

  static void focus(int h) {
    if (h != 0) SetForegroundWindow(h);
  }

  static void _key(int vk, {bool up = false}) => keybd_event(vk, 0, up ? KEYEVENTF_KEYUP : 0, 0);

  /// Lets go of any keys still held from the shortcut, then presses Ctrl+V.
  static void paste() {
    for (final k in [VK_SHIFT, VK_MENU, VK_LWIN, VK_RWIN, VK_SPACE]) {
      _key(k, up: true);
    }
    _key(VK_CONTROL);
    _key(0x56);
    _key(0x56, up: true);
    _key(VK_CONTROL, up: true);
  }

  static (int, int) screen() => (GetSystemMetrics(SM_CXSCREEN), GetSystemMetrics(SM_CYSCREEN));

  static void beep({bool start = true}) => MessageBeep(start ? MB_OK : MB_ICONASTERISK);

  /// False when Cadence is already running, so a second copy can step aside.
  static bool firstCopy() {
    final name = 'Local\\CadenceForWindows'.toNativeUtf16();
    try {
      CreateMutex(nullptr, FALSE, name);
      return GetLastError() != ERROR_ALREADY_EXISTS;
    } finally {
      free(name);
    }
  }
}
