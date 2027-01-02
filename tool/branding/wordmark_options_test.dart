// Renders "Tivoo" wordmark options with clearly separated letters (gold "Tiv", violet
// "oo", crown on the T, sparkle), on the icon background, at icon and phone sizes.
//
//   flutter test tool/branding/wordmark_options_test.dart \
//     --dart-define=OUT=/some/folder --dart-define=FONTS=/folder/with/ttf/files
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tivoo/core/theme/luxe_theme.dart';

const _out = String.fromEnvironment('OUT', defaultValue: 'build/branding');
const _fonts = String.fromEnvironment('FONTS', defaultValue: 'assets/fonts');

Future<void> _font(String family, String path) async {
  final f = File(path);
  if (!f.existsSync()) return;
  final loader = FontLoader(family)..addFont(Future.value(ByteData.view(f.readAsBytesSync().buffer)));
  await loader.load();
}

Future<void> _loadFonts() async {
  final sdk = Platform.environment['FLUTTER_ROOT'] ?? '${Platform.environment['HOME']}/development/flutter';
  await _font('MaterialIcons', '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  await _font('Roboto', '$sdk/bin/cache/artifacts/material_fonts/Roboto-Bold.ttf');
  await _font('Pacifico', 'assets/fonts/Pacifico-Regular.ttf');
  await _font('KaushanScript', 'assets/fonts/KaushanScript-Regular.ttf');
  await _font('Fredoka', '$_fonts/Fredoka.ttf');
  await _font('LilitaOne', '$_fonts/LilitaOne-Regular.ttf.ttf');
  await _font('Baloo2', '$_fonts/Baloo2.ttf');
  await _font('Sniglet', '$_fonts/Sniglet-ExtraBold.ttf.ttf');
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

class WordStyle {
  final String family;
  final double sizeFactor; // font size relative to the icon
  final double spacing; // extra space between letters, relative to font size
  final double weight;
  final double crownX; // crown position over the T, relative to font size
  final double crownY;
  const WordStyle(this.family,
      {this.sizeFactor = 0.25, this.spacing = 0.04, this.weight = 700, this.crownX = 0.02, this.crownY = -0.3});
}

/// "Tivoo" with the logo's outline, glow and gradient fill; every letter separate.
class Wordmark extends StatelessWidget {
  final WordStyle style;
  final double size;
  const Wordmark(this.style, {super.key, required this.size});

  @override
  Widget build(BuildContext context) {
    final base = TextStyle(
      fontFamily: style.family,
      fontSize: size,
      height: 1.2,
      letterSpacing: size * style.spacing,
      fontVariations: [ui.FontVariation('wght', style.weight)],
    );
    Widget part(String text, Gradient fill, Color glow) => Stack(children: [
          Text(text,
              style: base.copyWith(
                foreground: Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = size * 0.12
                  ..strokeJoin = StrokeJoin.round
                  ..color = const Color(0xFF1A0B3D),
                shadows: [
                  Shadow(color: glow, blurRadius: size * 0.45),
                  Shadow(color: const Color(0xCC000000), blurRadius: 4, offset: Offset(0, size * 0.06)),
                ],
              )),
          ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: fill.createShader,
            child: Text(text, style: base.copyWith(color: Colors.white)),
          ),
        ]);
    return Stack(clipBehavior: Clip.none, children: [
      Row(mainAxisSize: MainAxisSize.min, children: [
        part('Tiv', _goldFill, const Color(0x99FFC928)),
        part('oo', _violetFill, const Color(0x99B04DFF)),
      ]),
      Positioned(
        left: size * style.crownX,
        top: size * style.crownY,
        child: Transform.rotate(angle: -0.3, child: LuxeCrown(size: size * 0.5)),
      ),
      Positioned(
        right: -size * 0.1,
        top: size * 0.08,
        child: Icon(Icons.auto_awesome_rounded, color: LuxeColors.goldLight, size: size * 0.3),
      ),
    ]);
  }
}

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

final _styles = <String, WordStyle>{
  'W1 Pacifico, spaced': const WordStyle('Pacifico', spacing: 0.1, sizeFactor: 0.22, weight: 400),
  'W2 Kaushan Script': const WordStyle('KaushanScript', spacing: 0.06, sizeFactor: 0.25, weight: 400, crownY: -0.32),
  'W3 Fredoka Bold': const WordStyle('Fredoka', spacing: 0.02, sizeFactor: 0.26, weight: 700, crownX: -0.04, crownY: -0.34),
  'W4 Lilita One': const WordStyle('LilitaOne', spacing: 0.03, sizeFactor: 0.26, weight: 400, crownX: -0.04, crownY: -0.32),
  'W5 Baloo 2 ExtraBold': const WordStyle('Baloo2', spacing: 0.02, sizeFactor: 0.26, weight: 800, crownX: -0.04, crownY: -0.22),
};

Widget icon(WordStyle st, double px) =>
    IconBackground(child: Padding(padding: EdgeInsets.only(top: px * 0.05), child: Wordmark(st, size: px * st.sizeFactor)));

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

Widget _row(String label, WordStyle st) {
  Widget tile(double px, {bool circle = false}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(circle ? px / 2 : px * 0.22),
          child: SizedBox(width: px, height: px, child: icon(st, px)),
        ),
      );
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Row(children: [
      SizedBox(
        width: 300,
        child: Text(label, style: const TextStyle(fontFamily: 'Roboto', color: Colors.white, fontSize: 30)),
      ),
      tile(300),
      tile(144),
      tile(96, circle: true),
      tile(48),
    ]),
  );
}

void main() {
  testWidgets('render wordmark options', (tester) async {
    await tester.runAsync(_loadFonts);
    for (final e in _styles.entries) {
      await _save(tester, icon(e.value, 1024), const Size(1024, 1024), 'wordmark_${e.key.substring(0, 2)}');
    }
    await _save(
      tester,
      ColoredBox(
        color: const Color(0xFF2B2B30),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final e in _styles.entries) _row(e.key, e.value),
          ]),
        ),
      ),
      const Size(1060, 1700),
      'wordmark_options_sheet',
    );
  });
}
