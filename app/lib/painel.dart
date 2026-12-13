import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ptz.dart';
import 'tema.dart';

/// Controle circular: cada lado move enquanto está pressionado.
class Direcional extends StatefulWidget {
  const Direcional({super.key, required this.aoMover, this.diametro = 200});
  final void Function(String direcao, bool comecar) aoMover;
  final double diametro;

  @override
  State<Direcional> createState() => _DirecionalState();
}

class _DirecionalState extends State<Direcional> {
  String? _ativo;

  void _pressionar(String direcao, bool sim) {
    setState(() => _ativo = sim ? direcao : null);
    if (sim) HapticFeedback.selectionClick();
    widget.aoMover(direcao, sim);
  }

  Widget _lado(Alignment onde, IconData icone, String direcao, String dica) {
    final lado = widget.diametro / 3;
    return Align(
      alignment: onde,
      child: Tooltip(
        message: dica,
        child: Semantics(
          button: true,
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (_) => _pressionar(direcao, true),
            onPointerUp: (_) => _pressionar(direcao, false),
            onPointerCancel: (_) => _pressionar(direcao, false),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              // o lado pressionado acende inteiro: dá para ver mesmo com o dedo em cima
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                curve: Curves.easeOutCubic,
                width: lado,
                height: lado,
                decoration: BoxDecoration(
                    shape: BoxShape.circle, color: _ativo == direcao ? Cores.ambar : Cores.ambar.withValues(alpha: 0)),
                child: Icon(icone, size: 32, color: _ativo == direcao ? Cores.noAmbar : Cores.texto),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.diametro;
    return Container(
      width: d,
      height: d,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(shape: BoxShape.circle, color: Cores.elevado, border: Border.all(color: Cores.linha)),
      child: Stack(children: [
        _lado(Alignment.topCenter, Icons.keyboard_arrow_up, 'DirectionUp', 'Cima'),
        _lado(Alignment.centerLeft, Icons.keyboard_arrow_left, 'DirectionLeft', 'Esquerda'),
        _lado(Alignment.centerRight, Icons.keyboard_arrow_right, 'DirectionRight', 'Direita'),
        _lado(Alignment.bottomCenter, Icons.keyboard_arrow_down, 'DirectionDown', 'Baixo'),
        Center(
          child: Container(
            width: d / 4,
            height: d / 4,
            decoration: const BoxDecoration(shape: BoxShape.circle, color: Cores.painel),
          ),
        ),
      ]),
    );
  }
}

class PainelPtz extends StatefulWidget {
  const PainelPtz({super.key, required this.ptz, required this.aoMover, required this.posicoes});
  final ControlePtz? ptz;
  final void Function(String direcao, bool comecar) aoMover;
  final Widget posicoes;

  @override
  State<PainelPtz> createState() => _PainelPtzState();
}

class _PainelPtzState extends State<PainelPtz> {
  int _passo = 5;
  @override
  Widget build(BuildContext context) {
    widget.ptz?.passo = _passo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // em tela baixa (celular deitado) o controle encolhe para caber inteiro
        Center(child: Direcional(aoMover: widget.aoMover, diametro: MediaQuery.sizeOf(context).height < 500 ? 156 : 200)),
        const SizedBox(height: 16),
        Row(children: [
          const Text('Velocidade', style: TextStyle(color: Cores.texto2)),
          Expanded(
            child: Slider(
              value: _passo.toDouble(),
              min: 1,
              max: 8,
              divisions: 7,
              label: '$_passo',
              onChanged: (v) => setState(() => _passo = v.round()),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        widget.posicoes,
      ],
    );
  }
}
