import 'package:flutter_test/flutter_test.dart';
import 'package:minhas_cameras/posicoes.dart';

void main() {
  test('a foto da posição só vence depois de uma semana', () {
    final agora = DateTime(2026, 12, 20);
    String foto(Duration idade) => 'C:/x/posicao_2_${agora.subtract(idade).millisecondsSinceEpoch}.jpg';
    expect(fotoVencida(null, agora), isTrue);
    expect(fotoVencida(foto(const Duration(days: 6)), agora), isFalse);
    expect(fotoVencida(foto(const Duration(days: 7)), agora), isTrue);
  });
}
