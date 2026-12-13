// Configura um servidor zerado pelo mesmo código que o app usa.
// Só roda com SERVIDOR_TESTE=pasta (onde o servidor de teste guarda o config.local.json).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_cameras/servidor.dart';

void main() {
  final pasta = Platform.environment['SERVIDOR_TESTE'];
  test('servidor zerado é configurado pelo app', () async {
    final camera = jsonDecode(File('../config.local.json').readAsStringSync()) as Map<String, dynamic>;
    final codigo = jsonDecode(File('$pasta/config.local.json').readAsStringSync())['servidor_codigo'] as String;
    final s = ServidorGravacao('127.0.0.1:8780', codigo);
    var e = await s.estado();
    expect([e['camera'], e['pasta'], e['ativo']], ['', '', false]);
    await expectLater(s.gravar(true), throwsException); // sem câmera nem pasta
    e = await s.enviarCamera(camera['host'], camera['user'], camera['password'], 554);
    expect(e['camera'], camera['host']);
    e = await s.escolherPasta('$pasta/videos'.replaceAll('/', '\\'));
    e = await s.ajustar(7, 10);
    expect([e['dias'], e['limite_gb']], [7, 10]);
    await s.gravar(true);
    await Future<void>.delayed(const Duration(seconds: 20));
    e = await s.estado();
    final videos = await s.videos();
    stdout.writeln('gravando=${e['gravando']} videos=${videos.length}');
    final baixado = File('$pasta/baixado.mp4');
    await s.baixar(videos.first['nome'] as String, baixado);
    stdout.writeln('baixado=${baixado.lengthSync()} bytes');
    e = await s.gravar(false);
    expect(e['ativo'], false);
    await expectLater(ServidorGravacao('127.0.0.1:8780', 'errado').estado(), throwsException);
  }, skip: pasta == null ? 'sem servidor de teste' : false, timeout: const Timeout(Duration(minutes: 2)));
}
