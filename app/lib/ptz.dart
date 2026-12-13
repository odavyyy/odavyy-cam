import 'config.dart';
import 'dvrip.dart';

/// Comandos de movimento numa única conexão, sempre em ordem (o "parar" nunca passa na frente do "mover").
class ControlePtz {
  ControlePtz(this.cfg);

  final Config cfg;
  Dvrip? _conexao;
  Future<void> _fila = Future.value();
  int passo = 5;

  Future<T> _naFila<T>(Future<T> Function(Dvrip d) acao) {
    final resultado = _fila.then((_) async {
      var d = _conexao;
      if (d == null || d.fechada) d = _conexao = await Dvrip.conectar(cfg);
      try {
        return await acao(d);
      } on Object {
        d.fechar();
        rethrow;
      }
    });
    _fila = resultado.then((_) {}, onError: (_) {});
    return resultado;
  }

  /// Há câmeras que entendem os lados ao contrário; o ajuste fica na configuração.
  String _real(String d) => switch (d) {
        'DirectionLeft' when cfg.inverterLados => 'DirectionRight',
        'DirectionRight' when cfg.inverterLados => 'DirectionLeft',
        'DirectionUp' when cfg.inverterVertical => 'DirectionDown',
        'DirectionDown' when cfg.inverterVertical => 'DirectionUp',
        _ => d,
      };

  /// Um clique curto ainda precisa mover de forma visível.
  static const _minimo = Duration(milliseconds: 350);
  DateTime _inicio = DateTime(0);

  String? _movendo;

  /// Sobe a cada comando de movimento: serve para saber se a câmera saiu do lugar.
  int movimentos = 0;

  Future<void> comecar(String direcao) => _naFila((d) async {
        _movendo = direcao;
        movimentos++;
        await d.mover(_real(direcao), comecar: true, passo: passo);
        _inicio = DateTime.now();
      });

  Future<void> parar(String direcao) => _naFila((d) async {
        final falta = _minimo - DateTime.now().difference(_inicio);
        if (falta > Duration.zero) await Future<void>.delayed(falta);
        await d.mover(_real(direcao), comecar: false, passo: passo);
        _movendo = null;
      });

  Future<bool> preset(String comando, int numero) {
    if (comando == 'GotoPreset') movimentos++;
    return _naFila((d) => d.preset(comando, numero));
  }

  /// Nunca fecha com o motor girando.
  Future<void> fechar() async {
    final direcao = _movendo;
    if (direcao != null) {
      try {
        await parar(direcao);
      } on Object {
        // sem rede não há o que fazer
      }
    }
    await _fila;
    _conexao?.fechar();
  }
}
