import 'dart:io';
import 'dart:typed_data';

/// Grava quadros H.265 (Annex B, como a câmera manda) num MP4. Só vídeo.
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
  final _relogio = Stopwatch();
  bool _fechado = false;

  static const _escala = 90000;

  int get quadros => _tamanhos.length;

  /// [quadro]: um quadro inteiro, com os códigos 00 00 01 entre as unidades.
  void adicionar(Uint8List quadro) {
    if (_fechado) return;
    final amostra = BytesBuilder(copy: false);
    var chave = false;
    for (final nal in _unidades(quadro)) {
      final tipo = (nal[0] >> 1) & 0x3f;
      if (tipo == 32) {
        _vps = Uint8List.fromList(nal);
      } else if (tipo == 33) {
        _sps = Uint8List.fromList(nal);
      } else if (tipo == 34) {
        _pps = Uint8List.fromList(nal);
      } else if (tipo != 35) {
        if (tipo >= 16 && tipo <= 21) chave = true;
        amostra
          ..add(_u32(nal.length))
          ..add(nal);
      }
    }
    // o arquivo precisa começar num quadro completo, com os parâmetros já vistos
    if (amostra.isEmpty || (_tamanhos.isEmpty && (!chave || _vps == null || _sps == null || _pps == null))) return;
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

  static Iterable<Uint8List> _unidades(Uint8List b) sync* {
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

  Uint8List _moov() {
    // os quadros chegam em rajadas; espaçados por igual o vídeo roda liso
    final cada = quadros > 1 ? (_instantes.last - _instantes.first) ~/ (quadros - 1) : _escala ~/ 12;
    final duracoes = List.filled(quadros, cada < 1 ? 1 : cada);
    final total = duracoes.fold(0, (a, b) => a + b);
    final sps = _LeitorSps(_sps!);
    const matriz = [0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x40, 0, 0, 0];

    final hvcc = _caixa('hvcC', [
      1,
      ...sps.perfil, // perfil, compatibilidade, restrições e nível (12 bytes)
      0xf0, 0x00, 0xfc, 0xfd, 0xf8, 0xf8, 0, 0, 0x0f, 3,
      for (final (tipo, nal) in [(32, _vps!), (33, _sps!), (34, _pps!)]) ...[
        0x80 | tipo, 0, 1, nal.length >> 8, nal.length & 0xff, ...nal,
      ],
    ]);
    final hvc1 = _caixa('hvc1', [
      0, 0, 0, 0, 0, 0, 0, 1, // reservado + referência de dados
      ...List.filled(16, 0),
      ..._u16(sps.largura), ..._u16(sps.altura),
      ..._u32(0x00480000), ..._u32(0x00480000), ..._u32(0), ..._u16(1),
      ...List.filled(32, 0), // nome do codificador
      ..._u16(0x18), 0xff, 0xff,
      ...hvcc,
    ]);

    final stbl = _caixa('stbl', [
      ..._tabela('stsd', 1, hvc1),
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
  _LeitorSps(Uint8List nal) {
    // remove os bytes 03 de proteção (00 00 03 -> 00 00)
    final limpo = <int>[];
    for (var i = 2; i < nal.length; i++) {
      final protecao = nal[i] == 3 && limpo.length >= 2 && limpo[limpo.length - 1] == 0 && limpo[limpo.length - 2] == 0;
      if (!protecao) limpo.add(nal[i]);
    }
    _dados = limpo;
    _ler(4);
    final camadas = _ler(3);
    _ler(1);
    perfil = limpo.sublist(1, 13);
    _ler(96);
    final presentes = [for (var i = 0; i < camadas; i++) (_ler(1), _ler(1))];
    if (camadas > 0) _ler(2 * (8 - camadas));
    for (final (p, n) in presentes) {
      if (p == 1) _ler(88);
      if (n == 1) _ler(8);
    }
    _ue(); // id
    final croma = _ue();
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

  late final List<int> _dados;
  late final List<int> perfil;
  late final int largura, altura;
  int _bit = 0;

  int _ler(int n) {
    var v = 0;
    for (var i = 0; i < n; i++, _bit++) {
      v = (v << 1) | ((_dados[_bit >> 3] >> (7 - (_bit & 7))) & 1);
    }
    return v;
  }

  int _ue() {
    var zeros = 0;
    while (_ler(1) == 0) {
      zeros++;
    }
    return (1 << zeros) - 1 + _ler(zeros);
  }
}
