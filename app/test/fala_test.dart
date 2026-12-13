// Câmera de mentira: responde 503 (ocupada) como a real e confere que o app insiste e avisa quando para.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_cameras/config.dart';
import 'package:minhas_cameras/dvrip.dart';
import 'package:minhas_cameras/fala.dart';

void main() {
  test('o uivo sai inteiro e sem estalo entre os pacotes', () {
    expect(uivo(0, 640), [...uivo(0, 320), ...uivo(320, 320)]);
    expect(uivo(0, 8000).toSet().length, greaterThan(100));
  });

  test('espera o alto-falante desocupar e avisa quando para', () async {
    var recusas = 2;
    final acoes = <String>[];
    final servidor = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    servidor.listen((s) {
      final buf = <int>[];
      void responder(int msg, Map<String, dynamic> j) {
        final corpo = utf8.encode(jsonEncode(j));
        final cab = ByteData(20)
          ..setUint8(0, 0xff)
          ..setUint16(14, msg, Endian.little)
          ..setUint32(16, corpo.length, Endian.little);
        s.add([...cab.buffer.asUint8List(), ...corpo]);
      }

      s.listen((dados) {
        buf.addAll(dados);
        while (buf.length >= 20) {
          final cab = ByteData.sublistView(Uint8List.fromList(buf.sublist(0, 20)));
          final tam = cab.getUint32(16, Endian.little), msg = cab.getUint16(14, Endian.little);
          if (buf.length < 20 + tam) return;
          final j = jsonDecode(utf8.decode(buf.sublist(20, 20 + tam)).replaceAll('\u0000', '')) as Map<String, dynamic>;
          buf.removeRange(0, 20 + tam);
          if (msg == Msg.login) responder(msg + 1, {'Ret': 100, 'SessionID': '0x00000001'});
          if (msg == Msg.talkClaim) responder(msg + 1, {'Ret': recusas-- > 0 ? 503 : 100});
          if (msg == Msg.talkStart) acoes.add('${(j['OPTalk'] as Map)['Action']}');
        }
      });
    });
    final d = await Dvrip.conectar(Config(host: '127.0.0.1', usuario: 'a', senha: 'b', portaDvrip: servidor.port));
    await d.abrirFala();
    d.pararFala();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    d.fechar();
    expect(acoes, ['Start', 'Stop']);
    expect(recusas, lessThan(0));
    await servidor.close();
  });
}
