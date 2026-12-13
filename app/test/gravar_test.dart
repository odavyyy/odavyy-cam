// Grava 6 s de cada canal da câmera real. Uso: flutter test test/gravar_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_cameras/config.dart';
import 'package:minhas_cameras/mp4.dart';
import 'package:minhas_cameras/ponte.dart';

void main() {
  final arquivo = File('../config.local.json');
  test('grava um MP4 da câmera real', () async {
    final j = jsonDecode(arquivo.readAsStringSync()) as Map<String, dynamic>;
    final cfg = Config(host: j['host'], usuario: j['user'], senha: j['password']);
    for (final (canal, hd) in [(0, true), (0, false), (1, true), (2, true)]) {
      final gravador = GravadorMp4('${Directory.systemTemp.path}/teste_c${canal}_${hd ? 'hd' : 'sd'}.mp4');
      try {
        final extrator = ExtratorVideo()..aoQuadro = gravador.adicionar;
        final fonte = await MonitorDvrip.abrir(cfg, canal, hd: hd, extrator: extrator, aoVideo: (_) {});
        await Future<void>.delayed(const Duration(seconds: 6));
        fonte.fechar();
      } on Object catch (e) {
        stdout.writeln('canal $canal: sem vídeo ($e)');
      }
      final ok = gravador.fechar();
      stdout.writeln('canal $canal hd=$hd quadros=${gravador.quadros} ${ok ? gravador.caminho : ''}');
      if (canal == 0) expect(ok, isTrue);
    }
  }, skip: arquivo.existsSync() ? false : 'sem config.local.json', timeout: const Timeout(Duration(minutes: 2)));
}
