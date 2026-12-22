"""Servidor de gravação do oDavyy Cam: roda em qualquer computador que fique ligado.

Grava a câmera em MP4 de 5 minutos. Tudo é configurado pelo app: os dados da câmera, onde
salvar, por quanto tempo, o limite em GB e o liga/desliga. A gravação começa desligada.

Só usa a biblioteca padrão do Python e o ffmpeg (Windows, Linux ou Termux no Android).
Cada trecho pronto é olhado uma vez, aqui mesmo: ganha índice, miniatura e a lista de movimentos.
Qualidade: "hd" (fluxo principal) ou "eco" (secundário, gasta bem menos).
"python gravar.py --mostrar" diz o endereço e o código para digitar no app.
Para encerrar: criar o arquivo "parar" nesta pasta (o parar_gravacao.bat faz isso).
"""
import datetime as dt
import functools
import hmac
import json
import os
import re
import secrets
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, quote, unquote, urlsplit

AQUI = Path(__file__).parent
ARQ_CFG = AQUI.parent / "config.local.json"


def ler_config():
    """Arquivo estragado não impede o gravador de abrir: fica guardado de lado e a configuração recomeça."""
    if not ARQ_CFG.exists():
        return {}
    try:
        cfg = json.loads(ARQ_CFG.read_text(encoding="utf-8-sig"))
        if isinstance(cfg, dict):
            return cfg
    except ValueError:
        pass
    shutil.copyfile(ARQ_CFG, ARQ_CFG.with_name(ARQ_CFG.name + ".ruim"))
    return {}


CFG = ler_config()
# None enquanto o usuário não escolher onde gravar
PASTA = Path(CFG["gravacao_pasta"]) / "movel" if CFG.get("gravacao_pasta") else None
MINIMO_LIVRE_GB = float(CFG.get("gravacao_minimo_livre_gb", 5))
PORTA = int(CFG.get("servidor_porta", 8780))
PARAR = AQUI / "parar"
LIGADO = AQUI / "ligado"  # só grava enquanto este arquivo existir
LOG = AQUI / "gravador.log"
VERSAO = 3  # o app usa para saber o que este servidor sabe fazer
NOME_VIDEO = re.compile(r"\d{4}-\d{2}-\d{2}/\d{2}-\d{2}-\d{2}\.mp4")
SEM_DADOS_S = 60  # ffmpeg aberto sem o vídeo crescer por este tempo: travou
ESPERA_REDE_S = 10  # sem Wi-Fi ou câmera desligada: confere de novo neste intervalo
gravando = False  # só é verdade com o arquivo de vídeo crescendo
trava_limpeza = threading.Lock()
trava_config = threading.Lock()
trava_clipe = threading.Lock()
clipes_abertos = set()  # pastas temporárias dos clipes que estão sendo feitos ou enviados
falhou = set()  # vídeos em que a análise deu erro: só tenta de novo ao reabrir

# movimento: um quadro por segundo, pequeno e em cinza, comparado com o anterior
LARGURA, ALTURA = 96, 54
DIFERENCA = 16  # quanto um ponto precisa clarear ou escurecer para contar (0 a 255)
CENA_INTEIRA = 500  # por mil: a câmera girou ou a luz mudou, não é alguém passando
DE_PONTA_A_PONTA = 120  # a partir daqui (por mil), mudar em toda a largura também quer dizer que ela girou
SENSIBILIDADES = {"baixa": 25, "media": 8, "alta": 3}  # por mil da imagem que precisa mudar
JUNTAR_S = 10  # movimentos separados por menos que isto são o mesmo
JUNTO_DO_GIRO_S = 2
CLIPE_MAXIMO_S = 3600
LIMITE_ANALISE_S = 300


def dias():
    return int(CFG.get("gravacao_dias", 30))


def limite_gb():
    return float(CFG.get("gravacao_limite_gb", 0))


def qualidade():
    return "eco" if CFG.get("gravacao_qualidade") == "eco" else "hd"


def salvar_config():
    """Troca o arquivo de uma vez: faltar energia no meio deixa o antigo inteiro."""
    with trava_config:
        novo = ARQ_CFG.with_name(ARQ_CFG.name + ".novo")
        with novo.open("w", encoding="utf-8") as f:
            f.write(json.dumps(CFG, indent=2, ensure_ascii=False))
            f.flush()
            os.fsync(f.fileno())
        os.replace(novo, ARQ_CFG)


def movimento_ligado():
    return CFG.get("movimento", True) is not False


def sensibilidade():
    s = CFG.get("movimento_sensibilidade")
    return s if s in SENSIBILIDADES else "media"


def arquivos_de_video():
    return sorted(PASTA.glob("????-??-??/??-??-??.mp4")) if PASTA else []


def discos():
    """Os lugares onde dá para gravar, com o espaço livre. O app só escolhe entre estes."""
    if os.name == "nt":
        raizes = [Path(f"{letra}:\\") for letra in "CDEFGHIJKLMNOPQRSTUVWXYZ"]
    else:  # Android (Termux) ou Linux: a memória do aparelho e os cartões
        raizes = [Path.home(), *Path("/storage").glob("*-*"), *Path("/mnt").glob("*"), *Path("/media").glob("*/*")]
    lista = []
    for raiz in raizes:
        try:
            if raiz.is_dir() and os.access(raiz, os.W_OK):
                lista.append({"disco": str(raiz), "livre_gb": round(shutil.disk_usage(raiz).free / 1e9, 1)})
        except OSError:
            pass  # leitor de cartão vazio, unidade desconectada
    return lista


def escolher_disco(disco):
    if disco not in [d["disco"] for d in discos()]:
        return False
    return escolher_pasta(str(Path(disco) / "CameraGravacoes"))


def escolher_pasta(caminho):
    global PASTA
    pasta = Path(caminho)
    if not pasta.is_absolute():
        return False
    try:
        (pasta / "movel").mkdir(parents=True, exist_ok=True)
    except OSError:
        return False
    CFG["gravacao_pasta"] = str(pasta)
    salvar_config()
    PASTA = Path(CFG["gravacao_pasta"]) / "movel"
    registrar(f"pasta de gravação escolhida no app: {PASTA}")
    return True


def gb_por_dia(videos):
    """Média dos últimos trechos fechados (5 minutos cada), já na qualidade atual. 0 se ainda não há o que medir."""
    desde = float(CFG.get("qualidade_desde", 0))
    tamanhos = [e.st_size for e in (v.stat() for v in videos[-13:-1]) if e.st_mtime - 300 >= desde]
    if not tamanhos:
        return 0
    medido = round(sum(tamanhos) / len(tamanhos) * 288 / 1e9, 2)
    CFG.setdefault("gb_dia", {})[qualidade()] = medido  # lembrado para comparar as duas
    return medido


def sem_janela(leve=False):
    """Opções para abrir o ffmpeg: sem janela no Windows e, se for leve, cedendo a vez à gravação."""
    opcoes = getattr(subprocess, "CREATE_NO_WINDOW", 0)
    if leve:
        opcoes |= getattr(subprocess, "BELOW_NORMAL_PRIORITY_CLASS", 0)
    return {"creationflags": opcoes, "stdin": subprocess.DEVNULL}


def ffmpeg(*argumentos):
    leve = ["nice", "-n", "10"] if os.name != "nt" and shutil.which("nice") else []
    return [*leve, "ffmpeg", "-hide_banner", "-loglevel", "error", "-nostdin", *argumentos]


def mudou(antes, agora):
    """Quanto da imagem mudou, de 0 a 1000. A cena inteira mudando vale -1: girou ou acendeu a luz."""
    if antes == agora:
        return 0
    diferencas = [b - a for a, b in zip(antes, agora)]
    # a exposição automática clareia tudo por igual: isso não é movimento
    geral = sorted(diferencas)[len(diferencas) // 2]
    marcas = [abs(d - geral) > DIFERENCA for d in diferencas]
    pontos = sum(marcas) * 1000 // len(marcas)
    return -1 if pontos > CENA_INTEIRA or (pontos > DE_PONTA_A_PONTA and girou(marcas)) else pontos


def girou(marcas):
    """Alguém passando mexe num pedaço da imagem; a câmera girando mexe de um lado ao outro."""
    faixa = LARGURA // 8
    faixas = [sum(sum(marcas[c::LARGURA]) for c in range(f * faixa, (f + 1) * faixa)) for f in range(8)]
    mexidas = [i for i, f in enumerate(faixas) if f * 20 > faixa * ALTURA]
    # parede e céu lisos não acusam nada: bastam 5 das 8 faixas, se forem de uma ponta à outra
    return len(mexidas) >= 5 and mexidas[0] <= 1 and mexidas[-1] >= 6


def sem_giros(pontos):
    """O começo e o fim de um giro mudam menos a imagem: o que está colado nele também não conta."""
    giros = [i for i, p in enumerate(pontos) if p < 0]
    colados = {i + d for i in giros for d in range(-JUNTO_DO_GIRO_S, JUNTO_DO_GIRO_S + 1)}
    return [0 if i in colados else p for i, p in enumerate(pontos)]


def medir_movimento(video):
    """Um número por segundo do vídeo, e se ele foi olhado até o fim.
    Só abre os quadros completos: gasta bem menos que tocar o vídeo."""
    proc = subprocess.Popen(
        ffmpeg("-threads", "2", "-skip_frame", "nokey", "-i", str(video), "-map", "0:v:0", "-an",
               "-vf", f"fps=1,scale={LARGURA}:{ALTURA}:flags=area,format=gray", "-f", "rawvideo", "-"),
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, **sem_janela(leve=True))
    comeco = time.monotonic()
    vigia = threading.Timer(LIMITE_ANALISE_S, proc.kill)  # arquivo estragado não pode prender a fila
    vigia.start()
    pontos, antes = [], None
    try:
        while len(quadro := proc.stdout.read(LARGURA * ALTURA)) == LARGURA * ALTURA:
            pontos.append(mudou(antes, quadro) if antes else 0)
            antes = quadro
    finally:
        vigia.cancel()
        proc.stdout.close()
        proc.wait()
    return sem_giros(pontos), proc.returncode == 0, time.monotonic() - comeco >= LIMITE_ANALISE_S


def fazer_miniatura(video, segundo):
    destino, novo = video.with_suffix(".jpg"), video.with_suffix(".jpg.novo")
    for posicao in dict.fromkeys((segundo, 0)):  # se o ponto escolhido falhar, serve o começo
        subprocess.run(
            ffmpeg("-threads", "2", "-skip_frame", "nokey", "-ss", str(posicao), "-i", str(video), "-frames:v", "1",
                   "-vf", "scale=320:-2", "-q:v", "6", "-f", "mjpeg", "-y", str(novo)),
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=120, **sem_janela(leve=True))
        if novo.exists() and novo.stat().st_size:
            return os.replace(novo, destino)
    novo.unlink(missing_ok=True)


def conteudo(video):
    """Um resumo de cada faixa (imagem e som), sem decodificar. Vazio se o arquivo tem algum problema."""
    r = subprocess.run(ffmpeg("-i", str(video), "-map", "0", "-c", "copy", "-f", "streamhash", "-hash", "md5", "-"),
                       stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=300, **sem_janela(leve=True))
    return b"" if r.returncode or r.stderr.strip() else r.stdout


def por_indice(video):
    """Põe o índice no começo do arquivo, sem recodificar: o player pula para qualquer minuto na hora.
    Enquanto grava não dá, porque o índice só existe no fim. O original só sai depois de a cópia conferir."""
    with video.open("rb") as f:
        if b"moof" not in f.read(1 << 16):
            return  # já tem índice
    antes, novo = video.stat(), video.with_suffix(".mp4.novo")
    try:
        if shutil.disk_usage(video.parent).free < antes.st_size * 2:
            return
        r = subprocess.run(
            ffmpeg("-i", str(video), "-map", "0", "-c", "copy", "-movflags", "+faststart", "-f", "mp4", "-y", str(novo)),
            stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, timeout=300, **sem_janela(leve=True))
        # qualquer reclamação, ou imagem e som que não batem: fica o original
        if r.returncode or r.stderr.strip() or not (resumo := conteudo(video)) or conteudo(novo) != resumo:
            return
        with novo.open("r+b") as f:
            os.fsync(f.fileno())  # faltar energia logo depois da troca não pode deixar um arquivo vazio
        os.utime(novo, ns=(antes.st_atime_ns, antes.st_mtime_ns))
        agora = video.stat()
        if (agora.st_size, agora.st_mtime_ns) == (antes.st_size, antes.st_mtime_ns):  # ninguém escreveu nele
            os.replace(novo, video)
    except (OSError, subprocess.TimeoutExpired):
        pass  # no Windows, alguém assistindo impede a troca: o vídeo continua abrindo como antes
    finally:
        novo.unlink(missing_ok=True)


def analisar(video):
    """Deixa o vídeo com índice e, ao lado dele, o movimento (.json) e a miniatura (.jpg)."""
    por_indice(video)
    pontos, inteiro, estourou = medir_movimento(video)
    if not inteiro and not estourou:  # pode ter sido um tropeço; aparelho lento demais não melhora repetindo
        pontos, inteiro, _ = medir_movimento(video)
    pico = max(range(len(pontos)), key=pontos.__getitem__) if pontos else 0
    try:
        fazer_miniatura(video, pico)
    except subprocess.TimeoutExpired:
        pass
    # o .json por último: ele marca que o trecho está pronto (mesmo vazio, para não tentar para sempre)
    dados, novo = video.with_suffix(".json"), video.with_suffix(".json.novo")
    novo.write_text(json.dumps({"movimento": pontos, "inteiro": inteiro}, separators=(",", ":")), encoding="utf-8")
    os.replace(novo, dados)
    if not video.exists():  # a limpeza apagou o vídeo enquanto isso
        apagar_extras(video)


def apagar_extras(video):
    for final in (".json", ".jpg", ".json.novo", ".jpg.novo", ".mp4.novo"):
        video.with_suffix(final).unlink(missing_ok=True)


def por_analisar():
    """Os trechos fechados que ainda não foram olhados, do mais novo para o mais antigo."""
    return [v for v in reversed(arquivos_de_video())
            if v not in falhou and not v.with_suffix(".json").exists() and not mexido_agora(v)]


def mexido_agora(video):
    """Pode estar sendo gravado. Não basta ser o último da lista: o relógio do aparelho pode ter voltado."""
    try:
        return abs(time.time() - video.stat().st_mtime) < SEM_DADOS_S + 30
    except OSError:
        return True  # a limpeza acabou de apagar


def ficar_analisando():
    while not PARAR.exists():
        fez, video = False, None
        if movimento_ligado() and PASTA:
            try:
                video = next(iter(por_analisar()), None)
                if video:
                    fez = True
                    analisar(video)
            except Exception as e:  # nada aqui pode derrubar a gravação
                if video:
                    falhou.add(video)
                registrar(f"erro ao procurar movimento: {e}")
        time.sleep(0.2 if fez else 5)


@functools.lru_cache(maxsize=4096)
def _pontos(caminho, _mtime):
    try:
        dados = json.loads(Path(caminho).read_text(encoding="utf-8"))
        return tuple(int(p) for p in dados["movimento"]), dados.get("inteiro", True)
    except (OSError, ValueError, KeyError, TypeError):
        return (), False


def pontos_de(video):
    """O movimento de cada segundo do trecho, ou None se ele ainda não foi olhado."""
    dados = video.with_suffix(".json")
    try:
        return _pontos(str(dados), dados.stat().st_mtime)[0]
    except OSError:
        return None


def segundos_de(video):
    """A duração do trecho, ou 0 se ele não foi olhado até o fim."""
    dados = video.with_suffix(".json")
    try:
        pontos, inteiro = _pontos(str(dados), dados.stat().st_mtime)
        return len(pontos) if inteiro else 0
    except OSError:
        return 0


def segundo_do_dia(video):
    h, m, s = map(int, video.stem.split("-"))
    return h * 3600 + m * 60 + s


def eventos(videos):
    """Junta os segundos com movimento de um dia. Mudar a sensibilidade vale também para o que já passou."""
    minimo, lista = SENSIBILIDADES[sensibilidade()], []
    for video in videos:
        inicio = segundo_do_dia(video)
        for i, forca in enumerate(pontos_de(video) or ()):
            if forca < minimo:
                continue
            s = inicio + i
            if lista and s - lista[-1]["fim"] <= JUNTAR_S:
                lista[-1]["fim"] = max(s, lista[-1]["fim"])
                lista[-1]["forca"] = max(forca, lista[-1]["forca"])
            else:
                lista.append({"inicio": s, "fim": s, "forca": forca, "video": f"{video.parent.name}/{video.name}"})
    return lista


def descrever(video):
    item = {"nome": f"{video.parent.name}/{video.name}", "bytes": video.stat().st_size}
    pontos = pontos_de(video)
    if pontos is not None:
        item["movimento"] = max(pontos, default=0) >= SENSIBILIDADES[sensibilidade()]
        item["miniatura"] = video.with_suffix(".jpg").exists()
        if segundos := segundos_de(video):
            item["segundos"] = segundos
    return item


def formato_de(video):
    """Codec e tamanho da imagem. Vazio se não deu para saber."""
    try:
        return subprocess.run(
            ["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=codec_name,width,height",
             "-of", "csv=p=0", str(video)],
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, timeout=20, **sem_janela()).stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        return ""


def emprestado():
    """Bytes que os clipes ocupam agora no disco das gravações. Somem sozinhos: não justificam apagar vídeo."""
    total = 0
    for pasta in list(clipes_abertos):
        try:
            if os.stat(pasta).st_dev == os.stat(PASTA).st_dev:
                total += sum(a.stat().st_size for a in Path(pasta).iterdir())
        except OSError:
            pass  # o clipe terminou agora
    return total


def montar_clipe(videos, de, ate, destino):
    """Recorta sem recodificar, então o corte cai no quadro completo mais perto (até uns segundos antes)."""
    lista = destino.with_suffix(".txt")
    linhas = ["ffconcat version 1.0"]
    for i, video in enumerate(videos):
        inicio = segundo_do_dia(video)
        linhas.append("file '" + video.resolve().as_posix().replace("'", "'\\''") + "'")
        if de > inicio:
            linhas.append(f"inpoint {de - inicio}")
        if ate < (segundo_do_dia(videos[i + 1]) if i + 1 < len(videos) else 1e9):
            linhas.append(f"outpoint {max(ate - inicio, 1)}")
    lista.write_text("\n".join(linhas) + "\n", encoding="utf-8")
    try:
        r = subprocess.run(
            ffmpeg("-f", "concat", "-safe", "0", "-i", str(lista), "-map", "0:v:0", "-map", "0:a:0?", "-c", "copy",
                   "-movflags", "+faststart", "-f", "mp4", "-y", str(destino)),
            stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, errors="replace", timeout=170, **sem_janela())
    except subprocess.TimeoutExpired:
        return False
    finally:
        lista.unlink(missing_ok=True)
    if r.returncode or not destino.exists() or destino.stat().st_size < 1000:
        registrar(f"não consegui montar o clipe: {r.stderr.strip()[-300:]}")
        return False
    return True


def registrar(texto):
    if CFG.get("password"):
        texto = texto.replace(CFG["password"], "***").replace(quote(CFG["password"], safe=""), "***")
    linha = f"{dt.datetime.now():%Y-%m-%d %H:%M:%S} {texto}"
    if LOG.exists() and LOG.stat().st_size > 1_000_000:
        LOG.replace(LOG.with_suffix(".log.antigo"))
    with LOG.open("a", encoding="utf-8") as f:
        f.write(linha + "\n")


def codigo():
    if not CFG.get("servidor_codigo"):
        letras = "abcdefghjkmnpqrstuvwxyz23456789"
        CFG["servidor_codigo"] = "".join(secrets.choice(letras) for _ in range(8))
        salvar_config()
    return CFG["servidor_codigo"]


class Pedidos(BaseHTTPRequestHandler):
    """Só responde a quem manda o código certo no cabeçalho X-Codigo."""

    def log_message(self, *_):
        pass

    def autorizado(self):
        if hmac.compare_digest(self.headers.get("X-Codigo", "").encode(), codigo().encode()):
            return True
        time.sleep(2)  # atrapalha quem fica chutando
        self.send_error(401)
        return False

    def responder(self, dados):
        corpo = json.dumps(dados).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(corpo)))
        self.end_headers()
        self.wfile.write(corpo)

    def mudar_camera(self):
        try:
            c = json.loads(self.rfile.read(min(int(self.headers.get("Content-Length", 0)), 4096)))
            host, usuario = str(c["host"]), str(c["user"])
            senha, porta = str(c["password"]), int(c.get("rtsp_port", 554))
        except (ValueError, KeyError, TypeError):
            return self.send_error(400)
        if not re.fullmatch(r"[A-Za-z0-9.\-]{1,100}", host) or not usuario or not 0 < porta < 65536:
            return self.send_error(400)
        CFG.update(host=host, user=usuario, password=senha, rtsp_port=porta)
        salvar_config()
        registrar(f"câmera configurada pelo app: {host}")
        self.responder(self.estado())

    def estado(self):
        dados = {"versao": VERSAO, "qualidade": qualidade(), "gb_dia": CFG.get("gb_dia", {}),
                 "minimo_livre_gb": MINIMO_LIVRE_GB, "camera": CFG.get("host", ""), "ativo": LIGADO.exists(), "gravando": gravando, "dias": dias(), "limite_gb": limite_gb(),
                 "pasta": str(PASTA.parent) if PASTA else "",
                 "movimento": {"ligado": movimento_ligado(), "sensibilidade": sensibilidade(), "faltam": 0}, "livre_gb": 0, "usado_gb": 0, "videos": 0,
                 "gb_por_dia": 0}
        if not PASTA:
            return dados
        try:
            PASTA.mkdir(parents=True, exist_ok=True)
        except OSError:
            return {**dados, "gravando": False, "erro": f"O disco de gravação sumiu ({PASTA.parent})"}
        videos = arquivos_de_video()
        if movimento_ligado():
            dados["movimento"]["faltam"] = len(por_analisar())
        return {**dados, "gb_por_dia": gb_por_dia(videos), "videos": len(videos),
                "livre_gb": round(shutil.disk_usage(PASTA).free / 1e9, 1),
                "usado_gb": round(sum(v.stat().st_size for v in videos) / 1e9, 2)}

    def mandar_clipe(self, dia, de, ate):
        if not 0 <= de < ate <= 86400 or ate - de > CLIPE_MAXIMO_S:
            return self.send_error(400)
        videos = [v for v in arquivos_de_video() if v.parent.name == dia]
        fins = [segundo_do_dia(v) for v in videos[1:]] + [86400]
        videos = [v for v, fim in zip(videos, fins)
                  if segundo_do_dia(v) < ate and min(fim, segundo_do_dia(v) + (segundos_de(v) or 300)) > de]
        if not videos:
            return self.send_error(404)
        # trechos de qualidades diferentes não se emendam sem recodificar
        if len(videos) > 1 and len({f for v in videos if (f := formato_de(v))}) > 1:
            return self.send_error(409)
        if not trava_clipe.acquire(blocking=False):
            return self.send_error(503)
        montando = True
        try:
            with tempfile.TemporaryDirectory(prefix="odavyy-clipe-") as pasta:
                clipes_abertos.add(pasta)
                try:
                    destino = Path(pasta) / "clipe.mp4"
                    livre = shutil.disk_usage(pasta).free
                    if sum(v.stat().st_size for v in videos) * 2 > livre:
                        return self.send_error(507)
                    if not montar_clipe(videos, de, ate, destino):
                        return self.send_error(500)
                    trava_clipe.release()  # um celular lento baixando não impede o próximo clipe
                    montando = False
                    self.connection.settimeout(60)  # sumiu da rede: desiste e apaga o temporário
                    self.mandar_video(destino)
                finally:
                    clipes_abertos.discard(pasta)
        finally:
            if montando:
                trava_clipe.release()

    def mandar_miniatura(self, nome):
        arquivo = PASTA / nome
        try:
            corpo = arquivo.read_bytes()
        except OSError:
            return self.send_error(404)
        self.send_response(200)
        self.send_header("Content-Type", "image/jpeg")
        self.send_header("Content-Length", str(len(corpo)))
        self.end_headers()
        self.wfile.write(corpo)

    def mandar_video(self, arquivo):
        """Manda o arquivo (ou o pedaço pedido em Range) aos poucos, sem carregar na memória."""
        total = arquivo.stat().st_size  # o arquivo atual ainda cresce: manda só o que já existe
        inicio, fim = 0, total - 1
        pedido = re.fullmatch(r"bytes=(\d*)-(\d*)", self.headers.get("Range", ""))
        if pedido and (pedido[1] or pedido[2]):
            if pedido[1]:
                inicio = int(pedido[1])
                fim = min(int(pedido[2]), total - 1) if pedido[2] else total - 1
            else:
                inicio = max(total - int(pedido[2]), 0)
            if inicio > fim:
                self.send_response(416)
                self.send_header("Content-Range", f"bytes */{total}")
                self.send_header("Content-Length", "0")
                return self.end_headers()
            self.send_response(206)
            self.send_header("Content-Range", f"bytes {inicio}-{fim}/{total}")
        else:
            self.send_response(200)
        restante = fim - inicio + 1
        self.send_header("Content-Type", "video/mp4")
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(restante))
        self.end_headers()
        try:
            with arquivo.open("rb") as f:
                f.seek(inicio)
                while restante > 0 and (parte := f.read(min(restante, 1 << 16))):
                    self.wfile.write(parte)
                    restante -= len(parte)
        except (ConnectionError, TimeoutError):
            self.close_connection = True  # o player fecha a conexão a cada vez que avança o vídeo

    def do_GET(self):
        # sem código: só serve para o app achar o servidor na rede
        if self.path == "/ola":
            return self.responder({"app": "odavyy-gravador", "versao": VERSAO})
        if not self.autorizado():
            return
        if self.path == "/estado":
            return self.responder(self.estado())
        if self.path == "/discos":
            return self.responder(discos())
        if self.path == "/dias":
            dias_ = {}
            for a in arquivos_de_video():
                d = dias_.setdefault(a.parent.name, {"dia": a.parent.name, "videos": 0, "bytes": 0})
                d["videos"] += 1
                d["bytes"] += a.stat().st_size
            return self.responder(sorted(dias_.values(), key=lambda d: d["dia"], reverse=True))
        url = urlsplit(self.path)
        if url.path == "/videos":
            dia = parse_qs(url.query).get("dia", [""])[0]
            arquivos = arquivos_de_video()[::-1]
            arquivos = [a for a in arquivos if a.parent.name == dia] if dia else arquivos[:200]
            return self.responder([descrever(a) for a in arquivos])
        if url.path == "/eventos":
            dia = parse_qs(url.query).get("dia", [""])[0]
            videos = [a for a in arquivos_de_video() if a.parent.name == dia]
            fila = set(por_analisar()) if movimento_ligado() else ()
            faltam = sum(1 for v in videos if v in fila)
            return self.responder({"eventos": eventos(videos), "faltam": faltam})
        if pedido := re.fullmatch(r"/clipe\?dia=(\d{4}-\d{2}-\d{2})&de=(\d{1,5})&ate=(\d{1,5})", self.path):
            return self.mandar_clipe(pedido[1], int(pedido[2]), int(pedido[3]))
        if PASTA and (pedido := re.fullmatch(r"/miniatura/(\d{4}-\d{2}-\d{2}/\d{2}-\d{2}-\d{2})\.jpg", self.path)):
            return self.mandar_miniatura(pedido[1] + ".jpg")
        nome = self.path.removeprefix("/video/")
        if not PASTA or not NOME_VIDEO.fullmatch(nome) or not (PASTA / nome).is_file():
            return self.send_error(404)
        self.mandar_video(PASTA / nome)

    def do_POST(self):
        if not self.autorizado():
            return
        if self.path == "/camera":
            return self.mudar_camera()
        if self.path == "/gravacao/ligar":
            if not PASTA or not CFG.get("host"):
                return self.send_error(409)
            LIGADO.touch()
        elif self.path == "/gravacao/desligar":
            LIGADO.unlink(missing_ok=True)
        elif self.path.startswith(("/pasta?disco=", "/pasta?caminho=")):
            escolher = escolher_disco if "?disco=" in self.path else escolher_pasta
            if not escolher(unquote(self.path.partition("=")[2])):
                return self.send_error(404)
            return self.responder(self.estado())
        elif self.path in ("/qualidade?valor=hd", "/qualidade?valor=eco"):
            nova = self.path.rpartition("=")[2]
            if nova != qualidade():
                CFG["gravacao_qualidade"], CFG["qualidade_desde"] = nova, time.time()
                salvar_config()
                registrar(f"qualidade escolhida no app: {nova}")
            return self.responder(self.estado())
        elif pedido := re.fullmatch(r"/movimento\?ligado=([01])&sensibilidade=(baixa|media|alta)", self.path):
            CFG["movimento"], CFG["movimento_sensibilidade"] = pedido[1] == "1", pedido[2]
            salvar_config()
            return self.responder(self.estado())
        elif not (pedido := re.fullmatch(r"/ajustes\?dias=(\d{1,4})&limite_gb=(\d{1,5})", self.path)):
            return self.send_error(404)
        else:
            CFG["gravacao_dias"] = min(max(int(pedido[1]), 1), 3650)
            CFG["gravacao_limite_gb"] = int(pedido[2])
            salvar_config()
            registrar(f"ajustes pelo app: {dias()} dias, limite {limite_gb():g} GB")
            limpar()
            return self.responder(self.estado())
        registrar(f"gravação {'ligada' if LIGADO.exists() else 'desligada'} pelo app")
        self.responder(self.estado())


def servir():
    codigo()
    try:
        servidor = ThreadingHTTPServer(("0.0.0.0", PORTA), Pedidos)
    except OSError as e:
        return registrar(f"não consegui abrir a porta {PORTA}: {e}")
    threading.Thread(target=servidor.serve_forever, daemon=True).start()


def marca_do_video(url):
    """A marca "hvc1" só vale para H.265: numa câmera (ou fluxo) H.264 ela faria o ffmpeg recusar."""
    try:
        saida = subprocess.run(
            ["ffprobe", "-v", "error", "-rtsp_transport", "tcp", "-timeout", "15000000", "-select_streams", "v:0",
             "-show_entries", "stream=codec_name", "-of", "csv=p=0", url],
            capture_output=True, text=True, timeout=20, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0)).stdout
    except (OSError, subprocess.TimeoutExpired):
        return ["-tag:v", "hvc1"]  # sem ffprobe: como antes
    return ["-tag:v", "hvc1"] if "hevc" in saida else []


def comando():
    u, s = CFG["user"], CFG["password"]
    url = (f"rtsp://{quote(u, safe='')}:{quote(s, safe='')}@{CFG['host']}:{CFG.get('rtsp_port', 554)}/"
           f"user={u}&password={s}&channel=1&stream={1 if qualidade() == 'eco' else 0}.sdp")
    return ["ffmpeg", "-hide_banner", "-loglevel", "error", "-rtsp_transport", "tcp", "-timeout", "15000000",
            "-i", url, "-map", "0:v:0", "-map", "0:a:0?", "-c:v", "copy", *marca_do_video(url),
            "-c:a", "aac", "-b:a", "32k",
            "-f", "segment", "-segment_time", "300", "-segment_atclocktime", "1", "-reset_timestamps", "1",
            "-strftime", "1", "-segment_format", "mp4",
            # MP4 fragmentado: se faltar energia, o que já foi escrito continua abrindo
            "-segment_format_options", "movflags=+frag_keyframe+empty_moov+default_base_moof",
            str(PASTA / "%Y-%m-%d" / "%H-%M-%S.mp4")]


def criar_pastas():
    for dia in (0, 1):
        (PASTA / f"{dt.date.today() + dt.timedelta(days=dia):%Y-%m-%d}").mkdir(parents=True, exist_ok=True)


def limpar():
    """Apaga só os MP4 deste gravador, do mais antigo: fora do prazo, acima do limite ou com o disco cheio."""
    if not PASTA or not PASTA.is_dir():
        return
    with trava_limpeza:
        arquivos = arquivos_de_video()
        usado = sum(a.stat().st_size for a in arquivos)
        limite = f"{dt.date.today() - dt.timedelta(days=dias()):%Y-%m-%d}"
        for arq in arquivos[:-1]:  # o último está sendo gravado
            cheio = shutil.disk_usage(PASTA).free + emprestado() < MINIMO_LIVRE_GB * 1e9
            estourou = limite_gb() > 0 and usado > limite_gb() * 1e9
            if arq.parent.name >= limite and not cheio and not estourou:
                break
            try:
                tamanho = arq.stat().st_size
                arq.unlink(missing_ok=True)
            except OSError:
                continue  # no Windows, vídeo aberto não apaga: fica para a próxima limpeza
            usado -= tamanho
            try:
                apagar_extras(arq)
            except OSError:
                continue  # miniatura aberta agora: não vale apagar outro vídeo por causa dela
            if not any(arq.parent.iterdir()) and arq.parent.name < f"{dt.date.today():%Y-%m-%d}":
                arq.parent.rmdir()


def camera_responde():
    """Só abre e fecha a porta da câmera: não faz login, então não conta como tentativa de senha."""
    try:
        socket.create_connection((CFG["host"], int(CFG.get("rtsp_port", 554))), timeout=5).close()
        return True
    except OSError:
        return False


def tamanho_do_atual():
    """Nome e tamanho do vídeo mais novo: muda sem parar enquanto a gravação está viva."""
    for dia in (1, 0, -1):  # a pasta de amanhã já existe; perto da meia-noite o arquivo pode estar em qualquer uma
        pasta = PASTA / f"{dt.date.today() + dt.timedelta(days=dia):%Y-%m-%d}"
        try:
            if videos := sorted(pasta.glob("??-??-??.mp4")):
                return videos[-1].name, videos[-1].stat().st_size
        except OSError:
            pass  # o disco sumiu: conta como parado
    return None


def ler_erros(proc):
    for linha in proc.stderr:
        registrar("ffmpeg: " + linha.strip())


def continuar(pasta):
    atual = (PASTA, CFG.get("host"), CFG.get("user"), CFG.get("password"), qualidade())
    return not PARAR.exists() and LIGADO.exists() and pasta == atual  # mudou disco, câmera ou qualidade: reabre


def encerrar(proc):
    try:
        proc.communicate("q", timeout=15)
    except (subprocess.TimeoutExpired, ValueError, OSError):
        proc.kill()


def principal():
    global gravando
    trava = socket.socket()
    try:
        trava.bind(("127.0.0.1", 47123))  # impede dois gravadores ao mesmo tempo
    except OSError:
        return
    PARAR.unlink(missing_ok=True)
    servir()
    threading.Thread(target=ficar_analisando, daemon=True).start()
    registrar(f"gravador iniciado; pasta {PASTA}; guarda {dias()} dias; porta {PORTA}")
    espera, proxima_limpeza, sem_disco, sem_camera = 10, 0, False, False
    login_bom = None  # câmera, usuário e senha que já gravaram: com eles dá para insistir sem medo de bloqueio
    while not PARAR.exists():
        if not LIGADO.exists() or not PASTA or not CFG.get("host"):
            time.sleep(2)
            continue
        try:
            criar_pastas()
        except OSError:
            if not sem_disco:
                registrar(f"pasta de gravação indisponível ({PASTA}); esperando o disco voltar")
            sem_disco = True
            time.sleep(5)
            continue
        sem_disco = False
        pasta = (PASTA, CFG["host"], CFG["user"], CFG["password"], qualidade())
        if not camera_responde():
            if not sem_camera:
                registrar(f"a câmera não responde (Wi-Fi fora ou câmera desligada); conferindo a cada {ESPERA_REDE_S}s")
            sem_camera, espera = True, 10
            fim = time.monotonic() + ESPERA_REDE_S
            while time.monotonic() < fim and continuar(pasta):
                time.sleep(1)
            continue
        if sem_camera:
            registrar("a câmera voltou a responder; gravando de novo")
        sem_camera = False
        antes = tamanho_do_atual()
        proc = subprocess.Popen(comando(), stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                                text=True, errors="replace",
                                creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
        threading.Thread(target=ler_erros, args=(proc,), daemon=True).start()
        cresceu, travou = time.monotonic(), False
        while proc.poll() is None and continuar(pasta):
            time.sleep(2)
            agora = tamanho_do_atual()
            if agora != antes:
                antes, cresceu, gravando, login_bom = agora, time.monotonic(), True, pasta[1:4]
            elif time.monotonic() - cresceu > SEM_DADOS_S:
                travou = True
                break
            if time.time() > proxima_limpeza:
                try:
                    criar_pastas()
                    limpar()
                except OSError as e:
                    registrar(f"erro na limpeza: {e}")
                proxima_limpeza = time.time() + 600
        gravando = False
        if travou:
            proc.kill()  # travado não obedece ao pedido de sair
            proc.wait()
        elif proc.poll() is None:
            encerrar(proc)
            continue
        # login que já funcionou: volta logo. Ainda não provado (senha errada?): espera cada vez mais,
        # porque a câmera bloqueia quem insiste
        espera = 10 if login_bom == pasta[1:4] else min(espera * 2, 300)
        registrar(f"{'a gravação travou sem receber vídeo' if travou else 'conexão caiu'}; nova tentativa em {espera}s")
        fim = time.monotonic() + espera
        while time.monotonic() < fim and continuar(pasta):
            time.sleep(2)
    PARAR.unlink(missing_ok=True)
    registrar("gravador parado")


def mostrar():
    """Endereço e código para digitar no app."""
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("10.255.255.255", 1))  # não envia nada: só descobre o IP desta máquina
        ip = s.getsockname()[0]
    except OSError:
        ip = "(sem rede)"
    print(f"Endereço: {ip}\nPorta:    {PORTA}\nCódigo:   {codigo()}")


if __name__ == "__main__":
    mostrar() if "--mostrar" in sys.argv else principal()
