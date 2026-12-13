import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_cameras/extras.dart';

void main() {
  testWidgets('a sirene pede duas confirmações e espera 3 segundos', (t) async {
    bool? resposta;
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => TextButton(onPressed: () async => resposta = await confirmarSirene(c), child: const Text('sirene')),
      ),
    ));
    await t.tap(find.text('sirene'));
    await t.pumpAndSettle();
    await t.tap(find.text('Continuar'));
    await t.pumpAndSettle();
    await t.tap(find.text('Disparar (3)'));
    await t.pump(const Duration(seconds: 2));
    expect(resposta, isNull);
    expect(find.text('Disparar (1)'), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Disparar'));
    await t.pumpAndSettle();
    expect(resposta, isTrue);
  });
}
