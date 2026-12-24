import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_cameras/config.dart';
import 'package:minhas_cameras/tela_rotina.dart';

void main() {
  testWidgets('a espera vem antes dos três e a ronda diz o horário', (t) async {
    t.view
      ..physicalSize = const Size(360, 1600)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final config = Config();
    await t.pumpWidget(MaterialApp(home: TelaRotina(config: config)));
    expect(t.getTopLeft(find.text('Esperar sem ninguém mexer')).dy, lessThan(t.getTopLeft(find.text('Voltar para um lugar')).dy));
    expect(find.textContaining('só das 22 h às 6 h'), findsOneWidget);
    config.rotina.das = config.rotina.ate = 8;
    await t.pumpWidget(MaterialApp(home: TelaRotina(key: UniqueKey(), config: config)));
    expect(find.textContaining('o dia todo'), findsOneWidget);
  });

  testWidgets('o botão de testar volta para o vídeo pedindo o teste', (t) async {
    t.view
      ..physicalSize = const Size(360, 1600)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    bool? pediu;
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () async =>
              pediu = await Navigator.push<bool>(c, MaterialPageRoute(builder: (_) => TelaRotina(config: Config()))),
          child: const Text('abrir'),
        ),
      ),
    ));
    await t.tap(find.text('abrir'));
    await t.pumpAndSettle();
    await t.tap(find.text('Testar a ronda agora'));
    await t.pumpAndSettle();
    expect(pediu, isTrue);
  });
}
