import 'dart:io';

import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';

import 'config.dart';
import 'demo.dart';
import 'dvrip.dart';
import 'servidor.dart';
import 'tema.dart';

/// Os três lugares onde dá para gravar: este aparelho, o cartão da câmera e o servidor.
class TelaGravacoes extends StatefulWidget {
  const TelaGravacoes({super.key, required this.config});
  final Config config;

  @override
  State<TelaGravacoes> createState() => _TelaGravacoesState();
}

class _TelaGravacoesState extends State<TelaGravacoes> {
  late final _endereco = TextEditingController(text: widget.config.servidorHost.split(':').first);
  late final _porta = TextEditingController(
      text: widget.config.servidorHost.contains(':') ? widget.config.servidorHost.split(':').last : '8780');
  final _outraPasta = TextEditingController();
  late final _codigo = TextEditingController(text: widget.config.servidorCodigo);

  bool? _cartao;
  String? _erroCartao;
  bool _mudandoCartao = false;

  Map<String, dynamic>? _estado;
  List<Map<String, dynamic>> _videos = [];
  String? _erroServidor, _baixando;
  bool _falando = false;
  final _dias = TextEditingController(), _limite = TextEditingController();
  late final _pasta = TextEditingController(text: widget.config.pastaLocal);
  List<Map<String, dynamic>> _discos = [];

  ServidorGravacao get _servidor => ServidorGravacao(widget.config.servidorHost, widget.config.servidorCodigo);
  bool get _temServidor => widget.config.servidorHost.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (modoDemo) {
      _cartao = false;
      _estado = {'ativo': true, 'gravando': true, 'livre_gb': 41.2, 'usado_gb': 3.6, 'videos': 184, 'dias': 30, 'limite_gb': 50.0, 'gb_por_dia': 5.8, 'pasta': 'D:\\CameraGravacoes', 'camera': '192.168.1.10'};
      _discos = [{'disco': 'C:\\', 'livre_gb': 261.8}, {'disco': 'D:\\', 'livre_gb': 153.2}];
      _preencher(_estado!);
      _videos = [
        for (final h in ['21-20-00', '21-15-00', '21-10-00', '21-05-00']) {'nome': '2026-10-14/$h.mp4', 'bytes': 21400000},
      ];
      return;
    }
    _lerCartao();
    if (_temServidor) _lerServidor();
  }

  @override
  void dispose() {
    _endereco.dispose();
    _codigo.dispose();
    _porta.dispose();
    _outraPasta.dispose();
    _dias.dispose();
    _limite.dispose();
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

  Future<void> _lerServidor() async {
    setState(() => _falando = true);
    try {
      final estado = await _servidor.estado();
      final videos = await _servidor.videos();
      _discos = await _servidor.discos();
      _estado = estado;
      _preencher(estado);
      _videos = videos;
      _erroServidor = null;
    } on Object catch (e) {
      _estado = null;
      _erroServidor = _motivo(e);
    }
    if (mounted) setState(() => _falando = false);
  }

  void _preencher(Map<String, dynamic> e) {
    _dias.text = '${e['dias'] ?? 30}';
    _limite.text = '${(e['limite_gb'] as num? ?? 0).round()}';
  }

  Future<void> _salvarLimites() async {
    final dias = int.tryParse(_dias.text.trim()), gb = int.tryParse(_limite.text.trim());
    if (dias == null || dias < 1 || gb == null || gb < 0) {
      setState(() => _erroServidor = 'Informe os dias (1 ou mais) e o limite em GB (0 = sem limite).');
      return;
    }
    // diminuir o prazo ou o espaço apaga gravações na hora
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Mudar o que o servidor guarda?'),
        content: Text('O que tiver mais de $dias dias${gb > 0 ? ' ou passar de $gb GB' : ''} é apagado agora, '
            'começando pelo mais antigo. Não dá para recuperar.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Salvar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _falando = true);
    try {
      _estado = modoDemo ? {..._estado!, 'dias': dias, 'limite_gb': gb} : await _servidor.ajustar(dias, gb);
      if (!modoDemo) _videos = await _servidor.videos();
      _erroServidor = null;
    } on Object catch (e) {
      _erroServidor = _motivo(e);
    }
    if (mounted) setState(() => _falando = false);
  }

  /// Quanto gasta e quantos dias cabem, com o que o servidor mediu.
  String _estimativa(Map<String, dynamic> e) {
    final medido = (e['gb_por_dia'] as num? ?? 0).toDouble();
    final porDia = medido > 0 ? medido : 6.0;
    final base = medido > 0
        ? 'Sua câmera está gastando cerca de ${medido.toStringAsFixed(1)} GB por dia.'
        : 'Em HD, uma lente gasta entre 4 e 9 GB por dia.';
    final limite = int.tryParse(_limite.text) ?? 0, dias = int.tryParse(_dias.text) ?? 0;
    if (limite > 0) return '$base Com $limite GB cabem cerca de ${(limite / porDia).floor()} dias.';
    return dias > 0 ? '$base Guardar $dias dias ocupa perto de ${(dias * porDia).round()} GB.' : base;
  }

  Future<void> _escolherDisco(String disco) async {
    setState(() => _falando = true);
    try {
      _estado = modoDemo ? {..._estado!, 'pasta': '${disco}CameraGravacoes'} : await _servidor.escolherDisco(disco);
      if (!modoDemo) _videos = await _servidor.videos();
      _erroServidor = null;
    } on Object catch (e) {
      _erroServidor = _motivo(e);
    }
    if (mounted) setState(() => _falando = false);
  }

  Future<void> _pastaNoServidor() async {
    final caminho = _outraPasta.text.trim();
    if (caminho.isEmpty) return;
    setState(() => _falando = true);
    try {
      _estado = await _servidor.escolherPasta(caminho);
      _videos = await _servidor.videos();
      _erroServidor = null;
    } on Object {
      _erroServidor = 'O servidor não conseguiu usar essa pasta. Informe o caminho completo.';
    }
    if (mounted) setState(() => _falando = false);
  }

  Future<void> _enviarCamera() async {
    final c = widget.config;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Enviar os dados da câmera?'),
        content: Text('O IP ${c.host}, o usuário e a senha vão para o servidor pela sua rede, sem criptografia. '
            'Faça isso só em um servidor seu.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Enviar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _falando = true);
    try {
      _estado = modoDemo ? {..._estado!, 'camera': c.host} : await _servidor.enviarCamera(c.host, c.usuario, c.senha, c.portaRtsp);
      _erroServidor = null;
    } on Object catch (e) {
      _erroServidor = _motivo(e);
    }
    if (mounted) setState(() => _falando = false);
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

  Future<void> _conectarServidor() async {
    widget.config
      ..servidorHost = _endereco.text.trim().isEmpty
          ? ''
          : '${_endereco.text.trim().replaceFirst(RegExp(r'^https?://'), '')}:${_porta.text.trim().isEmpty ? '8780' : _porta.text.trim()}'
      ..servidorCodigo = _codigo.text.trim();
    if (!modoDemo) await widget.config.salvar();
    if (_temServidor) await _lerServidor();
  }

  Future<void> _esquecerServidor() async {
    widget.config
      ..servidorHost = ''
      ..servidorCodigo = '';
    if (!modoDemo) await widget.config.salvar();
    setState(() {
      _estado = null;
      _videos = [];
      _erroServidor = null;
    });
  }

  Future<void> _ligarServidor(bool ligar) async {
    setState(() => _falando = true);
    try {
      _estado = modoDemo ? {..._estado!, 'ativo': ligar, 'gravando': ligar} : await _servidor.gravar(ligar);
      _erroServidor = null;
    } on Object catch (e) {
      _erroServidor = _motivo(e);
    }
    if (mounted) setState(() => _falando = false);
  }

  Future<void> _baixar(String nome) async {
    if (modoDemo || _baixando != null) return;
    setState(() => _baixando = nome);
    String aviso;
    try {
      final arquivo = 'servidor_${nome.replaceAll('/', '_')}';
      if (Platform.isAndroid) {
        final temp = File('${(await getTemporaryDirectory()).path}/$arquivo');
        await _servidor.baixar(nome, temp);
        await Gal.putVideo(temp.path, album: 'Camera');
        await temp.delete();
        aviso = 'Vídeo salvo na galeria, álbum Camera';
      } else {
        final pasta = await Directory(widget.config.pastaDe('Videos')).create(recursive: true);
        await _servidor.baixar(nome, File('${pasta.path}\\$arquivo'));
        aviso = 'Vídeo salvo em ${pasta.path}';
      }
    } on Object catch (e) {
      aviso = 'Não consegui baixar: ${_motivo(e)}';
    }
    if (!mounted) return;
    setState(() => _baixando = null);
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

  /// "2026-10-14/21-20-00.mp4" vira "14/10/2026 às 21:20".
  String _quando(String nome) {
    final [dia, hora] = nome.replaceFirst('.mp4', '').split('/');
    final d = dia.split('-'), h = hora.split('-');
    return '${d[2]}/${d[1]}/${d[0]} às ${h[0]}:${h[1]}';
  }

  bool _usa(Map<String, dynamic> e, Map<String, dynamic> disco) => '${e['pasta']}'.startsWith('${disco['disco']}');

  Widget _texto(String t, {Color cor = Cores.apagado}) => Text(t, style: TextStyle(color: cor, height: 1.4));

  List<Widget> _blocoServidor() {
    if (!_temServidor) {
      return [
        _texto('Seu próprio servidor é um computador (ou celular antigo) que fica ligado. Para montar o seu:\n'
            '1. Copie para ele a pasta "gravador" do oDavyy Cam.\n'
            '2. Instale o Python e o ffmpeg nele.\n'
            '3. Inicie o servidor e abra "mostrar código".\n'
            '4. Preencha aqui o que aparecer.'),
        const SizedBox(height: 12),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            flex: 3,
            child: TextField(
                controller: _endereco,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(labelText: 'Endereço', hintText: '192.168.1.20')),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
                controller: _porta, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Porta')),
          ),
        ]),
        const SizedBox(height: 12),
        TextField(controller: _codigo, autocorrect: false, decoration: const InputDecoration(labelText: 'Código')),
        const SizedBox(height: 12),
        FilledButton(onPressed: _conectarServidor, child: const Text('Conectar ao meu servidor')),
      ];
    }
    final e = _estado;
    return [
      if (_erroServidor != null) ...[
        _texto(_erroServidor!, cor: Cores.gravando),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: _falando ? null : _lerServidor, child: const Text('Tentar de novo')),
      ],
      if (e?['erro'] != null) _texto('${e!['erro']}', cor: Cores.gravando),
      if (e != null) ...[
        _texto('Câmera que o servidor grava', cor: Cores.texto2),
        const SizedBox(height: 4),
        _texto('${e['camera'] ?? ''}'.isEmpty ? 'Ainda não configurada' : 'Câmera em ${e['camera']}'),
        const SizedBox(height: 8),
        if (e['camera'] != widget.config.host && widget.config.completa)
          OutlinedButton.icon(
            onPressed: _falando ? null : _enviarCamera,
            icon: const Icon(Icons.send_outlined, size: 18),
            label: const Text('Enviar os dados da minha câmera'),
          ),
        const SizedBox(height: 16),
        _texto('Onde salvar no servidor', cor: Cores.texto2),
        for (final d in _discos)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: _usa(e, d) ? Cores.ambar : Cores.linha),
              ),
              leading: const Icon(Icons.storage_outlined),
              title: Text('Disco ${'${d['disco']}'.replaceAll('\\', '')}'),
              subtitle: _texto('${d['livre_gb']} GB livres'),
              trailing: _usa(e, d) ? const Icon(Icons.check, color: Cores.ambar) : null,
              selected: _usa(e, d),
              selectedColor: Cores.texto,
              onTap: _falando ? null : () => _escolherDisco('${d['disco']}'),
            ),
          ),
        const SizedBox(height: 8),
        TextField(
          controller: _outraPasta,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: 'Ou outra pasta (caminho completo)',
            suffixIcon: IconButton(tooltip: 'Usar esta pasta', icon: const Icon(Icons.check), onPressed: _pastaNoServidor),
          ),
          onSubmitted: (_) => _pastaNoServidor(),
        ),
        if ('${e['pasta'] ?? ''}'.isNotEmpty) ...[const SizedBox(height: 8), _texto('Pasta atual: ${e['pasta']}')],
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Gravar no servidor'),
          subtitle: _texto('${e['camera'] ?? ''}'.isEmpty
              ? 'Configure a câmera primeiro'
              : '${e['pasta'] ?? ''}'.isEmpty
              ? 'Escolha onde salvar primeiro'
              : e['ativo'] != true
              ? 'Desligado'
              : (e['gravando'] == true ? 'Gravando a câmera móvel' : 'Ligado, esperando a câmera')),
          value: e['ativo'] == true,
          onChanged: _falando || '${e['pasta'] ?? ''}'.isEmpty || '${e['camera'] ?? ''}'.isEmpty ? null : _ligarServidor,
        ),
        _texto('${e['videos']} vídeos, ${e['usado_gb']} GB usados, ${e['livre_gb']} GB livres. '
            'Quando o disco enche, os mais antigos são apagados.'),
        const SizedBox(height: 16),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: TextField(
              controller: _dias,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Guardar por (dias)'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: _limite,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Limite (GB)', helperText: '0 = sem limite'),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        _texto(_estimativa(e), cor: Cores.texto2),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: _falando ? null : _salvarLimites, child: const Text('Salvar limites')),
        const SizedBox(height: 8),
        for (final v in _videos.take(30))
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(_quando('${v['nome']}')),
            subtitle: _texto('${((v['bytes'] as num) / 1e6).toStringAsFixed(1)} MB'),
            trailing: _baixando == v['nome']
                ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : IconButton(
                    tooltip: 'Baixar para este aparelho',
                    icon: const Icon(Icons.download_outlined),
                    onPressed: () => _baixar('${v['nome']}'),
                  ),
          ),
      ],
      if (_falando && e == null) const Center(child: CircularProgressIndicator()),
      Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: _esquecerServidor, child: const Text('Remover servidor'))),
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
