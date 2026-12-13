#!/bin/sh
# Linux ou Termux: inicia o servidor de gravação e mostra o que digitar no app.
cd "$(dirname "$0")"
nohup python3 gravar.py >/dev/null 2>&1 &
sleep 2
python3 gravar.py --mostrar
