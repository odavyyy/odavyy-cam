import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_cameras/atualizacao.dart';

void main() {
  Future<void> abrir(WidgetTester t, Future<Lancamento> Function() buscar) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: AvisoAtualizacao(key: UniqueKey(), buscar: buscar))));
    await t.pumpAndSettle();
  }

  testWidgets('a faixa só aparece com versão nova, e dá para fechar', (t) async {
    await abrir(t, () async => Lancamento('99.0.0', {}));
    expect(find.text('Tem versão nova: 99.0.0'), findsOneWidget);
    expect(find.text('Atualizar'), findsOneWidget);
    await t.tap(find.byTooltip('Depois'));
    await t.pump();
    expect(find.text('Atualizar'), findsNothing);

    await abrir(t, () async => Lancamento(versaoApp, {}));
    expect(find.text('Atualizar'), findsNothing);

    await abrir(t, () async => throw Exception('sem internet'));
    expect(find.text('Atualizar'), findsNothing);
  });
}
