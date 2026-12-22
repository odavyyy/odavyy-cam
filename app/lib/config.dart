import 'dart:async';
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

/// Troca o conteúdo de uma vez só: se faltar energia no meio, fica o arquivo antigo inteiro, nunca meio arquivo.
Future<void> gravarInteiro(File destino, String texto) async {
  final novo = File('${destino.path}.novo');
  await novo.writeAsString(texto, flush: true);
  await novo.rename(destino.path);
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
    this.hd = false,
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

  static Map<int, String> _porNumero(Object? j) => {
        if (j is Map)
          for (final e in j.entries)
            if (int.tryParse('${e.key}') case final int n when e.value is String) n: e.value as String,
      };

  List<Lente> lentes;
  bool inverterLados, inverterVertical;

  /// Qualidade do vídeo ao vivo. SD abre com bem menos atraso.
  bool hd;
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

  /// Um campo com valor estranho cai no padrão sozinho, sem levar os outros junto.
  static Config deJson(Map<String, dynamic> j) {
    T campo<T>(String nome, T padrao) => switch (j[nome]) { final T v => v, _ => padrao };
    final lentes = [
      for (final l in campo<List<Object?>>('lentes', const []))
        if (l is Map) Lente(l['nome'] is String ? l['nome'] as String : 'Câmera', movel: l['movel'] == true),
    ];
    return Config(
      // arquivos da primeira versão não tinham o formato: eram o aparelho de três lentes, espelhado
      lentes: lentes.isEmpty ? Lente.padraoTripla() : lentes,
      inverterLados: campo('inverter_lados', j['lentes'] == null),
      inverterVertical: campo('inverter_vertical', false),
      servidorHost: campo('servidor', ''),
      servidorCodigo: campo('servidor_codigo', ''),
      pastaLocal: campo('pasta_local', ''),
      hd: campo('hd', false),
      nomesPosicoes: _porNumero(j['posicoes']),
      fotosPosicoes: _porNumero(j['fotos_posicoes']),
      host: campo('host', ''),
      usuario: campo('user', ''),
      senha: campo('password', ''),
      portaRtsp: campo('rtsp_port', 554),
      portaDvrip: campo('dvrip_port', 34567),
    )
      ..rotina = Rotina.de(j['rotina'])
      ..luzAntes = campo<String?>('luz_antes', null)
      ..noiteAntes = campo<int?>('noite_antes', null);
  }

  /// Nunca falha: sem arquivo, ou com ele estragado, o app abre na primeira configuração.
  static Future<Config> carregar({File? arquivo}) async {
    try {
      final f = arquivo ?? await _arquivo();
      if (!await f.exists()) return Config();
      try {
        return deJson(jsonDecode(await f.readAsString()) as Map<String, dynamic>);
      } on Object {
        // guarda o estragado de lado: o próximo salvar não apaga o que ainda der para recuperar
        await f.copy('${f.path}.ruim');
      }
    } on Object {
      // disco com problema: segue sem configuração
    }
    return Config();
  }

  /// Um salvar por vez: dois ao mesmo tempo escreveriam no mesmo arquivo.
  static Future<void> _fila = Future.value();

  Future<void> salvar({File? arquivo}) {
    final vez = _fila.then((_) async => gravarInteiro(arquivo ?? await _arquivo(), jsonEncode(toJson())));
    _fila = vez.catchError((_) {});
    return vez;
  }

  Map<String, dynamic> toJson() => {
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
        'hd': hd,
        'posicoes': {for (final e in nomesPosicoes.entries) '${e.key}': e.value},
        'fotos_posicoes': {for (final e in fotosPosicoes.entries) '${e.key}': e.value},
        'rotina': rotina.toJson(),
        'luz_antes': luzAntes,
        'noite_antes': noiteAntes,
      };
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
