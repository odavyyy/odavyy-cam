import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_cameras/fala.dart';
import 'package:minhas_cameras/rotina.dart';

void main() {
  final inicio = DateTime(2026, 12, 12, 12);
  DateTime t(int minutos) => inicio.add(Duration(minutes: minutos));

  test('desligada não mexe', () {
    expect(Vigia(Rotina(), inicio).decidir(t(600)), isNull);
  });

  test('volta depois da espera e respeita quem está usando', () {
    final v = Vigia(Rotina()..voltar = true, inicio);
    expect(v.decidir(t(4)), isNull);
    expect(v.decidir(t(5)), 1);
    expect(v.decidir(t(6)), isNull);
    expect(v.decidir(t(15)), isNull);
    v.usou(t(7));
    expect(v.decidir(t(11)), isNull);
    expect(v.decidir(t(12)), 1);
  });

  test('visita os fundos a cada meia hora e volta', () {
    final v = Vigia(Rotina()..visitar = true, inicio);
    expect(v.decidir(t(29)), isNull);
    expect(v.decidir(t(30)), 2);
    expect(v.decidir(t(31)), isNull);
    expect(v.decidir(t(32)), 1);
    expect(v.decidir(t(33)), isNull);
    expect(v.decidir(t(60)), 2);
  });

  test('a ronda só vale no horário e passa por uma de cada vez', () {
    final r = Rotina()
      ..ronda = true
      ..pontos = [1, 2, 3];
    expect(Vigia(r, inicio).decidir(t(10)), isNull);
    final noite = DateTime(2026, 12, 12, 23);
    final v = Vigia(r, noite);
    DateTime n(int s) => noite.add(Duration(seconds: 300 + s));
    expect([v.decidir(n(0)), v.decidir(n(10)), v.decidir(n(30)), v.decidir(n(60)), v.decidir(n(90))], [1, null, 2, 3, 1]);
  });

  test('a rotina sobrevive a salvar e carregar', () {
    final r = Rotina()
      ..ronda = true
      ..pontos = [2, 4]
      ..casa = 3;
    expect(Rotina.de(r.toJson()).toJson(), r.toJson());
  });

  test('áudio em A-law', () {
    expect([alaw(0), alaw(32767), alaw(-32768), alaw(-1)], [0xD5, 0xAA, 0x2A, 0x55]);
  });
}
