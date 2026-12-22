import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_cameras/config.dart';

void main() {
  late Directory pasta;
  late File arquivo;
  setUp(() {
    pasta = Directory.systemTemp.createTempSync('config_test');
    arquivo = File('${pasta.path}/camera.json');
  });
  tearDown(() => pasta.deleteSync(recursive: true));

  test('salva e lê de volta tudo igual', () async {
    final c = Config(host: '10.0.0.2', usuario: 'u', senha: 's&#ç', hd: true, nomesPosicoes: {2: 'Portão'}, lentes: Lente.padraoTripla())
      ..rotina.voltar = true
      ..noiteAntes = 3;
    await c.salvar(arquivo: arquivo);
    final lido = await Config.carregar(arquivo: arquivo);
    expect(lido.toJson(), c.toJson());
    expect(pasta.listSync(), hasLength(1)); // não sobra arquivo temporário
  });

  test('salvar várias vezes ao mesmo tempo deixa o último inteiro', () async {
    final c = Config();
    await Future.wait([for (var i = 0; i < 20; i++) (c..host = '10.0.0.$i').salvar(arquivo: arquivo)]);
    expect((jsonDecode(arquivo.readAsStringSync()) as Map)['host'], '10.0.0.19');
  });

  test('arquivo estragado abre o app do zero e fica guardado de lado', () async {
    for (final ruim in ['', '{"host": "10.0', '[]', '\u0000\u0000']) {
      arquivo.writeAsStringSync(ruim);
      expect((await Config.carregar(arquivo: arquivo)).completa, isFalse);
      expect(File('${arquivo.path}.ruim').readAsStringSync(), ruim);
    }
  });

  test('um campo de tipo errado não derruba os outros', () {
    final c = Config.deJson({
      'host': '10.0.0.2', 'user': 'u', 'password': 123, 'rtsp_port': '554', 'lentes': [{'nome': 5, 'movel': true}, 'x'],
      'posicoes': {'1': 'Esquina', 'x': 'y', '2': 7}, 'rotina': {'voltar': true, 'espera': 'cinco', 'das': 99, 'pontos': 'x'},
      'luz_antes': 4,
    });
    expect([c.host, c.senha, c.portaRtsp, c.lentes.length, c.lentes.first.movel], ['10.0.0.2', '', 554, 1, true]);
    expect(c.nomesPosicoes, {1: 'Esquina'});
    expect([c.rotina.voltar, c.rotina.espera, c.rotina.das, c.rotina.pontos], [true, 5, 22, isEmpty]);
    expect(c.luzAntes, isNull);
  });

  test('o arquivo da primeira versão continua sendo o aparelho de três lentes espelhado', () {
    final c = Config.deJson({'host': 'h', 'user': 'u', 'password': 'p'});
    expect([c.lentes.length, c.inverterLados], [3, true]);
  });
}
