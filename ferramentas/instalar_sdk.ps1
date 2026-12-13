# Flutter, JDK 17 e Android SDK em C:\dev (apague a pasta para remover tudo).
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$dev = 'C:\dev'
$sdk = "$dev\android-sdk"
New-Item -ItemType Directory -Force $dev, "$dev\downloads", "$dev\ref" | Out-Null

'--- Flutter'
if (-not (Test-Path "$dev\flutter\bin\flutter.bat")) { git clone --depth 1 -b stable https://github.com/flutter/flutter.git "$dev\flutter" }

'--- JDK 17'
if (-not (Test-Path "$dev\jdk\bin\java.exe")) {
    curl.exe -L --fail -o "$dev\downloads\jdk17.zip" https://aka.ms/download-jdk/microsoft-jdk-17-windows-x64.zip
    Expand-Archive "$dev\downloads\jdk17.zip" "$dev\downloads\jdk" -Force
    Move-Item (Get-ChildItem "$dev\downloads\jdk" -Directory | Select-Object -First 1).FullName "$dev\jdk"
}

'--- Ferramentas do Android'
if (-not (Test-Path "$sdk\cmdline-tools\latest\bin\sdkmanager.bat")) {
    curl.exe -L --fail -o "$dev\downloads\cmdline.zip" https://dl.google.com/android/repository/commandlinetools-win-17093898_latest.zip
    Expand-Archive "$dev\downloads\cmdline.zip" "$dev\downloads\cmdline" -Force
    New-Item -ItemType Directory -Force "$sdk\cmdline-tools" | Out-Null
    Move-Item "$dev\downloads\cmdline\cmdline-tools" "$sdk\cmdline-tools\latest"
}

'--- Variaveis de ambiente (usuario)'
$vars = @{ ANDROID_HOME = $sdk; JAVA_HOME = "$dev\jdk"; PUB_CACHE = "$dev\pub-cache"; GRADLE_USER_HOME = "$dev\gradle" }
foreach ($k in $vars.Keys) {
    [Environment]::SetEnvironmentVariable($k, $vars[$k], 'User')
    Set-Item "env:$k" $vars[$k]
}
$caminho = [Environment]::GetEnvironmentVariable('Path', 'User')
if ($caminho -notlike "*$dev\flutter\bin*") {
    [Environment]::SetEnvironmentVariable('Path', ($caminho.TrimEnd(';') + ";$dev\flutter\bin"), 'User')
}

'--- Licencas e pacotes do Android (autorizado pelo usuario)'
$ErrorActionPreference = 'Continue'
$sim = ('y' + [Environment]::NewLine) * 40
$sim | & "$sdk\cmdline-tools\latest\bin\sdkmanager.bat" --sdk_root=$sdk --licenses | Select-Object -Last 3
$sim | & "$sdk\cmdline-tools\latest\bin\sdkmanager.bat" --sdk_root=$sdk 'platform-tools' 'platforms;android-36' 'build-tools;36.0.0' | Select-Object -Last 3

'--- Configurar o Flutter'
& "$dev\flutter\bin\flutter.bat" --disable-analytics | Out-Null
& "$dev\flutter\bin\flutter.bat" config --android-sdk $sdk --jdk-dir "$dev\jdk"
& "$dev\flutter\bin\flutter.bat" precache --windows --android

'--- Codigo de referencia (somente leitura)'
if (-not (Test-Path "$dev\ref\python-dvr")) { git clone --depth 1 https://github.com/NeiroNx/python-dvr "$dev\ref\python-dvr" }
'FIM-SDK'
