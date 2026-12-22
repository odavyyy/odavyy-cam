import 'dart:convert';
import 'dart:typed_data';

import 'mp4.dart';

/// Embala H.264 (Annex B) em Matroska, quadro a quadro, para o player.
/// O mpv que vem no app abre H.265 "cru", mas não H.264; Matroska ele sempre abre.
class EmbalagemMkv {
  Uint8List? _sps, _pps;
  final _relogio = Stopwatch();

  /// O quadro embalado. Vazio enquanto não chega o primeiro quadro completo.
  Uint8List adicionar(Uint8List quadro) {
    final amostra = BytesBuilder(copy: false);
    var chave = false;
    for (final nal in unidades(quadro)) {
      switch (nal[0] & 0x1f) {
        case 7:
          _sps = Uint8List.fromList(nal);
        case 8:
          _pps = Uint8List.fromList(nal);
        case 9:
          break; // delimitador: não vai no arquivo
        case final tipo:
          if (tipo == 5) chave = true;
          amostra
            ..add((ByteData(4)..setUint32(0, nal.length)).buffer.asUint8List())
            ..add(nal);
      }
    }
    final sps = _sps, pps = _pps;
    if (amostra.isEmpty || (!_relogio.isRunning && (!chave || sps == null || pps == null))) return Uint8List(0);
    final saida = BytesBuilder(copy: false);
    if (!_relogio.isRunning) {
      _relogio.start();
      saida.add(_cabecalho(sps!, pps!));
    }
    // um grupo por quadro: assim ele sai inteiro na hora, sem esperar o próximo
    saida.add(_item(0x1F43B675, [
      ..._numero(0xE7, _relogio.elapsedMilliseconds),
      ..._item(0xA3, [0x81, 0, 0, chave ? 0x80 : 0, ...amostra.takeBytes()]),
    ]));
    return saida.takeBytes();
  }

  static Uint8List _cabecalho(Uint8List sps, Uint8List pps) {
    final (largura, altura) = tamanhoH264(sps);
    return Uint8List.fromList([
      ..._item(0x1A45DFA3, [..._texto(0x4282, 'matroska'), ..._numero(0x4287, 4), ..._numero(0x4285, 2)]),
      // tamanho desconhecido: é ao vivo
      0x18, 0x53, 0x80, 0x67, 0x01, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
      ..._item(0x1549A966, [..._numero(0x2AD7B1, 1000000), ..._texto(0x4D80, 'oDavyy Cam'), ..._texto(0x5741, 'oDavyy Cam')]),
      ..._item(0x1654AE6B, _item(0xAE, [
        ..._numero(0xD7, 1), ..._numero(0x73C5, 1), ..._numero(0x83, 1), ..._texto(0x86, 'V_MPEG4/ISO/AVC'),
        ..._item(0x63A2, configuracaoH264(sps, pps)),
        ..._item(0xE0, [..._numero(0xB0, largura), ..._numero(0xBA, altura)]),
      ])),
    ]);
  }

  static List<int> _bytes(int v) => [for (var i = (v.bitLength + 7) ~/ 8 - 1; i > 0; i--) (v >> (8 * i)) & 0xff, v & 0xff];
  static List<int> _numero(int id, int v) => _item(id, _bytes(v));
  static List<int> _texto(int id, String s) => _item(id, ascii.encode(s));
  static List<int> _item(int id, List<int> corpo) {
    final n = corpo.length;
    return [..._bytes(id), 0x10 | (n >> 24), (n >> 16) & 0xff, (n >> 8) & 0xff, n & 0xff, ...corpo];
  }
}
