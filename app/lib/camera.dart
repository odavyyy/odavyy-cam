import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:gal/gal.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path_provider/path_provider.dart';

import 'config.dart';
import 'demo.dart';
import 'dvrip.dart';
import 'mp4.dart';
import 'ponte.dart';

enum Estado { conectando, aoVivo, semSinal }

/// Uma lente: player, reconexão automática, foto e gravação.
class Camera extends ChangeNotifier {
  Camera({required this.canal, required this.nome, this.movel = false});

  /// O canal 0 vem por RTSP; os demais só existem por DVRIP (o RTSP ignora o número).
  final int canal;
  final String nome;
  final bool movel;

  bool get _rtsp => canal == 0;

  late final Player player = Player(configuration: const PlayerConfiguration(bufferSize: 2 * 1024 * 1024));
  late final VideoController video = VideoController(player);

  Estado estado = Estado.conectando;
  bool comSom = false;
  String? gravandoEm;
  DateTime? gravandoDesde;

  /// Preenchido quando a câmera recusa o login: aí não há nova tentativa automática.
  String? erroLogin;

  /// Recados que não vêm de um toque, como a gravação que parou porque o sinal caiu.
  void Function(String texto)? aoAvisar;

  Config? _cfg;
  bool _hd = true;
  PonteDvrip? _ponte;
  Timer? _vigia, _retorno;
  Duration _posicao = Duration.zero;
  DateTime _ultimoAvanco = DateTime.now();
  int _tentativas = 0;
  int _geracao = 0;
  final _ouvintes = <StreamSubscription<Object?>>[];
  bool _preparada = false;
  bool _descartada = false;

  Future<void> _preparar() async {
    if (_preparada) return;
    _preparada = true;
    video; // cria o controlador antes de abrir o vídeo
    final p = player.platform;
    if (p is NativePlayer) {
      await p.setProperty('profile', 'low-latency');
      await p.setProperty('untimed', 'yes');
      // mostrar cada quadro assim que chega, sem fila
      await p.setProperty('cache', 'no');
      await p.setProperty('audio-buffer', '0');
      await p.setProperty('video-latency-hacks', 'yes');
      await p.setProperty('demuxer-lavf-o', 'fflags=+nobuffer');
      await p.setProperty('demuxer-lavf-analyzeduration', '0.1');
      await p.setProperty('stream-buffer-size', '4k');
      // sem som, o áudio nem é lido: ele segura o vídeo
      await p.setProperty('aid', comSom ? 'auto' : 'no');
      await p.setProperty('rtsp-transport', 'tcp');
      await p.setProperty('network-timeout', '10');
    }
    await player.setVolume(0);
    _ouvintes.add(player.stream.position.listen((pos) {
      if (pos == _posicao) return;
      _posicao = pos;
      _ultimoAvanco = DateTime.now();
      if (estado == Estado.conectando && pos > Duration.zero) {
        _tentativas = 0;
        _mudar(Estado.aoVivo);
      }
    }));
    _ouvintes.add(player.stream.completed.listen((fim) {
      if (fim) _cair();
    }));
    _vigia = Timer.periodic(const Duration(seconds: 3), (_) {
      if (estado == Estado.semSinal) return;
      if (DateTime.now().difference(_ultimoAvanco) > const Duration(seconds: 12)) _cair();
    });
  }

  Future<void> ligar(Config cfg, {required bool hd}) async {
    _cfg = cfg;
    _hd = hd;
    _tentativas = 0;
    if (modoDemo) return _mudar(Estado.aoVivo);
    await _preparar();
    await _abrir();
  }

  Future<void> _abrir() async {
    final cfg = _cfg;
    if (cfg == null || _descartada) return;
    final minha = ++_geracao;
    _retorno?.cancel();
    await _interromperGravacao('a imagem foi reaberta');
    // outro pedido passou na frente enquanto o vídeo era salvo
    if (minha != _geracao || _descartada) return;
    _ponte?.fechar();
    _ponte = null;
    _posicao = Duration.zero;
    _ultimoAvanco = DateTime.now();
    erroLogin = null;
    _mudar(Estado.conectando);
    try {
      String url;
      if (_rtsp) {
        url = cfg.urlRtsp(hd: _hd);
      } else {
        final ponte = await PonteDvrip.abrir(cfg, canal, hd: true); // as fixas usam sempre o fluxo principal
        if (minha != _geracao || _descartada) return ponte.fechar();
        _ponte = ponte;
        url = ponte.url;
        // o H.265 vai "cru" e o player precisa saber; o H.264 vai embalado, e ele descobre sozinho
        final p = player.platform;
        final formato = ponte.extrator.codec == Codec.h264 ? '' : 'hevc';
        if (p is NativePlayer) await p.setProperty('demuxer-lavf-format', formato);
        if (minha != _geracao || _descartada) return;
      }
      await player.open(Media(url));
    } on DvripErro catch (e) {
      if (minha != _geracao) return;
      if (!e.login) return _cair();
      await desligar();
      erroLogin = e.mensagem;
      _mudar(Estado.semSinal);
    } on Object {
      if (minha == _geracao) _cair();
    }
  }

  /// Sem vídeo: tenta de novo, esperando cada vez mais para não sobrecarregar a câmera.
  void _cair() {
    if (_descartada || estado == Estado.semSinal) return;
    _geracao++;
    unawaited(_interromperGravacao('o sinal da câmera caiu'));
    _ponte?.fechar();
    _ponte = null;
    player.stop();
    _mudar(Estado.semSinal);
    final base = _rtsp ? 3 : 30;
    final segundos = (base << _tentativas).clamp(base, 120);
    if (_tentativas < 5) _tentativas++;
    _retorno = Timer(Duration(seconds: segundos), _abrir);
  }

  /// Solta as conexões com a câmera, sem agendar volta.
  Future<void> desligar() async {
    _geracao++;
    _retorno?.cancel();
    await _interromperGravacao('a câmera foi solta');
    _ponte?.fechar();
    _ponte = null;
    if (_preparada) await player.stop();
    _mudar(Estado.semSinal);
  }

  void tentarAgora() {
    _tentativas = 0;
    _abrir();
  }

  Future<void> alternarSom() async {
    comSom = !comSom;
    final p = player.platform;
    if (p is NativePlayer) await p.setProperty('aid', comSom ? 'auto' : 'no');
    await player.setVolume(comSom ? 100 : 0);
    notifyListeners();
  }

  String _carimbo() {
    String d(int n) => n.toString().padLeft(2, '0');
    final a = DateTime.now();
    return '${a.year}-${d(a.month)}-${d(a.day)}_${d(a.hour)}-${d(a.minute)}-${d(a.second)}';
  }

  Future<String> _destino(String tipo, String extensao) async {
    final Directory pasta;
    if (Platform.isWindows) {
      pasta = Directory(_cfg!.pastaDe(tipo));
    } else {
      pasta = await getTemporaryDirectory();
    }
    await pasta.create(recursive: true);
    return '${pasta.path}${Platform.pathSeparator}camera${canal + 1}_${_carimbo()}.$extensao';
  }

  /// Devolve onde a foto foi salva.
  Future<String> fotografar() async {
    final imagem = await player.screenshot();
    if (imagem == null) throw Exception('Não há imagem para fotografar.');
    final caminho = await _destino('Pictures', 'jpg');
    await File(caminho).writeAsBytes(imagem);
    if (!Platform.isAndroid) return caminho;
    await Gal.putImage(caminho, album: 'Camera');
    return 'Galeria, álbum Camera';
  }

  GravadorMp4? _gravador;
  MonitorDvrip? _fonte;
  bool _abrindoGravacao = false;

  /// Grava o vídeo (sem som) direto do que a câmera manda, sem recodificar.
  Future<void> gravar() async {
    final cfg = _cfg;
    if (cfg == null || estado != Estado.aoVivo || gravandoEm != null || _abrindoGravacao) return;
    _abrindoGravacao = true;
    try {
      await _comecarGravacao(cfg);
    } finally {
      _abrindoGravacao = false;
    }
  }

  Future<void> _comecarGravacao(Config cfg) async {
    final minha = _geracao;
    final caminho = await _destino('Videos', 'mp4');
    final gravador = GravadorMp4(caminho);
    MonitorDvrip? fonte;
    try {
      final ponte = _ponte;
      if (ponte != null) {
        // fixas: aproveita a transmissão que já está aberta
        ponte.extrator.aoQuadro = gravador.adicionar;
      } else {
        final extrator = ExtratorVideo()..aoQuadro = gravador.adicionar;
        fonte = await MonitorDvrip.abrir(cfg, canal, hd: _hd, extrator: extrator, aoVideo: (_) {}, aoCair: () {
          // a imagem vem por outra conexão e pode continuar: sem isto a gravação pararia calada
          if (identical(_gravador, gravador)) _interromperGravacao('a câmera fechou a conexão');
        });
      }
      // a imagem caiu ou foi reaberta enquanto a câmera respondia
      if (minha != _geracao || _descartada) throw DvripErro('o sinal da câmera caiu');
    } on Object {
      fonte?.fechar();
      gravador.fechar();
      rethrow;
    }
    _fonte = fonte;
    _gravador = gravador;
    gravandoEm = caminho;
    gravandoDesde = DateTime.now();
    notifyListeners();
  }

  /// Devolve onde o vídeo ficou, ou null se não estava gravando.
  Future<String?> pararGravacao() async {
    final gravador = _gravador;
    final caminho = gravandoEm;
    if (gravador == null || caminho == null) return null;
    _gravador = null;
    gravandoEm = null;
    _ponte?.extrator.aoQuadro = null;
    _fonte?.fechar();
    _fonte = null;
    final temVideo = gravador.fechar();
    if (!_descartada) notifyListeners();
    if (!temVideo) throw Exception('A câmera não mandou vídeo para gravar.');
    if (!Platform.isAndroid) return caminho;
    await Gal.putVideo(caminho, album: 'Camera');
    await File(caminho).delete();
    return 'Galeria, álbum Camera';
  }

  /// Fecha uma gravação que a pessoa não mandou parar, salva o que houver e conta o motivo.
  Future<void> _interromperGravacao(String motivo) async {
    if (gravandoEm == null) return;
    try {
      final onde = await pararGravacao();
      if (onde != null) aoAvisar?.call('A gravação parou: $motivo. Vídeo salvo em $onde');
    } on Object {
      aoAvisar?.call('A gravação parou: $motivo. Não consegui salvar o vídeo');
    }
  }

  void _mudar(Estado novo) {
    estado = novo;
    if (!_descartada) notifyListeners();
  }

  @override
  void dispose() {
    _descartada = true;
    _geracao++;
    _vigia?.cancel();
    _retorno?.cancel();
    for (final o in _ouvintes) {
      o.cancel();
    }
    _fonte?.fechar();
    _gravador?.fechar();
    _ponte?.fechar();
    if (_preparada) player.dispose();
    super.dispose();
  }
}
