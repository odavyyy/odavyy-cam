"""Desenha a marca do oDavyy Cam (cantos de visor + lente) e gera os ícones. Só biblioteca padrão."""
import struct
import zlib
from pathlib import Path

RAIZ = Path(__file__).parent.parent
FUNDO, AMBAR = (22, 23, 25), (232, 163, 61)


def cobertura(x, y):
    """Coordenadas de 0 a 1. Devolve None (transparente) ou a cor do ponto."""
    # quadrado de cantos arredondados
    r = 0.22
    dx, dy = max(r - x, x - (1 - r), 0), max(r - y, y - (1 - r), 0)
    if dx * dx + dy * dy > r * r:
        return None
    # lente
    d = ((x - .5) ** 2 + (y - .5) ** 2) ** .5
    if d <= .085 or .135 <= d <= .185:
        return AMBAR
    # cantos do visor
    ax, ay = min(x, 1 - x), min(y, 1 - y)
    ini, fim, esp = .17, .38, .065
    if (ini <= ax <= ini + esp and ini <= ay <= fim) or (ini <= ay <= ini + esp and ini <= ax <= fim):
        return AMBAR
    return FUNDO


def png(lado, amostras=4):
    linhas = bytearray()
    for j in range(lado):
        linhas.append(0)
        for i in range(lado):
            soma, n = [0, 0, 0], 0
            for a in range(amostras):
                for b in range(amostras):
                    cor = cobertura((i + (a + .5) / amostras) / lado, (j + (b + .5) / amostras) / lado)
                    if cor:
                        n += 1
                        soma = [s + c for s, c in zip(soma, cor)]
            linhas += bytes([s // n if n else 0 for s in soma] + [255 * n // amostras ** 2])

    def bloco(tipo, dados):
        return struct.pack(">I", len(dados)) + tipo + dados + struct.pack(">I", zlib.crc32(tipo + dados))

    return (b"\x89PNG\r\n\x1a\n" + bloco(b"IHDR", struct.pack(">IIBBBBB", lado, lado, 8, 6, 0, 0, 0)) +
            bloco(b"IDAT", zlib.compress(bytes(linhas), 9)) + bloco(b"IEND", b""))


def ico(lados):
    imagens = [png(n) for n in lados]
    pos = 6 + 16 * len(lados)
    cab, corpo = struct.pack("<HHH", 0, 1, len(lados)), b""
    for n, img in zip(lados, imagens):
        cab += struct.pack("<BBBBHHII", n % 256, n % 256, 0, 0, 1, 32, len(img), pos)
        pos += len(img)
        corpo += img
    return cab + corpo


if __name__ == "__main__":
    (RAIZ / "docs").mkdir(exist_ok=True)
    (RAIZ / "docs" / "logo.png").write_bytes(png(512))
    (RAIZ / "app" / "windows" / "runner" / "resources" / "app_icon.ico").write_bytes(ico([16, 32, 48, 64, 256]))
    for pasta, lado in [("mdpi", 48), ("hdpi", 72), ("xhdpi", 96), ("xxhdpi", 144), ("xxxhdpi", 192)]:
        (RAIZ / "app" / "android" / "app" / "src" / "main" / "res" / f"mipmap-{pasta}" / "ic_launcher.png").write_bytes(png(lado))
    print("ícones gerados")
