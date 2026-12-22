import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'config.dart';
import 'dvrip.dart';
import 'mkv.dart';
import 'mp4.dart';

/// Separa o vídeo dos cabeçalhos da XiongMai (00 00 01 FC/FD/FA/F9), mesmo com quadros partidos.
class ExtratorVideo {
  var _resto = Uint8List(0);

  /// Descoberto no primeiro quadro completo. O player precisa saber, porque o vídeo vai "cru".
  Codec? codec;

  /// Já chegou algum quadro, mesmo que ainda não dê para mostrar.
  bool chegou = false;

  /// Transforma cada quadro antes de ele seguir para o player.
  Uint8List Function(Uint8List quadro)? embalar;

  /// Chamado com cada quadro inteiro (usado pela gravação).
  void Function(Uint8List quadro)? aoQuadro;

  Uint8List adicionar(Uint8List dados) {
    final buf = Uint8List(_resto.length + dados.length)
      ..setAll(0, _resto)
      ..setAll(_resto.length, dados);
    final saida = BytesBuilder(copy: false);
    final v = ByteData.sublistView(buf);
    var i = 0;
    while (i + 8 <= buf.length) {
      if (buf[i] != 0 || buf[i + 1] != 0 || buf[i + 2] != 1 || buf[i + 3] < 0xf9) {
        i++;
        continue;
      }
      final tipo = buf[i + 3];
      int cab, tam;
      var video = false;
      if (tipo == 0xfc || tipo == 0xfe) {
        if (i + 16 > buf.length) break;
        cab = 16;
        tam = v.getUint32(i + 12, Endian.little);
        video = true;
      } else if (tipo == 0xfd) {
        cab = 8;
        tam = v.getUint32(i + 4, Endian.little);
        video = true;
      } else if (tipo == 0xfa || tipo == 0xf9) {
        cab = 8;
        tam = v.getUint16(i + 6, Endian.little);
      } else {
        i++;
        continue;
      }
      if (tam > 4 * 1024 * 1024) {
        i++;
        continue;
      }
      if (i + cab + tam > buf.length) break;
      if (video) {
        final quadro = Uint8List.sublistView(buf, i + cab, i + cab + tam);
        chegou = true;
        codec ??= codecDe(quadro);
        saida.add(embalar == null ? quadro : embalar!(quadro));
        aoQuadro?.call(quadro);
      }
      i += cab + tam;
    }
    _resto = Uint8List.fromList(Uint8List.sublistView(buf, i));
    return saida.takeBytes();
  }
}

/// Uma transmissão DVRIP aberta. Falha com [DvripErro] se o canal não mandar vídeo.
class MonitorDvrip {
  MonitorDvrip._(this._camera);

  final Dvrip _camera;
  StreamSubscription<Pacote>? _assinatura;

  static Future<MonitorDvrip> abrir(Config cfg, int canal,
      {required bool hd, required ExtratorVideo extrator, required void Function(Uint8List video) aoVideo,
      void Function()? aoCair}) async {
    final camera = await Dvrip.conectar(cfg);
    final monitor = MonitorDvrip._(camera);
    try {
      final parametros = {
        'Action': 'Claim',
        'Parameter': {'Channel': canal, 'CombinMode': 'NONE', 'StreamType': hd ? 'Main' : 'Extra1', 'TransMode': 'TCP'},
      };
      final r = await camera.pedir(Msg.monitorClaim, 'OPMonitor', parametros);
      if (r['Ret'] != 100) throw DvripErro('Canal recusado (código ${r['Ret']}).');
      final primeiro = Completer<void>();
      monitor._assinatura = camera.pacotes.listen((p) {
        if (p.msg == Msg.monitorClaim + 1) return;
        final video = extrator.adicionar(p.corpo);
        if (video.isEmpty) return;
        if (!primeiro.isCompleted) primeiro.complete();
        aoVideo(video);
      }, onDone: aoCair);
      camera.pedirSemResposta(Msg.monitorStart, 'OPMonitor', {...parametros, 'Action': 'Start'});
      Never semVideo() => throw DvripErro('A câmera não mandou vídeo.');
      await primeiro.future.timeout(const Duration(seconds: 6), onTimeout: () {
        if (!extrator.chegou) semVideo();
        // entrou no meio de um grupo de quadros: falta só o próximo quadro completo
        return primeiro.future.timeout(const Duration(seconds: 14), onTimeout: semVideo);
      });
      return monitor;
    } on Object {
      monitor.fechar();
      rethrow;
    }
  }

  void fechar() {
    _assinatura?.cancel();
    _camera.fechar();
  }
}

/// Lê um canal por DVRIP e o entrega ao player por um endereço local (127.0.0.1).
/// É o único caminho para as lentes fixas: o RTSP ignora o número do canal.
class PonteDvrip {
  PonteDvrip._(this._servidor);

  final HttpServer _servidor;
  final extrator = ExtratorVideo();
  MonitorDvrip? _monitor;
  HttpResponse? _saida;

  String get url => 'http://127.0.0.1:${_servidor.port}/video';

  static Future<PonteDvrip> abrir(Config cfg, int canal, {required bool hd}) async {
    final ponte = PonteDvrip._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));
    final espera = BytesBuilder(), mkv = EmbalagemMkv(), extrator = ponte.extrator;
    extrator.embalar = (quadro) => switch (extrator.codec) {
          Codec.h264 => mkv.adicionar(quadro),
          null => Uint8List(0), // antes do primeiro quadro completo não dá para saber o formato, nem mostrar nada
          _ => quadro,
        };
    ponte._servidor.listen((pedido) {
      final saida = pedido.response
        ..bufferOutput = false
        ..headers.contentType = ContentType.binary;
      saida.add(espera.takeBytes());
      ponte._saida = saida;
    });
    try {
      ponte._monitor = await MonitorDvrip.abrir(cfg, canal, hd: hd, extrator: ponte.extrator, aoVideo: (video) {
        final saida = ponte._saida;
        if (saida != null) {
          saida.add(video);
        } else if (espera.length < 4 * 1024 * 1024) {
          espera.add(video);
        }
      }, aoCair: ponte.fechar);
      return ponte;
    } on Object {
      ponte.fechar();
      rethrow;
    }
  }

  void fechar() {
    _monitor?.fechar();
    _saida?.close().catchError((_) {});
    _servidor.close(force: true);
  }
}
