// Colours, type and the Myna. Marigold means one thing only: the microphone.
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const marigold = Color(0xFFFFB31A), ink = Color(0xFF24122F);

class Look {
  const Look(this.dark);
  factory Look.of(BuildContext c) => Look(Theme.of(c).brightness == Brightness.dark);
  final bool dark;
  Color get bg => dark ? const Color(0xFF170C1F) : const Color(0xFFFBFAFC);
  Color get raise => dark ? const Color(0xFF24162F) : Colors.white;
  Color get sunk => dark ? const Color(0xFF2A1A36) : const Color(0xFFF1EDF5);
  Color get text => dark ? const Color(0xFFF7F1FA) : ink;
  Color get dim => dark ? const Color(0xFFB9A9C4) : const Color(0xFF6B5B76);
  Color get line => dark ? const Color(0xFF3B2A47) : const Color(0xFFE4DDEA);
  Color get onText => dark ? ink : Colors.white;
  Color get bad => dark ? const Color(0xFFFF9CAB) : const Color(0xFFA8233B);
}

TextStyle type(double size, {double w = 420, double wide = 100, Color? color, double height = 1.42}) => TextStyle(
      fontFamily: 'Anek', fontFamilyFallback: const ['AnekDevanagari', 'AnekKannada'], fontSize: size, height: height, color: color, letterSpacing: size > 24 ? -size * 0.015 : 0,
      fontWeight: w >= 600 ? FontWeight.w700 : w >= 500 ? FontWeight.w500 : FontWeight.w400,
      fontVariations: [FontVariation('wght', w), FontVariation('wdth', wide)],
    );
TextStyle title(double size, {Color? color}) => type(size, w: 660, wide: 112, height: 1.14, color: color);

ThemeData themeFor(Brightness b) {
  final l = Look(b == Brightness.dark);
  final scheme = ColorScheme.fromSeed(seedColor: ink, brightness: b).copyWith(primary: l.text, onPrimary: l.onText, surface: l.bg, onSurface: l.text, surfaceContainerHigh: l.raise, outline: l.line, error: l.bad);
  return ThemeData(
    colorScheme: scheme, scaffoldBackgroundColor: l.bg, fontFamily: 'Anek',
    textTheme: TextTheme(bodyLarge: type(17), bodyMedium: type(17), titleMedium: type(17), labelLarge: type(17, w: 550)).apply(bodyColor: l.text, displayColor: l.text),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true, fillColor: l.raise, hintStyle: type(17, color: l.dim), contentPadding: const EdgeInsets.fromLTRB(16, 15, 16, 13),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: l.line, width: 1.5)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: l.text, width: 1.5)),
    ),
    snackBarTheme: SnackBarThemeData(backgroundColor: l.text, contentTextStyle: type(16, color: l.onText), behavior: SnackBarBehavior.floating, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
  );
}

void say(BuildContext c, String text) => ScaffoldMessenger.of(c)..hideCurrentSnackBar()..showSnackBar(SnackBar(content: Text(text), margin: const EdgeInsets.fromLTRB(16, 0, 16, 16)));

class Pill extends StatelessWidget {
  const Pill(this.label, this.onTap, {super.key, this.icon, this.solid = false, this.color});
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool solid;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), fg = color ?? (solid ? l.onText : l.text);
    return Material(
      color: solid ? l.text : l.sunk, shape: const StadiumBorder(), clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [if (icon != null) ...[Icon(icon, size: 20, color: fg), const SizedBox(width: 8)], Flexible(child: Text(label, style: type(17, w: 550, color: fg, height: 1.2)))]),
        ),
      ),
    );
  }
}

/// Side by side choices.
class Choice extends StatelessWidget {
  const Choice(this.options, this.value, this.onPick, {super.key});
  final Map<String, String> options;
  final String value;
  final ValueChanged<String> onPick;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return Container(
      padding: const EdgeInsets.all(4), decoration: ShapeDecoration(color: l.sunk, shape: const StadiumBorder()),
      child: Row(children: [
        for (final o in options.entries)
          Expanded(
            child: Semantics(
              button: true, selected: o.key == value,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () { HapticFeedback.selectionClick(); onPick(o.key); },
                child: Container(
                  alignment: Alignment.center, constraints: const BoxConstraints(minHeight: 42), padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: ShapeDecoration(color: o.key == value ? (l.dark ? const Color(0xFF4A3658) : l.raise) : Colors.transparent, shape: const StadiumBorder()),
                  child: Text(o.value, maxLines: 1, overflow: TextOverflow.ellipsis, style: type(16, w: 520, color: o.key == value ? l.text : l.dim, height: 1.2)),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// The logo. [open] parts the beak and [voice] moves the bars on its wing.
class Myna extends StatelessWidget {
  const Myna({super.key, this.size = 32, this.body = ink, this.accent = marigold, this.hole = Colors.white, this.pupil = ink, this.open = 0, this.voice});
  final double size, open;
  final Color body, accent, hole, pupil;
  final List<double>? voice;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(child: CustomPaint(size: Size.square(size), painter: _MynaPainter(this)));
}

class _MynaPainter extends CustomPainter {
  _MynaPainter(this.m);
  final Myna m;
  @override
  void paint(Canvas c, Size s) {
    c.scale(s.width / 440);
    c.translate(-48, -36);
    final p = Paint()..isAntiAlias = true;
    p.color = m.body;
    c.drawPath(Path()..moveTo(388, 196)..cubicTo(388, 338, 306, 416, 186, 416)..lineTo(86, 416)..arcToPoint(const Offset(78, 391), radius: const Radius.circular(14))..cubicTo(140, 349, 168, 283, 172, 196)..arcToPoint(const Offset(388, 196), radius: const Radius.circular(108))..close(), p);
    final beak = Paint()..isAntiAlias = true..color = m.accent..strokeWidth = 14..strokeJoin = StrokeJoin.round..style = PaintingStyle.fill;
    void half(Path path, double turn) {
      c.save();
      c.translate(392, 201);
      c.rotate(turn);
      c.translate(-392, -201);
      c.drawPath(path, beak..style = PaintingStyle.fill);
      c.drawPath(path, beak..style = PaintingStyle.stroke);
      c.restore();
    }
    final a = m.open.clamp(0.0, 1.0) * 0.42;
    half(Path()..moveTo(394, 168)..lineTo(450, 199)..lineTo(394, 201)..close(), -a);
    half(Path()..moveTo(394, 201)..lineTo(450, 203)..lineTo(394, 234)..close(), a);
    c.drawCircle(const Offset(304, 184), 33, p..color = m.accent);
    c.drawCircle(const Offset(312, 184), 15, p..color = m.pupil);
    p.color = m.hole;
    const x = [214.0, 254.0, 294.0], h = [56.0, 104.0, 60.0], y = [328.0, 320.0, 320.0];
    for (var i = 0; i < 3; i++) {
      final v = m.voice == null ? h[i] : 30 + 88 * (m.voice![i].clamp(0.0, 1.0));
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x[i], y[i]), width: 24, height: v), const Radius.circular(12)), p);
    }
  }
  @override
  bool shouldRepaint(_MynaPainter o) => o.m.open != m.open || o.m.voice != m.voice || o.m.body != m.body;
}

class Wave extends StatelessWidget {
  const Wave(this.levels, {super.key});
  final List<double> levels;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(child: CustomPaint(size: const Size(double.infinity, 92), painter: _WavePainter(List.of(levels))));
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.v);
  final List<double> v;
  @override
  void paint(Canvas c, Size s) {
    const step = 9.6;
    final n = s.width ~/ step;
    for (var i = 0; i < n; i++) {
      final k = v.length - n + i, x = k < 0 ? 0.0 : v[k], h = max(5.0, min(1.0, x * 1.1) * s.height);
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(i * step + 2.5, s.height / 2), width: 5, height: h), const Radius.circular(3)), Paint()..color = ink.withValues(alpha: 0.28 + 0.72 * i / n));
    }
  }
  @override
  bool shouldRepaint(_WavePainter o) => true;
}
