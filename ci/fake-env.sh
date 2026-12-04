#!/usr/bin/env bash
# Gera um .env de teste a partir do .env.example: LAN_IP=127.0.0.1 e cada variável
# vazia recebe um valor aleatório (openssl rand -hex 16). Só para CI e testes locais.
# Uso: ci/fake-env.sh [saída]   (padrão: .env na raiz do repo)
set -euo pipefail

command -v openssl >/dev/null || { echo "fake-env.sh: openssl não encontrado" >&2; exit 1; }

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
out=${1:-$root/.env}

while IFS= read -r line; do
  case "$line" in
    LAN_IP=) echo "LAN_IP=127.0.0.1" ;;
    [A-Z]*=) echo "${line}$(openssl rand -hex 16)" ;;
    *) printf '%s\n' "$line" ;;
  esac
done <"$root/.env.example" >"$out"
