<p align="center">
  <img src="docs/banner.png" alt="oDavyy Cam: sua câmera Wi-Fi, sem nuvem" width="100%">
</p>

# oDavyy Cam

**Português** · [English](README.en.md)

<p align="center">
  <a href="https://github.com/odavyyy/odavyy-cam/releases/latest/download/oDavyyCam-arm64.apk"><img src="docs/botoes/android.svg" alt="Baixar o APK para Android (v1.2.1)" width="330"></a>
  &nbsp;&nbsp;
  <a href="https://github.com/odavyyy/odavyy-cam/releases/latest/download/oDavyyCam-Setup.exe"><img src="docs/botoes/windows.svg" alt="Baixar para Windows (v1.2.1)" width="330"></a>
</p>

<p align="center">
  Android 7 ou mais novo (<a href="https://github.com/odavyyy/odavyy-cam/releases/latest/download/oDavyyCam-32bits.apk">celular antigo de 32 bits</a>) · Windows 10 ou 11, 64 bits (testado no 11) ·
  sem assinatura digital (<a href="#instalar">veja como instalar</a>) ·
  <a href="https://github.com/odavyyy/odavyy-cam/releases/latest/download/oDavyyCam-Windows.zip">versão portátil (.zip)</a> ·
  <a href="https://github.com/odavyyy/odavyy-cam/releases/latest/download/oDavyyCam-servidor.zip">servidor de gravação</a> · <a href="https://github.com/odavyyy/odavyy-cam/releases/latest">todas as versões</a>
</p>

O oDavyy Cam mostra câmeras Wi-Fi XiongMai (as que usam o aplicativo iCSee) direto pela rede de casa,
sem conta, sem nuvem e sem propaganda. Criado por [odavyyy](https://github.com/odavyyy).

**Site, com uma prévia para mexer:** https://odavyyy.github.io/odavyy-cam/

## O que faz

- Vídeo ao vivo em HD ou SD, com tela cheia e zoom na imagem
- Aparelhos com uma lente ou com várias (por exemplo, uma que gira e duas fixas)
- Setas para mover e controle de velocidade
- **Posições com nome e foto:** salve "Esquina" ou "Portão" e toque na foto para a câmera voltar lá
- Foto e gravação no próprio celular ou computador
- Liga e desliga a gravação no cartão da câmera
- Gravação contínua no seu próprio servidor, com download pelo app
- **Só o que se mexeu:** o servidor marca os movimentos do dia, e o app pula as horas paradas
- **Salvar um pedaço:** escolha o começo e o fim e guarde só aquele trecho, sem perder qualidade
- Atualização pelo próprio app, quando você quiser

## Telas

| Ao vivo | Posições com nome e foto |
|---|---|
| <img src="docs/celular.png" alt="Tela ao vivo no celular" width="300"> | <img src="docs/celular_posicoes.png" alt="Posições salvas com nome e foto" width="300"> |
| **Primeira configuração** | **Onde gravar** |
| <img src="docs/celular_ajustes.png" alt="Configuração da câmera" width="300"> | <img src="docs/celular_gravacoes.png" alt="Onde gravar" width="300"> |

**No computador**

![Tela do app no Windows](docs/pc.jpg)

As capturas são do app em modo de demonstração: no lugar das câmeras há fotos de domínio público
([Créditos](#créditos)). Nenhuma imagem é de uma câmera de verdade.

## Instalar

**Android**

1. Baixe o APK no celular e toque nele.
2. O Android vai pedir para permitir a instalação por essa fonte. Permita e volte.

**Windows**

1. Baixe o `oDavyyCam-Setup.exe` e abra. Como o programa não tem assinatura digital, o SmartScreen pode avisar: **Mais informações → Executar assim mesmo**.
2. O instalador não pede senha de administrador e cria um atalho na área de trabalho. Para remover: **Configurações do Windows → Aplicativos**.

Quem preferir não instalar pode usar a versão portátil: extraia o `.zip` em uma pasta sua e abra `odavyy_cam.exe`.

O celular ou o computador precisa estar na mesma rede Wi-Fi da câmera.

## Primeira configuração

1. O app procura as câmeras no seu Wi-Fi sozinho. Toque na que aparecer; o endereço é preenchido.
2. **Usuário e senha:** são os da câmera, não os da sua conta no iCSee.
3. Toque em **Conectar**.
4. Diga como é a sua câmera: **1 lente**, **3 lentes** (uma que gira e duas fixas) ou **Outra**, em que você escolhe quantas são, o nome de cada uma e qual gira.
5. Se as setas moverem para o lado contrário, ligue **Inverter esquerda e direita**.

Para mudar o IP, o usuário ou a senha depois, use o botão de **Ajustes** no alto da tela.

### Como achar o usuário e a senha

- A senha é a que foi criada quando a câmera foi adicionada ao iCSee.
- O usuário costuma ser `admin`. Algumas câmeras criam um usuário com letras aleatórias, que aparece nas informações do aparelho dentro do iCSee.
- Se esqueceu a senha, redefina pelo aplicativo da câmera.
- Não fique testando senhas: depois de algumas erradas a câmera bloqueia o aparelho por um tempo.

## Posições da câmera

- **Salvar:** mova a câmera até o lugar, toque em **Salvar atual**, escolha um dos 6 quadros e dê um nome. A foto é tirada na hora.
- **Ir:** toque no quadro. Se a foto tiver mais de uma semana, ela é trocada 10 segundos depois, desde que ninguém mexa na câmera. A anterior é apagada.
- **Renomear:** segure o quadro (no computador, clique com o botão direito).

A posição fica gravada na câmera. O nome e a foto ficam no aparelho em que foram criados.

## Falar, sirene e luz

Os botões aparecem só se o seu modelo tiver o recurso.

- **Segure e fale:** enquanto o botão está apertado, sua voz sai no alto-falante da câmera. Na primeira vez o celular pede para usar o microfone.
- **Sirene:** pede confirmação duas vezes, e o botão de disparar só libera depois de 3 segundos. Para sozinha em 30 segundos.
- **Acender luz:** liga a luz branca na hora. Apertando de novo, ela volta como estava (serve para afastar alguém).
- **Infravermelho:** liga a visão noturna em preto e branco na hora, e apertando de novo volta como estava. A luz infravermelha quase não aparece a olho nu: para assustar, use a luz branca.

## Voltar sozinha e ronda

Em **Voltar sozinha e ronda**, abaixo das posições (salve as posições antes):

- **Voltar para um lugar** (o portão, por exemplo) quando ninguém mexer por alguns minutos.
- **Olhar outro lugar** (os fundos) de tempos em tempos e voltar.
- **Ronda:** passar pelas posições escolhidas, uma depois da outra. Vem das 22 h às 6 h; com o começo e o fim na mesma hora, vale o dia todo.

Os três só começam depois do tempo **sem ninguém mexer** (5 minutos, se você não mudar). Embaixo do botão, a tela ao vivo diz o que está acontecendo: quanto falta, se a ronda está fora do horário ou se a câmera recusou a posição.

Para conferir na hora, toque em **Testar a ronda agora**, abaixo das posições da ronda: a câmera passa uma vez por cada posição escolhida, a qualquer hora, e você acompanha pelo vídeo.

Vem tudo desligado e **só funciona com o app aberto**: no celular, ao sair do app, para. Ligue em um aparelho só: ele não sabe quando alguém está olhando por outro, e pode mover a câmera mesmo assim.

## Atualizar

Em **Ajustes**, no fim da tela, toque em **Procurar atualização**. O app consulta as releases deste repositório,
baixa o arquivo, confere o SHA-256 com o `SHA256SUMS.txt` e instala.

A partir da 1.0.4, o app também procura sozinho ao abrir: se houver versão nova, aparece uma faixa na tela
inicial com o botão **Atualizar**. Nada é baixado sem você tocar nele.
No Android, o sistema ainda pede a sua confirmação para instalar.

No Windows, as versões 1.0.0 a 1.0.4 fecham e não atualizam: baixe o `oDavyyCam-Setup.exe` e instale por cima uma vez.

## Onde gravar

| Onde | Como ligar | Para onde vai |
|---|---|---|
| No aparelho | Botão **Gravar** na tela ao vivo (sem som) | Galeria (celular) ou `Vídeos\Camera` (PC) |
| No cartão | **Gravar no cartão ou no meu servidor** | Cartão dentro da câmera |
| No seu servidor | Mesma tela, depois de informar endereço, porta e código | Disco ou pasta que você escolher no servidor |

Ligar ou desligar a gravação no cartão muda uma configuração dentro da câmera.

## Seu servidor de gravação (opcional)

Cada pessoa monta o seu: qualquer computador que fique ligado (Windows ou Linux), ou um celular antigo com Termux. Ele grava a lente principal em arquivos de 5 minutos.

1. Baixe o [`oDavyyCam-servidor.zip`](https://github.com/odavyyy/odavyy-cam/releases/latest/download/oDavyyCam-servidor.zip) no computador que vai ser o servidor e extraia. Os comandos abaixo ficam na pasta `gravador`.
2. Instale o [Python 3](https://www.python.org/downloads/) e o [ffmpeg](https://ffmpeg.org/download.html) nele.
3. Inicie o servidor:
   - Windows: `iniciar_gravacao.bat`. Se perguntar sobre o firewall, permita. Se o celular não conectar, marque a rede de casa como **Particular** nas configurações de rede do Windows. Para começar junto com o Windows, rode `instalar_inicio.ps1`. O código aparece em `mostrar_codigo.bat`.
   - Linux ou Termux: `sh iniciar.sh`, que já mostra o código.
4. No app, toque em **Configurar gravação → Configurar meu servidor**. Ele procura o servidor no Wi-Fi: digite só o código.
5. Se o servidor ainda não tiver câmera, toque em **Enviar os dados da minha câmera** e, em **Avançado**, escolha onde salvar. Depois ligue a gravação.

Na tela do servidor você escolhe:

- **Guardar por** 3, 5 ou 7 dias. O mais antigo é apagado sozinho.
- **Qualidade:** HD ou econômica, com quantos dias cabem em cada uma. Na câmera testada, a HD gasta de 4 a 5 GB por dia e a econômica cerca de 1 GB.
- **Ver gravações** (botão grande na tela inicial): por dia e horário, tocando direto do servidor, sem baixar. Uma barra de 0h a 24h leva direto à hora que você quer.
- **Movimento** (ligado de fábrica): o servidor olha cada gravação pronta, cria uma miniatura e anota quando algo se mexeu. Os movimentos aparecem em laranja na barra do dia. Em **Movimento** você desliga ou escolhe a sensibilidade: pouca, média ou muita. A análise roda no seu computador, nada sai dele.

Ao assistir você pode avançar ou voltar 10 segundos, mudar a velocidade, ir de um movimento ao outro, ligar **Só movimento**, tirar foto e **salvar um pedaço** (até 1 hora, inclusive passando de um arquivo para outro).

Com **Movimento** ligado, o gravador também reorganiza cada arquivo pronto para o player pular na hora para qualquer minuto. A imagem e o som não mudam: o original só é trocado depois de a cópia conferir. Na primeira vez ele passa por tudo o que já está gravado, em segundo plano: no PC de teste foram uns 4 segundos por arquivo, ou perto de 2h30 para 7 dias. Num celular antigo demora mais. Num cartão de memória, isso significa gravar cada arquivo duas vezes; se preferir evitar, desligue **Movimento**.

A detecção compara imagens, não reconhece pessoas: chuva forte, sombra ou farol podem aparecer como movimento. Quando a câmera gira, aquele instante é ignorado.

O gravador sempre deixa 5 GB livres no disco. Quem já tinha o servidor precisa copiar o `gravar.py` novo para ele para ter a qualidade, todos os dias na lista, os movimentos, as miniaturas e o recorte. Com o servidor antigo, o resto continua funcionando.

O servidor usa só a rede de casa, sem criptografia, inclusive quando recebe a senha da câmera. Não abra a porta dele no roteador.

## Atalhos no computador

| Tecla | Ao vivo | Gravações |
|---|---|---|
| **F** ou **F11** | Tela cheia | Tela cheia |
| **1** a **4** | Troca de lente | |
| **M** | Liga ou desliga o som | |
| **Espaço** | | Toca ou pausa |
| **←** e **→** | Move a câmera | Volta ou avança 10 segundos |
| **P** e **N** | | Movimento anterior ou próximo |
| **+** e **-** | | Velocidade |

## O que acessa a internet

A câmera, o app e o servidor conversam só pela rede de casa. O app acessa o GitHub para ver se há versão nova
(ao abrir) e para baixá-la quando você pede. Não há telemetria, conta nem servidor nosso.

## O que foi testado, e o que não

Testado num único modelo, XiongMai **X3-WE2Q** (três lentes), com o app no Windows 11 e num Galaxy A9 (Android 8):

- **Com a câmera de verdade, no PC:** vídeo ao vivo, foto, gravação, movimento, busca da câmera na rede e o servidor de gravação.
- **No celular, em modo de demonstração:** as telas, o nome das posições e a atualização até o instalador do Android abrir.
- **Só com vídeos de teste e uma câmera simulada, no PC:** a detecção de movimento, as miniaturas, o recorte, a nova tela de gravações, as lentes em H.264 e o aviso de gravação interrompida.
- **Ainda não testado:** os atalhos de teclado; as telas do servidor e o vídeo das gravações no celular pelo Wi-Fi; falar pela câmera, a sirene, a troca de luz e de visão noturna e os movimentos automáticos com a câmera de verdade; a foto automática das posições com a câmera de verdade, a atualização completa no celular e no computador a partir de uma versão publicada,
  o celular conectando no servidor pelo Wi-Fi e o servidor em Linux ou Termux.

## Limitações

- Outras câmeras do iCSee usam o mesmo protocolo, mas podem se comportar diferente.
- Nas lentes fixas do modelo testado o sinal cai às vezes; o app tenta de novo sozinho.
- O som ao vivo vem só da primeira lente.
- O app ainda não lista nem baixa o que está no cartão.
- Não acessa a câmera de fora de casa.

## Compilar

Precisa do [Flutter](https://docs.flutter.dev/get-started/install).

```
cd app
flutter build windows --release
flutter build apk --release --split-per-abi
```

`--dart-define=DEMO=true` gera o modo de demonstração. O instalador do Windows é feito com o [NSIS](https://nsis.sourceforge.io/) a partir de `instalador/instalador.nsi`.
`ferramentas/gerar_logo.py` recria os ícones e
`ferramentas/gerar_pagina.py`, o banner e os botões desta página.

## Autoria

O oDavyy Cam foi criado por [odavyyy](https://github.com/odavyyy), dono do projeto e mantenedor.
Foi desenvolvido com a ajuda do [Claude](https://www.anthropic.com/claude) (Anthropic), que escreveu a maior parte
do código, da documentação e da arte a partir dos pedidos do autor.

## Licença

[MIT](LICENSE), © 2026 odavyyy. Projeto independente, sem vínculo com a XiongMai nem com o iCSee.

## Créditos

- [Flutter](https://flutter.dev/), [media_kit](https://github.com/media-kit/media-kit) e [libmpv/FFmpeg](https://mpv.io/) (LGPL), que mostram o vídeo.
- Fotos das capturas, todas em domínio público (CC0), do Wikimedia Commons:
  [rua em Key West](https://commons.wikimedia.org/wiki/File:Residential_Street_in_Key_West,_Florida.jpg) (Julian Lupyan),
  [casas em Beaufort](https://commons.wikimedia.org/wiki/File:Houses_along_Front_Street,_Beaufort,_NC.jpg) (Willthacheerleader18) e
  [vila Bukchon](https://commons.wikimedia.org/wiki/File:Bukchon_Hanok_Village_03.jpg) (Bgag).
