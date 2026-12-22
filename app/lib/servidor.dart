import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'config.dart';
import 'trechos.dart';

/// Quantos dias de gravação cabem. O que já está gravado também conta: o mais antigo dá lugar ao novo.
int diasQueCabem(Map<String, dynamic> estado, String qualidade) {
  double n(String chave, [double falta = 0]) => (estado[chave] as num?)?.toDouble() ?? falta;
  var espaco = n('livre_gb') + n('usado_gb') - n('minimo_livre_gb', 5);
  final limite = n('limite_gb');
  if (limite > 0 && limite < espaco) espaco = limite;
  return espaco <= 0 ? 0 : espaco ~/ gbPorDia(estado, qualidade);
}

/// O que o servidor mediu; sem medida ainda, um valor típico de uma câmera em H.265.
double gbPorDia(Map<String, dynamic> estado, String qualidade) {
  final atual = (estado['qualidade'] ?? 'hd') == qualidade ? (estado['gb_por_dia'] as num?)?.toDouble() ?? 0 : 0.0;
  if (atual > 0) return atual;
  final lembrado = ((estado['gb_dia'] as Map?)?[qualidade] as num?)?.toDouble() ?? 0;
  return lembrado > 0 ? lembrado : (qualidade == 'eco' ? 1.0 : 5.0);
}

/// Um aparelho da rede que responde na porta do gravador. [confirmado] = é um gravador atual.
class ServidorAchado {
  ServidorAchado(this.ip, {required this.confirmado});
  final String ip;
  final bool confirmado;
}

/// Procura o gravador na rede sem mandar o código para ninguém.
Future<List<ServidorAchado>> procurarServidores(Set<String> redes, {int porta = 8780}) async {
  final abertos = await procurarCameras(porta, redes);
  final achados = await Future.wait([
    for (final ip in abertos) _cumprimentar(ip, porta).then((sim) => ServidorAchado(ip, confirmado: sim)),
  ]);
  return achados..sort((a, b) => a.confirmado == b.confirmado ? 0 : (a.confirmado ? -1 : 1));
}

Future<bool> _cumprimentar(String ip, int porta) async {
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 2);
  try {
    final r = await (await http.getUrl(Uri.parse('http://$ip:$porta/ola'))).close().timeout(const Duration(seconds: 4));
    return r.statusCode == 200 && (jsonDecode(await utf8.decodeStream(r)) as Map)['app'] == 'odavyy-gravador';
  } on Object {
    return false;
  } finally {
    http.close(force: true);
  }
}

/// O endereço guardado não respondeu.
class ServidorSumiu implements Exception {
  @override
  String toString() => 'Não achei o servidor. Ele está ligado e na mesma rede?';
}

bool _redeDeCasa(String host) => RegExp(r'^(192\.168|10|172\.(1[6-9]|2\d|3[01]))\.').hasMatch(host);

/// O roteador pode trocar o IP do servidor. Procura na rede e só troca por um gravador que aceite o mesmo código.
Future<bool> reencontrarServidor(Config cfg, {Set<String>? redes, Future<void> Function()? salvar}) async {
  final partes = cfg.servidorHost.split(':'), porta = partes.length > 1 ? int.tryParse(partes.last) ?? 8780 : 8780;
  if (redes == null && !_redeDeCasa(partes.first)) return false; // endereço de fora (Tailscale): não é o IP de casa que mudou
  for (final achado in await procurarServidores(redes ?? await redesLocais(), porta: porta)) {
    if (!achado.confirmado) continue;
    final novo = '${achado.ip}:$porta';
    try {
      await ServidorGravacao(novo, cfg.servidorCodigo).estado();
    } on Object {
      continue; // é o gravador de outra pessoa
    }
    cfg.servidorHost = novo;
    await (salvar ?? cfg.salvar)();
    return true;
  }
  return false;
}

/// Faz o pedido; se o servidor sumiu do endereço guardado, procura o novo e tenta mais uma vez.
Future<T> comServidor<T>(Config cfg, Future<T> Function(ServidorGravacao s) pedido) async {
  try {
    return await pedido(ServidorGravacao(cfg.servidorHost, cfg.servidorCodigo));
  } on ServidorSumiu {
    if (!await reencontrarServidor(cfg)) rethrow;
    return pedido(ServidorGravacao(cfg.servidorHost, cfg.servidorCodigo));
  }
}

/// Conversa com o servidor de gravação (gravador/gravar.py) na rede local.
class ServidorGravacao {
  ServidorGravacao(String endereco, this.codigo)
      : base = Uri.parse(endereco.contains(':') ? 'http://$endereco' : 'http://$endereco:8780');

  final Uri base;
  final String codigo;

  /// O player manda o código no cabeçalho, não no endereço.
  Map<String, String> get cabecalhos => {'X-Codigo': codigo};

  String urlVideo(String nome) => base.resolve('/video/$nome').toString();

  Future<T> _com<T>(String metodo, String caminho, Future<T> Function(HttpClientResponse r) ler,
      {Object? corpo, Duration espera = const Duration(seconds: 10)}) async {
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
      final r = await pedido.close().timeout(espera);
      if (r.statusCode == 401) throw Exception('Código do servidor incorreto.');
      if (r.statusCode != 200 && caminho.startsWith('/clipe')) {
        throw Exception(switch (r.statusCode) {
          404 => 'Não há gravação nesse horário.',
          409 => 'A qualidade da gravação mudou no meio desse trecho. Escolha um trecho só de um lado da mudança.',
          503 => 'O servidor já está montando outro vídeo. Tente de novo em instantes.',
          507 => 'O servidor está sem espaço para montar o vídeo.',
          _ => 'O servidor não conseguiu montar o vídeo (código ${r.statusCode}).',
        });
      }
      if (r.statusCode != 200) throw Exception('O servidor respondeu ${r.statusCode}.');
      return await ler(r);
    } on SocketException {
      throw ServidorSumiu();
    } on TimeoutException {
      throw Exception('O servidor demorou demais para responder.');
    } finally {
      http.close();
    }
  }

  Future<Object?> _json(String metodo, String caminho, {Object? corpo}) =>
      _com(metodo, caminho, (r) async => jsonDecode(await utf8.decodeStream(r)), corpo: corpo);

  Future<Map<String, dynamic>> _mapa(String metodo, String caminho, {Object? corpo}) async =>
      await _json(metodo, caminho, corpo: corpo) as Map<String, dynamic>;

  Future<List<Map<String, dynamic>>> _lista(String caminho) async =>
      (await _json('GET', caminho) as List).cast<Map<String, dynamic>>();

  /// Passa ao servidor de qual câmera gravar.
  Future<Map<String, dynamic>> enviarCamera(String host, String usuario, String senha, int porta) =>
      _mapa('POST', '/camera', corpo: {'host': host, 'user': usuario, 'password': senha, 'rtsp_port': porta});

  Future<Map<String, dynamic>> escolherPasta(String caminho) =>
      _mapa('POST', '/pasta?caminho=${Uri.encodeQueryComponent(caminho)}');

  Future<Map<String, dynamic>> estado() => _mapa('GET', '/estado');

  Future<Map<String, dynamic>> gravar(bool ligar) => _mapa('POST', '/gravacao/${ligar ? 'ligar' : 'desligar'}');

  /// [limiteGb] 0 = sem limite. O servidor apaga na hora o que passar.
  Future<Map<String, dynamic>> ajustar(int dias, int limiteGb) => _mapa('POST', '/ajustes?dias=$dias&limite_gb=$limiteGb');

  /// "hd" ou "eco". Só em gravador atual (o estado traz "versao").
  Future<Map<String, dynamic>> qualidade(String valor) => _mapa('POST', '/qualidade?valor=$valor');

  /// Cada item tem "disco" e "livre_gb".
  Future<List<Map<String, dynamic>>> discos() => _lista('/discos');

  Future<Map<String, dynamic>> escolherDisco(String disco) =>
      _mapa('POST', '/pasta?disco=${Uri.encodeQueryComponent(disco)}');

  /// Os mais novos primeiro (até 200). Cada item tem "nome" (data/hora.mp4) e "bytes".
  Future<List<Map<String, dynamic>>> videos() => _lista('/videos');

  /// Só em gravador atual: cada item tem "dia", "videos" e "bytes".
  Future<List<Map<String, dynamic>>> dias() => _lista('/dias');

  Future<List<Map<String, dynamic>>> videosDoDia(String dia) => _lista('/videos?dia=$dia');

  Future<void> baixar(String nome, File destino) => _paraArquivo('/video/$nome', destino);

  /// O nome final só aparece com o vídeo inteiro: um download que cai no meio não deixa arquivo quebrado.
  Future<void> _paraArquivo(String caminho, File destino, {Duration espera = const Duration(seconds: 10)}) async {
    final parte = File('${destino.path}.parte');
    try {
      await _com('GET', caminho, (r) => r.timeout(const Duration(seconds: 30)).pipe(parte.openWrite()), espera: espera);
      await parte.rename(destino.path);
    } on Object {
      if (await parte.exists()) await parte.delete();
      rethrow;
    }
  }

  // Daqui para baixo, só em gravador com "versao" 3 ou mais.

  String urlMiniatura(String nome) => base.resolve('/miniatura/${nome.replaceFirst('.mp4', '.jpg')}').toString();

  /// Os movimentos do dia, em ordem, e quantos trechos o servidor ainda não olhou.
  Future<(List<Evento>, int)> eventos(String dia) async {
    final j = await _mapa('GET', '/eventos?dia=$dia');
    return ([for (final e in j['eventos'] as List) Evento.de(e as Map<String, dynamic>)], (j['faltam'] as num).toInt());
  }

  /// [sensibilidade]: baixa, media ou alta.
  Future<Map<String, dynamic>> movimento(bool ligado, String sensibilidade) =>
      _mapa('POST', '/movimento?ligado=${ligado ? 1 : 0}&sensibilidade=$sensibilidade');

  /// Um vídeo só, do segundo [de] ao [ate] do dia, mesmo atravessando vários trechos.
  Future<void> baixarClipe(String dia, int de, int ate, File destino) =>
      _paraArquivo('/clipe?dia=$dia&de=$de&ate=$ate', destino, espera: const Duration(minutes: 3));
}
