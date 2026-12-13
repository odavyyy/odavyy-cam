# Visual Studio Build Tools 2022 (C++): necessario para gerar o app do Windows.
# Remover depois: Configuracoes > Aplicativos instalados > Visual Studio Build Tools.
winget install --id Microsoft.VisualStudio.2022.BuildTools -e --source winget --accept-source-agreements --accept-package-agreements --override "--passive --wait --norestart --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"
"FIM-VS codigo=$LASTEXITCODE"
