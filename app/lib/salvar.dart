import 'dart:io';

import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';

import 'config.dart';

/// Guarda um arquivo onde a pessoa espera achar: a galeria no celular, a pasta de fotos e vídeos no computador.
/// [tipo] é Videos ou Pictures. Devolve o lugar, para o aviso na tela.
Future<String> salvarNoAparelho(Config cfg, String tipo, String nome, Future<void> Function(File destino) escrever) async {
  if (!Platform.isAndroid) {
    final pasta = await Directory(cfg.pastaDe(tipo)).create(recursive: true);
    await escrever(File('${pasta.path}${Platform.pathSeparator}$nome'));
    return pasta.path;
  }
  final temp = File('${(await getTemporaryDirectory()).path}/$nome');
  try {
    await escrever(temp);
    await (tipo == 'Videos' ? Gal.putVideo(temp.path, album: 'Camera') : Gal.putImage(temp.path, album: 'Camera'));
  } finally {
    if (await temp.exists()) await temp.delete();
  }
  return 'Galeria, álbum Camera';
}
