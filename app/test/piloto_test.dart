// O caminho inteiro dos movimentos automáticos, pela rede, contra uma câmera de mentira e com o relógio acelerado.
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_cameras/config.dart';
import 'package:minhas_cameras/piloto.dart';
import 'package:minhas_cameras/ptz.dart';
import 'package:minhas_cameras/rotina.dart';

import 'apoio/camera_motor.dart';

void main() {
  final dia = DateTime(2026, 12, 12, 12), noite = DateTime(2026, 12, 12, 23);
  late CameraMotor camera;
  late ControlePtz ptz;

  setUp(() async {
    camera = CameraMotor();
    await camera.ligar();
    ptz = ControlePtz(Config(host: '127.0.0.1', usuario: 'a', senha: 'b', portaDvrip: camera.porta));
  });
  tearDown(() async {
    await ptz.fechar();
    await camera.desligar();
  });

  /// Um passo a cada 5 segundos, como na tela. [no] roda algo num minuto certo.
  Future<Piloto> rodar(Rotina r, DateTime inicio, int minutos, [Map<int, Future<void> Function()> no = const {}]) async {
    final p = Piloto(ptz, r, inicio);
    for (var s = 0; s <= minutos * 60; s += 5) {
      if (s % 60 == 0) await no[s ~/ 60]?.call();
      await p.passo(inicio.add(Duration(seconds: s)));
    }
    return p;
  }

  test('a ronda passa pelas posições', () async {
    final p = await rodar(Rotina()..ronda = true, noite, 7);
    expect(camera.idas, [1, 2, 1, 2, 1]);
    expect(p.vigia.situacao(noite.add(const Duration(minutes: 7))), 'Ronda em andamento');
  });

  test('mexer na câmera adia a ronda', () async {
    await rodar(Rotina()..ronda = true, noite, 7, {4: () => ptz.preset('GotoPreset', 6)});
    expect(camera.idas, [6]);
  });

  test('voltar tenta de novo quando a câmera estava fora do ar, e manda uma vez só', () async {
    await rodar(Rotina()..voltar = true, dia, 60, {4: camera.desligar, 6: () => camera.ligar(camera.porta)});
    expect(camera.idas, [1]);
  });

  test('voltar tenta de novo quando a câmera recusou, e a tela diz', () async {
    camera.retPreset = 103;
    final p = await rodar(Rotina()..voltar = true, dia, 6);
    expect(p.vigia.situacao(dia.add(const Duration(minutes: 6))), contains('recusou a posição 1'));
    camera.retPreset = 100;
    await p.passo(dia.add(const Duration(minutes: 7)));
    expect(camera.idas, [1]);
  });

  test('a visita não fica presa no outro lugar se a rede cair na volta', () async {
    await rodar(Rotina()..visitar = true, dia, 59, {31: camera.desligar, 33: () => camera.ligar(camera.porta)});
    expect(camera.idas, [2, 1]);
  });

  test('a ronda pula a posição recusada', () async {
    await rodar(Rotina()..ronda = true, noite, 6, {
      5: () async => camera.retPreset = 103,
      6: () async => camera.retPreset = 100,
    });
    expect(camera.idas, [1]);
  });

  test('login recusado não é repetido a toda hora', () async {
    camera.retLogin = 203;
    await rodar(Rotina()..ronda = true, noite, 24);
    expect(camera.logins, 2);
  });

  group('teste da ronda', () {
    const rapido = Duration(milliseconds: 40);
    Piloto piloto(List<int> pontos) => Piloto(ptz, Rotina()..pontos = pontos, dia);

    test('passa uma vez por cada posição, de dia e com a ronda desligada', () async {
      final ditos = <String>[];
      final p = piloto([1, 3, 4]);
      await p.testar(ditos.add, parada: rapido);
      expect(camera.idas, [1, 3, 4]);
      expect(ditos, [
        'Teste da ronda, 1 de 3: Posição 1',
        'Teste da ronda, 2 de 3: Posição 3',
        'Teste da ronda, 3 de 3: Posição 4',
        'Teste terminado: a câmera aceitou todas as posições.',
      ]);
      expect(p.situacao(DateTime.now()), ditos.last);
      expect(p.situacao(DateTime.now().add(const Duration(minutes: 2))), '');
    });

    test('para se alguém mexer', () async {
      final ditos = <String>[];
      final fim = piloto([1, 2, 3]).testar(ditos.add, parada: const Duration(milliseconds: 400));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await ptz.preset('GotoPreset', 6);
      await fim;
      expect(camera.idas, [1, 6]);
      expect(ditos.last, contains('interrompido'));
    });

    test('diz o que a câmera recusou', () async {
      camera.retPreset = 103;
      final ditos = <String>[];
      await piloto([1, 2]).testar(ditos.add, parada: rapido);
      expect(ditos.last, 'Teste terminado. A câmera recusou: Posição 1, Posição 2. Salve de novo.');
    });

    test('para na primeira falha de rede ou de senha', () async {
      camera.retLogin = 203;
      final ditos = <String>[];
      await piloto([1, 2]).testar(ditos.add, parada: rapido);
      expect((camera.logins, ditos.last), (1, 'O teste parou em Posição 1. Usuário ou senha incorretos.'));
    });

    test('sair da tela no meio não manda mais nada', () async {
      final p = piloto([1, 2]);
      final fim = p.testar((_) {}, parada: const Duration(milliseconds: 200));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      p.encerrar();
      await fim;
      expect(camera.idas, [1]);
    });
  });

  test('a tela explica por que nada se mexe', () {
    String diz(Rotina r, DateTime inicio, int s) => Vigia(r, inicio).situacao(inicio.add(Duration(seconds: s)));
    expect(diz(Rotina(), dia, 0), '');
    expect(diz(Rotina()..ronda = true, dia, 0), 'Ronda só a partir das 22 h');
    expect(diz(Rotina()..ronda = true, noite, 61), 'Começa em 4 min, se ninguém mexer');
    expect(diz(Rotina()..ronda = true..pontos = [], noite, 0), 'Ronda sem posições escolhidas');
    expect(diz(Rotina()..voltar = true..ronda = true, dia, 0), 'Começa em 5 min, se ninguém mexer · Ronda só a partir das 22 h');
  });
}
