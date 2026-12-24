# Gera os arquivos da versao do pubspec.yaml e publica no GitHub. Rode no PC que gerou as versoes anteriores:
# o APK usa a chave dele, e com outra o Android recusa atualizar.
# As novidades da versao ficam em ferramentas/notas.md.
$ErrorActionPreference = 'Stop'
$repo = 'odavyyy/odavyy-cam'
$chave = '32c3271f7e81ac3f324a2b61cd2b171c0e7cf46ba8b78a6aa901d3973a8ecb48'
$raiz = Split-Path $PSScriptRoot -Parent
Set-Location $raiz

function Conferir($oque) { if ($LASTEXITCODE -ne 0) { throw "Falhou: $oque" } }
function Achar($nome, $lugares, $pacote) {
    $c = Get-Command $nome -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { return $c.Source }
    foreach ($l in $lugares) { if (Test-Path $l) { return $l } }
    if ($pacote) {
        winget install --id $pacote -e --source winget --accept-source-agreements --accept-package-agreements | Out-Host
        foreach ($l in $lugares) { if (Test-Path $l) { return $l } }
    }
    throw "Nao achei o $nome neste computador."
}

$flutter = Achar 'flutter' @('C:/dev/flutter/bin/flutter.bat')
$nsis = Achar 'makensis' @("${env:ProgramFiles(x86)}/NSIS/makensis.exe", "$env:LOCALAPPDATA/electron-builder/Cache/nsis/nsis-3.0.4.1/makensis.exe") 'NSIS.NSIS'
$gh = Achar 'gh' @("$env:ProgramFiles/GitHub CLI/gh.exe") 'GitHub.cli'
$sdk = if ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { 'C:/dev/android-sdk' }
$apksigner = Get-ChildItem "$sdk/build-tools/*/apksigner.bat" | Sort-Object FullName | Select-Object -Last 1
if (-not $apksigner) { throw 'Nao achei o apksigner no Android SDK.' }

$versao = [regex]::Match((Get-Content app/pubspec.yaml -Raw), '(?m)^version: ([\d.]+)').Groups[1].Value
if ((Get-Content app/lib/atualizacao.dart -Raw) -notmatch "versaoApp = '$([regex]::Escape($versao))'") { throw 'A versao do atualizacao.dart e outra.' }

# so publica o que esta na main
if (git status --porcelain --untracked-files=no) { throw 'Ha mudancas sem commit nesta pasta.' }
git fetch origin main; Conferir 'git fetch'
$commit = git rev-parse HEAD
if ($commit -ne (git rev-parse origin/main)) { throw 'Esta pasta nao esta igual a main. Rode: git pull' }

& $gh auth status
if ($LASTEXITCODE -ne 0) { & $gh auth login --hostname github.com --web; Conferir 'entrar no GitHub' }
if ((& $gh release list --repo $repo --json tagName --jq '.[].tagName') -contains "v$versao") { throw "A v$versao ja existe no GitHub." }

"--- Gerando a $versao"
Push-Location app
try {
    & $flutter build apk --release --split-per-abi; Conferir 'gerar o APK'
    & $flutter build windows --release; Conferir 'gerar o app do Windows'
} finally { Pop-Location }

$entrega = "$raiz/entrega/v$versao"
if (Test-Path $entrega) { Remove-Item $entrega -Recurse -Force }
New-Item -ItemType Directory -Force "$entrega/tmp/oDavyyCam", "$entrega/tmp/oDavyyCam-servidor/gravador" | Out-Null

$apks = @{ 'arm64-v8a' = 'arm64'; 'armeabi-v7a' = '32bits' }
foreach ($abi in $apks.Keys) {
    $apk = "$entrega/oDavyyCam-$($apks[$abi]).apk"
    Copy-Item "app/build/app/outputs/flutter-apk/app-$abi-release.apk" $apk
    $cert = (& $apksigner.FullName verify --print-certs $apk) -join "`n"
    Conferir 'conferir o APK'
    if ($cert -notmatch $chave) { throw 'A chave deste PC nao e a das versoes anteriores. Nada foi publicado.' }
}

Copy-Item app/build/windows/x64/runner/Release/* "$entrega/tmp/oDavyyCam" -Recurse
foreach ($dll in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') { Copy-Item "$env:SystemRoot/System32/$dll" "$entrega/tmp/oDavyyCam" }
foreach ($f in 'gravar.py', 'iniciar.sh', 'iniciar_gravacao.bat', 'instalar_inicio.ps1', 'mostrar_codigo.bat', 'parar_gravacao.bat') {
    Copy-Item "gravador/$f" "$entrega/tmp/oDavyyCam-servidor/gravador"
}
# o tar do Windows; o do Git nao faz zip
$tar = "$env:SystemRoot/System32/tar.exe"
& $tar -a -c -f "$entrega/oDavyyCam-Windows.zip" -C "$entrega/tmp" oDavyyCam; Conferir 'zip do Windows'
& $tar -a -c -f "$entrega/oDavyyCam-servidor.zip" -C "$entrega/tmp" oDavyyCam-servidor; Conferir 'zip do servidor'
$origem = (Resolve-Path "$entrega/tmp/oDavyyCam").Path
$saida = Join-Path (Resolve-Path $entrega).Path 'oDavyyCam-Setup.exe'
& $nsis "/DORIGEM=$origem" "/DSAIDA=$saida" "/DVERSAO=$versao" instalador/instalador.nsi; Conferir 'instalador'
Remove-Item "$entrega/tmp" -Recurse -Force

$arquivos = Get-ChildItem $entrega -File | Sort-Object Name
$somas = foreach ($a in $arquivos) { "$((Get-FileHash $a.FullName -Algorithm SHA256).Hash.ToLower())  $($a.Name)" }
[IO.File]::WriteAllText("$entrega/SHA256SUMS.txt", ($somas -join "`n") + "`n")

'--- Publicando'
# rascunho primeiro: o app so ve a versao quando todos os arquivos ja subiram
$todos = (Get-ChildItem $entrega -File).FullName
& $gh release create "v$versao" @todos --repo $repo --target $commit --title "oDavyy Cam $versao" --notes-file ferramentas/notas.md --draft
Conferir 'enviar os arquivos'
& $gh release edit "v$versao" --repo $repo --draft=false --latest; Conferir 'publicar'
"Pronto: https://github.com/$repo/releases/tag/v$versao"
