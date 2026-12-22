import 'package:flutter/material.dart';

import 'tema.dart';
import 'trechos.dart';

/// O dia inteiro numa linha, de 0h a 24h: o que foi gravado fica aceso, e os movimentos, em destaque.
/// Tocar ou arrastar escolhe a hora.
class BarraDoDia extends StatefulWidget {
  const BarraDoDia({super.key, required this.trechos, required this.onIr, this.agora, this.eventos, this.selecao});
  final List<Trecho> trechos;
  final ValueChanged<int>? onIr;

  /// Onde o vídeo está, em segundos do dia.
  final int? agora;

  /// Nulo se o servidor não procura movimento.
  final List<Evento>? eventos;

  /// O pedaço escolhido para salvar, em segundos do dia.
  final (int, int)? selecao;

  @override
  State<BarraDoDia> createState() => _BarraDoDiaState();
}

class _BarraDoDiaState extends State<BarraDoDia> {
  int? _arrasto;

  @override
  Widget build(BuildContext context) {
    final s = _arrasto ?? widget.agora;
    final vazio = s != null && !widget.trechos.any((t) => s >= t.inicio && s < t.fim);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: LayoutBuilder(builder: (context, c) {
        int em(double x) => (x / c.maxWidth * segundosDoDia).clamp(0, segundosDoDia - 1).toInt();
        void mover(double x) => setState(() => _arrasto = em(x));
        void soltar() {
          final alvo = _arrasto;
          setState(() => _arrasto = null);
          if (alvo != null) widget.onIr?.call(alvo);
        }

        final hora = s == null ? '' : relogio(s, segundos: _arrasto == null);
        return Semantics(
          slider: true,
          label: 'Barra do dia',
          value: hora,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => widget.onIr?.call(em(d.localPosition.dx)),
            onHorizontalDragStart: (d) => mover(d.localPosition.dx),
            onHorizontalDragUpdate: (d) => mover(d.localPosition.dx),
            onHorizontalDragEnd: (_) => soltar(),
            onHorizontalDragCancel: () => setState(() => _arrasto = null),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(s == null ? 'Arraste até a hora' : '$hora${vazio ? ' · sem gravação' : ''}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: _arrasto != null ? Cores.ambar : Cores.texto2,
                      fontSize: 13,
                      fontFeatures: const [FontFeature.tabularFigures()])),
              const SizedBox(height: 4),
              CustomPaint(size: const Size.fromHeight(28), painter: _PinturaDoDia(widget.trechos, widget.eventos, widget.selecao, s)),
              const SizedBox(height: 2),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                for (final h in const ['0h', '6h', '12h', '18h', '24h']) Text(h, style: const TextStyle(color: Cores.apagado, fontSize: 11)),
              ]),
            ]),
          ),
        );
      }),
    );
  }
}

class _PinturaDoDia extends CustomPainter {
  _PinturaDoDia(this.trechos, this.eventos, this.selecao, this.cursor);
  final List<Trecho> trechos;
  final List<Evento>? eventos;
  final (int, int)? selecao;
  final int? cursor;

  @override
  void paint(Canvas canvas, Size size) {
    double x(int s) => s / segundosDoDia * size.width;
    final fundo = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(6));
    canvas
      ..drawRRect(fundo, Paint()..color = Cores.elevado)
      ..save()
      ..clipRRect(fundo);
    // com movimentos para mostrar, o âmbar fica para eles e o gravado vira cinza
    final gravado = Paint()..color = eventos == null ? Cores.ambar.withValues(alpha: 0.6) : const Color(0xFF44484E);
    for (final t in trechos) {
      // um pouco mais largo para os trechos vizinhos não deixarem frestas
      canvas.drawRect(Rect.fromLTRB(x(t.inicio), 0, x(t.fim) + 0.5, size.height), gravado);
    }
    final movimento = Paint()..color = Cores.ambar;
    for (final e in eventos ?? const <Evento>[]) {
      final de = x(e.inicio), ate = x(e.fim + 1);
      canvas.drawRect(Rect.fromLTRB(de, 5, ate - de < 1.5 ? de + 1.5 : ate, size.height - 5), movimento);
    }
    canvas.restore();
    if (selecao case (final de, final ate)) {
      final largura = x(ate) - x(de);
      canvas.drawRect(Rect.fromLTWH(x(de), -2, largura < 3 ? 3 : largura, size.height + 4), Paint()..color = Colors.white.withValues(alpha: 0.45));
    }
    if (cursor != null) {
      canvas.drawRect(Rect.fromLTWH((x(cursor!) - 1).clamp(0, size.width - 2), -2, 2, size.height + 4), Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(_PinturaDoDia o) =>
      o.cursor != cursor || o.selecao != selecao || !identical(o.trechos, trechos) || !identical(o.eventos, eventos);
}
