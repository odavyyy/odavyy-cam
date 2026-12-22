// O MP4 gravado no aparelho, nos dois formatos que as câmeras usam. O ffprobe e o ffmpeg conferem o arquivo.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_cameras/dvrip.dart';
import 'package:minhas_cameras/mkv.dart';
import 'package:minhas_cameras/mp4.dart';
import 'package:minhas_cameras/ponte.dart';

import 'apoio/camera_falsa.dart';

void main() {
  final semFfmpeg = temFfmpeg ? false : 'sem ffmpeg';
  late Directory pasta;
  setUp(() => pasta = Directory.systemTemp.createTempSync('mp4_test'));
  tearDown(() => pasta.deleteSync(recursive: true));

  void conferir(String caminho, String codec, String marca, String tamanho) {
    final info = Process.runSync('ffprobe', [
      '-v', 'error', '-count_frames', '-show_entries', 'stream=codec_name,codec_tag_string,width,height,nb_read_frames', '-of', 'csv=p=0', caminho,
    ]);
    expect(info.stderr, isEmpty);
    expect('${info.stdout}'.trim(), startsWith('$codec,$marca,${tamanho.replaceFirst('x', ',')},'));
    expect(int.parse('${info.stdout}'.trim().split(',').last), greaterThanOrEqualTo(20));
    final leitura = Process.runSync('ffmpeg', ['-v', 'error', '-i', caminho, '-f', 'null', '-']);
    expect(leitura.stderr, isEmpty);
  }

  for (final (codificador, codec, nome, marca) in [
    ('libx264', Codec.h264, 'h264', 'avc1'),
    ('libx265', Codec.h265, 'hevc', 'hvc1'),
  ]) {
    // 1080 não é múltiplo de 16: o corte da imagem precisa ser lido certo
    for (final tamanho in ['640x360', '1920x1080']) {
      test('grava $nome $tamanho e o arquivo abre', () {
        final quadros = quadrosDe(codificador, tamanho: tamanho);
        expect(codecDe(quadros.first), codec);
        expect(codecDe(quadros[1]), isNull);
        final caminho = '${pasta.path}/v.mp4';
        final gravador = GravadorMp4(caminho);
        // começa no meio: os quadros antes do primeiro completo são descartados
        quadros.skip(5).forEach(gravador.adicionar);
        expect(gravador.fechar(), isTrue);
        conferir(caminho, nome, marca, tamanho);
      }, skip: semFfmpeg);
    }

    test('pela conexão da câmera, em $nome, descobre o formato e grava', () async {
      final camera = await CameraFalsa.ligar(quadrosDe(codificador));
      final caminho = '${pasta.path}/v.mp4';
      final gravador = GravadorMp4(caminho);
      final extrator = ExtratorVideo()..aoQuadro = gravador.adicionar;
      final fonte = await MonitorDvrip.abrir(camera.config, 1, hd: true, extrator: extrator, aoVideo: (_) {});
      expect(extrator.codec, codec);
      await Future<void>.delayed(const Duration(seconds: 1));
      fonte.fechar();
      expect(gravador.fechar(), isTrue);
      conferir(caminho, nome, marca, '640x360');
      await camera.desligar();
    }, skip: semFfmpeg);
  }

  test('H.264 embalado em Matroska para o player: ffprobe lê todos os quadros', () {
    final arquivo = File('${pasta.path}/v.mkv'), mkv = EmbalagemMkv(), quadros = quadrosDe('libx264');
    arquivo.writeAsBytesSync([for (final q in quadros.skip(5)) ...mkv.adicionar(q)]);
    final info = Process.runSync('ffprobe',
        ['-v', 'error', '-count_frames', '-show_entries', 'stream=codec_name,width,height,nb_read_frames', '-of', 'csv=p=0', arquivo.path]);
    expect(info.stderr, isEmpty);
    expect('${info.stdout}'.trim(), 'h264,640,360,${quadros.length - 10}');
  }, skip: semFfmpeg);

  for (final (codificador, codec) in [('libx264', Codec.h264), ('libx265', Codec.h265)]) {
    test('$codificador que começa no meio e demora a mandar um quadro completo ainda abre', () async {
      final q = quadrosDe(codificador);
      // uns 7 segundos só de quadros parciais, mais que o prazo do primeiro
      final camera = await CameraFalsa.ligar([for (var i = 0; i < 350; i++) q[1], ...q]);
      final ponte = await PonteDvrip.abrir(camera.config, 1, hd: true);
      expect(ponte.extrator.codec, codec);
      final r = await (await HttpClient().getUrl(Uri.parse(ponte.url))).close();
      final inicio = await r.first;
      // Matroska em H.264; em H.265, direto o quadro completo
      codec == Codec.h264 ? expect(inicio.take(4), [0x1a, 0x45, 0xdf, 0xa3]) : expect(codecDe(Uint8List.fromList(inicio)), codec);
      ponte.fechar();
      await camera.desligar();
    }, skip: semFfmpeg);
  }

  test('sem quadro completo não sobra arquivo', () {
    final g = GravadorMp4('${pasta.path}/v.mp4')..adicionar(Uint8List.fromList([0, 0, 1, 2, 9, 9]));
    expect(g.fechar(), isFalse);
    expect(File('${pasta.path}/v.mp4').existsSync(), isFalse);
  });

  test('a queda da câmera avisa quem está gravando', () async {
    final camera = await CameraFalsa.ligar(quadrosDe('libx264'));
    var caiu = 0;
    final fonte = await MonitorDvrip.abrir(camera.config, 0,
        hd: true, extrator: ExtratorVideo(), aoVideo: (_) {}, aoCair: () => caiu++);
    camera.cair();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(caiu, 1);
    fonte.fechar();
    await camera.desligar();
  }, skip: semFfmpeg);

  test('câmera que fecha a conexão no meio de um pedido dá um recado que se entende', () async {
    final camera = await CameraFalsa.ligar([Uint8List(1)]);
    final d = await Dvrip.conectar(camera.config);
    final pedido = d.lerConfig('Record'); // a câmera falsa não responde a este
    Future<void>.delayed(const Duration(milliseconds: 100), camera.cair);
    await expectLater(pedido, throwsA(isA<DvripErro>().having((e) => '$e', 'texto', 'A câmera fechou a conexão.')));
    await expectLater(d.lerConfig('Record'), throwsA(isA<DvripErro>()));
    await camera.desligar();
  });
}
