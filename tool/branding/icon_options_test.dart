// Renders the app icon options from the approved logo code (LuxeTivooLogo / LuxeCrown)
// to PNG files, plus one comparison sheet showing each option at real phone sizes.
//
//   flutter test tool/branding/icon_options_test.dart --dart-define=OUT=/some/folder
//
// Not part of the normal test run (it lives outside test/).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tivoo/core/theme/luxe_theme.dart';
import 'package:tivoo/core/widgets/luxe_tivoo_logo.dart';

const _out = String.fromEnvironment('OUT', defaultValue: 'build/branding');

Future<void> _loadFonts() async {
  final pacifico = FontLoader('Pacifico')
    ..addFont(rootBundle.load('assets/fonts/Pacifico-Regular.ttf'));
  await pacifico.load();
  final sdk = Platform.environment['FLUTTER_ROOT'] ??
      '${Platform.environment['HOME']}/development/flutter';
  final iconsFile = File('$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  final roboto = File('$sdk/bin/cache/artifacts/material_fonts/Roboto-Bold.ttf');
  if (roboto.existsSync()) {
    final loader = FontLoader('Roboto')
      ..addFont(Future.value(ByteData.view(roboto.readAsBytesSync().buffer)));
    await loader.load();
  }
  if (iconsFile.existsSync()) {
    final icons = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.view(iconsFile.readAsBytesSync().buffer)));
    await icons.load();
  }
}

/// Deep Tivoo night background with a soft violet glow, the same family as the app.
class IconBackground extends StatelessWidget {
  final Widget child;
  const IconBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -0.15),
            radius: 0.95,
            colors: [Color(0xFF3A1F86), Color(0xFF1A0F4A), LuxeColors.bg],
            stops: [0.0, 0.55, 1.0],
          ),
        ),
        child: Center(child: child),
      );
}

/// Pacifico letters with the logo's dark outline, glow and gradient fill.
class ScriptLetters extends StatelessWidget {
  final String text;
  final double size;
  final Gradient fill;
  final Color glow;
  const ScriptLetters(this.text,
      {super.key, required this.size, required this.fill, required this.glow});

  @override
  Widget build(BuildContext context) {
    final base = TextStyle(fontFamily: 'Pacifico', fontSize: size, height: 1.15);
    return Stack(children: [
      Text(text,
          style: base.copyWith(
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = size * 0.1
              ..color = const Color(0xFF1A0B3D),
            shadows: [Shadow(color: glow, blurRadius: size * 0.35)],
          )),
      ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: fill.createShader,
        child: Text(text, style: base.copyWith(color: Colors.white)),
      ),
    ]);
  }
}

const _goldFill = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [Color(0xFFFFF6CF), LuxeColors.goldLight, LuxeColors.gold, LuxeColors.goldDeep],
  stops: [0.0, 0.35, 0.6, 1.0],
);
const _violetFill = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFFE2C6FF), LuxeColors.violet, LuxeColors.blue],
);

/// Option A: the crown resting on a big gold script "T".
Widget optionA(double s) => IconBackground(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Transform.rotate(angle: -0.12, child: LuxeCrown(size: s * 0.27)),
        Transform.translate(
          offset: Offset(0, -s * 0.015),
          child: ScriptLetters('T',
              size: s * 0.44, fill: _goldFill, glow: const Color(0x99FFC928)),
        ),
      ]),
    );

/// Option B: the crown over the full "Tivoo" wordmark (gold Tiv, violet oo).
Widget optionB(double s) => IconBackground(
      child: Padding(
        padding: EdgeInsets.only(top: s * 0.06),
        child: LuxeTivooLogo(size: s * 0.25, showTagline: false),
      ),
    );

/// Option C: the crown alone, large and glowing, over a violet "oo" smile.
Widget optionC(double s) => IconBackground(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        LuxeCrown(size: s * 0.46),
        Transform.translate(
          offset: Offset(0, -s * 0.03),
          child: ScriptLetters('oo',
              size: s * 0.27, fill: _violetFill, glow: const Color(0x99B04DFF)),
        ),
      ]),
    );

/// The crown with two violet jewels on its band: the "oo" of Tivoo hidden in the crown.
class GemCrown extends StatelessWidget {
  final double size;
  const GemCrown({super.key, required this.size});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size * 0.8,
        child: Stack(children: [
          LuxeCrown(size: size),
          Positioned.fill(child: CustomPaint(painter: _GemsPainter())),
        ]),
      );
}

class _GemsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final r = w * 0.085;
    for (final x in [w * 0.37, w * 0.63]) {
      final c = Offset(x, h * 0.885);
      canvas.drawCircle(c, r * 1.35, Paint()
        ..color = const Color(0x99B04DFF)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.6));
      canvas.drawCircle(c, r * 1.12, Paint()..color = const Color(0xFFFFE680));
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(-0.35, -0.4),
            colors: [Color(0xFFF1E2FF), Color(0xFFB04DFF), Color(0xFF3D2BD0)],
            stops: [0.0, 0.45, 1.0],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
      canvas.drawCircle(c.translate(-r * 0.35, -r * 0.38), r * 0.22, Paint()..color = const Color(0xCCFFFFFF));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// C1: the crown alone, big and glowing.
Widget optionC1(double s) => IconBackground(
      child: Padding(padding: EdgeInsets.only(bottom: s * 0.04), child: LuxeCrown(size: s * 0.6)),
    );

/// C2: the crown with the full "Tivoo" word under it.
Widget optionC2(double s) => IconBackground(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        LuxeCrown(size: s * 0.46),
        SizedBox(height: s * 0.01),
        Row(mainAxisSize: MainAxisSize.min, children: [
          ScriptLetters('Tiv', size: s * 0.15, fill: _goldFill, glow: const Color(0x99FFC928)),
          ScriptLetters('oo', size: s * 0.15, fill: _violetFill, glow: const Color(0x99B04DFF)),
        ]),
      ]),
    );

/// C3: the crown inside a gold ring, like a royal seal.
Widget optionC3(double s) => IconBackground(
      child: Container(
        width: s * 0.72,
        height: s * 0.72,
        padding: EdgeInsets.all(s * 0.028),
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: SweepGradient(colors: [
            LuxeColors.goldLight, LuxeColors.goldDeep, LuxeColors.violet, LuxeColors.gold, LuxeColors.goldLight,
          ]),
          boxShadow: [BoxShadow(color: Color(0x66FFC928), blurRadius: 30)],
        ),
        child: Container(
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(colors: [Color(0xFF2E1B78), Color(0xFF0E0B2C)]),
          ),
          alignment: Alignment.center,
          padding: EdgeInsets.only(bottom: s * 0.03),
          child: LuxeCrown(size: s * 0.42),
        ),
      ),
    );

/// C4: the crown with two violet jewels on its band (the "oo", hidden in the crown).
Widget optionC4(double s) => IconBackground(
      child: Padding(padding: EdgeInsets.only(bottom: s * 0.04), child: GemCrown(size: s * 0.6)),
    );

final _options = <String, Widget Function(double)>{
  'C1_crown': optionC1,
  'C2_crown_word': optionC2,
  'C3_crown_ring': optionC3,
  'C4_crown_gems': optionC4,
};

Future<void> _save(WidgetTester tester, Widget child, Size size, String name) async {
  final key = GlobalKey();
  await tester.binding.setSurfaceSize(size);
  await tester.pumpWidget(Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: MediaQueryData(size: size),
      child: RepaintBoundary(key: key, child: SizedBox.fromSize(size: size, child: child)),
    ),
  ));
  await tester.pump();
  await tester.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

/// How an option looks on a phone: big, cut to a circle, and at launcher sizes.
Widget _row(String label, Widget Function(double) make) {
  Widget tile(double px, {bool circle = false, bool rounded = false}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(circle ? px / 2 : (rounded ? px * 0.22 : 0)),
          child: SizedBox(width: px, height: px, child: make(px)),
        ),
      );
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 18),
    child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
      SizedBox(
        width: 90,
        child: Text(label,
            style: const TextStyle(fontFamily: 'Roboto', color: Colors.white, fontSize: 40)),
      ),
      tile(320, rounded: true),
      tile(320, circle: true),
      tile(144, rounded: true),
      tile(96, circle: true),
      tile(48, rounded: true),
    ]),
  );
}

void main() {
  testWidgets('render icon options', (tester) async {
    await tester.runAsync(_loadFonts);
    for (final entry in _options.entries) {
      await _save(tester, entry.value(1024), const Size(1024, 1024), 'icon_${entry.key}');
    }
    await _save(
      tester,
      ColoredBox(
        color: const Color(0xFF2B2B30),
        child: Padding(
          padding: const EdgeInsets.all(30),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final entry in _options.entries) _row(entry.key.substring(0, 2), entry.value),
            ],
          ),
        ),
      ),
      const Size(1400, 1560),
      'icon_options_sheet',
    );
  });
}
