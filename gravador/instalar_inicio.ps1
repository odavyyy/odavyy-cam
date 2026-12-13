# Liga a gravacao sozinha ao entrar no Windows (tarefa agendada "CameraGravacao").
# Para remover:  Unregister-ScheduledTask -TaskName CameraGravacao
$ErrorActionPreference = 'Stop'
$pasta = $PSScriptRoot
$pythonw = py -3 -c "import sys,pathlib; print(pathlib.Path(sys.executable).with_name('pythonw.exe'))"
$acao = New-ScheduledTaskAction -Execute $pythonw -Argument "-X utf8 `"$pasta\gravar.py`"" -WorkingDirectory $pasta
$gatilho = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
# sem limite de tempo (o padrao do Windows encerra apos 3 dias) e funciona tambem na bateria
$opcoes = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
Register-ScheduledTask -TaskName CameraGravacao -Action $acao -Trigger $gatilho -Settings $opcoes -Description 'Grava a camera em disco' -Force | Out-Null

# troca o gravador que estiver rodando pela tarefa
New-Item -ItemType File "$pasta\parar" -Force | Out-Null
foreach ($i in 1..30) { Start-Sleep 1; if (-not (Test-Path "$pasta\parar")) { break } }
Start-Sleep 2
Start-ScheduledTask -TaskName CameraGravacao
Start-Sleep 20
Get-ScheduledTask -TaskName CameraGravacao | Select-Object TaskName, State
Get-Content "$pasta\gravador.log" -Tail 4
