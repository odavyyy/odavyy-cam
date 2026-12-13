@echo off
start "" pyw -3 -X utf8 "%~dp0gravar.py"
echo Servidor iniciado. Ele continua mesmo com esta janela fechada.
echo Escolha o disco e ligue a gravacao pelo app, em Gravacoes.
timeout /t 8 >nul
