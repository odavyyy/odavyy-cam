// Só com --dart-define=DEMO=true: a tela do servidor não pode estourar num celular estreito.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_cameras/config.dart';
import 'package:minhas_cameras/demo.dart';
import 'package:minhas_cameras/tela_servidor.dart';
import 'package:minhas_cameras/tema.dart';

void main() {
  testWidgets('cabe num celular estreito', (t) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    for (final servidor in ['', '192.168.1.12:8780']) {
      await t.pumpWidget(MaterialApp(
          theme: tema(),
          home: TelaServidor(key: UniqueKey(), config: Config(host: '192.168.1.10', usuario: 'admin', servidorHost: servidor))));
      await t.pumpAndSettle();
      await t.drag(find.byType(ListView), const Offset(0, -900));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }
  }, skip: !modoDemo);
}
