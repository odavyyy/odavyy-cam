import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'config.dart';
import 'demo.dart';
import 'ptz.dart';
import 'tema.dart';

/// As seis posições salvas na câmera, cada uma com nome e foto guardados neste aparelho.
class Posicoes extends StatefulWidget {
  const Posicoes({super.key, required this.config, required this.ptz, required this.foto, required this.aoAvisar});
  final Config config;
  final ControlePtz? ptz;

  /// A imagem que está na tela agora, ou nulo se não há vídeo.
  final Future<Uint8List?> Function() foto;
  final void Function(String texto) aoAvisar;

  @override
  State<Posicoes> createState() => _PosicoesState();
}

class _PosicoesState extends State<Posicoes> {
  /// A câmera leva um tempo para chegar.
  static const _viagem = Duration(seconds: 5);

  bool _salvando = false;
  Timer? _espera;

  Config get _cfg => widget.config;

  String _nome(int n) => _cfg.nomesPosicoes[n] ?? 'Posição $n';

  @override
  void dispose() {
    _espera?.cancel();
    super.dispose();
  }

  Future<void> _fotografar(int n) async {
    try {
      final imagem = await widget.foto();
      if (imagem == null) return;
      final pasta = await getApplicationSupportDirectory();
      final arquivo = File('${pasta.path}${Platform.pathSeparator}posicao_${n}_${DateTime.now().millisecondsSinceEpoch}.jpg');
      await arquivo.writeAsBytes(imagem);
      final antiga = _cfg.fotosPosicoes[n];
      _cfg.fotosPosicoes[n] = arquivo.path;
      await _cfg.salvar();
      if (antiga != null && await File(antiga).exists()) await File(antiga).delete();
      if (mounted) setState(() {});
    } on Object {
      // sem foto a posição continua funcionando
    }
  }

  Future<String?> _pedirNome(int n, {required String titulo, required String explicacao, required String botao}) {
    var nome = _cfg.nomesPosicoes[n] ?? '';
    return showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(titulo),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(explicacao),
          const SizedBox(height: 16),
          TextFormField(
            initialValue: nome,
            maxLength: 20,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Nome', hintText: 'Esquina, portão, garagem…'),
            onChanged: (v) => nome = v,
            onFieldSubmitted: (v) => Navigator.pop(c, v),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, nome), child: Text(botao)),
        ],
      ),
    );
  }

  Future<void> _guardarNome(int n, String nome) async {
    if (nome.trim().isEmpty) {
      _cfg.nomesPosicoes.remove(n);
    } else {
      _cfg.nomesPosicoes[n] = nome.trim();
    }
    if (!modoDemo) await _cfg.salvar();
    if (mounted) setState(() {});
  }

  Future<void> _renomear(int n) async {
    final nome = await _pedirNome(n,
        titulo: 'Nome da posição $n', explicacao: 'Só muda o nome. A câmera não se mexe.', botao: 'Guardar');
    if (nome != null) await _guardarNome(n, nome);
  }

  Future<void> _tocar(int n) async {
    final salvar = _salvando;
    setState(() => _salvando = false);
    String? nome;
    if (salvar) {
      nome = await _pedirNome(n,
          titulo: 'Salvar na posição $n?',
          explicacao: 'O lugar para onde a câmera aponta agora fica gravado nela e substitui o que houver nesse número.',
          botao: 'Salvar');
      if (nome == null || !mounted) return;
    }
    _espera?.cancel();
    try {
      final ok = await widget.ptz?.preset(salvar ? 'SetPreset' : 'GotoPreset', n) ?? false;
      if (!mounted) return;
      if (!ok) return widget.aoAvisar('A câmera recusou o comando');
      if (salvar) {
        await _guardarNome(n, nome!);
        widget.aoAvisar('${_nome(n)} salva');
        await _fotografar(n);
      } else {
        widget.aoAvisar('Indo para ${_nome(n)}');
        // a foto se atualiza quando ela chega, se ninguém mexer no caminho
        final movimentos = widget.ptz!.movimentos;
        _espera = Timer(_viagem, () {
          if (mounted && widget.ptz?.movimentos == movimentos) _fotografar(n);
        });
      }
    } on Object catch (e) {
      widget.aoAvisar('Não consegui falar com a câmera: $e');
    }
  }

  Widget _imagem(int n) {
    final vazio = Center(child: Text('$n', style: const TextStyle(fontSize: 18, color: Cores.apagado)));
    if (modoDemo) return Image.asset('demo/p$n.jpg', fit: BoxFit.cover, errorBuilder: (_, _, _) => vazio);
    final foto = _cfg.fotosPosicoes[n];
    if (foto == null) return vazio;
    return Image.file(File(foto), fit: BoxFit.cover, cacheWidth: 320, errorBuilder: (_, _, _) => vazio);
  }

  Widget _posicao(int n) => Semantics(
        button: true,
        label: _nome(n),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Material(
              color: Cores.elevado,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: _salvando ? Cores.ambar : Cores.linha),
              ),
              child: Stack(fit: StackFit.expand, children: [
                _imagem(n),
                InkWell(onTap: () => _tocar(n), onLongPress: () => _renomear(n), onSecondaryTap: () => _renomear(n)),
              ]),
            ),
          ),
          const SizedBox(height: 4),
          Text(_nome(n),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Cores.texto2)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: Text(_salvando ? 'Toque onde salvar' : 'Posições',
              style: TextStyle(color: _salvando ? Cores.ambar : Cores.texto2)),
        ),
        TextButton(
          onPressed: () => setState(() => _salvando = !_salvando),
          child: Text(_salvando ? 'Cancelar' : 'Salvar atual'),
        ),
      ]),
      const SizedBox(height: 8),
      for (final linha in const [[1, 2, 3], [4, 5, 6]]) ...[
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final n in linha) ...[
            if (n != linha.first) const SizedBox(width: 8),
            Expanded(child: _posicao(n)),
          ],
        ]),
        const SizedBox(height: 8),
      ],
      const Text('Segure uma posição para mudar o nome',
          textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Cores.apagado)),
    ]);
  }
}
