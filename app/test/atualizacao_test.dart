import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_cameras/atualizacao.dart';

void main() {
  test('compara versões por número', () {
    expect(maisNova('1.0.1', '1.0.0'), isTrue);
    expect(maisNova('1.10.0', '1.9.9'), isTrue);
    expect(maisNova('1.0.0', '1.0.0'), isFalse);
    expect(maisNova('0.9.0', '1.0.0'), isFalse);
  });

  test('versão do código é a do pubspec', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('version: $versaoApp+'));
  });

  final instalador = Platform.environment['SETUP_TESTE'];
  test('o roteiro roda o instalador em silêncio e reabre', () async {
    final raiz = await Directory.systemTemp.createTemp('odavyycam setup ');
    final app = Directory('${raiz.path}\\pasta com espaço')..createSync();
    final sinal = File('${raiz.path}\\reabriu.txt');
    final reabrir = File('${raiz.path}\\abrir.cmd')..writeAsStringSync('@echo off\r\ntype nul > "${sinal.path}"\r\n');
    final falso = await Process.start('cmd', ['/c', 'ping -n 2 127.0.0.1 >nul']);
    final r = await Process.run('powershell', [
      '-NoProfile',
      '-Command',
      roteiroWindows(pacote: File(instalador!), pastaApp: app.path, exe: reabrir.path, processo: falso.pid),
    ]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    await Future<void>.delayed(const Duration(seconds: 3));
    expect(File('${app.path}\\odavyy_cam.exe').existsSync(), isTrue);
    expect(sinal.existsSync(), isTrue);
    await Process.run('${app.path}\\Desinstalar.exe', ['/S']);
    await Future<void>.delayed(const Duration(seconds: 6));
    expect(File('${app.path}\\odavyy_cam.exe').existsSync(), isFalse);
  }, skip: instalador == null ? 'sem instalador' : false, timeout: const Timeout(Duration(minutes: 3)));

  test('baixa, recusa arquivo adulterado e troca a pasta no Windows', () async {
    final raiz = await Directory.systemTemp.createTemp('odavyycam teste ');
    final pacote = Directory('${raiz.path}\\pacote\\oDavyyCam')..createSync(recursive: true);
    File('${pacote.path}\\novo.txt').writeAsStringSync('versao nova');
    final zip = '${raiz.path}\\oDavyyCam-Windows.zip';
    await Process.run('powershell', ['-NoProfile', '-Command', "Compress-Archive -LiteralPath '${pacote.path}' -DestinationPath '$zip'"]);
    final bytes = File(zip).readAsBytesSync();
    var soma = sha256.convert(bytes).toString();
    final servidor = await HttpServer.bind('127.0.0.1', 0);
    servidor.listen((p) {
      if (p.uri.path == '/somas') {
        p.response.write('$soma  oDavyyCam-Windows.zip\n');
      } else {
        p.response
          ..contentLength = bytes.length
          ..add(bytes);
      }
      p.response.close();
    });
    final base = 'http://127.0.0.1:${servidor.port}';
    final l = Lancamento('9.9.9', {'oDavyyCam-Windows.zip': '$base/zip', 'SHA256SUMS.txt': '$base/somas'});
    final baixados = Directory('${raiz.path}\\baixados')..createSync();

    soma = '0' * 64;
    await expectLater(baixarLancamento(l, baixados, (_) {}), throwsException);
    soma = sha256.convert(bytes).toString();
    final arquivo = await baixarLancamento(l, baixados, (_) {});

    final app = Directory("${raiz.path}\\app de joão's")..createSync();
    File('${app.path}\\camera.json').writeAsStringSync('minha config');
    // no lugar do app, um .cmd que deixa um sinal de que foi reaberto
    File('${app.path}\\abrir.cmd').writeAsStringSync('@echo off\r\ntype nul > "%~dp0reabriu.txt"\r\n');
    final falso = await Process.start('cmd', ['/c', 'ping -n 3 127.0.0.1 >nul']);
    final r = await Process.run('powershell', [
      '-NoProfile',
      '-Command',
      roteiroWindows(pacote: arquivo, pastaApp: app.path, exe: '${app.path}\\abrir.cmd', processo: falso.pid),
    ]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    await Future<void>.delayed(const Duration(seconds: 3));
    expect(File('${app.path}\\novo.txt').readAsStringSync(), 'versao nova');
    expect(File('${app.path}\\camera.json').readAsStringSync(), 'minha config');
    expect(File('${app.path}\\reabriu.txt').existsSync(), isTrue);
    await servidor.close(force: true);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
