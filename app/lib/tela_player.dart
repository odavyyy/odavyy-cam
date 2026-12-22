import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'barra_do_dia.dart';
import 'config.dart';
import 'salvar.dart';
import 'servidor.dart';
import 'tema.dart';
import 'trechos.dart';

/// Toca as gravações direto do servidor como se o dia fosse um vídeo só.
class TelaPlayer extends StatefulWidget {
  const TelaPlayer({
    super.key,
    required this.config,
    required this.trechos,
    required this.inicio,
    this.eventos,
    this.comClipe = false,
    this.pular = Duration.zero,
    this.soMovimento = false,
  });
  final Config config;

  /// Os trechos do dia, do mais novo para o mais antigo.
  final List<Trecho> trechos;
  final int inicio;

  /// Nulo se o servidor não procura movimento.
  final List<Evento>? eventos;

  /// O servidor sabe cortar um pedaço do dia.
  final bool comClipe;

  /// Ponto do primeiro trecho em que começar.
  final Duration pular;

  /// Pular direto de um movimento para o outro.
  final bool soMovimento;

  @override
  State<TelaPlayer> createState() => _TelaPlayerState();
}

class _TelaPlayerState extends State<TelaPlayer> {
  static const _velocidades = [0.5, 1.0, 2.0, 4.0, 8.0];

  final _player = Player();
  late final _video = VideoController(_player);
  final _zoom = TransformationController();
  late int _i = widget.inicio;
  late int _agora = _trecho.inicio + widget.pular.inSeconds;
  late bool _soMovimento = widget.soMovimento;
  double _velocidade = 1;
  bool _tocando = true, _salvando = false, _cheia = false;
  (int, int)? _clipe;
  DateTime _salto = DateTime.now();

  /// Onde o vídeo que está abrindo vai começar. Nulo quando já está tocando.
  Duration? _abrindo;
  final _ouvintes = <StreamSubscription<Object?>>[];

  ServidorGravacao get _servidor => ServidorGravacao(widget.config.servidorHost, widget.config.servidorCodigo);
  Trecho get _trecho => widget.trechos[_i];
  String get _dia => _trecho.nome.split('/').first;
  List<Evento> get _eventos => widget.eventos ?? const [];

  @override
  void initState() {
    super.initState();
    _video; // cria o controlador antes de abrir o vídeo
    _ouvintes
      ..add(_player.stream.completed.listen((acabou) {
        if (acabou) _acabouTrecho();
      }))
      ..add(_player.stream.playing.listen((sim) => setState(() => _tocando = sim)))
      ..add(_player.stream.position.listen(_andou));
    _tocar(_i, widget.pular);
  }

  @override
  void dispose() {
    for (final o in _ouvintes) {
      o.cancel();
    }
    if (_cheia) _barrasDoSistema(false);
    _zoom.dispose();
    _player.dispose();
    super.dispose();
  }

  void _tocar(int i, [Duration pular = Duration.zero]) {
    setState(() {
      _i = i;
      _agora = _trecho.inicio + pular.inSeconds;
    });
    _salto = DateTime.now();
    _abrindo = pular;
    _player.open(Media(_servidor.urlVideo(_trecho.nome), httpHeaders: _servidor.cabecalhos, start: pular));
  }

  void _andou(Duration p) {
    if (_abrindo case final alvo?) {
      // enquanto procura o ponto, o player diz que está no começo do arquivo
      if (p == Duration.zero || p + const Duration(seconds: 8) < alvo) return;
      setState(() => _abrindo = null);
    }
    // logo depois de um salto ainda chega a posição antiga
    if (DateTime.now().difference(_salto) < const Duration(milliseconds: 700)) return;
    final agora = (_trecho.inicio + p.inSeconds).clamp(0, segundosDoDia - 1);
    if (agora == _agora) return;
    setState(() => _agora = agora);
    if (_soMovimento && _tocando) _pularParado(agora);
  }

  void _pularParado(int agora) {
    final alvo = pularPara(_eventos, agora);
    if (alvo == null) return;
    if (alvo >= 0) return _irPara(alvo);
    _player.pause();
    setState(() => _soMovimento = false);
    _avisar('Acabaram os movimentos deste dia.');
  }

  void _acabouTrecho() {
    _abrindo = null;
    if (_soMovimento) {
      final alvo = pularPara(_eventos, _trecho.fim);
      if (alvo != null) return _pularParado(_trecho.fim);
    }
    if (_i > 0) _tocar(_i - 1);
  }

  void _irPara(int segundo, {bool voltando = false}) {
    final (i, pular) = trechoEm(widget.trechos, segundo.clamp(0, segundosDoDia - 1), voltando: voltando);
    // ainda abrindo: o player ignoraria o salto, então abre de novo já no ponto certo
    if (i != _i || _abrindo != null) return _tocar(i, pular);
    _salto = DateTime.now();
    setState(() => _agora = _trecho.inicio + pular.inSeconds);
    _player.seek(pular);
  }

  void _andar(int segundos) => _irPara(_agora + segundos, voltando: segundos < 0);

  /// O próximo movimento; em servidor que não procura movimento, o próximo trecho.
  VoidCallback? _vizinho({required bool depois}) {
    if (widget.eventos == null) {
      final i = _i + (depois ? -1 : 1);
      return i < 0 || i >= widget.trechos.length ? null : () => _tocar(i);
    }
    final e = depois ? eventoDepois(_eventos, _agora) : eventoAntes(_eventos, _agora);
    return e == null ? null : () => _irPara(e.inicio - folgaDoEvento);
  }

  void _acelerar(double v) {
    setState(() => _velocidade = v);
    _player.setRate(v);
  }

  void _barrasDoSistema(bool esconder) {
    if (!Platform.isAndroid) return;
    SystemChrome.setEnabledSystemUIMode(esconder ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(
        esconder ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight] : DeviceOrientation.values);
  }

  void _telaCheia(bool sim) {
    setState(() => _cheia = sim);
    _barrasDoSistema(sim);
  }

  void _avisar(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(texto)));
  }

  Future<void> _salvar(String tipo, String nome, Future<void> Function(File destino) escrever, String oque) async {
    setState(() => _salvando = true);
    try {
      _avisar('$oque em ${await salvarNoAparelho(widget.config, tipo, nome, escrever)}');
      if (tipo == 'Videos') _clipe = null;
    } on Object catch (e) {
      _avisar('Não consegui salvar: ${'$e'.replaceFirst('Exception: ', '')}');
    }
    if (mounted) setState(() => _salvando = false);
  }

  String _hora(int s) => relogio(s, segundos: true).replaceAll(':', '-');

  Future<void> _foto() async {
    final quando = _agora;
    final imagem = await _player.screenshot();
    if (!mounted) return;
    if (imagem == null) return _avisar('Não há imagem para salvar.');
    await _salvar('Pictures', 'servidor_${_dia}_${_hora(quando)}.jpg', (f) => f.writeAsBytes(imagem), 'Foto salva');
  }

  Future<void> _baixarTrecho() => _salvar('Videos', 'servidor_${_trecho.nome.replaceAll('/', '_')}',
      (f) => _servidor.baixar(_trecho.nome, f), 'Vídeo salvo');

  Future<void> _salvarClipe() {
    final (de, ate) = _clipe!;
    final dia = _dia;
    return _salvar('Videos', 'clipe_${dia}_${_hora(de)}_a_${_hora(ate)}.mp4', (f) => _servidor.baixarClipe(dia, de, ate, f), 'Clipe salvo');
  }

  /// Já começa com uma boa sugestão: o movimento que está na tela, ou um minuto em volta de agora.
  void _abrirClipe() {
    _soMovimento = false; // senão o vídeo pularia para longe enquanto se escolhe o corte
    for (final e in _eventos) {
      if (_agora < e.inicio - 10 || _agora > e.fim + 10) continue;
      return setState(() => _clipe = ((e.inicio - 5).clamp(0, segundosDoDia), (e.fim + 5).clamp(0, segundosDoDia)));
    }
    setState(() => _clipe = ((_agora - 10).clamp(0, segundosDoDia - 60), (_agora + 50).clamp(60, segundosDoDia)));
  }

  /// Marcar o começo depois do fim (ou o contrário) empurra a outra ponta, em vez de dar erro.
  void _marcar({required bool comeco}) => setState(() {
        final (de, ate) = _clipe!;
        _clipe = comeco ? (_agora, ate > _agora ? ate : _agora + 30) : (de < _agora ? de : (_agora - 30).clamp(0, _agora), _agora < 1 ? 1 : _agora);
      });

  Widget _botao(IconData icone, String dica, VoidCallback? aoTocar, {double tamanho = 26}) =>
      IconButton(tooltip: dica, iconSize: tamanho, icon: Icon(icone), color: Cores.texto, disabledColor: const Color(0xFF4A4D52), onPressed: aoTocar);

  Widget _transporte() {
    final oque = widget.eventos == null ? 'Vídeo' : 'Movimento';
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      _botao(Icons.skip_previous, '$oque anterior (P)', _vizinho(depois: false)),
      _botao(Icons.replay_10, 'Voltar 10 segundos (←)', () => _andar(-10)),
      const SizedBox(width: 4),
      IconButton.filled(
        tooltip: _tocando ? 'Pausar (espaço)' : 'Tocar (espaço)',
        iconSize: 32,
        style: IconButton.styleFrom(minimumSize: const Size(56, 56)),
        icon: Icon(_tocando ? Icons.pause : Icons.play_arrow, color: Cores.noAmbar),
        onPressed: _player.playOrPause,
      ),
      const SizedBox(width: 4),
      _botao(Icons.forward_10, 'Avançar 10 segundos (→)', () => _andar(10)),
      _botao(Icons.skip_next, 'Próximo ${oque.toLowerCase()} (N)', _vizinho(depois: true)),
    ]);
  }

  String _escrita(double v) => '${v == v.roundToDouble() ? v.toInt() : '$v'.replaceAll('.', ',')}x';

  Widget _opcoes() => Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 4, children: [
        MergeSemantics(
          child: Semantics(
            button: true,
            child: PopupMenuButton<double>(
              tooltip: 'Velocidade (+ e -)',
              initialValue: _velocidade,
              color: Cores.elevado,
              onSelected: _acelerar,
              itemBuilder: (_) => [for (final v in _velocidades) PopupMenuItem(value: v, child: Text(_escrita(v)))],
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(border: Border.all(color: Cores.linha), borderRadius: BorderRadius.circular(8)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.speed, size: 18),
                  const SizedBox(width: 8),
                  Text(_escrita(_velocidade), style: TextStyle(color: _velocidade == 1 ? Cores.texto : Cores.ambar)),
                ]),
              ),
            ),
          ),
        ),
        if (_eventos.isNotEmpty)
          FilterChip(
            label: const Text('Só movimento'),
            tooltip: 'Pula as partes paradas',
            selected: _soMovimento,
            onSelected: (v) {
              setState(() => _soMovimento = v);
              if (v) _pularParado(_agora);
            },
          ),
        if (widget.comClipe)
          OutlinedButton.icon(
              onPressed: _salvando ? null : _abrirClipe, icon: const Icon(Icons.content_cut, size: 18), label: const Text('Salvar um pedaço')),
        _botao(Icons.photo_camera_outlined, 'Salvar foto', _salvando ? null : _foto, tamanho: 22),
        _salvando
            ? const Padding(
                padding: EdgeInsets.all(10), child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)))
            : _botao(Icons.download_outlined, 'Baixar este vídeo inteiro', _baixarTrecho, tamanho: 22),
      ]);

  Widget _painelClipe((int, int) clipe) {
    final (de, ate) = clipe;
    final longo = ate - de > 3600;
    Widget ponta(String rotulo, int s, String acao, bool comeco) => Expanded(
          child: Column(children: [
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => _irPara(comeco ? s : s - 3),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Column(children: [
                  Text(rotulo, style: const TextStyle(color: Cores.apagado, fontSize: 12)),
                  Text(relogio(s, segundos: true), style: const TextStyle(fontSize: 18, fontFeatures: [FontFeature.tabularFigures()])),
                ]),
              ),
            ),
            const SizedBox(height: 4),
            OutlinedButton(onPressed: _salvando ? null : () => _marcar(comeco: comeco), child: Text(acao)),
          ]),
        );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Column(children: [
        Row(children: [ponta('De', de, 'Começa aqui', true), const SizedBox(width: 12), ponta('Até', ate, 'Termina aqui', false)]),
        const SizedBox(height: 12),
        if (longo) const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('O máximo é 1 hora.', style: TextStyle(color: Cores.gravando))),
        Row(children: [
          TextButton(onPressed: _salvando ? null : () => setState(() => _clipe = null), child: const Text('Cancelar')),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton(
              onPressed: _salvando || longo ? null : _salvarClipe,
              child: Text(_salvando ? 'Salvando…' : 'Salvar ${duracaoEscrita(ate - de)}'),
            ),
          ),
        ]),
      ]),
    );
  }

  KeyEventResult _tecla(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final t = e.logicalKey;
    void velocidade(int passo) => _acelerar(_velocidades[(_velocidades.indexOf(_velocidade) + passo).clamp(0, _velocidades.length - 1)]);
    final VoidCallback? acao = switch (t) {
      LogicalKeyboardKey.space => _player.playOrPause,
      LogicalKeyboardKey.arrowLeft => () => _andar(-10),
      LogicalKeyboardKey.arrowRight => () => _andar(10),
      LogicalKeyboardKey.keyN => _vizinho(depois: true),
      LogicalKeyboardKey.keyP => _vizinho(depois: false),
      LogicalKeyboardKey.equal || LogicalKeyboardKey.add || LogicalKeyboardKey.numpadAdd => () => velocidade(1),
      LogicalKeyboardKey.minus || LogicalKeyboardKey.numpadSubtract => () => velocidade(-1),
      LogicalKeyboardKey.keyF || LogicalKeyboardKey.f11 => () => _telaCheia(!_cheia),
      LogicalKeyboardKey.escape when _cheia => () => _telaCheia(false),
      _ => null,
    };
    if (acao == null) return KeyEventResult.ignored;
    // segurar a tecla só faz sentido para andar no vídeo
    if (e is KeyDownEvent || t == LogicalKeyboardKey.arrowLeft || t == LogicalKeyboardKey.arrowRight) acao();
    return KeyEventResult.handled;
  }

  Widget _imagem() => Stack(fit: StackFit.expand, children: [
        GestureDetector(
          onTap: _player.playOrPause,
          onDoubleTap: () => _telaCheia(!_cheia),
          child: ColoredBox(
            color: Colors.black,
            child: InteractiveViewer(transformationController: _zoom, maxScale: 6, child: Video(controller: _video, controls: NoVideoControls)),
          ),
        ),
        if (_abrindo != null) const IgnorePointer(child: Center(child: CircularProgressIndicator())),
        Positioned(
          right: 8,
          bottom: 8,
          child: IconButton(
            style: IconButton.styleFrom(backgroundColor: const Color(0xB3000000)),
            tooltip: _cheia ? 'Sair da tela cheia (F)' : 'Tela cheia (F)',
            icon: Icon(_cheia ? Icons.fullscreen_exit : Icons.fullscreen, color: Cores.texto),
            onPressed: () => _telaCheia(!_cheia),
          ),
        ),
      ]);

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_cheia,
        onPopInvokedWithResult: (saiu, _) {
          if (!saiu && _cheia) _telaCheia(false);
        },
        child: Focus(
          autofocus: true,
          onKeyEvent: _tecla,
          child: Scaffold(
            backgroundColor: _cheia ? Colors.black : null,
            appBar: _cheia ? null : AppBar(title: Text('${rotuloDoDia(_dia, DateTime.now())} às ${relogio(_agora)}')),
            body: SafeArea(
              child: Column(children: [
                Expanded(child: _imagem()),
                if (!_cheia) ...[
                  BarraDoDia(trechos: widget.trechos, eventos: widget.eventos, selecao: _clipe, agora: _agora, onIr: _irPara),
                  const SizedBox(height: 4),
                  _transporte(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: _clipe == null ? _opcoes() : _painelClipe(_clipe!),
                  ),
                ],
              ]),
            ),
          ),
        ),
      );
}
