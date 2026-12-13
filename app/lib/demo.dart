import 'package:flutter/material.dart';

/// Modo de demonstração (--dart-define=DEMO=true): cenas desenhadas no lugar do vídeo,
/// para tirar prints sem mostrar a casa de ninguém. Não conecta em câmera nenhuma.
const modoDemo = bool.fromEnvironment('DEMO');

/// Foto de domínio público em demo/N.jpg (se declarada no pubspec) ou a cena desenhada.
Widget fotoDemo(int canal) => Image.asset('demo/$canal.jpg',
    fit: BoxFit.contain, errorBuilder: (_, _, _) => CustomPaint(painter: CenaDemo(canal), size: Size.infinite));

class CenaDemo extends CustomPainter {
  const CenaDemo(this.canal);
  final int canal;

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    void ret(double x, double y, double lw, double lh, Color c) =>
        canvas.drawRect(Rect.fromLTWH(x * w, y * h, lw * w, lh * h), Paint()..color = c);
    void poligono(List<double> p, Color c) {
      final caminho = Path()..moveTo(p[0] * w, p[1] * h);
      for (var i = 2; i < p.length; i += 2) {
        caminho.lineTo(p[i] * w, p[i + 1] * h);
      }
      canvas.drawPath(caminho..close(), Paint()..color = c);
    }

    ret(0, 0, 1, 1, const Color(0xFF1B2233)); // céu
    canvas.drawCircle(Offset(w * .82, h * .16), h * .06, Paint()..color = const Color(0xFFD9DCE3));
    switch (canal % 3) {
      case 0: // rua
        ret(0, .45, 1, .55, const Color(0xFF33363D));
        poligono([.42, .45, .58, .45, .95, 1, .05, 1], const Color(0xFF454953));
        ret(.02, .28, .2, .3, const Color(0xFF2A4A57));
        ret(.24, .34, .14, .2, const Color(0xFF5A4636));
        ret(.68, .30, .26, .28, const Color(0xFF4A3B4E));
        for (final x in [.07, .29, .76]) {
          ret(x, .40, .045, .07, const Color(0xFFE8C27A));
        }
        for (var i = 0; i < 4; i++) {
          ret(.49, .52 + i * .13, .02, .07, const Color(0xFF9A9EA8));
        }
      case 1: // portão
        ret(0, .25, 1, .55, const Color(0xFF3B3F47));
        ret(0, .8, 1, .2, const Color(0xFF2C2F35));
        for (var i = 0; i < 14; i++) {
          ret(.22 + i * .04, .34, .018, .46, const Color(0xFF17191D));
        }
        ret(.2, .34, .58, .03, const Color(0xFF17191D));
        ret(.84, .36, .05, .06, const Color(0xFFE8C27A));
      default: // quintal
        ret(0, .3, 1, .4, const Color(0xFF5B3A30));
        for (var linha = 0; linha < 6; linha++) {
          ret(0, .3 + linha * .066, 1, .006, const Color(0xFF3D2620));
        }
        ret(0, .7, 1, .3, const Color(0xFF2F3A2E));
        canvas.drawCircle(Offset(w * .2, h * .66), h * .14, Paint()..color = const Color(0xFF23412C));
        canvas.drawCircle(Offset(w * .29, h * .7), h * .1, Paint()..color = const Color(0xFF2B5036));
    }
  }

  @override
  bool shouldRepaint(CenaDemo o) => o.canal != canal;
}
