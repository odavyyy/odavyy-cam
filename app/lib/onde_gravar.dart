import 'dart:io';

import 'package:flutter/material.dart';

import 'config.dart';
import 'demo.dart';
import 'gravacoes.dart';
import 'servidor.dart';
import 'tema.dart';

/// O disco como a pessoa conhece, não como o sistema chama.
String nomeDoDisco(String caminho) {
  if (caminho.contains('com.termux')) return 'Memória do celular servidor';
  if (caminho.startsWith('/storage/')) return 'Cartão de memória (${caminho.split('/').last})';
  return RegExp(r'^[A-Z]:\\$').hasMatch(caminho) ? 'Disco ${caminho[0]}:' : caminho;
}

/// Estado de exemplo para os prints e testes (DEMO=true).
const discosDemo = [
  {'disco': '/data/data/com.termux/files/home', 'livre_gb': 17.4},
  {'disco': '/storage/1A2B-3C4D', 'livre_gb': 118.0},
];

/// Escolha do disco ou da pasta no servidor. Aparece nos Ajustes e em Meu servidor.
class EscolherDisco extends StatefulWidget {
  const EscolherDisco({super.key, required this.pasta, required this.discos, required this.aoDisco, required this.aoPasta});
  final String pasta;
  final List<Map<String, dynamic>> discos;

  /// null enquanto outro pedido está em andamento.
  final void Function(String)? aoDisco, aoPasta;

  @override
  State<EscolherDisco> createState() => _EscolherDiscoState();
}

class _EscolherDiscoState extends State<EscolherDisco> {
  final _outra = TextEditingController();

  @override
  void dispose() {
    _outra.dispose();
    super.dispose();
  }

  void _usarPasta() {
    final p = _outra.text.trim();
    if (p.isNotEmpty) widget.aoPasta?.call(p);
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final d in widget.discos)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.storage_outlined),
            title: Text(nomeDoDisco('${d['disco']}')),
            subtitle: Text('${d['livre_gb']} GB livres', style: const TextStyle(color: Cores.apagado)),
            trailing: widget.pasta.startsWith('${d['disco']}') ? const Icon(Icons.check, color: Cores.ambar) : null,
            onTap: widget.aoDisco == null ? null : () => widget.aoDisco!('${d['disco']}'),
          ),
        const SizedBox(height: 8),
        TextField(
          controller: _outra,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: 'Ou outra pasta (caminho completo)',
            suffixIcon: IconButton(tooltip: 'Usar esta pasta', icon: const Icon(Icons.check), onPressed: widget.aoPasta == null ? null : _usarPasta),
          ),
          onSubmitted: (_) => _usarPasta(),
        ),
        if (widget.pasta.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Pasta atual: ${widget.pasta}', style: const TextStyle(color: Cores.apagado, height: 1.4)),
        ],
      ]);
}

/// Só no computador: a pasta das fotos e vídeos feitos na tela ao vivo.
class PastaLocal extends StatefulWidget {
  const PastaLocal({super.key, required this.config});
  final Config config;

  @override
  State<PastaLocal> createState() => _PastaLocalState();
}

class _PastaLocalState extends State<PastaLocal> {
  late final _pasta = TextEditingController(text: widget.config.pastaLocal);

  @override
  void dispose() {
    _pasta.dispose();
    super.dispose();
  }

  Future<void> _salvar() async {
    final nova = _pasta.text.trim();
    var aviso = nova.isEmpty ? 'Voltou para Imagens e Vídeos' : 'Fotos e vídeos vão para $nova';
    try {
      if (nova.isNotEmpty && !modoDemo) await Directory(nova).create(recursive: true);
      widget.config.pastaLocal = nova;
      if (!modoDemo) await widget.config.salvar();
    } on Object {
      aviso = 'Não consegui usar essa pasta';
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(aviso)));
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _pasta,
        decoration: InputDecoration(
          labelText: 'Pasta para fotos e vídeos deste computador',
          hintText: 'Vazio: Imagens e Vídeos',
          suffixIcon: IconButton(tooltip: 'Salvar pasta', icon: const Icon(Icons.check), onPressed: _salvar),
        ),
        onSubmitted: (_) => _salvar(),
      );
}

/// A parte de gravação dentro dos Ajustes: onde fica salvo, com atalho para o resto.
class AjustesGravacao extends StatefulWidget {
  const AjustesGravacao({super.key, required this.config});
  final Config config;

  @override
  State<AjustesGravacao> createState() => _AjustesGravacaoState();
}

class _AjustesGravacaoState extends State<AjustesGravacao> {
  String _pasta = '';
  List<Map<String, dynamic>> _discos = [];
  String? _recado;
  bool _ocupado = false, _leu = false;

  Config get _cfg => widget.config;

  @override
  void initState() {
    super.initState();
    _ler();
  }

  Future<void> _fazer(Future<void> Function() acao) async {
    setState(() {
      _ocupado = true;
      _recado = null;
    });
    try {
      await acao();
    } on Object catch (e) {
      _recado = '$e'.replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _ocupado = false);
  }

  Future<void> _ler() async {
    if (_cfg.servidorHost.isEmpty) return;
    await _fazer(() async {
      if (modoDemo) {
        _discos = discosDemo;
        _pasta = '/data/data/com.termux/files/home/CameraGravacoes';
      } else {
        await comServidor(_cfg, (s) async {
          _pasta = '${(await s.estado())['pasta'] ?? ''}';
          _discos = await s.discos();
        });
      }
      _leu = true;
    });
  }

  Future<void> _mudar(Future<Map<String, dynamic>> Function(ServidorGravacao s) pedido) => _fazer(() async {
        if (modoDemo) return;
        final antes = _pasta;
        _pasta = '${(await comServidor(_cfg, pedido))['pasta'] ?? ''}';
        if (antes.isNotEmpty && antes != _pasta) _recado = 'Pronto. As gravações antigas continuam em $antes.';
      });

  Future<void> _abrirTudo() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => TelaGravacoes(config: _cfg)));
    if (mounted) _ler();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(
          _cfg.servidorHost.isEmpty ? 'Nenhum servidor gravando ainda.' : 'Onde o servidor guarda as gravações. A escolha vale na hora.',
          style: const TextStyle(color: Cores.texto2, height: 1.4),
        ),
        const SizedBox(height: 8),
        if (_ocupado) const LinearProgressIndicator(),
        if (_recado != null)
          Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(_recado!, style: const TextStyle(color: Cores.gravando, height: 1.4))),
        if (_leu)
          EscolherDisco(
            pasta: _pasta,
            discos: _discos,
            aoDisco: _ocupado ? null : (d) => _mudar((s) => s.escolherDisco(d)),
            aoPasta: _ocupado ? null : (p) => _mudar((s) => s.escolherPasta(p)),
          )
        else if (_cfg.servidorHost.isNotEmpty && !_ocupado)
          OutlinedButton(onPressed: _ler, child: const Text('Tentar de novo')),
        if (Platform.isWindows) ...[const SizedBox(height: 16), PastaLocal(config: _cfg)],
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _abrirTudo,
          icon: const Icon(Icons.video_library_outlined, size: 18),
          label: const Text('Dias, qualidade e cartão da câmera'),
        ),
      ]);
}
