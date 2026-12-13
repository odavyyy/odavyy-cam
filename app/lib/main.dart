import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import 'config.dart';
import 'demo.dart';
import 'marca.dart';
import 'tema.dart';
import 'tela.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  // prints do celular em pé
  if (const bool.fromEnvironment('DEMO_RETRATO')) SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: MaterialApp(
        title: 'oDavyy Cam',
        debugShowCheckedModeBanner: false,
        theme: tema(),
        home: const Inicio(),
      ),
    );
  }
}

/// Carrega a configuração antes de montar a tela.
class Inicio extends StatefulWidget {
  const Inicio({super.key});

  @override
  State<Inicio> createState() => _InicioState();
}

class _InicioState extends State<Inicio> {
  late final Future<Config> _config = _carregar();

  Future<Config> _carregar() async {
    if (!modoDemo) return Config.carregar();
    // DEMO_PRIMEIRA mostra o assistente de configuração
    if (const bool.fromEnvironment('DEMO_PRIMEIRA')) return Config();
    return Config(host: '192.168.1.10', usuario: 'admin', senha: Platform.operatingSystem, lentes: Lente.padraoTripla(), servidorHost: '192.168.1.20', nomesPosicoes: {1: 'Esquina', 2: 'Portão', 3: 'Garagem'});
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Config>(
      future: _config,
      builder: (context, s) => s.hasData
          ? TelaAoVivo(config: s.data!)
          : const Scaffold(body: Center(child: Marca(tamanho: 40))),
    );
  }
}
