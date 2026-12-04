#!/usr/bin/env bash
# Renderiza os templates do nginx com os valores de .env.example e roda `nginx -t`
# num container com certificados autoassinados. Uso: ci/nginx-test.sh
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "${work:?}"' EXIT

image=$(sed -n 's/^[[:space:]]*image:[[:space:]]*\(nginx:[^[:space:]]*\)$/\1/p' "$root/compose.yml" | head -n1)
[ -n "$image" ] || { echo "imagem nginx não encontrada em compose.yml" >&2; exit 1; }

# DOMAIN vem de .env.example; as portas são fixas no compose.yml.
DOMAIN=$(sed -n 's/^DOMAIN=//p' "$root/.env.example")
export DOMAIN COLLABORA_PORT=9980 WHITEBOARD_PORT=3002

mkdir -p "$work/conf.d" "$work/letsencrypt"
for t in "$root"/proxy/templates/*.template; do
  name=$(basename "$t" .template)
  # shellcheck disable=SC2016  # lista literal de variáveis para o envsubst
  envsubst '${DOMAIN} ${COLLABORA_PORT} ${WHITEBOARD_PORT}' <"$t" >"$work/conf.d/$name"
done

for host in "nextcloud.$DOMAIN" "collabora.$DOMAIN"; do
  d="$work/letsencrypt/live/$host"
  mkdir -p "$d"
  openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj "/CN=$host" \
    -keyout "$d/privkey.pem" -out "$d/fullchain.pem" 2>/dev/null
done

# O nginx resolve os upstreams (nextcloud, collabora, whiteboard) ao carregar a config;
# --add-host aponta todos para loopback só para este teste de sintaxe.
docker run --rm \
  --add-host nextcloud:127.0.0.1 --add-host collabora:127.0.0.1 --add-host whiteboard:127.0.0.1 \
  -v "$work/conf.d:/etc/nginx/conf.d:ro" \
  -v "$root/proxy/snippets:/etc/nginx/snippets:ro" \
  -v "$work/letsencrypt:/etc/letsencrypt:ro" \
  "$image" nginx -t
