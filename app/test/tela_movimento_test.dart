// A seção Movimento, tocada de verdade contra um gravador de teste (SERVIDOR_NOVO=1, porta 8781, código testecodigo).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_cameras/config.dart';
import 'package:minhas_cameras/servidor.dart';
import 'package:minhas_cameras/tela_servidor.dart';

void main() {
  testWidgets('desligar, ligar e mudar a sensibilidade chegam ao servidor', (t) async {
    HttpOverrides.global = null; // o teste de tela bloqueia a rede; aqui ela é o assunto
    t.view
      ..physicalSize = const Size(420, 3000)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final servidor = ServidorGravacao('127.0.0.1:8781', 'testecodigo');
    Future<Map<String, dynamic>> movimento() async => (await t.runAsync(servidor.estado))!['movimento'] as Map<String, dynamic>;
    Future<void> esperar() async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    final config = Config(host: '127.0.0.1', usuario: 'a', senha: 'b')
      ..servidorHost = '127.0.0.1:8781'
      ..servidorCodigo = 'testecodigo';
    await t.pumpWidget(MaterialApp(home: TelaServidor(config: config)));
    await esperar();
    expect((await movimento())['ligado'], true);

    final chave = find.widgetWithText(SwitchListTile, 'Procurar movimento nas gravações');
    await t.tap(chave);
    await esperar();
    expect((await movimento())['ligado'], false);
    expect(find.text('Muita'), findsNothing);

    await t.tap(chave);
    await esperar();
    for (final (rotulo, valor) in [('Muita', 'alta'), ('Pouca', 'baixa'), ('Média', 'media')]) {
      await t.tap(find.text(rotulo));
      await esperar();
      final m = await movimento();
      expect((m['ligado'], m['sensibilidade']), (true, valor));
    }
    await t.pumpWidget(const SizedBox());
  }, skip: Platform.environment['SERVIDOR_NOVO'] == null);
}
