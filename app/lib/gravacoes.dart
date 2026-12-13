import 'dart:io';

import 'package:flutter/material.dart';

import 'config.dart';
import 'demo.dart';
import 'dvrip.dart';
import 'tela_servidor.dart';
import 'tema.dart';

/// Os três lugares onde dá para gravar: este aparelho, o cartão da câmera e o servidor.
class TelaGravacoes extends StatefulWidget {
  const TelaGravacoes({super.key, required this.config});
  final Config config;

  @override
  State<TelaGravacoes> createState() => _TelaGravacoesState();
}

class _TelaGravacoesState extends State<TelaGravacoes> {
  bool? _cartao;
  String? _erroCartao;
  bool _mudandoCartao = false;

  late final _pasta = TextEditingController(text: widget.config.pastaLocal);
  @override
  void initState() {
    super.initState();
    if (modoDemo) {
      _cartao = false;
      return;
    }
    _lerCartao();
  }

  @override
  void dispose() {
    _pasta.dispose();
    super.dispose();
  }

  String _motivo(Object e) => e is DvripErro ? e.mensagem : '$e'.replaceFirst('Exception: ', '');

  Future<T> _naCamera<T>(Future<T> Function(Dvrip d) acao) async {
    final d = await Dvrip.conectar(widget.config);
    try {
      return await acao(d);
    } finally {
      d.fechar();
    }
  }

  Future<void> _lerCartao() async {
    try {
      final modos = await _naCamera((d) => d.modosDoCartao());
      if (!mounted) return;
      setState(() {
        _erroCartao = modos.isEmpty ? 'Esta câmera não informa a gravação no cartão' : null;
        _cartao = modos.isEmpty ? null : modos.any((m) => m != 'ClosedRecord');
      });
    } on Object catch (e) {
      if (mounted) setState(() => _erroCartao = 'Não consegui falar com a câmera: ${_motivo(e)}');
    }
  }

  Future<void> _mudarCartao(bool ligar) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(ligar ? 'Ligar a gravação no cartão?' : 'Desligar a gravação no cartão?'),
        content: const Text('Isso muda uma configuração dentro da câmera e vale também para o iCSee.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(ligar ? 'Ligar' : 'Desligar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _mudandoCartao = true);
    try {
      if (!modoDemo && !await _naCamera((d) => d.gravarNoCartao(ligar))) throw Exception('A câmera recusou a mudança.');
      _cartao = ligar;
      _erroCartao = null;
    } on Object catch (e) {
      _erroCartao = _motivo(e);
    }
    if (mounted) setState(() => _mudandoCartao = false);
  }

  Future<void> _salvarPasta() async {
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

  Widget _secao(IconData icone, String titulo, List<Widget> filhos, {bool primeira = false}) => Container(
        padding: EdgeInsets.only(top: primeira ? 8 : 28, bottom: 24),
        decoration: BoxDecoration(border: primeira ? null : const Border(top: BorderSide(color: Cores.linha))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(icone, color: Cores.ambar),
            const SizedBox(width: 12),
            Text(titulo, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          ]),
          const SizedBox(height: 12),
          ...filhos,
        ]),
      );

  Widget _texto(String t, {Color cor = Cores.apagado}) => Text(t, style: TextStyle(color: cor, height: 1.4));

  List<Widget> _blocoServidor() {
    final endereco = widget.config.servidorHost.split(':').first;
    return [
      _texto(endereco.isEmpty
          ? 'Um computador ou celular antigo que fica ligado em casa, gravando a câmera.'
          : 'Conectado ao servidor $endereco.'),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => TelaServidor(config: widget.config)));
          if (mounted) setState(() {});
        },
        child: Text(endereco.isEmpty ? 'Configurar meu servidor' : 'Abrir meu servidor'),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Gravações')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
              _secao(Platform.isAndroid ? Icons.phone_android : Icons.computer,
                  Platform.isAndroid ? 'Neste celular' : 'Neste computador', [
                _texto(Platform.isAndroid
                    ? 'Use o botão Gravar na tela ao vivo. O vídeo vai para a galeria, álbum Camera.'
                    : 'Use o botão Gravar na tela ao vivo.'),
                if (!Platform.isAndroid) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _pasta,
                    decoration: InputDecoration(
                      labelText: 'Pasta para fotos e vídeos',
                      hintText: 'Vazio: Imagens e Vídeos',
                      suffixIcon: IconButton(tooltip: 'Salvar pasta', icon: const Icon(Icons.check), onPressed: _salvarPasta),
                    ),
                    onSubmitted: (_) => _salvarPasta(),
                  ),
                ],
              ], primeira: true),
              _secao(Icons.sd_card_outlined, 'No cartão da câmera', [
                if (_cartao != null)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Gravar no cartão'),
                    subtitle: _texto(_cartao! ? 'A câmera grava sozinha, mesmo sem este aparelho' : 'Desligado'),
                    value: _cartao!,
                    onChanged: _mudandoCartao ? null : _mudarCartao,
                  )
                else if (_erroCartao == null)
                  _texto('Consultando a câmera…'),
                if (_erroCartao != null) _texto(_erroCartao!, cor: Cores.gravando),
              ]),
              _secao(Icons.dns_outlined, 'No meu servidor', _blocoServidor()),
            ]),
          ),
        ),
      ),
    );
  }
}
