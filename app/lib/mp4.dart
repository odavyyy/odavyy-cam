import 'dart:io';
import 'dart:typed_data';

enum Codec { h264, h265 }

/// O formato do vídeo, pelos parâmetros que abrem um quadro completo. Nulo se o quadro não os traz.
/// Sem ambiguidade: em H.265 o primeiro byte é sempre par (0x40 = VPS); em H.264 o SPS é sempre ímpar.
Codec? codecDe(Uint8List quadro) {
  for (var i = 0; i + 3 < quadro.length && i < 512; i++) {
    if (quadro[i] != 0 || quadro[i + 1] != 0 || quadro[i + 2] != 1) continue;
    final b = quadro[i + 3];
    if (b == 0x40) return Codec.h265;
    if (b & 0x9f == 7) return Codec.h264;
    i += 2;
  }
  return null;
}

/// As unidades (NAL) de um quadro Annex B, sem os códigos 00 00 01.
Iterable<Uint8List> unidades(Uint8List b) sync* {
  int? inicio;
  for (var i = 0; i + 2 < b.length; i++) {
    if (b[i] == 0 && b[i + 1] == 0 && b[i + 2] == 1) {
      if (inicio != null) {
        var fim = i;
        while (fim > inicio && b[fim - 1] == 0) {
          fim--;
        }
        if (fim > inicio) yield Uint8List.sublistView(b, inicio, fim);
      }
      inicio = i + 3;
      i += 2;
    }
  }
  if (inicio != null && inicio < b.length) yield Uint8List.sublistView(b, inicio);
}

(int, int) tamanhoH264(Uint8List sps) {
  final s = _LeitorSps.h264(sps);
  return (s.largura, s.altura);
}

/// Os parâmetros do H.264 como MP4 e Matroska guardam (avcC).
List<int> configuracaoH264(Uint8List sps, Uint8List pps) {
  List<int> parametro(Uint8List nal) => [nal.length >> 8, nal.length & 0xff, ...nal];
  final s = _LeitorSps.h264(sps);
  return [
    1, ...sps.sublist(1, 4), 0xff, 0xe1, ...parametro(sps), 1, ...parametro(pps),
    if (s.perfilAlto) ...[0xfc | s.croma, 0xf8 | s.bitsLuma, 0xf8 | s.bitsCroma, 0],
  ];
}

/// Grava quadros H.265 ou H.264 (Annex B, como a câmera manda) num MP4. Só vídeo.
/// O índice (moov) é escrito em [fechar]: sem fechar, o arquivo não abre.
class GravadorMp4 {
  GravadorMp4(this.caminho) : _arq = File(caminho).openSync(mode: FileMode.write) {
    _arq.writeFromSync(_caixa('ftyp', [..._txt('isom'), ..._u32(512), ..._txt('isomiso2hvc1mp41')]));
    _inicioMdat = _arq.positionSync();
    _arq.writeFromSync([..._u32(0), ..._txt('mdat')]);
  }

  final String caminho;
  final RandomAccessFile _arq;
  late final int _inicioMdat;
  final _tamanhos = <int>[], _posicoes = <int>[], _instantes = <int>[], _chaves = <int>[];
  Uint8List? _vps, _sps, _pps;
  Codec? _codec;
  final _relogio = Stopwatch();
  bool _fechado = false;

  static const _escala = 90000;

  int get quadros => _tamanhos.length;

  /// [quadro]: um quadro inteiro, com os códigos 00 00 01 entre as unidades.
  void adicionar(Uint8List quadro) {
    if (_fechado) return;
    // o arquivo começa num quadro completo, e é ele que diz o formato
    final codec = _codec ??= codecDe(quadro);
    if (codec == null) return;
    final amostra = BytesBuilder(copy: false);
    var chave = false;
    for (final nal in unidades(quadro)) {
      final h264 = codec == Codec.h264;
      final tipo = h264 ? nal[0] & 0x1f : (nal[0] >> 1) & 0x3f;
      if (!h264 && tipo == 32) {
        _vps = Uint8List.fromList(nal);
      } else if (tipo == (h264 ? 7 : 33)) {
        _sps = Uint8List.fromList(nal);
      } else if (tipo == (h264 ? 8 : 34)) {
        _pps = Uint8List.fromList(nal);
      } else if (tipo != (h264 ? 9 : 35)) {
        if (h264 ? tipo == 5 : tipo >= 16 && tipo <= 21) chave = true;
        amostra
          ..add(_u32(nal.length))
          ..add(nal);
      }
    }
    // o arquivo precisa começar num quadro completo, com os parâmetros já vistos
    if (amostra.isEmpty || (_tamanhos.isEmpty && (!chave || (codec == Codec.h265 && _vps == null) || _sps == null || _pps == null))) return;
    if (!_relogio.isRunning) _relogio.start();
    final bytes = amostra.takeBytes();
    _posicoes.add(_arq.positionSync());
    _tamanhos.add(bytes.length);
    _instantes.add(_relogio.elapsedMicroseconds * _escala ~/ 1000000);
    if (chave) _chaves.add(_tamanhos.length);
    _arq.writeFromSync(bytes);
  }

  /// Devolve false (e apaga o arquivo) se nenhum quadro foi gravado.
  bool fechar() {
    if (_fechado) return quadros > 0;
    _fechado = true;
    if (_tamanhos.isEmpty) {
      _arq.closeSync();
      File(caminho).deleteSync();
      return false;
    }
    final fim = _arq.positionSync();
    _arq.writeFromSync(_moov());
    _arq.setPositionSync(_inicioMdat);
    _arq.writeFromSync(_u32(fim - _inicioMdat));
    _arq.closeSync();
    return true;
  }

  Uint8List _moov() {
    // os quadros chegam em rajadas; espaçados por igual o vídeo roda liso
    final cada = quadros > 1 ? (_instantes.last - _instantes.first) ~/ (quadros - 1) : _escala ~/ 12;
    final duracoes = List.filled(quadros, cada < 1 ? 1 : cada);
    final total = duracoes.fold(0, (a, b) => a + b);
    final h264 = _codec == Codec.h264;
    final sps = h264 ? _LeitorSps.h264(_sps!) : _LeitorSps.h265(_sps!);
    const matriz = [0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x40, 0, 0, 0];

    // tamanho e conteúdo de cada parâmetro
    List<int> parametro(Uint8List nal) => [..._u16(nal.length), ...nal];
    final avcc = h264 ? _caixa('avcC', configuracaoH264(_sps!, _pps!)) : null;
    final hvcc = h264 ? null : _caixa('hvcC', [
      1,
      ...sps.perfil, // perfil, compatibilidade, restrições e nível (12 bytes)
      0xf0, 0x00, 0xfc, 0xfd, 0xf8, 0xf8, 0, 0, 0x0f, 3,
      for (final (tipo, nal) in [(32, _vps!), (33, _sps!), (34, _pps!)]) ...[
        0x80 | tipo, 0, 1, ...parametro(nal),
      ],
    ]);
    final entrada = _caixa(h264 ? 'avc1' : 'hvc1', [
      0, 0, 0, 0, 0, 0, 0, 1, // reservado + referência de dados
      ...List.filled(16, 0),
      ..._u16(sps.largura), ..._u16(sps.altura),
      ..._u32(0x00480000), ..._u32(0x00480000), ..._u32(0), ..._u16(1),
      ...List.filled(32, 0), // nome do codificador
      ..._u16(0x18), 0xff, 0xff,
      ...?avcc,
      ...?hvcc,
    ]);

    final stbl = _caixa('stbl', [
      ..._tabela('stsd', 1, entrada),
      ..._tabela('stts', duracoes.length, [for (final d in duracoes) ...[..._u32(1), ..._u32(d)]]),
      ..._tabela('stss', _chaves.length, [for (final c in _chaves) ..._u32(c)]),
      ..._tabela('stsc', 1, [..._u32(1), ..._u32(1), ..._u32(1)]),
      ..._caixa('stsz', [..._u32(0), ..._u32(0), ..._u32(quadros), for (final t in _tamanhos) ..._u32(t)]),
      ..._tabela('stco', quadros, [for (final p in _posicoes) ..._u32(p)]),
    ]);
    final minf = _caixa('minf', [
      ..._caixa('vmhd', [0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0]),
      ..._caixa('dinf', _tabela('dref', 1, _caixa('url ', [0, 0, 0, 1]))),
      ...stbl,
    ]);
    final mdia = _caixa('mdia', [
      ..._caixa('mdhd', [..._u32(0), ..._u32(0), ..._u32(0), ..._u32(_escala), ..._u32(total), 0x55, 0xc4, 0, 0]),
      ..._caixa('hdlr', [..._u32(0), ..._u32(0), ..._txt('vide'), ...List.filled(12, 0), ..._txt('Video'), 0]),
      ...minf,
    ]);
    final tkhd = _caixa('tkhd', [
      0, 0, 0, 7, ..._u32(0), ..._u32(0), ..._u32(1), ..._u32(0), ..._u32(total ~/ 90),
      ...List.filled(16, 0), ...matriz, ..._u32(sps.largura << 16), ..._u32(sps.altura << 16),
    ]);
    final mvhd = _caixa('mvhd', [
      ..._u32(0), ..._u32(0), ..._u32(0), ..._u32(1000), ..._u32(total ~/ 90), ..._u32(0x00010000),
      1, 0, ...List.filled(10, 0), ...matriz, ...List.filled(24, 0), ..._u32(2),
    ]);
    return _caixa('moov', [...mvhd, ..._caixa('trak', [...tkhd, ...mdia])]);
  }

  static List<int> _txt(String s) => s.codeUnits;
  static List<int> _u16(int v) => [(v >> 8) & 0xff, v & 0xff];
  static List<int> _u32(int v) => [(v >> 24) & 0xff, (v >> 16) & 0xff, (v >> 8) & 0xff, v & 0xff];
  static Uint8List _caixa(String nome, List<int> corpo) =>
      Uint8List.fromList([..._u32(corpo.length + 8), ..._txt(nome), ...corpo]);
  static Uint8List _tabela(String nome, int itens, List<int> corpo) =>
      _caixa(nome, [..._u32(0), ..._u32(itens), ...corpo]);
}

/// Lê do SPS o necessário para o MP4: perfil e tamanho da imagem.
class _LeitorSps {
  static List<int> _semProtecao(Uint8List nal, int cabecalho) {
    // remove os bytes 03 de proteção (00 00 03 -> 00 00)
    final limpo = <int>[];
    for (var i = cabecalho; i < nal.length; i++) {
      final protecao = nal[i] == 3 && limpo.length >= 2 && limpo[limpo.length - 1] == 0 && limpo[limpo.length - 2] == 0;
      if (!protecao) limpo.add(nal[i]);
    }
    return limpo;
  }

  _LeitorSps.h265(Uint8List nal) : _dados = _semProtecao(nal, 2) {
    _ler(4);
    final camadas = _ler(3);
    _ler(1);
    perfil = _dados.sublist(1, 13);
    _ler(96);
    final presentes = [for (var i = 0; i < camadas; i++) (_ler(1), _ler(1))];
    if (camadas > 0) _ler(2 * (8 - camadas));
    for (final (p, n) in presentes) {
      if (p == 1) _ler(88);
      if (n == 1) _ler(8);
    }
    _ue(); // id
    croma = _ue();
    if (croma == 3) _ler(1);
    var w = _ue(), h = _ue();
    if (_ler(1) == 1) {
      final esq = _ue(), dir = _ue(), cima = _ue(), baixo = _ue();
      w -= (esq + dir) * (croma == 1 || croma == 2 ? 2 : 1);
      h -= (cima + baixo) * (croma == 1 ? 2 : 1);
    }
    largura = w;
    altura = h;
  }

  _LeitorSps.h264(Uint8List nal) : _dados = _semProtecao(nal, 1) {
    final perfilIdc = _ler(8);
    _ler(16); // restrições e nível
    _ue(); // id
    perfilAlto = const {100, 110, 122, 244, 44, 83, 86, 118, 128, 138, 139, 134, 135}.contains(perfilIdc);
    if (perfilAlto) {
      croma = _ue();
      if (croma == 3) _ler(1);
      bitsLuma = _ue();
      bitsCroma = _ue();
      _ler(1);
      if (_ler(1) == 1) {
        for (var i = 0; i < (croma == 3 ? 12 : 8); i++) {
          if (_ler(1) == 0) continue;
          var ultimo = 8, proximo = 8;
          for (var j = 0; j < (i < 6 ? 16 : 64); j++) {
            if (proximo != 0) proximo = (ultimo + _se() + 256) % 256;
            if (proximo != 0) ultimo = proximo;
          }
        }
      }
    }
    _ue(); // log2_max_frame_num
    final ordem = _ue();
    if (ordem == 0) {
      _ue();
    } else if (ordem == 1) {
      _ler(1);
      _se();
      _se();
      for (var n = _ue(); n > 0; n--) {
        _se();
      }
    }
    _ue(); // quadros de referência
    _ler(1);
    var w = (_ue() + 1) * 16;
    final blocos = _ue() + 1, progressivo = _ler(1);
    var h = (2 - progressivo) * blocos * 16;
    if (progressivo == 0) _ler(1);
    _ler(1);
    if (_ler(1) == 1) {
      final esq = _ue(), dir = _ue(), cima = _ue(), baixo = _ue();
      w -= (esq + dir) * (croma == 1 || croma == 2 ? 2 : 1);
      h -= (cima + baixo) * (croma == 1 ? 2 : 1) * (2 - progressivo);
    }
    largura = w;
    altura = h;
  }

  final List<int> _dados;

  /// Só em H.265: os 12 bytes de perfil e nível que o MP4 repete.
  late final List<int> perfil;

  /// Só em H.264: os perfis altos dizem cor e bits também no MP4.
  bool perfilAlto = false;
  int croma = 1, bitsLuma = 0, bitsCroma = 0;
  late final int largura, altura;
  int _bit = 0;

  int _ler(int n) {
    var v = 0;
    for (var i = 0; i < n; i++, _bit++) {
      v = (v << 1) | ((_dados[_bit >> 3] >> (7 - (_bit & 7))) & 1);
    }
    return v;
  }

  int _se() {
    final v = _ue();
    return v.isOdd ? (v + 1) ~/ 2 : -(v ~/ 2);
  }

  int _ue() {
    var zeros = 0;
    while (_ler(1) == 0) {
      zeros++;
    }
    return (1 << zeros) - 1 + _ler(zeros);
  }
}
