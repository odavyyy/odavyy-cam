import 'package:flutter/material.dart';

import 'config.dart';
import 'tema.dart';

/// Ajustes dos movimentos automáticos.
class TelaRotina extends StatefulWidget {
  const TelaRotina({super.key, required this.config});
  final Config config;

  @override
  State<TelaRotina> createState() => _TelaRotinaState();
}

class _TelaRotinaState extends State<TelaRotina> {
  Config get _cfg => widget.config;

  void _mudar(VoidCallback f) {
    setState(f);
    _cfg.salvar();
  }

  String _nome(int n) => _cfg.nomesPosicoes[n] ?? 'Posição $n';

  Widget _escolha(String titulo, int atual, Iterable<int> opcoes, String Function(int) texto, void Function(int) ao) => ListTile(
        title: Text(titulo),
        trailing: DropdownButton<int>(
          value: atual,
          underline: const SizedBox(),
          items: [for (final o in {...opcoes, atual}) DropdownMenuItem(value: o, child: Text(texto(o)))],
          onChanged: (v) => _mudar(() => ao(v!)),
        ),
      );

  Widget _posicao(String titulo, int atual, void Function(int) ao) =>
      _escolha(titulo, atual, const [1, 2, 3, 4, 5, 6], _nome, ao);

  @override
  Widget build(BuildContext context) {
    final r = _cfg.rotina;
    final horas = List.generate(24, (h) => h);
    return Scaffold(
      appBar: AppBar(title: const Text('Movimentos automáticos')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Funciona enquanto o app estiver aberto neste aparelho. Antes, salve as posições na tela ao vivo. '
                'Ligue em um aparelho só. Este aparelho não sabe quando alguém está olhando por outro, '
                'então a câmera pode sair do lugar mesmo assim.',
                style: TextStyle(color: Cores.texto2),
              ),
            ),
            // vale para os três, a ronda também
            _escolha('Esperar sem ninguém mexer', r.espera, const [1, 2, 5, 10, 30], (m) => '$m min', (v) => r.espera = v),
            const Divider(),
            SwitchListTile(
              title: const Text('Voltar para um lugar'),
              subtitle: const Text('Quando ninguém estiver mexendo'),
              value: r.voltar,
              onChanged: (v) => _mudar(() => r.voltar = v),
            ),
            _posicao('Lugar principal', r.casa, (v) => r.casa = v),
            const Divider(),
            SwitchListTile(
              title: const Text('Olhar outro lugar de tempos em tempos'),
              subtitle: const Text('Vai, fica um pouco e volta para o principal'),
              value: r.visitar,
              onChanged: (v) => _mudar(() => r.visitar = v),
            ),
            _posicao('Lugar para olhar', r.fundos, (v) => r.fundos = v),
            _escolha('A cada', r.cada, const [15, 30, 60, 120], (m) => m < 60 ? '$m min' : '${m ~/ 60} h', (v) => r.cada = v),
            _escolha('Ficar lá', r.fica, const [1, 2, 5, 10], (m) => '$m min', (v) => r.fica = v),
            const Divider(),
            SwitchListTile(
              title: const Text('Ronda'),
              subtitle: Text('Passa por cada posição escolhida, uma depois da outra, '
                  '${r.das == r.ate ? 'o dia todo' : 'só das ${r.das} h às ${r.ate} h'}'),
              value: r.ronda,
              onChanged: (v) => _mudar(() => r.ronda = v),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (var n = 1; n <= 6; n++)
                  FilterChip(
                    label: Text(_nome(n)),
                    selected: r.pontos.contains(n),
                    onSelected: (v) => _mudar(() => v ? (r.pontos = [...r.pontos, n]..sort()) : r.pontos.remove(n)),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: OutlinedButton.icon(
                onPressed: r.pontos.isEmpty ? null : () => Navigator.pop(context, true),
                icon: const Icon(Icons.play_arrow),
                label: const Text('Testar a ronda agora'),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Passa uma vez por cada posição escolhida, 10 segundos em cada, a qualquer hora. '
                'Se você mexer na câmera, o teste para.',
                style: TextStyle(fontSize: 12, color: Cores.texto2),
              ),
            ),
            _escolha('Começa às', r.das, horas, (h) => '$h h', (v) => r.das = v),
            _escolha('Termina às', r.ate, horas, (h) => '$h h', (v) => r.ate = v),
            _escolha('Tempo em cada posição', r.parada, const [15, 30, 60, 120], (s) => s < 60 ? '$s s' : '${s ~/ 60} min',
                (v) => r.parada = v),
          ]),
        ),
      ),
    );
  }
}
