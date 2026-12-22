// Uma câmera DVRIP de mentira, com vídeo de verdade feito pelo ffmpeg. Não substitui o teste na câmera real.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:minhas_cameras/config.dart';
import 'package:minhas_cameras/dvrip.dart';

bool get temFfmpeg {
  try {
    return Process.runSync('ffmpeg', ['-version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

/// Quadros Annex B separados, com os parâmetros antes de cada quadro completo, como a câmera manda.
List<Uint8List> quadrosDe(String codificador, {String tamanho = '640x360'}) {
  final h264 = codificador == 'libx264';
  final r = Process.runSync('ffmpeg', [
    '-v', 'error', '-f', 'lavfi', '-i', 'testsrc2=size=$tamanho:rate=10', '-t', '3', '-pix_fmt', 'yuv420p', '-c:v', codificador,
    '-g', '10', '-bf', '0', if (h264) ...['-bsf:v', 'h264_metadata=aud=insert'] else ...['-x265-params', 'aud=1:repeat-headers=1:log-level=none:bframes=0'],
    '-f', h264 ? 'h264' : 'hevc', '-',
  ], stdoutEncoding: null);
  final b = Uint8List.fromList(r.stdout as List<int>);
  // cada quadro começa num delimitador (AUD)
  final cortes = [
    for (var i = 0; i + 4 < b.length; i++)
      if (b[i] == 0 && b[i + 1] == 0 && b[i + 2] == 0 && b[i + 3] == 1 && b[i + 4] == (h264 ? 0x09 : 0x46)) i,
  ];
  return [for (var i = 0; i < cortes.length; i++) b.sublist(cortes[i], i + 1 < cortes.length ? cortes[i + 1] : b.length)];
}

class CameraFalsa {
  CameraFalsa._(this._servidor, this.quadros);
  final ServerSocket _servidor;
  final List<Uint8List> quadros;
  final _ligacoes = <Socket>[];
  int get abertas => _ligacoes.length;

  Config get config => Config(host: '127.0.0.1', usuario: 'a', senha: 'b', portaDvrip: _servidor.port);

  static Future<CameraFalsa> ligar(List<Uint8List> quadros) async {
    final c = CameraFalsa._(await ServerSocket.bind(InternetAddress.loopbackIPv4, 0), quadros);
    c._servidor.listen(c._atender);
    return c;
  }

  /// Fecha as conexões na cara do app, como numa queda de sinal.
  void cair() {
    for (final s in [..._ligacoes]) {
      s.destroy();
    }
  }

  Future<void> desligar() async {
    cair();
    await _servidor.close();
  }

  void _atender(Socket s) {
    _ligacoes.add(s);
    Timer? video;
    void mandar(int msg, List<int> corpo) {
      final cab = ByteData(20)
        ..setUint8(0, 0xff)
        ..setUint16(14, msg, Endian.little)
        ..setUint32(16, corpo.length, Endian.little);
      s.add([...cab.buffer.asUint8List(), ...corpo]);
    }

    void acabou() {
      video?.cancel();
      _ligacoes.remove(s);
    }

    s.done.then((_) {}, onError: (_) {}).whenComplete(acabou);
    final buf = <int>[];
    s.listen((dados) {
      buf.addAll(dados);
      while (buf.length >= 20) {
        final cab = ByteData.sublistView(Uint8List.fromList(buf.sublist(0, 20)));
        final tam = cab.getUint32(16, Endian.little), msg = cab.getUint16(14, Endian.little);
        if (buf.length < 20 + tam) return;
        buf.removeRange(0, 20 + tam);
        if (msg == Msg.login) mandar(msg + 1, utf8.encode(jsonEncode({'Ret': 100, 'SessionID': '0x00000001'})));
        if (msg == Msg.monitorClaim) mandar(msg + 1, utf8.encode(jsonEncode({'Ret': 100})));
        if (msg == Msg.monitorStart) {
          var i = 0;
          video = Timer.periodic(const Duration(milliseconds: 20), (_) {
            final q = quadros[i++ % quadros.length];
            final cab = ByteData(16)
              ..setUint32(0, 0x000001fc)
              ..setUint32(12, q.length, Endian.little);
            final tudo = [...cab.buffer.asUint8List(), ...q];
            // quadros grandes chegam partidos em vários pacotes
            for (var p = 0; p < tudo.length; p += 8192) {
              mandar(1412, tudo.sublist(p, p + 8192 > tudo.length ? tudo.length : p + 8192));
            }
          });
        }
      }
    }, onError: (_) => acabou(), onDone: () {
      acabou();
      s.destroy();
    });
  }
}
