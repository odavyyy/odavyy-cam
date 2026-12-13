import 'dart:convert';
import 'dart:io';

/// Conversa com o servidor de gravação (gravador/gravar.py) na rede local.
class ServidorGravacao {
  ServidorGravacao(String endereco, this.codigo)
      : base = Uri.parse(endereco.contains(':') ? 'http://$endereco' : 'http://$endereco:8780');

  final Uri base;
  final String codigo;

  Future<T> _com<T>(String metodo, String caminho, Future<T> Function(HttpClientResponse r) ler,
      {Object? corpo}) async {
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final pedido = await http.openUrl(metodo, base.resolve(caminho));
      pedido.headers.set('X-Codigo', codigo);
      if (corpo != null) {
        final bytes = utf8.encode(jsonEncode(corpo));
        pedido
          ..headers.contentType = ContentType.json
          ..contentLength = bytes.length
          ..add(bytes);
      }
      final r = await pedido.close().timeout(const Duration(seconds: 10));
      if (r.statusCode == 401) throw Exception('Código do servidor incorreto.');
      if (r.statusCode != 200) throw Exception('O servidor respondeu ${r.statusCode}.');
      return await ler(r);
    } on SocketException {
      throw Exception('Não achei o servidor. Ele está ligado e na mesma rede?');
    } finally {
      http.close();
    }
  }

  Future<Object?> _json(String metodo, String caminho, {Object? corpo}) =>
      _com(metodo, caminho, (r) async => jsonDecode(await utf8.decodeStream(r)), corpo: corpo);

  /// Passa ao servidor de qual câmera gravar.
  Future<Map<String, dynamic>> enviarCamera(String host, String usuario, String senha, int porta) async =>
      await _json('POST', '/camera', corpo: {'host': host, 'user': usuario, 'password': senha, 'rtsp_port': porta})
          as Map<String, dynamic>;

  Future<Map<String, dynamic>> escolherPasta(String caminho) async =>
      await _json('POST', '/pasta?caminho=${Uri.encodeQueryComponent(caminho)}') as Map<String, dynamic>;

  Future<Map<String, dynamic>> estado() async => await _json('GET', '/estado') as Map<String, dynamic>;

  Future<Map<String, dynamic>> gravar(bool ligar) async =>
      await _json('POST', '/gravacao/${ligar ? 'ligar' : 'desligar'}') as Map<String, dynamic>;

  /// [limiteGb] 0 = sem limite. O servidor apaga na hora o que passar.
  Future<Map<String, dynamic>> ajustar(int dias, int limiteGb) async =>
      await _json('POST', '/ajustes?dias=$dias&limite_gb=$limiteGb') as Map<String, dynamic>;

  /// Cada item tem "disco" e "livre_gb".
  Future<List<Map<String, dynamic>>> discos() async =>
      (await _json('GET', '/discos') as List).cast<Map<String, dynamic>>();

  Future<Map<String, dynamic>> escolherDisco(String disco) async =>
      await _json('POST', '/pasta?disco=${Uri.encodeQueryComponent(disco)}') as Map<String, dynamic>;

  /// Os mais novos primeiro. Cada item tem "nome" (data/hora.mp4) e "bytes".
  Future<List<Map<String, dynamic>>> videos() async =>
      (await _json('GET', '/videos') as List).cast<Map<String, dynamic>>();

  Future<void> baixar(String nome, File destino) => _com('GET', '/video/$nome', (r) async {
        await r.pipe(destino.openWrite());
      });
}
