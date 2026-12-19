import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_cameras/config.dart';
import 'package:minhas_cameras/onde_gravar.dart';
import 'package:minhas_cameras/servidor.dart';

Future<HttpServer> _gravador(String codigo) async {
  final s = await HttpServer.bind('127.0.0.1', 0);
  s.listen((p) {
    final certo = p.headers.value('X-Codigo') == codigo;
    p.response.statusCode = p.uri.path == '/ola' || certo ? 200 : 401;
    p.response.write(jsonEncode(p.uri.path == '/ola' ? {'app': 'odavyy-gravador'} : {'versao': 2}));
    p.response.close();
  });
  return s;
}

void main() {
  test('nomes dos discos', () {
    expect(nomeDoDisco('/data/data/com.termux/files/home'), 'Memória do celular servidor');
    expect(nomeDoDisco('/storage/1A2B-3C4D'), 'Cartão de memória (1A2B-3C4D)');
    expect(nomeDoDisco(r'D:\'), 'Disco D:');
  });

  test('acha o servidor no IP novo, só com o código certo', () async {
    final s = await _gravador('certo');
    addTearDown(() => s.close(force: true));
    final cfg = Config(servidorHost: '192.168.1.12:${s.port}', servidorCodigo: 'certo');
    var salvou = false;
    expect(await reencontrarServidor(cfg, redes: {'127.0.0'}, salvar: () async => salvou = true), isTrue);
    expect(cfg.servidorHost, startsWith('127.0.0.'));
    expect(salvou, isTrue);
    final outro = Config(servidorHost: '192.168.1.12:${s.port}', servidorCodigo: 'errado');
    expect(await reencontrarServidor(outro, redes: {'127.0.0'}, salvar: () async {}), isFalse);
    expect(outro.servidorHost, '192.168.1.12:${s.port}');
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('endereço do Tailscale não é trocado', () async {
    expect(await reencontrarServidor(Config(servidorHost: '100.94.1.2:8780', servidorCodigo: 'x')), isFalse);
  });
}
