import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'tema.dart';

/// Tem de ser igual à versão do pubspec.yaml.
const versaoApp = '1.2.1';

const _lancamento = String.fromEnvironment('ATUALIZAR_URL',
    defaultValue: 'https://api.github.com/repos/odavyyy/odavyy-cam/releases/latest');

class Lancamento {
  Lancamento(this.versao, this.arquivos);
  final String versao;

  /// Nome do arquivo publicado → endereço.
  final Map<String, String> arquivos;
}

/// Compara "1.2.0" com "1.10.0" por número, não por letra.
bool maisNova(String outra, String atual) {
  List<int> partes(String v) => [for (final p in v.split('.')) int.tryParse(p) ?? 0];
  final a = partes(outra), b = partes(atual);
  for (var i = 0; i < 3; i++) {
    final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

Future<HttpClientResponse> _pedir(HttpClient cliente, String url) async {
  final pedido = await cliente.getUrl(Uri.parse(url));
  pedido.headers.set(HttpHeaders.userAgentHeader, 'oDavyyCam');
  final r = await pedido.close().timeout(const Duration(seconds: 20));
  if (r.statusCode != 200) throw HttpException('O GitHub respondeu ${r.statusCode}');
  return r;
}

Future<Lancamento> ultimoLancamento() async {
  final cliente = HttpClient();
  try {
    final j = jsonDecode(await utf8.decodeStream(await _pedir(cliente, _lancamento))) as Map<String, dynamic>;
    return Lancamento('${j['tag_name']}'.replaceFirst('v', ''), {
      for (final a in j['assets'] as List) a['name'] as String: a['browser_download_url'] as String,
    });
  } finally {
    cliente.close(force: true);
  }
}

/// No Windows, quem instalou recebe o instalador; quem usa a versão portátil, o .zip.
bool get _instalado =>
    File('${File(Platform.resolvedExecutable).parent.path}\\Desinstalar.exe').existsSync();

String arquivoDesteAparelho() => Platform.isWindows
    ? (_instalado ? 'oDavyyCam-Setup.exe' : 'oDavyyCam-Windows.zip')
    : (Abi.current() == Abi.androidArm64 ? 'oDavyyCam-arm64.apk' : 'oDavyyCam-32bits.apk');

/// Baixa e confere o SHA-256 com o SHA256SUMS.txt do mesmo lançamento.
Future<File> baixarLancamento(Lancamento l, Directory pasta, void Function(double parte) progresso) async {
  final nome = arquivoDesteAparelho();
  final url = l.arquivos[nome], somas = l.arquivos['SHA256SUMS.txt'];
  if (url == null || somas == null) throw Exception('O lançamento não tem os arquivos para este aparelho.');
  final cliente = HttpClient();
  try {
    final lista = await utf8.decodeStream(await _pedir(cliente, somas));
    final linha = const LineSplitter().convert(lista).firstWhere((s) => s.trim().endsWith(nome), orElse: () => '');
    if (linha.isEmpty) throw Exception('Falta a soma de conferência do arquivo.');
    final destino = File('${pasta.path}${Platform.pathSeparator}$nome');
    final r = await _pedir(cliente, url);
    final saida = destino.openWrite();
    var recebido = 0;
    try {
      await for (final parte in r.timeout(const Duration(seconds: 30))) {
        saida.add(parte);
        recebido += parte.length;
        if (r.contentLength > 0) progresso(recebido / r.contentLength);
      }
    } finally {
      await saida.close();
    }
    final soma = await sha256.bind(destino.openRead()).first;
    if (soma.toString() != linha.trim().split(RegExp(r'\s+')).first.toLowerCase()) {
      await destino.delete();
      throw Exception('O arquivo baixado não confere. Tente de novo.');
    }
    return destino;
  } finally {
    cliente.close(force: true);
  }
}

/// No Windows o .exe aberto não pode ser trocado: um script espera o app fechar, atualiza e reabre.
/// Só os arquivos do app são substituídos; o camera.json ao lado fica como está.
String roteiroWindows({required File pacote, required String pastaApp, required String exe, required int processo}) {
  String t(String s) => "'${s.replaceAll("'", "''")}'";
  final temp = '${pacote.parent.path}\\odavyycam-novo';
  return [
    "\$ErrorActionPreference = 'Stop'",
    'Wait-Process -Id $processo -Timeout 30 -ErrorAction SilentlyContinue',
    'try {',
    if (pacote.path.endsWith('.exe'))
      // instalador silencioso; o /D vai por último e sem aspas, é assim que o NSIS lê
      "  Start-Process -FilePath ${t(pacote.path)} -ArgumentList ${t('/S /D=$pastaApp')} -Wait"
    else ...[
      '  if (Test-Path -LiteralPath ${t(temp)}) { Remove-Item -LiteralPath ${t(temp)} -Recurse -Force }',
      '  Expand-Archive -LiteralPath ${t(pacote.path)} -DestinationPath ${t(temp)}',
      "  Copy-Item -Path (Join-Path ${t(temp)} 'oDavyyCam\\*') -Destination ${t(pastaApp)} -Recurse -Force",
    ],
    '} finally { Start-Process -FilePath ${t(exe)} }',
  ].join('\n');
}

Future<void> instalar(File arquivo) async {
  if (Platform.isAndroid) {
    await const MethodChannel('odavyycam/atualizar').invokeMethod<void>('instalar', arquivo.path);
    return;
  }
  final exe = Platform.resolvedExecutable;
  final pasta = File(exe).parent.path;
  // em Arquivos de Programas não dá para copiar sem ser administrador
  final teste = File('$pasta\\.escrita');
  await teste.writeAsString('');
  await teste.delete();
  // PowerShell solto direto do app (sem console) nem chega a rodar: quem o abre é o "start" do cmd.
  // Vai num arquivo, com BOM para o PowerShell entender acentos no caminho.
  final roteiro = File('${arquivo.parent.path}\\odavyycam-atualizar.ps1');
  await roteiro.writeAsString('\uFEFF${roteiroWindows(pacote: arquivo, pastaApp: pasta, exe: exe, processo: pid)}\n', flush: true);
  await Process.start(
    'cmd.exe',
    ['/c', 'start', '', '/min', 'powershell.exe', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', roteiro.path],
    mode: ProcessStartMode.detached,
  );
  exit(0);
}

/// O trecho "Versão e atualização" da tela de ajustes.
class Atualizacao extends StatefulWidget {
  const Atualizacao({super.key});

  @override
  State<Atualizacao> createState() => _AtualizacaoState();
}

class _AtualizacaoState extends State<Atualizacao> {
  Lancamento? _nova;
  String? _aviso;
  bool _ocupado = false;
  double? _parte;

  Future<void> _fazer(Future<void> Function() acao, String falha) async {
    setState(() {
      _ocupado = true;
      _aviso = null;
    });
    try {
      await acao();
    } on Object catch (e) {
      _aviso = '$falha ${e is HttpException ? e.message : ''}'.trim();
    }
    if (mounted) {
      setState(() {
        _ocupado = false;
        _parte = null;
      });
    }
  }

  Future<void> _procurar() => _fazer(() async {
        final l = await ultimoLancamento();
        _nova = maisNova(l.versao, versaoApp) ? l : null;
        if (_nova == null) _aviso = 'Você já está na versão mais recente.';
      }, 'Não consegui verificar. Confira a internet.');

  Future<void> _atualizar() => _fazer(() async {
        final arquivo = await baixarLancamento(_nova!, await getTemporaryDirectory(), (p) {
          if (mounted) setState(() => _parte = p);
        });
        await instalar(arquivo);
      }, 'Não consegui atualizar.');

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Versão $versaoApp · Feito por oDavyy', style: TextStyle(color: Cores.texto2)),
      const SizedBox(height: 8),
      if (_nova == null)
        OutlinedButton.icon(
          onPressed: _ocupado ? null : _procurar,
          icon: const Icon(Icons.refresh, size: 18),
          label: Text(_ocupado ? 'Verificando…' : 'Procurar atualização'),
        )
      else ...[
        Text('A versão ${_nova!.versao} está disponível.'),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _ocupado ? null : _atualizar,
          child: Text(_ocupado ? 'Baixando ${((_parte ?? 0) * 100).round()}%' : 'Atualizar agora'),
        ),
        if (_ocupado) ...[const SizedBox(height: 8), LinearProgressIndicator(value: _parte)],
      ],
      if (_aviso != null) ...[const SizedBox(height: 8), Text(_aviso!, style: const TextStyle(color: Cores.texto2))],
    ]);
  }
}

/// Faixa na tela inicial quando há versão nova. Procura ao abrir o app e ao voltar para ele
/// depois de algumas horas; sem internet, não mostra nada.
class AvisoAtualizacao extends StatefulWidget {
  const AvisoAtualizacao({super.key, this.buscar = ultimoLancamento});
  final Future<Lancamento> Function() buscar;

  @override
  State<AvisoAtualizacao> createState() => _AvisoAtualizacaoState();
}

class _AvisoAtualizacaoState extends State<AvisoAtualizacao> with WidgetsBindingObserver {
  static const _intervalo = Duration(hours: 6);

  Lancamento? _nova;
  DateTime? _procurou;
  bool _baixando = false, _fechado = false;
  double? _parte;
  String? _erro;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _procurar();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState estado) {
    if (estado == AppLifecycleState.resumed) _procurar();
  }

  Future<void> _procurar() async {
    final agora = DateTime.now();
    if (_procurou != null && agora.difference(_procurou!) < _intervalo) return;
    _procurou = agora;
    try {
      final l = await widget.buscar();
      if (!mounted || !maisNova(l.versao, versaoApp)) return;
      setState(() {
        if (_nova?.versao != l.versao) _fechado = false;
        _nova = l;
      });
    } on Object {
      _procurou = null; // tenta de novo da próxima vez
    }
  }

  Future<void> _atualizar() async {
    setState(() {
      _baixando = true;
      _erro = null;
    });
    try {
      final arquivo = await baixarLancamento(_nova!, await getTemporaryDirectory(), (p) {
        if (mounted) setState(() => _parte = p);
      });
      await instalar(arquivo);
    } on Object {
      _erro = 'Não consegui atualizar. Confira a internet e tente de novo.';
    }
    if (mounted) {
      setState(() {
        _baixando = false;
        _parte = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final nova = _nova;
    if (nova == null || _fechado) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      decoration: BoxDecoration(
        color: Cores.elevado,
        border: Border.all(color: Cores.ambar),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(_erro ?? 'Tem versão nova: ${nova.versao}')),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: _baixando ? null : _atualizar,
            child: Text(_baixando ? 'Baixando ${((_parte ?? 0) * 100).round()}%' : 'Atualizar'),
          ),
          IconButton(
            tooltip: 'Depois',
            icon: const Icon(Icons.close),
            onPressed: _baixando ? null : () => setState(() => _fechado = true),
          ),
        ]),
        if (_baixando) ...[const SizedBox(height: 8), LinearProgressIndicator(value: _parte)],
      ]),
    );
  }
}
