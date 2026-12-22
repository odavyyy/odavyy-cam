/// Movimentos automáticos: voltar para um lugar, visitar outro de tempos em tempos e fazer ronda.
/// Só usa as posições já salvas; nenhuma configuração da câmera é alterada.
class Rotina {
  bool voltar = false, visitar = false, ronda = false;

  /// Posição para onde voltar (o portão) e a visitada de tempos em tempos (os fundos).
  int casa = 1, fundos = 2;

  /// Minutos sem ninguém mexer, intervalo entre as visitas e duração de cada uma.
  int espera = 5, cada = 30, fica = 2;

  /// Posições da ronda, horário em que ela vale e segundos parado em cada uma.
  List<int> pontos = [1, 2];
  int das = 22, ate = 6, parada = 30;

  bool get ligada => voltar || visitar || ronda;

  bool horaDaRonda(int hora) => das == ate || (das < ate ? hora >= das && hora < ate : hora >= das || hora < ate);

  Map<String, dynamic> toJson() => {
        'voltar': voltar, 'visitar': visitar, 'ronda': ronda, 'casa': casa, 'fundos': fundos,
        'espera': espera, 'cada': cada, 'fica': fica, 'pontos': pontos, 'das': das, 'ate': ate, 'parada': parada,
      };

  static Rotina de(Object? json) {
    final r = Rotina();
    if (json is! Map) return r;
    // número fora do esperado (arquivo mexido à mão) fica no padrão
    int n(String nome, int padrao, int min, int max) =>
        switch (json[nome]) { final int v when v >= min && v <= max => v, _ => padrao };
    r
      ..voltar = json['voltar'] == true
      ..visitar = json['visitar'] == true
      ..ronda = json['ronda'] == true
      ..casa = n('casa', r.casa, 1, 255)
      ..fundos = n('fundos', r.fundos, 1, 255)
      ..espera = n('espera', r.espera, 1, 1440)
      ..cada = n('cada', r.cada, 1, 1440)
      ..fica = n('fica', r.fica, 1, 1440)
      ..pontos = [if (json['pontos'] case final List<Object?> p) ...p.whereType<int>()]
      ..das = n('das', r.das, 0, 23)
      ..ate = n('ate', r.ate, 0, 23)
      ..parada = n('parada', r.parada, 5, 3600);
    return r;
  }
}

/// Decide para onde a câmera vai agora. Chame [decidir] a cada poucos segundos.
class Vigia {
  Vigia(this.rotina, DateTime agora)
      : _uso = agora,
        _visita = agora;

  final Rotina rotina;
  DateTime _uso, _visita;
  DateTime? _fimDaVisita, _envio;
  int? _alvo;
  int _ponto = -1;

  /// Alguém mexeu na câmera: espera de novo antes de fazer qualquer coisa.
  void usou(DateTime agora) {
    _uso = agora;
    _alvo = null;
    _fimDaVisita = null;
  }

  /// A posição para mandar a câmera, ou nulo para não mexer.
  int? decidir(DateTime agora) {
    if (!rotina.ligada || agora.difference(_uso) < Duration(minutes: rotina.espera)) return null;
    final passado = _envio == null ? const Duration(days: 1) : agora.difference(_envio!);

    if (rotina.ronda && rotina.pontos.isNotEmpty && rotina.horaDaRonda(agora.hour)) {
      if (_alvo != null && passado < Duration(seconds: rotina.parada)) return null;
      _ponto = (_ponto + 1) % rotina.pontos.length;
      return _ir(rotina.pontos[_ponto], agora);
    }

    if (rotina.visitar) {
      if (_fimDaVisita == null && agora.difference(_visita) >= Duration(minutes: rotina.cada)) {
        _visita = agora;
        _fimDaVisita = agora.add(Duration(minutes: rotina.fica));
        return _ir(rotina.fundos, agora);
      }
      if (_fimDaVisita != null) {
        if (agora.isBefore(_fimDaVisita!)) return null;
        _fimDaVisita = null;
        return _ir(rotina.casa, agora);
      }
    }

    // manda uma vez só: repetir puxaria a câmera de quem estiver olhando de outro aparelho
    if (rotina.voltar && _alvo != rotina.casa) return _ir(rotina.casa, agora);
    return null;
  }

  int _ir(int posicao, DateTime agora) {
    _alvo = posicao;
    _envio = agora;
    return posicao;
  }
}
