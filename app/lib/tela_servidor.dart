import 'package:flutter/material.dart';

import 'config.dart';
import 'demo.dart';
import 'onde_gravar.dart';
import 'servidor.dart';
import 'tema.dart';
import 'tela_videos.dart';

/// O servidor de gravação: achar, ligar, escolher quantos dias e a qualidade.
class TelaServidor extends StatefulWidget {
  const TelaServidor({super.key, required this.config});
  final Config config;

  @override
  State<TelaServidor> createState() => _TelaServidorState();
}

class _TelaServidorState extends State<TelaServidor> {
  late final _endereco = TextEditingController(text: widget.config.servidorHost.split(':').first);
  late final _porta = TextEditingController(
      text: widget.config.servidorHost.contains(':') ? widget.config.servidorHost.split(':').last : '8780');
  late final _codigo = TextEditingController(text: widget.config.servidorCodigo);
  final _limite = TextEditingController();

  Map<String, dynamic>? _estado;
  List<Map<String, dynamic>> _discos = [];
  List<ServidorAchado> _achados = [];
  String? _erro, _busca;
  bool _ocupado = false, _procurando = false;

  Config get _cfg => widget.config;
  bool get _conectado => _cfg.servidorHost.isNotEmpty;
  ServidorGravacao get _servidor => ServidorGravacao(_cfg.servidorHost, _cfg.servidorCodigo);

  /// Gravador novo: tem qualidade e lista por dia.
  bool get _atual => (_estado?['versao'] as num? ?? 0) >= 2;

  static const _demo = {
    'versao': 3, 'movimento': {'ligado': true, 'sensibilidade': 'media', 'faltam': 0}, 'qualidade': 'hd', 'gb_dia': {'hd': 5.0, 'eco': 1.0}, 'minimo_livre_gb': 5.0, 'camera': '192.168.1.10',
    'ativo': true, 'gravando': true, 'dias': 5, 'limite_gb': 0.0, 'pasta': '/storage/emulated/0/CameraGravacoes',
    'livre_gb': 17.4, 'usado_gb': 20.6, 'videos': 1180, 'gb_por_dia': 4.8,
  };

  @override
  void initState() {
    super.initState();
    if (modoDemo) {
      if (_conectado) _receber(Map.of(_demo));
      return;
    }
    _conectado ? _ler() : _procurar();
  }

  @override
  void dispose() {
    for (final c in [_endereco, _porta, _codigo, _limite]) {
      c.dispose();
    }
    super.dispose();
  }

  String _motivo(Object e) => '$e'.replaceFirst('Exception: ', '');

  void _receber(Map<String, dynamic> e) {
    _estado = e;
    _limite.text = '${(e['limite_gb'] as num? ?? 0).round()}';
  }

  /// Faz um pedido ao servidor e mostra o estado que ele devolver.
  Future<void> _pedir(Future<Map<String, dynamic>> Function() acao, {Map<String, dynamic> demo = const {}}) async {
    setState(() => _ocupado = true);
    try {
      _receber(modoDemo ? {..._estado ?? _demo, ...demo} : await acao());
      _erro = null;
    } on Object catch (e) {
      _erro = _motivo(e);
    }
    if (mounted) setState(() => _ocupado = false);
  }

  Future<void> _ler() => _pedir(() => comServidor(_cfg, (s) async {
        final e = await s.estado();
        _discos = await s.discos();
        return e;
      }));

  Future<void> _procurar() async {
    setState(() {
      _procurando = true;
      _busca = null;
    });
    try {
      final redes = modoDemo ? {'192.168.1'} : await redesLocais();
      _achados = modoDemo
          ? [ServidorAchado('192.168.1.12', confirmado: true)]
          : redes.isEmpty
              ? []
              : await procurarServidores(redes);
      if (redes.isEmpty) {
        _busca = 'Este aparelho não está no Wi-Fi.';
      } else if (_achados.isEmpty) {
        _busca = 'Não achei nenhum servidor. Confira se ele está ligado e no mesmo Wi-Fi, ou digite o endereço abaixo.';
      } else if (_endereco.text.isEmpty && (_achados.first.confirmado || _achados.length == 1)) {
        _endereco.text = _achados.first.ip;
      }
    } on Object {
      _busca = 'Não consegui procurar na rede. Digite o endereço abaixo.';
    }
    if (mounted) setState(() => _procurando = false);
  }

  Future<void> _conectar() async {
    final ip = _endereco.text.trim().replaceFirst(RegExp(r'^https?://'), ''), codigo = _codigo.text.trim();
    if (ip.isEmpty || codigo.isEmpty) {
      setState(() => _erro = ip.isEmpty ? 'Escolha o servidor ou digite o endereço dele.' : 'Digite o código do servidor.');
      return;
    }
    final endereco = '$ip:${_porta.text.trim().isEmpty ? '8780' : _porta.text.trim()}';
    setState(() => _ocupado = true);
    try {
      final s = ServidorGravacao(endereco, codigo);
      final e = modoDemo ? Map<String, dynamic>.of(_demo) : await s.estado();
      // só guarda depois de o servidor aceitar o código
      _cfg
        ..servidorHost = endereco
        ..servidorCodigo = codigo;
      if (!modoDemo) {
        await _cfg.salvar();
        _discos = await s.discos();
      }
      _receber(e);
      _erro = null;
    } on Object catch (e) {
      _erro = _motivo(e);
    }
    if (mounted) setState(() => _ocupado = false);
  }

  Future<void> _remover() async {
    _cfg
      ..servidorHost = ''
      ..servidorCodigo = '';
    if (!modoDemo) await _cfg.salvar();
    if (!mounted) return;
    setState(() {
      _estado = null;
      _erro = null;
    });
    _procurar();
  }

  Future<bool> _confirmar(String titulo, String texto, String acao) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(titulo),
          content: Text(texto),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(acao)),
          ],
        ),
      ) ==
      true;

  Future<void> _guardar(int dias) async {
    final antes = (_estado!['dias'] as num).toInt();
    if (dias == antes) return;
    // diminuir o prazo apaga gravações na hora
    if (dias < antes &&
        !await _confirmar('Guardar só $dias dias?', 'O que tiver mais de $dias dias é apagado agora. Não dá para recuperar.', 'Guardar $dias')) {
      return;
    }
    final limite = (_estado!['limite_gb'] as num? ?? 0).round();
    await _pedir(() => _servidor.ajustar(dias, limite), demo: {'dias': dias});
  }

  Future<void> _salvarLimite() async {
    final gb = int.tryParse(_limite.text.trim());
    if (gb == null || gb < 0) {
      setState(() => _erro = 'O limite é um número de GB (0 = sem limite).');
      return;
    }
    if (gb > 0 && !await _confirmar('Limitar a $gb GB?', 'O que passar disso é apagado agora, começando pelo mais antigo.', 'Limitar')) {
      return;
    }
    await _pedir(() => _servidor.ajustar((_estado!['dias'] as num).toInt(), gb), demo: {'limite_gb': gb.toDouble()});
  }

  Future<void> _enviarCamera() async {
    if (!await _confirmar(
        'Enviar os dados da câmera?',
        'O IP ${_cfg.host}, o usuário e a senha vão para o servidor pela sua rede, sem criptografia. '
            'Faça isso só em um servidor seu.',
        'Enviar')) {
      return;
    }
    await _pedir(() => _servidor.enviarCamera(_cfg.host, _cfg.usuario, _cfg.senha, _cfg.portaRtsp), demo: {'camera': _cfg.host});
  }

  Widget _texto(String t, {Color cor = Cores.apagado}) => Text(t, style: TextStyle(color: cor, height: 1.4));

  Widget _titulo(String t) => Padding(
        padding: const EdgeInsets.only(top: 28, bottom: 12),
        child: Text(t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      );

  Widget _dobra(String titulo, List<Widget> filhos) => Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 12),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          title: Text(titulo, style: const TextStyle(color: Cores.texto2, fontSize: 14)),
          children: filhos,
        ),
      );

  List<Widget> _achar() => [
        _texto('O servidor é um computador ou celular antigo que fica ligado em casa, gravando a câmera.', cor: Cores.texto2),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: _procurando ? null : _procurar,
          icon: _procurando
              ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.wifi_find, size: 18),
          label: Text(_procurando ? 'Procurando no seu Wi-Fi…' : 'Procurar meu servidor'),
        ),
        for (final a in _achados)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            leading: const Icon(Icons.dns_outlined),
            title: Text(a.confirmado ? 'Servidor em ${a.ip}' : 'Aparelho em ${a.ip}'),
            subtitle: a.confirmado ? null : _texto('Pode ser um gravador antigo'),
            trailing: _endereco.text == a.ip ? const Icon(Icons.check, color: Cores.ambar) : null,
            onTap: () => setState(() => _endereco.text = a.ip),
          ),
        if (_busca != null) Padding(padding: const EdgeInsets.only(top: 8), child: _texto(_busca!)),
        const SizedBox(height: 16),
        TextField(
          controller: _codigo,
          autocorrect: false,
          enableSuggestions: false,
          onSubmitted: (_) => _conectar(),
          decoration: const InputDecoration(labelText: 'Código do servidor', helperText: 'Aparece em "mostrar código" no servidor'),
        ),
        const SizedBox(height: 12),
        FilledButton(onPressed: _ocupado ? null : _conectar, child: Text(_ocupado ? 'Conectando…' : 'Conectar')),
        _dobra('Digitar o endereço', [
          const SizedBox(height: 4),
          TextField(
              controller: _endereco,
              keyboardType: TextInputType.url,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Endereço', hintText: '192.168.1.20')),
          const SizedBox(height: 12),
          TextField(controller: _porta, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Porta')),
        ]),
        _dobra('Como montar um servidor', [
          _texto('1. Copie para o computador ou celular a pasta "gravador" do oDavyy Cam.\n'
              '2. Instale o Python e o ffmpeg nele.\n'
              '3. Inicie o servidor e abra "mostrar código".'),
        ]),
      ];

  Widget _situacao(Map<String, dynamic> e) {
    final semCamera = '${e['camera'] ?? ''}'.isEmpty, semPasta = '${e['pasta'] ?? ''}'.isEmpty, ativo = e['ativo'] == true;
    final titulo = semCamera
        ? 'Falta a câmera'
        : semPasta
            ? 'Falta escolher onde salvar'
            : !ativo
                ? 'Gravação desligada'
                : (e['gravando'] == true ? 'Gravando agora' : 'Ligada, esperando a câmera');
    return Material(
      color: Cores.elevado,
      borderRadius: BorderRadius.circular(12),
      child: SwitchListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        secondary: Icon(Icons.fiber_manual_record, color: e['gravando'] == true ? Cores.gravando : Cores.apagado),
        title: Text(titulo),
        subtitle: _texto('Servidor ${_cfg.servidorHost.split(':').first}${semCamera ? '' : ' · câmera ${e['camera']}'}'),
        value: ativo,
        onChanged: _ocupado || semCamera || semPasta ? null : (v) => _pedir(() => _servidor.gravar(v), demo: {'ativo': v, 'gravando': v}),
      ),
    );
  }

  Widget _opcaoQualidade(Map<String, dynamic> e, String valor, String nome, String detalhe) {
    final marcada = (e['qualidade'] ?? 'hd') == valor, cabem = diasQueCabem(e, valor), dias = (e['dias'] as num).toInt();
    final porDia = gbPorDia(e, valor).toStringAsFixed(1).replaceAll('.', ',');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8), side: BorderSide(color: marcada ? Cores.ambar : Cores.linha)),
        leading: Icon(marcada ? Icons.radio_button_checked : Icons.radio_button_off, color: marcada ? Cores.ambar : Cores.apagado),
        title: Text('$nome · $detalhe'),
        subtitle: _texto(
            'Cerca de $porDia GB por dia. Cabem ${cabem > 90 ? 'mais de 90' : cabem} dias.'
            '${cabem < dias ? ' Não dá para guardar $dias.' : ''}',
            cor: cabem < dias ? Cores.gravando : Cores.apagado),
        onTap: _ocupado || marcada ? null : () => _pedir(() => _servidor.qualidade(valor), demo: {'qualidade': valor, 'gb_por_dia': 0}),
      ),
    );
  }

  List<Widget> _movimento(Map<String, dynamic> m) {
    final ligado = m['ligado'] == true, nivel = '${m['sensibilidade']}', faltam = (m['faltam'] as num? ?? 0).toInt();
    Future<void> mudar(bool l, String s) =>
        _pedir(() => _servidor.movimento(l, s), demo: {'movimento': {'ligado': l, 'sensibilidade': s, 'faltam': 0}});
    return [
      _titulo('Movimento'),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Procurar movimento nas gravações'),
        subtitle: _texto(faltam > 0
            ? 'Olhando os vídeos: ${faltam == 1 ? 'falta 1' : 'faltam $faltam'}'
            : 'O próprio servidor olha cada vídeo e marca quando algo se mexeu'),
        value: ligado,
        onChanged: _ocupado ? null : (v) => mudar(v, nivel),
      ),
      if (ligado) ...[
        const SizedBox(height: 8),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'baixa', label: Text('Pouca')),
            ButtonSegment(value: 'media', label: Text('Média')),
            ButtonSegment(value: 'alta', label: Text('Muita')),
          ],
          selected: {nivel},
          onSelectionChanged: _ocupado ? null : (s) => mudar(ligado, s.first),
        ),
        const SizedBox(height: 8),
        _texto('Sensibilidade. Se árvores ou insetos marcam demais, use Pouca. Vale também para o que já foi gravado.'),
      ],
    ];
  }

  List<Widget> _gravacao(Map<String, dynamic> e) {
    final dias = (e['dias'] as num).toInt();
    final usado = (e['usado_gb'] as num? ?? 0).toDouble(), livre = (e['livre_gb'] as num? ?? 0).toDouble();
    String gb(double v) => v.toStringAsFixed(1).replaceAll('.', ',');
    final semCamera = '${e['camera'] ?? ''}'.isEmpty;
    return [
      _situacao(e),
      if (e['erro'] != null) Padding(padding: const EdgeInsets.only(top: 8), child: _texto('${e['erro']}', cor: Cores.gravando)),
      // só pede a câmera se o servidor ainda não tem uma
      if (semCamera) ...[
        const SizedBox(height: 12),
        if (_cfg.completa)
          FilledButton(onPressed: _ocupado ? null : _enviarCamera, child: const Text('Enviar os dados da minha câmera'))
        else
          _texto('Configure a câmera neste aparelho para enviá-la ao servidor.'),
      ],
      if ('${e['pasta'] ?? ''}'.isEmpty) ...[const SizedBox(height: 12), _texto('Escolha um disco em Avançado.')],
      _titulo('Guardar por'),
      SegmentedButton<int>(
        showSelectedIcon: false,
        emptySelectionAllowed: true,
        segments: const [
          ButtonSegment(value: 3, label: Text('3 dias')),
          ButtonSegment(value: 5, label: Text('5 dias')),
          ButtonSegment(value: 7, label: Text('7 dias')),
        ],
        selected: {if (const [3, 5, 7].contains(dias)) dias},
        // tocar no que já está marcado devolve vazio
        onSelectionChanged: _ocupado ? null : (s) => s.isEmpty ? null : _guardar(s.first),
      ),
      if (!const [3, 5, 7].contains(dias)) ...[const SizedBox(height: 8), _texto('Hoje está guardando $dias dias.')],
      const SizedBox(height: 8),
      _texto('O mais antigo é apagado sozinho, quando passa do prazo ou o espaço acaba.', cor: Cores.texto2),
      if (_atual) ...[
        _titulo('Qualidade'),
        _opcaoQualidade(e, 'hd', 'HD', 'mais nítida'),
        _opcaoQualidade(e, 'eco', 'Econômica', 'ocupa bem menos'),
      ],
      if (e['movimento'] case final Map<String, dynamic> m) ..._movimento(m),
      _titulo('Espaço'),
      LinearProgressIndicator(value: usado + livre > 0 ? usado / (usado + livre) : 0, minHeight: 6),
      const SizedBox(height: 8),
      _texto('${gb(usado)} GB de gravações · ${gb(livre)} GB livres'),
      if (!_atual) ...[
        const SizedBox(height: 4),
        _texto('Para escolher a qualidade e ver onde teve movimento, atualize o gravador no servidor.'),
      ],
      const SizedBox(height: 20),
      FilledButton.icon(
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TelaVideos(config: _cfg))),
        icon: const Icon(Icons.play_circle_outline, size: 18),
        label: const Text('Ver gravações'),
      ),
      const SizedBox(height: 8),
      _dobra('Avançado', [
        _texto('Onde salvar no servidor', cor: Cores.texto2),
        EscolherDisco(
          pasta: '${e['pasta'] ?? ''}',
          discos: _discos,
          aoDisco: _ocupado ? null : (d) => _pedir(() => _servidor.escolherDisco(d)),
          aoPasta: _ocupado ? null : (p) => _pedir(() => _servidor.escolherPasta(p)),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _limite,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Limite de espaço (GB)', helperText: '0 = sem limite'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: _ocupado ? null : _salvarLimite, child: const Text('Salvar limite')),
        const SizedBox(height: 16),
        if (!semCamera && _cfg.completa && e['camera'] != _cfg.host)
          OutlinedButton(onPressed: _ocupado ? null : _enviarCamera, child: const Text('Trocar a câmera do servidor pela minha')),
        TextButton(onPressed: _remover, child: const Text('Remover servidor')),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final e = _estado;
    return Scaffold(
      appBar: AppBar(title: const Text('Meu servidor'), actions: [
        if (_conectado)
          IconButton(tooltip: 'Atualizar', icon: const Icon(Icons.refresh), onPressed: _ocupado ? null : _ler),
        const SizedBox(width: 8),
      ]),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
              if (_ocupado) const LinearProgressIndicator(),
              if (_erro != null)
                Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: _texto(_erro!, cor: Cores.gravando)),
              if (!_conectado)
                ..._achar()
              else if (e != null)
                ..._gravacao(e)
              else if (!_ocupado) ...[
                OutlinedButton(onPressed: _ler, child: const Text('Tentar de novo')),
                TextButton(onPressed: _remover, child: const Text('Procurar outro servidor')),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
