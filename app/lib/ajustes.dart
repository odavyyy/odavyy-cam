import 'package:flutter/material.dart';

import 'config.dart';
import 'atualizacao.dart';
import 'demo.dart';
import 'dvrip.dart';
import 'marca.dart';
import 'onde_gravar.dart';
import 'tela_servidor.dart';
import 'tema.dart';

enum _Formato { uma, tripla, outro }

/// Primeira configuração e ajustes: 1) conectar, 2) dizer como a câmera é.
class TelaAjustes extends StatefulWidget {
  const TelaAjustes({super.key, required this.config});
  final Config config;

  @override
  State<TelaAjustes> createState() => _TelaAjustesState();
}

class _TelaAjustesState extends State<TelaAjustes> {
  late final _ip = TextEditingController(text: widget.config.host);
  late final _usuario = TextEditingController(text: widget.config.usuario);
  late final _senha = TextEditingController(text: widget.config.senha);
  late List<Lente> _lentes = [for (final l in widget.config.lentes) Lente(l.nome, movel: l.movel)];
  late bool _lados = widget.config.inverterLados;
  late bool _vertical = widget.config.inverterVertical;
  late _Formato _formato = _formatoDe(_lentes);
  late bool _conectado = widget.config.completa;
  bool _procurando = false, _testando = false, _verSenha = false;
  List<String> _achadas = [];
  String? _busca;
  String? _aviso;
  bool _erro = false;

  static _Formato _formatoDe(List<Lente> l) {
    if (l.length == 1) return _Formato.uma;
    if (l.length == 3 && l[0].movel && !l[1].movel && !l[2].movel) return _Formato.tripla;
    return _Formato.outro;
  }

  @override
  void initState() {
    super.initState();
    // primeira vez: já começa procurando, sem o usuário precisar saber o IP
    if (!widget.config.completa) _procurar();
  }

  @override
  void dispose() {
    _ip.dispose();
    _usuario.dispose();
    _senha.dispose();
    super.dispose();
  }

  void _dizer(String texto, {bool erro = false}) => setState(() {
        _aviso = texto;
        _erro = erro;
      });

  Config _rascunho() => Config(
        host: _ip.text.trim(),
        usuario: _usuario.text.trim(),
        senha: _senha.text,
        portaRtsp: widget.config.portaRtsp,
        portaDvrip: widget.config.portaDvrip,
      );

  Future<void> _procurar() async {
    setState(() {
      _procurando = true;
      _busca = null;
      _achadas = [];
    });
    var achadas = <String>[];
    String? recado;
    try {
      final redes = modoDemo ? {'192.168.1'} : await redesLocais();
      if (redes.isEmpty) {
        recado = 'Este aparelho não está no Wi-Fi. Entre no mesmo Wi-Fi da câmera e procure de novo.';
      } else {
        achadas = modoDemo ? ['192.168.1.10'] : await procurarCameras(widget.config.portaDvrip, redes);
        if (achadas.isEmpty) {
          recado = 'Nenhuma câmera respondeu. Confira se ela está ligada e no mesmo Wi-Fi que este aparelho.';
        }
      }
    } on Object {
      recado = 'Não consegui procurar na rede. Digite o endereço abaixo.';
    }
    if (!mounted) return;
    setState(() {
      _procurando = false;
      _achadas = achadas;
      _busca = recado;
      if (achadas.length == 1 && _ip.text.isEmpty) _ip.text = achadas.first;
    });
  }

  /// Uma única tentativa de login: insistir com senha errada faz a câmera bloquear o aparelho.
  Future<void> _conectar() async {
    final cfg = _rascunho();
    setState(() {
      _testando = true;
      _aviso = null;
    });
    try {
      final d = await Dvrip.conectar(cfg);
      var moveis = <int>{};
      try {
        moveis = await d.canaisMoveis();
      } on Object {
        // sem essa informação, o usuário marca à mão
      }
      final canais = d.canais;
      // sem resposta sobre o motor, supõe que a primeira lente é a que gira
      if (moveis.isEmpty) moveis = {0};
      d.fechar();
      if (!mounted) return;
      final primeiraVez = !widget.config.completa;
      setState(() {
        _testando = false;
        _conectado = true;
        if (primeiraVez || canais != _lentes.length) {
          _lentes = [
            for (var i = 0; i < canais; i++)
              Lente(
                canais == 1 ? 'Câmera' : (moveis.contains(i) ? 'Móvel' : 'Fixa ${moveis.contains(0) ? i : i + 1}'),
                movel: moveis.contains(i),
              ),
          ];
          _formato = _formatoDe(_lentes);
        }
      });
      _dizer('Conectado. A câmera informa $canais ${canais == 1 ? 'lente' : 'lentes'}.');
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _testando = false;
        _conectado = false;
      });
      _dizer(e is DvripErro ? e.mensagem : 'Não consegui falar com a câmera em ${cfg.host}.', erro: true);
    }
  }

  Future<void> _salvar() async {
    final c = widget.config;
    final novo = _rascunho();
    // mudou o login depois de conectar: precisa testar de novo
    if (novo.host != c.host || novo.usuario != c.usuario || novo.senha != c.senha) {
      await _conectar();
      if (!_conectado) return;
    }
    c
      ..host = novo.host
      ..usuario = novo.usuario
      ..senha = novo.senha
      ..lentes = _lentes
      ..inverterLados = _lados
      ..inverterVertical = _vertical;
    if (!modoDemo) await c.salvar();
    if (mounted) Navigator.pop(context, true);
  }

  void _escolher(_Formato f) => setState(() {
        _formato = f;
        if (f == _Formato.uma) {
          _lentes = [Lente('Câmera', movel: _lentes.first.movel)];
        } else if (f == _Formato.tripla) {
          _lentes = Lente.padraoTripla();
        }
      });

  void _quantas(int n) => setState(() {
        _lentes = [for (var i = 0; i < n; i++) i < _lentes.length ? _lentes[i] : Lente('Câmera ${i + 1}')];
      });

  Widget _titulo(String texto) => Padding(
        padding: const EdgeInsets.only(top: 32, bottom: 12),
        child: Text(texto, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
      );

  Widget _ajuda(String titulo, List<String> itens) => Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 8),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          title: Text(titulo, style: const TextStyle(color: Cores.texto2, fontSize: 14)),
          children: [
            for (final (i, t) in itens.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text('${i + 1}. $t', style: const TextStyle(color: Cores.apagado, height: 1.4)),
              ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final primeira = !widget.config.completa;
    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: !primeira, title: primeira ? const Marca() : const Text('Ajustes')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
              children: [
                if (primeira)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: TextButton.icon(
                      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TelaServidor(config: widget.config))),
                      icon: const Icon(Icons.dns_outlined, size: 18),
                      label: const Text('Já tenho um servidor gravando'),
                    ),
                  ),
                _titulo('1. Achar a câmera'),
                const Text('Deixe este aparelho no mesmo Wi-Fi da câmera.', style: TextStyle(color: Cores.texto2)),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _procurando ? null : _procurar,
                  icon: _procurando
                      ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.wifi_find, size: 18),
                  label: Text(_procurando ? 'Procurando no seu Wi-Fi…' : 'Procurar câmeras no meu Wi-Fi'),
                ),
                for (final ip in _achadas)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                    leading: const Icon(Icons.videocam_outlined),
                    title: Text('Câmera em $ip'),
                    trailing: _ip.text == ip ? const Icon(Icons.check, color: Cores.ambar) : null,
                    onTap: () => setState(() => _ip.text = ip),
                  ),
                if (_busca != null)
                  Padding(padding: const EdgeInsets.only(top: 8), child: Text(_busca!, style: const TextStyle(color: Cores.gravando))),
                const SizedBox(height: 16),
                TextField(
                  controller: _ip,
                  keyboardType: TextInputType.url,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Endereço IP da câmera',
                    hintText: 'preenchido pela busca, ou digite',
                  ),
                ),
                _ajuda('A busca não achou. Onde vejo o IP?', const [
                  'Abra a página do seu roteador e procure a lista de aparelhos conectados.',
                  'Ou veja no iCSee, nas informações do aparelho, em rede.',
                  'O IP é um número como 192.168.1.10. Ele pode mudar quando o roteador reinicia: é só procurar de novo aqui.',
                ]),
                _titulo('2. Entrar na câmera'),
                TextField(controller: _usuario, autocorrect: false, decoration: const InputDecoration(labelText: 'Usuário', hintText: 'admin')),
                const SizedBox(height: 12),
                TextField(
                  controller: _senha,
                  obscureText: !_verSenha,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: 'Senha',
                    suffixIcon: IconButton(
                      tooltip: _verSenha ? 'Esconder senha' : 'Mostrar senha',
                      icon: Icon(_verSenha ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                      onPressed: () => setState(() => _verSenha = !_verSenha),
                    ),
                  ),
                ),
                _ajuda('Onde acho o usuário e a senha?', const [
                  'São os da própria câmera, não os da sua conta no iCSee. A senha é a que foi criada quando a câmera foi adicionada ao aplicativo.',
                  'O usuário costuma ser admin. Algumas câmeras criam um usuário com letras aleatórias: veja nas informações do aparelho dentro do iCSee.',
                  'Se esqueceu a senha, redefina pelo aplicativo da câmera. Não fique chutando: depois de algumas tentativas erradas ela bloqueia o aparelho por um tempo.',
                ]),
                if (_aviso != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_aviso!, style: TextStyle(color: _erro ? Cores.gravando : Cores.texto2)),
                  ),
                const SizedBox(height: 16),
                if (!_conectado)
                  FilledButton(onPressed: _testando ? null : _conectar, child: Text(_testando ? 'Conectando…' : 'Conectar'))
                else ...[
                  _titulo('3. Como é a sua câmera'),
                  SegmentedButton<_Formato>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: _Formato.uma, label: Text('1 lente')),
                      ButtonSegment(value: _Formato.tripla, label: Text('3 lentes')),
                      ButtonSegment(value: _Formato.outro, label: Text('Outra')),
                    ],
                    selected: {_formato},
                    onSelectionChanged: (s) => _escolher(s.first),
                  ),
                  if (_formato == _Formato.tripla)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text('Uma que gira e duas fixas, no mesmo aparelho', style: TextStyle(color: Cores.apagado)),
                    ),
                  if (_formato == _Formato.outro) ...[
                    const SizedBox(height: 16),
                    Row(children: [
                      const Expanded(child: Text('Quantas lentes')),
                      for (var n = 1; n <= 4; n++)
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: n == _lentes.length
                              ? FilledButton(onPressed: () {}, style: FilledButton.styleFrom(minimumSize: const Size(44, 40), padding: EdgeInsets.zero), child: Text('$n'))
                              : OutlinedButton(onPressed: () => _quantas(n), style: OutlinedButton.styleFrom(padding: EdgeInsets.zero), child: Text('$n')),
                        ),
                    ]),
                  ],
                  const SizedBox(height: 16),
                  for (final (i, lente) in _lentes.indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Row(children: [
                        Expanded(
                          child: TextFormField(
                            key: ValueKey('${identityHashCode(lente)}'),
                            initialValue: lente.nome,
                            decoration: InputDecoration(labelText: 'Nome da lente ${i + 1}'),
                            onChanged: (v) => lente.nome = v.trim().isEmpty ? 'Câmera ${i + 1}' : v.trim(),
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Text('Gira', style: TextStyle(color: Cores.texto2)),
                        Switch(value: lente.movel, onChanged: (v) => setState(() => lente.movel = v)),
                      ]),
                    ),
                  if (_lentes.any((l) => l.movel)) ...[
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Inverter esquerda e direita'),
                      subtitle: const Text('Ligue se a câmera vai para o lado contrário', style: TextStyle(color: Cores.apagado)),
                      value: _lados,
                      onChanged: (v) => setState(() => _lados = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Inverter cima e baixo'),
                      value: _vertical,
                      onChanged: (v) => setState(() => _vertical = v),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(onPressed: _testando ? null : _salvar, child: Text(_testando ? 'Conectando…' : 'Salvar')),
                ],
                if (!primeira || widget.config.servidorHost.isNotEmpty) ...[
                  _titulo('Onde salvar as gravações'),
                  AjustesGravacao(config: widget.config),
                ],
                const SizedBox(height: 48),
                const Atualizacao(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
