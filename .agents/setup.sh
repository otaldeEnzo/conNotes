#!/usr/bin/env bash
# Script de inicializacao do ambiente para o Remote Agent (conNotes e outros projetos)
set -e

echo "=== [Agent Setup] Inicializando dependencias no ambiente Cloud/VM ==="

# 1. Instala / Atualiza o Graphify no ambiente Python
echo "-> Instalando / atualizando Graphify (graphifyy)..."
python3 -m pip install --break-system-packages --quiet --upgrade graphifyy || python3 -m pip install --quiet --upgrade graphifyy || true

# 2. Instala o RTK (Rust Token Killer) no ambiente Linux
if ! command -v rtk &> /dev/null; then
  echo "-> Instalando RTK (Rust Token Killer)..."
  curl -fsSL https://raw.githubusercontent.com/rtk-ai/rtk/master/install.sh | sh
  export PATH="$HOME/.local/bin:$PATH"
fi

echo "=== [Agent Setup] Ambiente pronto com Graphify e RTK! ==="
