import 'dart:async';

import 'package:flutter/material.dart';

import 'camera.dart';
import 'config.dart';
import 'demo.dart';
import 'dvrip.dart';
import 'fala.dart';
import 'tema.dart';

String _motivo(Object e) => e is DvripErro ? e.mensagem : 'não consegui falar com a câmera';

typedef _Recursos = ({bool falar, bool sirene, bool luz});

/// Duas perguntas antes de disparar; na segunda o botão só libera depois de 3 segundos.
Future<bool> confirmarSirene(BuildContext context) async {
  Future<bool> perguntar(Widget dialogo) async => await showDialog<bool>(context: context, builder: (_) => dialogo) == true;
  if (!await perguntar(Builder(
    builder: (c) => AlertDialog(
      title: const Text('Disparar a sirene?'),
      content: const Text('A câmera vai tocar o alarme alto. Ele para sozinho em 30 segundos ou quando você tocar de novo.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Continuar')),
      ],
    ),
  ))) {
    return false;
  }
  if (!context.mounted) return false;
  return perguntar(const _CertezaSirene());
}

class _CertezaSirene extends StatefulWidget {
  const _CertezaSirene();

  @override
  State<_CertezaSirene> createState() => _CertezaSireneState();
}

class _CertezaSireneState extends State<_CertezaSirene> {
  int _falta = 3;
  late final Timer _conta = Timer.periodic(const Duration(seconds: 1), (t) {
    setState(() => _falta--);
    if (_falta == 0) t.cancel();
  });

  @override
  void initState() {
    super.initState();
    _conta; // começa a contar ao abrir
  }

  @override
  void dispose() {
    _conta.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Tem certeza?'),
        content: const Text('Todo mundo por perto vai ouvir.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(
            onPressed: _falta > 0 ? null : () => Navigator.pop(context, true),
            child: Text(_falta > 0 ? 'Disparar ($_falta)' : 'Disparar'),
          ),
        ],
      );
}

/// Falar, sirene, luz e infravermelho. Cada botão só aparece se o modelo tiver o recurso.
class Extras extends StatefulWidget {
  const Extras({super.key, required this.config, required this.principal, required this.aoAvisar});
  final Config config;

  /// A lente com som: ela fica muda enquanto se fala, para não dar microfonia.
  final Camera principal;
  final void Function(String texto) aoAvisar;

  @override
  State<Extras> createState() => _ExtrasState();
}

class _ExtrasState extends State<Extras> {
  static _Recursos? _lido;
  static String _lidoDe = '';

  _Recursos? _tem;
  bool _apertado = false, _pronto = false;
  Fala? _fala;
  int _vez = 0; // cada aperto do botão: resposta atrasada de um aperto antigo é descartada
  Timer? _denovo;
  bool _mudei = false; // o som ao vivo foi calado por aqui e precisa voltar
  Timer? _sireneAte;
  Sirene? _uivo;
  bool _ligandoSirene = false;
  bool _luzLigada = false, _infraLigado = false, _ocupado = false;

  Config get _cfg => widget.config;

  Future<T> _naCamera<T>(Future<T> Function(Dvrip d) acao) async {
    final d = await Dvrip.conectar(_cfg);
    try {
      return await acao(d);
    } finally {
      d.fechar();
    }
  }

  @override
  void initState() {
    super.initState();
    _ler();
  }

  Future<void> _ler() async {
    if (modoDemo) {
      _tem = (falar: true, sirene: true, luz: true);
      return;
    }
    if (_lidoDe != _cfg.host) _lido = null;
    try {
      _lido ??= await _naCamera((d) => d.recursos());
      _lidoDe = _cfg.host;
      if (!mounted) return;
      setState(() => _tem = _lido);
      await _lerLuzes();
    } on Object catch (e) {
      // senha recusada: insistir faria a câmera bloquear o aparelho
      if (e is DvripErro && e.login) return;
      // câmera fora do ar: tenta de novo para os botões aparecerem
      if (mounted) _denovo = Timer(const Duration(seconds: 15), _ler);
    }
  }

  @override
  void dispose() {
    _apertado = false;
    _denovo?.cancel();
    _fala?.parar();
    _voltarSom();
    // sair da tela não pode deixar a sirene tocando
    if (_sireneAte != null) _pararSirene();
    super.dispose();
  }

  // comSom muda na hora em que alternarSom é chamado, então apertos seguidos não se atrapalham
  Future<void> _calarSom() async {
    if (_mudei || !widget.principal.comSom) return;
    _mudei = true;
    await widget.principal.alternarSom();
  }

  Future<void> _voltarSom() async {
    if (!_mudei) return;
    _mudei = false;
    if (!widget.principal.comSom) await widget.principal.alternarSom();
  }

  Future<void> _falar(bool sim) async {
    if (sim == _apertado) return;
    setState(() {
      _apertado = sim;
      _pronto = modoDemo && sim;
    });
    final vez = ++_vez;
    if (modoDemo) return;
    if (!sim) {
      final fala = _fala;
      _fala = null;
      await fala?.parar();
      // apertou de novo enquanto fechava: o som continua calado para a nova fala
      if (vez == _vez) await _voltarSom();
      return;
    }
    await _calarSom();
    try {
      final fala = await Fala.abrir(_cfg);
      // soltou antes de a câmera responder
      if (vez != _vez || !mounted) return await fala.parar();
      _fala = fala;
      setState(() => _pronto = true);
    } on Object catch (e) {
      if (vez != _vez || !mounted) return;
      widget.aoAvisar('Não consegui falar: ${_motivo(e)}');
      setState(() => _apertado = false);
      await _voltarSom();
    }
  }

  Future<void> _pararSirene() async {
    _sireneAte?.cancel();
    _sireneAte = null;
    if (mounted) setState(() {});
    if (modoDemo) return;
    final uivo = _uivo;
    _uivo = null;
    try {
      await uivo?.parar();
      await _naCamera((d) => d.sirene(false));
    } on Object catch (e) {
      widget.aoAvisar('Não consegui desligar a sirene: ${_motivo(e)}');
    }
  }

  Future<void> _sirene() async {
    if (_sireneAte != null) return _pararSirene();
    if (_ligandoSirene) return;
    final sim = await confirmarSirene(context);
    if (!sim || !mounted || _ligandoSirene) return;
    setState(() => _ligandoSirene = true);
    try {
      if (!modoDemo) {
        // o som vai pelo alto-falante; o alarme da própria câmera pode estar mudo nas configurações dela
        if (_tem!.falar) _uivo = await Sirene.ligar(_cfg);
        if (_tem!.sirene) {
          final aceitou = await _naCamera((d) => d.sirene(true));
          if (!aceitou && _uivo == null) throw DvripErro('a câmera recusou');
        }
      }
      if (!mounted) {
        await _uivo?.parar();
        return;
      }
      _sireneAte = Timer(const Duration(seconds: 30), _pararSirene);
    } on Object catch (e) {
      // com o som já saindo, a falha é só no alarme da câmera: segue e deixa parar pelo botão
      if (_uivo != null && mounted) {
        _sireneAte = Timer(const Duration(seconds: 30), _pararSirene);
      } else {
        widget.aoAvisar('Não consegui disparar: ${_motivo(e)}');
      }
    }
    if (mounted) setState(() => _ligandoSirene = false);
  }

  static const _acesa = 'KeepOpen', _pretoEBranco = 2;

  /// Se a luz ou o infravermelho já estavam ligados (por este ou por outro aparelho).
  Future<void> _lerLuzes() async {
    await _naCamera((d) async {
      final luz = _tem!.luz ? await d.modoLuz() : null;
      final noite = await d.visaoNoturna();
      if (mounted) {
        setState(() {
          _luzLigada = luz == _acesa;
          _infraLigado = noite == _pretoEBranco;
        });
      }
    });
  }

  /// Liga na hora; apertando de novo, devolve o que a câmera estava usando antes.
  Future<void> _alternar({required bool infra}) async {
    if (_ocupado) return;
    final ligar = !(infra ? _infraLigado : _luzLigada);
    setState(() => _ocupado = true);
    try {
      if (!modoDemo) {
        await _naCamera((d) async {
          bool ok;
          if (infra) {
            if (ligar) {
              final antes = await d.visaoNoturna();
              if (antes != _pretoEBranco) _cfg.noiteAntes = antes;
              // guarda antes de mudar: se o app fechar, ainda dá para desfazer
              await _cfg.salvar();
              ok = await d.mudarVisaoNoturna(_pretoEBranco);
            } else {
              ok = await d.mudarVisaoNoturna(_cfg.noiteAntes ?? (_tem!.luz ? 3 : 0));
            }
          } else {
            if (ligar) {
              final antes = await d.modoLuz();
              if (antes != _acesa) _cfg.luzAntes = antes;
              await _cfg.salvar();
              ok = await d.mudarLuz(_acesa);
            } else {
              ok = await d.mudarLuz(_cfg.luzAntes ?? 'Intelligent');
            }
          }
          if (!ok) throw DvripErro('a câmera recusou');
        });
      }
      infra ? _infraLigado = ligar : _luzLigada = ligar;
    } on Object catch (e) {
      widget.aoAvisar('Não consegui ${ligar ? 'ligar' : 'desligar'}: ${_motivo(e)}');
    }
    if (mounted) setState(() => _ocupado = false);
  }

  Widget _botao(IconData icone, String texto, {bool ativo = false}) => Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: ativo ? Cores.ambar : Cores.elevado,
          border: Border.all(color: Cores.linha),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icone, color: ativo ? Cores.noAmbar : Cores.texto),
          const SizedBox(height: 4),
          Text(texto, style: TextStyle(fontSize: 12, color: ativo ? Cores.noAmbar : Cores.texto)),
        ]),
      );

  Widget _toque(IconData icone, String texto, VoidCallback aoTocar, {bool ativo = false}) => InkWell(
        onTap: aoTocar,
        borderRadius: BorderRadius.circular(8),
        child: _botao(icone, texto, ativo: ativo),
      );

  Widget _linha(List<Widget> botoes) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(children: [
          for (final (i, b) in botoes.indexed) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: b)],
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final tem = _tem;
    if (tem == null) return const SizedBox();
    final som = [
      if (tem.falar)
        Semantics(
          button: true,
          child: Listener(
            onPointerDown: (_) => _falar(true),
            onPointerUp: (_) => _falar(false),
            onPointerCancel: (_) => _falar(false),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: _botao(Icons.mic_none, !_apertado ? 'Segure e fale' : (_pronto ? 'Pode falar' : 'Aguarde…'), ativo: _apertado),
            ),
          ),
        ),
      if (tem.sirene || tem.falar)
        _toque(Icons.campaign_outlined, _sireneAte != null ? 'Parar' : (_ligandoSirene ? 'Aguarde…' : 'Sirene'), _sirene,
            ativo: _sireneAte != null),
    ];
    return Column(children: [
      if (som.isNotEmpty) _linha(som),
      _linha([
        if (tem.luz)
          _toque(Icons.lightbulb_outline, _luzLigada ? 'Apagar luz' : 'Acender luz', () => _alternar(infra: false), ativo: _luzLigada),
        _toque(Icons.nightlight_outlined, _infraLigado ? 'Desligar infra' : 'Infravermelho', () => _alternar(infra: true),
            ativo: _infraLigado),
      ]),
    ]);
  }
}
