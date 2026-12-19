import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_cameras/ajustes.dart';
import 'package:minhas_cameras/config.dart';
import 'package:minhas_cameras/demo.dart';
import 'package:minhas_cameras/tema.dart';

// Só com --dart-define=DEMO=true.
void main() {
  testWidgets('os Ajustes mostram onde salvar e cabem num celular estreito', (t) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        theme: tema(), home: TelaAjustes(config: Config(host: '192.168.1.10', usuario: 'admin', servidorHost: '192.168.1.12:8780'))));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Dias, qualidade e cartão da câmera'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Cartão de memória (1A2B-3C4D)'), findsOneWidget);
    expect(t.takeException(), isNull);
  }, skip: !modoDemo);
}
