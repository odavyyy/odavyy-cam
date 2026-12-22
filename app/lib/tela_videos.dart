import 'dart:async';

import 'package:flutter/material.dart';

import 'barra_do_dia.dart';
import 'config.dart';
import 'demo.dart';
import 'servidor.dart';
import 'tela_player.dart';
import 'tema.dart';
import 'trechos.dart';

/// As gravações do servidor, por dia, horário e movimento. Tocar abre sem baixar.
class TelaVideos extends StatefulWidget {
  const TelaVideos({super.key, required this.config});
  final Config config;

  @override
  State<TelaVideos> createState() => _TelaVideosState();
}

class _TelaVideosState extends State<TelaVideos> {
  /// O que o gravador sabe fazer: 2 = lista por dia; 3 = movimento, miniatura e clipe. Nulo até ele responder.
  int? _versao;
  List<String> _dias = [];
  String? _dia, _erro;
  List<Trecho> _trechos = [];
  List<Map<String, dynamic>> _antigos = [];
  List<Evento>? _eventos;
  int _faltam = 0;
  bool _lendo = true, _soMovimento = false, _procura = true;
  Timer? _denovo;
  int _vez = 0; // resposta atrasada de um dia que não está mais na tela é descartada

  ServidorGravacao get _servidor => ServidorGravacao(widget.config.servidorHost, widget.config.servidorCodigo);

  @override
  void initState() {
    super.initState();
    _ler();
  }

  @override
  void dispose() {
    _denovo?.cancel();
    super.dispose();
  }

  String _motivo(Object e) => '$e'.replaceFirst('Exception: ', '');

  Future<void> _ler() async {
    setState(() => _lendo = true);
    try {
      if (modoDemo) {
        _versao = 3;
        _dias = _diasDemo();
      } else {
        final e = await comServidor(widget.config, (s) => s.estado());
        _versao = (e['versao'] as num? ?? 0).toInt();
        _procura = (e['movimento'] as Map?)?['ligado'] != false;
        if (_versao! >= 2) {
          _dias = [for (final d in await _servidor.dias()) d['dia'] as String];
        } else {
          _antigos = await _servidor.videos();
          _dias = {for (final v in _antigos) '${v['nome']}'.split('/').first}.toList();
        }
      }
      _erro = null;
      if (_dias.isNotEmpty) await _abrir(_dias.contains(_dia) ? _dia! : _dias.first);
    } on Object catch (e) {
      _erro = _motivo(e);
    }
    if (mounted) setState(() => _lendo = false);
  }

  Future<void> _abrir(String dia) async {
    final vez = ++_vez;
    _denovo?.cancel();
    var trechos = <Trecho>[];
    List<Evento>? eventos;
    var faltam = 0;
    String? erro;
    if (mounted && dia != _dia) setState(() => _dia = dia);
    try {
      if (modoDemo) {
        (trechos, eventos) = _demo(dia);
      } else if (_versao! < 2) {
        trechos = Trecho.deLista([for (final v in _antigos) if ('${v['nome']}'.startsWith('$dia/')) v]);
      } else {
        trechos = Trecho.deLista(await _servidor.videosDoDia(dia));
        if (_versao! >= 3) (eventos, faltam) = await _servidor.eventos(dia);
      }
    } on Object catch (e) {
      erro = _motivo(e);
    }
    if (!mounted || vez != _vez) return;
    // o Wi-Fi piscou durante a espera pelos movimentos: a lista fica, e tenta de novo
    if (erro != null && _faltam > 0 && _trechos.isNotEmpty && _trechos.first.nome.startsWith('$dia/')) {
      _denovo = Timer(const Duration(seconds: 15), () => _abrir(dia));
      return;
    }
    setState(() {
      _trechos = trechos;
      _eventos = eventos;
      _faltam = faltam;
      _erro = erro;
    });
    // o servidor ainda está olhando os vídeos: os movimentos vão aparecendo
    if (faltam > 0) _denovo = Timer(const Duration(seconds: 15), () => _abrir(dia));
  }

  static List<String> _diasDemo() {
    final hoje = DateTime.now();
    return [for (var i = 0; i < 5; i++) DateTime(hoje.year, hoje.month, hoje.day - i).toIso8601String().substring(0, 10)];
  }

  /// Um dia de exemplo para os prints.
  static (List<Trecho>, List<Evento>) _demo(String dia) {
    String nome(int s) => '$dia/${relogio(s, segundos: true).replaceAll(':', '-')}.mp4';
    final eventos = [
      for (final (h, m, s, d) in const [(6, 42, 10, 14), (7, 3, 31, 25), (7, 5, 2, 8), (9, 18, 47, 41), (11, 52, 5, 12), (12, 31, 20, 33), (15, 7, 9, 19), (17, 44, 38, 52), (18, 2, 14, 27), (18, 20, 55, 9)])
        Evento(h * 3600 + m * 60 + s, h * 3600 + m * 60 + s + d - 1, video: nome(h * 3600 + m ~/ 5 * 300)),
    ];
    return (
      Trecho.deLista([
        for (var s = 20 * 3600; s >= 0; s -= 300)
          if (s < 13 * 3600 || s >= 14 * 3600) {'nome': nome(s), 'bytes': 17000000 + s % 7 * 400000, 'movimento': eventos.any((e) => e.inicio ~/ 300 == s ~/ 300)},
      ]),
      eventos,
    );
  }

  void _tocar(int i, [Duration pular = Duration.zero, bool soMovimento = false]) {
    if (modoDemo) return;
    Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => TelaPlayer(
                config: widget.config,
                trechos: _trechos,
                eventos: _eventos,
                comClipe: _versao! >= 3,
                inicio: i,
                pular: pular,
                soMovimento: soMovimento)));
  }

  void _irPara(int s, {bool soMovimento = false}) {
    final (i, pular) = trechoEm(_trechos, s);
    _tocar(i, pular, soMovimento);
  }

  Widget _miniatura(String nome, bool tem) {
    const vazio = Center(child: Icon(Icons.play_circle_outline, color: Cores.apagado));
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: ColoredBox(
        color: Cores.elevado,
        child: SizedBox(
          width: 96,
          height: 54,
          child: tem && !modoDemo
              ? Image.network(_servidor.urlMiniatura(nome),
                  headers: _servidor.cabecalhos, excludeFromSemantics: true, fit: BoxFit.cover, cacheWidth: 288, gaplessPlayback: true, errorBuilder: (_, _, _) => vazio)
              : vazio,
        ),
      ),
    );
  }

  Widget _linha({required String nome, required bool miniatura, required String titulo, required String detalhe, bool movimento = false, required VoidCallback aoTocar}) =>
      MergeSemantics(
        child: Semantics(
          button: true,
          child: InkWell(
            onTap: aoTocar,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(children: [
                _miniatura(nome, miniatura),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(titulo, style: const TextStyle(fontSize: 16, fontFeatures: [FontFeature.tabularFigures()])),
                    const SizedBox(height: 2),
                    Text(detalhe, style: const TextStyle(color: Cores.apagado, fontSize: 13)),
                  ]),
                ),
                if (movimento) const Tooltip(message: 'Tem movimento', child: Icon(Icons.directions_walk, color: Cores.ambar)),
              ]),
            ),
          ),
        ),
      );

  Widget _cabecalhoHora(int h) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text('${h.toString().padLeft(2, '0')} h', style: const TextStyle(color: Cores.texto2, fontWeight: FontWeight.w600)),
      );

  /// Do mais novo para o mais antigo, com a hora cheia separando. Montada só enquanto aparece: um dia tem 288 trechos.
  Widget _lista() {
    final itens = <Widget Function()>[];
    int? hora;
    void separar(int s) {
      if (s ~/ 3600 == hora) return;
      final h = hora = s ~/ 3600;
      itens.add(() => _cabecalhoHora(h));
    }

    if (_soMovimento && _eventos != null) {
      final comMiniatura = {for (final t in _trechos) if (t.miniatura) t.nome};
      for (final e in _eventos!.reversed) {
        separar(e.inicio);
        itens.add(() => _linha(
            nome: e.video,
            miniatura: comMiniatura.contains(e.video),
            titulo: relogio(e.inicio, segundos: true),
            detalhe: 'Movimento por ${duracaoEscrita(e.duracao)}',
            aoTocar: () => _irPara((e.inicio - folgaDoEvento).clamp(0, segundosDoDia))));
      }
    } else {
      for (final (i, t) in _trechos.indexed) {
        separar(t.inicio);
        itens.add(() => _linha(
            nome: t.nome,
            miniatura: t.miniatura,
            titulo: relogio(t.inicio),
            detalhe: '${(t.bytes / 1e6).toStringAsFixed(1).replaceAll('.', ',')} MB',
            movimento: t.movimento == true,
            aoTocar: () => _tocar(i)));
      }
    }
    return ListView.builder(padding: const EdgeInsets.only(bottom: 24), itemCount: itens.length, itemBuilder: (_, i) => itens[i]());
  }

  Widget _texto(String t) =>
      Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: Text(t, style: const TextStyle(color: Cores.apagado, height: 1.4)));

  List<Widget> _filtro(List<Evento> eventos) => [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(children: [
            Expanded(
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: [
                  const ButtonSegment(value: false, label: Text('Tudo')),
                  ButtonSegment(value: true, label: Text('Movimento (${eventos.length})')),
                ],
                selected: {_soMovimento},
                onSelectionChanged: (s) => setState(() => _soMovimento = s.first),
              ),
            ),
            if (_soMovimento && eventos.isNotEmpty) ...[
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: () => _irPara((eventos.first.inicio - folgaDoEvento).clamp(0, segundosDoDia), soMovimento: true),
                icon: const Icon(Icons.fast_forward, size: 18, color: Cores.noAmbar),
                label: const Text('Ver todos'),
              ),
            ],
          ]),
        ),
        if (_faltam > 0) _texto('Procurando movimento: ${_faltam == 1 ? 'falta 1 vídeo' : 'faltam $_faltam vídeos'} deste dia.'),
        if (_soMovimento && eventos.isEmpty && _faltam == 0)
          _texto(_procura
              ? 'Nenhum movimento neste dia. Se faltou algum, aumente a sensibilidade em Meu servidor.'
              : 'O servidor não está procurando movimento. Ligue em Meu servidor.'),
      ];

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Gravações do servidor'), actions: [
          IconButton(tooltip: 'Atualizar a lista', icon: const Icon(Icons.refresh), onPressed: _lendo ? null : _ler),
          const SizedBox(width: 8),
        ]),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (_lendo) const LinearProgressIndicator(),
                if (_erro != null)
                  Padding(padding: const EdgeInsets.all(16), child: Text(_erro!, style: const TextStyle(color: Cores.gravando))),
                if (!_lendo && _erro == null && _dias.isEmpty) _texto('Ainda não há nada gravado.'),
                if (_versao == 2) _texto('Para ver onde teve movimento, atualize o gravador no servidor.'),
                if (_versao != null && _versao! < 2)
                  _texto('O gravador deste servidor é antigo: só mostra as últimas horas. Atualize o gravador nele.'),
                if (_dias.isNotEmpty)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Row(children: [
                      for (final d in _dias)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(label: Text(rotuloDoDia(d, DateTime.now())), selected: d == _dia, onSelected: (_) => _abrir(d)),
                        ),
                    ]),
                  ),
                if (_trechos.isNotEmpty) ...[
                  BarraDoDia(trechos: _trechos, eventos: _eventos, onIr: modoDemo ? null : _irPara),
                  if (_eventos case final eventos?) ..._filtro(eventos),
                ],
                Expanded(child: _lista()),
              ]),
            ),
          ),
        ),
      );
}
