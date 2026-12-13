import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:record/record.dart';

import 'config.dart';
import 'dvrip.dart';

/// Uma amostra de 16 bits em G.711 A-law, o formato do alto-falante da câmera.
int alaw(int amostra) {
  var p = amostra >> 3;
  var mascara = 0xD5;
  if (p < 0) {
    mascara = 0x55;
    p = -p - 1;
  }
  var faixa = 0;
  while (faixa < 8 && p > (0x20 << faixa) - 1) {
    faixa++;
  }
  if (faixa >= 8) return 0x7F ^ mascara;
  return ((faixa << 4) | ((p >> (faixa < 2 ? 1 : faixa)) & 0x0F)) ^ mascara;
}

/// Microfone do aparelho → alto-falante da câmera, enquanto o botão está apertado.
class Fala {
  Fala._(this._camera, this._microfone);

  final Dvrip _camera;
  final AudioRecorder _microfone;
  StreamSubscription<Uint8List>? _assinatura;
  final _sobra = <int>[];
  final _audio = <int>[];

  static const _pacote = 320; // 40 ms

  static Future<Fala> abrir(Config cfg) async {
    final microfone = AudioRecorder();
    Dvrip? camera;
    try {
      if (!await microfone.hasPermission()) throw DvripErro('Permita o uso do microfone para falar.');
      camera = await Dvrip.conectar(cfg);
      await camera.abrirFala();
      final fala = Fala._(camera, microfone);
      final som = await microfone.startStream(const RecordConfig(
          encoder: AudioEncoder.pcm16bits, sampleRate: 8000, numChannels: 1, echoCancel: true, noiseSuppress: true));
      fala._assinatura = som.listen(fala._enviar);
      return fala;
    } on Object {
      camera?.pararFala();
      camera?.fechar();
      await microfone.dispose();
      rethrow;
    }
  }

  void _enviar(Uint8List pcm) {
    _sobra.addAll(pcm);
    var i = 0;
    for (; i + 1 < _sobra.length; i += 2) {
      final v = _sobra[i] | (_sobra[i + 1] << 8);
      _audio.add(alaw(v >= 0x8000 ? v - 0x10000 : v));
    }
    _sobra.removeRange(0, i);
    while (_audio.length >= _pacote) {
      _camera.enviarFala(_audio.sublist(0, _pacote));
      _audio.removeRange(0, _pacote);
    }
  }

  Future<void> parar() async {
    try {
      await _assinatura?.cancel();
      await _microfone.stop();
      await _microfone.dispose();
    } finally {
      _camera.pararFala();
      await Future<void>.delayed(const Duration(milliseconds: 150));
      _camera.fechar();
    }
  }
}

/// Amostras [de]..[de]+[quantas] de um uivo de sirene a 8 kHz: sobe de 700 a 1800 Hz e desce, a cada 1,2 s.
List<int> uivo(int de, int quantas) => [
      for (var n = de; n < de + quantas; n++)
        // a fase é a integral da frequência, senão o som estala a cada volta
        alaw((sin(2 * pi * _fase(n)) * 45000).round().clamp(-30000, 30000)),
    ];

double _fase(int n) {
  const meia = 4800, grave = 700 / 8000, agudo = 1800 / 8000, subida = (agudo - grave) / meia;
  final voltas = n ~/ (2 * meia), r = n % (2 * meia);
  final dentro = r < meia
      ? grave * r + subida * r * r / 2
      : grave * meia + subida * meia * meia / 2 + agudo * (r - meia) - subida * (r - meia) * (r - meia) / 2;
  return voltas * (grave + agudo) * meia + dentro;
}

/// Sirene tocada pelo alto-falante. Não depende das configurações de alarme da câmera
/// e para assim que o app para de mandar o som.
class Sirene {
  Sirene._(this._camera) {
    final relogio = Stopwatch()..start();
    var enviados = 0;
    _envio = Timer.periodic(const Duration(milliseconds: 20), (_) {
      // um pacote são 40 ms; vai com um pouco de folga para não engasgar
      while (enviados * 40 < relogio.elapsedMilliseconds + 120) {
        _camera.enviarFala(uivo(enviados * 320, 320));
        enviados++;
      }
    });
  }

  final Dvrip _camera;
  late final Timer _envio;

  static Future<Sirene> ligar(Config cfg) async {
    final camera = await Dvrip.conectar(cfg);
    try {
      await camera.abrirFala();
      return Sirene._(camera);
    } on Object {
      camera.fechar();
      rethrow;
    }
  }

  Future<void> parar() async {
    _envio.cancel();
    _camera.pararFala();
    await Future<void>.delayed(const Duration(milliseconds: 150));
    _camera.fechar();
  }
}
