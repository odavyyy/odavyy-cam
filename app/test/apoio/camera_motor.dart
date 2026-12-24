import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Câmera de mentira só para o motor: aceita o login e anota as posições pedidas.
class CameraMotor {
  final idas = <int>[];
  int logins = 0, retLogin = 100, retPreset = 100;
  late int porta;
  ServerSocket? _servidor;
  final _abertas = <Socket>[];

  Future<void> ligar([int porta = 0]) async {
    final s = _servidor = await ServerSocket.bind(InternetAddress.loopbackIPv4, porta);
    this.porta = s.port;
    s.listen((c) {
      _abertas.add(c);
      var tudo = <int>[];
      c.listen((dados) {
        tudo = [...tudo, ...dados];
        while (tudo.length >= 20) {
          final cab = ByteData.sublistView(Uint8List.fromList(tudo), 0, 20);
          final tam = cab.getUint32(16, Endian.little);
          if (tudo.length < 20 + tam) return;
          final corpo = utf8.decode(tudo.sublist(20, 20 + tam - 2));
          tudo = tudo.sublist(20 + tam);
          _responder(c, cab.getUint16(14, Endian.little), jsonDecode(corpo) as Map<String, dynamic>);
        }
      }, onError: (_) {}, onDone: c.destroy);
    });
  }

  void _responder(Socket c, int msg, Map<String, dynamic> j) {
    var ret = 100;
    if (msg == 1000) {
      logins++;
      ret = retLogin;
    } else if (msg == 1400) {
      ret = retPreset;
      final p = j['OPPTZControl'] as Map;
      if (ret == 100 && p['Command'] == 'GotoPreset') idas.add((p['Parameter'] as Map)['Preset'] as int);
    } else {
      return;
    }
    final corpo = utf8.encode('${jsonEncode({'Ret': ret, 'SessionID': '0x0000000A', 'AliveInterval': 30, 'ChannelNum': 1})}\n\x00');
    final cab = ByteData(20)
      ..setUint8(0, 0xff)
      ..setUint16(14, msg + 1, Endian.little)
      ..setUint32(16, corpo.length, Endian.little);
    c.add([...cab.buffer.asUint8List(), ...corpo]);
  }

  Future<void> desligar() async {
    await _servidor?.close();
    for (final c in _abertas) {
      c.destroy();
    }
    _abertas.clear();
  }
}
