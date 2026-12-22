// Os vídeos do servidor vistos como um dia contínuo: trechos, horários e movimentos.

const segundosDoDia = 86400;

/// O gravador corta a cada 5 minutos.
const trechoPadrao = 300;

/// Segundo do dia em que o arquivo começa: "2026-12-13/14-35-00.mp4" → 52500.
int segundoDo(String nome) {
  final h = nome.split('/').last.replaceFirst('.mp4', '').split('-').map(int.parse).toList();
  return h[0] * 3600 + h[1] * 60 + h[2];
}

String relogio(int s, {bool segundos = false}) {
  String d(int n) => n.toString().padLeft(2, '0');
  return '${d(s ~/ 3600)}:${d(s ~/ 60 % 60)}${segundos ? ':${d(s % 60)}' : ''}';
}

String duracaoEscrita(int s) {
  if (s < 60) return '$s s';
  if (s < 3600) return s % 60 == 0 ? '${s ~/ 60} min' : '${s ~/ 60} min ${s % 60} s';
  return s % 3600 < 60 ? '${s ~/ 3600} h' : '${s ~/ 3600} h ${s ~/ 60 % 60} min';
}

String rotuloDoDia(String dia, DateTime hoje) {
  final d = DateTime.tryParse(dia);
  if (d == null) return dia;
  // em UTC, um dia tem sempre 24 horas: a troca do horário de verão não atrapalha a conta
  final atras = DateTime.utc(hoje.year, hoje.month, hoje.day).difference(DateTime.utc(d.year, d.month, d.day)).inDays;
  if (atras == 0) return 'Hoje';
  if (atras == 1) return 'Ontem';
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
}

/// Um arquivo de vídeo do servidor.
class Trecho {
  const Trecho(this.nome, {required this.inicio, required this.duracao, this.bytes = 0, this.movimento, this.miniatura = false});
  final String nome;
  final int inicio, duracao, bytes;

  /// Nulo enquanto o servidor não olhou este trecho, ou se ele não sabe fazer isso.
  final bool? movimento;
  final bool miniatura;

  int get fim => inicio + duracao;

  /// Na ordem em que o servidor manda: do mais novo para o mais antigo.
  static List<Trecho> deLista(List<Map<String, dynamic>> videos) {
    final lista = <Trecho>[];
    for (final v in videos) {
      final nome = v['nome'] as String, inicio = segundoDo(nome);
      // uma queda de sinal encurta o trecho: ele nunca passa do começo do seguinte
      final ate = lista.isEmpty ? segundosDoDia : lista.last.inicio;
      final medida = (v['segundos'] as num?)?.toInt() ?? trechoPadrao;
      lista.add(Trecho(nome,
          inicio: inicio,
          duracao: medida.clamp(1, ate - inicio < 1 ? 1 : ate - inicio),
          bytes: (v['bytes'] as num? ?? 0).toInt(),
          movimento: v['movimento'] as bool?,
          miniatura: v['miniatura'] == true));
    }
    return lista;
  }
}

/// Um movimento, em segundos do dia.
class Evento {
  const Evento(this.inicio, this.fim, {this.video = ''});
  factory Evento.de(Map<String, dynamic> j) =>
      Evento((j['inicio'] as num).toInt(), (j['fim'] as num).toInt(), video: j['video'] as String? ?? '');
  final int inicio, fim;

  /// O arquivo onde começa.
  final String video;

  int get duracao => fim - inicio + 1;
}

/// Começa um pouco antes, para dar tempo de ver a pessoa chegando.
const folgaDoEvento = 3;

/// Qual trecho tem o segundo [s] do dia, e quanto pular dentro dele. [trechos] vem do mais novo para o mais antigo.
/// Caindo num buraco, vai para o que foi gravado em seguida; [voltando], para o fim do que veio antes.
(int, Duration) trechoEm(List<Trecho> trechos, int s, {bool voltando = false}) {
  for (final (i, t) in trechos.indexed) {
    if (s < t.inicio) continue;
    if (s < t.fim) return (i, Duration(seconds: s - t.inicio));
    if (voltando) return (i, Duration(seconds: t.duracao > 10 ? t.duracao - 10 : 0));
    return (i > 0 ? i - 1 : 0, Duration.zero);
  }
  return (trechos.length - 1, Duration.zero);
}

/// O próximo ponto a mostrar quando se assiste só aos movimentos.
/// Nulo = continue tocando; -1 = acabaram os movimentos.
int? pularPara(List<Evento> eventos, int agora) {
  for (final e in eventos) {
    if (agora > e.fim + folgaDoEvento) continue;
    final de = e.inicio - folgaDoEvento;
    // perto do próximo não vale o salto: o vídeo só recomeça em quadros completos, e pularia de novo
    return de - agora < 6 ? null : de;
  }
  return -1;
}

Evento? eventoDepois(List<Evento> eventos, int agora) {
  for (final e in eventos) {
    if (e.inicio - folgaDoEvento > agora + 1) return e;
  }
  return null;
}

/// Logo depois de abrir um movimento, "anterior" vai ao de trás; no meio dele, volta ao começo.
Evento? eventoAntes(List<Evento> eventos, int agora) {
  for (final e in eventos.reversed) {
    if (e.inicio + 2 < agora) return e;
  }
  return null;
}
