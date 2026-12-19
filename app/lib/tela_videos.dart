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

/// Cada trecho do gravador tem 5 minutos.
const _trecho = 300, _dia24h = 86400;

/// Segundo do dia em que o trecho começa.
int segundoDo(String nome) {
  final h = nome.split('/').last.replaceFirst('.mp4', '').split('-').map(int.parse).toList();
  return h[0] * 3600 + h[1] * 60 + h[2];
}

/// Qual trecho tem o segundo [s] do dia, e quanto pular dentro dele. [videos] vem do mais novo para o mais antigo.
/// Caindo num buraco, vai para o que foi gravado em seguida.
(int, Duration) trechoEm(List<String> videos, int s) {
  for (var i = 0; i < videos.length; i++) {
    final dentro = s - segundoDo(videos[i]);
    if (dentro < 0) continue;
    if (dentro < _trecho) return (i, Duration(seconds: dentro));
    return (i > 0 ? i - 1 : 0, Duration.zero);
  }
  return (videos.length - 1, Duration.zero);
}

String _relogio(int s) => '${(s ~/ 3600).toString().padLeft(2, '0')}:${(s ~/ 60 % 60).toString().padLeft(2, '0')}';

/// O dia inteiro numa linha, de 0h a 24h: o que foi gravado fica aceso. Tocar ou arrastar escolhe a hora.
class BarraDoDia extends StatefulWidget {
  const BarraDoDia({super.key, required this.videos, required this.onIr, this.agora});
  final List<String> videos;
  final ValueChanged<int>? onIr;

  /// Onde o vídeo está, em segundos do dia.
  final int? agora;

  @override
  State<BarraDoDia> createState() => _BarraDoDiaState();
}

class _BarraDoDiaState extends State<BarraDoDia> {
  int? _arrasto;

  @override
  Widget build(BuildContext context) {
    final inicios = [for (final v in widget.videos) segundoDo(v)];
    final s = _arrasto ?? widget.agora;
    final vazio = s != null && !inicios.any((i) => s >= i && s < i + _trecho);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: LayoutBuilder(builder: (context, c) {
        int em(double x) => (x / c.maxWidth * _dia24h).clamp(0, _dia24h - 1).toInt();
        void mover(double x) => setState(() => _arrasto = em(x));
        void soltar() {
          final alvo = _arrasto;
          setState(() => _arrasto = null);
          if (alvo != null) widget.onIr?.call(alvo);
        }

        return Semantics(
          slider: true,
          label: 'Barra do dia',
          value: s == null ? '' : _relogio(s),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => widget.onIr?.call(em(d.localPosition.dx)),
            onHorizontalDragStart: (d) => mover(d.localPosition.dx),
            onHorizontalDragUpdate: (d) => mover(d.localPosition.dx),
            onHorizontalDragEnd: (_) => soltar(),
            onHorizontalDragCancel: () => setState(() => _arrasto = null),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(s == null ? 'Arraste até a hora' : '${_relogio(s)}${vazio ? ' · sem gravação' : ''}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: _arrasto != null ? Cores.ambar : Cores.texto2,
                      fontSize: 13,
                      fontFeatures: const [FontFeature.tabularFigures()])),
              const SizedBox(height: 4),
              CustomPaint(size: const Size.fromHeight(24), painter: _PinturaDoDia(inicios, s)),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                for (final h in const ['0h', '6h', '12h', '18h', '24h']) Text(h, style: const TextStyle(color: Cores.apagado, fontSize: 11)),
              ]),
            ]),
          ),
        );
      }),
    );
  }
}

class _PinturaDoDia extends CustomPainter {
  _PinturaDoDia(this.inicios, this.cursor);
  final List<int> inicios;
  final int? cursor;

  @override
  void paint(Canvas canvas, Size size) {
    double x(int s) => s / _dia24h * size.width;
    final fundo = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(6));
    canvas
      ..drawRRect(fundo, Paint()..color = Cores.elevado)
      ..save()
      ..clipRRect(fundo);
    final gravado = Paint()..color = Cores.ambar.withValues(alpha: 0.6);
    for (final i in inicios) {
      // um pouco mais largo para os trechos vizinhos não deixarem frestas
      canvas.drawRect(Rect.fromLTRB(x(i), 0, x(i + _trecho) + 0.5, size.height), gravado);
    }
    canvas.restore();
    if (cursor != null) {
      canvas.drawRect(Rect.fromLTWH((x(cursor!) - 1).clamp(0, size.width - 2), -2, 2, size.height + 4), Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(_PinturaDoDia outra) => outra.cursor != cursor || outra.inicios.length != inicios.length;
}

/// As gravações do servidor, por dia e horário. Tocar abre sem baixar.
class TelaVideos extends StatefulWidget {
  const TelaVideos({super.key, required this.config, this.atual});
  final Config config;

  /// Gravador atual: lista todos os dias. Sem informar, a tela pergunta ao servidor.
  final bool? atual;

  @override
  State<TelaVideos> createState() => _TelaVideosState();
}

class _TelaVideosState extends State<TelaVideos> {
  List<String> _dias = [];
  late bool? _atual = widget.atual;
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
      } else if (_atual ??= ((await comServidor(widget.config, (s) => s.estado()))['versao'] as num? ?? 0) >= 2) {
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
          : _atual == true
              ? await _servidor.videosDoDia(dia)
              : [for (final v in _antigos) if ('${v['nome']}'.startsWith('$dia/')) v];
      _erro = null;
    } on Object catch (e) {
      _videos = [];
      _erro = '$e'.replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() {});
  }

  List<String> get _nomes => [for (final v in _videos) '${v['nome']}'];

  void _abrirPlayer(int i, [Duration pular = Duration.zero]) => Navigator.push(context,
      MaterialPageRoute(builder: (_) => TelaPlayer(config: widget.config, videos: _nomes, inicio: i, pular: pular)));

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
        onTap: modoDemo ? null : () => _abrirPlayer(i),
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
                if (_atual == false)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text('O gravador deste servidor é antigo: só mostra as últimas horas. '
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
                if (_videos.isNotEmpty)
                  BarraDoDia(
                    videos: _nomes,
                    onIr: modoDemo
                        ? null
                        : (s) {
                            final (i, pular) = trechoEm(_nomes, s);
                            _abrirPlayer(i, pular);
                          },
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
  const TelaPlayer({super.key, required this.config, required this.videos, required this.inicio, this.pular = Duration.zero});
  final Config config;

  /// Os trechos do dia, do mais novo para o mais antigo.
  final List<String> videos;
  final int inicio;

  /// Ponto do primeiro trecho em que começar.
  final Duration pular;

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
    _tocar(_i, widget.pular);
  }

  void _tocar(int i, [Duration pular = Duration.zero]) {
    setState(() => _i = i);
    _player.open(Media(_servidor.urlVideo(_nome), httpHeaders: _servidor.cabecalhos, start: pular));
  }

  void _irPara(int segundo) {
    final (i, pular) = trechoEm(widget.videos, segundo);
    i == _i ? _player.seek(pular) : _tocar(i, pular);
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
          StreamBuilder<Duration>(
            stream: _player.stream.position,
            builder: (_, p) => BarraDoDia(
                videos: widget.videos, agora: (segundoDo(_nome) + (p.data?.inSeconds ?? 0)).clamp(0, _dia24h - 1), onIr: _irPara),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(
                onPressed: _i + 1 < widget.videos.length ? () => _tocar(_i + 1) : null,
                icon: const Icon(Icons.skip_previous),
                label: const Text('Anterior'),
              ),
              OutlinedButton.icon(
                onPressed: _i > 0 ? () => _tocar(_i - 1) : null,
                icon: const Icon(Icons.skip_next),
                label: const Text('Próximo'),
              ),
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
