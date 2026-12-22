"""Testes do gravador, com vídeos feitos na hora pelo ffmpeg. Não usam câmera nem a sua configuração.

Rodar na raiz do projeto:  python -X utf8 -m unittest discover -s gravador/testes
"""
import datetime as dt
import importlib.util
import json
import os
import shutil
import socket
import subprocess
import tempfile
import time
import unittest
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from unittest import mock

ORIGEM = Path(__file__).resolve().parent.parent / "gravar.py"
DIA = "2026-01-10"
CODIGO = "testecodigo"

# Fundo com ruído de câmera à noite. O relógio na imagem é o que mais engana detector simples.
BASE = "color=c=0x303840:s=640x360:r=10,drawbox=x=0:y=230:w=640:h=130:color=0x505a50:t=fill,drawbox=x=420:y=90:w=120:h=140:color=0x6a5a4a:t=fill"
RUIDO = "noise=alls=14:allf=t"
RELOGIO = "drawtext=text='%{pts\\:hms}':x=8:y=8:fontsize=22:fontcolor=white"
# Uma rua larga, com paredes e céu lisos, por onde a câmera gira
RUA = "color=c=0x303840:s=1600x360:r=10,drawbox=y=250:w=1600:h=110:color=0x505a50:t=fill" + "".join(
    f",drawbox=x={x}:y={y}:w={w}:h={250 - y}:color={c}:t=fill"
    for x, y, w, c in [(60, 120, 150, "0x6a5a4a"), (330, 60, 90, "0x808890"), (520, 140, 200, "0x4a3b4e"), (820, 90, 130, "0x907a60"),
                       (1010, 170, 60, "0xa0a0a0"), (1180, 50, 220, "0x5a6a7a"), (1450, 130, 100, "0x7a5040")])
CENAS = {
    "parado": f"{BASE},{RELOGIO},{RUIDO}",
    "pessoa": f"{BASE},{RELOGIO}[a];color=c=0xc0b0a0:s=36x100:r=10[p];[a][p]overlay=x='(t-20)*50':y=150:enable='between(t,20,32)':shortest=0,{RUIDO}",
    "luz": f"{BASE},{RELOGIO},eq=brightness='if(gt(t,25),0.35,0)':eval=frame,{RUIDO}",
    "girando": f"{RUA},crop=640:360:x='if(between(t,20,30),(t-20)*90,if(gt(t,30),900,0))':y=0,{RELOGIO},{RUIDO}",
}


def gerar(cena, destino, codec="libx265", segundos=60, chave=20):
    extra = ["-x265-params", "log-level=none", "-tag:v", "hvc1"] if codec == "libx265" else []
    subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", CENAS[cena], "-f", "lavfi", "-i", "sine=r=8000",
                    "-c:a", "aac", "-b:a", "32k", "-t", str(segundos), "-c:v", codec, "-preset", "ultrafast",
                    "-pix_fmt", "yuv420p", "-g", str(chave), *extra, "-movflags", "+frag_keyframe+empty_moov+default_base_moof", "-y", str(destino)],
                   check=True)


def carregar(raiz, **cfg):
    """O gravar.py numa pasta própria: assim nunca toca na configuração de verdade."""
    (raiz / "gravador").mkdir(exist_ok=True)
    shutil.copy(ORIGEM, raiz / "gravador")
    if cfg:
        (raiz / "config.local.json").write_text(json.dumps(cfg), encoding="utf-8")
    spec = importlib.util.spec_from_file_location("gravar_teste", raiz / "gravador" / "gravar.py")
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


def duracao(arquivo):
    r = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration:stream=codec_tag_string", "-of", "json", str(arquivo)],
                       capture_output=True, text=True, check=True)
    j = json.loads(r.stdout)
    return float(j["format"]["duration"]), j["streams"][0]["codec_tag_string"]


class Base(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(ignore_cleanup_errors=True)
        self.addCleanup(self.temp.cleanup)
        self.raiz = Path(self.temp.name)


@unittest.skipUnless(shutil.which("ffmpeg"), "sem ffmpeg")
class ComVideo(Base):
    @classmethod
    def setUpClass(cls):
        cls.modelos = tempfile.TemporaryDirectory(ignore_cleanup_errors=True)
        cls.addClassCleanup(cls.modelos.cleanup)
        with ThreadPoolExecutor(2) as fila:
            list(fila.map(lambda c: gerar(c, Path(cls.modelos.name) / f"{c}.mp4"), CENAS))

    def setUp(self):
        super().setUp()
        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))
            self.porta = s.getsockname()[1]
        self.g = carregar(self.raiz, gravacao_pasta=str(self.raiz / "vídeos d'água"), servidor_porta=self.porta, servidor_codigo=CODIGO)
        self.pasta = self.g.PASTA / DIA
        self.pasta.mkdir(parents=True)

    def por(self, cena, hora):
        destino = self.pasta / f"{hora}.mp4"
        shutil.copyfile(Path(self.modelos.name) / f"{cena}.mp4", destino)
        os.utime(destino, (time.time() - 600,) * 2)
        return destino

    def pedir(self, caminho, metodo="GET", codigo=CODIGO):
        pedido = urllib.request.Request(f"http://127.0.0.1:{self.porta}{caminho}", method=metodo, headers={"X-Codigo": codigo})
        with urllib.request.urlopen(pedido, timeout=60) as r:
            return r.read()

    def json(self, *a, **k):
        return json.loads(self.pedir(*a, **k))

    def erro(self, *a, **k):
        with self.assertRaises(urllib.error.HTTPError) as e:
            self.pedir(*a, **k)
        e.exception.close()
        return e.exception.code

    def eventos_de(self, cena, sensibilidade="media"):
        self.g.CFG["movimento_sensibilidade"] = sensibilidade
        video = self.por(cena, "10-00-00")
        if not video.with_suffix(".json").exists():
            self.g.analisar(video)
        return self.g.eventos([video])

    def test_acha_a_pessoa_e_so_ela(self):
        achados = self.eventos_de("pessoa")
        self.assertEqual(len(achados), 1, achados)
        self.assertAlmostEqual(achados[0]["inicio"], 36000 + 20, delta=3)
        self.assertAlmostEqual(achados[0]["fim"], 36000 + 32, delta=3)

    def test_cena_parada_com_ruido_e_relogio_nao_e_movimento(self):
        for s in ("baixa", "media", "alta"):
            self.assertEqual(self.eventos_de("parado", s), [], s)

    def test_luz_acendendo_nao_e_movimento(self):
        self.assertEqual(self.eventos_de("luz"), [])

    def test_camera_girando_nao_e_movimento(self):
        self.assertEqual(self.eventos_de("girando"), [])

    def test_miniatura_e_do_momento_do_movimento(self):
        video = self.por("pessoa", "10-00-00")
        self.g.analisar(video)
        self.assertEqual(video.with_suffix(".jpg").read_bytes()[:2], b"\xff\xd8")
        self.assertEqual([p.name for p in self.pasta.glob("*.novo")], [])

    def test_indice_no_comeco_sem_perder_nada(self):
        def quadros(v):
            r = subprocess.run(["ffmpeg", "-v", "error", "-i", str(v), "-map", "0", "-c", "copy", "-f", "framehash", "-hash", "md5", "-"],
                               capture_output=True, text=True, check=True)
            linhas = [linha.split(",") for linha in r.stdout.splitlines() if not linha.startswith("#")]
            return [[c[5].strip() for c in linhas if c[0].strip() == faixa] for faixa in "01"]  # imagem e som

        video = self.por("pessoa", "10-00-00")
        mtime, antes = video.stat().st_mtime, quadros(video)
        self.g.por_indice(video)
        dados = video.read_bytes()
        self.assertNotIn(b"moof", dados)
        self.assertLess(dados.index(b"moov"), dados.index(b"mdat"))
        self.assertEqual(len(antes[0]), 600)
        self.assertGreater(len(antes[1]), 400)
        self.assertEqual(quadros(video), antes)
        self.assertEqual(video.stat().st_mtime, mtime)
        self.assertEqual(duracao(video)[1], "hvc1")
        self.g.por_indice(video)  # de novo não faz nada
        self.assertEqual(video.read_bytes(), dados)

    def test_indice_tambem_na_qualidade_economica(self):
        video = self.pasta / "10-00-00.mp4"
        subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "color=c=gray:s=640x360:r=10", "-f", "lavfi", "-i", "sine=r=8000",
                        "-t", "60", "-c:v", "libx264", "-preset", "ultrafast", "-g", "20", "-c:a", "aac", "-b:a", "16k",
                        "-movflags", "+frag_keyframe+empty_moov+default_base_moof", "-y", str(video)], check=True)
        self.g.por_indice(video)
        self.assertNotIn(b"moof", video.read_bytes())

    def test_indice_nao_troca_video_cortado_no_meio(self):
        video = self.por("pessoa", "10-00-00")
        dados = video.read_bytes()
        for tamanho in (len(dados) // 2, 5000):
            video.write_bytes(dados[:tamanho])
            self.g.por_indice(video)
            r = subprocess.run(["ffmpeg", "-v", "error", "-i", str(video), "-f", "null", "-"], capture_output=True)
            self.assertGreaterEqual(video.stat().st_size, tamanho * 0.97)
            self.assertFalse(list(self.pasta.glob("*.novo")), r.stderr)

    def test_video_estragado_nao_prende_a_fila(self):
        ruim = self.pasta / "09-00-00.mp4"
        ruim.write_bytes(b"nada")
        os.utime(ruim, (time.time() - 600,) * 2)
        self.por("parado", "09-05-00")
        while fila := self.g.por_analisar():
            self.g.analisar(fila[0])
        self.assertEqual(self.g.eventos([ruim]), [])
        self.assertEqual(self.g.descrever(ruim), {"nome": f"{DIA}/09-00-00.mp4", "bytes": 4, "movimento": False, "miniatura": False})

    def test_pelo_servidor(self):
        self.por("parado", "10-00-00")
        self.por("pessoa", "10-01-00")
        self.por("parado", "10-02-00")
        self.g.servir()
        self.assertEqual(self.json("/estado")["movimento"], {"ligado": True, "sensibilidade": "media", "faltam": 3})
        self.assertEqual(self.json(f"/eventos?dia={DIA}"), {"eventos": [], "faltam": 3})
        for v in self.g.por_analisar():
            self.g.analisar(v)
        dia = self.json(f"/eventos?dia={DIA}")
        self.assertEqual((len(dia["eventos"]), dia["faltam"]), (1, 0))
        self.assertEqual(dia["eventos"][0]["video"], f"{DIA}/10-01-00.mp4")
        videos = self.json(f"/videos?dia={DIA}")
        self.assertEqual([v["movimento"] for v in videos], [False, True, False])
        self.assertAlmostEqual(videos[0]["segundos"], 60, delta=2)
        self.assertEqual(self.pedir(f"/miniatura/{DIA}/10-01-00.jpg")[:2], b"\xff\xd8")

        # clipe atravessando dois trechos, numa pasta com acento, espaço e aspas
        clipe = self.raiz / "clipe.mp4"
        clipe.write_bytes(self.pedir(f"/clipe?dia={DIA}&de={36000 + 50}&ate={36000 + 80}"))
        segundos, marca = duracao(clipe)
        self.assertAlmostEqual(segundos, 30, delta=3)
        self.assertEqual(marca, "hvc1")
        faixas = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "stream=codec_type,duration", "-of", "csv=p=0", str(clipe)],
                                capture_output=True, text=True, check=True).stdout.split()
        self.assertEqual([f.split(",")[0] for f in faixas], ["video", "audio"])
        self.assertAlmostEqual(*[float(f.split(",")[1]) for f in faixas], delta=1.5)
        leitura = subprocess.run(["ffmpeg", "-v", "error", "-i", str(clipe), "-f", "null", "-"], capture_output=True, text=True)
        self.assertEqual(leitura.stderr, "")

        # pedidos ruins
        self.assertEqual(self.erro(f"/clipe?dia={DIA}&de=100&ate=50"), 400)
        self.assertEqual(self.erro(f"/clipe?dia={DIA}&de=0&ate=80000"), 400)
        self.assertEqual(self.erro(f"/clipe?dia={DIA}&de=100&ate=200"), 404)
        self.assertEqual(self.erro(f"/miniatura/{DIA}/11-00-00.jpg"), 404)
        self.assertEqual(self.erro("/miniatura/../../config.local.json"), 404)
        self.assertEqual(self.erro("/movimento?ligado=1&sensibilidade=x", "POST"), 404)
        for caminho in (f"/eventos?dia={DIA}", f"/miniatura/{DIA}/10-01-00.jpg", f"/clipe?dia={DIA}&de=36050&ate=36080"):
            self.assertEqual(self.erro(caminho, codigo="errado"), 401)

        e = self.json("/movimento?ligado=0&sensibilidade=alta", "POST")["movimento"]
        self.assertEqual(e, {"ligado": False, "sensibilidade": "alta", "faltam": 0})
        self.assertEqual(json.loads((self.raiz / "config.local.json").read_text("utf-8"))["movimento_sensibilidade"], "alta")

    def test_clipe_nao_emenda_qualidades_diferentes(self):
        self.por("parado", "10-00-00")
        self.por("parado", "10-01-00")
        menor = self.por("parado", "10-02-00")
        subprocess.run(["ffmpeg", "-v", "error", "-i", str(Path(self.modelos.name) / "parado.mp4"), "-t", "10", "-vf", "scale=320:-2",
                        "-c:v", "libx264", "-preset", "ultrafast", "-y", str(menor)], check=True)
        self.g.servir()
        self.assertEqual(self.erro(f"/clipe?dia={DIA}&de=36100&ate=36125"), 409)
        self.assertGreater(len(self.pedir(f"/clipe?dia={DIA}&de=36050&ate=36080")), 1000)
        self.assertFalse(self.g.trava_clipe.locked())
        self.assertEqual(self.g.clipes_abertos, set())

    def test_indice_nao_troca_video_que_alguem_mexeu(self):
        video = self.por("pessoa", "10-00-00")
        rodar = subprocess.run

        def rodar_e_mexer(*a, **k):
            r = rodar(*a, **k)
            with video.open("ab") as f:
                f.write(b"mais")
            return r

        with mock.patch.object(self.g.subprocess, "run", rodar_e_mexer):
            self.g.por_indice(video)
        self.assertTrue(video.read_bytes().endswith(b"mais"))
        self.assertFalse(list(self.pasta.glob("*.novo")))

    def test_analise_cortada_nao_vira_duracao(self):
        video = self.por("pessoa", "10-00-00")
        with mock.patch.object(self.g, "medir_movimento", return_value=([0] * 7, False, False)) as medir:
            self.g.analisar(video)
        self.assertEqual(medir.call_count, 2)
        with mock.patch.object(self.g, "medir_movimento", return_value=([0] * 7, False, True)) as medir:
            self.g.analisar(video)
        self.assertEqual(medir.call_count, 1)  # estourou o tempo: não repete
        self.assertNotIn("segundos", self.g.descrever(video))
        self.g.servir()
        self.assertGreater(len(self.pedir(f"/clipe?dia={DIA}&de=36030&ate=36040")), 1000)


class SemVideo(Base):
    def test_pessoa_perto_da_camera_ainda_conta(self):
        g = carregar(self.raiz)
        parado = bytes([80]) * (g.LARGURA * g.ALTURA)

        def com_pessoa(coluna, largura):
            q = bytearray(parado)
            for y in range(6, g.ALTURA):
                q[y * g.LARGURA + coluna:y * g.LARGURA + coluna + largura] = bytes([150]) * largura
            return bytes(q)

        for antes, agora in ((parado, com_pessoa(30, 36)), (com_pessoa(2, 20), com_pessoa(74, 20)), (parado, com_pessoa(0, 24))):
            self.assertGreater(g.mudou(antes, agora), g.SENSIBILIDADES["baixa"])
        self.assertEqual(g.mudou(parado, bytes([130]) * len(parado)), 0)  # luz por igual

    def test_limpeza_leva_a_miniatura_e_a_pasta_do_dia(self):
        g = carregar(self.raiz, gravacao_pasta=str(self.raiz / "v"), gravacao_dias=5, gravacao_minimo_livre_gb=0)
        hoje = dt.date.today()
        for dias in (9, 2, 0):
            pasta = g.PASTA / f"{hoje - dt.timedelta(days=dias):%Y-%m-%d}"
            pasta.mkdir(parents=True)
            for final in ("mp4", "json", "jpg"):
                (pasta / f"10-00-00.{final}").write_bytes(b"x")
        g.limpar()
        self.assertEqual(len(list(g.PASTA.iterdir())), 2)
        self.assertEqual(len(list(g.PASTA.glob("*/*"))), 6)

    def test_configuracao_estragada_nao_impede_de_abrir(self):
        (self.raiz / "config.local.json").write_text('{"host": "10.0', encoding="utf-8")
        g = carregar(self.raiz)
        self.assertEqual(g.CFG, {})
        self.assertTrue((self.raiz / "config.local.json.ruim").exists())
        g.CFG["host"] = "çã"
        g.salvar_config()
        self.assertEqual(g.ler_config(), {"host": "çã"})
        self.assertFalse((self.raiz / "config.local.json.novo").exists())

    def test_o_trecho_que_esta_sendo_gravado_fica_de_fora(self):
        g = carregar(self.raiz, gravacao_pasta=str(self.raiz / "v"))
        pasta = g.PASTA / DIA
        pasta.mkdir(parents=True)
        for hora in ("10-00-00", "10-05-00", "10-10-00"):
            (pasta / f"{hora}.mp4").write_bytes(b"x")
        for hora in ("10-00-00", "10-10-00"):  # o relógio voltou: o que grava agora não é o último
            os.utime(pasta / f"{hora}.mp4", (time.time() - 600,) * 2)
        self.assertEqual([v.stem for v in g.por_analisar()], ["10-10-00", "10-00-00"])

    def test_miniatura_presa_nao_apaga_video_a_mais(self):
        g = carregar(self.raiz, gravacao_pasta=str(self.raiz / "v"), gravacao_minimo_livre_gb=0, gravacao_limite_gb=2.5e-9)
        pasta = g.PASTA / f"{dt.date.today():%Y-%m-%d}"
        pasta.mkdir(parents=True)
        for hora in ("10-00-00", "10-05-00", "10-10-00"):
            (pasta / f"{hora}.mp4").write_bytes(b"x")
        with mock.patch.object(g, "apagar_extras", side_effect=PermissionError):
            g.limpar()
        self.assertEqual([v.stem for v in g.arquivos_de_video()], ["10-05-00", "10-10-00"])

    def test_giro_leva_so_o_que_esta_colado(self):
        g = carregar(self.raiz)
        self.assertEqual(g.sem_giros([9, 9, 9, -1, 9, 9, 9, 0]), [9, 0, 0, 0, 0, 0, 9, 0])

    def test_junta_movimentos_proximos_entre_trechos(self):
        g = carregar(self.raiz, gravacao_pasta=str(self.raiz / "v"))
        pasta = g.PASTA / DIA
        pasta.mkdir(parents=True)
        videos = []
        for hora, pontos in (("10-00-00", [0] * 295 + [30] * 5), ("10-05-00", [0, 0, 40, 0] + [0] * 60 + [9])):
            video = pasta / f"{hora}.mp4"
            video.write_bytes(b"x")
            video.with_suffix(".json").write_text(json.dumps({"movimento": pontos}), encoding="utf-8")
            videos.append(video)
        self.assertEqual([(e["inicio"], e["fim"], e["forca"]) for e in g.eventos(videos)], [(36295, 36302, 40), (36364, 36364, 9)])
        g.CFG["movimento_sensibilidade"] = "baixa"
        self.assertEqual(len(g.eventos(videos)), 1)


if __name__ == "__main__":
    unittest.main()
