// Contra um gravador de teste já com vídeos (SERVIDOR_NOVO=1, porta 8781, código testecodigo).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_cameras/servidor.dart';
import 'package:minhas_cameras/trechos.dart';

void main() {
  test('quantos dias cabem', () {
    final e = {'qualidade': 'hd', 'gb_por_dia': 5.0, 'livre_gb': 17.4, 'usado_gb': 20.6, 'minimo_livre_gb': 5.0, 'limite_gb': 0.0};
    expect([diasQueCabem(e, 'hd'), diasQueCabem(e, 'eco')], [6, 33]);
    expect(diasQueCabem({...e, 'limite_gb': 10.0}, 'hd'), 2);
  });

  test('rótulos de dia e hora', () {
    final hoje = DateTime(2026, 12, 13, 3);
    expect([rotuloDoDia('2026-12-13', hoje), rotuloDoDia('2026-12-12', hoje), rotuloDoDia('2026-12-01', hoje)],
        ['Hoje', 'Ontem', '01/12']);
    expect(relogio(segundoDo('2026-12-13/14-35-00.mp4')), '14:35');
  });

  test('o app acha o gravador e lista por dia', () async {
    final achados = await procurarServidores({'127.0.0'}, porta: 8781);
    expect(achados.where((a) => a.confirmado), isNotEmpty);
    final s = ServidorGravacao('127.0.0.1:8781', 'testecodigo');
    expect((await s.estado())['versao'], 3);
    expect((await s.qualidade('hd'))['qualidade'], 'hd');
    final dias = await s.dias();
    final videos = await s.videosDoDia(dias.first['dia'] as String);
    expect(videos.length, dias.first['videos']);

    final dia = dias.first['dia'] as String;
    final (eventos, faltam) = await s.eventos(dia);
    expect(eventos, isNotEmpty);
    expect(faltam, 0);
    final pasta = Directory.systemTemp.createTempSync('clipe_test');
    addTearDown(() => pasta.deleteSync(recursive: true));
    final clipe = File('${pasta.path}/c.mp4'), e = eventos.first;
    await s.baixarClipe(dia, e.inicio, e.fim + 5, clipe);
    expect(clipe.lengthSync(), greaterThan(1000));
    await expectLater(s.baixarClipe(dia, 86390, 86399, File('${pasta.path}/x.mp4')), throwsA(predicate((x) => '$x'.contains('Não há gravação'))));
    await expectLater(s.baixar('2000-01-01/00-00-00.mp4', File('${pasta.path}/y.mp4')), throwsException);
    expect(pasta.listSync(), hasLength(1)); // o que falhou não deixa arquivo
    expect((await s.movimento(true, 'alta'))['movimento']['sensibilidade'], 'alta');
    await s.movimento(true, 'media');
  }, skip: Platform.environment['SERVIDOR_NOVO'] == null ? 'sem servidor de teste' : false,
      timeout: const Timeout(Duration(minutes: 2)));
}
