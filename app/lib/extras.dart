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

/// Falar, sirene e luz. Cada botão só aparece se o modelo tiver o recurso.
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
  bool _apertado = false;
  Fala? _fala;
  int _vez = 0; // cada aperto do botão: resposta atrasada de um aperto antigo é descartada
  Timer? _denovo;
  bool _som = false;
  Timer? _sireneAte;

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
      if (mounted) setState(() => _tem = _lido);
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
    // sair da tela não pode deixar a sirene tocando
    if (_sireneAte != null) _pararSirene();
    super.dispose();
  }

  Future<void> _falar(bool sim) async {
    if (sim == _apertado) return;
    setState(() => _apertado = sim);
    final vez = ++_vez;
    if (modoDemo) return;
    if (!sim) {
      final fala = _fala;
      _fala = null;
      await fala?.parar();
      if (_som) await widget.principal.alternarSom();
      _som = false;
      return;
    }
    _som = widget.principal.comSom;
    if (_som) await widget.principal.alternarSom();
    try {
      final fala = await Fala.abrir(_cfg);
      // soltou antes de a câmera responder
      if (vez != _vez || !mounted) return await fala.parar();
      _fala = fala;
      widget.aoAvisar('Pode falar');
    } on Object catch (e) {
      widget.aoAvisar('Não consegui falar: ${_motivo(e)}');
      if (_som) await widget.principal.alternarSom();
      _som = false;
      if (mounted) setState(() => _apertado = false);
    }
  }

  Future<void> _pararSirene() async {
    _sireneAte?.cancel();
    _sireneAte = null;
    if (mounted) setState(() {});
    if (modoDemo) return;
    try {
      await _naCamera((d) => d.sirene(false));
    } on Object catch (e) {
      widget.aoAvisar('Não consegui desligar a sirene: ${_motivo(e)}');
    }
  }

  Future<void> _sirene() async {
    if (_sireneAte != null) return _pararSirene();
    final sim = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Disparar a sirene?'),
        content: const Text('A câmera vai tocar o alarme alto. Ele para sozinho em 30 segundos ou quando você tocar de novo.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Disparar')),
        ],
      ),
    );
    if (sim != true || !mounted) return;
    try {
      if (!modoDemo && !await _naCamera((d) => d.sirene(true))) throw DvripErro('a câmera recusou');
      if (!mounted) return;
      setState(() => _sireneAte = Timer(const Duration(seconds: 30), _pararSirene));
    } on Object catch (e) {
      widget.aoAvisar('Não consegui disparar: ${_motivo(e)}');
    }
  }

  void _luzes() => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => _Luzes(temLuz: _tem!.luz, naCamera: _naCamera),
      );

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

  @override
  Widget build(BuildContext context) {
    final tem = _tem;
    if (tem == null) return const SizedBox();
    final botoes = [
      if (tem.falar)
        Semantics(
          button: true,
          child: Listener(
            onPointerDown: (_) => _falar(true),
            onPointerUp: (_) => _falar(false),
            onPointerCancel: (_) => _falar(false),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: _botao(Icons.mic_none, _apertado ? 'Falando' : 'Segure e fale', ativo: _apertado),
            ),
          ),
        ),
      if (tem.sirene)
        InkWell(
          onTap: _sirene,
          borderRadius: BorderRadius.circular(8),
          child: _botao(Icons.campaign_outlined, _sireneAte != null ? 'Parar' : 'Sirene', ativo: _sireneAte != null),
        ),
      InkWell(onTap: _luzes, borderRadius: BorderRadius.circular(8), child: _botao(Icons.lightbulb_outline, 'Luz e noite')),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(children: [
        for (final (i, b) in botoes.indexed) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: b)],
      ]),
    );
  }
}

/// Escolha da luz branca e da visão noturna, mostrando o que a câmera está usando agora.
class _Luzes extends StatefulWidget {
  const _Luzes({required this.temLuz, required this.naCamera});
  final bool temLuz;
  final Future<T> Function<T>(Future<T> Function(Dvrip d) acao) naCamera;

  @override
  State<_Luzes> createState() => _LuzesState();
}

class _LuzesState extends State<_Luzes> {
  static const _luz = {
    'Close': 'Apagada',
    'KeepOpen': 'Acesa',
    'Auto': 'Automática',
    'Timing': 'No horário',
    'Intelligent': 'Inteligente',
  };
  static const _noite = {
    3: 'Inteligente (acende quando vê alguém)',
    5: 'Infravermelho automático',
    2: 'Preto e branco',
    1: 'Sempre colorida',
    0: 'Automática da câmera',
    4: 'Luz branca automática',
  };

  String? _modoLuz;
  int? _modoNoite;
  String? _erro;
  bool _ocupado = true;

  @override
  void initState() {
    super.initState();
    _ler();
  }

  Future<void> _ler() async {
    try {
      if (modoDemo) {
        _modoLuz = 'Intelligent';
        _modoNoite = 3;
      } else {
        await widget.naCamera((d) async {
          if (widget.temLuz) _modoLuz = await d.modoLuz();
          _modoNoite = await d.visaoNoturna();
        });
      }
    } on Object catch (e) {
      _erro = _motivo(e);
    }
    if (mounted) setState(() => _ocupado = false);
  }

  Future<void> _mudar(Future<bool> Function(Dvrip d) acao, VoidCallback aplicar) async {
    setState(() => _ocupado = true);
    try {
      if (!modoDemo && !await widget.naCamera(acao)) throw DvripErro('a câmera recusou');
      aplicar();
      _erro = null;
    } on Object catch (e) {
      _erro = _motivo(e);
    }
    if (mounted) setState(() => _ocupado = false);
  }

  Widget _grupo<T>(String titulo, Map<T, String> opcoes, T? atual, void Function(T v) escolher) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo, style: const TextStyle(color: Cores.texto2)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final o in opcoes.entries)
              ChoiceChip(label: Text(o.value), selected: atual == o.key, onSelected: _ocupado ? null : (_) => escolher(o.key)),
          ]),
          const SizedBox(height: 16),
        ],
      );

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (widget.temLuz)
              _grupo('Luz branca', _luz, _modoLuz, (v) => _mudar((d) => d.mudarLuz(v), () => _modoLuz = v)),
            _grupo('Visão noturna', _noite, _modoNoite, (v) => _mudar((d) => d.mudarVisaoNoturna(v), () => _modoNoite = v)),
            Text(_erro ?? (_ocupado ? 'Falando com a câmera…' : 'A escolha fica salva na câmera.'),
                style: TextStyle(color: _erro == null ? Cores.apagado : Cores.gravando, fontSize: 12)),
          ]),
        ),
      );
}
