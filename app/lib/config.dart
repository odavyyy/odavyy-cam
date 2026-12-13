import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'rotina.dart';

/// Uma lente do aparelho. O canal é a posição na lista (0, 1, 2…).
class Lente {
  Lente(this.nome, {this.movel = false});
  String nome;
  bool movel;

  /// Uma móvel e duas fixas.
  static List<Lente> padraoTripla() => [Lente('Móvel', movel: true), Lente('Fixa 1'), Lente('Fixa 2')];
}

/// Endereço, login e formato da câmera. Fica num arquivo, nunca no código.
class Config {
  Config({
    this.host = '',
    this.usuario = '',
    this.senha = '',
    this.portaRtsp = 554,
    this.portaDvrip = 34567,
    List<Lente>? lentes,
    this.inverterLados = false,
    this.inverterVertical = false,
    this.servidorHost = '',
    this.servidorCodigo = '',
    this.pastaLocal = '',
    Map<int, String>? nomesPosicoes,
    Map<int, String>? fotosPosicoes,
  })  : lentes = lentes ?? [Lente('Câmera', movel: true)],
        nomesPosicoes = nomesPosicoes ?? {},
        fotosPosicoes = fotosPosicoes ?? {};

  /// Volta automática, visita e ronda. Vem tudo desligado.
  Rotina rotina = Rotina();

  /// Como a luz e a visão noturna estavam antes de o botão ligar, para devolver igual.
  String? luzAntes;
  int? noiteAntes;

  /// Número da posição → nome dado pelo usuário e arquivo da foto.
  final Map<int, String> nomesPosicoes, fotosPosicoes;

  static Map<int, String> _porNumero(Object? j) =>
      {for (final e in (j as Map? ?? {}).entries) int.parse(e.key as String): e.value as String};

  List<Lente> lentes;
  bool inverterLados, inverterVertical;
  String servidorHost, servidorCodigo;

  /// Só no PC: onde salvar fotos e vídeos. Vazio = Imagens e Vídeos do usuário.
  String pastaLocal;

  String pastaDe(String tipo) => pastaLocal.isNotEmpty ? pastaLocal : '${Platform.environment['USERPROFILE']}\\$tipo\\Camera';

  String host;
  String usuario;
  String senha;
  int portaRtsp;
  int portaDvrip;

  bool get completa => host.isNotEmpty && usuario.isNotEmpty;

  String urlRtsp({required bool hd}) {
    final u = Uri.encodeComponent(usuario), s = Uri.encodeComponent(senha);
    return 'rtsp://$u:$s@$host:$portaRtsp/user=$usuario&password=$senha&channel=1&stream=${hd ? 0 : 1}.sdp';
  }

  /// No Windows, um camera.json ao lado do .exe tem prioridade (versão portátil).
  static Future<File> _arquivo() async {
    if (Platform.isWindows) {
      final aoLado = File('${File(Platform.resolvedExecutable).parent.path}\\camera.json');
      if (await aoLado.exists()) return aoLado;
    }
    final pasta = await getApplicationSupportDirectory();
    return File('${pasta.path}${Platform.pathSeparator}camera.json');
  }

  static Future<Config> carregar() async {
    try {
      final j = jsonDecode(await (await _arquivo()).readAsString()) as Map<String, dynamic>;
      final lentes = j['lentes'] as List?;
      return Config(
        // arquivos da primeira versão não tinham o formato: eram o aparelho de três lentes, espelhado
        lentes: lentes == null || lentes.isEmpty
            ? Lente.padraoTripla()
            : [for (final l in lentes) Lente(l['nome'] ?? 'Câmera', movel: l['movel'] == true)],
        inverterLados: j['inverter_lados'] ?? lentes == null,
        inverterVertical: j['inverter_vertical'] ?? false,
        servidorHost: j['servidor'] ?? '',
        servidorCodigo: j['servidor_codigo'] ?? '',
        pastaLocal: j['pasta_local'] ?? '',
        nomesPosicoes: _porNumero(j['posicoes']),
        fotosPosicoes: _porNumero(j['fotos_posicoes']),
        host: j['host'] ?? '',
        usuario: j['user'] ?? '',
        senha: j['password'] ?? '',
        portaRtsp: j['rtsp_port'] ?? 554,
        portaDvrip: j['dvrip_port'] ?? 34567,
      )
        ..rotina = Rotina.de(j['rotina'])
        ..luzAntes = j['luz_antes']
        ..noiteAntes = j['noite_antes'];
    } on Exception {
      return Config();
    }
  }

  Future<void> salvar() async {
    final f = await _arquivo();
    await f.writeAsString(jsonEncode({
      'host': host,
      'user': usuario,
      'password': senha,
      'rtsp_port': portaRtsp,
      'dvrip_port': portaDvrip,
      'lentes': [for (final l in lentes) {'nome': l.nome, 'movel': l.movel}],
      'inverter_lados': inverterLados,
      'inverter_vertical': inverterVertical,
      'servidor': servidorHost,
      'servidor_codigo': servidorCodigo,
      'pasta_local': pastaLocal,
      'posicoes': {for (final e in nomesPosicoes.entries) '${e.key}': e.value},
      'fotos_posicoes': {for (final e in fotosPosicoes.entries) '${e.key}': e.value},
      'rotina': rotina.toJson(),
      'luz_antes': luzAntes,
      'noite_antes': noiteAntes,
    }));
  }
}

/// As redes de casa em que este aparelho está, como "192.168.1".
Future<Set<String>> redesLocais() async {
  final redes = await NetworkInterface.list(type: InternetAddressType.IPv4);
  final local = RegExp(r'^(192\.168|10|172\.(1[6-9]|2\d|3[01]))\.');
  return {
    for (final r in redes)
      // rede do chip do celular também usa 10.x: não adianta procurar câmera nela
      if (!r.name.startsWith('rmnet') && !r.name.startsWith('ccmni'))
        for (final a in r.addresses)
          if (local.hasMatch(a.address)) a.address.substring(0, a.address.lastIndexOf('.')),
  };
}

/// Procura quem responde na porta DVRIP, sem tentar login.
Future<List<String>> procurarCameras(int porta, Set<String> prefixos) async {
  final achadas = <String>[];
  for (final prefixo in prefixos) {
    await Future.wait([
      for (var i = 1; i < 255; i++)
        Socket.connect('$prefixo.$i', porta, timeout: const Duration(milliseconds: 700)).then((s) {
          achadas.add('$prefixo.$i');
          s.destroy();
        }).catchError((_) {}),
    ]);
  }
  return achadas..sort();
}
