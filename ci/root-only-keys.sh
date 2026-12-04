#!/usr/bin/env bash
# Deixa as chaves geradas por ci/gen-certs.sh como o certbot deixa em produção:
# tudo root:root e privkey.pem 0600. Assim o CI reproduz a leitura da chave pelo coturn.
# Usa um container descartável (o runner não é root). Uso: ci/root-only-keys.sh <dir>
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
dir=$(cd "${1:?uso: root-only-keys.sh <dir>}" && pwd)

image=$(sed -n 's/^[[:space:]]*image:[[:space:]]*\(coturn\/coturn:[^[:space:]]*\)$/\1/p' "$root/compose.yml" | head -n1)
[ -n "$image" ] || { echo "imagem coturn não encontrada em compose.yml" >&2; exit 1; }

docker run --rm --user 0:0 --entrypoint /bin/sh -v "$dir:/certs" "$image" \
  -c 'chown -R 0:0 /certs && chmod 600 /certs/live/*/privkey.pem'
