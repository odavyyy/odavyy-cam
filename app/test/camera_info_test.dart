// Só leitura: o que a câmera informa sobre lentes, motor e gravação no cartão.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_cameras/config.dart';
import 'package:minhas_cameras/dvrip.dart';

void main() {
  final arquivo = File('../config.local.json');
  test('lê lentes, motor e modo do cartão', () async {
    final j = jsonDecode(arquivo.readAsStringSync()) as Map<String, dynamic>;
    final d = await Dvrip.conectar(Config(host: j['host'], usuario: j['user'], senha: j['password']));
    stdout.writeln('canais=${d.canais} moveis=${await d.canaisMoveis()} cartao=${await d.modosDoCartao()}');
    final r = await d.lerConfig('Record');
    stdout.writeln(r is List ? jsonEncode((r.first as Map)..remove('TimeSection')) : '$r');
    d.fechar();
  }, skip: arquivo.existsSync() ? false : 'sem config.local.json');
}
