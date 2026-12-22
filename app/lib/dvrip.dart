import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'config.dart';

/// Protocolo DVRIP/Sofia (porta 34567) das câmeras XiongMai.
class Msg {
  static const login = 1000, logout = 1001, keepAlive = 1006, ptz = 1400;
  static const recursos = 1360, talkData = 1432, talkStart = 1430, talkClaim = 1434, remoto = 4000;
  static const configSet = 1040, configGet = 1042;
  static const monitorStart = 1410, monitorClaim = 1413;
}

const _okCodes = {100, 515};

String hashSofia(String senha) {
  const alfabeto = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz';
  final d = md5.convert(utf8.encode(senha)).bytes;
  return [for (var i = 0; i < 16; i += 2) alfabeto[(d[i] + d[i + 1]) % 62]].join();
}

class Pacote {
  Pacote(this.msg, this.corpo);
  final int msg;
  final Uint8List corpo;

  Map<String, dynamic>? get json {
    var fim = corpo.length;
    while (fim > 0 && (corpo[fim - 1] == 0 || corpo[fim - 1] == 10)) {
      fim--;
    }
    try {
      return jsonDecode(utf8.decode(corpo.sublist(0, fim), allowMalformed: true)) as Map<String, dynamic>;
    } on Object {
      return null;
    }
  }
}

class DvripErro implements Exception {
  DvripErro(this.mensagem, {this.login = false});
  final String mensagem;

  /// Login recusado: não adianta insistir, e insistir faz a câmera bloquear.
  final bool login;
  @override
  String toString() => mensagem;
}

/// Uma conexão autenticada. Sempre chame [fechar]: a câmera aguenta poucas sessões.
class Dvrip {
  Dvrip._(this._socket);

  final Socket _socket;
  final _pacotes = StreamController<Pacote>.broadcast();
  final _buffer = BytesBuilder(copy: false);
  int _sessao = 0;
  int _seq = 0;
  Timer? _vivo;
  bool fechada = false;

  Stream<Pacote> get pacotes => _pacotes.stream;

  /// Quantas lentes o aparelho informou no login.
  int canais = 1;
  String get _idSessao => '0x${_sessao.toRadixString(16).toUpperCase().padLeft(8, '0')}';

  static Future<Dvrip> conectar(Config cfg) async {
    final socket = await Socket.connect(cfg.host, cfg.portaDvrip, timeout: const Duration(seconds: 5));
    final d = Dvrip._(socket);
    socket.listen(d._receber, onError: (_) => d.fechar(), onDone: d.fechar);
    try {
      final r = await d._pedir(Msg.login, {
        'EncryptType': 'MD5',
        'LoginType': 'DVRIP-Web',
        'PassWord': hashSofia(cfg.senha),
        'UserName': cfg.usuario,
      });
      final ret = r['Ret'];
      if (!_okCodes.contains(ret)) {
        throw DvripErro(switch (ret) {
          205 => 'A câmera bloqueou este aparelho por tentativas demais. Espere alguns minutos.',
          106 || 203 => 'Usuário ou senha incorretos.',
          _ => 'A câmera recusou o login (código $ret).',
        }, login: true);
      }
      d.canais = (r['ChannelNum'] as int? ?? 1).clamp(1, 4);
      d._sessao = int.parse((r['SessionID'] as String).substring(2), radix: 16);
      final intervalo = (r['AliveInterval'] as int? ?? 30) * 2 ~/ 3;
      d._vivo = Timer.periodic(Duration(seconds: intervalo), (_) {
        d.enviar(Msg.keepAlive, {'Name': 'KeepAlive', 'SessionID': d._idSessao});
      });
      return d;
    } on Object {
      d.fechar();
      rethrow;
    }
  }

  void _receber(Uint8List dados) {
    _buffer.add(dados);
    var tudo = _buffer.takeBytes();
    var pos = 0;
    while (tudo.length - pos >= 20) {
      final cab = ByteData.sublistView(tudo, pos, pos + 20);
      final tam = cab.getUint32(16, Endian.little);
      if (cab.getUint8(0) != 0xff || tam > 4 * 1024 * 1024) {
        fechar(); // fluxo corrompido
        return;
      }
      if (tudo.length - pos - 20 < tam) break;
      if (!_pacotes.isClosed) {
        _pacotes.add(Pacote(cab.getUint16(14, Endian.little), tudo.sublist(pos + 20, pos + 20 + tam)));
      }
      pos += 20 + tam;
    }
    if (pos < tudo.length) _buffer.add(Uint8List.sublistView(tudo, pos));
  }

  void enviar(int msg, Map<String, dynamic> dados) {
    _mandar(msg, [...utf8.encode(jsonEncode(dados)), 10, 0]);
  }

  void _mandar(int msg, List<int> corpo) {
    if (fechada) return;
    final cab = ByteData(20)
      ..setUint8(0, 0xff)
      ..setUint32(4, _sessao, Endian.little)
      ..setUint32(8, _seq++, Endian.little)
      ..setUint16(14, msg, Endian.little)
      ..setUint32(16, corpo.length, Endian.little);
    _socket.add([...cab.buffer.asUint8List(), ...corpo]);
  }

  /// A resposta de um pedido tem o id do pedido + 1.
  Future<Map<String, dynamic>> _pedir(int msg, Map<String, dynamic> dados) async {
    if (fechada) throw DvripErro('A câmera fechou a conexão.');
    final resposta = pacotes
        .firstWhere((p) => p.msg == msg + 1, orElse: () => throw DvripErro('A câmera fechou a conexão.'))
        .timeout(const Duration(seconds: 6), onTimeout: () => throw DvripErro('A câmera demorou para responder.'));
    enviar(msg, dados);
    final j = (await resposta).json;
    if (j == null) throw DvripErro('Resposta inválida da câmera.');
    return j;
  }

  Future<Map<String, dynamic>> pedir(int msg, String nome, Map<String, dynamic> valor) =>
      _pedir(msg, {'Name': nome, 'SessionID': _idSessao, nome: valor});

  void pedirSemResposta(int msg, String nome, Map<String, dynamic> valor) =>
      enviar(msg, {'Name': nome, 'SessionID': _idSessao, nome: valor});

  Map<String, dynamic> _ptz(String comando, int preset, int passo) => {
        'Command': comando,
        'Parameter': {
          'AUX': {'Number': 0, 'Status': 'On'},
          'Channel': 0,
          'MenuOpts': 'Enter',
          'POINT': {'bottom': 0, 'left': 0, 'right': 0, 'top': 0},
          'Pattern': 'SetBegin',
          'Preset': preset,
          'Step': passo,
          'Tour': 0,
        },
      };

  /// Começa a mover (Preset 65535) ou para (Preset -1).
  Future<void> mover(String direcao, {required bool comecar, int passo = 5}) async {
    await pedir(Msg.ptz, 'OPPTZControl', _ptz(direcao, comecar ? 65535 : -1, passo));
  }

  /// [comando]: GotoPreset, SetPreset ou ClearPreset.
  Future<bool> preset(String comando, int numero) async {
    final r = await pedir(Msg.ptz, 'OPPTZControl', _ptz(comando, numero, 5));
    return _okCodes.contains(r['Ret']);
  }

  Future<Object?> lerConfig(String nome) async =>
      (await _pedir(Msg.configGet, {'Name': nome, 'SessionID': _idSessao}))[nome];

  /// Modo de gravação no cartão de cada canal: ClosedRecord, ManualRecord ou ConfigRecord (pela agenda).
  Future<List<String>> modosDoCartao() async {
    final lista = await lerConfig('Record');
    if (lista is! List) return [];
    return [for (final c in lista) '${c is Map ? c['RecordMode'] : ''}'];
  }

  /// Muda uma configuração da câmera: só chamar quando o usuário pediu na tela.
  Future<bool> gravarNoCartao(bool ligar) async {
    final lista = await lerConfig('Record');
    if (lista is! List) return false;
    for (final c in lista) {
      if (c is Map) c['RecordMode'] = ligar ? 'ConfigRecord' : 'ClosedRecord';
    }
    final r = await _pedir(Msg.configSet, {'Name': 'Record', 'SessionID': _idSessao, 'Record': lista});
    return _okCodes.contains(r['Ret']);
  }

  /// O que este modelo tem, para a tela só mostrar o que funciona.
  Future<({bool falar, bool sirene, bool luz})> recursos() async {
    final j = await _pedir(Msg.recursos, {'Name': 'SystemFunction', 'SessionID': _idSessao});
    final outras = j['SystemFunction']?['OtherFunction'], alarmes = j['SystemFunction']?['AlarmFunction'];
    return (
      falar: outras?['SupportTwoWayVoiceTalk'] == true,
      sirene: alarmes?['ManuAlertAlarm'] == true || alarmes?['OneKeyManulAlarm'] == true,
      luz: outras?['SupportCameraWhiteLight'] == true,
    );
  }

  Future<bool> _mudarConfig(String nome, Object valor) async =>
      _okCodes.contains((await _pedir(Msg.configSet, {'Name': nome, 'SessionID': _idSessao, nome: valor}))['Ret']);

  /// Luz branca: Close, KeepOpen, Auto ou Intelligent.
  Future<String?> modoLuz() async => ((await lerConfig('Camera.WhiteLight')) as Map?)?['WorkMode'] as String?;

  /// Só o modo muda: horário e brilho que a pessoa já tinha ficam como estão.
  Future<bool> mudarLuz(String modo) async {
    final luz = await lerConfig('Camera.WhiteLight');
    if (luz is! Map) return false;
    return _mudarConfig('Camera.WhiteLight', luz..['WorkMode'] = modo);
  }

  /// Visão noturna da lente principal (0 a 5, o "DayNightColor" da câmera).
  Future<int?> visaoNoturna() async {
    final lista = await lerConfig('Camera.Param');
    if (lista is! List || lista.isEmpty) return null;
    return int.tryParse('${lista.first['DayNightColor']}');
  }

  Future<bool> mudarVisaoNoturna(int modo) async {
    final lista = await lerConfig('Camera.Param');
    if (lista is! List || lista.isEmpty) return false;
    (lista.first as Map)['DayNightColor'] = '0x${modo.toRadixString(16).padLeft(8, '0')}';
    return _mudarConfig('Camera.Param', lista);
  }

  Future<bool> sirene(bool tocar) async {
    final r = await _pedir(Msg.remoto, {
      'Name': 'OPRemoteCtrl',
      'SessionID': _idSessao,
      'OPRemoteCtrl': {
        'Type': 'ManuIntelAlarm',
        'msg': tocar ? '0x00000001' : '0x00000000',
        'P1': '0x00000000',
        'P2': '0x00000000',
      },
    });
    return _okCodes.contains(r['Ret']);
  }

  Map<String, dynamic> _pedidoDeFala(String acao) => {
        'Name': 'OPTalk',
        'SessionID': _idSessao,
        'OPTalk': {'Action': acao, 'AudioFormat': {'EncodeType': 'G711_ALAW'}},
      };

  /// Abre o alto-falante. Use uma conexão só para isso: ela fica ocupada enquanto se fala.
  Future<void> abrirFala() async {
    for (var tentativa = 1;; tentativa++) {
      final r = await _pedir(Msg.talkClaim, _pedidoDeFala('Claim'));
      if (_okCodes.contains(r['Ret'])) break;
      // 503 = ocupado. Uma fala que acabou sem avisar segura a câmera por pouco mais de 1 segundo.
      if (r['Ret'] != 503) throw DvripErro('A câmera recusou o áudio (código ${r['Ret']}).');
      if (tentativa >= 15) throw DvripErro('Outro aparelho está falando pela câmera. Tente de novo.');
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    enviar(Msg.talkStart, _pedidoDeFala('Start'));
  }

  /// Avisa que acabou de falar. Sem isto a câmera continua "ocupada" e recusa o próximo aperto.
  void pararFala() => enviar(Msg.talkStart, _pedidoDeFala('Stop'));

  /// Um pedaço de áudio G.711 A-law, 8 kHz, com o cabeçalho da XiongMai.
  void enviarFala(List<int> alaw) =>
      _mandar(Msg.talkData, [0, 0, 1, 0xfa, 14, 2, alaw.length & 0xff, alaw.length >> 8, ...alaw]);

  /// Canais que têm motor configurado (só leitura).
  Future<Set<int>> canaisMoveis() async {
    final lista = await lerConfig('Uart.PTZ');
    if (lista is! List) return {};
    return {
      for (var i = 0; i < lista.length; i++)
        if (lista[i] is Map && '${lista[i]['ProtocolName']}'.toUpperCase() != 'NONE') i,
    };
  }

  void fechar() {
    if (fechada) return;
    if (_sessao != 0) enviar(Msg.logout, {'Name': '', 'SessionID': _idSessao});
    fechada = true;
    _vivo?.cancel();
    _socket.flush().catchError((_) {}).whenComplete(_socket.destroy);
    _pacotes.close();
  }
}
