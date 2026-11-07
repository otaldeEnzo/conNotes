#!/usr/bin/env bash
# Script de inicializacao do ambiente para o Remote Agent (conNotes)
set -e

echo "=== [conNotes] Inicializando dependencias para o Remote Agent ==="

# 1. Instala / Atualiza o Graphify no ambiente Python
echo "-> Instalando / atualizando Graphify (graphifyy)..."
python3 -m pip install --break-system-packages --quiet --upgrade graphifyy

echo "=== [conNotes] Ambiente pronto para execucao do Remote Agent! ==="
