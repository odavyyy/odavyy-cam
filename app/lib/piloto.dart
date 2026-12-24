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
  bool _mandando = false;

  /// Qualquer comando da pessoa zera a espera.
  Future<void> passo(DateTime agora) async {
    if (_mandando) return;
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
