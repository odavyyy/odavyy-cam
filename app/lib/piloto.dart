import 'dvrip.dart';
import 'ptz.dart';
import 'rotina.dart';

/// Leva as decisões do [Vigia] até a câmera. Chame [passo] a cada poucos segundos.
class Piloto {
  Piloto(this.ptz, Rotina rotina, DateTime agora)
      : vigia = Vigia(rotina, agora),
        _movimentos = ptz.movimentos;

  final ControlePtz ptz;
  final Vigia vigia;
  int _movimentos;
  bool _mandando = false, _testando = false, _encerrado = false;

  /// Resultado do teste, que fica um pouco na tela.
  String? _recado;
  DateTime? _ateQuando;

  /// Quem troca de piloto chama antes: um teste no meio não pode reabrir a conexão.
  void encerrar() => _encerrado = true;

  String situacao(DateTime agora) =>
      _recado != null && (_testando || agora.isBefore(_ateQuando!)) ? _recado! : vigia.situacao(agora);

  /// Passa uma vez por cada posição da ronda, sem olhar horário nem espera. Se alguém mexer, para.
  Future<void> testar(void Function(String texto) diz, {Duration parada = const Duration(seconds: 10)}) async {
    final pontos = [...vigia.rotina.pontos];
    if (_testando || _encerrado || pontos.isEmpty) return;
    _testando = true;
    void contar(String texto) {
      _recado = texto;
      diz(texto);
    }

    String nome(int n) => ptz.cfg.nomesPosicoes[n] ?? 'Posição $n';
    final recusadas = <String>[];
    var fim = '';
    for (final (i, n) in pontos.indexed) {
      contar('Teste da ronda, ${i + 1} de ${pontos.length}: ${nome(n)}');
      final envio = ptz.preset('GotoPreset', n);
      _movimentos = ptz.movimentos;
      try {
        if (await envio) {
          await Future<void>.delayed(parada);
        } else {
          recusadas.add(nome(n));
        }
      } on Object catch (e) {
        fim = 'O teste parou em ${nome(n)}. ${e is DvripErro ? e.mensagem : 'A câmera não respondeu.'}';
      }
      if (_encerrado) return;
      if (fim.isEmpty && ptz.movimentos != _movimentos) fim = 'Teste interrompido: alguém mexeu na câmera.';
      if (fim.isNotEmpty) break;
    }
    if (fim.isEmpty) {
      fim = recusadas.isEmpty
          ? 'Teste terminado: a câmera aceitou todas as posições.'
          : 'Teste terminado. A câmera recusou: ${recusadas.join(', ')}. Salve de novo.';
    }
    final agora = DateTime.now();
    _ateQuando = agora.add(const Duration(minutes: 1));
    _movimentos = ptz.movimentos;
    vigia.usou(agora);
    contar(fim);
    _testando = false;
  }

  /// Qualquer comando da pessoa zera a espera.
  Future<void> passo(DateTime agora) async {
    if (_mandando || _testando) return;
    if (ptz.movimentos != _movimentos) {
      _movimentos = ptz.movimentos;
      vigia.usou(agora);
      return;
    }
    final posicao = vigia.decidir(agora);
    if (posicao == null) return;
    _mandando = true;
    final envio = ptz.preset('GotoPreset', posicao);
    _movimentos = ptz.movimentos;
    try {
      if (await envio) {
        vigia.chegou();
      } else {
        vigia.falhou(agora, 'A câmera recusou a posição $posicao. Ela está salva?');
      }
    } on DvripErro catch (e) {
      // insistir num login recusado faz a câmera bloquear o aparelho
      vigia.falhou(agora, e.mensagem, espera: e.login ? const Duration(minutes: 10) : Vigia.novaTentativa);
    } on Object {
      vigia.falhou(agora, 'A câmera não respondeu.');
    } finally {
      _mandando = false;
    }
  }
}
