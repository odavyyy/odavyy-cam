import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path_provider/path_provider.dart';

import 'config.dart';
import 'demo.dart';
import 'servidor.dart';
import 'tema.dart';

/// "2026-12-13/14-35-00.mp4" → "14:35"; o segundo valor é a hora cheia, "14".
(String, String) horaDo(String nome) {
  final h = nome.split('/').last.replaceFirst('.mp4', '').split('-');
  return ('${h[0]}:${h[1]}', h[0]);
}

String rotuloDoDia(String dia, DateTime hoje) {
  final d = DateTime.tryParse(dia);
  if (d == null) return dia;
  final atras = DateTime(hoje.year, hoje.month, hoje.day).difference(d).inDays;
  if (atras == 0) return 'Hoje';
  if (atras == 1) return 'Ontem';
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
}

/// As gravações do servidor, por dia e horário. Tocar abre sem baixar.
class TelaVideos extends StatefulWidget {
  const TelaVideos({super.key, required this.config, required this.atual});
  final Config config;

  /// Gravador atual: lista todos os dias e deixa avançar o vídeo.
  final bool atual;

  @override
  State<TelaVideos> createState() => _TelaVideosState();
}

class _TelaVideosState extends State<TelaVideos> {
  List<String> _dias = [];
  String? _dia, _erro;
  List<Map<String, dynamic>> _videos = [], _antigos = [];
  bool _lendo = true;

  ServidorGravacao get _servidor => ServidorGravacao(widget.config.servidorHost, widget.config.servidorCodigo);

  @override
  void initState() {
    super.initState();
    _ler();
  }

  Future<void> _ler() async {
    setState(() => _lendo = true);
    try {
      if (modoDemo) {
        _dias = ['2026-12-13', '2026-12-12'];
      } else if (widget.atual) {
        _dias = [for (final d in await _servidor.dias()) d['dia'] as String];
      } else {
        _antigos = await _servidor.videos();
        _dias = {for (final v in _antigos) '${v['nome']}'.split('/').first}.toList();
      }
      _erro = null;
      if (_dias.isNotEmpty) await _abrir(_dias.contains(_dia) ? _dia! : _dias.first);
    } on Object catch (e) {
      _erro = '$e'.replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _lendo = false);
  }

  Future<void> _abrir(String dia) async {
    _dia = dia;
    try {
      _videos = modoDemo
          ? [for (final h in ['21-20-00', '21-15-00', '21-10-00', '20-55-00']) {'nome': '$dia/$h.mp4', 'bytes': 21400000}]
          : widget.atual
              ? await _servidor.videosDoDia(dia)
              : [for (final v in _antigos) if ('${v['nome']}'.startsWith('$dia/')) v];
      _erro = null;
    } on Object catch (e) {
      _videos = [];
      _erro = '$e'.replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() {});
  }

  List<Widget> _porHora() {
    final filhos = <Widget>[];
    String? hora;
    for (final (i, v) in _videos.indexed) {
      final (relogio, h) = horaDo('${v['nome']}');
      if (h != hora) {
        hora = h;
        filhos.add(Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text('$h h', style: const TextStyle(color: Cores.ambar, fontWeight: FontWeight.w600)),
        ));
      }
      filhos.add(ListTile(
        leading: const Icon(Icons.play_circle_outline),
        title: Text(relogio, style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
        trailing: Text('${((v['bytes'] as num) / 1e6).toStringAsFixed(1)} MB', style: const TextStyle(color: Cores.apagado)),
        onTap: modoDemo
            ? null
            : () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => TelaPlayer(config: widget.config, videos: [for (final v in _videos) '${v['nome']}'], inicio: i))),
      ));
    }
    return filhos;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Gravações do servidor'), actions: [
          IconButton(tooltip: 'Atualizar a lista', icon: const Icon(Icons.refresh), onPressed: _lendo ? null : _ler),
          const SizedBox(width: 8),
        ]),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (_lendo) const LinearProgressIndicator(),
                if (_erro != null)
                  Padding(padding: const EdgeInsets.all(16), child: Text(_erro!, style: const TextStyle(color: Cores.gravando))),
                if (!_lendo && _erro == null && _dias.isEmpty)
                  const Padding(padding: EdgeInsets.all(16), child: Text('Ainda não há nada gravado.')),
                if (!widget.atual)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text('O gravador deste servidor é antigo: só mostra as últimas horas e não deixa avançar o vídeo. '
                        'Atualize o gravador nele.', style: TextStyle(color: Cores.apagado)),
                  ),
                if (_dias.isNotEmpty)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Row(children: [
                      for (final d in _dias)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                              label: Text(rotuloDoDia(d, DateTime.now())), selected: d == _dia, onSelected: (_) => _abrir(d)),
                        ),
                    ]),
                  ),
                Expanded(child: ListView(padding: const EdgeInsets.only(bottom: 24), children: _porHora())),
              ]),
            ),
          ),
        ),
      );
}

/// Toca um trecho direto do servidor e segue para o próximo quando termina.
class TelaPlayer extends StatefulWidget {
  const TelaPlayer({super.key, required this.config, required this.videos, required this.inicio});
  final Config config;

  /// Os trechos do dia, do mais novo para o mais antigo.
  final List<String> videos;
  final int inicio;

  @override
  State<TelaPlayer> createState() => _TelaPlayerState();
}

class _TelaPlayerState extends State<TelaPlayer> {
  final _player = Player();
  late final _video = VideoController(_player);
  late int _i = widget.inicio;
  StreamSubscription<bool>? _fim;
  bool _baixando = false;

  ServidorGravacao get _servidor => ServidorGravacao(widget.config.servidorHost, widget.config.servidorCodigo);
  String get _nome => widget.videos[_i];

  @override
  void initState() {
    super.initState();
    _video; // cria o controlador antes de abrir o vídeo
    _fim = _player.stream.completed.listen((acabou) {
      if (acabou && _i > 0) _tocar(_i - 1);
    });
    _tocar(_i);
  }

  void _tocar(int i) {
    setState(() => _i = i);
    _player.open(Media(_servidor.urlVideo(_nome), httpHeaders: _servidor.cabecalhos));
  }

  @override
  void dispose() {
    _fim?.cancel();
    _player.dispose();
    super.dispose();
  }

  Future<void> _baixar() async {
    setState(() => _baixando = true);
    String aviso;
    try {
      final arquivo = 'servidor_${_nome.replaceAll('/', '_')}';
      if (Platform.isAndroid) {
        final temp = File('${(await getTemporaryDirectory()).path}/$arquivo');
        await _servidor.baixar(_nome, temp);
        await Gal.putVideo(temp.path, album: 'Camera');
        await temp.delete();
        aviso = 'Vídeo salvo na galeria, álbum Camera';
      } else {
        final pasta = await Directory(widget.config.pastaDe('Videos')).create(recursive: true);
        await _servidor.baixar(_nome, File('${pasta.path}\\$arquivo'));
        aviso = 'Vídeo salvo em ${pasta.path}';
      }
    } on Object catch (e) {
      aviso = 'Não consegui baixar: ${'$e'.replaceFirst('Exception: ', '')}';
    }
    if (!mounted) return;
    setState(() => _baixando = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(aviso)));
  }

  @override
  Widget build(BuildContext context) {
    final dia = _nome.split('/').first;
    return Scaffold(
      appBar: AppBar(title: Text('${rotuloDoDia(dia, DateTime.now())} às ${horaDo(_nome).$1}')),
      body: SafeArea(
        child: Column(children: [
          Expanded(child: ColoredBox(color: Colors.black, child: Video(controller: _video))),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              OutlinedButton.icon(
                onPressed: _i + 1 < widget.videos.length ? () => _tocar(_i + 1) : null,
                icon: const Icon(Icons.skip_previous),
                label: const Text('Anterior'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _i > 0 ? () => _tocar(_i - 1) : null,
                icon: const Icon(Icons.skip_next),
                label: const Text('Próximo'),
              ),
              const SizedBox(width: 8),
              _baixando
                  ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2))
                  : IconButton(tooltip: 'Baixar para este aparelho', icon: const Icon(Icons.download_outlined), onPressed: _baixar),
            ]),
          ),
        ]),
      ),
    );
  }
}
