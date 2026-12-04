#!/usr/bin/env bash
# Gera certificados autoassinados em <dir>/live/<host>/{fullchain,privkey}.pem
# para nextcloud.<DOMAIN> e collabora.<DOMAIN> (mesma estrutura do letsencrypt).
# Uso: ci/gen-certs.sh <dir> [domain]   (domain padrão: DOMAIN de .env.example)
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
dir=${1:?uso: gen-certs.sh <dir> [domain]}
domain=${2:-$(sed -n 's/^DOMAIN=//p' "$root/.env.example")}

for host in "nextcloud.$domain" "collabora.$domain"; do
  d="$dir/live/$host"
  mkdir -p "$d"
  openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj "/CN=$host" \
    -keyout "$d/privkey.pem" -out "$d/fullchain.pem" 2>/dev/null
done
# O nginx roda como usuário sem privilégios no container; chaves de teste podem ser legíveis.
chmod -R a+rX "$dir"
chmod a+r "$dir"/live/*/*.pem
