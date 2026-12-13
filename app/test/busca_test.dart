// Procura câmeras na rede real (só abre e fecha a porta, sem login).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_cameras/config.dart';

void main() {
  test('acha câmeras na rede de casa', () async {
    final redes = await redesLocais();
    stdout.writeln('redes=$redes achadas=${await procurarCameras(34567, redes)}');
  }, skip: File('../config.local.json').existsSync() ? false : 'sem câmera de teste');
}
