import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'ajustes.dart';
import 'atualizacao.dart';
import 'camera.dart';
import 'config.dart';
import 'demo.dart';
import 'extras.dart';
import 'gravacoes.dart';
import 'marca.dart';
import 'painel.dart';
import 'posicoes.dart';
import 'piloto.dart';
import 'ptz.dart';
import 'tela_rotina.dart';
import 'tela_videos.dart';
import 'tema.dart';

/// Ao vivo: uma lente em destaque, as outras embaixo, controles ao lado (ou abaixo, no celular).
class TelaAoVivo extends StatefulWidget {
  const TelaAoVivo({super.key, required this.config});
  final Config config;

  @override
  State<TelaAoVivo> createState() => _TelaAoVivoState();
}

class _TelaAoVivoState extends State<TelaAoVivo> with WidgetsBindingObserver {
  late final Config _config = widget.config;
  List<Camera> _cameras = [];
  ControlePtz? _ptz;
  late bool _hd = _config.hd;
  int _destaque = 0;
  bool _cheia = false;
  bool _solto = false;
  Piloto? _piloto;
  final _situacao = ValueNotifier('');
  Timer? _relogio;

  static final _teclas = <LogicalKeyboardKey, String>{
    LogicalKeyboardKey.arrowUp: 'DirectionUp',
    LogicalKeyboardKey.arrowDown: 'DirectionDown',
    LogicalKeyboardKey.arrowLeft: 'DirectionLeft',
    LogicalKeyboardKey.arrowRight: 'DirectionRight',
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _relogio = Timer.periodic(const Duration(seconds: 5), (_) => _automatico());
    if (_config.completa) {
      _ligar();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _ajustes());
    }
  }

  void _ligar() {
    _ptz?.fechar();
    _ptz = modoDemo ? null : ControlePtz(_config);
    _novoPiloto();
    for (final c in _cameras) {
      c.dispose();
    }
    _cameras = [
      for (final (i, l) in _config.lentes.indexed) Camera(canal: i, nome: l.nome, movel: l.movel)..aoAvisar = _avisar,
    ];
    _destaque = _destaque.clamp(0, _cameras.length - 1);
    for (final c in _cameras) {
      c.ligar(_config, hd: _hd);
    }
    setState(() {});
  }

  Future<void> _ajustes() async {
    // solta a câmera enquanto se mexe nos ajustes
    for (final c in _cameras) {
      await c.desligar();
    }
    if (!mounted) return;
    await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => TelaAjustes(config: _config)));
    if (mounted && _config.completa) _ligar();
  }

  void _novoPiloto() {
    final ptz = _ptz;
    _piloto?.encerrar();
    _piloto = ptz == null ? null : Piloto(ptz, _config.rotina, DateTime.now());
    _situacao.value = _piloto?.situacao(DateTime.now()) ?? '';
  }

  Future<void> _automatico() async {
    final piloto = _piloto;
    if (piloto == null) return;
    await piloto.passo(DateTime.now());
    if (mounted && piloto == _piloto) _situacao.value = piloto.situacao(DateTime.now());
  }

  Future<void> _rotina() async {
    final testar = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => TelaRotina(config: _config)));
    if (!mounted) return;
    _novoPiloto();
    // no teste, a tela mostra a lente que se mexe
    setState(() {
      if (testar == true) _destaque = _cameras.indexWhere((c) => c.movel).clamp(0, _cameras.length - 1);
    });
    if (testar == true) {
      await _piloto?.testar((texto) {
        if (!mounted) return;
        _situacao.value = texto;
        _avisar(texto);
      });
    }
  }

  /// Solta as lentes para o vídeo das gravações rodar leve. Gravando neste aparelho, elas continuam.
  /// Um toque para assistir: com servidor configurado, vai direto para os vídeos dele.
  Future<void> _verGravacoes() => _gravacoes(
      _config.servidorHost.isEmpty ? TelaGravacoes(config: _config) : TelaVideos(config: _config));

  Future<void> _gravacoes([Widget? tela]) async {
    final soltar = _cameras.every((c) => c.gravandoEm == null);
    if (soltar) {
      for (final c in _cameras) {
        await c.desligar();
      }
    }
    if (!mounted) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => tela ?? TelaGravacoes(config: _config)));
    if (mounted && soltar && _config.completa) _ligar();
  }

  /// No celular, sair do app libera a câmera (ela aguenta poucas conexões).
  @override
  void didChangeAppLifecycleState(AppLifecycleState estado) {
    if (!Platform.isAndroid || !_config.completa) return;
    if (estado == AppLifecycleState.paused && !_solto) {
      _solto = true;
      _ptz?.fechar();
      _ptz = null;
      _piloto?.encerrar();
      _piloto = null;
      for (final c in _cameras) {
        c.desligar();
      }
    } else if (estado == AppLifecycleState.resumed && _solto) {
      _solto = false;
      _ligar();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _relogio?.cancel();
    _piloto?.encerrar();
    _situacao.dispose();
    _ptz?.fechar();
    for (final c in _cameras) {
      c.dispose();
    }
    super.dispose();
  }

  void _avisar(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(texto)));
  }

  Future<void> _mover(String direcao, bool comecar) async {
    try {
      await (comecar ? _ptz?.comecar(direcao) : _ptz?.parar(direcao));
    } on Object catch (e) {
      _avisar('Não consegui mover a câmera: $e');
    }
  }

  void _telaCheia(bool sim) {
    setState(() => _cheia = sim);
    if (!Platform.isAndroid) return;
    SystemChrome.setEnabledSystemUIMode(sim ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(
        sim ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight] : DeviceOrientation.values);
  }

  /// F ou F11: tela cheia. 1 a 4: escolher a lente. M: som.
  bool _atalho(LogicalKeyboardKey tecla) {
    if (tecla == LogicalKeyboardKey.keyF || tecla == LogicalKeyboardKey.f11) {
      _telaCheia(!_cheia);
      return true;
    }
    if (tecla == LogicalKeyboardKey.keyM && !modoDemo && _cameras[_destaque].canal == 0) {
      _cameras[_destaque].alternarSom();
      return true;
    }
    final lente = const [LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit3, LogicalKeyboardKey.digit4].indexOf(tecla);
    if (lente < 0 || lente >= _cameras.length) return false;
    setState(() => _destaque = lente);
    return true;
  }

  Widget _imagem(Camera c) =>
      modoDemo ? fotoDemo(c.canal) : Video(controller: c.video, controls: NoVideoControls);

  Widget _quadro(Camera camera, {bool principal = false}) {
    return ListenableBuilder(
      listenable: camera,
      builder: (context, _) => ClipRRect(
        borderRadius: BorderRadius.circular(principal && _cheia ? 0 : 12),
        child: ColoredBox(
          color: Colors.black,
          child: Stack(fit: StackFit.expand, children: [
            if (camera.estado != Estado.semSinal) _imagem(camera),
            if (camera.estado == Estado.conectando)
              const Center(child: SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2))),
            if (camera.estado == Estado.semSinal)
              Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.videocam_off_outlined, color: Cores.apagado),
                      const SizedBox(height: 8),
                      Text(camera.erroLogin ?? 'Sem sinal', style: const TextStyle(color: Cores.texto2)),
                      if (principal) TextButton(onPressed: camera.tentarAgora, child: const Text('Tentar agora')),
                    ]),
                  ),
                ),
              ),
            Positioned(left: 8, top: 8, child: _etiqueta(camera)),
          ]),
        ),
      ),
    );
  }

  String _tempo(Camera c) {
    final d = DateTime.now().difference(c.gravandoDesde ?? DateTime.now());
    return '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
  }

  Widget _etiqueta(Camera c) => DecoratedBox(
        decoration: BoxDecoration(color: const Color(0xB3000000), borderRadius: BorderRadius.circular(6)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: c.gravandoEm != null
                    ? Cores.gravando
                    : (c.estado == Estado.aoVivo ? const Color(0xFF6FBF73) : Cores.apagado),
              ),
            ),
            const SizedBox(width: 6),
            if (c.gravandoEm == null)
              Text(c.nome, style: const TextStyle(fontSize: 12))
            else
              StreamBuilder(
                stream: Stream<void>.periodic(const Duration(seconds: 1)),
                builder: (_, _) => Text('${c.nome}  ${_tempo(c)}',
                    style: const TextStyle(fontSize: 12, fontFeatures: [FontFeature.tabularFigures()])),
              ),
          ]),
        ),
      );

  Widget _principal() {
    final camera = _cameras[_destaque];
    return Stack(fit: StackFit.expand, children: [
      AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 180),
        switchInCurve: Curves.easeOutCubic,
        child: GestureDetector(
          key: ValueKey(camera.canal),
          onDoubleTap: () => _telaCheia(!_cheia),
          child: InteractiveViewer(maxScale: 5, child: _quadro(camera, principal: true)),
        ),
      ),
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
  }

  Widget _miniaturas() => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (final (i, c) in _cameras.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Flexible(
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Semantics(
                button: true,
                label: 'Ver ${c.nome}',
                child: GestureDetector(
                  onTap: () => setState(() => _destaque = i),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: CustomPaint(
                      foregroundPainter: i == _destaque ? const Cantos(tamanho: 12, recuo: 4) : null,
                      // a lente em destaque já está em cima; aqui fica só o nome
                      child: i == _destaque
                          ? Container(
                              decoration: BoxDecoration(color: Cores.painel, borderRadius: BorderRadius.circular(12)),
                              alignment: Alignment.center,
                              padding: const EdgeInsets.all(8),
                              child: Text(c.nome, textAlign: TextAlign.center, style: const TextStyle(color: Cores.texto2, fontSize: 12)),
                            )
                          : _quadro(c),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ]);

  Widget _acao(IconData icone, String texto, VoidCallback? aoTocar, {Color? corIcone, bool ativo = false}) => Expanded(
        child: OutlinedButton(
          onPressed: aoTocar,
          style: OutlinedButton.styleFrom(
            backgroundColor: ativo ? Cores.gravando.withValues(alpha: .16) : Cores.elevado,
            side: BorderSide(color: ativo ? Cores.gravando : Cores.linha),
            padding: const EdgeInsets.symmetric(vertical: 12),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icone, size: 20, color: aoTocar == null ? Cores.apagado : corIcone ?? Cores.texto),
            const SizedBox(height: 4),
            Text(texto, style: const TextStyle(fontSize: 12)),
          ]),
        ),
      );

  final _chaveExtras = GlobalKey();

  Widget _controles() {
    final alvo = _cameras[_destaque];
    return ListenableBuilder(
      listenable: alvo,
      builder: (context, _) {
        final vivo = alvo.estado == Estado.aoVivo;
        final gravando = alvo.gravandoEm != null;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // o botão mais procurado: grande, no alto e sempre no mesmo lugar
          FilledButton.icon(
            onPressed: _verGravacoes,
            style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(60), textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            icon: const Icon(Icons.play_circle_fill, size: 28),
            label: const Text('Ver gravações'),
          ),
          const SizedBox(height: 12),
          Row(children: [
            _acao(Icons.photo_camera_outlined, 'Foto', !vivo
                ? null
                : () async {
                    try {
                      _avisar('Foto salva em ${await alvo.fotografar()}');
                    } on Object catch (e) {
                      _avisar('Não consegui salvar a foto: $e');
                    }
                  }),
            const SizedBox(width: 8),
            _acao(gravando ? Icons.stop : Icons.fiber_manual_record, gravando ? 'Parar' : 'Gravar', !vivo && !gravando
                ? null
                : () async {
                    try {
                      if (gravando) {
                        _avisar('Vídeo salvo em ${await alvo.pararGravacao()}');
                      } else {
                        await alvo.gravar();
                      }
                    } on Object catch (e) {
                      _avisar('Não consegui gravar: $e');
                    }
                  }, corIcone: Cores.gravando, ativo: gravando),
            const SizedBox(width: 8),
            _acao(alvo.comSom ? Icons.volume_up_outlined : Icons.volume_off_outlined, alvo.comSom ? 'Som ligado' : 'Sem som',
                // o som só vem pelo RTSP, na primeira lente
                alvo.canal == 0 && !modoDemo ? alvo.alternarSom : null),
          ]),
          // a chave mantém os botões (e a sirene tocando) quando o celular vira
          Extras(key: _chaveExtras, config: _config, principal: _cameras.first, aoAvisar: _avisar),
          if (alvo.movel) ...[
            SizedBox(height: MediaQuery.sizeOf(context).height < 500 ? 8 : 24),
            PainelPtz(
              ptz: _ptz,
              aoMover: _mover,
              posicoes: Posicoes(
                config: _config,
                ptz: _ptz,
                foto: () async => !modoDemo && alvo.estado == Estado.aoVivo ? await alvo.player.screenshot() : null,
                aoAvisar: _avisar,
              ),
            ),
          ] else ...[
            const SizedBox(height: 24),
            const Text('Esta lente é fixa.', textAlign: TextAlign.center, style: TextStyle(color: Cores.apagado)),
          ],
          const SizedBox(height: 16),
          if (_cameras.any((c) => c.movel)) ...[
            TextButton.icon(
              onPressed: _rotina,
              icon: const Icon(Icons.update, size: 18),
              label: Text(_config.rotina.ligada ? 'Movimentos automáticos: ligados' : 'Voltar sozinha e ronda'),
            ),
            ValueListenableBuilder(
              valueListenable: _situacao,
              builder: (_, texto, _) => texto.isEmpty
                  ? const SizedBox()
                  : Text(texto, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: Cores.texto2)),
            ),
          ],
          TextButton.icon(
            onPressed: _gravacoes,
            icon: const Icon(Icons.video_library_outlined, size: 18),
            label: const Text('Configurar gravação'),
          ),
        ]);
      },
    );
  }

  Widget _qualidade() => SegmentedButton<bool>(
        showSelectedIcon: false,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: const [ButtonSegment(value: false, label: Text('SD')), ButtonSegment(value: true, label: Text('HD'))],
        selected: {_hd},
        onSelectionChanged: (s) {
          setState(() => _hd = s.first);
          _config.hd = _hd;
          if (!modoDemo) _config.salvar();
          // só a primeira lente tem SD; reabrir as outras à toa poderia derrubá-las
          if (_config.completa && !modoDemo) _cameras.first.ligar(_config, hd: _hd);
        },
      );

  Widget _corpo(BoxConstraints limites) {
    if (_cheia) return _principal();
    final largo = limites.maxWidth > limites.maxHeight && limites.maxWidth > 700;
    final varias = _cameras.length > 1;
    if (largo) {
      return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(children: [
              Expanded(child: _principal()),
              if (varias) ...[
                const SizedBox(height: 8),
                SizedBox(height: (limites.maxHeight * .2).clamp(88, 168), child: _miniaturas()),
              ],
            ]),
          ),
        ),
        Container(
          width: 320,
          decoration: const BoxDecoration(color: Cores.painel, border: Border(left: BorderSide(color: Cores.linha))),
          child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: _controles()),
        ),
      ]);
    }
    return Column(children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(children: [
          AspectRatio(aspectRatio: 16 / 9, child: _principal()),
          if (varias) ...[const SizedBox(height: 8), _miniaturas()],
        ]),
      ),
      Expanded(child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: _controles())),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final tela = Scaffold(
      appBar: _cheia
          ? null
          : AppBar(
              titleSpacing: 16,
              title: const Marca(),
              actions: [
                _qualidade(),
                const SizedBox(width: 4),
                IconButton(tooltip: 'Gravações', icon: const Icon(Icons.video_library_outlined), onPressed: _verGravacoes),
                IconButton(tooltip: 'Ajustes', icon: const Icon(Icons.tune), onPressed: _ajustes),
                const SizedBox(width: 8),
              ],
            ),
      body: SafeArea(
        child: Column(children: [
          if (!modoDemo) Visibility(visible: !_cheia, maintainState: true, child: const AvisoAtualizacao()),
          Expanded(
            child: _cameras.isEmpty ? const SizedBox() : LayoutBuilder(builder: (_, limites) => _corpo(limites)),
          ),
        ]),
      ),
    );
    // setas do teclado movem a câmera enquanto pressionadas
    return PopScope(
      canPop: !_cheia,
      onPopInvokedWithResult: (saiu, _) {
        if (!saiu && _cheia) _telaCheia(false);
      },
      child: Focus(
        autofocus: true,
        onKeyEvent: (_, evento) {
          if (evento.logicalKey == LogicalKeyboardKey.escape && _cheia) {
            _telaCheia(false);
            return KeyEventResult.handled;
          }
          if (evento is KeyDownEvent && _cameras.isNotEmpty && _atalho(evento.logicalKey)) return KeyEventResult.handled;
          final direcao = _teclas[evento.logicalKey];
          if (direcao == null || _cameras.isEmpty || !_cameras[_destaque].movel) return KeyEventResult.ignored;
          if (evento is KeyDownEvent) _mover(direcao, true);
          if (evento is KeyUpEvent) _mover(direcao, false);
          return KeyEventResult.handled;
        },
        child: tela,
      ),
    );
  }
}
