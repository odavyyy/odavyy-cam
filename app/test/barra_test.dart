import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_cameras/tela_videos.dart';

void main() {
  // do mais novo para o mais antigo, com um buraco entre 10:05 e 14:00
  const videos = ['2026-12-13/14-00-00.mp4', '2026-12-13/10-00-00.mp4', '2026-12-13/09-57-30.mp4'];

  test('acha o trecho de cada hora', () {
    expect(trechoEm(videos, 14 * 3600 + 90), (0, const Duration(seconds: 90)));
    expect(trechoEm(videos, 10 * 3600), (1, Duration.zero));
    expect(trechoEm(videos, 9 * 3600 + 58 * 60), (2, const Duration(seconds: 30)));
    expect(trechoEm(videos, 12 * 3600), (0, Duration.zero)); // buraco: o próximo gravado
    expect(trechoEm(videos, 1 * 3600), (2, Duration.zero)); // antes de tudo
    expect(trechoEm(videos, 23 * 3600), (0, Duration.zero)); // depois de tudo
  });

  testWidgets('tocar e arrastar escolhem a hora', (t) async {
    final horas = <int>[];
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: Center(child: SizedBox(width: 320, child: BarraDoDia(videos: videos, onIr: horas.add))))));
    final barra = t.getRect(find.byType(GestureDetector));
    await t.tapAt(barra.center);
    await t.drag(find.byType(GestureDetector), Offset(barra.width / 4, 0));
    expect(horas.first, 12 * 3600);
    expect(horas.last, closeTo(18 * 3600, 600));
    expect(t.takeException(), isNull);
  });
}
