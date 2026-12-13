"""Gera o banner e os botões da página do GitHub. Precisa do Pillow e das fontes do Windows."""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

DOCS = Path(__file__).resolve().parent.parent / "docs"
FUNDO, PAINEL, LINHA = "#101113", "#1A1C1F", "#2E3135"
AMBAR, TEXTO, APAGADO = "#E8A33D", "#ECEDEF", "#9A9FA8"


def fonte(nome, tamanho):
    return ImageFont.truetype(f"C:/Windows/Fonts/{nome}.ttf", tamanho)


def arredondar(img, raio):
    mascara = Image.new("L", img.size, 0)
    ImageDraw.Draw(mascara).rounded_rectangle([0, 0, *img.size], raio, fill=255)
    img.putalpha(mascara)
    return img


def banner(arquivo, titulo, texto, etiquetas):
    b = Image.new("RGB", (1280, 640), FUNDO)
    d = ImageDraw.Draw(b)

    pc = Image.open(DOCS / "pc.jpg").convert("RGB")
    pc = arredondar(pc.resize((640, round(640 * pc.height / pc.width)), Image.LANCZOS), 14)
    b.paste(pc, (584, 124), pc)
    cel = Image.open(DOCS / "celular.png").convert("RGB")
    cel = cel.crop((0, 70, cel.width, cel.height))  # sem a barra de status
    cel = arredondar(cel.resize((206, round(206 * cel.height / cel.width)), Image.LANCZOS), 18)
    d.rounded_rectangle([1028, 174, 1246, 186 + cel.height], 24, fill=PAINEL, outline=LINHA, width=2)
    b.paste(cel, (1034, 180), cel)

    logo = Image.open(DOCS / "logo.png").convert("RGBA").resize((68, 68), Image.LANCZOS)
    b.paste(logo, (64, 96), logo)
    d.text((148, 130), "oDavyy", font=fonte("segoeuib", 30), fill=TEXTO, anchor="lm")
    d.text((148 + d.textlength("oDavyy ", font=fonte("segoeuib", 30)), 130), "Cam", font=fonte("segoeuib", 30),
           fill=AMBAR, anchor="lm")
    for i, linha in enumerate(titulo):
        d.text((62, 200 + i * 62), linha, font=fonte("segoeuib", 50), fill=TEXTO)
    for i, linha in enumerate(texto):
        d.text((64, 348 + i * 34), linha, font=fonte("segoeui", 22), fill=APAGADO)
    x, y, f = 64, 450, fonte("segoeui", 17)
    for e in etiquetas:
        largura = d.textlength(e, font=f) + 32
        if x + largura > 560:
            x, y = 64, y + 48
        d.rounded_rectangle([x, y, x + largura, y + 36], 18, outline=LINHA, width=2)
        d.text((x + 16, y + 18), e, font=f, fill=TEXTO, anchor="lm")
        x += largura + 10
    b.save(DOCS / arquivo, optimize=True)


def botao(arquivo, titulo, detalhe, principal):
    fundo = f'fill="{AMBAR}"' if principal else f'fill="{PAINEL}" stroke="{AMBAR}" stroke-width="2"'
    cor, cor2 = ("#1C1304", "#3D2B0C") if principal else ("#FFFFFF", "#B9BDC9")
    familia = 'font-family="Segoe UI, -apple-system, Helvetica, Arial, sans-serif"'
    (DOCS / "botoes" / arquivo).write_text(
        f'<svg xmlns="http://www.w3.org/2000/svg" width="330" height="66" viewBox="0 0 330 66" role="img" aria-label="{titulo}">\n'
        f'  <rect x="1" y="1" width="328" height="64" rx="14" {fundo}/>\n'
        f'  <g transform="translate(26 20)" fill="none" stroke="{cor}" stroke-width="2.6" stroke-linecap="round" '
        'stroke-linejoin="round"><path d="M12 3v13"/><path d="M6 11l6 6 6-6"/><path d="M4 22h16"/></g>\n'
        f'  <text x="68" y="30" {familia} font-size="19" font-weight="700" fill="{cor}">{titulo}</text>\n'
        f'  <text x="68" y="50" {familia} font-size="13" fill="{cor2}">{detalhe}</text>\n'
        "</svg>\n", encoding="utf-8")


banner("banner.png", ["Sua câmera Wi-Fi,", "sem nuvem"],
       ["App para Android e Windows que fala direto", "com a câmera pela rede de casa."],
       ["Sem conta", "Sem propaganda", "Câmeras XiongMai (iCSee)"])
banner("banner.en.png", ["Your Wi-Fi camera,", "no cloud"],
       ["An Android and Windows app that talks straight", "to the camera over your home network."],
       ["No account", "No ads", "XiongMai (iCSee) cameras"])
botao("android.svg", "Baixar para Android", "APK · v1.0.8 · 30 MB", True)
botao("windows.svg", "Baixar para Windows", "Instalador .exe · v1.0.8 · 24 MB", False)
botao("android.en.svg", "Download for Android", "APK · v1.0.8 · 30 MB", True)
botao("windows.en.svg", "Download for Windows", "Installer .exe · v1.0.8 · 24 MB", False)
