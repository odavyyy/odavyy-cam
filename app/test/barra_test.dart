import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_cameras/barra_do_dia.dart';
import 'package:minhas_cameras/trechos.dart';

void main() {
  // do mais novo para o mais antigo, com um buraco entre 10:05 e 14:00
  final videos = Trecho.deLista([
    for (final h in ['14-00-00', '10-00-00', '09-57-30']) {'nome': '2026-12-13/$h.mp4', 'bytes': 1},
  ]);

  test('acha o trecho de cada hora', () {
    expect(trechoEm(videos, 14 * 3600 + 90), (0, const Duration(seconds: 90)));
    expect(trechoEm(videos, 10 * 3600), (1, Duration.zero));
    expect(trechoEm(videos, 9 * 3600 + 58 * 60), (2, const Duration(seconds: 30)));
    expect(trechoEm(videos, 12 * 3600), (0, Duration.zero)); // buraco: o próximo gravado
    expect(trechoEm(videos, 1 * 3600), (2, Duration.zero)); // antes de tudo
    expect(trechoEm(videos, 23 * 3600), (0, Duration.zero)); // depois de tudo
  });

  test('voltar 10 segundos num buraco vai para o fim do que veio antes, sem ficar preso', () {
    expect(trechoEm(videos, 14 * 3600 - 5, voltando: true), (1, const Duration(seconds: 290)));
    expect(trechoEm(videos, 10 * 3600 - 5, voltando: true), (2, const Duration(seconds: 145)));
    expect(trechoEm(videos, 3600, voltando: true), (2, Duration.zero));
  });

  test('o trecho cortado por uma queda de sinal tem o tamanho certo', () {
    expect([for (final v in videos) v.duracao], [300, 300, 150]);
    final medido = Trecho.deLista([{'nome': '2026-12-13/10-00-00.mp4', 'bytes': 1, 'segundos': 42, 'movimento': true, 'miniatura': true}]).single;
    expect([medido.duracao, medido.movimento, medido.miniatura], [42, true, true]);
  });

  test('só movimento: pula o parado, sem ficar pulando no mesmo lugar', () {
    const eventos = [Evento(100, 110), Evento(300, 305)];
    expect(pularPara(eventos, 0), 97);
    expect(pularPara(eventos, 95), isNull); // o salto cai num quadro completo um pouco antes
    expect(pularPara(eventos, 112), isNull);
    expect(pularPara(eventos, 114), 297);
    expect(pularPara(eventos, 309), -1);
    expect(eventoDepois(eventos, 98)?.inicio, 300);
    expect(eventoDepois(eventos, 300), isNull);
    expect(eventoAntes(eventos, 298)?.inicio, 100);
    expect(eventoAntes(eventos, 304)?.inicio, 300);
    expect(eventoAntes(eventos, 98), isNull);
  });

  test('duração escrita', () {
    expect([for (final s in [9, 60, 95, 3600, 5400]) duracaoEscrita(s)], ['9 s', '1 min', '1 min 35 s', '1 h', '1 h 30 min']);
  });

  testWidgets('tocar e arrastar escolhem a hora', (t) async {
    final horas = <int>[];
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: Center(child: SizedBox(width: 320, child: BarraDoDia(trechos: videos, eventos: const [Evento(36000, 36010)], selecao: (36000, 36100), onIr: horas.add))))));
    final barra = t.getRect(find.byType(GestureDetector));
    await t.tapAt(barra.center);
    await t.drag(find.byType(GestureDetector), Offset(barra.width / 4, 0));
    expect(horas.first, 12 * 3600);
    expect(horas.last, closeTo(18 * 3600, 600));
    expect(t.takeException(), isNull);
  });
}
