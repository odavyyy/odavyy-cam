import 'package:flutter/material.dart';

import 'tema.dart';

/// Quatro cantos de visor. É a assinatura do app: marca a logo e a câmera em destaque.
class Cantos extends CustomPainter {
  const Cantos({this.tamanho = 14, this.espessura = 2, this.recuo = 8, this.cor = Cores.ambar});
  final double tamanho, espessura, recuo;
  final Color cor;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = cor
      ..style = PaintingStyle.stroke
      ..strokeWidth = espessura;
    final r = Rect.fromLTWH(recuo, recuo, size.width - 2 * recuo, size.height - 2 * recuo);
    for (final (canto, dx, dy) in [
      (r.topLeft, 1.0, 1.0),
      (r.topRight, -1.0, 1.0),
      (r.bottomLeft, 1.0, -1.0),
      (r.bottomRight, -1.0, -1.0),
    ]) {
      canvas.drawPath(
          Path()
            ..moveTo(canto.dx, canto.dy + tamanho * dy)
            ..lineTo(canto.dx, canto.dy)
            ..lineTo(canto.dx + tamanho * dx, canto.dy),
          p);
    }
  }

  @override
  bool shouldRepaint(Cantos o) => o.cor != cor || o.tamanho != tamanho;
}

class _Lente extends CustomPainter {
  const _Lente();

  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero);
    canvas.drawCircle(c, s.width * .09, Paint()..color = Cores.ambar);
    canvas.drawCircle(
        c,
        s.width * .19,
        Paint()
          ..color = Cores.ambar
          ..style = PaintingStyle.stroke
          ..strokeWidth = s.width * .06);
  }

  @override
  bool shouldRepaint(_Lente o) => false;
}

class Marca extends StatelessWidget {
  const Marca({super.key, this.tamanho = 28, this.comNome = true});
  final double tamanho;
  final bool comNome;

  @override
  Widget build(BuildContext context) {
    final sinal = CustomPaint(
      size: Size.square(tamanho),
      painter: const _Lente(),
      foregroundPainter: Cantos(tamanho: tamanho * .24, espessura: tamanho * .08, recuo: tamanho * .06),
    );
    if (!comNome) return sinal;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      sinal,
      const SizedBox(width: 10),
      Text.rich(
        const TextSpan(children: [
          TextSpan(text: 'oDavyy '),
          TextSpan(text: 'Cam', style: TextStyle(color: Cores.ambar)),
        ]),
        style: TextStyle(fontSize: tamanho * .68, fontWeight: FontWeight.w600, color: Cores.texto),
      ),
    ]);
  }
}
